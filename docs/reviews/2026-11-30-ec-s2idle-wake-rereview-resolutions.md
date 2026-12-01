# Resolutions: suspend-to-idle EC wakeup filter, re-review (2026-11-30)

How each finding of [2026-11-30-ec-s2idle-wake-rereview.md](2026-11-30-ec-s2idle-wake-rereview.md)
(R2, of `014fe28`) was resolved on branch `bsneed/n1x-ec-s2idle-wake` (PR #5). Neither finding is
in the kernel code, and the kernel code in 0004 (everything from its first `diff --git`) is
unchanged: only its header text changed.

| ID | Severity | Resolution | Commit |
|---|---|---|---|
| R2-01 | Minor | Fixed. The header paragraph and the doc's genirq bullet now describe two ways a resend is taken as a wakeup that nothing handles: the keyboard (or any other wakeup) comes before `ksoftirqd` runs the rearm's resend tasklet, so `->wake()` resumes and the tasklet runs during resume while the IRQ is still armed (`resume_device_irqs()` comes later); or pin 0x5F fires after the resend was taken. The doc says the keyboard case needs no second ACPI GPIO event, so the line doesn't depend on pin 0x5F. The "(Without another event the flag doesn't matter ...)" sentence is gone. The R1 record's "refuted" bullet is kept as written, marked wrong, with a dated correction pointing here. The reviewer's probe P1 is a harness case: `run_irqs()` can leave one IRQ due (`WI.held_irq`: its resend tasklet hasn't run), and `suspend()` runs it after `s2idle_loop()` and before `resume_irq()`, where `dpm_resume_noirq()` waits for async work. "two EC thermal events, the rearm's resend held, then the keyboard" (chained handler reads the masked line; the resend is held from the second `->wake()`, when the keyboard fires) expects a resume, 3 `->wake()` calls, `_EVT` 1 asleep and 1 after resume, both thermal events handled, the EC's queue drained, the keyboard handled, IRQ 72 `depth=0`. Every other case is unchanged: nothing is held unless a case sets it, and the suite grew by exactly this case's 12 checks. | 1e2c8a7 |
| R2-02 | Nit | Fixed. The header and the doc list `acpi_scan_hotplug_enabled()` (the `/sys/firmware/acpi/hotplug/*/enabled` store) among `acpi_scan_lock`'s takers, and say why the sysfs writers can't run while `->begin()` holds the lock: user space is frozen from before `->begin()` to after `->end()`. | 77f93c4 |

## Verification

All of these ran on spark1 on the final tree (77f93c4 plus this record), from an rsync copy.

- **Suite:** `bash tests/run.sh` gave 1389 passed, 0 failed, 3 skipped (R2's baseline at `014fe28`:
  1377 passed). The skips are shellcheck of the DKMS scripts, because the host has none.
- **The new case kills the `IRQS_REPLAY` mutant:** with `desc->istate &= ~IRQS_REPLAY;` replaced by
  `;` in 0004 (line count kept), the suite gave 1382 passed, 7 failed. The new case fails 4 checks
  (`_EVT` 1 asleep, 0 after resume; 1 thermal event of 2; the EC's queue holds 1; IRQ 72 left
  `pending depth=0`), as in the reviewer's P1; the pin 0x5F case fails its 3, as before.
- **shellcheck as CI runs it:** shellcheck 0.9.0 in `ubuntu:24.04` on
  `scripts/*.sh tests/*.sh nvidia-dkms/postinst nvidia-dkms/prerm nvidia-dkms/postrm`. Exit 0, no
  output.
- **Kernel code unchanged:** `diff <(sed -n '/^diff --git/,$p' <0004 at 014fe28>) <(sed -n
  '/^diff --git/,$p' <0004 now>)` is empty (exit 0); both hash to the same sha256.
- **Apply:** `patch -p1 --forward --batch --fuzz=0` of the final 0004 on a copy of the n1x7 tree's
  touched files. Exit 0, all 10 files, no `.rej`.
- The debs were not rebuilt: the kernel code is unchanged, so `build-014fe28`'s stand.

## Not verified

- Nothing ran on a P16. How likely the keyboard sequence is on hardware is unknown (R2's "Not
  verified").
