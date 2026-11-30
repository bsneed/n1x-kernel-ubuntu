/* SPDX-License-Identifier: GPL-2.0-only */
/*
 * n1x-kernel-ubuntu - the IRQ core of 7.3 as far as an edge-triggered wakeup interrupt of the
 * MT8901's EINT controller (mt-eint) goes, faked for tests/ec-s2idle/harness.c:
 *   kernel/irq/chip.c     handle_edge_irq() with irq_can_handle_pm(), and the threaded handler
 *   kernel/irq/manage.c   __disable_irq(), __enable_irq(), irq_set_irq_wake(), request/free
 *   kernel/irq/resend.c   check_irq_resend(): an edge's IRQS_PENDING is replayed (by a tasklet)
 *   kernel/irq/pm.c       suspend_device_irq(); irq_pm_handle_wakeup(), resume_irq() and
 *                         rearm_wake_irq() are the real ones, extracted (pm-funcs.h)
 * mt-eint's irq_disable masks the line (it is mtk_eint_mask), and ack clears its status. An edge
 * on a masked line stays latched until the unmask; with WI.chained_sees_masked the chained handler
 * reads it from the status register while it is masked and hands it to handle_edge_irq() at once.
 * An interrupt that an unmask or a resend makes due is delivered by run_irqs(), as the CPU takes
 * it once interrupts are on again, never under the lock that made it due.
 */
#define IRQS_REPLAY			0x00000040
#define IRQS_PENDING			0x00000200
#define IRQS_SUSPENDED			0x00000800
#define IRQD_WAKEUP_STATE		(1u << 14)
#define IRQD_IRQ_DISABLED		(1u << 16)
#define IRQD_IRQ_MASKED			(1u << 17)
#define IRQD_WAKEUP_ARMED		(1u << 19)
#define IRQD_IRQ_ENABLED_ON_SUSPEND	(1u << 26)
#define IRQ_GET_DESC_CHECK_GLOBAL	0
#define IRQF_TRIGGER_RISING		0x00000001
#define IRQF_TRIGGER_FALLING		0x00000002
#define IRQF_TRIGGER_HIGH		0x00000004
#define IRQF_TRIGGER_LOW		0x00000008
#define IRQF_ONESHOT			0x00002000

struct irq_data {
	unsigned int state;
};
struct irq_desc {
	struct irq_data irq_data;
	unsigned int istate, depth, force_resume_depth;
	unsigned int irq;
	irq_handler_t thread_fn;	/* the action; NULL: not requested */
	void *dev_id;
	bool in_thread;			/* the threaded handler runs */
	bool latched;			/* an edge the controller holds while masked */
	bool due;			/* unmasked with an edge latched, or a resend queued */
	int threads;			/* times the threaded handler ran */
};
static struct irq_desc descs[NR_IRQS];
static struct W2 {
	bool chained_sees_masked;
	int request_err;
} WI;

static inline void irqd_set(struct irq_data *d, unsigned int m) { d->state |= m; }
static inline void irqd_clear(struct irq_data *d, unsigned int m) { d->state &= ~m; }
static inline bool irqd_is_wakeup_set(struct irq_data *d) { return d->state & IRQD_WAKEUP_STATE; }
static inline bool irqd_is_wakeup_armed(struct irq_data *d) { return d->state & IRQD_WAKEUP_ARMED; }
static inline bool irqd_irq_disabled(struct irq_data *d) { return d->state & IRQD_IRQ_DISABLED; }
static inline bool irqd_is_enabled_on_suspend(struct irq_data *d)
{
	return d->state & IRQD_IRQ_ENABLED_ON_SUSPEND;
}
static inline unsigned int irq_desc_get_irq(struct irq_desc *desc) { return desc->irq; }
static inline void irq_state_set_disabled(struct irq_desc *desc) { irqd_set(&desc->irq_data, IRQD_IRQ_DISABLED); }
static inline void irq_state_set_masked(struct irq_desc *desc) { irqd_set(&desc->irq_data, IRQD_IRQ_MASKED); }

/* desc->lock (a raw spinlock, interrupts off) and the bus lock, as guards */
static inline struct irq_desc *__desc_lock(unsigned int irq)
{
	if (irq >= NR_IRQS)
		return NULL;
	W.atomic++;
	return &descs[irq];
}
static inline void __desc_unlock(struct irq_desc **d)
{
	if (*d)
		W.atomic--;
}
#define __scoped_desc(var, irq)							\
	for (struct irq_desc *var __attribute__((cleanup(__desc_unlock))) =	\
	     __desc_lock(irq), *__once = (void *)1; var && __once; __once = NULL)
#define scoped_irqdesc_get_and_lock(irq, check) __scoped_desc(__sd, irq)
#define scoped_irqdesc_get_and_buslock(irq, check) __scoped_desc(__sd, irq)
#define scoped_irqdesc __sd

static void irq_pm_handle_wakeup(struct irq_desc *desc);
static void handle_edge_irq(struct irq_desc *desc);

