# Review R2: suspend-to-idle EC wakeup filter for N1x laptops (PR #5), re-review of fix round 1

Follow-up to [2026-11-30-ec-s2idle-wake-initial.md](2026-11-30-ec-s2idle-wake-initial.md)
(R1-01–R1-05). It also checks R1's
[resolution record](2026-11-30-ec-s2idle-wake-initial-resolutions.md).

## Summary

This round changes three things in 0004 and the tests around them:

- **The EC's line only.** power_wrap names the EC's line (`NVDA9221:00` pin 20). gpiolib handles
  that event in suspend only if its IRQ fired and no other ACPI GPIO wake event's IRQ did. Any
  other fired event resumes without anything being handled. If the line is not a wake event, the
  ops do nothing.
- **`acpi_scan_lock`.** `->begin()`/`->end()` take and release it, as `sleep.c` does.
- **genirq.** A one-line change makes `irq_pm_handle_wakeup()` clear `IRQS_REPLAY`.
- **Tests.** The harness now models `handle_level_irq()`, pin 0x5F and the lock.

**This round found no new correctness or safety issue in the kernel code.** I traced each change
against the n1x7 tree:

- **The "another event fired" test** (`irqd_is_wakeup_set && !irqd_is_wakeup_armed`) is right in
  every state the other IRQ can be in.
- **The wakeup accounting stays whole:** a single cancel can't remove the last wakeup while a
  non-EC source has fired.
- **`->begin`/`->end` pair** on every path of `suspend_devices_and_enter()`.
- **`acpi_scan_lock`:** nothing on the N1x suspend, resume or `->wake()` path takes it. The window
  the doc names, shared with x86, is the only one I found.
- **The genirq line** is minimal and correct, and on other machines it only changes an interrupt
  whose resend was taken as a wakeup.

All five R1 findings are verified resolved.

There are two new findings, neither of them in the code's behaviour:

- **R2-01 (Minor):** the header, the doc and the resolution record say the `IRQS_REPLAY` loss
  needs a second ACPI GPIO wake event (pin 0x5F), and that without one "the flag doesn't matter".
  That's wrong. I reproduced the loss in the harness with only the keyboard as the other wake
  source, when the rearm's resend is delivered after the next `->wake()` has decided to resume.
  The fix covers that case too, so the code is right. But the text ties the line to pin 0x5F, and
  the TODO is about to check whether BIOS 305 still has pin 0x5F.
- **R2-02 (Nit):** the doc's list of `acpi_scan_lock` takers leaves out
  `acpi_scan_hotplug_enabled()`. That doesn't matter here: its only caller is a sysfs store, and
  user space is frozen.

2 findings: 0 Critical, 0 Major, 1 Minor, 1 Nit.

## Scope and Evidence

- **Date / description:** 2026-11-30. This is R2 (re-review of fix round 1) of loop run
  2026-11-30-ec-s2idle, draft PR #5 (`bsneed/n1x-ec-s2idle-wake` into
  `bsneed/i2c-hid-probe-retry`). It isn't a full review: the exit gate comes later.
- **R1 reviewed:** `799936cddcfb86ad35199021572e6fd209c29329`.
- **Head:** `014fe288f2e82baf12a334514a98648d001b48e3`. This round's range is `799936c..014fe28`.
  I also re-read everything the fixes touch in the final 0004, `docs/ec-s2idle-wake.md`,
  `tests/t-ec-s2idle.sh` and `tests/ec-s2idle/*`.
- **Commits in the range:**
  - `b57fd95d3e8660545aabcb674cd6249ebfd4d020`: handle only the EC's event, resume for any other
    (R1-01 to R1-05).
  - `cd1a09a6e8bd21970da77cda6c3a81d5dc19e562`: replay a resend that was taken as a wakeup
    (`IRQS_REPLAY`).
  - `014fe288f2e82baf12a334514a98648d001b48e3`: the R1 report and the resolutions (docs only).
- **PR state:** `gh pr view 5` gives headRefOid `014fe28…`, isDraft true and state OPEN.
  `gh pr checks 5` shows lint passing in both runs and debs skipping. The repo is PUBLIC.
- **Uncommitted inputs:** none. The worktree was detached at `014fe28` and clean before this
  report, which is the only new file.
- **Contract:** the brief's objective and AC1–AC8, unchanged, plus the coordinator's decisions
  (a)–(c). I judged how they were implemented and whether they are sound, not whether to make
  them. The repo has no REVIEW.md or AGENTS.md.
