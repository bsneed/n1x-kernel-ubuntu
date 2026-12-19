# Exit-gate review, slice B: patches and docs of the move to Canonical's 7.0.0-2027.28

## Summary

PR 1 rebases this packaging onto Canonical's `linux-nvidia-bos` 7.0.0-2027.28. Slice B covers
the kernel patches (0002 and 0003 ported, 0004 ported from PR #5, and 0010–0018, the upstream
r8152 RTL8157/RTL8159 series), their tests and fixtures, `scripts/lib-ec-wake.sh`, and the
docs. The patches are in good shape:

- All twelve apply in order with `--fuzz=0` to a fresh `dpkg-source -x` plus reconstruct of the
  pinned `.dsc`.
- Every file they touch compiles against Canonical's config with gcc 15, with no warnings.
- 0002 and 0003 add and remove exactly the lines their 89489ea originals did. 0002's shutdown
  hunk is placed correctly for 7.0.
- 0004 is PR #5's code with one gate rewritten. It is correct against 7.0's suspend, IRQ and PM
  code, and it is limited to MT8901 machines that have `NVDA0200`.
- 0010–0018 match upstream byte for byte in their diffs, authors, dates, messages and trailers.

The docs are accurate against the scripts and patches, their links resolve, and they agree on
keeping `gpiolib_acpi.ignore_wake`. The GRUB claims hold on the P16's own GRUB 2.14 sorter.

One correctness defect remains, in `docs/rebase.md` (G-B1). Its carried-patch check decides
from the reverse dry-run alone. In the most likely way the r8152 patches will go, it calls a
patch that Canonical carries in full "partly carried" and says to rebase it. That happens when
Canonical's tree has the whole series, or its v7.1 half. I reproduced both cases on fresh trees.

**Verdict: slice B does not pass the exit gate as it stands, on G-B1 alone.** G-B1 is a docs-only
fix. The kernel patches, tests and fixtures in this slice add no correctness or safety issue.

## Scope and Evidence

- **Date:** 2026-12-18.
- **Kind of review:** a fresh, full review of a frozen snapshot, slice B.
- **Repository:** `/home/bsneed/work/n1x-kernel-ubuntu-rc5-gate-b`, a detached worktree.
- **Base:** `89489ea17dcbdcdc8c02c4aa5f590d0b3a28bc20`.
- **Head:** `37795dbaca1a33a82a980ca399058ed250c4d1f7`.
- **Range:** `89489ea..37795db`.
- **Uncommitted inputs:** none. `git status` was clean before this report was written.
- **Contract:** `/home/bsneed/work/n1x-loops-scratch/canonical-rc5-pr1/int/review-contract.md`
  (W2, W4, Acceptance). C-1 is judged in its current state.
- **Slice:**
  - `patches/ubuntu/*` and its README;
  - `tests/t-i2c-hid*.sh`, `tests/t-i2c-mt65xx.sh`, `tests/t-ec-s2idle.sh`, `tests/ec-s2idle/*`,
    `tests/t-r8152.sh`, `tests/t-ec-wake.sh`;
  - `tests/fixtures/linux-nvidia-bos-7.0.0-2027.28/`;
  - `scripts/lib-ec-wake.sh`;
  - `README.md`, `TODO.md` and every changed doc except `docs/install.md` and
    `docs/rehearsal/`.
- **Independence:**
  - Everything up to "Prior findings" was written before reading
    `docs/reviews/2026-12-18-canonical-rc5-*`.
  - Commit subjects were visible in `git log` (for example "Say to keep ignore_wake"), and so
    was C-1's wording in the contract.
  - I read PR #5's version of 0004 from the branch `bsneed/n1x-ec-s2idle-wake` (c6e5938) to
    diff the port. I did not read PR #5's reviews.

### Commands and results

The scratch directory is `/home/bsneed/work/n1x-loops-scratch/canonical-rc5-pr1/gate-B/`, and it
was emptied afterwards.

1. **`bash tests/run.sh` on the worktree:** 2297 passed, 0 failed, 4 skipped, exit 0.
   - The skips: `dsc` (no `build/dl`) and three `shellcheck` checks (not installed).
   - Single files run on an isolated copy (`git archive HEAD`) with a minimal runner:
     `t-ec-s2idle.sh` 622/0, `t-i2c-hid-retry.sh` 362/0.
