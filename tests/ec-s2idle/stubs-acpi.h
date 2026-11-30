/* SPDX-License-Identifier: GPL-2.0-only */
/*
 * n1x-kernel-ubuntu - ACPI, the GPIO library and the ProArt P16's firmware, faked for
 * tests/ec-s2idle/harness.c.
 *
 * The firmware: \_SB.GIO0._EVT(0x14) takes one event off the EC's queue. While more are queued
 * the EC asserts its event line again, which is an edge on IRQ 72 while _EVT still runs. What the
 * event does is its Notify, queued for kacpi_notify_wq (acpi_os_execute(OSL_NOTIFY_HANDLER)):
 *   EV_THERMAL      Notify(\_TZ.THZ0, 0x81): acpi_thermal queues a check on its freezable
 *                   workqueue, which runs after resume
 *   EV_LID_OPEN     Notify(LID0, 0x80): button.c's acpi_lid_notify(), lid open:
 *                   acpi_pm_wakeup_event(lid)
 *   EV_LID_CLOSE    Notify(LID0, 0x80), lid closed: no wakeup event
 *   EV_PWRB_WAKE    Notify(PWRB, 0x02): button.c's acpi_button_notify(): acpi_pm_wakeup_event()
 *   EV_BATTERY      Notify(BAT0, 0x80): battery.c updates, power_supply_changed(): pm_stay_awake()
 *   EV_BATTERY_LOW  the same, below the alarm level: battery.c's acpi_pm_wakeup_event() too
 */
enum ec_event { EV_THERMAL = 1, EV_LID_OPEN, EV_LID_CLOSE, EV_PWRB_WAKE, EV_BATTERY, EV_BATTERY_LOW };
#define EC_IRQ	72
#define EC_PIN	20
#define KBD_IRQ	93

static struct device lid_dev = { "PNP0C0D:00", true }, pwrb_dev = { "PNP0C0C:00", true };
static struct device bat_dev = { "PNP0C0A:00", true }, psy_dev = { "BAT0", true };

static struct fw {
	int queue[16], nqueue;		/* the EC's events, oldest first */
	int notifies[16], nnotifies;	/* queued Notify handlers */
	int evt_asleep, evt_awake;	/* _EVT runs while suspended / after resume */
	int bad_arg;			/* _EVT runs with another argument than pin 20 */
	int thermal_checks;		/* acpi_thermal checks queued for after resume */
	int pending_seen;		/* the edge _EVT made was kept (pending or latched) */
	int kbd_irqs;			/* the keyboard's handler ran */
} FW;

static void ec_queue(int ev)
{
	FW.queue[FW.nqueue++] = ev;
}

static void run_notifies(void)
{
	for (int i = 0; i < FW.nnotifies; i++) {
		switch (FW.notifies[i]) {
		case EV_THERMAL:
			FW.thermal_checks++;
			break;
		case EV_LID_OPEN:
			acpi_pm_wakeup_event(&lid_dev);
			break;
		case EV_LID_CLOSE:
			break;
		case EV_PWRB_WAKE:
			acpi_pm_wakeup_event(&pwrb_dev);
			break;
		case EV_BATTERY_LOW:
			acpi_pm_wakeup_event(&bat_dev);
			pm_stay_awake(&psy_dev);
			break;
		case EV_BATTERY:
			pm_stay_awake(&psy_dev);
			break;
		}
	}
	FW.nnotifies = 0;
}

static void acpi_os_wait_events_complete(void)
{
	if (W.atomic)
		bad("acpi_os_wait_events_complete in atomic context");
	run_notifies();
}

/* \_SB.GIO0._EVT(Arg0) */
static void fw_evt(unsigned long long arg)
{
	int ev;

	if (W.atomic)
		bad("AML runs in atomic context");
	if (arg != EC_PIN)
		FW.bad_arg++;
	if (W.resumed)
		FW.evt_awake++;
	else
		FW.evt_asleep++;
	if (!FW.nqueue)
		return;
	ev = FW.queue[0];
	memmove(FW.queue, FW.queue + 1, --FW.nqueue * sizeof(FW.queue[0]));
	if (FW.nqueue) {
		edge(EC_IRQ);
		if (descs[EC_IRQ].istate & IRQS_PENDING || descs[EC_IRQ].latched)
			FW.pending_seen++;
	}
	FW.notifies[FW.nnotifies++] = ev;
}

static acpi_status acpi_execute_simple_method(acpi_handle h, char *path, unsigned long long arg)
{
	(void)h, (void)path;
	fw_evt(arg);
	return AE_OK;
}
static acpi_status acpi_evaluate_object(acpi_handle h, char *path, void *args, void *buf)
{
	(void)h, (void)path, (void)args, (void)buf;
	fw_evt(EC_PIN);
	return AE_OK;
}

/* The built-in keyboard's i2c-hid interrupt, as far as wakeup goes */
static irqreturn_t kbd_irq(int irq, void *dev)
{
	(void)irq, (void)dev;
	FW.kbd_irqs++;
	return IRQ_HANDLED;
}

/* --- the GPIO library around gpiolib-acpi-core.c --------------------------------------------- */
struct acpi_connection_info {
	int unused;
};
struct gpio_desc {
	int unused;
};
struct gpio_chip {
	struct device *parent;
	int (*to_irq)(struct gpio_chip *gc, unsigned int offset);
};
#define ACPI_HANDLE(dev) ((acpi_handle)(dev))
static void *acpi_gpio_chip_data;
static void acpi_gpio_chip_dh(acpi_handle handle, void *data) { (void)handle, (void)data; }
static acpi_status acpi_get_data(acpi_handle h, void (*dh)(acpi_handle, void *), void **data)
{
	(void)h, (void)dh;
	*data = acpi_gpio_chip_data;
	return acpi_gpio_chip_data ? AE_OK : AE_NOT_FOUND;
}
static void acpi_gpio_remove_from_deferred_list(struct list_head *l) { (void)l; }
static int acpi_gpio_need_run_edge_events_on_boot(void) { return 0; }
static int gpiod_get_raw_value_cansleep(struct gpio_desc *d) { (void)d; return 1; }
static void gpiochip_unlock_as_irq(struct gpio_chip *gc, unsigned int pin) { (void)gc, (void)pin; }
static void gpiochip_free_own_desc(struct gpio_desc *d) { (void)d; }
static void kfree(void *p) { free(p); }

/* --- power_wrap ------------------------------------------------------------------------------ */
#define PWRAP_PLID_MT8901 0x2
struct pwrap_driver_data {
	struct device *dev;
	unsigned long long plid;
};
