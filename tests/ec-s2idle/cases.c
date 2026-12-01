// SPDX-License-Identifier: GPL-2.0-only
/*
 * n1x-kernel-ubuntu - harness.c's scenarios: one system suspend each, with the EC events queued
 * and the IRQs that fire in each sleep. Included by harness.c.
 */

/* SLEEPS({72}, {93}): IRQ 72 fires in the first sleep, IRQ 93 in the second, then nothing */
#define SLEEPS(...) do {							\
		int s_[][4] = { __VA_ARGS__ };					\
		nsleeps = sizeof(s_) / sizeof(s_[0]);				\
		memcpy(sleep_irqs, s_, sizeof(s_));				\
	} while (0)
#define LAPTOP ((struct opts){ 0 })

static bool logged(const char *line)
{
	char l[200];

	snprintf(l, sizeof(l), "%s|", line);
	return strstr(W.log, l);
}
static void check_logged(const char *line, bool want)
{
	char n[220];

	snprintf(n, sizeof(n), "log %s \"%s\"", want ? "has" : "lacks", line);
	checki(n, want, logged(line));
}
#define HANDLED "Handling ACPI GPIO event IRQ 72 (pin 20)"
#define REARMED "Rearming ACPI GPIO event IRQ 72 for wakeup"
#define UNRELATED "Wakeup not from the EC's event alone"
#define AFTER "Wakeup after an EC event"
#define NOT_FOUND "NVDA9221:00 pin 20 is no ACPI GPIO wake event: suspend-to-idle resumes on any wakeup"

static const char *wakeup_irqs(void)
{
	static char s[32];

	snprintf(s, sizeof(s), "%u %u", W.wakeup_irq[0], W.wakeup_irq[1]);
	return s;
}

static void evts(int asleep, int awake)
{
	char w[32], g[32];

	snprintf(w, sizeof(w), "%d asleep, %d after resume", asleep, awake);
	snprintf(g, sizeof(g), "%d asleep, %d after resume", FW.evt_asleep, FW.evt_awake);
	check("_EVT runs", w, g);
}

/* AC1: housekeeping goes back to sleep, and nothing of it is replayed or lost */
static void housekeeping(void)
{
	static const int kinds[] = { EV_THERMAL, EV_BATTERY, EV_LID_CLOSE };
	static const char *const names[] = { "EC thermal event", "EC battery update", "EC lid closed" };

	for (int i = 0; i < 3; i++) {
		begin(names[i], LAPTOP);
		ec_queue(kinds[i]);
		SLEEPS({ EC_IRQ });
		suspend();
		check("stays asleep", "asleep", outcome());
		evts(1, 0);
		checki("CPUs went idle again after it", 1, W.sleeps);
		checki("->wake() calls", 2, W.wakes);
		check("IRQ 72 rearmed, nothing to replay", "armed depth=0", irq_state(EC_IRQ));
		checki("its system wakeup cancelled", 0, W.abort_suspend);
		check("wakeup IRQ record cleared", "0 0", wakeup_irqs());
		check_logged("Triggering wakeup from IRQ 72", true);
		check_logged(HANDLED, true);
		check_logged(REARMED, true);
		check_logged(AFTER, false);
		checki("acpi_scan_lock held while _EVT ran", 1, FW.scan_lock_in_evt);
		checki("... and while it sleeps", 1, acpi_scan_lock.locked);
		if (kinds[i] == EV_BATTERY)
			checki("a power supply event in progress, no wakeup", 1, W.in_progress);
		check_clean();
	}

	begin("EC thermal event, then the keyboard", LAPTOP);
	ec_queue(EV_THERMAL);
	SLEEPS({ EC_IRQ }, { KBD_IRQ });
	suspend();
	check("resumes", "resumed", outcome());
	evts(1, 0);
	checki("thermal check queued once, for after resume", 1, FW.thermal_checks);
	checki("keyboard handled after resume", 1, FW.kbd_irqs);
	checki("slept twice", 2, W.sleeps);
	check("IRQ 72 after resume", "depth=0", irq_state(EC_IRQ));
	check_logged(UNRELATED, true);
	check_clean();

	begin("three EC thermal events in a row", LAPTOP);
	ec_queue(EV_THERMAL);
	ec_queue(EV_THERMAL);
	ec_queue(EV_THERMAL);
	SLEEPS({ EC_IRQ });
	suspend();
	check("stays asleep", "asleep", outcome());
	evts(3, 0);
	checki("each one handled once", 3, FW.thermal_checks);
	checki("the EC's queue is empty", 0, FW.nqueue);
	check("IRQ 72 rearmed", "armed depth=0", irq_state(EC_IRQ));
	check_clean();
}

/* AC2, AC3: wakeups resume; _EVT runs once */
static void wakeups(void)
{
	static const int kinds[] = { EV_LID_OPEN, EV_PWRB_WAKE, EV_BATTERY_LOW };
	static const char *const names[] = { "EC lid opened", "EC power button wake (Notify 0x02)",
					     "EC battery below its alarm" };
	struct device *devs[] = { &lid_dev, &pwrb_dev, &bat_dev };

	for (int i = 0; i < 3; i++) {
		begin(names[i], LAPTOP);
		ec_queue(kinds[i]);
		SLEEPS({ EC_IRQ });
		suspend();
		check("resumes", "resumed", outcome());
		evts(1, 0);
		checki("the device reported its wakeup", 1, devs[i]->events);
		check("IRQ 72 after resume, nothing replayed", "depth=0", irq_state(EC_IRQ));
		check_logged(HANDLED, true);
		check_logged(AFTER, true);
		check_logged(REARMED, false);
		checki("acpi_scan_lock released by ->end()", 0, acpi_scan_lock.locked);
		check_clean();
	}

	begin("EC lid opened, its wakeup disabled in sysfs", LAPTOP);
	lid_dev.wakeup = false;
	ec_queue(EV_LID_OPEN);
	SLEEPS({ EC_IRQ });
	suspend();
	check("stays asleep", "asleep", outcome());
	evts(1, 0);
	check_clean();

	begin("keyboard", LAPTOP);
	SLEEPS({ KBD_IRQ });
	suspend();
	check("resumes", "resumed", outcome());
	evts(0, 0);
	checki("keyboard handled after resume", 1, FW.kbd_irqs);
	checki("->wake() calls", 2, W.wakes);
	check_logged(UNRELATED, true);
	check_logged(HANDLED, false);
	check_clean();

	for (int order = 0; order < 2; order++) {
		begin(order ? "keyboard and EC thermal event in one sleep" :
		      "EC thermal event and keyboard in one sleep", LAPTOP);
		ec_queue(EV_THERMAL);
		if (order)
			SLEEPS({ KBD_IRQ, EC_IRQ });
		else
			SLEEPS({ EC_IRQ, KBD_IRQ });
		suspend();
		check("resumes", "resumed", outcome());
		evts(1, 0);
		checki("keyboard handled after resume", 1, FW.kbd_irqs);
		check("IRQ 72 after resume", "depth=0", irq_state(EC_IRQ));
		check_logged(AFTER, true);
		check_clean();
	}
}
