# Exit-gate review 2, slice B: patches and docs of the move to Canonical's 7.0.0-2027.28

## Summary

PR 1 rebases this packaging onto Canonical's `linux-nvidia-bos` 7.0.0-2027.28. This slice covers
four things: the kernel patches (0002 and 0003 ported, 0004 ported from PR #5, and the upstream
r8152 series 0010–0018), their tests and fixtures, `scripts/lib-ec-wake.sh`, and the docs other
than `docs/install.md` and `docs/rehearsal/`. This is a fresh, full review of the frozen snapshot
`a7a89fa`.

The patches are correct:

- All twelve apply in order with `--fuzz=0` to a fresh `dpkg-source -x` plus reconstruct of the
  pinned `.dsc`.
- 0002 and 0003 add and remove exactly the lines their 89489ea originals did.
- 0004 differs from PR #5 only in the planned `NVDA0200` gate. Its locking and error paths hold
  against 7.0's code, and 12 targeted mutants all fail its tests.
- 0010–0018 are upstream's commits byte for byte, except for git's hunk-header labels. They keep
  their authorship, and their result equals upstream v7.2's `r8152.c` without the three commits
  `t-r8152.sh` names.

The docs are accurate, their links and anchors resolve, and they agree on keeping
`gpiolib_acpi.ignore_wake`. G-B1's and G-B2's fixes hold.

`docs/rebase.md` step 4 still misreads one case it does not claim to cover. If Canonical carries
the series with its own variant of the last patch it carries, the check reports 0010 as "partly
carried" (G2-B1, Minor, reproduced).

**Verdict: slice B passes the exit gate.** No new correctness or safety issue is in the kernel
patches, tests, fixtures or scripts. G2-B1 is a docs-procedure gap in an untested case, and the
build gates it (see its Impact). It and the Nit G2-B2 should still be fixed.

## Scope and Evidence

- **Date and scope:** 2026-12-18. Fresh exit-gate review, slice B, of the diff `89489ea..a7a89fa`:
  - `patches/ubuntu/*` and its README;
  - `tests/t-i2c-hid*.sh`, `tests/t-i2c-mt65xx.sh`, `tests/t-ec-s2idle.sh` and `tests/ec-s2idle/*`;
  - `tests/t-r8152.sh` and `tests/t-ec-wake.sh`;
  - `tests/fixtures/linux-nvidia-bos-7.0.0-2027.28/`;
  - `scripts/lib-ec-wake.sh`;
  - `README.md`, `TODO.md`, `docs/rebase.md` and `docs/ec-s2idle-{wake,test}.md`;
  - `docs/i2c-*.md`, `docs/mt7925-reset-panic.md` and `docs/nvidia-gb20b-suspend.md`.
- **Commits:**
  - base `89489ea17dcbdcdc8c02c4aa5f590d0b3a28bc20`;
  - head `a7a89fa72f09179a02e8a578e86cd8c914b4c88d`;
  - range `89489ea..a7a89fa`.

  The worktree was a detached checkout at the head, with no staged, unstaged or untracked
  inputs (`git status --porcelain --untracked-files=all` empty before this report was written).
- **Contract:** `canonical-rc5-pr1/int/review-contract.md` (W2, W4, the acceptance list and C-1)
  and the gate brief.
- **Independence:** I wrote the findings below before reading any
  `docs/reviews/2026-12-18-canonical-rc5-*.md`. The brief's own wording named G-B1's subject (the
  rebase check) and C-1 beforehand. I read the 0004 commit message and docs as part of the code.
- **Platform:** aarch64 (slate); rtx24 was read over `ssh -o BatchMode=yes` only.

### Commands and results

1. **The test suite.** `bash tests/run.sh` gave 2334 passed, 0 failed, 4 skipped:
   - shellcheck ×3 (not installed here);
   - the `.dsc` check (no `build/dl`).

   I ran the slice's test files singly on a copy of the worktree, all with 0 failures:

   | Test | Passed |
   |---|---|
   | `t-ec-s2idle` | 622 |
   | `t-i2c-hid-retry` | 362 |
   | `t-i2c-hid` | 57 |
   | `t-i2c-mt65xx` | 514 |
   | `t-r8152` | 133 |
   | `t-ec-wake` | 16 |
   | `t-patch` | 89 |
