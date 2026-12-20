# Exit-gate review, slice B: tests, docs and rehearsal of NVIDIA 0009 on the rc5 base

## Summary

PR #9 brings `patches/nvidia/0009` (USB-C connectors reported as DisplayPort) to the Canonical
rc5 base as our own DKMS package, `n1x-nvidia-dkms-620-open` 620.85.02-n1x1, with a fallback to
Ubuntu's `nvidia-dkms-620-open` whenever ours doesn't apply. Slice B covers the tests, the docs,
the rehearsal, `patches/nvidia/README.md`, and 0009's header and note.

Overall the slice is in good shape:

- The suite passes on the reviewed commit: 2542 passed, 0 failed, 1 skipped, with shellcheck
  0.11.0 on PATH. CI's lint passes at the PR's head.
- 66 mutants were run in an isolated copy, aimed at the newest paths. Only four survived the
  tests that should catch them: two expose test gaps (EGB-01, EGB-02), and two are caught only
  by a textual check (EGB-03).
- Every doc claim I checked holds against the code. That covers N4's table, 0010's premise,
  0008's fix and 0009's "unchanged" against NVIDIA's real 620.85.02 tarball.
- I walked rebase.md's NVIDIA procedure through step 4 on a fake 620.85.03. It runs as written,
  and the suite still passes after its edits.
- Every rehearsal quote I checked matches its evidence. The rehearsal says what it did not run.

There are two minor findings and three nits. None is a new correctness or safety issue in the
shipped code.

- **EGB-01 (minor):** rebase.md step 3 says to "carry over" Ubuntu's DKMS patches, but leaves
  out the two edits that make a carried patch take effect. The test it cites as the check
  doesn't notice a new Ubuntu patch.
- **EGB-02 (minor):** the fence's status filter is half untested.

**Verdict: slice B passes the exit gate.** None of the findings blocks marking PR #9 ready.

## Scope and Evidence

- **Date:** 2026-12-19.
- **Kind of review:** a fresh, full exit-gate review, slice B, round 3 of run rc5-nvidia-usbc-dp-1.
- **Repository:** `/home/bsneed/work/n1x-kernel-ubuntu-nvidia`, branch `bsneed/rc5-nvidia-usbc-dp`
  (a shared checkout; no tracked file edited, no git writes).
- **Base:** `9cfb2ab03879949e1f742ad8ac22bff2cae32ee2` (`bsneed/canonical-rc5-base`, PR #8).
- **Head:** `6bee0a60814c56e147ca1d7688986d4eef41e6fd`, which is PR #9's `headRefOid` (draft, open).
- **Range:** `9cfb2ab..6bee0a6` (5 commits: 5a1a001, 642c0fe, 1ae5b06, 7abc185, 6bee0a6).
- **Uncommitted inputs:** none. `git status` was clean before this report was written.
- **Contract:** the owner's brief (N1–N5, B1–B3, ~300 lines, no AI attribution), as relayed in
  this round's task.
- **Slice:**
  - `tests/` (every changed or new file, with fixtures and `run.sh`);
  - README.md, TODO.md, `docs/install.md`, `docs/rebase.md`, `docs/rebase-r8152.md`,
    `docs/nvidia-gb20b-suspend.md` and `docs/rehearsal/2026-12-19-nvidia-0009.md`;
  - `patches/nvidia/README.md`, and 0009's header and note.
  - Slice A (the packaging and scripts) was read in full as context. My notes on it are at the
    end.
- **Independence:** everything up to "Prior findings" was assessed and recorded before I read
  `docs/reviews/2026-12-19-nvidia-0009-*`. I wrote the list to scratch (`initial-findings.txt`)
  first. Commit subjects were visible in `git log`. One project memory was recalled: the scope
  of the PR and its "mark ready, never merge" authority.

### Commands and results

The scratch directory is `/home/bsneed/work/n1x-scratch/rc5-nvidia-usbc-dp/EGB/`, with TMPDIR
inside it. The W1/W2 evidence was only read; the chroots were read in place.

1. **`bash tests/run.sh` on the checkout,** with `W1/bin` (shellcheck 0.11.0) on PATH: 2542
   passed, 0 failed, 1 skipped (`dsc`: no `build/dl`), exit 0. shellcheck ran, so its
   `t-nvidia-pkg` checks were not skipped.
2. **shellcheck 0.11.0 on CI's list** (`scripts/*.sh tests/*.sh` and the five `nvidia-dkms/`
   scripts): exit 0. **`bash -n`** on the same list: clean.
