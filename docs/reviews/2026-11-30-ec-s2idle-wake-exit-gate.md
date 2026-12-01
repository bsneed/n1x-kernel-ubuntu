# Exit-gate review: suspend-to-idle EC wakeup filter for N1x laptops (PR #5)

Third and final review of the series, after
[2026-11-30-ec-s2idle-wake-initial.md](2026-11-30-ec-s2idle-wake-initial.md) (R1) and
[2026-11-30-ec-s2idle-wake-rereview.md](2026-11-30-ec-s2idle-wake-rereview.md) (R2). This is a
fresh, full review of the whole change. I read the earlier reports only after my own pass.

**Did this round find a new correctness or safety issue? No.** I found nothing in 0004's kernel
code that loses, doubles or replays an EC event, misses a genuine wake, breaks lock ordering, or
changes behaviour outside N1x laptops beyond the documented genirq line. There are three new
findings: one Minor (a gap in the hardware test plan and the docs, which you asked about) and two
Nits.

**Verdict: PASS the exit gate.** The PR can go to the hardware test. G-01 should be folded into
that test plan before the run. It's a plan change, not a code change. G-02 and G-03 can be
fixed, or rejected with a reason, without another review round.

## Summary

0004 gives N1x laptops (MT8901 with `NVDA0200`) `platform_s2idle_ops` from power_wrap, modelled on
x86's `acpi_s2idle_wake()`:

- **Wakeup filter.** When the EC's ACPI GPIO event (`NVDA9221:00` pin 20) alone woke the system,
  `->wake()` runs its `_EVT` while still suspended, flushes the `Notify` handlers, and resumes
  only if one of them reported a wakeup.
- **Supporting changes.**
  - an ACPI wakeup flag (`acpi_s2idle_set_wakeup()`), so lid and `PWRB` notifies are hard
    wakeups;
  - `acpi_scan_lock` held from `->begin()` to `->end()`;
  - a gpiolib wake-event list with dispatch and rearm;
  - `clear_wake_irq_pending()` in the IRQ core;
  - a one-line genirq fix that clears `IRQS_REPLAY` in `irq_pm_handle_wakeup()`.

**Assessment of the code.** It is correct as far as source reading, the harness and my mutants
can show. I traced every claim in the patch header against the n1x7 tree on spark1 (7.3 + Omarchy
+ 0001–0003), not against the patch's own text. Each claim holds:

- the IRQ core's resend and replay behaviour;
- the s2idle loop and the order of the platform ops;
- the PM core's wakeup accounting;
- button.c's wakeup reporting;
- the workqueues that `acpi_os_wait_events_complete()` flushes;
- the takers of `acpi_scan_lock`;
- mt-eint's flow handler and masking.

**Verification limits:**

- Nothing ran on a P16 (I was not to touch rtx24).
- AC1, AC2, AC3 and the hardware half of AC5 are hardware-only.
- The most important open risk for a daily driver is in G-01: on this firmware, the EC's `_EVT`
  has never run while LPS0 is "entered". 0004 makes it do that on every housekeeping event, which
  could be dozens of times in one long sleep.

## Scope and Evidence

