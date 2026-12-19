// SPDX-License-Identifier: GPL-2.0-only
/*
 * n1x-kernel-ubuntu - harness.c's scenarios of the P16's second wake-capable ACPI GPIO event,
 * pin 0x5F (_EVT: Notify(\_SB.PCI6.RP0.NVM, 1), a device check whose hotplug work takes
 * acpi_scan_lock), alone and with the EC's, and of an N1x laptop whose EC line isn't
 * NVDA9221:00 pin 20. Included by harness.c.
 */

#define NVM_WAKEUP "ACPI GPIO event IRQ 147 (pin 95) is a wakeup"

static void nvm_evts(int asleep, int awake)
{
	char w[32], g[32];

	snprintf(w, sizeof(w), "%d asleep, %d after resume", asleep, awake);
	snprintf(g, sizeof(g), "%d asleep, %d after resume", FW.nvm_asleep, FW.nvm_awake);
	check("_EVT(0x5F) runs", w, g);
}

/* Pin 0x5F's device check ran once, after the devices resumed, and the lock is free again */
static void check_device_check(void)
{
	checki("device check work ran once, devices resumed", 1, FW.hotplug_resumed);
	checki("acpi_scan_lock released", 0, acpi_scan_lock.locked);
}

static int count_logged(const char *line)
{
	char l[200];
	int n = 0;

	snprintf(l, sizeof(l), "%s|", line);
	for (const char *p = W.log; (p = strstr(p, l)); p += strlen(l))
		n++;
	return n;
}

static void other_events(void)
{
	static const int three[][3] = { { EC_IRQ, NVM_IRQ, KBD_IRQ }, { KBD_IRQ, EC_IRQ, NVM_IRQ },
					{ NVM_IRQ, KBD_IRQ, EC_IRQ } };

	begin("pin 0x5F alone", LAPTOP);
	SLEEPS({ NVM_IRQ });
	suspend();
	check("resumes", "resumed", outcome());
	evts(0, 0);
	nvm_evts(0, 1);
	check_device_check();
	check("IRQ 147 after resume", "depth=0", irq_state(NVM_IRQ));
	check_logged(NVM_WAKEUP, true);
	check_logged(UNRELATED, true);
	check_logged(HANDLED, false);
	check_clean();

	for (int order = 0; order < 2; order++) {
		begin(order ? "pin 0x5F and EC thermal event in one sleep" :
		      "EC thermal event and pin 0x5F in one sleep", LAPTOP);
		ec_queue(EV_THERMAL);
		if (order)
			SLEEPS({ NVM_IRQ, EC_IRQ });
		else
			SLEEPS({ EC_IRQ, NVM_IRQ });
		suspend();
		check("resumes", "resumed", outcome());
		evts(0, 1);
		nvm_evts(0, 1);
		checki("thermal check queued once", 1, FW.thermal_checks);
		check_device_check();
		check("IRQ 72 after resume", "depth=0", irq_state(EC_IRQ));
		check_logged(NVM_WAKEUP, true);
		check_logged(UNRELATED, true);
		check_logged(HANDLED, false);
		check_clean();
	}

	for (int i = 0; i < 3; i++) {
		char n[160];

		snprintf(n, sizeof(n), "IRQs %d, %d and %d (EC, pin 0x5F, keyboard) in one sleep",
			 three[i][0], three[i][1], three[i][2]);
		begin(n, LAPTOP);
		ec_queue(EV_THERMAL);
		SLEEPS({ three[i][0], three[i][1], three[i][2] });
		suspend();
		check("resumes", "resumed", outcome());
		evts(0, 1);
		nvm_evts(0, 1);
		checki("keyboard handled after resume: no wakeup lost", 1, FW.kbd_irqs);
		check_device_check();
		check_logged(HANDLED, false);
		check_clean();
	}

	begin("pin 0x5F fires while the EC's _EVT runs", LAPTOP);
	ec_queue(EV_THERMAL);
	FW.nvm_during_ec = true;
	SLEEPS({ EC_IRQ });
	suspend();
	check("resumes", "resumed", outcome());
	evts(1, 0);
	nvm_evts(0, 1);
	checki("thermal check queued once", 1, FW.thermal_checks);
	check_device_check();
	check("IRQ 72 after resume, nothing replayed", "depth=0", irq_state(EC_IRQ));
	check_logged(HANDLED, true);
	check_logged(AFTER, true);
	check_clean();

	for (int v = 0; v < 2; v++) {
		char n[160];

		/* The EC's rearm replays the second edge as a wakeup; then pin 0x5F fires */
		snprintf(n, sizeof(n), "two EC thermal events, the second %s, then pin 0x5F", via[v]);
		begin(n, LAPTOP);
		WI.chained_sees_masked = v;
		ec_queue(EV_THERMAL);
		ec_queue(EV_THERMAL);
		SLEEPS({ EC_IRQ });
		late_irq = NVM_IRQ;
		late_at_wake = 2;
		suspend();
		check("resumes", "resumed", outcome());
		evts(1, 1);
		nvm_evts(0, 1);
		checki("both thermal events handled", 2, FW.thermal_checks);
		check_device_check();
		check("IRQ 72 after resume", "depth=0", irq_state(EC_IRQ));
		check_clean();

		/*
		 * The same replay, then no other event: the next EC event is handled asleep, and
		 * the lid's edge during its _EVT (through irq_can_handle_actions() when the chained
		 * handler passes it on) is replayed by the rearm, so the lid resumes
		 */
		snprintf(n, sizeof(n), "EC thermal, thermal, lid opened, each edge %s", via[v]);
		begin(n, LAPTOP);
		WI.chained_sees_masked = v;
		ec_queue(EV_THERMAL);
		ec_queue(EV_THERMAL);
		ec_queue(EV_LID_OPEN);
		SLEEPS({ EC_IRQ });
		suspend();
		check("resumes on the lid", "resumed", outcome());
		evts(3, 0);
		checki("both thermal events handled", 2, FW.thermal_checks);
		checki("lid wakeup", 1, lid_dev.events);
		check("IRQ 72 after resume", "depth=0", irq_state(EC_IRQ));
		check_clean();
	}

	begin("pin 0x5F first in _AEI, EC thermal event", (struct opts){ .nvm_first = true });
	ec_queue(EV_THERMAL);
	SLEEPS({ EC_IRQ });
	suspend();
	check("stays asleep", "asleep", outcome());
	evts(1, 0);
	nvm_evts(0, 0);
	check("IRQ 72 rearmed", "armed depth=0", irq_state(EC_IRQ));
	check_clean();

	begin("pin 0x5F first in _AEI, pin 0x5F fires", (struct opts){ .nvm_first = true });
	SLEEPS({ NVM_IRQ });
	suspend();
	check("resumes", "resumed", outcome());
	nvm_evts(0, 1);
	check_device_check();
	check_clean();

	begin("pin 0x5F no wakeup source (enable_irq_wake fails), EC thermal event",
	      (struct opts){ .wake_err_irq = NVM_IRQ });
	ec_queue(EV_THERMAL);
	SLEEPS({ EC_IRQ });
	suspend();
	check("stays asleep", "asleep", outcome());
	evts(1, 0);
	check("IRQ 72 rearmed", "armed depth=0", irq_state(EC_IRQ));
	check_logged(NVM_WAKEUP, false);
	check_clean();
}

