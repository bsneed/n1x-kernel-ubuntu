// SPDX-License-Identifier: GPL-2.0-only
/*
 * n1x-kernel-ubuntu - harness.c's scenarios of AC4 (which machines get the s2idle ops, and what
 * the others and the ignore_wake workaround see), the ACPI wakeup flag, and the wake list across
 * request and free of the event IRQs. Included by harness.c.
 */

static void stock(const char *name, struct opts o)
{
	begin(name, o);
	checki("no s2idle ops", 0, s2idle_ops != NULL);
	ec_queue(EV_THERMAL);
	SLEEPS({ EC_IRQ });
	suspend();
	check("the EC event resumes, as without 0004", "resumed", outcome());
	evts(0, 1);
	checki("ACPI wakeups stay soft", 0, acpi_s2idle_wakeup());
	check_clean();
}

static void gating(void)
{
	begin("N1x laptop", LAPTOP);
	checki("s2idle ops registered", 1, s2idle_ops == &pwrap_s2idle_ops);
	checki("... with prepare, wake and restore only", 1, s2idle_ops->prepare && s2idle_ops->wake &&
	       s2idle_ops->restore && !s2idle_ops->begin && !s2idle_ops->prepare_late &&
	       !s2idle_ops->check && !s2idle_ops->restore_early && !s2idle_ops->end);
	checki("the EC event is on the wake list", 1, list_count(&acpi_gpio_wake_events));
	checki("ACPI wakeups soft before suspend", 0, acpi_s2idle_wakeup());
	acpi_pm_wakeup_event(&lid_dev);
	checki("... a lid event then is no system wakeup", 0, W.abort_suspend);
	checki("... but is recorded", 1, lid_dev.events);
	s2idle_ops->prepare();
	checki("ACPI wakeups hard after ->prepare()", 1, acpi_s2idle_wakeup());
	acpi_pm_wakeup_event(&lid_dev);
	checki("... a lid event then is a system wakeup", 1, W.abort_suspend);
	FW.notifies[FW.nnotifies++] = EV_PWRB_WAKE;
	s2idle_ops->restore();
	checki("->restore() lets queued Notify handlers run first", 1, pwrb_dev.events);
	checki("... and wakeups are soft again", 0, acpi_s2idle_wakeup());
	check_clean();

	stock("GB10 desktop (no NVDA0200)", (struct opts){ .desktop = true });
	stock("another platform id", (struct opts){ .plid = 0x5 });
	stock("another platform id, no NVDA0200", (struct opts){ .plid = 0x5, .desktop = true });

	begin("gpiolib_acpi.ignore_wake=NVDA9221:00@20", (struct opts){ .not_wake = true });
	checki("s2idle ops registered", 1, s2idle_ops != NULL);
	checki("nothing on the wake list", 0, list_count(&acpi_gpio_wake_events));
	ec_queue(EV_THERMAL);
	SLEEPS({ EC_IRQ }, { KBD_IRQ });
	suspend();
	check("the EC event alone doesn't wake; the keyboard does", "resumed", outcome());
	checki("one sleep was enough for the EC", 2, W.sleeps);
	evts(0, 1);
	check_logged(UNRELATED, true);
	check_logged(HANDLED, false);
	check_clean();

	begin("ignore_wake, lid opened", (struct opts){ .not_wake = true });
	ec_queue(EV_LID_OPEN);
	SLEEPS({ EC_IRQ });
	suspend();
	check("does not wake (the workaround's known cost)", "asleep", outcome());
	evts(0, 0);
	check_clean();

	begin("EC event IRQ request fails", (struct opts){ .request_err = -16 });
	checki("nothing on the wake list", 0, list_count(&acpi_gpio_wake_events));
	checki("not requested", 0, ec_event->irq_requested);
	checki("dispatch finds nothing", 0, acpi_gpio_s2idle_dispatch());
	check_clean();

	begin("GPIO controller removed", LAPTOP);
	acpi_gpiochip_free_interrupts(&gio0);
	checki("off the wake list", 0, list_count(&acpi_gpio_wake_events));
	checki("its IRQ freed", 0, descs[EC_IRQ].thread_fn != NULL);
	checki("its IRQ no wakeup source", 0, irqd_is_wakeup_set(&descs[EC_IRQ].irq_data));
	checki("dispatch finds nothing", 0, acpi_gpio_s2idle_dispatch());
	acpi_gpio_s2idle_rearm();
	check_clean();
	free(gio0_acpi);

	begin("dispatch and rearm with nothing triggered", LAPTOP);
	suspend_device_irqs();
	checki("dispatch: 0", 0, acpi_gpio_s2idle_dispatch());
	acpi_gpio_s2idle_rearm();
	check("IRQ 72 untouched", "armed depth=0", irq_state(EC_IRQ));
	check_logged(REARMED, false);
	evts(0, 0);
	check_clean();
}
