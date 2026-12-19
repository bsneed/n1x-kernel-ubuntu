/* SPDX-License-Identifier: GPL-2.0-only */
/*
 * n1x-kernel-ubuntu - the kernel API that patches/ubuntu/0004's code uses, faked for
 * tests/ec-s2idle/harness.c: types, lists, mutexes and guards, the log, and the PM core's wakeup
 * accounting (drivers/base/power/wakeup.c of 7.0.14, transcribed). The IRQ core is in stubs-irq.h,
 * ACPI and the P16's firmware in stubs-acpi.h.
 *
 * Every fake records in W what it was asked to do. A misuse that would WARN, deadlock or sleep
 * in atomic context in a real kernel is recorded in W.bad.
 */
#include <stdarg.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef uint8_t u8;
typedef uint32_t u32;
typedef uint64_t u64;
typedef int irqreturn_t;
typedef int acpi_status;
typedef void *acpi_handle;
typedef irqreturn_t (*irq_handler_t)(int, void *);

#define IRQ_HANDLED	1
#define AE_OK		0
#define AE_NOT_FOUND	5
#define ACPI_FAILURE(s)	((s) != AE_OK)
#define EXPORT_SYMBOL_GPL(s)
#define READ_ONCE(x) (x)
#define WRITE_ONCE(x, v) ((x) = (v))
#define container_of(p, type, member) ((type *)((char *)(p) - offsetof(type, member)))

#define __CAT2(a, b) a##b
#define __CAT(a, b) __CAT2(a, b)
#define __UNIQ(p) __CAT(p, __COUNTER__)

#define MAX_BAD 400
struct world;
static void bad(const char *fmt, ...) __attribute__((format(printf, 1, 2)));
static void addf(char *buf, size_t size, const char *fmt, ...) __attribute__((format(printf, 3, 4)));
static void addf(char *buf, size_t size, const char *fmt, ...)
{
	size_t n = strlen(buf);
	va_list ap;

	va_start(ap, fmt);
	vsnprintf(buf + n, n < size ? size - n : 0, fmt, ap);
	va_end(ap);
}

/* --- lists (include/linux/list.h) ----------------------------------------------------------- */
struct list_head {
	struct list_head *next, *prev;
};
#define LIST_HEAD_INIT(name) { &(name), &(name) }
#define LIST_HEAD(name) struct list_head name = LIST_HEAD_INIT(name)
#define LIST_POISON ((struct list_head *)0x100)
static inline void INIT_LIST_HEAD(struct list_head *l) { l->next = l->prev = l; }
static inline void list_add_tail(struct list_head *n, struct list_head *h)
{
	if (n->next && n->next != LIST_POISON && n->next != n)
		bad("list_add_tail of an entry that is on a list");
	n->prev = h->prev;
	n->next = h;
	h->prev->next = n;
	h->prev = n;
}
static inline void list_del(struct list_head *e)
{
	if (!e->next || e->next == LIST_POISON) {
		bad("list_del of an entry that is on no list");
		return;
	}
	e->prev->next = e->next;
	e->next->prev = e->prev;
	e->next = e->prev = LIST_POISON;
}
static inline size_t list_count(const struct list_head *h)
{
	size_t n = 0;

	for (const struct list_head *p = h->next; p != h; p = p->next)
		n++;
	return n;
}
#define list_entry(p, type, member) container_of(p, type, member)
#define list_for_each_entry(pos, head, member)					\
	for (pos = list_entry((head)->next, typeof(*pos), member);		\
	     &pos->member != (head);						\
	     pos = list_entry(pos->member.next, typeof(*pos), member))
#define list_for_each_entry_safe_reverse(pos, n, head, member)			\
	for (pos = list_entry((head)->prev, typeof(*pos), member),		\
	     n = list_entry(pos->member.prev, typeof(*pos), member);		\
	     &pos->member != (head);						\
	     pos = n, n = list_entry(n->member.prev, typeof(*n), member))

/* --- the world: what the fakes recorded -------------------------------------------------------- */
#define NR_IRQS 160
struct world {
	int atomic;		/* > 0: hard IRQ context, or a raw spinlock held */
	char bad[MAX_BAD];	/* misuses */
	char log[2048];		/* pm_pr_dbg() and dev_info() lines, "|"-separated */
	/* wakeup.c */
	int abort_suspend;	/* pm_abort_suspend */
	unsigned int wakeup_irq[2];
	bool events_check_enabled;
	unsigned int saved_count, event_count, in_progress;
	bool s2idle_woken;	/* s2idle_wake() called */
	/* the suspend cycle */
	bool resumed, asleep;	/* s2idle_loop() broke out; or slept with nothing left to come */
	bool devices_suspended;	/* between dpm_suspend() and dpm_resume() */
	int sleeps;		/* times the CPUs went idle */
	int wakes;		/* ->wake() calls */
	bool resending;		/* resends queued (stubs-irq.h) */
};
static struct world W;

static void bad(const char *fmt, ...)
{
	char m[160];
	va_list ap;

	va_start(ap, fmt);
	vsnprintf(m, sizeof(m), fmt, ap);
	va_end(ap);
	addf(W.bad, sizeof(W.bad), "%s; ", m);
}