- **Independence:** I read the patch, the doc and the new tests, and traced the kernel paths,
  before reading the resolution record. I had read the R1 report already (required for the
  verdicts).
- **Memory:** I used one local note, on compile-checking on spark1. The memory MCP wasn't used.

### Kernel source read

The n1x7 tree (Omarchy plus 0001–0003) on spark1, read only:

- `kernel/irq/`:
  - `pm.c`: the whole file;
  - `chip.c`: `irq_can_handle_pm()`, `irq_can_handle_actions()`, `handle_level_irq()`;
  - `resend.c`: `check_irq_resend()`, `try_retrigger()`, `irq_sw_resend()`, the resend tasklet;
  - `internals.h`: the `IRQS_REPLAY` users. It is cleared only at `chip.c:550`.
- `kernel/power/suspend.c`: `s2idle_loop()`, `platform_suspend_begin()`,
  `platform_resume_end()`, `suspend_devices_and_enter()`.
- `drivers/base/power/wakeup.c`: `pm_system_cancel_wakeup()`, `pm_wakeup_clear()`,
  `pm_system_irq_wakeup()`, `pm_wakeup_pending()`.
- `drivers/base/power/main.c`: `dpm_prepare()`, `dpm_complete()`, `dpm_resume_noirq()`, and
  every `async_synchronize_full()`.
- `drivers/base/dd.c`: `wait_for_device_probe()`, `device_block_probing()` and
  `device_unblock_probing()`.
- `drivers/acpi/scan.c`: every `acpi_scan_lock` taker; `acpi_scan_clear_dep_queue()` (an
  `async_schedule_dev_nocall()`) and `acpi_scan_clear_dep_fn()`.
- `drivers/pinctrl/mediatek/mtk-eint.c`:
  - the irq_chip: no `irq_retrigger` and no hierarchy, so a resend is the software tasklet;
  - mask, unmask and ack;
  - the chained handler, and suspend/resume of the masks.
- `kernel/softirq.c`: `raise_softirq_irqoff()`.
- `drivers/soc/mediatek/power_wrap/`: the probe, `pwrap_default_s2idle()`, and Kconfig
  (`depends on ACPI && ARM64`).
- `drivers/gpio/gpiolib-acpi-core.c` (patched): `acpi_gpiochip_request_irq()`,
  `acpi_gpio_irq_is_wake()` (the same `dev_name(parent)` as the lookup) and the free path.

### Other sources searched

- **`acpi_scan_lock` takers:** all of `drivers/` in the n1x7 tree with 0004 applied. This
  includes power_wrap, mt-eint, the FF-A EC, i2c-hid with 0002, i2c-mt65xx with 0003, pciehp,
  thunderbolt and Omarchy's patches.
- **`acpi_dev_clear_dependencies()` callers:** the same tree.
- **NVIDIA's open module:** 620.73.04-n1x9 source, extracted from the DKMS deb that the debs
  build at `014fe28` produced. I searched it for `acpi_scan_lock`, `acpi_bus_scan`,
  `acpi_bus_trim`, `acpi_dev_clear_dependencies` and `acpi_os_wait_events_complete`, and found
  none. Its ACPI notify handlers (`nv-acpi.c`) take no scan lock.
- **BIOS 300 tables:** every `Notify` in the DSDT and SSDTs whose value isn't 0x8x, 0xFF or 0x02.

### Commands and results

- **Full suite:** `bash tests/run.sh` on spark1, from a `git archive 014fe28`. Result:
  **1377 passed, 0 failed, 3 skipped**. The skips are shellcheck of the DKMS scripts, because the
  host has no shellcheck. This matches the resolution record.
- **0004's tests alone:** a mini runner that sources only `tests/t-ec-s2idle.sh` gave 602 passed,
  0 failed. This matches the record's baseline.
- **shellcheck as CI runs it:** in `ubuntu:24.04` (shellcheck 0.9.0),
  `shellcheck scripts/*.sh tests/*.sh nvidia-dkms/postinst nvidia-dkms/prerm nvidia-dkms/postrm`.
  Result: exit 0, no output.
- **Apply:** `patch -p1 --forward --batch --fuzz=0` of the final 0004 on a reflink copy of the
  n1x7 tree. All 10 files applied, exit 0, with no `.rej`.
