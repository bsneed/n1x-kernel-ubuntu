# Resolutions: suspend-to-idle EC wakeup filter, exit gate (2026-11-30)

How each finding of [2026-11-30-ec-s2idle-wake-exit-gate.md](2026-11-30-ec-s2idle-wake-exit-gate.md)
(the exit gate, of `1de5537`, which passed) was resolved on branch `bsneed/n1x-ec-s2idle-wake`
(PR #5). Every resolution is in the docs, TODO.md or 0004's header text. The kernel code in 0004
(everything from its first `diff --git`) is unchanged, so the debs already built from it stand.

| ID | Severity | Resolution | Commit |
|---|---|---|---|
| G-01 | Minor | Fixed in the docs. `docs/ec-s2idle-wake.md`'s "Not known, and limits" and TODO.md now say that 0004 runs the EC's `_EVT` between power_wrap's LPS0 entry and exit on every housekeeping event, which no earlier kernel did on this firmware, and that an EC call wedging in `->wake()` would need a forced power-off. The short hardware check is replaced by a staged one: minutes (lid, keyboard, power button, AC and battery), then lid-open after 15-30 minutes asleep with several handled events (`Rearming ...` lines), then a few hours, then overnight on battery; the long runs with `/sys/power/pm_debug_messages` on and a persistent journal. The rollback is stated: boot the 7.3.0-n1x7 entry, or add `gpiolib_acpi.ignore_wake=NVDA9221:00@20`, with which 0004's ops do nothing. Both also record, as an open observation not caused by 0004, the unpatched n1x7 kernel with `ignore_wake` failing to wake from a ~14.5 h suspend-to-idle on BIOS 305 on 2026-12-01 (BERT record with a MediaTek vendor section on the next boot, GSP firmware failing to start until one more reboot); the overnight run is to show whether 0004 changes it. The reviewer's suggestion to record DRIPS residency is left out of the plan: the reviewer made it conditional on power_wrap or `/sys/kernel/debug` exposing it, and that hasn't been established; the battery drop and the count of handled events are recorded instead. | a30a483, df08dee |
| G-02 | Nit | Documented and recorded as a todo, not fixed in code. The header's gpiolib-acpi paragraph and the doc's "Not known, and limits" say that `acpi_gpio_wake_irq_triggered()` reads a wake IRQ that `suspend_device_irqs()` never arms (nested-thread IRQs, such as an I2C GPIO expander's) as fired for the whole suspend, so on such a machine every EC event resumes. TODO.md adds, before sending 0004 upstream: ask the IRQ core instead (`IRQS_SUSPENDED` and wakeup set, under `desc->lock`) and add a harness case with a never-armed wake IRQ. Not changed in code now because it fails safe (the result is n1x7's behaviour), it can't occur on the only supported machine (BIOS 300's one `_AEI` is `GIO0`'s, on the MMIO `mt-eint`), and a code change would invalidate the reviewed and built kernel. | f502a26 |
| G-03 | Nit | Fixed. The header and the doc now say what the window does: the queued `acpi_scan_clear_dep_fn()` waits for the lock while `dpm_prepare()` -> `wait_for_device_probe()` -> `async_synchronize_full()` waits for it, so a suspend started during boot enumeration could hang; x86 has the same window. | 6e0e265 |

`df08dee` repairs a30a483, which cut two existing TODO items (the BIOS 305 pin 0x5F check and the
upstream report) by mistake; with both, TODO.md says what the G-01 row describes.

## Verification

All of these ran on spark1 on `6e0e265` (this record and the exit-gate report are documents only),
from a `git archive` copy.

- **Suite:** `bash tests/run.sh` gave 1389 passed, 0 failed, 3 skipped, the same as the exit gate's
  run at `1de5537`. The skips are shellcheck of the DKMS scripts, because the host has none.
- **shellcheck as CI runs it:** shellcheck 0.9.0 in `ubuntu:24.04` on
  `scripts/*.sh tests/*.sh nvidia-dkms/postinst nvidia-dkms/prerm nvidia-dkms/postrm`. Exit 0, no
  output.
- **Kernel code unchanged:** `sed -n '/^diff --git/,$p'` of 0004 hashes to sha256
  `2f41de814b712f45e1b9fb745f63447d758326e89452af44d6d5fa3b546317c7` at `1de5537` and at
  `6e0e265`. The header still wraps at 72 columns (apart from the subject line, as before).
- **Apply:** `patch -p1 --forward --batch --fuzz=0` of the final 0004 on a copy of the n1x7 build
  tree's (`0fb0086`) touched files. Exit 0, all 10 files, no `.rej` or `.orig`.
- The debs were not rebuilt: the kernel code is unchanged.

## Not verified

- Nothing ran on a P16. G-01's staged check is the hardware test still to do.