3. **`gh pr view 9` / `gh pr checks 9`:** head is 6bee0a6. `lint` passes in both runs, and
   `debs` was skipped (no `[build]`).
4. **Attribution:** no AI attribution in the commit messages or the added lines. Line counts:
   README.md 301, rebase.md 290, the rehearsal 295. Every other changed non-review file is under
   300, except the vendored `later/0003` (349, unchanged content).
5. **Negative controls:** `git archive 6bee0a6` went into scratch, with a runner that sources
   only the chosen `tests/t-*.sh`. Each mutant was a fresh copy with one `sed`. The harness
   refuses a mutant that changes nothing, and it records the exit status and the failing test
   names. There were 66 valid mutants; three malformed ones were discarded and redone. The
   results are below under Test Quality.
6. **N4/N1 on NVIDIA's tarball** (`W1/dl/nvidia-run/…620.85.02.tar.xz`):
   - Its SHA-256 `536c6c2d…9bd9b8` matches `sources`, and NVIDIA's published `.sha256sum`
     (fetched from download.nvidia.com) matches too.
   - Each patch was dry-run alone, forward and reverse, with `--fuzz=0`.
   - I also read `g_gpu_nvoc.c/.h` and `nvkms-kapi-sync.c` (details under Semantic Correctness).
7. **The vendored Ubuntu files:**
   - `tests/fixtures/nvidia-dkms-620-open-620.85.02.dkms.conf` is byte-identical to rtx0's
     `/usr/src/nvidia-620.85.02/dkms.conf`.
   - `nvidia-dkms/patches/ubuntu-7.0-dma-buf-invalidate-mappings.patch` has the same header and
     body as Ubuntu's `buildfix_kernel_7.0-dma_buf_invalidate_mappings.patch`, apart from the
     `kernel-open/` paths, the index lines and three hunk offsets. Ours apply at 620.85.02's
     real offsets; Ubuntu's are stale.
8. **The rebase.md walk** (details under Semantic Correctness):
   - I ran steps 1–4 of "NVIDIA: a new user space" on a scratch copy of the checkout, with
     `HOME` in scratch and a `curl` stand-in serving a fake 620.85.03 tarball: 620.85.02's,
     re-versioned.
   - Step 4's command built `n1x-nvidia-dkms-620-open_620.85.03-n1x1_arm64.deb` in 1 min 24 s,
     with the test build, against W1's extracted n1x1 headers.
   - The deb's `SOURCE` names the clean walk commit.
9. **The rehearsal audit:** each quote and number was checked against `W1/share/rh/out/*`,
   `W1/logs/*`, `W2/share/out/*` and the `W1/chroot/r*` states (details under Semantic
   Correctness).

### Not verified

- **Hardware:** a boot of our kernel with either driver, `DP-N` connectors, a closed lid on a
  dock, `nvidia-smi`. rtx24 was not used.
- **Step 5 of the rebase procedure** (install, reboot, `check.sh`): no root and no install on
  the host. I checked check.sh's line by reading `nvidia_patch_status`.
- **The final hook under real DKMS.** 6bee0a6 restructured `kernel-postinst`'s step-aside loop
  (the R2-02 fix, the same DKMS calls) and reworded its no-driver warnings. These were run only
  against `tests/lib-nvidia-pkg.sh`'s stand-in. The rehearsal predates them and says so.
- **Rehearsal details absent from the evidence:**
  - "A second build, and a third from the final tree, gave the same SHA-256": only one deb is
    kept, and no log records the other hashes.
  - The 61 s and 86 s timings. The 1:04, 79 s and 60 s timings are in the logs.
- **A real Ubuntu 620.85.03** (none exists), `build.sh` end to end, and CI's `debs` job.

