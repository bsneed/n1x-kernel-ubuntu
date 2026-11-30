# Suspend-to-idle that sleeps through the EC's housekeeping (patches/ubuntu/0004)

What `patches/ubuntu/0004` changes so that an N1x laptop stays in suspend-to-idle when its
embedded controller (EC) reports an event, and resumes only when the firmware asks for a wake. It
is in kernel 7.3.0-n1x8. **Status:** built, and tested against a model of the kernel (below); not
yet run on a P16.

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

On x86 the same design works because `drivers/acpi/sleep.c` gives suspend-to-idle a `->wake()`
callback (`acpi_s2idle_wake()`): when the EC's interrupt wakes the CPU, it runs the EC's event
handlers while still suspended, waits for the `Notify` handlers, and resumes only if one of them
reported a wakeup. arm64 doesn't build `sleep.c` (no `ACPI_SYSTEM_POWER_STATES_SUPPORT`), nothing
else sets suspend-to-idle ops there, and `s2idle_loop()` resumes on any wakeup interrupt.

The workaround so far was `gpiolib_acpi.ignore_wake=NVDA9221:00@20`: the EC's IRQ is no wakeup
source, the laptop stays asleep (180 s, 177 s of it in the deepest state), but opening the lid no
longer wakes it. **Remove that parameter on 7.3.0-n1x8**; `scripts/check.sh` warns while it is
there.

## What 0004 does

Four pieces, from the bottom up:

- **kernel/irq: `clear_wake_irq_pending()`.** A wakeup interrupt that fires while suspended is
  disabled and marked pending (`irq_pm_handle_wakeup()`), so that `rearm_wake_irq()` and resume
  replay it. For an edge interrupt that replay is a new wakeup at once: after handling the event,
  rearming would wake the laptop again, for ever. This forgets the pending trigger, under the
  descriptor's lock, if the interrupt is one that fired and hasn't been rearmed (the condition
  `rearm_wake_irq()` itself checks). No kernel API does that. x86 doesn't need it: its SCI is level
  triggered, and the resend code drops a level interrupt's pending bit.
- **gpiolib-acpi: `acpi_gpio_s2idle_dispatch()` and `acpi_gpio_s2idle_rearm()`.** ACPI GPIO events
  whose IRQ is a wakeup source go on one list (a mutex orders it against
  `acpi_gpiochip_free_interrupts()`). Dispatch, for each of them whose IRQ fired: forget the
  trigger, cancel the system wakeup it signalled (`pm_system_cancel_wakeup()`), run its handler,
  the same one the threaded IRQ handler runs (`_EVT(pin)`, `_Exx` or `_Lxx`). Rearm clears those
  IRQs from the wakeup record (`pm_wakeup_clear()`) and rearms them. It knows nothing about the
  P16: no device or pin is named.
- **ACPI: `acpi_s2idle_set_wakeup()`.** `acpi_pm_wakeup_event()` (lid opened, power button
  `Notify(0x02)`, battery below its alarm) and device wake notifications are system wakeups only
  while `acpi_s2idle_wakeup()` is true. `sleep.c` makes it true during suspend-to-idle on x86;
  without `sleep.c` it was a stub that always returned false, so those events were recorded and
  ignored. Now the platform's `->prepare()` and `->restore()` set and clear it, as `sleep.c` does.
- **power_wrap: the suspend-to-idle ops.** `->wake()` is `acpi_s2idle_wake()` for GPIO events:
  1. no wakeup pending: keep sleeping;
  2. no ACPI GPIO event fired: resume ("unrelated": the keyboard, the power button key);
  3. handle the events (dispatch), then let the `Notify` handlers they queued run
     (`acpi_os_wait_events_complete()`);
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
  and resume replays the event once, as before.