2. **The fresh tree.** `dpkg-source --no-copy -x` of the pinned `.dsc`, then
   `debian.nvidia-bos/reconstruct`. Every fixture file is byte-identical to that tree and to the
   pristine reference tree.
3. **Applying the patches.** All twelve went on in name order with `--forward --batch
   --fuzz=0`, each exit 0. 0002–0013 applied with no offsets. 0014–0018 applied with line
   offsets only, which are upstream's own (their hunks were never regenerated).
4. **0002 and 0003 against 89489ea.** The `+`/`-` lines of both are identical to 89489ea's.
   Only the headers, the index lines and the hunk positions differ. 0002's shutdown hunk now sits
   before 7.0's `i2c_hid_set_power(SLEEP)`, which is correct: 7.0's shutdown has no
   panel-follower branch.
5. **0004 against PR #5** (`bsneed/n1x-ec-s2idle-wake`). The diff of `+`/`-` lines is only the
   `pwrap_s2idle_init()` signature, the `acpi_dev_present("NVDA0200", NULL, -1)` gate and its
   comment.
6. **0010–0018 against upstream.** I fetched the nine commits as `.patch` from GitHub
   (torvalds/linux).
   - The diff bodies are identical, apart from five of 0015's hunk-header function labels
     (`resubmit:`, `drop:`, `unavailable:` and others, a git `diff.<driver>` heuristic).
   - Every upstream header line is present: From, Date, Subject, message and trailers.
   - The base tree plus 0010–0015 equals upstream v7.1's `r8152.c`, except for one device-table
     line (f93836b23677, TRENDnet).
   - The base tree plus 0010–0018, plus 115553b80f77, b7ebbf9f7aea and f93836b23677, equals
     v7.2's `r8152.c`. This confirms `t-r8152.sh:69`.
7. **Building 0004.** A local compile of the patched objects was blocked: this host has no
   `flex`, and installs are not allowed. Instead I checked the rehearsal's full-patch-set image,
   `out/linux-image-7.0.0-2027.28-n1x1…deb` (SHA-256 `e6cff56e…`, as the rehearsal record has it,
   built from `1d81097`). Its `System.map` has `clear_wake_irq_pending`,
   `acpi_gpio_s2idle_dispatch`, `acpi_s2idle_set_wakeup` and `pwrap_s2idle_init`. Since
   `1d81097`, `git diff` shows that only the commit message of 0004 changed in `patches/`, and no
   build input changed.
8. **0004 against 7.0's code.** I read these in the fresh tree:
   - `s2idle_loop`, `platform_suspend_begin` and `platform_resume_end`, and that PSCI's suspend
     ops have no `->begin`;
   - `IRQS_REPLAY` in `resend.c` and `chip.c`;
   - `pm_wakeup_clear(unsigned int)` and `pm_system_cancel_wakeup`;
   - the takers of `acpi_scan_lock`: `scan.c`, `sleep.c`, `dock.c` and `acpiphp_glue.c`
     (`mipi-disco-img.c` only names it in a comment);
   - `s2idle_set_ops` callers: `sleep.c`, `x86/s2idle.c` and 0004 only;
   - Canonical's config: `MTK_POWER_WRAP=y`, no `ACPI_SYSTEM_POWER_STATES_SUPPORT`;
   - `mtk_pwrap_probe`, whose early returns all come before `pwrap_s2idle_init`.
9. **Mutation probes on a copy of the worktree.** Each mutant was applied to the patch file and
   the one test file run.

   For 0004 (`t-ec-s2idle`), every mutant fails:

   | Mutant | Failures |
   |---|---|
   | `NVDA0200` gate `&&` instead of `\|\|` (keeping the grepped line) | 7, the GB10 and other-platform harness cases |
   | `IRQS_REPLAY` kept | 7, the two resend cases |
   | no `acpi_scan_lock` | 53 |
   | no flush in `->wake()` | 44 |
   | no `pm_wakeup_clear` in rearm | 15 |
   | no cancel | 51 |
   | `->prepare()` sets the flag regardless | 6 |
   | no early `pm_wakeup_pending()` | 154 |
   | another event ignored | 17 |
   | no `list_del` on free | 2 |

   For 0002, the shutdown check continuing instead of returning fails 4 cases of
   `t-i2c-hid-retry`: shutdown in PENDING and in GAVE_UP.