## Checklist Results

### 1. Panic & Crash Paths

No issues found.

- Scope: the test files and stand-ins in this slice, and the shell snippets in rebase.md that a
  user runs.
- The stand-ins use `set -u`. They guard their `rm -rf` with `${P:?}`, and their `grep -v`
  writes use `|| true`.
- The walk ran rebase.md's commands under `set -e` with no failure.
- The one `rm -rf` the docs give (`~/n1x-nvidia-620.85.03`) names its target in full.

### 2. Concurrency & Thread Safety

No issues found.

- Scope: the tests and their temp state, and the docs' procedures.
- Every flow and package test works in its own `$T/<name>` directory, reset by
  `pk_setup`/`flow_stubs`. Nothing runs in the background.
- `run.sh` now takes the `realpath` of `$T` (T-01), which removes a path-mismatch failure under
  an odd TMPDIR.

### 3. Resource Management

No issues found.

- Scope: the tests' temp directories and the rehearsal's scratch.
- `run.sh` traps an `rm -rf` of `$T` on exit. Running the suite left nothing behind in my
  TMPDIR, and the checkout stayed clean.

### 4. Error Handling & System Boundaries

No issues found in the slice.

- The tests cover dpkg-query failing, printing nothing, printing garbage, or printing each
  dpkg status.
- They also cover dkms missing, dkms actions exiting 3, 4, 5, 6, 9, 10, 11 and 77, and apt
  failing, both in simulation and for real.
- The docs give the way out for each failure that install.sh, the hook and check.sh report.
- The exception is EGB-02: the fence's status parsing is not tested for half its states.

### 5. Input Validation & Security

No issues found.

- **Sources:** the NVIDIA tarball is SHA-256-pinned (N2), and the pin equals NVIDIA's
  published sum. rebase.md has the user compare both sums and download outside the checkout.
- **Capabilities:** the tests reach no host tool that changes the system. `run.sh`'s trap log
  was empty, and the flow tests run on the closed `flow_path`.
- **New capabilities in slice A:** the kernel hooks run dkms as root, which is what they are
  for. They add no network or user input, beyond a kernel release that dpkg passes and that is
  matched against an anchored pattern first.
- **Dependencies:** no new dependency in the slice. The package depends on `dkms` and `g++`
  only, and tests assert that.

### 6. Semantic Correctness

Findings EGB-01 and EGB-04. Otherwise every claim I checked is true. In detail:

- **N1:**
  - 0009 keeps Ryan Hughes's `From:`, date, subject and message. The only change in the range
    is the note line "Checked against 620.85.02: unchanged."
  - It applies to 620.85.02 at fuzz 0 with no offsets, and doesn't reverse.
- **N4** (`patches/nvidia/README.md:21-29`, `TODO.md`): every row is true on the tarball.
  - 0003–0006 and 0010 apply alone.
  - 0007 doesn't apply alone. It does on top of 0005 alone, and on top of 0004–0006.
  - 0008 doesn't apply, and 620.85.02's `nvKmsKapiRegisterSemaphoreSurfaceCallback()` already
    frees `cb` on `NVOS_STATUS_ERROR_ALREADY_SIGNALLED` (`nvkms-kapi-sync.c:473-475`).
  - 0010's premise is gone: `gpuIsPowerManagementUnsupported` is `_e661f0` (returns `NV_TRUE`)
    only for GH100, GB100, GB102, GB110, GB112 and GR100. It is `_d69453` (`NV_FALSE`) by
    default, VF aside.
  - TODO.md assigns each patch: 0004–0007 to the USB4 PR, 0008 to deletion, 0003 to its own
    PR, and 0010 to deletion after a suspend on rtx24.
  - `docs/nvidia-gb20b-suspend.md`'s new note says the same.
- **N3's docs:**
  - README, install.md (steps 2–3, Updates, `--remove`) and rebase.md describe the code as it
    is. That covers:
    - the fence's two conditions;
    - the hook's three outcomes and its warnings;
    - the no-headers case;
    - `abort-*`;
    - the non-fresh note's three variants;
    - postrm's hand-back;
    - the prerm.d hook.
  - check.sh's lines quoted in the docs are the strings `nvidia_patch_status` and
    `nvidia_unpatched_note` print, and the tests assert them whole.
  - check.sh says plainly "patches/nvidia/0009 is not applied … Rebuild it: docs/rebase.md".
