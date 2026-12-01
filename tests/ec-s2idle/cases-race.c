// SPDX-License-Identifier: GPL-2.0-only
/*
 * n1x-kernel-ubuntu - harness.c's scenarios of AC5: an EC event that arrives while _EVT runs,
 * events before the first sleep, and clear_wake_irq_pending() on its own. Included by harness.c.
 */

static const char *const via[] = { "latched while masked", "read by the chained handler" };

static void races(void)
{
	for (int v = 0; v < 2; v++) {
		char n[160];

		/* The second event's edge comes while the first one's _EVT runs */
		snprintf(n, sizeof(n), "two EC thermal events, the second %s", via[v]);
		begin(n, LAPTOP);
		WI.chained_sees_masked = v;
		ec_queue(EV_THERMAL);
		ec_queue(EV_THERMAL);
		SLEEPS({ EC_IRQ });
		suspend();
		check("stays asleep", "asleep", outcome());
		checki("the second edge was kept while _EVT ran", 1, FW.pending_seen);
		evts(2, 0);
		checki("both handled", 2, FW.thermal_checks);
		checki("woke twice, slept once", 1, W.sleeps);
		checki("->wake() calls", 3, W.wakes);
		check("IRQ 72 rearmed", "armed depth=0", irq_state(EC_IRQ));
		check_clean();

		/* The first event is a wakeup: the second one runs once, after resume */
		snprintf(n, sizeof(n), "EC lid opened, then a thermal event %s", via[v]);
		begin(n, LAPTOP);
		WI.chained_sees_masked = v;
		ec_queue(EV_LID_OPEN);
		ec_queue(EV_THERMAL);
		SLEEPS({ EC_IRQ });
		suspend();
		check("resumes", "resumed", outcome());
		evts(1, 1);
		checki("the thermal event handled", 1, FW.thermal_checks);
		checki("the threaded handler ran once", 1, descs[EC_IRQ].threads);
		check("IRQ 72 after resume", "depth=0", irq_state(EC_IRQ));
		check_clean();
	}

	/*
	 * R2-01: the rearm resends the second event's edge (the chained handler passed it on during
	 * _EVT), but ksoftirqd hasn't run the resend tasklet when the keyboard wakes the system.
	 * ->wake() resumes for the keyboard; the resend then runs during resume, with IRQ 72 still
	 * armed, and is taken as a wakeup. Resume must still replay it: no pin 0x5F needed.
	 */
	begin("two EC thermal events, the rearm's resend held, then the keyboard", LAPTOP);
	WI.chained_sees_masked = true;
	ec_queue(EV_THERMAL);
	ec_queue(EV_THERMAL);
	SLEEPS({ EC_IRQ });
	hold_irq = EC_IRQ;
	hold_at_wake = 2;
	late_irq = KBD_IRQ;
	late_at_wake = 2;
	suspend();
	check("resumes", "resumed", outcome());
	checki("->wake() calls", 3, W.wakes);
	evts(1, 1);
	checki("both thermal events handled", 2, FW.thermal_checks);
	checki("the EC's queue drained", 0, FW.nqueue);
	checki("the keyboard's handler ran", 1, FW.kbd_irqs);
	check("IRQ 72 after resume", "depth=0", irq_state(EC_IRQ));
	check_clean();

	begin("EC thermal event before the first sleep", LAPTOP);
	ec_queue(EV_THERMAL);
	noirq_irqs[0] = EC_IRQ;
	suspend();
	check("stays asleep", "asleep", outcome());
	evts(1, 0);
	checki("never went idle before it was handled", 0, W.sleeps);
	checki("->wake() calls", 1, W.wakes);
	check("IRQ 72 rearmed", "armed depth=0", irq_state(EC_IRQ));
	check_clean();

	begin("EC lid opened before the first sleep", LAPTOP);
	ec_queue(EV_LID_OPEN);
	noirq_irqs[0] = EC_IRQ;
	suspend();
	check("resumes", "resumed", outcome());
	evts(1, 0);
	checki("never went idle", 0, W.sleeps);
	check_clean();

	begin("nothing pending before the first sleep", LAPTOP);
	SLEEPS({ KBD_IRQ });
	suspend();
	check("resumes", "resumed", outcome());
	checki("first ->wake() slept, second resumed", 2, W.wakes);
	checki("went idle once", 1, W.sleeps);
	evts(0, 0);
	check_logged(UNRELATED, true);
	check_clean();

	begin("two suspends in a row", LAPTOP);
	ec_queue(EV_THERMAL);
	SLEEPS({ EC_IRQ }, { KBD_IRQ });
	suspend();
	ec_queue(EV_LID_OPEN);
	SLEEPS({ EC_IRQ });
	slept = 0;
	suspend();
	check("the second resumes on the lid", "resumed", outcome());
	evts(2, 0);
	checki("keyboard handled once", 1, FW.kbd_irqs);
	checki("lid wakeup", 1, lid_dev.events);
	check("IRQ 72 after resume", "depth=0", irq_state(EC_IRQ));
	check_clean();

	/* clear_wake_irq_pending() on its own; IRQ 10 is requested, not a wakeup source */
	begin("clear_wake_irq_pending", LAPTOP);
	request_threaded_irq(10, NULL, kbd_irq, IRQF_ONESHOT | IRQF_TRIGGER_FALLING, "other", &W);
	checki("not suspended: false", 0, clear_wake_irq_pending(EC_IRQ));
	checki("no such IRQ: false", 0, clear_wake_irq_pending(NR_IRQS));
	suspend_device_irqs();
	descs[10].istate |= IRQS_PENDING;
	check("not a wakeup IRQ: suspended with a trigger", "suspended disabled masked pending depth=1",
	      irq_state(10));
	checki("not a wakeup IRQ: false", 0, clear_wake_irq_pending(10));
	checki("... and its pending bit is left alone", IRQS_PENDING, descs[10].istate & IRQS_PENDING);
	descs[EC_IRQ].istate |= IRQS_PENDING;
	checki("armed, not triggered: false", 0, clear_wake_irq_pending(EC_IRQ));
	checki("... and its pending bit is left alone", IRQS_PENDING, descs[EC_IRQ].istate & IRQS_PENDING);
	descs[EC_IRQ].istate &= ~IRQS_PENDING;
	edge(EC_IRQ);
	check("triggered: disabled, pending", "suspended disabled masked pending depth=1", irq_state(EC_IRQ));
	checki("triggered: true", 1, clear_wake_irq_pending(EC_IRQ));
	check("... the trigger forgotten, still disabled", "suspended disabled masked depth=1",
	      irq_state(EC_IRQ));
	checki("again: still true (not rearmed)", 1, clear_wake_irq_pending(EC_IRQ));
	rearm_wake_irq(EC_IRQ);
	run_irqs();
	check("rearmed: nothing replayed", "armed depth=0", irq_state(EC_IRQ));
	checki("rearmed: false", 0, clear_wake_irq_pending(EC_IRQ));
	checki("the system wakeup is counted once", 1, W.abort_suspend);
	check_clean();

	/* check_irq_resend() keys on the trigger type, not on the flow handler */
	begin("resume of a suspended IRQ with a trigger", LAPTOP);
	request_threaded_irq(10, NULL, kbd_irq, IRQF_ONESHOT | IRQF_TRIGGER_FALLING, "edge", &W);
	request_threaded_irq(11, NULL, kbd_irq, IRQF_ONESHOT | IRQF_TRIGGER_LOW, "level", &W);
	suspend_device_irqs();
	descs[10].istate |= IRQS_PENDING;
	descs[11].istate |= IRQS_PENDING;
	resume_irq(&descs[10]);
	resume_irq(&descs[11]);
	check("edge: replayed", "latched depth=0", irq_state(10));
	check("level: dropped (the line, still active, triggers again)", "depth=0", irq_state(11));
	run_irqs();
	checki("edge: its handler ran", 1, descs[10].threads);
	check_clean();
}