2. **Fresh tree:** `dpkg-source --no-copy -x` of the pinned `.dsc`, with all three files'
   SHA-256 equal to `sources`, then `bash debian.nvidia-bos/reconstruct`.
   - Every fixture under `tests/fixtures/linux-nvidia-bos-7.0.0-2027.28/` is byte-identical to
     the same path in that tree (9 files).
   - The tree's `Makefile` says 7.0.14.
3. **Applying the patches:** all twelve, in name order, with
   `patch -Np1 --fuzz=0 --batch`, each with exit 0 and no fuzz or rejects.
   - 0014–0018 apply at line offsets only, as the README says.
   - patch leaves a backup, `drivers/net/usb/r8152.c.orig`, because of those offsets (GNU
     patch's backup-if-mismatch). It is harmless, and kbuild doesn't package it.
4. **Compiling** (`make O=…` with Canonical's `.config` from the pinned headers deb, after
   `olddefconfig`):
   - Built: `drivers/gpio/gpiolib-acpi-core.o`, `kernel/irq/pm.o`, `drivers/acpi/device_pm.o`,
     all of `drivers/soc/mediatek/power_wrap/` (including `power_wrap_s2idle.o`) and
     `drivers/net/usb/r8152.o`, `drivers/hid/i2c-hid/i2c-hid-core.o` and
     `drivers/i2c/busses/i2c-mt65xx.o` (as modules).
   - Exit 0, with no warnings.
   - The host has no flex, bison or libdw. kconfig and dtc ran from the headers package's
     pregenerated parsers. `MODVERSIONS`, `GENDWARFKSYMS` and `DEBUG_INFO_BTF` were turned off
     for this compile only.
   - This is a compile check, not a link or modpost run. The rehearsal record has the full
     build, which this slice doesn't own.
5. **Ports of 0002 and 0003:** compared with their 89489ea versions (`git show 89489ea:…`).
   - The `+` and `-` lines of both are identical; only the headers and the hunk positions
     changed.
   - `i2c-hid-core.c`, 7.3.6 vs 7.0: the only differences are `i2c_hid_core_shutdown()`'s
     panel-follower branch and three quirk entries plus one flag.
   - `i2c-mt65xx.c`, 7.3.6+Omarchy vs 7.0: only the bus-regulator calls in
     `mtk_i2c_transfer()`.
6. **Port of 0004:** diffed against PR #5's version (`bsneed/n1x-ec-s2idle-wake`).
   - The only code change is that `pwrap_s2idle_init()` takes no `n1x_laptop` argument and asks
     `acpi_dev_present("NVDA0200", NULL, -1)` itself.
   - `kernel/irq/pm.c` and `drivers/acpi/device_pm.c` are byte-identical to PR #5's 7.3
     fixtures. The 7.0 `gpiolib-acpi-core.c` differs from PR #5's only in pin-table checks and
     own-GPIO parsing, which are unrelated to the event and wake path.
7. **0010–0018 against upstream:**
   - Each upstream commit was fetched from git.kernel.org's `patch/?id=` endpoint.
   - With hunk line numbers ignored, the diff bodies are identical, and so are `From:`,
     `Date:`, and the message and trailers below `Upstream message:`. The subject gains only
     `[PATCH]`.
   - Upstream v7.2's `r8152.c`, with f93836b23677 and b7ebbf9f7aea reversed and 115553b80f77's
     three removed lines checked by hand, equals the fixture plus the series. That confirms
     `t-r8152.sh`'s pinned result. Those three later commits are a duplicate-line fix, a cleanup
     and a device ID, which is context and not a finding.
   - v7.1 and v7.1-rc1 have the pieces from 0010–0015, and v7.0 has none. That matches the
     tags in the headers.
8. **GRUB on rtx24, read-only:**
   - `grub-common` is 2.14-2ubuntu2.1.
   - `version_sort` is `/usr/lib/grub/grub-sort-version` (`apt_pkg.version_compare`, with
     `GRUB_FLAVOUR_ORDER` matched by `-{flavour}(\s*\d*)$`).
   - I ran it with our names and Canonical's. Ours sorts above `7.0.0-2027-nvidia-bos`.
     `7.0.0-2028-nvidia-bos` sorts above `7.0.0-2027.*-n1x*`. `GRUB_FLAVOUR_ORDER=nvidia-bos`
     puts Canonical's first. `nvidia`, the P16's setting, changes nothing.
   - `00_header` loads `grubenv` and honours `next_entry` whatever `GRUB_DEFAULT` is.
   - The submenu and entry titles come from `10_linux` as the README gives them.
   - rtx24's `/proc/cmdline` has `gpiolib_acpi.ignore_wake=NVDA9221:00@20` from
     `95-n1x-ec-ignore-wake.cfg`, and `mem_sleep` is `s2idle [deep]`.
   - `/proc/interrupts` has `69 mt-eint 20 Edge ACPI:Event` and `138 mt-eint 95 Edge
     ACPI:Event`, and the `NVDA0200:00`–`06` devices exist.
9. **Links:** a relative-link and anchor checker (GitHub heading slugs) over the 10 changed
   docs in the slice reports 0 bad links.
   - Its negative control, a missing file and a bad anchor, was caught.
   - Line counts: everything is at most 300 lines (`README.md` has 299).
10. **rebase.md step 4:** its commands, verbatim except that `T` was moved to scratch, run on
    fresh trees in six cases. See G-B1.
11. **Mutants:** 17 of 0004 and 1 of 0002's shutdown hunk, on the isolated copy. All were
    killed (see section 8).

### Not verified

- Anything on hardware: no boot, suspend or RTL8159 adapter. That is out of scope by the
  contract.
- A full kernel link and modpost (the rehearsal record covers it, outside this slice).
- That GB10 desktops lack `NVDA0200`. No GB10 was available; the claim matches Omarchy's gate.
- That "7.0.y stable ended at 7.0.14" (in the r8152 headers).
- Whether Esc or Shift opens the hidden GRUB menu with a timeout of 0 on the P16.
- shellcheck, which is not installed here.

## Checklist Results

### 1. Panic & Crash Paths

No issues found. I checked the new code of 0004:

- `irq_get_irq_data()` has a NULL check.
- `scoped_irqdesc_get_and_lock` falls through to `false` for a bad IRQ.
- `dev_name(event->controller)` is called only for events on the list, which always have
  `controller` set.
- `found->handler` is the event's own threaded handler, which is always set.

0002 and 0003 are unchanged code. The r8152 series is upstream's, and its design is out of scope.

### 2. Concurrency & Thread Safety

No issues found.

- `acpi_gpio_wake_events_lock` is a mutex. `acpi_gpio_s2idle_dispatch()` holds it while the
  event's AML runs (`_EVT`, which includes `Sleep(100)`). This happens in the suspending task,
  in process context with interrupts on: 7.0's `s2idle_loop()` calls `->wake()` before
  `s2idle_enter()`, as x86's `acpi_s2idle_wake()` does.
- Nothing the AML can reach synchronously takes that mutex. The GPIO operation region handler
  takes `conn_lock`. Notify and table-load work is queued, and its device scan waits on
  `acpi_scan_lock`, which the suspend holds.
- `->begin()` and `->end()` are balanced: `platform_suspend_begin()` failure paths still call
  `->end()`, and `->begin()` always returns 0.
- `->prepare()` (prepare_late) is always followed by `->restore()` (resume_early) on 7.0's
  `suspend_enter()` paths. I read them all.
- `clear_wake_irq_pending()` changes `istate` under `desc->lock`.
- The `acpi_scan_lock` deadlock window during boot enumeration is documented, as is x86's.

### 3. Resource Management

No issues found.

- 0004 allocates nothing.
- Wake-list entries are added only after `request_threaded_irq()` succeeds, and removed under
  the mutex before `free_irq()`. A mutant without the `list_del` is killed.

### 4. Error Handling & System Boundaries

No issues found. Every failure in `->wake()` resumes, which fails safe:

- the event was not found;
- another event fired;
- `clear_wake_irq_pending()` returned false.

`ec_ignore_wake_status` gives three distinct outcomes: unreadable, set, and missing or wrong. A
value that only resembles the pin is rejected: `@200`, `@2`, `@21`, `XNVDA…`.

### 5. Input Validation & Security

Not applicable for new trust boundaries. No new network access, subprocess, environment read or
write is added in this slice. `lib-ec-wake.sh` reads one sysfs file, and its path can be
overridden through the environment for the tests.

The vendored r8152 code requests firmware by fixed names. No firmware is shipped, as the
contract decided.

### 6. Semantic Correctness

**G-B1 (Major): `docs/rebase.md`'s carried-patch check misreads a patch carried in full when
later patches of the same series are in the tree too.**

- **Location:** `docs/rebase.md:121-160` (step 4: the dry-runs at 125-138 and the three
  "Reverse …" rules at 145-158).
- **Requirement:** the brief requires that rebase.md be usable and correct, and that its
  carried-patch commands be run on a fresh copy. The contract requires (W4) that rebase.md be
  "the per-release rebase procedure", and (W2) that each release keep only the patches still
  needed.
- **What goes wrong:** the rules decide from the reverse dry-run of the one failing patch, P,
  alone, on a fresh tree where only the patches before P are applied. If Canonical's tree also
  has a later patch of the same series, that patch has changed P's context, and P cannot reverse
  cleanly on its own. The reverse run then fails some hunks and passes others. The doc reads
  that as "Canonical carries part of it. Don't delete it. Rebase it to the hunks that remain".
  That instruction is wrong: the whole patch is there.
- **Reproduced:** the doc's own commands, run on fresh unpacks of the pinned `.dsc`. To stand
  in for "Canonical carries", the named patches were applied to the unpacked tree first.

  | Canonical's tree has | P | reverse | forward | The doc's rule says |
  |---|---|---|---|---|
  | 0010 only | 0010 | 0 | 1 (all 10 hunks "previously applied") | carried: correct |
  | 0010–0015 (a 7.1 base) | 0010 | 1 (hunks 6, 8 and 10 FAILED, 7 reversed) | 1 ("Reversed (or previously applied) patch detected", 10 of 10) | partly carried: **wrong** |
  | 0010–0018 (a 7.2 base) | 0010 | 1 (the same 3 of 10 FAILED) | 1 (the same) | partly carried: **wrong** |
  | 0004's `kernel/irq/pm.c` part only | 0004 | 1 | 1 | partly carried: correct |
  | nothing (today) | 0004 | 1 (every file "Unreversed") | 0 | no longer fits: correct |

  `build.sh` stops at 0010 in both wrong rows, so 0010 is the P that the procedure checks. The
  wrong rows are the two likeliest ways the series will go: Canonical rebasing onto 7.1 or 7.2,
  or backporting the series. `patches/ubuntu/README.md` already expects each such patch to
  "fail as already applied".
- **Impact:** no wrong kernel ships, because the build keeps failing. But the procedure sends
  the maintainer to cut a patch down to three hunks whose content is already present, and then
  round step 4 again without a correct way out.
- **Suggested fix:** in step 4, judge a series from its end. For a patch that belongs to a
  series (0010–0018), reverse the series on the fresh tree, for real rather than as a dry run,
  from its last patch down to P, and stop at the first that fails:

  ```sh
  for q in $(ls -r patches/ubuntu/001[0-8]-*.patch); do patch -d "$T" -p1 -R --forward --batch --fuzz=0 --quiet < "$q" || break; done
  ```

  Each patch that reverses is carried. At the least, add a rule: "a forward run that says
  `Reversed (or previously applied) patch detected` for every file means it is carried. Check
  the later patches of its series before rebasing it."

  The independent patches (0002, 0003, 0004) are classified correctly by the current rules.

**G-B2 (Minor): no doc says how to put `gpiolib_acpi.ignore_wake=NVDA9221:00@20` on a machine
that doesn't have it, yet every doc says to keep it.**

- **Locations:** `README.md:200-209`, `docs/ec-s2idle-wake.md:68-77`, `scripts/lib-ec-wake.sh:25`.
- **What is missing:** the docs name the file only as rtx24's
  `/etc/default/grub.d/95-n1x-ec-ignore-wake.cfg`. `git log -S` shows that no script in the
  repository has ever written it; it was made by hand on rtx24. Nothing gives its contents or a
  command to create it.
- **Trigger:** a P16 set up from scratch, the README's one supported machine, lacks the file.
  `check.sh` then warns "no gpiolib_acpi.ignore_wake=…: … wakes within seconds
  (docs/ec-s2idle-wake.md)". That doc explains why the parameter is needed and where rtx24
  keeps it, but not how to add it.
- **Fix:** give the one line of the file in the README's Known issues or in ec-s2idle-wake.md,
  as rtx24's file reads, followed by `sudo update-grub`:

  ```sh
  GRUB_CMDLINE_LINUX_DEFAULT="$GRUB_CMDLINE_LINUX_DEFAULT gpiolib_acpi.ignore_wake=NVDA9221:00@20"
  ```

Everything else checked in this category holds:

- **0002's port:** in 7.0 the retry's stop goes first in `i2c_hid_core_shutdown()`, before
  7.0's `SET_POWER`. A device with a probe pending or given up returns before touching the
  hardware, as in 89489ea. Panel followers take 7.0's stock path, and the test expectations
  changed only for that.
- **0003's port:** the patch is unchanged. Canonical's MT8901 support is Omarchy's word for word
  (verified), and the missing regulator calls don't affect the reset-before-transfer ordering.
- **0004's scope:** `priv->plid == PWRAP_PLID_MT8901 && acpi_dev_present("NVDA0200", NULL, -1)`.
  - power_wrap is `bool` in Kconfig, `=y` in Canonical's config, built-in, and has
    `suppress_bind_attrs`. So the non-exported gpiolib functions link, and the ops are never
    left dangling.
  - No other arm64 code sets s2idle ops: `sleep.c` and `x86/s2idle.c` need
    `ACPI_SYSTEM_POWER_STATES_SUPPORT`, which is not set.
  - With `ignore_wake`, `acpi_gpio_irq_is_wake()` returns false. The event is then never on
    the list, and the ops do nothing.
- **C-1 (contract):** resolved. `ec_ignore_wake_status` now reports the parameter as OK, "kept
  for Canonical's kernel and for deep sleep". When it is missing, it warns that Canonical's
  kernel, which gets the same command line, wakes within seconds. It never says to remove it,
  and `t-ec-wake.sh:210` checks that.
- **The ignore_wake decision is consistent** across README, patches/ubuntu/README, 0004's
  header, ec-s2idle-wake.md, ec-s2idle-test.md, rebase.md, TODO.md, check.sh and
  lib-ec-wake.sh: keep it, take it off only for the staged test, and put it back.
  `docs/install.md` doesn't mention it.
- **Doc facts checked against Canonical's tree or rtx24, all true:**
  - IRQ 69 vs 72;
  - pin 0x5F requested on BIOS 305;
  - `late_initcall_sync` deferral of ACPI GPIO event requests;
  - PSCI's suspend ops have no `->begin()`;
  - `power_wrap_lps0.c` works only from noirq callbacks;
  - "deep" is the default;
  - 0B05:4543 is not matched by 7.0's hid-asus;
  - 7.0 has no `hid_parse_collections()`;
  - `system_freezable_wq` for 0002's retry;
  - mt65xx's noirq PM path;
  - MT7925's `irq_map` has no `wm2_complete_mask`;
  - 7.0.14 as the base;
  - the README's 22-minute and 28-minute build times match the rehearsal record.
- **Booting Canonical's kernel or ours (README "GRUB: which kernel boots"):** correct for GRUB
  2.14 on 26.04 (evidence item 8). `grub-reboot` with `GRUB_DEFAULT=0` works by 00_header's
  `next_entry` logic. The README says that is untried on the P16, which is accurate.

### 7. Architecture & Design

No issues found.

- 0004 keeps platform policy in power_wrap. gpiolib, the IRQ core and ACPI take the event by
  name and pin, and know no device (`t-ec-s2idle.sh:49-58` enforces it).
- The port needs no prerequisite patch.

### 8. Test Quality

No issues found.

0004's harness kills every mutant tried, 17 in all:

- no NVDA0200 gate;
- no PLID gate;
- `IRQS_REPLAY` kept;
- no `pm_system_cancel_wakeup`;
- no scan lock;
- no flush;
- matching by pin only;
- no `pm_wakeup_clear`;
- no `list_del`;
- `->restore` keeps the flag;
- `->prepare` doesn't set it;
- `->end` always unlocks;
- another event ignored;
- `IRQS_PENDING` kept;
- the armed state not checked;
- no rearm;
- the trigger forgotten after `_EVT` instead of before.

The NVDA0200 mutant is caught by a behavioural case (the GB10 has no ops), not only by the
textual check.

The 0002 mutant, shutdown ignoring the retry's stop, is killed by 4 checks in the PENDING and
GAVE_UP shutdown cases.

`t-r8152.sh` pins the SHA-256 of the result, so any change to any hunk of the series fails it.
I confirmed independently that the pinned result is upstream v7.2 minus three later commits.
The fixtures are pinned by SHA-256 and equal Canonical's tree.

`t-ec-wake.sh` covers both sides: OK when the pin is present anywhere in a list, WARN for near
misses, empty, `(null)` or unreadable.

As context and not a finding: rebase.md's procedure has no test, and TODO says it has never
been run. G-B1 is what running it finds.

### 9. Code Organization

No issues found.

- Every file in the slice is at most about 300 lines. Patches and fixtures are vendored or
  generated and aren't held to that.
- No dead code or stale TODOs were found in the new C code.
- The r8152 headers' notes follow the README's backport rule.

## Severity Summary

- Critical: none.
- Major: **G-B1**, `docs/rebase.md:121-160`.
- Minor: **G-B2**, `README.md:200-209` and `docs/ec-s2idle-wake.md:68-77` (how to set
  ignore_wake).
- Nit: none.

## Prior findings (checked after the independent assessment above)

Prior reports:

- [review-B](2026-12-18-canonical-rc5-review-B.md);
- [initial resolutions](2026-12-18-canonical-rc5-initial-resolutions.md);
- [re-review](2026-12-18-canonical-rc5-rereview.md);
- [re-review resolutions](2026-12-18-canonical-rc5-rereview-resolutions.md).

Each prior finding in this slice was checked against `37795db`. None has regressed.

| ID | Status at 37795db | Evidence |
|---|---|---|
| B-1 / C-1 | Fixed, no regression | No "remove that parameter" or "replaces" wording is left in `README.md`, `patches/ubuntu/README.md`, `docs/`, `scripts/` or `tests/t-ec-wake.sh` (grep). The lib-ec-wake.sh messages are as described in section 6, and `t-ec-wake.sh:210` checks that they never say "remove". |
| B-2 | Fixed, no regression for the case it named | The procedure runs on a fresh tree. B-2's case, only 0004's pm.c carried, now gives reverse 1 and forward 1 ("partly carried"), which is correct (G-B1 table). |
| B-3 / A-6 | Fixed | `docs/ec-s2idle-wake.md` is 274 lines and `docs/ec-s2idle-test.md` 101. |
| B-4 | Fixed | The 0004 header (line 165) and `ec-s2idle-wake.md:183` name 620.85.02. |
| B-5 | Fixed | `ec-s2idle-test.md:23-31` uses `IRQ <n>` (69 on rtx24, 72 on 7.3). |
| R2-2 | Fixed | `ec-s2idle-test.md:35-39` says that both lines are logged and what each means. |

R2-1, R2-3 and A-1 to A-5 belong to slice A and were not re-checked here.

G-B1 is new, not a regression of B-2. B-2's fix replaced the build-tree check with a
fresh-tree check. The re-review reproduced that check only for 0004, a patch that stands
alone. The series case (0010 when Canonical has 0010–0015 or 0010–0018) was not tried in
either earlier round. G-B2 was not raised before.

**Unresolved at 37795db:** G-B1 (Major) and G-B2 (Minor). Every earlier finding in this slice
is fixed.

## What's Done Well

- 0004's port is minimal and explicit. It changes one gate, keeps the rest byte for byte, and
  says so in the header and the doc, which made it fully checkable.
- The fixtures are exact copies of Canonical's files, pinned by hash. The harnesses build
  against the patched fixtures, so the tests exercise what `build.sh` builds.
- The r8152 series is carried verbatim, with a clear note at the top and upstream's trailers
  intact. The test pins the resulting file, which I could tie back to upstream v7.2 exactly.
- The docs separate what was seen from what was inferred: IRQ 69 "inferred, not seen",
  `grub-reboot` "not yet tried", "not yet booted on any machine".
