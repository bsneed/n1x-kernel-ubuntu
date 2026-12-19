# Suspend-to-idle that sleeps through the EC's housekeeping (patches/ubuntu/0004)

What `patches/ubuntu/0004` changes so that an N1x laptop stays in suspend-to-idle when its
embedded controller (EC) reports an event, and resumes only when the firmware asks for a wake. It
applies to Canonical's `linux-nvidia-bos` 7.0.0-2027.28 (upstream 7.0.14), the base of this
packaging; it was first written for kernel.org 7.3 with Omarchy's patches (PR #5, reviewed in
[docs/reviews/2026-11-30-ec-s2idle-wake-*](reviews/), which describe that version), and
[ported](#the-port-to-canonicals-kernel) with one change. **Status:** compiled against Canonical's
config, and tested against a model of the kernel (below); not run on a P16 with either kernel, so
whether suspend-to-idle now holds on the laptop is not known.

## What goes wrong

On the ASUS ProArt P16 H7607BA (BIOS 305, 7.3.0-n1x7) every suspend-to-idle ends 4 to 5 seconds
after it starts, on AC and on battery, lid open or closed. logind suspends again about 27 s later,
and so on for as long as the laptop is left alone:

```
PM: Triggering wakeup from IRQ 72
```

IRQ 72 is `mt-eint` 20, "ACPI:Event": the EC's event line, `GpioInt (Edge, ActiveLow,
ExclusiveAndWake)` on pin 20 of the GPIO controller `NVDA9221:00` (`\_SB.GIO0._AEI`). The firmware
handles it in `\_SB.GIO0._EVT`. Traced in AML, the wake above is:

```
IRQ 72 -> \_SB.GIO0._EVT(0x14) -> FFA0.ERST(), Sleep(100), FFA0.EWAK()
       -> \_SB.EC0.QEVT(0xFB) -> Notify(\_TZ.THZ0, 0x81)
