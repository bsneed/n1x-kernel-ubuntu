# Review B, round 1: patches and docs of the move to Canonical's rc5 kernel

## Summary

PR 1 moves this packaging to Canonical's `linux-nvidia-bos` 7.0.0-2027.28. It ports 0002 (i2c-hid
probe retry), 0003 (i2c-mt65xx) and 0004 (s2idle EC wake) to 7.0, vendors upstream's
RTL8157/RTL8159 series as 0010-0018, and rewrites the docs. This slice covers the patches, the
patch tests and fixtures, `scripts/lib-ec-wake.sh` and the docs. The patch work holds up:

- 0002 and 0003 lose nothing from their 7.3.6 originals.
- 0004's only code change is the `NVDA0200` gate. It is correct against Canonical's power_wrap,
  and the harness proves it by behaviour.
- 0010-0018 are byte-for-byte upstream with authorship kept, and apply in order with `--fuzz=0`.
- The GRUB 2.14 claims hold against rtx24's actual `grub-sort-version` and `00_header`.

The most important finding is **B-1 (Major)**. `check.sh`'s ignore_wake WARN, and three docs,
tell the owner to remove `gpiolib_acpi.ignore_wake`. README and TODO say to keep it until 0004
is tested. Removing it brings back the 4–5 s wakeups on Canonical's kernel, which shares the
command line, and very likely on ours in its default "deep" sleep, where 0004 does nothing. This
subsumes coordinator observation C-1.

The second finding is **B-2 (Minor)**. rebase.md's way of telling whether Canonical already
carries a patch misreports a partly carried multi-file patch as fully carried. I reproduced it
with 0004.

## Scope and evidence

- **Review date:** 2026-12-18. Round 1, slice B (patches and docs).
- **Comparison:** base `89489ea17dcbdcdc8c02c4aa5f590d0b3a28bc20`, head
  `dee28827703ca634b00ea16d057f091dc045643d`, range `89489ea..dee2882`. The worktree is detached
  at the head, clean, with no staged, unstaged or untracked input. This report is the only file
  written.
- **Contract:** `n1x-loops-scratch/canonical-rc5-pr1/int/review-contract.md` (W2, W4, and W3's
  GRUB ordering as the docs describe it).
- **In scope:**
  - `patches/ubuntu/*`;
  - `tests/t-i2c-*`, `t-ec-s2idle.sh`, `tests/ec-s2idle/*`, `t-ec-wake.sh`, `t-r8152.sh`,
    `t-patch.sh`, `tests/i2c-hid-retry/*`, `tests/i2c-mt65xx/*`;
  - `tests/fixtures/linux-nvidia-bos-7.0.0-2027.28/`;
  - `scripts/lib-ec-wake.sh`;
  - README.md, TODO.md, docs/rebase.md, docs/ec-s2idle-wake.md, docs/i2c-*.md,
    docs/mt7925-reset-panic.md, docs/nvidia-gb20b-suspend.md;
  - the PR #5 review records copied into docs/reviews.
- **Out of scope:** `docs/install.md`, `docs/rehearsal/`, and the build and install scripts
  (reviewer A).

### Independence and context limits

- The contract, read first as instructed, contains C-1. My assessment of that point was
  therefore not blind. The "deep" aspect of B-1 and the contradictions between docs I found on
  my own.
- I searched project memory after the initial assessment, not before. It showed the owner's
  decision of 2026-12-01 to run rtx24 daily with `ignore_wake`, which agrees with B-1.
- The commit messages and PR body were not used as evidence.

### Pristine source

- `ref/linux-nvidia-bos-7.0.0`, used read-only.
- `dl/*.dsc`, `.orig.tar.gz` and `.diff.gz` match the SHA-256 sums pinned in `sources`.
- `debian/changelog` reads 7.0.0-2027.28.
- Its `Makefile` has SUBLEVEL 14.

### Commands and results

1. **Applying the series.** `cp -al` of the pristine tree to `rv-B/`, then `patch -Np1
   --fuzz=0` for each patch in name order, and again with the repo's own `apply_patch_dir`
   under `set -euo pipefail`. All 12 applied (`ALL_OK`).
   - 0002, 0003 and 0004 apply with no offset.
   - 0014-0018 apply with line offsets only (largest 20).
   - Side effect: GNU patch leaves `drivers/net/usb/r8152.c.orig` behind when a hunk is applied
     at an offset. Nothing packages it. This is noted for reviewer A and is not a finding.