/* AC5 / R1-01: the EC's line isn't found, so suspend works as without the ops */
static void not_found(void)
{
	begin("EC line not on NVDA9221:00 pin 20", (struct opts){ .gio = "NVDA9221:01" });
	checki("s2idle ops registered", 1, s2idle_ops != NULL);
	checki("the EC's line not found", 0, acpi_gpio_s2idle_has_event("NVDA9221:00", 20));
	ec_queue(EV_LID_OPEN);
	SLEEPS({ EC_IRQ });
	suspend();
	check("the EC event resumes, as without 0004", "resumed", outcome());
	evts(0, 1);
	checki("->wake() calls: as pm_wakeup_pending()", 2, W.wakes);
	checki("system wakeups: the EC IRQ's only (the lid's, after resume, stays soft)", 1,
	       W.abort_suspend);
	checki("... and is recorded", 1, lid_dev.events);
	checki("ACPI wakeups never hard", 0, acpi_s2idle_wakeup());
	checki("acpi_scan_lock never taken", 0, scan_lock_idle || acpi_scan_lock.locked);
	check_logged(NOT_FOUND, true);
	check_logged(UNRELATED, false);
	check_logged(HANDLED, false);
	check_clean();

	ec_queue(EV_THERMAL);
	SLEEPS({ EC_IRQ });
	slept = 0;
	suspend();
	check("a second suspend resumes too", "resumed", outcome());
	evts(0, 2);
	checki("said once", 1, count_logged(NOT_FOUND));
	check_clean();

	begin("EC line not found, nothing pending", (struct opts){ .gio = "NVDA9221:01" });
	SLEEPS({ KBD_IRQ });
	suspend();
	check("sleeps until the keyboard", "resumed", outcome());
	checki("went idle once", 1, W.sleeps);
	check_clean();
}