- **rebase.md "NVIDIA: a new user space", walked:**
  - Step 1 runs from the checkout and sets `$R`. Both `curl` URLs are NVIDIA's real layout, and
    the 620.85.02 `.sha256sum` exists and matches.
  - Step 2: `sources` edited as described.
  - Step 3: the 0009 dry-run command works as written. The fixture swap and the edit to
    `t-nvidia-pkg.sh` are the two lines the doc implies. After them, `bash tests/run.sh` gives
    2542/0/1.
  - Step 4: after the commit, the `nvidia-dkms.sh` command works as written, with
    `--out out` in `$R`. It replaces the old n1x deb in `out/`, and `SOURCE` is the clean
    commit.
  - The procedure is gap-free except for EGB-01.
- **The rehearsal** (`docs/rehearsal/2026-12-19-nvidia-0009.md`): checked line by line
  against the evidence; every item below matches.
  - **Package:** the deb's SHA-256 `baa6a077…` and size 16,063,596; the test build's vermagic;
    `Depends: dkms, g++`.
  - **Install:** the install log's four `==>` lines and the step-aside line; exit 0 in 1:18. The
    hash table (`7d768953…` unchanged; `/boot` changed in the two initrds only; DKMS
    `fc836ac3…` to `4beaa247…`). The `nvidia-drm.ko` srcversions, `B31114D…` to `CED9B3E…`.
    check.sh 10/0/1.
  - **Bump:**
    - The four simulations, identical between rb (ours) and rc (PR #8 only), each with 0
      removals. `showhold` empty.
    - The full-upgrade lines, with exit 0 in 60 s.
    - The post-bump `dkms status` (ours `built`, 620.85.03 `installed`), and check.sh before
      and after (10/0/1, then 9/1/1, with the WARN text verbatim).
    - install.sh's re-run warning, with the state unchanged.
  - **Rebuild:** `Deleting module nvidia/620.85.02-n1x1 completely`, the step-aside, the final
    status and link, `CED9B3E…`, Canonical's `7d768953…` unchanged, and the empty `showhold`.
  - **Kernel without install.sh (rk, rkb):** the autoinstall skip under aarch64, then our
    hook's build; the 620.85.03 case.
  - **`--remove` (rr, rp):** the purge lines, exit 0 in both. The DKMS lists end at the same
    `c73d52b4…` (7 lines). The two `/boot` lists differ in Canonical's initrd only (I diffed
    them).
  - **Purging only ours (ro):** one `Purg`, the hand-back line, and `B31114D…` again.
  - **Round-1 re-run (W2):** P6 before and after, abort-upgrade, the fence re-check, A-02
    before and after, C-01's five runs, and stock-first.
  - **Honesty:**
    - It says the chroots stand in for rtx24 and that 620.85.03 is a re-versioned 620.85.02.
    - It says the scripts were a working tree.
    - It says its quotes predate R2-01/R2-02's rewording.
    - It says what it did not cover.
  - Two details are not in the evidence (see "Not verified").

### 7. Architecture & Design

No issues found in the slice.

- The test layout separates concerns well:
  - `t-nvidia-pkg` covers the templates and the dpkg sequences;
  - `t-nvidia-hook` covers the kernel hooks;
  - `t-nvidia-conf` covers what DKMS decides from both dkms.conf files;
  - the flow tests cover the scripts as wholes;
  - `lib-nvidia-pkg.sh` holds a dkms stand-in modelled on 3.2.2 (`--all`, `-k`/`-a`, no `-k`
    meaning the running kernel, `build` refusing a build it has).
- What the stand-ins hide is listed under Test Quality.

### 8. Test Quality

Findings EGB-01, EGB-02, EGB-03, EGB-04 and EGB-05. The negative controls (mutant: tests run,
then the result):