10. **rebase.md step 4, run as written.** The two code blocks (`P=…` and `top=…`) were extracted
    verbatim (diffed against the doc's lines 128–138 and 154–163) and run in a copy of the
    worktree, with `build/dl` holding the pinned files. Three things differed from the doc:
    - `V=7.0.0-2027.28`;
    - `T` lay under the scratch directory instead of `/tmp` (the brief's rule);
    - to stand in for "Canonical carries X", a `dpkg-source` wrapper first on PATH ran the real
      `dpkg-source` and then changed the unpacked tree. Everything else ran exactly as written,
      the series loop in bash and, for two cases, in zsh.

    | Canonical's tree has | P | reverse | forward | loop | The doc's rule gives | Right? |
    |---|---|---|---|---|---|---|
    | all of 0004 | 0004 | 0 | 1 | – | carried | yes |
    | 0004's `pm.c` part | 0004 | 1 (pm.c reverses) | 1 | – | partly carried | yes |
    | 0004's IRQS_REPLAY hunk only | 0004 | 1 (pm.c hunk 2 FAILED) | 1 | – | partly carried | yes |
    | 0004 not carried, a context line of `power_wrap.c` changed | 0004 | 1 (nothing reverses) | 1 | – | no longer fits | yes |
    | nothing of the series, a context line changed | 0010 | 1 (10/10 FAILED) | 1 | nothing | no longer fits | yes (bash and zsh) |
    | 0010–0011 | 0010 | 0 | 1 | carried 0011, 0010 | carried | yes |
    | 0010–0012 | 0010 | 1 (1/10 FAILED) | 1 | carried 0012…0010 | carried | yes (bash and zsh) |
    | 0010–0015 | 0010 | 1 (3/10 FAILED) | 1 | carried 0015…0010 | carried | yes |
    | 0010–0018 | 0010 | 1 (3/10 FAILED) | 1 | carried 0018…0010 | carried | yes |
    | **untested by the doc:** 0010, 0011 and a modified 0012 | 0010 | 1 (1/10 FAILED) | 1 | **nothing** | partly carried | **no** (G2-B1) |
    | **untested by the doc:** upstream v7.2's `r8152.c` (the series plus three later commits) | 0010 | 1 (3/10 FAILED) | 1 | carried 0018–0016, stopped 0015 | "series differs, compare by hand" | action fine, reason wrong (G2-B2) |

    The doc's own numbers (1 of 10 for 0010–0012, 3 of 10 for 0010–0015) reproduce.
11. **GRUB on rtx24** (grub-common and grub2-common 2.14-2ubuntu2.1).
    - `/etc/grub.d/00_header` sets `default` from `next_entry` whatever `GRUB_DEFAULT` is.
    - `10_linux` titles are `Advanced options for Ubuntu` and `Ubuntu, with Linux <version>`
      (`GRUB_DISTRIBUTOR` from os-release NAME).
    - The menu is set with `GRUB_TIMEOUT_STYLE=hidden` and `GRUB_TIMEOUT=0`.
    - `GRUB_FLAVOUR_ORDER=nvidia` comes from `dgx-desktop-kernel-configuration`.
    - rtx24's own `version_sort -r` orders 7.0.0-2028.29-n1x1 > 7.0.0-2028-nvidia-bos >
      7.0.0-2027.28-n1x1 > 7.0.0-2027-nvidia-bos.
12. **rtx24 state.**
    - It runs 7.0.0-2027-nvidia-bos with `gpiolib_acpi.ignore_wake=NVDA9221:00@20`.
    - `/sys/module/gpiolib_acpi/parameters/ignore_wake` reads `NVDA9221:00@20`.
    - `mem_sleep` reads `s2idle [deep]`.
    - `/proc/interrupts` has 69 = `mt-eint 20` and 138 = `mt-eint 95`.
    - `NVDA0200` is present.
    - The `echo` line in `ec-s2idle-wake.md:87` produces a file whose SHA-256 is `4b206d51…`,
      equal to rtx24's `95-n1x-ec-ignore-wake.cfg`.
13. **Links and anchors.** I checked them over README, TODO, patches/ubuntu/README, rebase.md,
    ec-s2idle-*.md, i2c-*.md, mt7925, nvidia-gb20b and install.md with a GitHub-slug checker:
    0 bad. Its negative control (a bad anchor, a missing file, a `--` slug) was caught.
14. **File sizes.** The authored files in scope are all at most 300 lines (README 300,
    ec-s2idle-wake.md 298, harness.c 290). Over 300 are only the patches (our 0002–0004 were over
    300 at 89489ea too; a patch is one unit) and Canonical's fixture files.

### Not verified

- A compile at the head, which was blocked (item 7). The evidence is the rehearsal image plus an
  unchanged kernel input since `1d81097`.
- Upstream tags: v7.1 and v7.2 hold the commits, by file comparison, not by `git tag --contains`.
- 7.3.6's i2c-hid quirk table, "three entries and one flag", for which no 7.3.6 tree was at hand.
- Anything on hardware. The contract leaves that out of scope.

## Checklist Results

### 1. Panic & Crash Paths

No issues found.

- **0004:**
  - `irq_get_irq_data()` is NULL-checked.
  - `scoped_irqdesc_get_and_lock` falls through to `return false`.
  - The `dev_name()` of `event->controller` is set before the event is listed.
  - `pwrap_s2idle_dev` is set before `s2idle_set_ops`.
- **0002 and 0003:** the code is unchanged from 89489ea (item 4).
- **`lib-ec-wake.sh`:** handles an unreadable, empty or `(null)` parameter (`t-ec-wake.sh`).

### 2. Concurrency & Thread Safety

No issues found (0004).

- `acpi_gpio_wake_events_lock` orders list changes against
  `acpi_gpiochip_free_interrupts()`.
- `dispatch()` runs `_EVT` under that mutex from `->wake()`, in process context. Nothing on that
  path frees or requests ACPI GPIO interrupts, because Notify only queues work.
- `clear_wake_irq_pending()` takes `desc->lock`.
- `acpi_scan_lock` is held from `->begin()` to `->end()`. Its takers in 7.0.0-2027.28 are the ones
  the header lists (item 8). The remaining boot-enumeration window is disclosed in the header and
  in `ec-s2idle-wake.md:213-217`.
- `begin`/`end` pair on `pwrap_s2idle_ec`, which only `->begin()` writes.

### 3. Resource Management

No issues found.

- `wake_node` is added only after `request_threaded_irq` succeeds and deleted before `free_irq`.
  The mutant without the delete fails 2 cases.
- The ops are never unregistered, and that is safe: power_wrap is `bool` and `=y`, with
  suppressed bind attributes.

### 4. Error Handling & System Boundaries

No issues found.

- An `enable_irq_wake()` failure leaves wakeup unset. `dispatch` then returns false, and the
  laptop resumes (fail-safe).
- `->begin()` with no event logs once and does nothing.
- `ec_ignore_wake_status` gives three distinguishable lines.

### 5. Input Validation & Security

No issues found.

- **Capabilities:** 0004 adds no exports and no user input.
- **Dependencies:** the only dependencies are the upstream r8152 commits, GPL-2.0 like the
  kernel, with authorship and trailers kept.
- **Firmware:** no firmware is shipped, as decided.

### 6. Semantic Correctness

**G2-B1 (Minor): `docs/rebase.md` step 4 calls 0010 "partly carried" when Canonical carries the
series with its own version of the last patch it has.**

- **Location:** `docs/rebase.md:145-151` (the series paragraph), `:166-171` ("No `carried:`
  line means … judge P by its own reverse run") and `:178-182` (the partly-carried rule: "For
  0010–0018, only when the loop above printed no `carried:`").
- **Requirement:** W4, rebase.md as the per-release procedure, which must be correct for the
  r8152 series. The brief asked for one case the doc does not claim to have tested.
- **Trigger, reproduced:** Canonical's tree has 0010, 0011 and a 0012 that differs from ours in
  one added line, as a backport with a conflict resolution would.
  - `build.sh` stops at 0010.
  - P's reverse run fails 1 hunk of 10, the same signature as 0010–0012 carried verbatim.
  - The series loop prints nothing. 0012 doesn't reverse, and 0011 and 0010 can't reverse under
    Canonical's 0012, so no `top` is ever found.
  - The doc then says to judge 0010 by its own reverse run. Nine hunks reverse cleanly, so the
    rule reads "Canonical carries part of it … Rebase it to the hunks that remain".
  - But all of 0010 and 0011 are in Canonical's tree.
- **Impact:** no bad kernel ships. The rebased one-hunk 0010 fails the doc's own "forward 0"
  check on a fresh tree, and the build stops. But the maintainer is sent to rebase a patch that
  is fully carried and gets no correct way out. The same happens whenever Canonical's last
  carried series patch differs from ours.
- **Suggested fix:**
  1. In the "No `carried:` line" sentence and the partly-carried bullet, for 0010–0018, look
     for the series in Canonical's changelog before concluding anything. Canonical's
     `debian.nvidia-bos/changelog` lists upstream subjects (it has, for example,
     "r8152: handle the return value of usb_reset_device()"). For example:

     ```sh
     sed -n 's/^Subject: \[PATCH\] //p' patches/ubuntu/001[0-8]-*.patch |
     	grep -F -f - "$T/debian.nvidia-bos/changelog"
     ```

     Folded subjects need the `subject()` helper of `t-r8152.sh`.
  2. If any subject of the series matches, compare by hand, as for `stopped:`.
  3. Say that the loop finds nothing when Canonical's last carried patch differs from ours.

**G2-B2 (Nit): the doc gives one cause for `stopped:`, but the likeliest one is different.**

- **Location:** `docs/rebase.md:170-171`: "`stopped:` means Canonical's series differs from ours
  at that patch".
- **Trigger, reproduced:** I gave Canonical's tree upstream v7.2's `r8152.c`: the whole series
  verbatim plus 115553b80f77, b7ebbf9f7aea and f93836b23677. This is the likeliest way the series
  ends up in Canonical's tree, through a 7.2+ base. The loop prints `carried:` for 0018–0016 and
  `stopped: 0015` (2 of 68 hunks FAILED, with rejects written).
- **Why it matters:** Canonical's 0015 doesn't differ. Later upstream commits rewrote lines of
  it. The action ("compare it with Canonical's commit by hand") is still right, so this is a
  Nit.
- **Fix:** "… differs from ours at that patch, or later commits in Canonical's tree changed its
  lines".

Everything else in this category holds:

- **0002:** the retry's stop is first in 7.0's shutdown. A device that is PENDING or GAVE_UP
  skips SET_POWER, `free_irq` and `shutdown_tail`, as at 89489ea; a mutant fails 4 cases.
  - Panel followers take 7.0's stock path, SET_POWER included.
  - The changed harness expectation (`bad=set-power-of-down-device`) is 7.0's stock behaviour,
    justified in `cases-teardown.c:67-72`.
- **0003:** unchanged; the regulator stubs were dropped because 7.0 has none.
- **0004:** limited to `PLID == MT8901 && NVDA0200` (harness GB10 and other-platform cases;
  item 9).
  - With `ignore_wake`, the event is never listed, and the ops do nothing.
  - "deep" is untouched; `platform_suspend_begin` was checked.
- **C-1:** resolved. `lib-ec-wake.sh:21-26` reports the parameter OK, "kept for Canonical's
  kernel and for deep sleep". When it is missing, it warns that Canonical's kernel gets the same
  command line. `t-ec-wake.sh:14` checks that it never says "remove".
- **ignore_wake consistency:** README:84-90 and 200-210, patches/ubuntu/README (0004 row), the
  0004 header (lines 181-185), ec-s2idle-wake.md:68-101, ec-s2idle-test.md:12-13, 43-50 and
  68-69, rebase.md:42-48, TODO.md:26-39, check.sh and lib-ec-wake.sh all say:
  - keep it;
  - take it off only for the staged test, and put it back;
  - Canonical's kernel shares the command line.

  A grep for remove, drop or "can go" next to ignore_wake finds nothing contrary.
- **Adding the parameter** (`ec-s2idle-wake.md:79-101`): the command yields rtx24's file byte
  for byte. `update-grub` reads `grub.d/*.cfg` (rtx24's six drop-ins), and the `.cfg.off` rename
  in ec-s2idle-test.md:47 does take it out.
- **Booting Canonical's kernel or ours** (README:168-193) is correct for GRUB 2.14 on 26.04
  (item 11):
  - the menu path and titles;
  - `grub-reboot` with `GRUB_DEFAULT=0`, through `next_entry`, which the README says is untried
    on the P16;
  - the hidden menu with a timeout of 0;
  - the `GRUB_FLAVOUR_ORDER=nvidia` source.
- **Doc facts checked:**
  - IRQ 69 and 72;
  - pin 95 requested on BIOS 305;
  - 7.0's hid-asus matches 0x4b42 with `QUIRK_FIX_NOTEBOOK_REPORT` and doesn't match 0x4543;
  - 7.0's I2C core returns `-ESHUTDOWN` with a warning while suspended;
  - 7.0's `mtk_i2c_transfer` has no regulator;
  - MT7925's `irq_map` has no `wm2_complete_mask`;
  - the rehearsal's 22 and 28 minutes and `.deb` SHA-256s match `out/`.

### 7. Architecture & Design

No issues found.

- 0004 keeps the platform policy in power_wrap; the name and pin appear once.
  `t-ec-s2idle.sh:49-58` checks that the generic files name no device.
- The port adds no prerequisite patch.

### 8. Test Quality

No issues found.

- The tests are mutation-resistant for the claims I probed (item 9), with each mutant failing for
  its own reason: I checked the failure names.
- `t-r8152.sh` pins the series' result by SHA-256, and I confirmed it as v7.2 without the three
  named commits.
- Assertions changed only where 7.0's stock behaviour differs (the follower shutdown) and where
  tests moved to slice A's flow tests (`t-i2c-hid.sh`).
- A disclosed limit, not a finding: `t-ec-s2idle.sh` doesn't apply-test the `internal.h`,
  `acpi.h` and `interrupt.h` hunks, so they rely on the build (item 3 and the rehearsal).

### 9. Code Organization

No issues found. Authored files are at most 300 lines (item 14), and there is no dead code or
stale TODO in the slice's scripts and tests.

## Severity Summary

- Critical: none.
- Major: none.
- Minor: **G2-B1**, `docs/rebase.md:145-151`, `:166-171` and `:178-182`.
- Nit: **G2-B2**, `docs/rebase.md:170-171`.

## Prior Finding Resolutions

I read these after writing the findings above:

- [exit-gate B](2026-12-18-canonical-rc5-exit-gate-B.md);
- [exit-gate resolutions](2026-12-18-canonical-rc5-exit-gate-resolutions.md).

| ID | Status at a7a89fa | Evidence |
|---|---|---|
| G-B1 (Major) | **Fixed** for every case it named and every case the resolution lists | (a) nothing carried, (b) 0004's pm.c, (c) all of 0004, and (d) 0010–0015, (e) 0010–0018 and (f) 0010–0012, each found carried down to 0010. All reproduced (item 10), plus 0010–0011 and the hunk-level partial of 0004. The residual G2-B1 is a different case, Canonical's own variant of the last carried patch, which neither G-B1 nor its resolution claimed. |
| G-B2 (Minor) | **Fixed** | `ec-s2idle-wake.md` "Adding the parameter" (79-101). The command produces rtx24's file (SHA-256 `4b206d51…`, item 12). README:205-206 links to `#adding-the-parameter`, which resolves (item 13). |
| B-1 / C-1, B-2, B-3, B-4, B-5, R2-2 (earlier rounds) | No regression | No "remove the parameter" wording is left (grep). `ec-s2idle-wake.md` is 298 lines and `ec-s2idle-test.md` 101 (B-3 limit kept). The `IRQ <n>` wording and the two-log-lines text are as fixed. |

**Regressions:** none. **Unresolved:** G2-B1 (Minor) and G2-B2 (Nit), both new in this round.
Every earlier finding in this slice is fixed.

The resolution's evidence (2337 passed, 1 skipped, with shellcheck) agrees with mine (2334 passed,
4 skipped, without shellcheck: the same 2338 tests).

## What's Done Well

- The series loop in step 4 is short and correct for every verbatim carry. It works in bash and
  zsh, and it says plainly that it changes the tree.
- 0002's port was redone by hand at exactly the point where 7.0 differs. The commit message, the
  doc and the harness each name the one changed expectation.
- 0004's port is minimal: one gate rewritten, with no new prerequisite. Its harness kills every
  mutant I tried, including those that keep the grepped text.
- The r8152 backport is genuinely verbatim, with a test that pins the exact result. The firmware
  gap is stated wherever the RTL8159 is mentioned.
- The ignore_wake story is told the same way in nine places. `check.sh` no longer tells anyone to
  remove it, and "Adding the parameter" reproduces the reference machine's file byte for byte.