static void irq_disable(struct irq_desc *desc)
{
	irqd_set(&desc->irq_data, IRQD_IRQ_DISABLED | IRQD_IRQ_MASKED);
}
static void unmask_irq(struct irq_desc *desc)
{
	irqd_clear(&desc->irq_data, IRQD_IRQ_MASKED);
	if (desc->latched) {
		desc->latched = false;
		desc->due = true;
	}
}
static void __disable_irq(struct irq_desc *desc)
{
	if (!desc->depth++)
		irq_disable(desc);
}
/* check_irq_resend() of an edge interrupt: the pending trigger is replayed by a tasklet */
static void check_irq_resend(struct irq_desc *desc)
{
	if (desc->istate & IRQS_REPLAY || !(desc->istate & IRQS_PENDING))
		return;
	desc->istate &= ~IRQS_PENDING;
	desc->istate |= IRQS_REPLAY;
	desc->due = true;
}
static void __enable_irq(struct irq_desc *desc)
{
	if (desc->depth == 0 || (desc->depth == 1 && desc->istate & IRQS_SUSPENDED)) {
		bad("Unbalanced enable for IRQ %u", desc->irq);
		return;
	}
	if (--desc->depth)
		return;
	irqd_clear(&desc->irq_data, IRQD_IRQ_DISABLED);
	check_irq_resend(desc);
	unmask_irq(desc);
}

/* The threaded handler (IRQF_ONESHOT: the line stays masked while it runs) */
static void run_thread(struct irq_desc *desc)
{
	do {
		desc->istate &= ~IRQS_PENDING;
		irqd_set(&desc->irq_data, IRQD_IRQ_MASKED);
		desc->in_thread = true;
		desc->thread_fn(desc->irq, desc->dev_id);
		desc->in_thread = false;
		desc->threads++;
		if (!irqd_irq_disabled(&desc->irq_data))
			unmask_irq(desc);
	} while (desc->istate & IRQS_PENDING && !irqd_irq_disabled(&desc->irq_data));
}

static void handle_edge_irq(struct irq_desc *desc)
{
	struct irq_data *d = &desc->irq_data;

	W.atomic++;
	desc->istate &= ~IRQS_REPLAY;
	if (irqd_is_wakeup_armed(d)) {
		/* irq_can_handle_pm(): an armed wakeup interrupt */
		irq_pm_handle_wakeup(desc);
		desc->istate |= IRQS_PENDING;
		irqd_set(d, IRQD_IRQ_MASKED);
		W.atomic--;
		return;
	}
	if (!desc->thread_fn || irqd_irq_disabled(d) || desc->in_thread) {
		desc->istate |= IRQS_PENDING;
		irqd_set(d, IRQD_IRQ_MASKED);
		W.atomic--;
		return;
	}
	W.atomic--;
	run_thread(desc);
}

/* The hardware: an edge on the line */
static void edge(unsigned int irq)
{
	struct irq_desc *desc = &descs[irq];

	if (desc->irq_data.state & IRQD_IRQ_MASKED && !WI.chained_sees_masked)
		desc->latched = true;
	else
		handle_edge_irq(desc);
}

/* The interrupts that are due are taken (a latched edge, or the resend tasklet) */
static void run_irqs(void)
{
	if (W.atomic)
		bad("run_irqs in atomic context");
	for (bool again = true; again;) {
		again = false;
		for (unsigned int i = 0; i < NR_IRQS; i++) {
			if (!descs[i].due)
				continue;
			descs[i].due = false;
			again = true;
			handle_edge_irq(&descs[i]);
		}
	}
}

static int request_threaded_irq(unsigned int irq, irq_handler_t handler, irq_handler_t thread_fn,
				unsigned long flags, const char *name, void *dev)
{
	(void)handler, (void)flags, (void)name;
	if (WI.request_err)
		return WI.request_err;
	if (descs[irq].thread_fn)
		bad("IRQ %u requested twice", irq);
	descs[irq].thread_fn = thread_fn;
	descs[irq].dev_id = dev;
	return 0;
}
static void free_irq(unsigned int irq, void *dev)
{
	if (descs[irq].dev_id != dev)
		bad("free_irq of IRQ %u that is not ours", irq);
	if (descs[irq].irq_data.state & IRQD_WAKEUP_STATE)
		bad("free_irq of IRQ %u with wakeup still enabled", irq);
	descs[irq].thread_fn = NULL;
	descs[irq].dev_id = NULL;
}
static int enable_irq_wake(unsigned int irq)
{
	irqd_set(&descs[irq].irq_data, IRQD_WAKEUP_STATE);
	return 0;
}
static int disable_irq_wake(unsigned int irq)
{
	irqd_clear(&descs[irq].irq_data, IRQD_WAKEUP_STATE);
	return 0;
}

/* kernel/irq/pm.c: suspend_device_irq() of every requested interrupt */
static void suspend_device_irqs(void)
{
	for (unsigned int i = 0; i < NR_IRQS; i++) {
		struct irq_desc *desc = &descs[i];

		if (!desc->thread_fn)
			continue;
		if (irqd_is_wakeup_set(&desc->irq_data)) {
			irqd_set(&desc->irq_data, IRQD_WAKEUP_ARMED);
			continue;
		}
		desc->istate |= IRQS_SUSPENDED;
		__disable_irq(desc);
	}
}