- **checkpatch:** `scripts/checkpatch.pl --no-tree --strict`. Result: 0 errors, 1 warning (new
  file / MAINTAINERS) and 1 check (`extern` in interrupt.h, which matches its neighbours). Same
  as R1.
- **Build:** in `ubuntu:26.04` (gcc 15.2.0) with `scripts/build-deps.txt`, as uid 1000:
  - `make -j32 W=1 kernel/irq/pm.o drivers/acpi/device_pm.o drivers/gpio/gpiolib-acpi-core.o
    drivers/soc/mediatek/power_wrap/`. Result: exit 0, and no warning in any touched object.
  - `make -j64 vmlinux`. Result: exit 0. The only warnings are frame-size warnings in untouched
    files (arm-smmu-v3.c, binfmt_elf.c).
  - `nm vmlinux` lists `acpi_gpio_s2idle_{has_event,dispatch,rearm}`, `clear_wake_irq_pending`,
    `acpi_s2idle_{set_wakeup,wakeup}` and the `pwrap_s2idle_*` ops.
  - I didn't build modules or debs.

### Mutants

Each mutant is an exact replacement in a copy of the final 0004 that keeps the line count, run
with the mini runner. A run with no summary counts as an error, not a kill.

My own, on the new code:

| Mutant | Result | First failing check |
|---|---|---|
| "triggered": wakeup set only (armed ignored) | killed (80) | EC thermal event: stays asleep |
| `->restore` leaves the flag true | killed (1) | ... and wakeups are soft again |
| dispatch: event not on the list → "handled" | killed (2) | EC event IRQ request fails: dispatch finds nothing |
| request: every event on the wake list (`if (true)`) | killed (8) | ignore_wake: only pin 0x5F on the wake list |
| `clear_wake_irq_pending` keys on `IRQS_PENDING`, not `IRQS_SUSPENDED` | killed (3) | armed, not triggered: false |
| dispatch: the other-event check disabled | killed (17) | pin 0x5F alone: log |
| `->wake`: rearm before the second pending check | killed (3) | EC lid opened: no "Rearming" line |
| `->begin` takes no lock | killed (52) | acpi_scan_lock held while `_EVT` ran |
| `->end` never releases | killed (25) | acpi_scan_lock released by `->end()` |
| dispatch: `pm_system_cancel_wakeup()` after the method | **survived** | (equivalent, see below) |
| `IRQS_REPLAY` cleared only if `IRQS_PENDING` was clear | **survived** | (equivalent, see below) |
| free: no `list_del` | killed (2) | GPIO controller removed: off the wake list |
| lookup ignores the controller | killed (10) | another controller is not |
| `->wake`, line not found: sleeps instead of resuming | killed (13) | ignore_wake: the keyboard wakes |

Why the two survivors are equivalent:

- **Cancel after the method.** `pm_abort_suspend` is a counter, and `pm_system_cancel_wakeup()`
  is `atomic_dec_if_positive()`. The two orders differ only when the counter is 0 at dispatch
  while the EC's IRQ fired. That needs the EC's `pm_system_irq_wakeup()` to have found both
  record slots full, and full slots imply two wakeups already counted. So the two orders behave
  the same in every reachable state. The original order is still the better one.
- **`IRQS_REPLAY` only if not pending.** `check_irq_resend()` clears `IRQS_PENDING` when it
  resends. A resend that arrives while `IRQS_PENDING` is set therefore needs a later delivery,
  and that delivery has already passed `irq_can_handle_actions()`, which clears the flag.

From the resolution record's table, re-run:

| Mutant | Record | Here |
|---|---|---|
| drop `irqd_is_wakeup_set` in `clear_wake_irq_pending` (R1-04) | killed (2) | killed (2) |
| `irq_pm_handle_wakeup` keeps `IRQS_REPLAY` | killed (3) | killed (3) |
| no `s2idle_handled = false` | survived, equivalent | survived. I agree it is equivalent: only the named event is ever marked, and every rearm follows a dispatch that marked it. |
| line not found: `->restore` runs anyway | survived, equivalent | survived. I agree: the only difference is one extra flush of the Notify handlers. |

### Probes