- **A wakeup flag, not a count.** Comparing the wakeup event count before and after `_EVT` would
  also count `power_supply_changed()`, which holds a wakeup source until its work has run (on a
  workqueue that isn't frozen), so every battery update would wake the laptop. The ACPI flag
  reports exactly what x86 reports.

## Which machines

0004 changes nothing on other machines:

| Machine | What happens |
|---|---|
| x86 | `power_wrap` isn't built (arm64 only); `sleep.c` owns the s2idle ops and `acpi_s2idle_wakeup()`, unchanged. |
| arm64 ACPI without `power_wrap` | No s2idle ops; `acpi_s2idle_wakeup()` stays false. |
| GB10 desktops (DGX Spark, Ascent GX10) | Same platform id (MT8901) but no `NVDA0200`: `pwrap_s2idle_init()` registers nothing. |
| N1x laptops | The ops are registered (MT8901 and `NVDA0200`). |
| N1x laptop with `gpiolib_acpi.ignore_wake=NVDA9221:00@20` | The EC's IRQ is no wakeup source and on no list: `->wake()` resumes on any wakeup, as before 0004. The lid still doesn't wake it. |

On an N1x laptop one thing changes besides the EC's events: a lid opened or a power button
`Notify` while the system is going to sleep (after `->prepare()`) now aborts the suspend, as on
x86.

## Watching it decide

```sh
echo 1 | sudo tee /sys/power/pm_debug_messages
systemctl suspend
# ... wait, then open the lid
journalctl -k -b | grep -E 'Triggering wakeup|ACPI GPIO|suspend-to-idle'
```

An EC event that it slept through:

```
PM: Triggering wakeup from IRQ 72
Handling ACPI GPIO event IRQ 72 (pin 20)
Rearming ACPI GPIO event IRQ 72 for wakeup
```

Opening the lid ends with `Wakeup after ACPI GPIO events`; the keyboard or the power button key
with `Wakeup unrelated to ACPI GPIO events`. At boot `mtk_pwrap` logs "suspend-to-idle
resumes for wakeups only, not for every EC event" when it registers the ops.

To check on the laptop (n1x8, without `ignore_wake`): suspend with the lid open and closed, on AC
and on battery, for several minutes. It must stay asleep (`Rearming ...` lines, no resume) and
resume on opening the lid, the keyboard and the power button.

## Tests

`tests/t-ec-s2idle.sh` applies 0004 to the fixtures and runs its functions in
`tests/ec-s2idle/harness.c`, against a model of the IRQ core (`mt-eint` masking, edge latching,
the resend), the PM core's wakeup accounting, `s2idle_loop()` and the P16's firmware: housekeeping
sleeps, lid, power button and low battery resume, the keyboard alone or with an EC event resumes,
an EC event during `_EVT` is kept and handled once, a wakeup event before the first sleep,
`ignore_wake`, the GB10 and other platforms, the GPIO controller going away. Mutants of the patch
(the trigger forgotten after `_EVT`, no wakeup cancelled, no flag, no flush, no gate, no rearm,
...) each fail it.

## Not known, and limits

- On the P16 itself: whether the EC's line is quiet while `_EVT` runs or comes back at once, how
  often the EC sends housekeeping events while asleep, and what that costs in battery.
- The PM core records at most two wakeup IRQs. If two ACPI GPIO wakeup events and a third source
  fire in one sleep, the third isn't counted by the PM core (that is so without 0004 too), and
  `->wake()` can go back to sleep with that source's IRQ disabled until resume. The P16 has one
  such event.
- An EC event during the last steps of the suspend itself, before `s2idle_loop()`, aborts the
  suspend as before 0004 (as on x86).
- Upstream would rather see this as a generic arm64 ACPI s2idle `->wake()`, not in a vendor
  platform driver. That is a larger change; this is the smallest one that stays on the N1x laptops.

Drop it when upstream (or Omarchy) handles ACPI GPIO events during suspend-to-idle on arm64, or the
N1x firmware stops raising the EC's wake-capable event for housekeeping.