2. **0010-0018 against upstream.** Each commit fetched from git.kernel.org
   (`linux.git/patch/?id=<sha>`). In all nine:
   - the diff body is identical, ignoring `index` lines;
   - the message after `Upstream message:` is identical;
   - From, Date and author are identical;
   - Subject differs only by the `[PATCH]` prefix.
3. **`t-r8152.sh`'s result claim.** The test says the patched file is "upstream 7.2's r8152.c
   but for 115553b80f77, b7ebbf9f7aea and f93836b23677". Diffing the patched `r8152.c` against
   v7.2's shows exactly those three commits.
4. **Fixtures.** `cmp` of all 9 fixture files against the pristine tree: all identical.
5. **Ports against their originals.**
   - 0002 and 0003 diffed against `89489ea`: only line offsets change, plus 0002's shutdown
     hunk.
   - 7.3.6's fixtures (from git) diffed against 7.0's: `i2c-hid-core.c` differs only in three
     quirk entries plus one flag, and in `i2c_hid_core_shutdown()`'s panel-follower branch.
     `i2c-mt65xx.c` differs only in the bus regulator. Both docs say exactly this.
6. **0004 against PR #5.** Diffed against `6e0e265` and `c6e5938` (PR #5's tip; that commit
   only adds the review records). The code changes only in `pwrap_s2idle_init()`'s signature,
   its `NVDA0200` gate and the probe call site. The six review records are identical to PR #5's
   branch.
7. **Build.** `int/a1.log`, built from `1d81097`, whose `patches/ubuntu` differs from the head
   only in README.md. It shows `rc=0` after 1326 s. Every patched file compiled with no warning
   from our files: `power_wrap_s2idle.o` built in, `i2c-hid-core.o` and `r8152.o` as modules.
8. **Test suite.** `bash tests/run.sh`: **2220 passed, 0 failed, 4 skipped.** The skips were 3
   for shellcheck, which is not installed here, and 1 for the absent `build/dl/*.dsc`. The C
   harnesses built and ran with `cc`.
9. **rtx24, read-only.** Running 7.0.0-2027-nvidia-bos, and:
   - `/proc/cmdline` has `gpiolib_acpi.ignore_wake=NVDA9221:00@20`, from
     `/etc/default/grub.d/95-n1x-ec-ignore-wake.cfg`;
   - `mem_sleep` reads `s2idle [deep]`;
   - `NVDA0200:00`–`:06` and `NVDA9221:00` are present;
   - grub-common is 2.14-2ubuntu2.1, `GRUB_DEFAULT=0`, `GRUB_FLAVOUR_ORDER=nvidia`;
   - in `/proc/interrupts` the EC line is IRQ 69 (mt-eint 20) and pin 0x5F is IRQ 138
     (mt-eint 95), both with zero counts.
   - The journal of the boot before last has 3 "deep" suspends and 1 s2idle. The last boot (the
     one after the grub.d file was written) has 3 s2idle suspends of 4:40, 35:56 and 1:40, as
     docs/ec-s2idle-wake.md says. Those s2idle runs were selected by hand
     (`sudo tee /sys/power/mem_sleep` is in the journal); no sleep.conf sets them.