- **P1, the `IRQS_REPLAY` race without pin 0x5F (R2-01).** I worked in a scratch copy of the
  harness, with three edits:
  - `run_irqs()` can hold back one due IRQ: the resend tasklet hasn't run yet.
  - `suspend()` delivers the held IRQ after `s2idle_loop()` ends and before `resume_irq()`. That
    is where `dpm_noirq_resume_devices()` sleeps in `async_synchronize_full()`.
  - One added case:
    - The chained handler reads edges on a masked line, and there are two EC thermal events.
    - The rearm's resend of the second event is held from the second `->wake()` on.
    - The keyboard fires (late IRQ at wake 2).
    - Expected: resumes, `_EVT` 1 asleep and 1 after resume, both thermal events handled, the
      EC's queue drained, IRQ 72 `depth=0`.

  Results:
  - **With 0004 as committed:** 612 passed, 0 failed.
  - **With the `IRQS_REPLAY` line replaced by a no-op:**
    - The probe fails: `_EVT` runs 1 asleep and 0 after resume, 1 thermal event of 2, the EC
      queue holds 1, and IRQ 72 is left `pending depth=0`.
    - The existing pin 0x5F case fails with it (3 failures), as the record says.
- **P2, `->begin` finds the line, then it is freed before `->wake`.** Traced in the code: dispatch
  doesn't find the event and returns false, and `->wake()` resumes. The lock and the flag stay
  paired through `->restore`/`->end`, keyed on `pwrap_s2idle_ec`, which only `->begin` writes.
  The harness's "GPIO controller removed" case covers the gpiolib side.

### Not verified

- Nothing ran on a P16.
- The P1 race is shown in the model and traced in the kernel. Its probability on hardware isn't
  known, for three reasons:
  - It needs the chained-handler hypothesis.
  - It needs a non-EC wakeup between the rearm and the tasklet running.
  - It needs the suspending task to reach `->wake()` without rescheduling first. Its
    `mutex_lock()` is a voluntary-preemption point.
- BIOS 305's tables weren't checked. BIOS 300's only were.
- `acpi_video`'s handling of `Notify(LCD0, 0x86/0x87)` while suspended (brightness keys during
  s2idle) runs `_BCM` from delayed work. That's unchanged since R1 and shared with x86, and it
  doesn't involve `acpi_scan_lock`. I didn't examine it further.

## Checklist Results

### 1. Panic & Crash Paths

**No issues found.** I checked the new lookup, the IRQ descriptor accesses and the ops:

- `acpi_gpio_find_wake_event()` runs under its mutex (`lockdep_assert_held`).
- `dev_name(event->controller)` is set before the event goes on the list, from the
  `chip->parent` that `acpi_gpio_irq_is_wake()` already uses.
- `acpi_gpio_wake_irq_triggered()` handles a NULL `irq_get_irq_data()`.
- `clear_wake_irq_pending()` uses `scoped_irqdesc_get_and_lock()`, which returns false for an
  invalid IRQ.
- `pwrap_s2idle_dev` is set before `s2idle_set_ops()`, so `->begin`'s `dev_info_once()` always
  has a device.

### 2. Concurrency & Thread Safety

**No issues found in the implementation.** I checked the lock order, the begin/end pairing, the
deadlock evidence and the detection test:

- **Lock order:**
  - `acpi_scan_lock` is taken before `acpi_gpio_wake_events_lock`, both in `->wake()` and in
    probe or hot-remove under the scan lock. The order is the same everywhere.
  - The AML run under the wake-list mutex takes neither lock. Table-load and hotplug work are
    asynchronous.
  - mt-eint has no bus lock, so `clear_wake_irq_pending()` under `desc->lock` is enough.
- **`->begin`/`->end` pairing:**
  - `platform_suspend_begin()` and `platform_resume_end()` call the s2idle ops only for
    `PM_SUSPEND_TO_IDLE`.
  - `->begin` always returns 0.
  - The device-suspend failure, `pm_test` and normal paths all reach `Close:` →
    `platform_resume_end()`.
  - `-ENOSYS` returns before `->begin`.
  - Hibernation reaches these ops only through `HIBERNATION_SUSPEND` →
    `suspend_devices_and_enter()`, which pairs them the same way.