| Area | Mutants killed | Survived |
| --- | --- | --- |
| kernel-postinst: fallback skipped, nodriver silenced, 77/77 warning forced, refused step-aside not stopping, fallback picking ours, picking the oldest, no unbuild of a stale build, the make.log warning on a refused step-aside, no headers check, "keeps" warning gone or forced on 77, same-version step-aside skipped, install failure ignored, installed check gone, fallback under aarch64 (H01–H08, H10–H16) | 15/15 (t-nvidia-hook, t-nvidia-pkg) | – |
| kernel-postinst's kernel pattern unanchored (H09) | by t-nvidia.sh's textual grep only | survives t-nvidia-hook (EGB-03) |
| kernel-prerm: no `-a`, stops on a failed unbuild, any kernel (R01–R03) | 3/3 | – |
| kernel-prerm's pattern unanchored (R04) | by t-nvidia.sh's grep only | survives t-nvidia-hook (EGB-03) |
| postinst without `abort-*`, without the leftover remove, hook failure ignored; postrm reinstalling over a driver, under aarch64, for any kernel; prerm without `--all`, on failed-upgrade (P01–P08) | 8/8 | – |
| our dkms.conf: status `[ih]??`, no epoch strip, no revision strip, no arch limit, no user-space gate; control with an NVIDIA `Depends` (C01–C06) | 6/6 | – |
| the fence: no user-space condition, no source check, aarch64 link, fixed tree, any of our versions, our versions not exempt, no kernel limit (F01–F05, F07, F08) | 7/7 | – |
| the fence's status filter `[ih][iUFWt]` → `[ih]??` (F06) | – | survives t-nvidia-conf, t-nvidia, t-check-flow, t-steps, t-install-flow, t-bump-flow (EGB-02) |
| install.sh non-fresh notes removed or swapped, "no driver" text, always rolling back, bump installing ours, bump not warning, purge warning gone, ours not purged, hook used for Ubuntu's version (I01–I10) | 10/10 | – |
| check.sh verdict branches, the firmware exemption (K01–K04) | 4/4 | – |
| nvidia-dkms.sh: no prerm.d hook, `later/` applied (B01, B02) | 2/2 (t-build-flow) | – |
| Ubuntu's fixture gains a 7.0 `PATCH` (G01) or an all-kernel `PATCH` (G02); changes a destination (G03) | G03 | G01, G02 (EGB-01) |

The newest paths the brief names are each killed by a behavioural test: the fallback and its
no-driver warnings, the kernel-prerm hook, the postinst on `abort-*`, install.sh's non-fresh
note, and the fence's active-build condition.

**What the stand-ins hide:**

- The flow tests' apt-get runs no maintainer scripts and no kernel hooks. Their
  `dkms-n1x-nvidia` is a stand-in, so install.sh is never run against the real hook in a test.
  The real hook and package scripts are tested only through `lib-nvidia-pkg.sh`'s dkms
  stand-in.
- That stand-in's `install` doesn't model DKMS taking off another version's installed build.
  The hook makes that moot by unbuilding the others first, and the rehearsal shows real DKMS
  doing it on the bump.
- Real-DKMS behaviour (the active link, archive and restore, autoinstall under aarch64) is shown
  only by the rehearsal, which predates 6bee0a6's hook edits.

### 9. Code Organization

Finding EGB-05 (pre-existing).

- rebase.md's r8152 section moved to `rebase-r8152.md`. I diffed the code blocks against
  9cfb2ab: they are the same, and the links resolve.
- No dead tests or stale TODOs. TODO.md's parked-package item is replaced, not left behind.

## Findings

### EGB-01 (Minor): rebase.md's "carry over" of Ubuntu's DKMS patches is incomplete, and the test it cites doesn't notice a new one

- **Where:** `docs/rebase.md:268-274`; `tests/t-nvidia-pkg.sh:34-50` (`dkconf`'s PATCH filter
  at `:39`); context in slice A: `nvidia-dkms/dkms.conf:27-28`, `scripts/nvidia-dkms.sh:79`.