10. **GRUB order.** With rtx24's `/usr/lib/grub/grub-sort-version -r`, which 10_linux uses
    through `version_sort`:
    - `7.0.0-2028.29-n1x1 > 7.0.0-2028-nvidia-bos > 7.0.0-2027.29-n1x1 > 7.0.0-2027.28-n1x1 >
      7.0.0-2027-nvidia-bos`;
    - with `GRUB_FLAVOUR_ORDER=nvidia` the order is the same (the regex
      `-nvidia(\s*\d*)$` doesn't match `-nvidia-bos`);
    - with `GRUB_FLAVOUR_ORDER=nvidia-bos`, Canonical's sorts first.
    - `00_header` consumes `next_entry` whatever `GRUB_DEFAULT` is, so `grub-reboot` works with
      `GRUB_DEFAULT=0`.
    - Entry titles are `"%s, with Linux %s"` with OS "Ubuntu", inside "Advanced options for
      Ubuntu".
    - `/boot/grub/grub.cfg` is mode 0600, so the generated menu itself could not be read.
11. **Docs links.** A script resolved every relative link and `#anchor` in README, TODO,
    patches/ubuntu/README and docs/*.md: none broken.

### Attacks and probes

All of these ran on copies in `rv-B/`, deleted afterwards.

- **Mutant M1: drop 0004's `NVDA0200` gate** (`&& 0`). Caught by the behavioural harness (5
  GB10 cases fail: ops registered, `_EVT` handling and so on), not only by the text check.
- **Mutant M3: make 0002's rebased shutdown hunk fall through** (`return;` →
  `(void)0;`). Caught: 4 checks fail ("shutdown in PENDING/GAVE_UP: the IRQ freed only if it was
  requested", "SET_POWER … only when up").
- **Partial-carry simulation for rebase.md step 4.** This reproduced B-2.
- **NVIDIA 620.85.02 source on rtx24** (`/usr/src/nvidia-620.85.02`), searched for
  `acpi_scan_lock` and `acpi_dev_clear_dependencies`: no use of either (see B-4).
- **`acpi_scan_lock` takers in Canonical's tree:** scan.c (hotplug, `clear_dep_fn`, `__init`
  boot paths, table-events work), dock.c, acpiphp_glue.c and sleep.c (not built on arm64). This
  matches docs/ec-s2idle-wake.md.

### Unverified

- The GB10 desktops' lack of `NVDA0200`: no GB10 is reachable. The design fails safe anyway,
  because `->begin()` also requires `NVDA9221:00` pin 20 to be a wake event.
- shellcheck of `lib-ec-wake.sh` and the tests: no shellcheck here.
- CI state: not checked.
- The patch header's "7.0.y stable ended at 7.0.14": not checked.
- 0002, 0003 and 0004 on hardware: out of scope (the owner test-boots).

## Checklist results

### 1. Panic & crash paths

No issues found. Checked:

- 0004's new code:
  - `acpi_gpio_wake_irq_triggered()` null-checks the result of `irq_get_irq_data`;
  - `clear_wake_irq_pending()` uses the checked `scoped_irqdesc_get_and_lock`;
  - `dev_name(event->controller)` is set before list insertion.
- 0002's rebased shutdown hunk.
- 0003's offsets-only port.
- The NVDA0200 call (`acpi_dev_present` with uid NULL, hrv -1).

0010-0018 are not reviewed for design, per the contract.

### 2. Concurrency & thread safety

No issues found in the port. The suspend-path state is touched only by the suspending task:
`pwrap_s2idle_ec` is set in `->begin()` and read in prepare, wake, restore and end. In 7.0's
`suspend.c`, `->end()` always follows `->begin()`, including on errors (`platform_suspend_begin`
→ `Close:` → `platform_resume_end`), so `acpi_scan_lock` is always released.

`acpi_os_wait_events_complete()` in 7.0 flushes only `kacpid_wq` and `kacpi_notify_wq`, never
`kacpi_hotplug_wq`. So flushing Notify handlers while `acpi_scan_lock` is held cannot deadlock on
hotplug work.

The scan-lock analysis in the patch header and doc holds for Canonical's tree (see Attacks),
including the documented boot-enumeration window.

### 3. Resource management

No issues found. `wake_node` is added and removed under `acpi_gpio_wake_events_lock`, paired with
`enable_irq_wake` and `disable_irq_wake`. The ops are never unregistered, and Canonical's
power_wrap is `bool`, built in, with `suppress_bind_attrs`.

### 4. Error handling & system boundaries

- **B-1** (Major): the ignore_wake check gives the wrong instruction at an operator boundary.
- `ec_ignore_wake_status` parses `(null)`, empty, lists and look-alike pins correctly
  (`t-ec-wake.sh`, 11 cases).

### 5. Input validation & security

No issues found.

- The pins in `sources` verify, and rebase.md's procedure checks the headers .deb against
  apt's signed index.
- Context, not a finding: the `.dsc` itself is checked only against the bytes downloaded over
  HTTPS from launchpadcontent.net. `dpkg-source` warns "no acceptable signature found".
- 0010-0018 add no new capabilities beyond upstream's, plus a firmware request.

### 6. Semantic correctness

- **0002 port.** Correct. 7.0's `i2c_hid_core_shutdown()` has no panel-follower branch, and the
  retry stop is placed before 7.0's `SET_POWER`, where it was in 7.3.6. Panel followers never
  retry, so they keep 7.0's stock shutdown, which the harness now expects
  (`cases-teardown.c:72-93`). Nothing else is lost (method 5).
- **0003 port.** Correct. It is unchanged; 7.0's `mtk_i2c_transfer()` lacks only the bus
  regulator, and the `reinit_per_xfer` reset still follows `clk_bulk_enable`.
- **0004 port.** Correct.
  - Canonical's power_wrap has no `pwrap_is_n1x_laptop()` or `pwrap_default_s2idle()`.
    `pwrap_s2idle_init()` gates on `PLID == MT8901 && acpi_dev_present("NVDA0200")`.
  - Probe calls it last, after `pwrap_lps0_init()`. Canonical's LPS0 `_DSM`s are in noirq,
    between `->prepare()` and `->restore()`, the same nesting as x86's LPS0 inside
    `acpi_s2idle_wake`.
  - Only power_wrap registers s2idle ops on arm64.
  - PSCI's suspend ops have no `->begin()`, so the doc's claim holds.
  - On "deep", nothing but the genirq `IRQS_REPLAY` clear applies.
  - Limited to N1x laptops: yes. Gated twice, on NVDA0200 at probe and on the EC pin being a
    wake event at `->begin()`.
- **Docs findings:** **B-1**, **B-2**, **B-4**, **B-5**.
- **Verified accurate:**
  - patches/ubuntu/README's table (authors, SHAs, tags, "line offsets only");
  - README's GRUB section and its `grub-reboot` and `FLAVOUR_ORDER` statements;
  - README's Updates (same-ABI and new-ABI ordering);
  - docs/i2c-hid-probe-retry.md "On Canonical's kernel", including that hid-asus 7.0 matches
    0x4b42 but not 0x4543;
  - docs/i2c-mt65xx-windows-parity.md "On Canonical's kernel" (the noirq pwrap suspend and
    resume, `i2c_mark_adapter_suspended`);
  - docs/ec-s2idle-wake.md's journal figures and pin 0x5F's IRQ.

### 7. Architecture & design

No issues found in scope. 0004 keeps platform policy in power_wrap; gpiolib, genirq and ACPI
stay generic, which `t-ec-s2idle.sh` checks. rebase.md is otherwise a usable procedure:

- each step is concrete;
- the fixture table maps to tests;
- it is honest that the procedure is unrun.

### 8. Test quality

No issues found.

- The fixtures are byte-identical to the pristine tree, pinned by SHA-256.
- The harnesses run the patched code itself.
- The changed expectation (a panel follower's shutdown) is justified by 7.0's stock code, which
  I verified.
- Mutants M1 and M3 are caught by behaviour.
- `t-r8152.sh` checks provenance, the applied result, re-application, out-of-order application,
  and the no-firmware path.
- Context: the r8152 tests are textual on the no-firmware path (they extract functions); for
  vendored code that is the right depth.
- Gap noted with B-1: `t-ec-wake.sh:13-15` pins the misleading message verbatim, so it enforces
  B-1's text.

### 9. Code organization

- **B-3** (Nit): docs/ec-s2idle-wake.md is over the repo's ~300-line rule.
- No dead code or stale TODOs in the patches.

## Findings

### B-1 — Major — the ignore_wake check and docs tell the owner to drop a workaround the project says to keep

**Locations:**

- `scripts/lib-ec-wake.sh:19`
- `docs/ec-s2idle-wake.md:66-69` ("**Remove that parameter with the first kernel that has
  0004**")
- `README.md:89` ("It replaces `gpiolib_acpi.ignore_wake=…`")
- `patches/ubuntu/README.md:14` ("Replaces …")
- `tests/t-ec-wake.sh:13-15` (pins the message)
- `scripts/check.sh:10-11` (header)

**Contradicted by:**

- `README.md:201-213` ("keep the file until 0004 is tested in suspend-to-idle…")
- `TODO.md:26-38`

**Requirement:** the docs must be accurate (W4), and the owner keeps Canonical's kernel
bootable and updated next to ours (contract preamble).

**Trigger and impact:** on the P16, every `bash scripts/check.sh` prints:

> WARN gpiolib_acpi.ignore_wake=…: the EC can't wake the laptop… This kernel's suspend-to-idle
> sleeps through the EC's other events without it (patches/ubuntu/0004): remove NVDA9221:00@20
> from the kernel command line…

Following that advice removes the parameter for every kernel GRUB boots. GRUB's grub.d drop-ins
set one command line for all entries.

- **Canonical's kernel:** goes back to ending every suspend 4–5 s in. rtx24's journal shows 3
  "deep" and 1 s2idle doing so without the parameter.
- **Our kernel:** suspends to "deep" by default (`mem_sleep` = `s2idle [deep]`, the same
  config, and nothing sets `mem_sleep_default`). 0004 never acts there, and per README:209-211
  "deep" may wake 4–5 s in as well.
- **The benefit** (the lid wakes it) exists only in s2idle, which is neither kernel's default,
  and 0004 has not run on hardware.

The message also says "This kernel" whatever kernel is running.

Project memory records the owner's decision of 2026-12-01 to run rtx24 daily with this
parameter.

**C-1 (coordinator):** holds. It is the Canonical-kernel half of this defect and is tracked here
as B-1. B-1 adds the "deep" half and the contradictions between docs.

**Suggested fix:**

1. Make the line report the state without telling the owner to remove the parameter. For
   example: "INFO/OK gpiolib_acpi.ignore_wake=NVDA9221:00@20 is set: the lid doesn't wake the
   laptop. Keep it until 0004 is tested in s2idle (TODO.md). It also applies to Canonical's
   kernel, which wakes every 4–5 s without it, and to 'deep' on either kernel." If you keep it a
   WARN, say the same.
2. Optionally, recommend removal only when `/sys/power/mem_sleep` selects `[s2idle]`, still
   mentioning Canonical's kernel.
3. Align ec-s2idle-wake.md:66-69, README:89 and patches/ubuntu/README:14 with README:201-213 and
   TODO: 0004 is meant to replace the parameter once tested, but it doesn't replace it yet.
4. Update `t-ec-wake.sh:13-15`.

### B-2 — Minor — rebase.md step 4 can misreport a partly carried patch as fully carried

**Location:** `docs/rebase.md:116-129`.

**Requirement:** rebase.md is a usable per-release procedure that keeps "only the patches still
needed" (contract W4 and preamble).

**Trigger:** step 4 runs `patch -R --dry-run` on `build/linux-nvidia-bos-$V`, the tree that
`apply_patch` (`--forward --batch`) has just partly modified. For a multi-file patch whose
changes to one file Canonical already has, GNU patch skips that file as "previously applied" but
applies the other files. The reverse dry-run then succeeds on every file, and the doc says
"Canonical carries it": delete the patch, its tests and its fixtures. The doc's own line 125
claim, "it left that patch's files alone", is true only per file.

**Evidence (reproduced):**

1. On a `cp -al` copy, I applied only 0004's `kernel/irq/pm.c` part, simulating Canonical
   picking up the genirq change. The doc itself says "the genirq change stands on its own".
2. `apply_patch` of 0004 printed "Reversed (or previously applied) patch detected! Skipping
   patch. 2 out of 2 hunks ignored" and returned 1. Meanwhile `power_wrap_s2idle.c` and the
   other files were created or patched.
3. The doc's `patch -R --dry-run --fuzz=0` then returned **0** for all 10 files.

Following the doc would delete all of 0004, and with it the s2idle ops, while only the genirq
part was upstream. The build would then pass, so the loss is silent.

**Suggested fix:** run the reverse check on a fresh tree with only the earlier patches applied,
or check the patch per file. For example: unpack afresh, apply `0001…NNNN-1`, then
`patch -R --dry-run` and also `patch --dry-run --forward`. Say that a patch which reverses only
in part must be split or refreshed, not deleted.

### B-3 — Nit — docs/ec-s2idle-wake.md is over the repo's ~300-line rule

**Location:** `docs/ec-s2idle-wake.md` is 332 lines; it was 277 at PR #5's tip.

**Requirement:** the contract's repo rule, files under ~300 lines. This PR shortened README.md
from 343 to 302 lines for the same reason.

**Suggested fix:** move "The port to Canonical's kernel" and "Tests", or the `acpi_scan_lock`
section, into their own page.

### B-4 — Nit — the scan-lock analysis names NVIDIA 620.73.04; this base runs 620.85.02

**Locations:**

- `docs/ec-s2idle-wake.md:173-175`
- the 0004 header, around line 165 ("NVIDIA's 620.73.04 open module take it nowhere")

The packaging now uses Ubuntu's stock 620.85.02 (README:34). I checked 620.85.02's source on
rtx24 (`/usr/src/nvidia-620.85.02`): it uses neither `acpi_scan_lock_acquire` nor
`acpi_dev_clear_dependencies`. The conclusion holds; only the version named is stale.

**Fix:** name 620.85.02 and say it was searched.

### B-5 — Nit — the example IRQ number is 7.3's

**Location:** `docs/ec-s2idle-wake.md:218-222` ("Watching it decide", written for Canonical's
kernel).

It shows `IRQ 72`, but on Canonical's kernel the EC line is Linux IRQ 69 (rtx24
`/proc/interrupts`: `69: … mt-eint 20 Edge ACPI:Event`). The doc's own `grep` matches text, not
the number, so the impact is small. Someone grepping for "IRQ 72" will miss it.

**Fix:** write `IRQ <n>` and say how to find `<n>`: the `mt-eint 20 … ACPI:Event` line in
`/proc/interrupts`.

## Severity summary

| Severity | Findings |
|---|---|
| Critical | none |
| Major | B-1: `scripts/lib-ec-wake.sh:19`; `docs/ec-s2idle-wake.md:66-69`; `README.md:89`; `patches/ubuntu/README.md:14`; `tests/t-ec-wake.sh:13-15`. Includes C-1. |
| Minor | B-2: `docs/rebase.md:116-129` |
| Nit | B-3: `docs/ec-s2idle-wake.md` (length); B-4: `docs/ec-s2idle-wake.md:173-175` and the 0004 header; B-5: `docs/ec-s2idle-wake.md:218-222` |

## Coordinator observation

C-1 holds and is tracked as **B-1**. I recorded B-1 above without consulting C-1's text further
than its presence in the contract.

## Context, not findings

- The contract says 0010-0018 are "by Birger Koblitz". 0011-0013 are by Chih Kai Hsu (Realtek).
  The patches keep the correct authors and README credits both.
- Upstream v7.2 has three r8152 follow-ups the series doesn't carry:
  - 115553b80f77, a duplicate bit clear;
  - b7ebbf9f7aea, a refactor of `r8157_hw_phy_cfg()`;
  - f93836b23677, a TRENDnet ID.

  The contract scopes the series as is. 115553b80f77 and b7ebbf9f7aea touch the RTL8157 code
  this series adds; they can be considered with a later refresh.
- `apply_patch` leaves `r8152.c.orig` in the build tree (offset hunks). It is harmless; flagged
  for reviewer A.

## What's done well

- The 0004 port is the smallest possible delta: one gate, re-derived from Canonical's code. The
  doc and header say exactly what changed and why, and the harness was extended to run that
  gate.
- Test fixtures are exact copies of Canonical's files, pinned by SHA-256. The tests apply the
  real patch parts and run the patched functions.
- The ports are honest. The panel-follower shutdown expectation was changed to 7.0's stock
  behaviour, with the reason written next to it, instead of being made to match 7.3.6.
- The r8152 backport is genuinely verbatim, with provenance checked mechanically per patch.
  `t-r8152.sh` even pins the result to "v7.2 minus three named commits", which I confirmed
  against kernel.org.
- The GRUB documentation is precise and correct for 26.04's Python `grub-sort-version`,
  including the `GRUB_FLAVOUR_ORDER` regex subtlety.