```

a thermal update. The EC raises the line for every event, housekeeping included. When it wants
the laptop awake, the firmware says so: `EWAK` sends `Notify(PWRB, 0x02)` when the EC reports a
wake reason, and a lid change ends in a `Notify` on the ACPI lid (`PNP0C0D`, which works on BIOS
305), which wakes the system when the lid opens.

Canonical's 7.0.0-2027-nvidia-bos does the same on that P16 (rtx24's journal, read on
2026-12-18): in a boot without the workaround below, every suspend, three "deep" and one
suspend-to-idle, each started by closing the lid, ended 4 to 5 s after it started; in the next
boot, with it, three suspend-to-idle lasted 1 min 40 s, 4 min 40 s and 36 min. The wake IRQ isn't
in that journal (`pm_debug_messages` was off), so that it was IRQ 72 there too is inferred, not
seen.

The same `_AEI` declares a second wake-capable event (BIOS 300 tables; on BIOS 305 Canonical's
kernel requests it too: `mt-eint 95 Edge ACPI:Event` in rtx24's `/proc/interrupts`):

| Pin | `_EVT` does | What 0004 does with it |
|---|---|---|
| 0x14 (20) | the EC's events, above | handles it while suspended; resumes only if it reported a wakeup |
| 0x5F (95) | `Notify(\_SB.PCI6.RP0.NVM, 1)`: a device check on the NVMe's root port, which queues ACPI hotplug work | never handles it while suspended: it resumes, and its `_EVT` runs once after resume |

The EC's query methods (`SSDT2`) notify `BAT0`, `AC0`, `THZ0`, `THRM`, `FAN0` and `PWRB` with 0x80
or 0x81, `LCD0` with 0x86 or 0x87 (`BRTN`, from the brightness queries), `ATKD` with 0xFF, and
`PWRB` with 0x02 (`EWAK`). None of them is a bus check, device check or eject request (0x00, 0x01,
0x03), so no EC event queues hotplug work. The only such `Notify` in the tables is pin 0x5F's.

On x86 the same design works because `drivers/acpi/sleep.c` gives suspend-to-idle a `->wake()`
callback (`acpi_s2idle_wake()`): when the EC's GPE wakes the CPU, it runs the EC's event handlers
while still suspended, waits for the `Notify` handlers, and resumes only if one of them reported a
wakeup; any other GPE resumes. Its `->begin()` and `->end()` hold `acpi_scan_lock` across the
suspend. arm64 doesn't build `sleep.c` (no `ACPI_SYSTEM_POWER_STATES_SUPPORT`), nothing else sets
suspend-to-idle ops there, and `s2idle_loop()` resumes on any wakeup interrupt. Canonical's
`power_wrap` sets no suspend-to-idle ops either; its `power_wrap_lps0.c` only sends the LPS0 `_DSM`
notifications (screen off, entry, exit, screen on) from its `suspend_noirq` and `resume_noirq`
callbacks, which the firmware uses to arm the EC's lid wake.

The workaround so far was `gpiolib_acpi.ignore_wake=NVDA9221:00@20`: the EC's IRQ is no wakeup
source, the laptop stays asleep (180 s, 177 s of it in the deepest state), but opening the lid no
longer wakes it. **Remove that parameter with the first kernel that has 0004**; `scripts/check.sh`
warns while it is there. On rtx24 it is in `/etc/default/grub.d/95-n1x-ec-ignore-wake.cfg`.

## What 0004 does

Five pieces, from the bottom up:

- **genirq: `irq_pm_handle_wakeup()` clears `IRQS_REPLAY`.** When the IRQ core resends a pending
  edge interrupt, it sets `IRQS_REPLAY` and won't resend it again until a flow handler has handed
  it to its actions (`irq_can_handle_actions()` clears the flag). A resend that lands on an armed
  wakeup interrupt goes to `irq_pm_handle_wakeup()` instead, which marks it pending again but left
  the flag set: neither a rearm nor resume would replay it, and the event was lost until the device
  triggered again. On the P16 that resend comes from rearming the EC's IRQ after an EC event came
  during `_EVT`, if `mt-eint`'s chained handler passes on edges of a masked line. It is taken as a
  wakeup that nothing handles in two ways:
  - another wakeup, such as the keyboard, comes before `ksoftirqd` runs the resend tasklet:
    `->wake()` resumes for it, and the tasklet runs during resume (`dpm_resume_noirq()` waits for
    async work), while the IRQ is still armed, because `resume_device_irqs()` comes later;
  - another ACPI GPIO event (pin 0x5F) fires after the resend was taken: `->wake()` resumes
    without handling anything.

  Either way resume wouldn't run that EC event's `_EVT`. The keyboard case needs no second ACPI
  GPIO event, so the change doesn't depend on pin 0x5F. On every machine it affects only an
  interrupt whose resend was taken as a wakeup: it is replayed later instead of being lost. The
  harness has both cases.
- **kernel/irq: `clear_wake_irq_pending()`.** A wakeup interrupt that fires while suspended is
  disabled and marked pending (`irq_pm_handle_wakeup()`), so that `rearm_wake_irq()` and resume
  replay it. For an edge interrupt that replay is a new wakeup at once: after handling the event,
  rearming would wake the laptop again, for ever. This forgets the pending trigger, under the
  descriptor's lock, if the interrupt is one that fired and hasn't been rearmed (the condition
  `rearm_wake_irq()` itself checks). No kernel API does that. x86 doesn't need it: its SCI is level
  triggered, and the resend code drops a level interrupt's pending bit.
- **gpiolib-acpi: `acpi_gpio_s2idle_has_event()`, `acpi_gpio_s2idle_dispatch()` and
  `acpi_gpio_s2idle_rearm()`.** ACPI GPIO events whose IRQ is a wakeup source go on one list (a
  mutex orders it against `acpi_gpiochip_free_interrupts()`). The caller names the one event it may
  handle in suspend by its controller's device name and pin, as `gpiolib_acpi.ignore_wake` does;
  gpiolib knows no device or pin. `has_event` says whether that event is on the list. `dispatch`
  handles it only if its IRQ fired and no other event's IRQ on the list did: forget the trigger,
  cancel the system wakeup it signalled (`pm_system_cancel_wakeup()`), run its handler, the same one
  the threaded IRQ handler runs (`_EVT(pin)`, `_Exx` or `_Lxx`). If another event fired, it handles
  nothing: every trigger stays pending, and resume runs each `_EVT` once. Which IRQs fired is read
  from their wakeup state (set, no longer armed); one that fires after that read signals a wakeup
  of its own that nothing cancels. `rearm` clears the handled IRQ from the wakeup record
  (`pm_wakeup_clear()`) and rearms it.
- **ACPI: `acpi_s2idle_set_wakeup()`.** `acpi_pm_wakeup_event()` (lid opened, power button
  `Notify(0x02)`, battery below its alarm) and device wake notifications are system wakeups only
  while `acpi_s2idle_wakeup()` is true. `sleep.c` makes it true during suspend-to-idle on x86;
  without `sleep.c` it was a stub that always returned false, so those events were recorded and
  ignored. Now the platform's `->prepare()` and `->restore()` set and clear it, as `sleep.c` does.
- **power_wrap: the suspend-to-idle ops.** `pwrap_s2idle_init()`, called last in probe (after
  the LPS0 notifications are set up), registers them on MT8901 (`PLID` 2) machines that have
  `NVDA0200` I2C controllers: the N1x laptops, not the GB10 desktops, which report the same
  platform id. They name the EC's line, `NVDA9221:00` pin 20.
  - `->begin()` checks that it is a wake event. It can't be checked at probe: a built-in GPIO
    controller requests its ACPI events in `late_initcall_sync`, after `power_wrap` probes. If it
    isn't (`ignore_wake`, or an N1x laptop that wires its EC elsewhere), `mtk_pwrap` logs once
    "NVDA9221:00 pin 20 is no ACPI GPIO wake event: suspend-to-idle resumes on any wakeup", and
    the ops do nothing: no lock, no flag, `->wake()` is `pm_wakeup_pending()`. Suspend works as
    without them.
  - If it is, `->begin()` takes `acpi_scan_lock` and `->end()` releases it, as `sleep.c` does:
    hotplug work a `Notify` queues during the suspend runs after the devices resumed.
  - `->wake()` is `acpi_s2idle_wake()` for the EC's line:
    1. no wakeup pending: keep sleeping;
    2. the EC's event not handled (it didn't fire, or another ACPI GPIO event fired too): resume
       (the keyboard, the power button key, pin 0x5F);
    3. else let the `Notify` handlers its `_EVT` queued run (`acpi_os_wait_events_complete()`);
    4. a wakeup pending now (the lid, the power button `Notify`, a low battery, or another source
       that fired meanwhile): resume;
    5. else rearm and keep sleeping.

### Why this order

- **The trigger is forgotten before `_EVT` runs, not after.** While `_EVT` runs the line is
  masked (`mt-eint`'s `irq_disable` masks it), the same as outside of suspend, where
  `IRQF_ONESHOT` keeps it masked while the threaded handler runs `_EVT`. An EC event that comes
  meanwhile is latched by the controller, or read by its chained handler and marked pending; either
  way it is taken when the IRQ is rearmed (a new wakeup, which `->wake()` handles the same way) or
  on resume. Forgetting the trigger after `_EVT` would forget that one.
- **If `->wake()` resumes after handling an event, resume doesn't run that event's `_EVT` again**:
  its trigger is gone. If `->wake()` resumes without handling one (step 2), nothing was forgotten,
  and resume replays each event once, as before.
- **One event per wakeup, and only the EC's.** x86 handles only the EC's GPE in suspend. Pin 0x5F
  is a reason to resume, and its hotplug work must not run while devices are suspended. Handling
  at most one event also keeps the wakeup accounting whole: the PM core records at most two wakeup
  IRQs, and a third source that fires then raises no wakeup of its own. Two events cancelled in one
  pass could put the laptop back to sleep with that source's IRQ disabled; now, if two ACPI GPIO
  events fire, nothing is cancelled and it resumes.
- **A wakeup flag, not a count.** Comparing the wakeup event count before and after `_EVT` would
  also count `power_supply_changed()`, which holds a wakeup source until its work has run (on a
  workqueue that isn't frozen), so every battery update would wake the laptop. The ACPI flag
  reports exactly what x86 reports.

### `acpi_scan_lock` across the suspend

The suspending task holds it from `->begin()` (before devices suspend) to `->end()` (after they
resumed), as on x86. A deadlock needs something the suspend or resume path waits for to take the
lock. In Canonical's 7.0.0-2027.28 (the same as in 7.3 with Omarchy's patches), its takers are
`scan.c`'s hotplug (`acpi_device_hotplug()`,
on `kacpi_hotplug_wq`) and boot paths, `acpi_scan_clear_dep_fn()` (async work after a probe calls
`acpi_dev_clear_dependencies()`), `acpiphp`'s and `dock`'s sysfs eject,
`acpi_scan_hotplug_enabled()` (the `/sys/firmware/acpi/hotplug/*/enabled` store), `sleep.c` and
the table-load work. On the N1x laptops:

- The sysfs writers can't run while the lock is held: user space is frozen from before `->begin()`
  to after `->end()`.
- `power_wrap`, the FF-A EC driver (`nvidia-ffa-ec`), `mt-eint`, i2c-hid, the mt65xx I2C driver,
  pciehp, USB4 and NVIDIA's 620.73.04 open module call none of them (searched in Canonical's tree,
  and earlier in the n1x7 tree and the module source).
- `Notify` handlers, which `->wake()` flushes, only queue hotplug work; nothing on the suspend path
  flushes `kacpi_hotplug_wq`.
- Probing, the only source of `acpi_dev_clear_dependencies()` on these machines (gpiolib, I2C
  adapters, the battery), is blocked from `dpm_prepare()` to `dpm_complete()`.
- One window remains, shared with x86 since it began to hold the lock: a probe still running when
  `->begin()` takes it could queue `acpi_scan_clear_dep_fn()` before `dpm_prepare()` waits for
  async work. That work then waits for the lock, and `dpm_prepare()` -> `wait_for_device_probe()`
  -> `async_synchronize_full()` waits for the work, for ever: a suspend started during boot
  enumeration could hang, and the laptop looks as if it went to sleep and never wakes.

## Which machines

| Machine | What happens |
|---|---|
| x86 | `power_wrap` isn't built (arm64 only); `sleep.c` owns the s2idle ops and `acpi_s2idle_wakeup()`, unchanged. The genirq change applies (below). |
| arm64 ACPI without `power_wrap` | No s2idle ops; `acpi_s2idle_wakeup()` stays false. |
| GB10 desktops (DGX Spark, Ascent GX10) | Same platform id (MT8901) but no `NVDA0200`: `pwrap_s2idle_init()` registers nothing. |
| N1x laptop in "deep" sleep | Canonical's kernel defaults to "deep" (PSCI `SYSTEM_SUSPEND`), which never runs the suspend-to-idle ops: 0004 changes nothing there. It acts only once suspend-to-idle is chosen (below). |
| N1x laptops | The ops are registered (MT8901 and `NVDA0200`). |
| N1x laptop with `gpiolib_acpi.ignore_wake=NVDA9221:00@20`, or with the EC elsewhere | The line is no wake event: the ops do nothing, and suspend works as before 0004 (with `ignore_wake`, the lid still doesn't wake it). |

Everywhere: an interrupt whose resend was taken as a wakeup is replayed later instead of being lost
(genirq). On an N1x laptop with the EC's line one more thing changes: a lid opened or a power
button `Notify` while the system is going to sleep (after `->prepare()`) now aborts the suspend, as
on x86.

## Watching it decide

Canonical's kernel suspends to "deep" by default (`/sys/power/mem_sleep` reads `s2idle [deep]`
on rtx24): choose suspend-to-idle first, for one boot by writing it there, or for good with
`mem_sleep_default=s2idle` on the kernel command line.

```sh
echo s2idle | sudo tee /sys/power/mem_sleep
echo 1 | sudo tee /sys/power/pm_debug_messages
systemctl suspend
# ... wait, then open the lid
journalctl -k -b | grep -E 'Triggering wakeup|ACPI GPIO|EC|suspend-to-idle'
```

An EC event that it slept through:

```
PM: Triggering wakeup from IRQ 72
Handling ACPI GPIO event IRQ 72 (pin 20)
Rearming ACPI GPIO event IRQ 72 for wakeup
```

Opening the lid ends with `Wakeup after an EC event`; the keyboard or the power button key with
`Wakeup not from the EC's event alone`, and pin 0x5F with `ACPI GPIO event IRQ <n> (pin 95) is a
wakeup` before that. At boot `mtk_pwrap` logs "suspend-to-idle sleeps through the events of the EC
on NVDA9221:00 pin 20" when it registers the ops.

To check on the laptop (the first kernel with 0004, in suspend-to-idle, without `ignore_wake`), in
stages, each only after the one before held. Run the long ones with `/sys/power/pm_debug_messages` on and a persistent journal
(`Storage=persistent` in `journald.conf`), so a resume that never comes leaves the last decision
on disk for `journalctl -k -b -1`:

1. Suspend with the lid open and closed, on AC and on battery, for several minutes. It must stay
   asleep (`Rearming ...` lines, no resume) and resume on opening the lid, the keyboard and the
   power button.
2. Suspend with the lid closed for 15-30 minutes, then open the lid. The log must show several
   handled EC events (`Rearming ...` lines) before `Wakeup after an EC event`.
3. The same for a few hours.
4. Overnight on battery, lid closed. Note the battery drop and how many EC events were handled.

Whether pin 0x5F is requested shows in `/sys/kernel/debug/gpio` (`NVDA9221:00` line 95) or as a
second "ACPI:Event" in `/proc/interrupts`.

**Rollback**, if it doesn't wake or misbehaves: boot Canonical's own 7.0.0-2027-nvidia-bos entry,
or add `gpiolib_acpi.ignore_wake=NVDA9221:00@20` to the command line, or go back to "deep". With
that parameter the EC's line is no wake event and 0004's suspend-to-idle ops do nothing: suspend
behaves as on Canonical's kernel with the same parameter (the lid doesn't wake it).

## The port to Canonical's kernel

PR #5 wrote 0004 for kernel.org 7.3 with Omarchy's patches, whose `power_wrap` is a different
version from Canonical's (`drivers/soc/mediatek/power_wrap/` in both). On Canonical's
7.0.0-2027.28:

- `kernel/irq/pm.c` and `drivers/acpi/device_pm.c` are byte for byte 7.3's. The hunks to them,
  `drivers/acpi/internal.h`, `drivers/gpio/gpiolib-acpi-core.c`, `include/linux/acpi.h`,
  `include/linux/interrupt.h`, the `power_wrap` Makefile and `power_wrap.h` apply as they were,
  at other line numbers. What the harness models of the IRQ core (`handle_level_irq()`,
  `irq_can_handle_pm()`, `irq_can_handle_actions()`, `check_irq_resend()`, `mt-eint`'s chip), the
  PM core (`s2idle_loop()`, `pm_wakeup_pending()`, `pm_system_irq_wakeup()`, `pm_wakeup_clear()`,
  `pm_system_cancel_wakeup()`) and `struct platform_s2idle_ops` reads the same in 7.0.14.
- Canonical's `power_wrap` has neither Omarchy's `pwrap_is_n1x_laptop()` (its 1115) nor
  `pwrap_default_s2idle()` (its 1113), which the 7.3 version called from probe. So
  `pwrap_s2idle_init()` lost its `n1x_laptop` argument and asks `acpi_dev_present("NVDA0200",
  NULL, -1)` itself, as `pwrap_is_n1x_laptop()` does, and probe calls it after
  `pwrap_lps0_init()`. The same machines get the ops. No other patch is needed under 0004.
- Without Omarchy's 1113, Canonical's kernel suspends to "deep" by default, where 0004 does
  nothing; see [Watching it decide](#watching-it-decide).
- Canonical's PSCI suspend ops have no `->begin()`, so the suspend-to-idle `->begin()` that takes
  its place in `platform_suspend_begin()` skips nothing (on 7.3.6 that question doesn't arise:
  suspend-to-idle no longer calls the suspend ops' `->begin()` at all).

## Tests

`tests/t-ec-s2idle.sh` applies 0004 to the fixtures (unmodified copies of Canonical's
`kernel/irq/pm.c`, `drivers/acpi/device_pm.c`, `drivers/gpio/gpiolib-acpi-core.c` and the
`power_wrap` files it changes, in `tests/fixtures/linux-nvidia-bos-7.0.0-2027.28/`) and runs its
functions in
`tests/ec-s2idle/harness.c`, against a model of the IRQ core (`handle_level_irq()`, which `mt-eint`
sets for every line, on edge-typed lines: mask and ack first; `mt-eint` masking, edge latching, the
resend keyed on the trigger type), the PM core's wakeup accounting, `s2idle_loop()` and the P16's
firmware with both wake events, `acpi_scan_lock` and the hotplug work: housekeeping sleeps; lid,
power button and low battery resume; the keyboard alone or with an EC event resumes; an EC event
during `_EVT` is kept and handled once, also when the rearm's resend is delivered during a resume
for the keyboard; pin 0x5F alone, with the EC, with the EC and the keyboard (three orders), during
the EC's `_EVT`, and after a replayed EC wakeup resumes with each `_EVT` once and its hotplug work
after the devices resumed; a wakeup event before the first sleep;
`ignore_wake`, the EC on another controller, the GB10 (no `NVDA0200`) and other platforms, the GPIO
controller going away. Mutants of the patch (the trigger forgotten after `_EVT`, no wakeup cancelled, no flag,
no flush, no gate, no rearm, another event serviced, the wrong line matched, no lock, `IRQS_REPLAY`
kept, ...) each fail it.

## Not known, and limits

- On the P16 itself: whether the EC's line is quiet while `_EVT` runs or comes back at once, how
  often the EC sends housekeeping events while asleep, and what that costs in battery.
- 0004 runs the EC's `_EVT` (`FFA0.ERST()`, `Sleep(100)`, `FFA0.EWAK()` and the query's `Notify`
  handlers) between `power_wrap`'s LPS0 entry (`suspend_noirq`) and exit (`resume_noirq`), on
  every housekeeping event: possibly dozens of times in a long sleep. No earlier kernel did that
  on this firmware; before 0004 `_EVT` ran only after LPS0 exit, and with `ignore_wake` not during
  the sleep at all. x86 does the same with its EC. Whether the firmware keeps the lid wake armed
  through it is what the staged check above is for. If an EC (FF-A) call wedges inside `->wake()`,
  the suspending task never leaves `s2idle_loop()`, and the lid and power button report through
  that same EC: only a forced power-off recovers. The FF-A EC driver bounds its retries (10 ms),
  but not a call stuck in the secure world.
- Nothing here explains why "deep" also ended 4 to 5 s in on Canonical's kernel; Omarchy's 1113
  says PSCI `SYSTEM_SUSPEND` returns at once on the MT8901 firmware. 0004 doesn't touch "deep".
- Seen on 2026-12-01, not caused by 0004: a P16 on BIOS 305 running the unpatched 7.3.0-n1x7 with
  `gpiolib_acpi.ignore_wake=NVDA9221:00@20` didn't wake from a ~14.5 h suspend-to-idle. Key
  presses were ignored; a short press of the power button cold-booted it. The next boot's kernel
  log carried a firmware BERT record with a MediaTek vendor section, and the NVIDIA GPU's GSP
  firmware failed to start until one more reboot. The cause is unknown. Whether servicing EC
  events during the sleep (0004) changes it is one of the things the overnight run is for.
- `acpi_gpio_wake_irq_triggered()` reads a wake IRQ as fired when its wakeup is set and it is no
  longer armed. `suspend_device_irqs()` never arms nested-thread IRQs (GPIO controllers on
  sleeping buses, such as I2C expanders), so if any ACPI GPIO wake event sits on such a
  controller, it reads as fired for the whole suspend and every EC event resumes, as before 0004.
  That fails safe, and the P16 can't hit it: BIOS 300 declares one `_AEI`, `GIO0`'s, on
  `mt-eint` (MMIO).
  Before sending this upstream, ask the IRQ core instead (`IRQS_SUSPENDED` and wakeup set, under
  `desc->lock`, as `clear_wake_irq_pending()` does) and add a harness case.
- What triggers pin 0x5F on BIOS 305, and how often (it is requested there; it had fired 0 times
  on rtx24 when read).
- An EC event during the last steps of the suspend itself, before `s2idle_loop()`, aborts the
  suspend as before 0004 (as on x86).
- Upstream would rather see this as a generic arm64 ACPI s2idle `->wake()`, not in a vendor
  platform driver. That is a larger change; this is the smallest one that stays on the N1x laptops.
  The genirq change stands on its own.

Drop it when upstream (or Canonical) handles ACPI GPIO events during suspend-to-idle on arm64, or
the N1x firmware stops raising the EC's wake-capable event for housekeeping.