- **Review date:** 2026-12-01 (the file uses the series' date, as the brief asked).
- **Reviewed:** `9d2b0ba7c719433450410e989ee432a94884c882..1de5537e64a0d0ff788acddb4437076144893769`
  (10 commits, `7ad71a2` … `1de5537`). Base is `origin/bsneed/i2c-hid-probe-retry`.
- **Checkout:** a detached, clean worktree at `1de5537`. No staged, unstaged or untracked input
  was reviewed; this report is the only untracked file.
- **Contract:** AC1–AC8 and the five scrutiny points in the brief. The repo has no AGENTS.md or
  REVIEW.md, so I used README.md, patches/ubuntu/README.md, patches 0001–0003 and their docs,
  tests/ and scripts/lib.sh as conventions.
- **Independence:** I formed my findings before opening R1, R2 or either resolution record. The
  candidates I recorded before reading them are G-01, G-02 and G-03 below. I had read the
  project-memory note on 0004 (a design summary, no review conclusions) before the pass.

### Kernel source read (n1x7 tree on spark1)

- **`kernel/irq/`:**
  - `pm.c`, in full;
  - `resend.c` (`check_irq_resend()` and `irq_sw_resend()`, including the `hlist_unhashed()`
    guard against double queueing);
  - `chip.c` (`irq_can_handle_pm()`, `irq_can_handle_actions()`, `handle_simple_irq()`,
    `handle_fasteoi_irq()`);
  - `manage.c` (`__enable_irq()`).
- **`kernel/power/suspend.c`:** `s2idle_enter()`, `s2idle_loop()`, every `platform_*` wrapper,
  `suspend_enter()` and `suspend_devices_and_enter()`.
- **`drivers/base/power/wakeup.c`:** `pm_wakeup_pending()`, `pm_system_wakeup()`,
  `pm_system_cancel_wakeup()`, `pm_wakeup_clear()`, `pm_system_irq_wakeup()` (two slots),
  `pm_wakeup_ws_event()`, `pm_wakeup_dev_event()`.
- **Device PM core:** `drivers/base/power/main.c` `dpm_prepare()`, and `drivers/base/dd.c`
  `wait_for_device_probe()`.
- **`drivers/acpi/`:**
  - `button.c`: lid and power button notify, and wakeup init, which is unconditional;
  - `device_pm.c`: `acpi_pm_wakeup_event()` and `acpi_pm_notify_handler()`;
  - `osl.c`: `acpi_os_wait_events_complete()` and the three workqueues;
  - `scan.c`: every `acpi_scan_lock` taker, `acpi_scan_clear_dep_queue()`, `acpi_table_events_fn`;
  - every `acpi_dev_clear_dependencies()` caller.
- **`drivers/pinctrl/mediatek/mtk-eint.c`:**
  - the chip ops: `.irq_disable` is `mtk_eint_mask`, so disabling masks the line at once;
  - the flow handler: `handle_level_irq` for every line;
  - the chained handler, `set_type`, `set_wake`, suspend and resume.
- **`drivers/soc/mediatek/power_wrap/`:**
  - `power_wrap.c`: probe, the `NVDA0200` gate, `suppress_bind_attrs`, and no remove;
  - `power_wrap_lps0.c`: LPS0 entry in `suspend_noirq`, exit in `resume_noirq`.
- **`drivers/platform/arm64/nvidia-ffa-ec.c`:** send retries are bounded (10 ms deadline).
- **Fixtures:** `tests/fixtures/linux-7.3/kernel/irq/pm.c`, `.../drivers/acpi/device_pm.c` and
  `linux-7.3-omarchy/.../gpiolib-acpi-core.c` are byte-identical (sha256) to the n1x7 tree.

### Commands and results

| What | Where | Result |
|---|---|---|
| `bash tests/run.sh` | spark1, `git archive 1de5537` in `review-probes/gate-1de5537` | **1389 passed, 0 failed, 3 skipped**. The skips are shellcheck of the DKMS scripts: no shellcheck on the host. |
| `bash tests/run.sh` | Mac | 56 FAIL. Not the change: macOS has bash 3.2 and BSD `paste`/`head`, and the suite requires bash ≥ 4.4. Not counted as evidence. |
| `t-ec-s2idle.sh` alone (my runner) | spark1 | 614 passed, 0 failed |
| `patch -p1 --forward --batch --fuzz=0` of 0004 | a full copy of the n1x7 build tree | all 10 files, exit 0 (AC6) |
| `make W=1` of `kernel/irq/pm.o drivers/acpi/device_pm.o drivers/gpio/gpiolib-acpi-core.o drivers/soc/mediatek/power_wrap/power_wrap{,_s2idle}.o` | `ubuntu:26.04` container, gcc 15.2.0, the n1x7 `.config` | exit 0, **no warnings** from the touched files |
| `make -j20 vmlinux modules` | same | **exit 0** (AC8). `vmlinux` linked, and all new symbols are in `System.map`. The only warnings are pre-existing `-Wframe-larger-than` in unrelated files (`fs/binfmt_elf.c`, `arm-smmu-v3.c`, `ublk_drv.c`). |
| `scripts/checkpatch.pl --strict --no-tree` on 0004 | same tree | 0 errors. 1 warning (MAINTAINERS for a new file). 1 check (`extern` prototype in interrupt.h, matching its three neighbours). 0003 has a similar profile. |

### Mutants

I ran each mutant on an isolated copy. Line counts were kept, so the patch still applies and each
failure is behavioural.

**22 of 23 killed.** These are the counts of failed checks out of 614:

| Mutant | Failed checks |
|---|---|
| `IRQS_REPLAY` kept | 7 (the held-resend keyboard case, and pin 0x5F) |
| no `pm_system_cancel_wakeup()` | 51 |
| no flush in `->wake()` | 44 |
| no `pm_wakeup_clear()` | 15 |
| no other-event check | 17 |
| no scan lock | 53 |
| `->restore()` leaves the flag set | 1 |
| no flag | 32 |
| `clear_wake_irq_pending()` always true | 28 |
| "triggered" ignores armed | 83 |
| no `NVDA0200` gate | 5 |
| line check bypassed | 6 |
| `IRQS_PENDING` not cleared | 77 |
| no flush in `->restore()` | 1 |
| first `pm_wakeup_pending()` skipped | 154 |
| second `pm_wakeup_pending()` skipped | 13 |
| no rearm | 48 |
| wake-list `list_del` dropped | 2 |
| `->end()` does not release | 25 |
| flag forced true | 1 |
| trigger forgotten after `_EVT` | 35 |

**Survivor:** "`s2idle_handled` never reset". It is equivalent: `acpi_gpio_s2idle_rearm()` is
only called right after a successful dispatch of the same, only, named event. So a stale flag
always names an IRQ that is being rearmed anyway.

Three mutants are caught by only one check each:

- `->restore()` leaves the flag set;
- flag forced true;
- no flush in `->restore()`.

That is thin but real coverage. I attribute each kill to the harness checks named in the output,
not to any other suite.

### Attacks attempted that found nothing

**Lost or doubled EC event:**

- An edge during `_EVT`, on the masked line: either latched by the controller or marked pending
  by `handle_level_irq()`. It is replayed by the rearm (a new wakeup) or by resume.
- A rearm resend that lands on the armed line (`IRQS_REPLAY`): the fix covers it.
- A tasklet resend still queued when a genuine edge arrives. `irq_sw_resend()` won't double-add.
  Two edges merge into one replay, which is edge semantics.
- A resume after dispatch: the trigger was forgotten, so `_EVT` isn't replayed.

**Missed genuine wake:**

- The keyboard before, during, or after dispatch. It takes a slot and adds to `pm_abort_suspend`,
  and the single cancel can't drop the count below 1.
- The keyboard after the second `pm_wakeup_pending()`. `pm_wakeup_clear(72)` moves it from slot
  1 to slot 0, and `s2idle_enter()` sees `abort > 0`.
- The lid and `PWRB 0x02`: `devm_acpi_button_init_wakeup()` is unconditional, and the flag makes
  them hard wakeups.
- Three IRQs with the two slots full: dispatch refuses when another ACPI GPIO event fired, and
  otherwise `abort ≥ 2` before the single cancel.

**Accounting:** `pm_wakeup_pending()` turns `events_check_enabled` off on the first hit, so only
`pm_abort_suspend` counts afterwards. That matches x86 and only matters to `wakeup_count` users.

**Locks:**

- **Order:** `acpi_scan_lock` → `acpi_gpio_wake_events_lock` → AML / interpreter, the same in
  probe and hot-remove.
- **Flush deadlocks:** `acpi_os_wait_events_complete()` flushes only `kacpid` and
  `kacpi_notify`. Hotplug runs on `kacpi_hotplug_wq`, clear-dep is async, and table events go to
  the system workqueue, so the flush can't wait on a scan-lock taker.
- **Device hotplug lock:** `acpi_device_hotplug()` holds `lock_device_hotplug()` while it blocks
  on the scan lock. Nothing on the s2idle resume path takes `lock_device_hotplug()`.

**Flag lifetime:**

- `->prepare()` runs from `platform_suspend_prepare_late()`. Every later failure path reaches
  `platform_resume_early()` → `->restore()`.
- `->end()` runs on every path after `->begin()`.
- The flag can't stay set or leak: the code is compiled only without
  `ACPI_SYSTEM_POWER_STATES_SUPPORT`, and only the N1x ops set it.
- After `->restore()`, x86's ordering is preserved (flush, then clear).

**Gating:**

- GB10 has no `NVDA0200`, so no ops are registered.
- x86 can't build power_wrap (`depends on ARM64`) and keeps `sleep.c`.
- Other arm64 ACPI systems register no ops, and the flag stays false.
- `ignore_wake` means `has_event` is false, so the ops are inert.

**Crash paths:**

- `dev_name(event->controller)` is safe: `acpi_gpiochip_add()` returns early without a parent.
- The list entry is removed under the mutex before `free_irq` and `kfree`.
- `irq_get_irq_data()` NULL is handled.

**Blocking in `->wake()` with the lid closed:**

- The `_EVT` AML contains `Sleep(100)` and FF-A sends, whose retry is bounded at 10 ms.
- The `Notify` handlers on BIOS 300's EC path (thermal, battery, button, video, `ATKD`) take
  only their own locks.
- Nothing waits on the suspending task.

## Checklist Results

### 1. Panic & Crash Paths

**No issues found.** In scope: every dereference and string compare in the new gpiolib and
power_wrap code, `irq_get_irq_data()`, the desc lookup in `clear_wake_irq_pending()`, and the list
lifetimes.

- `event->controller` is the gpio_chip's parent, which is never NULL for an ACPI GPIO chip
  (`acpi_gpiochip_add()`, and `acpi_gpiochip_request_interrupts()` returns early without one).
- No narrowing casts or indexing were added.

### 2. Concurrency & Thread Safety

**No new issues.** The lock order, the flushes, and the interleavings with the EC IRQ, the s2idle
loop, the rearm, the resend tasklet and resume are traced under "Attacks attempted".

- `clear_wake_irq_pending()` takes `desc->lock`, which serialises it against `handle_level_irq()`
  on the same line.
- The triggered-scan in `acpi_gpio_wake_irq_triggered()` is lockless. That's documented and
  harmless: an event that fires after the read raises an uncancelled wakeup.

**Known window, shared with x86: G-03.**

### 3. Resource Management

**No issues found.**

- Each list entry is added once per requested wake IRQ and removed before `free_irq`.
- Nothing is allocated, and there is no unbounded growth.
- `acpi_scan_lock` and the flag are balanced on every path. The `->end()` and `->restore()`
  mutants are killed.

### 4. Error Handling & System Boundaries

**No issues found.**

- A failed `enable_irq_wake()` still adds the event to the list. Dispatch then sees it not
  wakeup-set and resumes. That fails safe, and the harness covers it.
- A missing line logs once and leaves the ops inert.
- `->begin()` can't fail.

### 5. Input Validation & Security

**Not applicable beyond the following.** The patch adds no input from user space. The new
capabilities are kernel-internal: AML runs from the suspending task, and a global lock is held
across suspend. Both are justified by the requested behaviour and mirror x86. No dependencies
were added.

### 6. Semantic Correctness

**One Nit: G-02.** Every header claim I checked against the source holds:

- the `IRQS_REPLAY` mechanism;
- that `clear_wake_irq_pending()`'s condition is exactly "fired and not rearmed";
- the level-trigger contrast with x86's SCI;
- the order of `->prepare()` and `->restore()`;
- the scan-lock takers;
- the gating table.

**Answer to scrutiny point 2 (the `IRQS_REPLAY` line):**

- `irq_pm_handle_wakeup()` is reached only from `irq_can_handle_pm()` with `IRQD_WAKEUP_ARMED`
  set. That means between `suspend_device_irqs()` (or a rearm) and resume, on any architecture.
- The line changes behaviour only when the delivery that hits an armed wake IRQ came while
  `IRQS_REPLAY` was set. Without it, that trigger sits with `IRQS_PENDING` until the line's next
  real interrupt, because every resend returns `-EBUSY`. With it, the trigger is replayed once,
  at rearm or resume.
- For level interrupts nothing changes: `check_irq_resend()` drops their pending bit before it
  looks at `IRQS_REPLAY`.
- I found no path where it causes a double handler run. A queued software resend and a genuine
  edge merge into one, and `irq_sw_resend()` won't queue twice.
- It **is** a behaviour change outside N1x laptops. The narrow case is an edge wake IRQ resent
  during suspend, for example by `IRQCHIP_ENABLE_WAKEUP_ON_SUSPEND`'s `__enable_irq()`, or by a
  driver's `enable_irq()` in noirq suspend. On every architecture that interrupt now gets one
  handler call it was missing.
- The doc's "Which machines" section and the patch header say so plainly ("Everywhere: …").
  The brief required kernel/irq changes to be "minimal and justified". They are, and the AC4
  exception is disclosed, so I don't count it as a finding.

### 7. Architecture & Design

**No issues found. G-01 is the design risk on hardware.**

- Policy is in power_wrap, and gpiolib, ACPI and genirq stay generic, which a test enforces.
- The design copies x86's `acpi_s2idle_wake()` step for step.
- Handling one named event per wakeup is the conservative choice.

### 8. Test Quality

**No issues found in what the harness claims.** It extracts the real patched functions from the
fixtures, which are byte-identical to the build tree. It also does the following:

- models `handle_level_irq()` and mt-eint's non-lazy mask in 7.3's order;
- models both latching hypotheses and a resend held across the resume decision;
- models the two-slot wakeup record;
- flags atomic-context misuse.

My mutants confirm it detects the AC5 failure modes: loss, double `_EVT`, replay loop, missing
cancel, lock imbalance and sleeping in atomic context.

**What the harness does not model, which limits what its passes mean:**

- the real `s2idle_enter()` lock race;
- the abort in device noirq suspend;
- hardware retrigger;
- flow handlers other than `handle_level_irq()`;
- IRQs that `suspend_device_irqs()` never arms (G-02);
- the LPS0 `_DSM` state (G-01).

So its passes say nothing about AC4 on other irqchips. They also say nothing about firmware
behaviour, which is hardware-only.

### 9. Code Organization

**No issues found.**

- The new functions are short.
- The new file is 117 lines.
- The style matches power_wrap and gpiolib.
- `checkpatch --strict` is clean apart from MAINTAINERS and the `extern` that matches its
  neighbours.

## Findings

### G-01 (Minor): the hardware test plan doesn't exercise what's new for this firmware: the EC's `_EVT` running while LPS0 is entered, many times, through a long sleep, and how to back out

- **Where:**
  - `docs/ec-s2idle-wake.md`:202–206 ("To check on the laptop") and 225–234 ("Not known, and
    limits");
  - `TODO.md`:82–84.
- **Requirement:** scrutiny point 5 (is it safe to boot on the daily driver; could a failed or
  slow resume be more likely or harder to recover from), and AC2 over a real sleep.
- **What's new (traced in source):** power_wrap's `suspend_noirq` sends LPS0 SCREEN_OFF,
  MS_ENTRY and ENTRY, and `resume_noirq` sends their exits. On n1x7 the EC's `_EVT` always ran
  after LPS0 exit:
  - `resume_device_irqs()` runs at the end of `dpm_resume_noirq()`, after the device noirq
    resumes;
  - with `ignore_wake`, `_EVT` never ran during the sleep at all.
- **What 0004 changes:** `->wake()` runs `FFA0.ERST()`, `Sleep(100)`, `FFA0.EWAK()` and the
  query's `Notify` handlers between LPS0 ENTRY and EXIT. It does that on every housekeeping event,
  which on BIOS 305 is at least one every few seconds to minutes. Over a 14 h sleep, that is a
  firmware path nobody has exercised on this machine.
- **Why it's plausible:** x86 does the same, and R1 already noted that. But power_wrap's own
  comment says the MT8901 firmware uses these LPS0 notifications "to arm EC lid wake". Whether
  `EWAK`/`ERST` inside that window leaves the lid wake armed is exactly the kind of thing that
  only shows after hours.
- **Interaction with the reported failure:**
  - The unexplained "didn't come back after ~14.5 h in DRIPS" on unpatched n1x7 means a
    hours-long sleep is already a weak spot.
  - 0004 adds the opposite of what helped there: `ignore_wake` kept the EC quiet, while 0004
    services the EC repeatedly.
  - If an EC/FF-A call wedges inside `->wake()`, the suspending task never leaves `s2idle_loop()`.
    The lid and `PWRB` wake reasons are reported through that same EC path, so only a forced
    power-off recovers. Under n1x7 the same wedge would only have hung an IRQ thread on a running
    system.
  - The FF-A EC driver's retry is bounded at 10 ms, but a call stuck inside the secure world is
    not bounded by Linux.
- **What the plan covers:** "suspend … for several minutes. It must stay asleep … and resume on
  opening the lid, the keyboard and the power button." That proves AC1–AC3 once, after a handful
  of handled events.
- **What it misses:**
  - lid-open after many handled events;
  - an overnight run;
  - battery cost;
  - a stated way back if the laptop doesn't wake.
- **Suggested resolution (docs/TODO only, no code):**
  1. Add to "Not known, and limits": "On the P16 the EC's `_EVT` now runs between the LPS0
     `_DSM` entry and exit, repeatedly. Never exercised on this firmware before 0004; x86 does
     the same."
  2. Extend the hardware check:
     - after 15–30 minutes asleep, with several `Rearming …` lines in the log, the lid still
       wakes it;
     - then one overnight run on battery, lid closed: record the residency (`Standby-DRIPS`
       time, if power_wrap or `/sys/kernel/debug` exposes it), the number of handled EC events,
       and the battery drop.
  3. State the escape hatch in the doc and TODO: boot the n1x7 entry, or add
     `gpiolib_acpi.ignore_wake=NVDA9221:00@20`, which makes 0004's ops inert (`->begin()` doesn't
     find the line). Both are already true (doc table line 173), but they are written as
     migration notes, not as a rollback.
  4. Do the first long runs with `pm_debug_messages=1` and a persistent journal, so a failed
     resume leaves the last decision on disk.

### G-02 (Nit): `acpi_gpio_wake_irq_triggered()` reads a wake IRQ that `suspend_device_irqs()` never arms as "triggered" for the whole suspend

- **Where:**
  - patch lines 331–341 (`acpi_gpio_wake_irq_triggered()`);
  - the "another event fired" loop in `acpi_gpio_s2idle_dispatch()` (392–398).
- **Requirement:** the helper's comment says it tells whether the IRQ "triggered while the
  system is suspended". R2 enumerated every state of another list event, but missed this one.
- **Trigger:**
  - `suspend_device_irqs()` skips nested-thread descriptors entirely
    (`irq_settings_is_nested_thread()`, `kernel/irq/pm.c`), so they are never
    `IRQD_WAKEUP_ARMED`.
  - `enable_irq_wake()` on such an IRQ still sets `IRQD_WAKEUP_STATE`.
  - Those are the IRQs of GPIO controllers on sleeping buses, such as I2C expanders and PMIC
    GPIO, which gpiolib gives nested threaded irqchips.
  - If any ACPI GPIO wake event on any controller is on such a chip, its IRQ is "set and not
    armed" from suspend to resume.
- **Impact:**
  - Dispatch always returns false, so every EC event resumes.
  - The result is n1x7's behaviour, with a `pm_pr_dbg` line naming the other IRQ on every wake.
  - It fails safe, and it isn't reachable on the P16: BIOS 300 has one `_AEI`, `GIO0`'s, on
    mt-eint (an MMIO controller).
  - It is a latent mismatch between what the generic helper says and what it does. That would
    surface if this went upstream or to another N1x board.
- **Suggested resolution (either):**
  - Ask the IRQ core instead of reading `irqd` flags. Add a read-only twin of
    `clear_wake_irq_pending()`'s test (`IRQS_SUSPENDED && irqd_is_wakeup_set`, under
    `desc->lock`) and use it for the other events. That is the same predicate the found event
    already uses, so the two tests can't disagree. Add a harness case with a never-armed wake
    IRQ.
  - Or, minimally, say in the helper's comment and the doc that a wake event whose IRQ isn't
    armed in suspend (nested-thread) disables the filter.