- **Deadlock evidence for decision (b):** I independently confirmed the doc's argument.
  - **Takers in the n1x7 tree:** `acpi_device_hotplug()` (`kacpi_hotplug_wq`),
    `acpi_scan_hotplug_enabled()` (sysfs; R2-02), `acpi_scan_clear_dep_fn()` (async),
    `acpi_table_events_fn()` (system workqueue), `acpiphp_disable_slot()` (pci hotplug sysfs),
    dock's `undock_store()`, `sleep.c` (not built), and init-only paths.
  - **On the suspend path:** none of them runs there.
  - **`acpi_os_wait_events_complete()`** flushes only `kacpid_wq` and `kacpi_notify_wq`, never
    the hotplug queue.
  - **i2c-hid's 0002 retry** is on `system_freezable_wq`.
  - **Probing** is blocked from `dpm_prepare()` (`main.c:2295–2302`) to `dpm_complete()`
    (`main.c:1360`).
  - **After `device_unblock_probing()`,** nothing between `dpm_complete()` and `->end` waits for
    async work. A clear-dep item queued by a late probe just blocks until `->end`.
  - **The remaining window:** `acpi_scan_clear_dep_fn()` queued before `dpm_prepare()`'s
    `wait_for_device_probe()` → `async_synchronize_full()`. It is real, and x86 shares it. The doc
    states it accurately.
