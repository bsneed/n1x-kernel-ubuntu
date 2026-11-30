# Review R1: suspend-to-idle EC wakeup filter for N1x laptops (PR #5), initial full review

## Summary

This change adds `patches/ubuntu/0004`. On N1x laptops, power_wrap registers
`platform_s2idle_ops`. When a wake-capable ACPI GPIO event's IRQ fires during suspend-to-idle,
`->wake()` runs that event's ACPI method while still suspended. It resumes only if a wakeup was
recorded afterwards, or if the wakeup was unrelated to ACPI GPIO events. The patch has three
supporting pieces:

- **IRQ core:** `clear_wake_irq_pending()`, so that an edge that has already been handled isn't
  replayed when the IRQ is rearmed or resumed.
- **gpiolib-acpi:** a dispatch/rearm pair over a global list of wake-capable events.
- **device_pm.c:** an `acpi_s2idle_wakeup()` flag for ACPI without `sleep.c`. With the flag
  set, lid-open, `Notify(PWRB, 0x02)` and battery-alarm events become hard wakeups, as on x86.

The rest of the PR covers check.sh's warning about `ignore_wake`, the n1x8 / DKMS n1x9 bump,
the docs, and a C harness that runs the patched functions against a modelled IRQ core, PM core
and P16 firmware.

I checked the mechanics against the n1x7 source, and the core mechanism looks right:

- **Edge replay:** the pending trigger is dropped under `desc->lock` before the method runs.
  A new edge during `_EVT` is replayed exactly once, and a resume after servicing doesn't run
  `_EVT` again.
- **Wakeup accounting:** cancel, clear and rearm are balanced for one EC event, for EC plus
  keyboard, and before the first sleep.
- **Wakeup flag:** it mirrors `sleep.c` exactly, and it is the right tool. A wakeup-count
  comparison would also count `power_supply_changed()`.
- **Gating:** it holds for x86, GB10, other arm64 ACPI machines and non-ACPI arm64.
- **Build and tests:** the patch applies with `--fuzz=0`, builds `vmlinux` with W=1 clean on
  the touched objects, and passes the suite and shellcheck 0.9.0.
- **Mutation testing:** the harness killed 14 of 17 behavioural mutants. Two survivors are
  equivalent or reachable only through direct API use.

The most important finding is R1-01. The patch assumes the P16 has one wake-capable ACPI GPIO
event, and the docs say so. The BIOS 300 tables declare two. The second, pin 0x5F, runs
`Notify(\_SB.PCI6.RP0.NVM, 1)`, a device check. 0004 services it in suspend like EC
housekeeping: it no longer resumes for it, and the ACPI hotplug work it queues runs while
devices are suspended, without the `acpi_scan_lock` that x86 holds across s2idle. The third
surviving mutant can't be caught because the harness models only one event.

5 findings: 0 Critical, 1 Major, 1 Minor, 3 Nit.

## Scope and Evidence

- **Date / description:** 2026-11-30. This is R1 (full initial review) of loop run
  2026-11-30-ec-s2idle, draft PR #5 (`bsneed/n1x-ec-s2idle-wake` into
  `bsneed/i2c-hid-probe-retry`).