- **Requirement:** N3's "docs/rebase.md must give the procedure", and B2's exhaustive tests.
- **Scenario:**
  1. Ubuntu's next 620 upload adds a build fix for its 7.0 kernels, as 620.85.02's did, as a
     new `PATCH[2]` with `PATCH_MATCH[2]='^(7\.0\.0)'`.
  2. Step 3 says to "carry over each one whose `PATCH_MATCH` takes our kernels", then says
     `t-nvidia-pkg.sh` "checks that `nvidia-dkms/dkms.conf` builds as Ubuntu's".
  3. Copying the patch into `nvidia-dkms/patches/` packages it (`nvidia-dkms.sh:65`), but
     DKMS applies only what `PATCH[]` lists. Our dkms.conf lists only `PATCH[0]`, and the test
     build applies the dma patch by name (`nvidia-dkms.sh:79`). The carried patch is never
     applied.
  4. The test stays green: `dkconf` prints only the dma patch's PATCH line.
- **Impact:** the laptop is safe. The test build or DKMS would fail on the API break, and the
  hook falls back to Ubuntu's driver. But the rebuild that step 3 promises doesn't happen, and
  the test that should catch it passes.
- **Evidence:** both mutants survive `t-nvidia-pkg.sh` (49/0), while G03 (a changed
  destination) is killed:
  - G01 appends `PATCH[2]="buildfix_kernel_7.0-new_api.patch"` and
    `PATCH_MATCH[2]='^(7\.0\.0)'` to the fixture;
  - G02 appends an all-kernel `PATCH[2]`.
- **New correctness/safety issue:** no. It is a gap in a future procedure and its check; the
  fallback keeps the kernel's driver.
- **Fix:**
  - In step 3, say that each carried patch needs a `PATCH[n]`/`PATCH_MATCH[n]` pair in
    `nvidia-dkms/dkms.conf` and a place in `nvidia-dkms.sh`'s test build. Better, have the test
    build apply what dkms.conf lists, which is slice A's call.
  - Make `dkconf` print every `PATCH[i]` whose `PATCH_MATCH[i]` matches the test kernel (or that
    has no `PATCH_MATCH`), by name with the paths normalised. Then a new Ubuntu patch for our
    kernels fails the comparison.

### EGB-02 (Minor): the fence's dpkg-status filter is untested for half the states it rejects