- **The detection test (`irqd_is_wakeup_set && !irqd_is_wakeup_armed`).** Every state of another
  list event gives the right answer:
  - **Never fired:** `suspend_device_irq()` armed it, so not triggered.
  - **Fired:** `irq_pm_handle_wakeup()` disarmed it, so triggered, and the laptop resumes.
  - **Fired and rearmed:** impossible for a non-EC event, because only the EC's is rearmed.
  - **`enable_irq_wake()` failed:** not wakeup-set, so it was suspended as an ordinary IRQ: no
    wakeup, and replayed on resume, as without 0004 (harness case).
  - **Disabled by its driver at suspend:** still armed, so not triggered. mt-eint has no
    `IRQCHIP_ENABLE_WAKEUP_ON_SUSPEND`.
  - **Outside the s2idle loop** every wakeup-set IRQ looks triggered, because `resume_irq()`
    disarms them. dispatch is only called from `->wake()`, after `suspend_device_irqs()`.
  - **An event firing after the scan, before the cancel,** adds to `pm_abort_suspend`. The single
    `atomic_dec_if_positive()` leaves it at least 1, so the laptop resumes (harness: pin 0x5F
    during the EC's `_EVT`).
- **Accounting:** whenever any non-EC wakeup IRQ has fired, `pm_abort_suspend` is at least 2.
  Either the EC and that IRQ hold the two record slots, or two others fill them. One cancel
  therefore can't put the laptop back to sleep. A rearm happens only at abort 0, when slot 0 is
  the EC's, so `pm_wakeup_clear(irq)` drops only the EC's record.
- **The `IRQS_REPLAY` change:** traced in Section 6.

### 3. Resource Management

**No issues found.** The change adds no allocation. `wake_node` membership follows the IRQ's
request/free under the mutex, and the event is freed only after `list_del`. The scratch I created
on spark1 is removed (see the final message).

### 4. Error Handling & System Boundaries

**No issues found.** I checked the not-found path, request failure, wake-enable failure and the
removal race:

- **Line not found:** it is logged once, and the ops do nothing. The harness covers that over two
  suspends.
- **The EC IRQ request fails:** it is not on the list, so it is not found.
- **`enable_irq_wake()` fails for pin 0x5F:** the EC is still handled.
- **The line is freed between `->begin` and `->wake`:** the laptop resumes.

Every failure leads to a resume or to stock behaviour, never to staying asleep wrongly.

### 5. Input Validation & Security

**No issues found.** No user input reaches the new code.

- **Capabilities:** the patch adds no exports (the test checks this), no new network access,
  subprocesses, environment reads or file writes.
- **Dependencies:** no change.
- **Public-repo content:** the new public content has no employer-internal details. The spark1
  and rtx24 hostnames and the local paths in the committed R1 report follow the repo's existing
  review convention (2026-11-21 onward).

### 6. Semantic Correctness

**R2-01 (Minor).** I traced each of the contract's acceptance criteria against the new code:

- **AC1 (housekeeping):** `->begin` finds the line and takes the lock. The rest is unchanged from
  R1 and verified there: `->prepare` sets the flag; on an EC IRQ, dispatch → cancel → `_EVT` →
  flush; nothing is pending, so `pm_wakeup_clear(72)` → rearm → sleep.
- **AC2 (the lid, the power button `Notify`):** the flag makes them hard wakeups, and the laptop
  resumes after the flush. The EC's trigger was cleared, so resume doesn't run that `_EVT` again.
- **AC3:**
  - The keyboard alone: the EC isn't triggered, so dispatch returns false and the laptop resumes.
  - EC and keyboard: abort 2 → 1, so it resumes.
  - Pin 0x5F, with or without the EC: nothing is handled, the laptop resumes, and each `_EVT`
    runs once after resume. Its device-check work runs after `->end` (harness, three orders).
- **AC4:**
  - The genirq line applies everywhere.
  - Everything else is gated on MT8901 and `NVDA0200`.
  - Without the line the ops do nothing. `acpi_s2idle_wakeup()` stays false on every machine that
    doesn't set it.
- **AC5:** no replay loop, no double `_EVT`, and no locking violation. A lost EC event across
  rearm is now prevented in the cases traced, including P1.
- **The `IRQS_REPLAY` change, in detail:**
  - **The problem:** `check_irq_resend()` refuses with `-EBUSY` while `IRQS_REPLAY` is set, and
    `irq_can_handle_actions()` is the flag's only clearer. When a resend reaches an armed wake
    IRQ, `irq_can_handle_pm()` diverts it to `irq_pm_handle_wakeup()` before
    `irq_can_handle_actions()`.
  - **The fix:** clearing the flag there treats the delivered resend the way
    `irq_can_handle_actions()` treats a delivery to a disabled line: it clears the flag and sets
    `IRQS_PENDING`.
  - **Double delivery:** none, including with a resend still in flight. That resend is later
    taken by `irq_can_handle_actions()` as pending, and `irq_sw_resend()` won't queue a
    descriptor twice (`hlist_unhashed`).
  - **Level IRQs** never get the flag: `check_irq_resend()` returns before setting it.
  - **Other machines:** the line changes only a wake IRQ whose resend arrived while it was
    armed. That can come from `rearm_wake_irq()`, from `suspend_device_irq()`'s
    `IRQCHIP_ENABLE_WAKEUP_ON_SUSPEND` re-enable, or from a resend in flight at
    `suspend_device_irqs()`. In each case the trigger is now replayed on rearm or resume instead
    of waiting for the device's next interrupt.
  - **Minimal and sound.**
- **Decision (a):** implemented as specified, and sound by the tracing above.
- **Decision (b):** implemented as specified, and sound, with the shared x86 window.
- **Decision (c):** implemented as specified, and sound.

#### R2-01 (Minor): the `IRQS_REPLAY` loss is said to need pin 0x5F, but a keyboard wakeup is enough

- **Where:**
  - `patches/ubuntu/0004-*.patch`:59–65 (header: "if another ACPI GPIO event then wakes the
    system ... (Without another event the flag doesn't matter: ...)");
  - `docs/ec-s2idle-wake.md`:65–71;
  - `docs/reviews/2026-11-30-ec-s2idle-wake-initial-resolutions.md`:33–37 ("refuted ... the fix
    is justified by the pin 0x5F case alone");
  - the harness's `s2idle_enter()` (`tests/ec-s2idle/harness.c`:145–169).
- **Requirement:** the docs and the header must not claim what the kernel doesn't do. AC5 asks
  for no lost EC events across rearm, and the decision record should give the reason for the
  genirq line correctly.
- **Sequence** (needs mt-eint's chained handler to pass on an edge of the masked line; the
  harness's `chained_sees_masked`):
  1. The EC's event is handled in suspend. A second EC edge during `_EVT` sets `IRQS_PENDING`.
  2. `acpi_gpio_s2idle_rearm()` → `rearm_wake_irq()` → `__enable_irq()` → `check_irq_resend()`
     sets `IRQS_REPLAY` and queues the resend tasklet.
     - This runs in process context, so `raise_softirq_irqoff()` only wakes `ksoftirqd`.
     - mt-eint has no `irq_retrigger`, so the resend is the software tasklet.
  3. Before that CPU runs the tasklet, the keyboard's wake IRQ fires on another CPU.
     `s2idle_enter()` sees the wakeup pending and returns at once.
  4. `->wake()` → dispatch: IRQ 72 is armed again and not `IRQS_SUSPENDED`, so it isn't
     triggered. The laptop resumes.
  5. Resume: `dpm_resume_noirq()` → `dpm_noirq_resume_devices()` sleeps in
     `async_synchronize_full()` (`main.c:951–957`), and `ksoftirqd` runs the tasklet.
     - IRQ 72 is still `IRQD_WAKEUP_ARMED`, because `resume_device_irqs()` comes after.
     - So the resend goes to `irq_pm_handle_wakeup()`, and the flag stays set without 0004's
       line.
  6. `resume_device_irqs()` → `__enable_irq()` → `check_irq_resend()` returns `-EBUSY`. That EC
     event's `_EVT` never runs until the EC raises its line again.
- **Evidence:** probe P1 reproduces it in the harness with the line removed:
  - `_EVT` runs 1 asleep and 0 after resume;
  - 1 thermal event of 2 is handled;
  - the EC queue still holds 1;
  - IRQ 72 is left `pending`.

  With 0004 as committed, all 612 checks pass. The resolution's "refuted" rests on the harness
  delivering every due IRQ (the tasklet) before the next `->wake()`. The kernel doesn't
  guarantee that ordering.
- **Impact:** no code defect. The line is in the patch and covers this sequence. The risk is to
  maintenance:
  - The header and doc tie the line to pin 0x5F.
  - The TODO is about to check whether BIOS 305 still declares pin 0x5F.
  - An upstream submission would argue the line from one platform's second event.

  A reader who concludes "no pin 0x5F, so the genirq line isn't needed" would reopen a narrow
  lost-EC-event race.
- **How likely:** the race window is narrow. It needs the chained-handler hypothesis, a non-EC
  wakeup between the rearm and the tasklet, and the suspending task not rescheduling before the
  scan (its `mutex_lock()` is a voluntary-preemption point).
- **Fix:**
  - Reword the parenthetical in the header and the doc. For example: "the resend can also be
    taken as a wakeup after `->wake()` decided to resume for another source (the tasklet runs
    from `ksoftirqd` during resume, while the IRQ is still armed). Then resume wouldn't replay
    it."
  - Correct the resolution record's "refuted".
  - Add P1 as a harness case: a held resend plus a keyboard wakeup. Then the `IRQS_REPLAY`
    mutant is killed by a scenario that doesn't depend on pin 0x5F.

### 7. Architecture & Design

**No issues found.** I checked where the new policy and checks live, and whether the API is
usable:

- **Platform policy is in power_wrap:** it names one line by `#define`. gpiolib takes the name in
  the form `ignore_wake` already uses, and names no device or pin. The test checks this per file.
- **The begin-time existence check** is the right place. A built-in controller requests its
  events in `late_initcall_sync`, after power_wrap probes, and the check reruns at every suspend.
- **The genirq line** stands on its own as an upstream-shaped fix.
- **The API:** `has_event`, `dispatch` and `rearm` compose in the obvious order. Both caller
  errors (rearm without a dispatch, dispatch of an unknown event) are harmless no-ops.

### 8. Test Quality

**R2-01** covers the harness's ordering assumption. Otherwise:

- **Fidelity:**
  - The fake `handle_level_irq()` matches `chip.c`: `mask_ack_irq()`, then
    `irq_can_handle_pm()`, then `irq_can_handle_actions()`, which clears `IRQS_REPLAY`.
  - `check_irq_resend()` keys on the trigger type, as `resend.c` does.
  - The model's `__enable_irq()` resends before it unmasks, where the kernel unmasks first. That's
    equivalent, because delivery is deferred in both.
- **The lock model:** `run_hotplug()` runs only with the lock free. It flags hotplug work that
  runs while devices are suspended, and checks the lock is held across `_EVT` and the sleep.
- **New pin 0x5F cases:** they cover every order and the during-`_EVT` race, with both latching
  hypotheses for the replay.
- **R1-04's case:** it now asserts the non-wake IRQ's pending bit is untouched.
- **Mutation:** 12 of my 14 mutants are killed and the 2 survivors are equivalent; the 4 table
  entries I re-ran reproduce.
- **One survivor in the record's table:** "cancel after the method". I added it; the record
  doesn't have it. It is equivalent, as argued above.

### 9. Code Organization

**No issues found.**

- `power_wrap_s2idle.c` is 117 lines, and every function is short.
- The patch header and doc are long but organised, and their claims check out, except R2-01 and
  R2-02.
- `patches/ubuntu/README.md` and TODO.md are updated consistently.
- The test files are each under 300 lines.

#### R2-02 (Nit): the doc's list of `acpi_scan_lock` takers is incomplete

- **Where:**
  - `docs/ec-s2idle-wake.md`:140–143 ("its takers are scan.c's hotplug ... and boot paths,
    `acpi_scan_clear_dep_fn()`, `acpiphp`'s and `dock`'s sysfs eject, `sleep.c` and the
    table-load work");
  - patch header lines 138–141.
- **Evidence:** `acpi_scan_hotplug_enabled()` (`scan.c:2001`) also takes the lock. Its only
  caller is the `/sys/firmware/acpi/hotplug/*/enabled` store (`sysfs.c:962`).
- **Impact:** none on the conclusion. It is a sysfs writer, and user space is frozen from before
  `->begin()` to after `->end()`. But the list is the evidence behind decision (b), so it should
  be complete.
- **Fix:** add "and the `hotplug/*/enabled` sysfs store" to both lists.

## Severity Summary

- **Critical:** none.
- **Major:** none.
- **Minor:** R2-01:
  - `patches/ubuntu/0004-*.patch`:59–65;
  - `docs/ec-s2idle-wake.md`:65–71;
  - `docs/reviews/2026-11-30-ec-s2idle-wake-initial-resolutions.md`:33–37;
  - `tests/ec-s2idle/harness.c`:145–169.
- **Nit:** R2-02:
  - `docs/ec-s2idle-wake.md`:140–143;
  - `patches/ubuntu/0004-*.patch`:138–141.

## Prior Finding Resolutions

| ID | Verdict | Evidence |
|---|---|---|
| R1-01 (Major) | **Resolved** | (a) `acpi_gpio_s2idle_dispatch(controller, pin)` handles only the named event, and returns false if any other list event's IRQ fired (patch 376–405). (b) `->begin`/`->end` take and release `acpi_scan_lock` only when the line is found (patch 516–530, 575–579), and I verified there are no takers on the N1x path (Section 2). (c) The harness has pin 0x5F in every order, the device check's hotplug work runs only after `->end` (`check_device_check`), and the three-source case loses no wakeup. Mutants of each piece are killed. The `IRQS_REPLAY` problem found while fixing this is fixed by the genirq line. Its rationale is R2-01. |
| R1-02 (Minor) | **Resolved** | The doc's table (lines 32–42) and the header (28–34) describe both `_AEI` events. I re-ran the BIOS 300 survey: the only Notify values other than 0x8x, 0xFF and 0x02 are `PEPD` 0xC3–0xC9 (inside the LPS0 `_DSM`, DSDT 10549–10598, not the EC path) and `Notify(^^PCI6.RP0.NVM, One)` (DSDT 15829, pin 0x5F's `_EVT`). The `Arg0` notifies are `BRTN` (called with 0x86 and 0x87 only) and `NBAT` (0x80 only). "The only such `Notify` is pin 0x5F's" holds. BIOS 305 is a TODO. |
| R1-03 (Nit) | **Resolved** | `stubs-irq.h` now models `handle_level_irq()` in 7.3's order, `IRQS_REPLAY` is cleared only where `chip.c:550` clears it, and the header comment says so. |
| R1-04 (Nit) | **Resolved** | `cases-race.c`:93–102 requests non-wake IRQ 10, suspends it with `IRQS_PENDING` set, and asserts false with the bit kept. The mutant that drops `irqd_is_wakeup_set` is killed (2), reproduced. |
| R1-05 (Nit) | **Resolved** | Two wake events in both `_AEI` orders, the multi-event dispatch mutant killed (17, reproduced as my "other-event check disabled"), and the three-source cases. |

All R1 findings are resolved. No R1 resolution introduced a new correctness problem. R2-01 is in
the documentation of the genirq line that the fix round added, not in R1-01's fix itself.

## What's Done Well

- **Each decision is implemented minimally:**
  - one lookup, one dispatch condition, one rearm;
  - one `#define` pair in power_wrap;
  - one genirq line with a comment that explains it in genirq's own terms.
- **Finding the `IRQS_REPLAY` bug:** making the fake flow handler faithful (R1-03) exposed a real
  genirq bug that no reviewer had flagged. That is the harness paying for itself.
- **Safe defaults everywhere:**
  - not found → stock behaviour;
  - another event → resume with every trigger left pending;
  - a freed event → resume.

  No failure mode keeps the laptop asleep wrongly.
- **The deadlock argument** names the remaining window honestly, rather than claiming none.
- **The resolution record's mutant table** is accurate where I sampled it, and calls its two
  survivors equivalent with reasons that hold.