- **Base:** `9d2b0ba7c719433450410e989ee432a94884c882` (PR #3's head).
- **Head:** `799936cddcfb86ad35199021572e6fd209c29329`. The range is `9d2b0ba..799936c`.
- **Commits reviewed:**
  - `7ad71a2`: Keep N1x laptops in s2idle through EC housekeeping (0004).
  - `d28cc30`: Test 0004 by running it against a fake IRQ core and P16 firmware.
  - `5d8b76f`: Warn in check.sh when the P16 still ignores the EC's wakeup.
  - `799936c`: Raise the kernel to 7.3.0-n1x8 and the DKMS package to 620.73.04-n1x9.
- **PR state:** `gh pr view 5` reported headRefOid `799936c…` (matching), isDraft true. CI:
  `lint` passed on both runs and `debs` was skipped. The repo is PUBLIC.
- **Uncommitted inputs:** none. The worktree
  `/Users/bsneed/work/n1x-kernel-ubuntu-ec-s2idle-review` was detached at 799936c, and
  `git status` was clean before this report was written. This report is the only new file.
- **Contract:** the brief's objective, approved design shape and AC1–AC8. The repo has no
  REVIEW.md or AGENTS.md. I also used README.md, patches/ubuntu/README.md, patches 0001–0003,
  the earlier docs/reviews, tests/ and scripts/lib.sh.
- **Context limitations:**
  - The memory MCP was not used in this session. The only memory I read was the local note on
    compile-checking on spark1.
  - The brief summarised the implementer's change to wakeup detection, and the patch header
    and doc give the rationale. I formed my own assessment of the kernel paths before reading
    `docs/ec-s2idle-wake.md`.
  - Runtime AC1–AC3 and AC5 are reasoned, not measured: there is no hardware.
  - The ACPI tables are BIOS 300's. The laptop runs 305, which may differ.
- **Kernel source read** (n1x7 tree on spark1, read only):
  - `kernel/irq/pm.c` (whole file);
  - `kernel/irq/chip.c` (`irq_can_handle_pm`);
  - `kernel/power/suspend.c` (`s2idle_loop`, `s2idle_set_ops`, the platform hooks,
    `suspend_enter`'s error paths);
  - `drivers/base/power/wakeup.c` (`pm_wakeup_pending`, `pm_system_wakeup`,
    `pm_system_cancel_wakeup`, `pm_wakeup_clear`, `pm_system_irq_wakeup`);
  - `drivers/acpi/button.c` (notify paths, probe, wakeup init);
  - `drivers/acpi/battery.c` (alarm wakeup);
  - `drivers/acpi/internal.h` (s2idle section);
  - `drivers/acpi/sleep.c` (`acpi_s2idle_begin/end`, `acpi_pm_start/end`);
  - `drivers/acpi/osl.c` (`acpi_os_wait_events_complete`, the workqueues,
    `acpi_hotplug_schedule`);
  - `drivers/acpi/bus.c` (`acpi_bus_notify`);
  - `drivers/pinctrl/mediatek/mtk-eint.c` (irq_chip, flow handler, mask, unmask, ack, chained
    handler);
  - `drivers/gpio/gpiolib-acpi-quirks.c` (`ignore_wake`);
  - power_wrap: probe, `pwrap_is_n1x_laptop`, the driver struct, Kconfig, the lps0 PM ops;
  - the BIOS 300 DSDT and SSDTs: `\_SB.GIO0._AEI` and `_EVT`, `FFA0.ERST/EWAK`, the LPS0
    `_DSM`, lid and PWRB.
- **Repo files read in full:**
  - the 0004 patch, `docs/ec-s2idle-wake.md`, `tests/t-ec-s2idle.sh`, `tests/t-ec-wake.sh`;
  - all of `tests/ec-s2idle/*`;
  - `scripts/lib-ec-wake.sh` and the `check.sh` diff;
  - the README, TODO, sources, install.md and patches/ubuntu/README.md diffs.
- **Commands run, with results:**
  - **Full suite:** `bash tests/run.sh` on spark1, from an rsync of the worktree. Result:
    **1110 passed, 0 failed, 3 skipped**. The 3 skips are shellcheck of the DKMS scripts,
    because the host has no shellcheck.
  - **shellcheck as CI runs it:**
    `shellcheck scripts/*.sh tests/*.sh nvidia-dkms/postinst nvidia-dkms/prerm nvidia-dkms/postrm`
    in `ubuntu:24.04` (shellcheck 0.9.0). Result: exit 0, no output.
  - **Apply:** `patch -p1 --forward --batch --fuzz=0 < 0004` on a copy of the n1x7 tree. All
    10 files applied, exit 0.
  - **checkpatch:** `scripts/checkpatch.pl --no-tree --strict 0004`. Result: 0 errors, 1
    warning (new file, MAINTAINERS: expected for an out-of-tree packaging patch) and 1 check
    (`extern` in interrupt.h). The `extern` matches the three neighbouring declarations.
  - **Build:** `make -j32 W=1 kernel/irq/pm.o drivers/acpi/device_pm.o
    drivers/gpio/gpiolib-acpi-core.o drivers/soc/mediatek/power_wrap/`, then
    `make -j64 vmlinux`. Both ran in an `ubuntu:26.04` container (gcc 15.2, the tree's
    compiler) with `scripts/build-deps.txt` installed, as uid 1000. Results: objs=0 with no
    warnings on the touched objects, and vmlinux=0. I did not build the modules or the debs.
  - **Mutation testing:** a mini runner sourced only `tests/t-ec-s2idle.sh`. Unmodified, it
    gave 335 passed, 0 failed. I then ran 17 one-line behavioural mutants of the patch, each
    keeping the line count so the hunks still apply. Results are in R1-05 and in Section 8.
- **Attacks tried that found nothing:**
  - edge replay order;
  - double `_EVT` on resume after servicing;
  - wakeup-slot accounting for one event, for EC plus keyboard, and before the first sleep;
  - flag lifetime across `suspend_enter`'s error paths;
  - lid and PWRB delivery to button.c: `ACPI_ALL_NOTIFY`, `device_init_wakeup(dev, true)`,
    and the 0x02 case;
  - mt-eint mask, ack and latching;
  - mutex context in the wake path;
  - list consistency against `acpi_gpiochip_free_interrupts`;
  - registration on probe failure and unbind;
  - header guards for x86, `!SUSPEND` and `!GPIOLIB`;
  - the check.sh parameter format.

## Checklist Results

### 1. Panic & Crash Paths

**No issues found.** I checked list handling, the IRQ descriptor lookup and the event handler
call:

- `clear_wake_irq_pending()` uses `scoped_irqdesc_get_and_lock()` and returns false for an
  invalid IRQ.
- `wake_node` is only added after a successful `request_threaded_irq()`, and only deleted when
  `irq_requested && irq_is_wake`, so the add and delete conditions match.
- There are no casts, divisions or indexing.

### 2. Concurrency & Thread Safety

**No issues in the mechanism.** R1-01 is a concurrency hazard of the design: hotplug work
running during suspend.

- **Where `->wake()` runs:** in `s2idle_loop()` in the suspending task's process context with
  interrupts on (`suspend_enter`, after `dpm_suspend_noirq`). `mutex`, `msleep` (the AML
  `Sleep(100)`) and `flush_workqueue` are allowed there. x86 runs EC AML at the same point.
- **`clear_wake_irq_pending()`:** it changes only `desc->istate`, under `desc->lock`. It
  doesn't need the bus lock: no chip operation is involved. `rearm_wake_irq()` takes the bus
  lock for `__enable_irq()`.
- **Race with a new edge:** a new edge during `_EVT` either sets `IRQS_PENDING` under the same
  lock (`handle_level_irq` → `irq_can_handle_actions` sees `IRQD_IRQ_DISABLED`) or stays
  latched in mt-eint. Clearing before the handler runs therefore can't eat it.
- **The IRQ's own thread:** it can't run `_EVT` at the same time.
  `suspend_device_irqs()` synchronises wake IRQs, and an armed wake IRQ never reaches its
  primary handler.
- **Wakeup between the second `pm_wakeup_pending()` and the sleep:** `s2idle_enter()`
  re-checks `pm_wakeup_pending()` under `s2idle_lock`, so it isn't lost.
- **Lock order:** `acpi_gpio_wake_events_lock` is held across AML. The only other taker is
  request/free of event IRQs, which doesn't run inside AML. `conn_lock` (the GPIO OpRegion) is
  a different lock. No inversion.

### 3. Resource Management

**No issues found.** No allocation is added. The list membership is tied to the IRQ's
request/free lifetime, and the ops are static. power_wrap is `bool`, `suppress_bind_attrs` and
has no `.remove`, so the ops can't outlive the driver. `pwrap_s2idle_init()` is the last call
before `return 0` in probe, so a failed probe registers nothing.

### 4. Error Handling & System Boundaries

**No issues found.** I checked `enable_irq_wake()` failure, the check.sh parameter read and
the `ignore_wake` format:

- If `enable_irq_wake()` fails, the event stays on the list, but
  `clear_wake_irq_pending()` returns false (no `IRQD_WAKEUP_STATE`), so it's harmless.
- check.sh reads `/sys/module/gpiolib_acpi/parameters/ignore_wake`. That is a `charp` param
  that prints `(null)` when unset, in `controller@pin[,…]` format (gpiolib-acpi-quirks.c:24–28).
- `lib-ec-wake.sh`'s comma-delimited match handles first, middle and last positions, and its
  tests cover that and the unreadable case.

### 5. Input Validation & Security

**No issues found.** No user input reaches the new kernel code. Capabilities: the patch adds
no exports, no network access, no subprocesses and no filesystem writes. check.sh only reads a
sysfs file. No dependencies change. No internal or employer details appear in the public diff.
The brief's ticket references are public: omarchy issue #18755.

### 6. Semantic Correctness

**R1-01 (Major) and R1-02 (Minor).** I traced the contract point by point:

- **AC1 (housekeeping stays asleep):** IRQ 72 fires and `irq_pm_handle_wakeup()` runs
  (slot0 = 72, abort = 1). `->wake()` then sees a wakeup pending, so dispatch runs:
  `clear_wake_irq_pending(72)` returns true and drops `IRQS_PENDING`,
  `pm_system_cancel_wakeup()` brings abort to 0, and `_EVT(20)` runs. The Notify for THZ0 is
  flushed, nothing is pending, so `pm_wakeup_clear(72)` resets the slots to (0, 0) and
  `rearm_wake_irq(72)` re-arms the IRQ. `__enable_irq` → `check_irq_resend` finds no
  `IRQS_PENDING`, so nothing is replayed, and the system sleeps. Correct.
- **AC2 (lid and PWRB resume):** button.c installs `ACPI_ALL_NOTIFY` handlers (button.c:619)
  and `device_init_wakeup(dev, true)` unconditionally (button.c:563). `acpi_lid_notify`
  handles 0x80 with lid open → `acpi_pm_wakeup_event`. `acpi_button_notify` handles 0x02 →
  `acpi_pm_wakeup_event`. With the flag set, both reach `pm_system_wakeup()`. In the tables,
  `EWAK` raises `Notify(PWRB, 0x02)` when `ESWK == 1` (DSDT 16628), and the EC query raises
  `Notify(\_SB.LID0, 0x80)` (SSDT2 4612). Correct by reasoning.
- **AC3 (keyboard, power button, mixed sources):** the keyboard alone means dispatch finds no
  event and resumes as unrelated. EC plus keyboard means abort 2 → 1, which resumes; the
  harness tests both orders.
- **Wakeup detection by flag:** the flag mirrors x86's `s2idle_wakeup`.
  - It is set in `->prepare` (`platform_suspend_prepare_late`) and cleared in `->restore`
    after a flush. That matches `acpi_s2idle_prepare/restore`.
  - Every exit path after `->prepare` reaches `platform_resume_early` → `->restore`
    (suspend.c:432–490), so the flag can't leak on an error.
  - Callers: `acpi_pm_wakeup_event` (button, battery alarm, chromeos_tbmc) and
    `acpi_pm_notify_handler`. The comparison-based alternative would fire on
    `power_supply_changed()`, as the implementer argued. I agree, and the flag is the smaller,
    upstream-shaped change.
  - On other arm64 ACPI machines the symbol is now out-of-line, but it only returns true when
    something sets it, and nothing else does.
- **Semantics inherited from x86 (context, not a finding):** if userspace uses
  `/sys/power/wakeup_count`, a count mismatch plus an EC event in the same window loses the
  count-detected wakeup. `pm_wakeup_pending()` clears `events_check_enabled` the first time it
  returns true, and the EC's cancel then takes abort to 0. `acpi_s2idle_wake()` has the same
  structure. systemd doesn't use `wakeup_count`.

### 7. Architecture & Design

**R1-01 (Major).** The rest of the design is sound:

- The IRQ-core helper is minimal. No existing API clears `IRQS_PENDING`:
  `irq_set_irqchip_state()` acts on the chip.
- The gpiolib helper sits where the event list lives.
- The flag lives where its reader is.
- Platform policy stays in power_wrap. Gating on `plid == MT8901 && NVDA0200` matches
  `pwrap_write_dvfsrc_flag()`.
- Running AML between the LPS0 `_DSM` entry and exit (power_wrap's `suspend_noirq` and
  `resume_noirq`) matches x86 and Modern Standby: x86's `->wake()` also runs between lps0
  entry and exit.

### 8. Test Quality

**R1-03 (Nit), R1-04 (Nit), R1-05 (Nit).** The harness is good work. It extracts the real
patched functions, models both latching hypotheses, checks atomic-context misuse, and its
claims about killed mutants reproduced. Mutation results, with the check that killed each
mutant:

| Mutant | Result | First failing checks |
|---|---|---|
| no `IRQS_PENDING` clear | killed (66) | EC thermal event: stays asleep, `_EVT` runs |
| drop `IRQS_SUSPENDED` test | killed (21) | EC thermal event, then the keyboard: resumes |
| drop `irqd_is_wakeup_set` test | **survived** | (R1-04) |
| no `pm_system_cancel_wakeup` | killed (36) | stays asleep, wakeup cancelled |
| no `pm_wakeup_clear` in rearm | killed (7) | wakeup IRQ record cleared |
| no `rearm_wake_irq` | killed (25) | IRQ 72 rearmed |
| no `s2idle_handled = false` | **survived** | equivalent: dispatch reassigns it for every event first |
| `continue` → `break` in dispatch | **survived** | (R1-05) |
| no flush in `->wake` | killed (33) | lid opened: resumes |
| no flush in `->restore` | killed (1) | `->restore()` lets queued Notify handlers run first |
| `->prepare` sets the flag false | killed (25) | lid opened: resumes |
| unrelated wakeup sleeps | killed (20) | keyboard: resumes |
| no first `pm_wakeup_pending` | killed (84) | stays asleep |
| gate `\|\|` → `&&` | killed (8) | GB10 desktop: no s2idle ops |
| gate ignores NVDA0200 | killed (4) | GB10 desktop: no s2idle ops |
| no `list_del` on free | killed (1) | GPIO controller removed: off the wake list |
| trigger cleared after the handler | killed (22) | `_EVT` runs (double `_EVT`) |

### 9. Code Organization

**No issues found.** The new file has 74 lines, and the functions are short. Naming and
kerneldoc follow the neighbouring code, and the header follows 0001–0003's shape: why,
evidence, what, which machines, `Drop it when`. There is no dead code. On AC7:

- `N1X_REVISION` is 8, and `NVIDIA_N1X_REVISION` is 9 with the repo's "rebuilt for" comment.
- The README, patches/ubuntu/README, install.md and the TODO entry are updated.
- The `ignore_wake` removal is documented in the README, the doc and check.sh.

## Findings

### R1-01 (Major): 0004 services every wake-capable ACPI GPIO event in s2idle, and the P16 has a second one: a PCIe device-check whose hotplug work then runs during suspend

- **Where:**
  - patch lines 256–283: `acpi_gpio_s2idle_dispatch()` walks every event on
    `acpi_gpio_wake_events`;
  - patch lines 385–405 and 414–418: `pwrap_s2idle_wake()`, and ops with no `begin`/`end`;
  - `docs/ec-s2idle-wake.md` lines 60 and 147–150.
- **Requirement:** the objective says the laptop stays asleep through EC housekeeping and
  resumes for genuine wake reasons. The design says `->wake()` "does what
  `acpi_s2idle_wake()` does". AC5 requires no locking violations.
- **Evidence (BIOS 300 tables):**
  - `\_SB.GIO0._AEI` (SSDT4 2733–2746) declares **two** `GpioInt (Edge, ActiveLow,
    ExclusiveAndWake)` pins: 0x14 (the EC) and **0x5F**.
  - `\_SB.GIO0._EVT` (DSDT 15809–15832), Case 0x5F, runs
    `Notify (^^PCI6.RP0.NVM, One)`: `ACPI_NOTIFY_DEVICE_CHECK` on the NVMe under a root port.
  - Both pins are wake IRQs, so both go on the list, and dispatch services both alike.
- **What changes on the P16 when pin 95 fires during s2idle:**
  1. **No resume.** Before 0004, the wake IRQ resumed the laptop, and `_EVT(0x5F)` ran after
     resume. Now the device-check produces no wakeup event, so `->wake()` goes back to sleep.
     x86 doesn't do this: `acpi_s2idle_wake()` services only the EC's GPE in suspend, and
     treats any other GPE as a genuine wakeup (`acpi_ec_dispatch_gpe()` returns true for a
     non-EC GPE).
  2. **Hotplug work during suspend.** `acpi_bus_notify()` queues device-check work with
     `acpi_hotplug_schedule()` on `kacpi_hotplug_wq` (bus.c:623, osl.c:1219). That queue isn't
     freezable, and `acpi_os_wait_events_complete()` doesn't flush it (osl.c:1170–1180). So
     `acpi_device_hotplug()` (scan lock, device rescan) runs while every device is
     noirq-suspended, and the system goes back to idle under it. x86 prevents this:
     `acpi_s2idle_begin()` takes `acpi_scan_lock` and `acpi_s2idle_end()` releases it
     (sleep.c:728–845). power_wrap's ops have neither.
  3. **Lost wakeups become reachable.** The "at most two wakeup IRQs" case in the doc's limits
     can now happen. EC `_EVT` sleeps for at least 100 ms. If pin 95 and the keyboard fire in
     that window, the keyboard's `pm_system_irq_wakeup()` finds both slots full and doesn't
     raise abort. Both GPIO events are then cancelled and rearmed, and the laptop sleeps with
     the keyboard IRQ disabled until something else resumes it.
- **Status:** PLAUSIBLE, not reproduced. I couldn't verify two things:
  - whether BIOS 305 still declares pin 0x5F;
  - whether its IRQ is requested on the laptop. A second "ACPI:Event" line in
    `/proc/interrupts`, or `NVDA9221:00` pin 95 in `/sys/kernel/debug/gpio`, would show it.

  I also don't know what triggers pin 95 or how often.
- **Suggested fix (simplest first):**
  - **(a)** Service only the events the platform says are housekeeping, and treat any other
    fired ACPI GPIO event as a genuine wakeup, as x86 does with non-EC GPEs. For example,
    `acpi_gpio_s2idle_dispatch()` could take the controller's ACPI handle and the pin, or a
    filter, from power_wrap. power_wrap would name the EC's line, found from the EC device or
    hard-coded for the N1x laptops, which it already identifies.
  - **(b)** Independently, add `->begin`/`->end` that call
    `acpi_scan_lock_acquire()`/`acpi_scan_lock_release()`, exactly as `sleep.c` does.
  - **(c)** Add a second wake event, pin 95, to the harness. Fix the doc's "The P16 has one
    such event".
- **Consequence for the tests:** `t-ec-s2idle.sh`'s check "no device or pin named in its code"
  enforces the generic design that causes this, so it would change with (a).

### R1-02 (Minor): the docs state a P16 fact that the firmware contradicts

- **Where:** `docs/ec-s2idle-wake.md` lines 147–150 say "The P16 has one such event". The
  patch header (lines 53–54) and doc line 60 present "Nothing here knows about NVDA9221 or
  pin 20" as a property, which implies one event.
- **Requirement:** docs and headers must not claim anything the code or the hardware doesn't
  bear out (brief).
- **Evidence:** SSDT4 `_AEI` declares two ExclusiveAndWake pins (R1-01).
- **Fix:** correct the count and describe pin 0x5F's behaviour under 0004, or the decision
  made in R1-01.

### R1-03 (Nit): the harness models `handle_edge_irq()`, but mt-eint runs `handle_level_irq()` for every line

- **Where:** `tests/ec-s2idle/stubs-irq.h` lines 5, 12, 141–163, and the doc's Tests section.
- **Evidence:** mtk-eint.c:737–738 calls
  `irq_set_chip_and_handler(virq, &mtk_eint_irq_chip, handle_level_irq)` for every pin, and
  `mtk_eint_set_type()` never switches handler.
- **Impact:** none that I found. `handle_level_irq` does `mask_ack_irq()` first, and that ack
  clears mt-eint's status for the edge that woke the system. The wakeup and
  disabled-while-pending paths then reach the same `irq_can_handle_pm()` and
  `irq_can_handle_actions()` outcomes as the model. `check_irq_resend()` keys on the trigger
  type (edge), not on the flow handler. The model's claim to be 7.3's `handle_edge_irq()` path
  is still inaccurate.
- **Fix:** describe the fake as `handle_level_irq()` on an edge-typed line, with the ack
  first, or model that.

### R1-04 (Nit): the "not a wakeup IRQ" unit check passes for the wrong reason

- **Where:** `tests/ec-s2idle/cases-race.c:95`:
  `checki("not a wakeup IRQ: false", 0, clear_wake_irq_pending(10))`.
- **Evidence:** IRQ 10 is not requested, so it is never `IRQS_SUSPENDED`. The check passes
  through the `IRQS_SUSPENDED` test, not the wakeup test. The mutant that drops
  `!irqd_is_wakeup_set()` survived the whole harness.
- **Inputs where they differ:** a requested non-wake IRQ after `suspend_device_irqs()` has
  `IRQS_SUSPENDED`. The original returns false. The mutant returns true and clears that IRQ's
  `IRQS_PENDING`, so its interrupt is never replayed at resume. Dispatch only passes wake IRQs,
  so the difference is reachable only through direct use of the new IRQ-core API.
- **Fix:** request a non-wake IRQ, call `suspend_device_irqs()`, set `IRQS_PENDING`, then
  assert false and that the pending bit is untouched.

### R1-05 (Nit): the harness has one ACPI GPIO wake event, so multi-event dispatch is untested

- **Where:** `tests/ec-s2idle/harness.c` `begin()`, which allocates only `ec_event`.
- **Evidence:** the mutant `continue` → `break` in `acpi_gpio_s2idle_dispatch()` survived.
  With two events in list order (pin 20 then pin 95), when only pin 95 fired, the original
  services pin 95, and the mutant stops at pin 20 and returns 0 (resume as unrelated).
- **Also untested:** two events in one dispatch (two cancels), and rearm's
  `pm_wakeup_clear()` order across two IRQs. These are real on the P16 per R1-01.
- **Fix:** add a second wake event (pin 95's `_EVT` effect) with cases for:
  - pin 95 alone;
  - EC plus pin 95;
  - EC plus pin 95 plus keyboard: the documented two-slot limit, so the outcome is pinned
    down.

## Severity Summary

- **Critical:** none.
- **Major:** R1-01, at patch lines 256–283 (`acpi_gpio_s2idle_dispatch`) and 385–418
  (`pwrap_s2idle_wake`, ops without `begin`/`end`), and `docs/ec-s2idle-wake.md`:60.
- **Minor:** R1-02, at `docs/ec-s2idle-wake.md`:147–150 and patch header lines 53–54.
- **Nit:**
  - R1-03: `tests/ec-s2idle/stubs-irq.h`:5–12, 141–163;
  - R1-04: `tests/ec-s2idle/cases-race.c`:95;
  - R1-05: `tests/ec-s2idle/harness.c` `begin()`.

## Answers to the coordinator's specific questions

- **Edge replay:** yes. `IRQS_PENDING` is dropped under `desc->lock` before the method runs.
  A new edge during `_EVT` is either latched by mt-eint (masked by `irq_disable =
  mtk_eint_mask`) or marked pending, and is taken once on rearm or resume. A `return true`
  after servicing doesn't replay, because resume's `__enable_irq` sees no `IRQS_PENDING`.
  The helper is minimal and correctly locked: desc lock only, and it doesn't need the bus
  lock. No existing API does this.
- **Wakeup detection:** the flag is sound, minimal and identical in behaviour to x86.
  - Lid-open, PWRB 0x02, battery alarm, chromeos_tbmc and `acpi_pm_notify_handler` all become
    hard wakeups between `->prepare` and `->restore` on N1x laptops only.
  - There is no set/clear race: every path after `->prepare` reaches `->restore`, and
    `->restore` flushes Notify work before clearing.
  - Other platforms see no change: the flag defaults to false and only power_wrap sets it, and
    x86 is excluded by `#if`.
- **Accounting:**
  - **One EC event:** balanced; tested and traced.
  - **EC plus keyboard:** resumes in both orders.
  - **Before the first sleep:** handled without idling.
  - **Two ACPI GPIO events:** two cancels and two clears, which balance as long as both IRQs
    got a slot. With EC, pin 95 and a third source, a wakeup can be lost (R1-01, item 3).
- **gpiolib locking and lifetime:** sound; see Section 2. The synchronous call uses the same
  `event->handler` the thread runs, with the same argument (`_EVT(pin)`, `_Exx`/`_Lxx`).
- **power_wrap registration:** correct. Gating, probe failure (registers nothing) and unbind
  (impossible) are verified, and so is AC4.
- **Harness fidelity:** see R1-03, R1-04 and R1-05. No fake hides a bug in the mechanism. The
  single-event model hides R1-01's multi-event behaviour.
- **check.sh / lib-ec-wake.sh:** correct and tested, and shellcheck 0.9.0 is clean.

## What's Done Well

- **Clearing order:** the trigger is cleared *before* `_EVT`. That one ordering decision
  handles both the lost-event and the double-`_EVT` risks, and the reasoning in the header is
  right.
- **Flag over count:** choosing the flag over a wakeup-count comparison is correct and well
  argued. It keeps the change upstream-shaped, and arm64 can grow a generic s2idle `->wake()`
  on top of it later.
- **Mirroring `acpi_s2idle_wake()`:** the `->wake()` structure follows it closely, including
  `pm_wakeup_clear(irq)` before the rearm. That avoids the two-slot record filling up across
  housekeeping wakes, and the harness checks it.
- **The harness:** it compiles the *patched* source rather than a copy, checks
  atomic-context and lock misuse, models both latching hypotheses, and 14 of 17 independent
  mutants failed it.
- **Honest docs:** "not yet run on a P16", the ignore_wake removal path, the check.sh warning
  and the TODO follow-ups are all clear.
