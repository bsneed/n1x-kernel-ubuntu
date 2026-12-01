# Resolutions: suspend-to-idle EC wakeup filter, initial review (2026-11-30)

How each finding of [2026-11-30-ec-s2idle-wake-initial.md](2026-11-30-ec-s2idle-wake-initial.md)
(R1, of `799936c`) was resolved on branch `bsneed/n1x-ec-s2idle-wake` (PR #5). Tests are in
`tests/t-ec-s2idle.sh` and `tests/ec-s2idle/` (`bash tests/run.sh`).

| ID | Severity | Resolution | Commit |
|---|---|---|---|
| R1-01 | Major | Fixed. (a) gpiolib handles only the event the caller names by controller device name and pin, the form `gpiolib_acpi.ignore_wake` uses: `acpi_gpio_s2idle_has_event(controller, pin)` and `acpi_gpio_s2idle_dispatch(controller, pin)`. gpiolib names no device or pin; power_wrap names `NVDA9221:00` pin 20. Dispatch handles that event only if its IRQ fired and no other wake event's IRQ on the list did. Otherwise it handles nothing and leaves every `IRQS_PENDING` set, so resume runs each `_EVT` once. Which IRQs fired is read from their wakeup state (set, no longer armed); an event that fires after that read raises a wakeup nothing cancels, so `->wake()` resumes. Whether the line exists is checked in `->begin()`, not at probe, because a built-in GPIO controller requests its ACPI events in `late_initcall_sync`, after power_wrap probes. If it isn't found (`ignore_wake`, or the EC wired elsewhere), `mtk_pwrap` logs that once (`dev_info_once`) and the ops do nothing (no lock, no flag, `->wake()` is `pm_wakeup_pending()`), so suspend works as without them. (b) `->begin()`/`->end()` take and release `acpi_scan_lock`, as `sleep.c` does, only when the line is found. Evidence that this can't deadlock on the N1x path is in the header and `docs/ec-s2idle-wake.md`: the lock's takers in the n1x7 tree (with Omarchy's patches) and in NVIDIA's 620.73.04 module source; none on the suspend/resume path; Notify handlers only queue work; probing is blocked from `dpm_prepare()` to `dpm_complete()`. One window remains, shared with x86 (a probe in flight when `->begin()` runs). (c) The harness now has pin 0x5F (`_EVT` → device check → hotplug work under `acpi_scan_lock`) with cases: alone; with the EC in both orders; EC + pin 0x5F + keyboard in three orders (no wakeup lost); pin 0x5F during the EC's `_EVT`; pin 0x5F first in `_AEI`; pin 0x5F not a wakeup source; the EC line not found (stock behaviour, logged once over two suspends); lock balance; the device check's hotplug work running only once devices have resumed. The check "no device or pin named in its code" is now per file: none in the IRQ core, ACPI, gpiolib and header parts, and power_wrap names the line once by `#define`. The approved design keeps platform policy in power_wrap. | b57fd95 |
| R1-02 | Minor | Fixed. The doc has a table of both `_AEI` events and what 0004 does with each. The header says the same and drops "nothing here knows about NVDA9221 or pin 20". The BIOS 300 EC query paths were checked: `BAT0`/`AC0`/`THZ0`/`THRM`/`FAN0`/`PWRB` get 0x80/0x81, `LCD0` gets 0x86/0x87 (`BRTN`), `ATKD` gets 0xFF (`IANE`), `PWRB` gets 0x02 (`EWAK`), and `NBAT` (the `Notify(\_SB.BAT0, Arg0)` at SSDT2 4940) is only called with 0x80. None is 0x00, 0x01 or 0x03. The only hotplug-type Notify in the tables is pin 0x5F's. Stated in the header and doc. BIOS 305 is not checked (TODO). | b57fd95 |
| R1-03 | Nit | Fixed. The fake is now `handle_level_irq()`: `mask_ack_irq()` first (the ack clears the latched edge), then `irq_can_handle_pm()` and `irq_can_handle_actions()`, in 7.3's order. `IRQS_REPLAY` is therefore cleared only where 7.3 clears it, which exposed the finding below. `check_irq_resend()` keys on the trigger type that request records: an edge's pending trigger is replayed, a level's dropped. A unit case checks both. | b57fd95 |
| R1-04 | Nit | Fixed. A requested non-wake IRQ (10) after `suspend_device_irqs()` with `IRQS_PENDING` set must return false and keep its pending bit. The "drop `irqd_is_wakeup_set` test" mutant is now killed (2 failures). | b57fd95 |
| R1-05 | Nit | Fixed by R1-01 (c). The old `continue`→`break` loop is gone; its analogue (another fired event doesn't stop dispatch) is killed (17 failures), along with the other multi-event mutants below. | b57fd95 |

Found while doing this, not in the review:

- **A resend taken as a wakeup kept `IRQS_REPLAY`, so the event was never replayed.**
  - **Mechanism:** `check_irq_resend()` sets the flag when it resends an edge interrupt, and only
    `irq_can_handle_actions()` clears it. A resend that reaches an armed wakeup interrupt goes to
    `irq_pm_handle_wakeup()` instead, which left the flag set. Both later resends (rearm and
    resume) then return `-EBUSY` with `IRQS_PENDING` still set (verified in the n1x7 tree:
    `chip.c:550` is the only place the flag is cleared, and `resend.c:136` returns before
    `IRQS_PENDING` is touched).
  - **How 0004 reaches it:** an EC edge during `_EVT`, passed on by `mt-eint`'s chained handler
    while the line is masked, gets resent by the rearm and taken as a wakeup. When pin 0x5F then
    fires, `->wake()` resumes without handling anything, and that EC event's `_EVT` never ran.
  - **Decision:** the coordinator chose the one-line fix in `irq_pm_handle_wakeup()`
    (`desc->istate &= ~IRQS_REPLAY;`). It is kept in 0004, with a header paragraph that stands on
    its own as a genirq fix. On every machine it affects only an interrupt whose resend was taken
    as a wakeup: that interrupt is replayed later instead of being lost.
  - **Harness:** the case "two EC thermal events, the second read by the chained handler, then
    pin 0x5F" fails without the line (3 failures).
  - **The coordinator's question (does it also lose events without pin 0x5F?): refuted.** (Wrong:
    see the correction below.) The next EC event is handled in suspend, and an edge during its
    `_EVT` passes `irq_can_handle_actions()`, which clears the flag before the rearm resends it.
    The case "EC thermal, thermal, lid opened, each edge read by the chained handler" resumes on
    the lid with and without the line, so the fix is justified by the pin 0x5F case alone.
    - **Correction (2026-11-30, R2): this conclusion was wrong.** The harness delivered every due
      IRQ, the resend tasklet included, before the next `->wake()`, and the kernel doesn't
      guarantee that. If the keyboard wakes the system before `ksoftirqd` runs the rearm's resend,
      `->wake()` resumes for it, the resend is taken as a wakeup during resume while the IRQ is
      still armed, and without the line that EC event's `_EVT` never runs. No pin 0x5F is needed.
      See R2-01 in [the re-review](2026-11-30-ec-s2idle-wake-rereview.md) and
      [its resolution](2026-11-30-ec-s2idle-wake-rereview-resolutions.md). The text above is kept as
      it was written.
  - **Commit:** cd1a09a.
- **Departure from the brief: where "the EC line isn't found" is logged.** The brief asked for the
  log at probe or registration. It is logged at the first suspend (`->begin()`, `dev_info_once`),
  because power_wrap probes before a built-in GPIO controller requests its events, so at probe the
  line would always look missing. The probe log names the line it will look for.

## Verification

All of these ran on the final patch (cd1a09a; b57fd95's gate is noted separately).

- **Suite:** `bash tests/run.sh` on spark1 from an rsync copy gave 1377 passed, 0 failed, 3
  skipped. The skips are shellcheck of the DKMS scripts, because the host has none. At b57fd95: 1333
  passed, 0 failed, 3 skipped.
- **shellcheck as CI runs it:** shellcheck 0.9.0 in `ubuntu:24.04` on
  `scripts/*.sh tests/*.sh nvidia-dkms/postinst nvidia-dkms/prerm nvidia-dkms/postrm`. Exit 0.
- **Apply:** `patch -p1 --forward --batch --fuzz=0` on a copy of the n1x7 tree. Exit 0.
- **checkpatch:** `checkpatch.pl --no-tree --strict` gave 0 errors, 1 warning and 1 check, the same
  two as R1: a new file (MAINTAINERS, expected for a packaging patch), and `extern` in
  interrupt.h, which matches its three neighbours.
- **Build:** in `ubuntu:26.04` (gcc 15) with `scripts/build-deps.txt`,
  `make W=1 kernel/irq/pm.o drivers/acpi/device_pm.o drivers/gpio/gpiolib-acpi-core.o
  drivers/soc/mediatek/power_wrap/` built clean. `make vmlinux` exited 0, with warnings only in
  untouched files (frame size in arm-smmu-v3 and binfmt_elf). The new symbols are in the vmlinux.

## Mutants

Each mutant replaces exact lines of the final 0004 without changing the line count, then runs
`tests/t-ec-s2idle.sh` alone. The baseline was 602 passed, 0 failed. The runner stops if the
baseline isn't clean, and reports a run without a summary as an error, not as a kill.

R1's 17, adapted to the new code:

| Mutant | Result |
|---|---|
| no `IRQS_PENDING` clear | killed (77) |
| drop `IRQS_SUSPENDED` test | killed (22) |
| drop `irqd_is_wakeup_set` test (R1-04) | killed (2) |
| no `pm_system_cancel_wakeup` | killed (49) |
| no `pm_wakeup_clear` in rearm | killed (15) |
| no `rearm_wake_irq` | killed (38) |
| no `s2idle_handled = false` | survived. Equivalent: only the named event's flag is ever set, and every rearm follows a dispatch that set it. |
| another fired event doesn't stop dispatch (R1-05's analogue) | killed (17) |
| no flush in `->wake` | killed (44) |
| no flush in `->restore` | killed (1) |
| `->prepare` sets the flag false | killed (32) |
| EC event not handled: sleeps | killed (81) |
| no first `pm_wakeup_pending` | killed (149) |
| gate `\|\|` → `&&` | killed (9) |
| gate ignores NVDA0200 | killed (5) |
| no `list_del` on free | killed (2) |
| trigger cleared after the method | killed (13) |

New: the EC-line filter, the not-found path, `->begin`/`->end`, and genirq:

| Mutant | Result |
|---|---|
| find ignores the pin | killed (12) |
| find ignores the controller | killed (10) |
| find matches a controller-name prefix | killed (1) |
| dispatch: `event != found` dropped | killed (85) |
| "triggered": armed instead of not armed | killed (95) |
| "triggered": no wakeup-set test | killed (4) |
| another event logged, but the EC still handled | killed (14) |
| `has_event` always true | killed (14) |
| not found: `->prepare` sets the flag anyway | killed (2) |
| not found: `->wake` dispatches anyway | killed (2) |
| not found: `->restore` runs anyway | survived. Equivalent in the model: the flag is already false, and only an extra flush of the Notify handlers differs. |
| not found: logged every suspend | killed (1) |
| rearm every wake event | killed (1) |
| `->begin` takes no lock | killed (52) |
| `->end` releases no lock | killed (25) |
| `->end` releases even when not taken | killed (4) |
| not found: lock taken anyway | killed (3) |
| `irq_pm_handle_wakeup` keeps `IRQS_REPLAY` | killed (3) |

35 mutants: 33 killed, 2 survived, both equivalent.

## Not verified

- Nothing ran on a P16.
- BIOS 305's `_AEI` and EC query paths were not checked (only BIOS 300's tables are available).
- Which latching hypothesis `mt-eint` follows on the P16 is unknown. The harness runs both.