### G-03 (Nit): the remaining `acpi_scan_lock` window is named, but not what it does: the suspend hangs

- **Where:**
  - patch lines 151–154;
  - `docs/ec-s2idle-wake.md`:161–163.
- **Trigger:**
  1. A probe that calls `acpi_dev_clear_dependencies()` (gpiolib, an I2C adapter, the battery)
     queues `acpi_scan_clear_dep_fn()` with `async_schedule_dev_nocall()`.
  2. `->begin()` takes the lock before that async item runs.
  3. The item blocks on the lock.
  4. `dpm_prepare()` → `wait_for_device_probe()` → `async_synchronize_full()` waits for the item,
     while the item waits for the suspending task.
- **Result:** a permanent hang in the suspend path, with user space frozen. To the user, the
  laptop looks like it went to sleep and never comes back.
- **Likelihood:** I confirmed the sequence in `dd.c:816–824`, `main.c:2295` and
  `scan.c:2427–2453`. It needs a probe that clears a dependency with consumers left unmet, which
  in practice happens only during boot enumeration. x86 has the same window, and R2 agreed.
- **Why it matters anyway:** this is the one way 0004 can turn "suspend right after boot" into a
  power-cycle. A user who reports "it never woke" ought to find that in the doc.
- **Suggested resolution:** add one clause to the header and the doc: "…before `dpm_prepare()`
  waits for async work, which then waits for the lock forever: a suspend started during boot
  enumeration could hang (x86 has had that window since it began to hold the lock)."

