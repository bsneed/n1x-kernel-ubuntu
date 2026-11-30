// SPDX-License-Identifier: GPL-2.0-only
/*
 * n1x-kernel-ubuntu - runs patches/ubuntu/0004's suspend-to-idle wakeup filter, as patched into
 * 7.3's kernel/irq/pm.c, drivers/acpi/device_pm.c, Omarchy's drivers/gpio/gpiolib-acpi-core.c and
 * its new power_wrap_s2idle.c, against a fake IRQ core and a fake ProArt P16 firmware, with the
 * host's C compiler.
 *
 * Why: whether an EC event resumes the laptop, runs its _EVT once, is lost, or replays itself in
 * a loop depends on the order of a handful of state changes across the IRQ core, the PM core and
 * the patch; none of that is visible to a grep of the source.
 *
 * tests/t-ec-s2idle.sh applies each file's part of 0004 to the fixtures, extracts the patched
 * functions and builds this file:
 *   stubs.h, stubs-irq.h, stubs-acpi.h   the kernel and the firmware, faked
 *   pm-funcs.h     extracted from kernel/irq/pm.c: irq_pm_handle_wakeup(), resume_irq(),
 *                  rearm_wake_irq() and 0004's clear_wake_irq_pending()
 *   acpi-funcs.h   extracted from drivers/acpi/device_pm.c: 0004's acpi_s2idle_set_wakeup() and
 *                  acpi_s2idle_wakeup(), and acpi_pm_wakeup_event()
 *   gpio-funcs.h   extracted from drivers/gpio/gpiolib-acpi-core.c: the event structs, the
 *                  handlers, request and free of the event IRQs, 0004's s2idle functions
 *   pwrap-funcs.h  extracted from drivers/soc/mediatek/power_wrap/power_wrap_s2idle.c
 *   cases.c        the scenarios
 * Each check prints "CHECK<TAB>name<TAB>expected<TAB>actual"; the script compares them.
 */
#include "stubs.h"
#include "stubs-irq.h"
#include "pm-funcs.h"
#include "acpi-funcs.h"
#include "stubs-acpi.h"
#include "gpio-funcs.h"
#include "pwrap-funcs.h"

static char scenario[160];
static int checks;
static struct device gio0_dev = { "NVDA9221:00", false }, pwrap_dev = { "NVDA6210:00", false };
static int gio0_to_irq(struct gpio_chip *gc, unsigned int offset) { (void)gc; return offset + 52; }
static struct gpio_chip gio0 = { &gio0_dev, gio0_to_irq };
static struct acpi_gpio_chip *gio0_acpi;
static struct acpi_gpio_event *ec_event;

/* What is to happen in each sleep: the IRQs that fire, 0-terminated; then nothing more */
static int sleep_irqs[8][4], nsleeps, slept;
static int noirq_irqs[4];		/* fire after the IRQs are suspended, before the loop */

static void check(const char *name, const char *want, const char *got)
{
	printf("CHECK\t%s: %s\t%s\t%s\n", scenario, name, want, got);
	checks++;
}
static void checki(const char *name, long want, long got)
{
	char w[32], g[32];

	snprintf(w, sizeof(w), "%ld", want);
	snprintf(g, sizeof(g), "%ld", got);
	check(name, w, g);
}

struct opts {
	bool not_wake;			/* gpiolib_acpi.ignore_wake=NVDA9221:00@20 */
	unsigned long long plid;	/* 0: MT8901 */
	bool desktop;			/* no NVDA0200: a GB10 desktop */
	int request_err;		/* request_threaded_irq() of the EC event fails */
};

