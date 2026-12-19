# Testing 0004 (suspend-to-idle that sleeps through the EC's housekeeping)

How to watch `patches/ubuntu/0004` decide on the laptop, the staged check it still needs there,
how to roll back, and what the harness in `tests/` covers. What the patch does and why is in
[ec-s2idle-wake.md](ec-s2idle-wake.md).

## Watching it decide

Canonical's kernel suspends to "deep" by default (`/sys/power/mem_sleep` reads `s2idle [deep]`
on rtx24), and so should ours, which has Canonical's config: choose suspend-to-idle first, for one
boot by writing it there, or for good with `mem_sleep_default=s2idle` on the kernel command line.
0004 also does nothing while `gpiolib_acpi.ignore_wake=NVDA9221:00@20` is set (the EC's line is
then no wake event), so the parameter has to be off for the test; see the staged check below.

```sh
echo s2idle | sudo tee /sys/power/mem_sleep
echo 1 | sudo tee /sys/power/pm_debug_messages
systemctl suspend
# ... wait, then open the lid
journalctl -k -b | grep -E 'Triggering wakeup|ACPI GPIO|EC|suspend-to-idle'
```

An EC event that it slept through, where `<n>` is the EC line's Linux IRQ: the `mt-eint 20 ...
ACPI:Event` line of `/proc/interrupts` (69 on rtx24 under Canonical's kernel; 72 on 7.3.0-n1x7,
where the problem was first logged):

```
PM: Triggering wakeup from IRQ <n>
Handling ACPI GPIO event IRQ <n> (pin 20)
Rearming ACPI GPIO event IRQ <n> for wakeup
```

Opening the lid ends with `Wakeup after an EC event`; the keyboard or the power button key with
`Wakeup not from the EC's event alone`, and pin 0x5F with `ACPI GPIO event IRQ <n> (pin 95) is a
wakeup` before that. At boot `mtk_pwrap` logs "suspend-to-idle sleeps through the events of the EC
on NVDA9221:00 pin 20" when it registers the ops, on every N1x laptop, `ignore_wake` or not: the
line only means the ops are registered. With `ignore_wake` set it also logs "NVDA9221:00 pin 20
is no ACPI GPIO wake event: suspend-to-idle resumes on any wakeup", once per boot, at the first
suspend-to-idle; 0004 is then inactive.

## The staged check on the laptop

Run it on the first kernel with 0004, in suspend-to-idle, with `ignore_wake` off for the test
only. GRUB gives every kernel the same command line, so taking the parameter off takes it off
Canonical's kernel too, which then wakes 4–5 s into every suspend again; and "deep", the default,
isn't 0004's to fix. On rtx24 the parameter is in `/etc/default/grub.d/95-n1x-ec-ignore-wake.cfg`
(GRUB reads `*.cfg` there): rename it to `95-n1x-ec-ignore-wake.cfg.off` and run
`sudo update-grub` for the test, and rename it back and run `sudo update-grub` again afterwards,
before booting Canonical's kernel or going back to "deep". `scripts/check.sh` warns while it is
off.

Go in stages, each only after the one before held. Run the long ones with
`/sys/power/pm_debug_messages` on and a persistent journal (`Storage=persistent` in
`journald.conf`), so a resume that never comes leaves the last decision on disk for
`journalctl -k -b -1`:

1. Suspend with the lid open and closed, on AC and on battery, for several minutes. It must stay
   asleep (`Rearming ...` lines, no resume) and resume on opening the lid, the keyboard and the
   power button.
2. Suspend with the lid closed for 15-30 minutes, then open the lid. The log must show several
   handled EC events (`Rearming ...` lines) before `Wakeup after an EC event`.
3. The same for a few hours.
4. Overnight on battery, lid closed. Note the battery drop and how many EC events were handled.

Whether pin 0x5F is requested shows in `/sys/kernel/debug/gpio` (`NVDA9221:00` line 95) or as a
second "ACPI:Event" in `/proc/interrupts`.

Even if every stage holds, the parameter stays for Canonical's kernel and for "deep": it can go
for good only once no kernel that is booted needs it ([TODO.md](../TODO.md)).

**Rollback**, if it doesn't wake or misbehaves: boot Canonical's own 7.0.0-2027-nvidia-bos entry
(with the parameter back), or put `gpiolib_acpi.ignore_wake=NVDA9221:00@20` back on the command
line, or go back to "deep". With that parameter the EC's line is no wake event and 0004's
suspend-to-idle ops do nothing: suspend behaves as on Canonical's kernel with the same parameter
(the lid doesn't wake it).

## Tests

`tests/t-ec-s2idle.sh` applies 0004 to the fixtures (unmodified copies of Canonical's
`kernel/irq/pm.c`, `drivers/acpi/device_pm.c`, `drivers/gpio/gpiolib-acpi-core.c` and the
`power_wrap` files it changes, in `tests/fixtures/linux-nvidia-bos-7.0.0-2027.28/`) and runs its
functions in `tests/ec-s2idle/harness.c`, against a model of the IRQ core (`handle_level_irq()`,
which `mt-eint` sets for every line, on edge-typed lines: mask and ack first; `mt-eint` masking,
edge latching, the resend keyed on the trigger type), the PM core's wakeup accounting,
`s2idle_loop()` and the P16's firmware with both wake events, `acpi_scan_lock` and the hotplug
work. The harness numbers the EC's line IRQ 72, as on 7.3. Cases:

- housekeeping sleeps; lid, power button and low battery resume; the keyboard alone or with an
  EC event resumes;
- an EC event during `_EVT` is kept and handled once, also when the rearm's resend is delivered
  during a resume for the keyboard;
- pin 0x5F alone, with the EC, with the EC and the keyboard (three orders), during the EC's
  `_EVT`, and after a replayed EC wakeup resumes with each `_EVT` once and its hotplug work after
  the devices resumed;
- a wakeup event before the first sleep;
- `ignore_wake`, the EC on another controller, the GB10 (no `NVDA0200`) and other platforms, the
  GPIO controller going away.

Mutants of the patch (the trigger forgotten after `_EVT`, no wakeup cancelled, no flag, no flush,
no gate, no rearm, another event serviced, the wrong line matched, no lock, `IRQS_REPLAY` kept,
...) each fail it.