## Severity Summary

| ID | Severity | Where | Summary |
|---|---|---|---|
| G-01 | Minor | `docs/ec-s2idle-wake.md`:202–234, `TODO.md`:82–84 | The hardware test plan and "Not known" omit `_EVT` running inside the LPS0 window on this firmware, long sleeps, and a stated rollback |
| G-02 | Nit | 0004 `acpi_gpio_wake_irq_triggered()` (patch 331–341, 392–398) | A wake IRQ that `suspend_device_irqs()` never arms (nested-thread) reads as triggered; fails safe, not reachable on the P16 |
| G-03 | Nit | 0004 header 151–154, `docs/ec-s2idle-wake.md`:161–163 | The clear-dep/async window is named, but not its consequence (the suspend hangs) |

There are no Blocker or Major findings. No finding is in a code path the P16 reaches today.

## Prior Finding Resolutions

I read R1, R2 and both resolution records after my pass. I agree with their conclusions and
resolutions, with one addition.

| ID | My verdict | Evidence |
|---|---|---|
| R1-01 (Major) | **Fixed.** Agree. | Only the named event is handled, with refusal when another fired. The scan lock is held, and pin 0x5F's hotplug runs after `->end()`. Re-traced in source, and mutants M05 and M06 are killed. |
| R1-02 (Minor) | **Fixed.** Agree. | The doc table and the header describe both `_AEI` events. BIOS 305 is still a TODO, correctly. |
| R1-03 (Nit) | **Fixed.** Agree. | The harness `handle_level_irq()` matches `chip.c` and `mtk-eint.c:738` in the n1x7 tree. |
| R1-04 (Nit) | **Fixed.** Agree. | Not re-run separately. My "clear_wake_irq_pending always true" mutant is killed (28). |
| R1-05 (Nit) | **Fixed.** Agree. | The multi-event cases exist, and M05 is killed (17). |
| R2-01 (Minor) | **Fixed.** Agree. | The header and doc give the keyboard path. The `IRQS_REPLAY` mutant fails the held-resend keyboard case: 4 of its 7 failures are in that case. The R1 record's "refuted" is marked wrong with a dated correction. |
| R2-02 (Nit) | **Fixed.** Agree. | `acpi_scan_hotplug_enabled()` is listed, with the frozen-user-space argument. |