/* A new world: a P16 with the EC event on IRQ 72 and the keyboard on IRQ 93, power_wrap probed */
static void begin(const char *name, struct opts o)
{
	struct pwrap_driver_data priv = { &pwrap_dev, o.plid ? o.plid : PWRAP_PLID_MT8901 };

	snprintf(scenario, sizeof(scenario), "%s", name);
	memset(&W, 0, sizeof(W));
	memset(&WI, 0, sizeof(WI));
	memset(&FW, 0, sizeof(FW));
	memset(descs, 0, sizeof(descs));
	for (unsigned int i = 0; i < NR_IRQS; i++)
		descs[i].irq = i;
	memset(sleep_irqs, 0, sizeof(sleep_irqs));
	memset(noirq_irqs, 0, sizeof(noirq_irqs));
	nsleeps = slept = 0;
	lid_dev.wakeup = pwrb_dev.wakeup = bat_dev.wakeup = psy_dev.wakeup = true;
	lid_dev.events = pwrb_dev.events = bat_dev.events = psy_dev.events = 0;
	INIT_LIST_HEAD(&acpi_gpio_wake_events);
	acpi_gpio_wake_events_lock.locked = false;
	acpi_s2idle_wakeup_enabled = false;
	s2idle_ops = NULL;

	gio0_acpi = calloc(1, sizeof(*gio0_acpi));
	gio0_acpi->chip = &gio0;
	INIT_LIST_HEAD(&gio0_acpi->events);
	INIT_LIST_HEAD(&gio0_acpi->deferred_req_irqs_list_entry);
	acpi_gpio_chip_data = gio0_acpi;
	WI.request_err = o.request_err;
	/* What acpi_gpiochip_alloc_event() makes of GpioInt(Edge, ActiveLow, ExclusiveAndWake) pin 20 */
	ec_event = calloc(1, sizeof(*ec_event));
	ec_event->handle = &gio0_dev;
	ec_event->handler = acpi_gpio_irq_handler_evt;
	ec_event->irq = EC_IRQ;
	ec_event->irqflags = IRQF_ONESHOT | IRQF_TRIGGER_FALLING;
	ec_event->irq_is_wake = !o.not_wake;
	ec_event->pin = EC_PIN;
	list_add_tail(&ec_event->node, &gio0_acpi->events);
	acpi_gpiochip_request_irq(gio0_acpi, ec_event);
	WI.request_err = 0;

	request_threaded_irq(KBD_IRQ, NULL, kbd_irq, IRQF_ONESHOT, "i2c_hid", &W);
	enable_irq_wake(KBD_IRQ);

	pwrap_s2idle_init(&priv, !o.desktop);
	W.log[0] = 0;
}

/* kernel/power/suspend.c's s2idle_enter(): false when nothing is left to wake it */
static bool s2idle_enter(void)
{
	run_irqs();
	if (pm_wakeup_pending())
		return true;
	W.s2idle_woken = false;
	while (!W.s2idle_woken) {
		if (slept == nsleeps) {
			W.asleep = true;
			return false;
		}
		W.sleeps++;
		for (int i = 0; sleep_irqs[slept][i]; i++)
			edge(sleep_irqs[slept][i]);
		slept++;
		run_irqs();
	}
	return true;
}

/* kernel/power/suspend.c's s2idle_loop(), transcribed; it gives up on a replay loop */
static void s2idle_loop(void)
{
	for (;;) {
		if (W.wakes > 50) {
			bad("s2idle_loop spins: more than 50 ->wake() calls");
			return;
		}
		if (s2idle_ops && s2idle_ops->wake) {
			W.wakes++;
			if (s2idle_ops->wake())
				break;
		} else if (pm_wakeup_pending()) {
			break;
		}
		if (s2idle_ops && s2idle_ops->check)
			s2idle_ops->check();
		if (!s2idle_enter())
			return;
	}
	W.resumed = true;
}

/* One system suspend to idle: false if it is still asleep when nothing more happens */
static bool suspend(void)
{
	pm_wakeup_clear(0);
	W.resumed = W.asleep = false;
	if (s2idle_ops && s2idle_ops->prepare && s2idle_ops->prepare())
		bad("->prepare() failed");
	suspend_device_irqs();
	for (int i = 0; noirq_irqs[i]; i++)
		edge(noirq_irqs[i]);
	s2idle_loop();
	if (!W.resumed)
		return false;
	for (unsigned int i = 0; i < NR_IRQS; i++) {
		if (!descs[i].thread_fn)
			continue;
		W.atomic++;
		resume_irq(&descs[i]);
		W.atomic--;
	}
	run_irqs();
	if (s2idle_ops && s2idle_ops->restore)
		s2idle_ops->restore();
	run_notifies();
	return true;
}

static const char *outcome(void)
{
	return W.resumed ? "resumed" : W.asleep ? "asleep" : "?";
}
static const char *irq_state(unsigned int irq)
{
	static char s[120];
	struct irq_desc *d = &descs[irq];

	s[0] = 0;
	addf(s, sizeof(s), "%s%s%s%s%s%sdepth=%u",
	     irqd_is_wakeup_armed(&d->irq_data) ? "armed " : "",
	     d->istate & IRQS_SUSPENDED ? "suspended " : "",
	     irqd_irq_disabled(&d->irq_data) ? "disabled " : "",
	     d->irq_data.state & IRQD_IRQ_MASKED ? "masked " : "",
	     d->istate & IRQS_PENDING ? "pending " : "",
	     d->latched || d->due ? "latched " : "", d->depth);
	return s;
}
static void check_clean(void)
{
	check("no misuse", "", W.bad);
	checki("_EVT always gets pin 20", 0, FW.bad_arg);
	checki("the wake list lock is free", 0, acpi_gpio_wake_events_lock.locked);
	checki("back in process context", 0, W.atomic);
}

#include "cases.c"
#include "cases-race.c"
#include "cases-gate.c"

int main(void)
{
	housekeeping();
	wakeups();
	races();
	gating();
	printf("DONE\t%d\n", checks);
	return 0;
}