static void klog(const char *fmt, ...) __attribute__((format(printf, 1, 2)));
static void klog(const char *fmt, ...)
{
	char m[200];
	size_t n;
	va_list ap;

	va_start(ap, fmt);
	vsnprintf(m, sizeof(m), fmt, ap);
	va_end(ap);
	n = strlen(m);
	if (n && m[n - 1] == '\n')
		m[n - 1] = 0;
	addf(W.log, sizeof(W.log), "%s|", m);
}
#define pm_pr_dbg(...) klog(__VA_ARGS__)
#define dev_info(dev, ...) ((void)(dev), klog(__VA_ARGS__))
#define dev_err(dev, ...) ((void)(dev), klog(__VA_ARGS__))
/* dev_info_once(): once per call site and boot; harness.c's begin() boots again (once_boot++) */
static int once_boot;
#define dev_info_once(dev, ...) do {						\
		static int booted_ = -1;					\
		if (booted_ != once_boot) {					\
			booted_ = once_boot;					\
			dev_info(dev, __VA_ARGS__);				\
		}							\
	} while (0)

/* --- mutexes and guards (include/linux/cleanup.h) ---------------------------------------------- */
struct mutex {
	bool locked;
};
#define DEFINE_MUTEX(m) struct mutex m = { false }
static void mutex_lock(struct mutex *m)
{
	if (W.atomic)
		bad("mutex_lock in atomic context");
	if (m->locked)
		bad("mutex_lock deadlock");
	m->locked = true;
}
static void mutex_unlock(struct mutex *m)
{
	if (!m->locked)
		bad("mutex_unlock of an unlocked mutex");
	m->locked = false;
}
#define lockdep_assert_held(m) do { if (!(m)->locked) bad("lockdep: " #m " not held"); } while (0)
static inline void __mutex_guard_exit(struct mutex **m)
{
	if (*m)
		mutex_unlock(*m);
}
static inline struct mutex *__mutex_guard_enter(struct mutex *m)
{
	mutex_lock(m);
	return m;
}
#define __guard_mutex(var, m) \
	struct mutex *var __attribute__((cleanup(__mutex_guard_exit))) = __mutex_guard_enter(m)
#define guard_mutex(m) __guard_mutex(__UNIQ(__guard), m)
#define guard(type) guard_##type
#define __scoped_guard_mutex(var, m)						\
	for (struct mutex *var __attribute__((cleanup(__mutex_guard_exit))) =	\
	     __mutex_guard_enter(m), *__once = (void *)1; __once; __once = NULL)
#define scoped_guard(type, m) __scoped_guard_mutex(__UNIQ(__sg), m)

/* --- drivers/base/power/wakeup.c and kernel/power/suspend.c, transcribed ------------------- */
static void s2idle_wake(void) { W.s2idle_woken = true; }

static bool pm_wakeup_pending(void)
{
	bool ret = false;

	if (W.events_check_enabled) {
		ret = W.event_count != W.saved_count || W.in_progress > 0;
		W.events_check_enabled = !ret;
	}
	return ret || W.abort_suspend > 0;
}
static void pm_system_wakeup(void)
{
	W.abort_suspend++;
	s2idle_wake();
}
static void pm_system_cancel_wakeup(void)
{
	if (W.abort_suspend > 0)
		W.abort_suspend--;
}
static void pm_wakeup_clear(unsigned int irq_number)
{
	if (irq_number && W.wakeup_irq[0] == irq_number)
		W.wakeup_irq[0] = W.wakeup_irq[1];
	else
		W.wakeup_irq[0] = 0;
	W.wakeup_irq[1] = 0;
	if (!irq_number)
		W.abort_suspend = 0;
}
static void pm_system_irq_wakeup(unsigned int irq_number)
{
	if (W.wakeup_irq[0] == 0)
		W.wakeup_irq[0] = irq_number;
	else if (W.wakeup_irq[1] == 0)
		W.wakeup_irq[1] = irq_number;
	else
		irq_number = 0;
	pm_pr_dbg("Triggering wakeup from IRQ %d\n", irq_number);
	if (irq_number)
		pm_system_wakeup();
}

/* A device, as far as wakeup is concerned (power.wakeup: device_init_wakeup()) */
struct device {
	const char *name;
	bool wakeup;
	int events;		/* wakeup events it reported */
};
static inline const char *dev_name(const struct device *dev) { return dev->name; }
/* pm_wakeup_dev_event(dev, 0, hard): a wakeup event that is over at once */
static void pm_wakeup_dev_event(struct device *dev, unsigned int msec, bool hard)
{
	(void)msec;
	if (!dev->wakeup)
		return;
	dev->events++;
	W.event_count++;
	if (hard)
		pm_system_wakeup();
}
/* pm_stay_awake(): a wakeup event in progress (power_supply_changed() until its work ran) */
static void pm_stay_awake(struct device *dev)
{
	if (dev->wakeup)
		W.in_progress++;
}

struct platform_s2idle_ops {
	int (*begin)(void);
	int (*prepare)(void);
	int (*prepare_late)(void);
	void (*check)(void);
	bool (*wake)(void);
	void (*restore_early)(void);
	void (*restore)(void);
	void (*end)(void);
};
static const struct platform_s2idle_ops *s2idle_ops;
static void s2idle_set_ops(const struct platform_s2idle_ops *ops) { s2idle_ops = ops; }