**The addition:** R2's statement that the detection test "is right in every state the other IRQ
can be in" misses the never-armed state. That is G-02, and it fails safe. Every prior finding is
resolved, and none remains open.

## Hardware-only criteria

- **AC1:** housekeeping sleeps.
- **AC2:** the lid wakes it.
- **AC3:** the keyboard and power button wake it.
- **The firmware half of AC5:** whether mt-eint latches an edge while masked; whether the EC
  line re-asserts during `_EVT`.
- **G-01's long-sleep behaviour.**

The harness shows the kernel side of each. Only rtx24 can show the firmware side.

## What's Done Well

- **The design copies a mainline precedent.** It follows x86's `acpi_s2idle_wake()` step for
  step, including the scan lock and the flush-then-clear in `->restore()`. Every deviation is
  argued from source.
- **Fail-safe defaults everywhere:**
  - line not found: inert;
  - another event fired: resume, handle nothing;
  - `enable_irq_wake()` failed: resume;
  - `ignore_wake`: the old behaviour.
- **Platform policy stays in power_wrap,** and a test enforces that no device or pin leaks into
  generic code.
- **The harness is unusually good.** It runs the real patched functions extracted from
  byte-identical fixtures, models the controller's actual flow handler, and its mutation claims
  reproduced. In my run, 22 of 23 mutants died and the survivor is equivalent.
- **The review record is honest.** The R1 "refuted" claim was kept and marked wrong instead of
  quietly rewritten.