- **Where:** `scripts/lib-nvidia.sh:113` (the fence's `[ih][iUFWt]?*`);
  `tests/t-nvidia-conf.sh:8` (the header) and `:91` (the fence's only status cases).
- **Requirement:** B2. The file's header says it covers "every user space state and failure".
- **What is untested:** our dkms.conf's copy of the filter is tested with 19 statuses,
  including `iH` and `in` (`:51-52`). The fence's copy is tested with three only: dpkg-query
  failing, `garbage` and `rc`.
- **Mutant:** if the fence accepts any `[ih]` status (`[ih]??*`), every test still passes. With
  `nvidia-kernel-common-620` half-installed (`iH`) or wanted but not installed (`in`) at 620.85.02,
  and ours active, Ubuntu's 620.85.02 then steps aside too. Ours skips in that state, so
  neither would build.
- **Evidence:** mutant F06 survives t-nvidia-conf, t-nvidia, t-check-flow, t-steps,
  t-install-flow and t-bump-flow (389/0). Round 2's 896-case fence matrix was a probe, not a
  committed test.
- **New correctness/safety issue:** no. The shipped filter is correct; this is a test gap.
- **Fix:** run the fence over the same two status lists `ours:` uses. For each status, assert
  that Ubuntu's 620.85.02 skips (with ours active) exactly where ours builds.

### EGB-03 (Nit): the hooks' "debug flavour" cases pass without reaching the kernel filter

- **Where:** `tests/t-nvidia-hook.sh:22` and `:95`.
- **What happens:**
  - `pk hook "$N1-dbg"` has no `$P/modules/$N1-dbg/build/include`, so the hook leaves at the
    headers check whatever the pattern says.
  - `pk rmhook "$N2-dbg"` finds no builds for that kernel, so it does nothing either way.
- **Evidence:** mutants H09 and R04 drop the `$` anchor of the hooks' kernel pattern. Both pass
  t-nvidia-hook (33/0). Only t-nvidia.sh's textual `grep -cF "$NVIDIA_DKMS_KERNELS"` catches
  them.
- **New correctness/safety issue:** no.
- **Fix:** give `$N1-dbg` headers and a build in those two cases, so they test the pattern.

### EGB-04 (Nit): a hook test asserts silence for a no-driver outcome the fence cannot produce

- **Where:** `tests/t-nvidia-hook.sh:44-45` ("which skips too (fenced): nothing, success, no
  warning"); `nvidia-dkms/kernel-postinst:79` (`[ "$rc" -eq 77 ] || nodriver …`).
- **Why the fence can't be the cause:** ours exits 77 when the user space is not its version.
  The current fence makes Ubuntu's skip on an n1x kernel only when the user space equals
  Ubuntu's version *and* the active build is ours of that same version. Ours can't be both 77
  and that version's active build, and the old PR #8 fence never excluded n1x kernels.
- **What it leaves:** if both exit 77 here, Ubuntu's is excluding itself, for example a future
  `BUILD_EXCLUSIVE_*` in its dkms.conf. The kernel then has no NVIDIA driver, and this is the
  one no-driver path of the hook that prints nothing, against R2-01's aim.
- **New correctness/safety issue:** no. There is no present trigger.
- **Fix:** warn through `nodriver` whenever the hook leaves the kernel with no build, and keep
  the "older install.sh" wording only for `rc != 77`. Or rename the test and say in a comment
  why silence is right there.

### EGB-05 (Nit, pre-existing): `t-steps.sh` depends on the files run before it

- **Where:** `tests/t-steps.sh:7`.
- **What happens:** it sources only `scripts/lib-steps.sh`, but calls `apt_sim_check` (from
  lib-install.sh) and `nvidia_dkms_conf_text` / `NVIDIA_DKMS_MARK` (from lib-nvidia.sh). Run
  alone through `run.sh`'s loop it fails; after `t-nvidia.sh` only, 2 failures remain.
- **Why it's pre-existing:** 9cfb2ab's `t-steps.sh` has the same single source line and uses
  the same functions.
- **New correctness/safety issue:** no. The full suite passes in its alphabetical order.
- **Fix:** add `. scripts/lib-nvidia.sh` and `. scripts/lib-install.sh` at the top of
  `t-steps.sh`.

## Severity Summary

| Severity | Findings |
| --- | --- |
| Critical | none |
| Major | none |
| Minor | EGB-01: `docs/rebase.md:268-274`, `tests/t-nvidia-pkg.sh:34-50`; EGB-02: `scripts/lib-nvidia.sh:113`, `tests/t-nvidia-conf.sh:8,91` |
| Nit | EGB-03: `tests/t-nvidia-hook.sh:22,95`; EGB-04: `tests/t-nvidia-hook.sh:44-45`, `nvidia-dkms/kernel-postinst:79`; EGB-05 (pre-existing): `tests/t-steps.sh:7` |

New correctness/safety issue: none of the five.

## Prior findings (checked after the independent assessment above)

Read after `initial-findings.txt` was written: review-B, initial-resolutions, rereview and
rereview-resolutions (review-A only for its IDs). Each earlier item in or touching slice B, at
6bee0a6:

| ID | Status at 6bee0a6 | Evidence |
| --- | --- | --- |
| B-01 | Fixed | I walked steps 1–4 as written (above). |
| B-02 | Fixed | Fixture byte-identical to rtx0's. `t-build-flow`'s `dma.c` check is present. G03 is killed. EGB-01 is a new, narrower gap: a *new* Ubuntu patch. |
| B-03 | Fixed | `t-nvidia-hook.sh:39-41`; H05 is killed (6 failures). |
| B-04 | Fixed | `t-check-flow.sh` asserts the 0009 FAIL lines; K02 is killed (8 failures). |
| B-05 | Fixed | The stand-in models `--all`; P07 is killed (6 failures). |
| B-06 | Fixed | `t-bump-flow.sh` (i) and (ii); I06 and I07 are killed. |
| B-07 | Fixed | install.md step 2's fence sentence and step 3's "excludes itself" match the code. |
| B-08 | Fixed | 0007's row, confirmed on the tarball (alone: no; after 0005: yes). |
| B-09 | Fixed | rebase.md 290 and README 301 lines; the r8152 move is verbatim. |
| T-01 | Fixed | `run.sh:19` `realpath`. |
| R2-01 | Fixed | `nodriver` on all three paths; H02 is killed (5 failures). install.md step 3 is conditional. EGB-04 notes the one silent path left. |
| R2-02 | Fixed | The refused step-aside has its own warning, without make.log; H04 and H08 are killed. |
| R2-03 | Fixed | No `N3` in README, TODO, `docs/*.md`, `scripts/`, `nvidia-dkms/` or `patches/nvidia/README.md`. |
| R2-04 | Fixed | `$R` is set in step 1 and `cd "$R"` starts step 4. The walk ran from where each step starts. |
| A-01, A-02, C-01 | (slice A) | Their tests, in my slice, are present, and the mutants above kill them (H01–H16, R01–R03, P01–P03). |

No earlier finding is unresolved. The open items are EGB-01 to EGB-05 only.

Agreement with the earlier rounds:

- Round 1 B's "Not verified" also lists the unlogged second and third build hashes and the run
  times. Neither is in the evidence now either.
- The rereview's note that kernel-prerm runs on a reinstall (`upgrade`), and that the
  reinstall's postinst rebuilds ours, is consistent with my reading of the hooks.

## What's Done Well

- The hook's fallback is tested state by state: 77, failed build, failed install, refused
  step-aside, refused rebuild (exit 3), Ubuntu's fenced, failing or absent. Each assertion
  matches whole warning lines.
- Nearly every new behaviour has a test that a plausible wrong version fails: 60 of the 66
  mutants are killed by a behavioural test.
- `t-nvidia-conf.sh` sources the real dkms.conf files the way DKMS 3.2.2 does, with `$dkms_tree`
  and the active link, instead of grepping their text.
- The dpkg sequences are tested in order: an upgrade whose build fails, `abort-upgrade`, and
  prerm then postrm.
- The rehearsal is careful and candid:
  - it compares PR #8's `--remove` with ours on equal footing;
  - it records the firmware fault the first bump run found, and the fix;
  - it says plainly which quotes predate later rewording.
- 0009 is carried as it was, with an accurate note. N4's table can be reproduced from the
  tarball line by line.
- The vendored dma patch was refreshed to 620.85.02's real offsets instead of copied with
  Ubuntu's stale ones.

## Notes on slice A (not reviewed in depth)

- `scripts/nvidia-dkms.sh:79` names the one dma patch for the test build, while DKMS applies
  `PATCH[]` from `dkms.conf`. The two can drift (EGB-01). Applying the patches dkms.conf lists,
  for the test kernel's release, would keep them one.
- `nvidia-dkms/kernel-postinst:79` puts any Ubuntu 77 down to "an older install.sh". With the
  current fence that is only true of a hand-edited or pre-release conf (EGB-04).
- When ours fails during `install.sh`, the hook runs twice: from our postinst, then from
  `nvidia_for_release`. Its warnings print twice (W2 `p6-after.log:42,66`). That is cosmetic.

## Scratch kept as evidence

`/home/bsneed/work/n1x-scratch/rc5-nvidia-usbc-dp/EGB/`, text only. The scratch copies of the
tree, the extracted tarball, the fake 620.85.03 and the walk checkout and its deb are deleted.

- `evidence/initial-findings.txt`: the findings, recorded before reading the earlier rounds.
- `evidence/run-checkout.txt`: the full suite on the checkout (2542/0/1).
- `evidence/mutations-{hook,pkg,scripts,build,fixture}.txt`: one line per mutant.
  `evidence/mut-<ID>.log` holds each mutant's full test output.
- `evidence/n4-dryrun.txt`: every patch, forward and reverse, on 620.85.02.
- `evidence/walk-steps1-3.txt`, `walk-step4-tests.txt`, `walk-step4-build.txt`,
  `walk-curl.log`, `walk-diff-stat.txt`: the rebase.md walk.
- `bin/mut.sh`: the mutant harness.
