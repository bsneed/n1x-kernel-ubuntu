# Exit-gate review 2, slice A (machinery): Canonical's 7.0.0-2027.28 base (PR #8)

## Summary

Slice A is the build, install, remove and check machinery for Canonical's `linux-nvidia-bos`
7.0.0-2027.28 kernel with our patches:

- `sources` pins Canonical's source package and base config by SHA-256, and `build.sh` checks
  the `.dsc` against the pins, runs `reconstruct` and gates on module signatures;
- `install.sh` simulates and checks every apt transaction, installs our kernel next to
  Canonical's, fences Ubuntu's `nvidia-dkms-620-open` to our kernels, and writes the
  nvidia-persistenced override;
- `--remove` purges our kernels, then takes off DKMS's leftover builds;
- `check.sh` reports the state.

The tests run each script whole on a closed PATH.

The machinery is in good shape at `a7a89fa`:

- Every earlier slice-A finding is fixed, and none has regressed.
- The suite passes in the worktree and in an isolated copy, shellcheck 0.9.0 is clean, and CI
  is green on this head.
- 27 of 29 targeted mutants were killed.

I found two minor issues and four nits, none of which blocks the gate:

- **G2-A1 (Minor):** a failing `systemctl daemon-reload` stops install.sh and `--remove`
  silently, before `update-grub`.
- **G2-A2 (Minor):** no test checks that the DKMS fence exists *before* `nvidia-dkms-620-open`
  is installed, which is the fence's whole point. A mutant that writes it after the apt install
  survives.

**Verdict: PASS.** Neither minor finding is a correctness or safety defect in the code as written.
G2-A1 is a recoverable failure path, and G2-A2 is a gap in the tests.

## Scope and Evidence

- **Review date:** 2026-12-19. The file name follows the 2026-12-18 series.
- **Snapshot:** `a7a89fa72f09179a02e8a578e86cd8c914b4c88d`, PR #8's head (`bsneed/canonical-rc5-base`).
  Range `89489ea17dcbdcdc8c02c4aa5f590d0b3a28bc20..a7a89fa72f09179a02e8a578e86cd8c914b4c88d`.
  The worktree was clean (detached HEAD). There was no staged, unstaged or untracked input other
  than this report.
- **Contract:** `int/review-contract.md`: W1, W3, the acceptance items (tests, CI, the 300-line
  rule, no AI attribution), and observation C-1, which belongs to slice B.
- **Slice:**
  - `sources`, `config/`, `.github/`, all of `scripts/`;
  - `tests/run.sh`, `tests/lib-flow.sh`, every `t-*-flow.sh` test, `t-flow-path`, `t-lib`,
    `t-install`, `t-steps`, `t-nvidia`, `t-grub`, `t-grub-order`, `t-build`, `t-modsign`,
    `t-ec-wake`, `t-i2c-hid`, and also `t-config-check` (it tests `scripts/config-check.sh`);
  - `docs/install.md` and `docs/rehearsal/2026-12-18-canonical-rc5.md`, checked against the scripts.

  I read every file in the slice in full.
- **Independence:** I formed my findings and ran every probe before reading
  `docs/reviews/2026-12-18-canonical-rc5-*.md`. The brief told me the topics of G-A1, G-A2 and
  G-A4 beforehand.

### Commands and results

| Command | Result |
| --- | --- |
| `bash tests/run.sh` (worktree, TMPDIR in scratch) | `tests: 2334 passed, 0 failed, 4 skipped`. Skips: no shellcheck (3), no `build/dl` `.dsc`. `git status` clean afterwards |
| `bash tests/run.sh` (isolated `git archive a7a89fa` copy, shellcheck 0.9.0 on PATH, Canonical's real `.dsc` copied into `build/dl`) | `tests: 2338 passed, 0 failed, 0 skipped` |
| `bash -n` over CI's list | clean |
| `shellcheck scripts/*.sh tests/*.sh nvidia-dkms/postinst nvidia-dkms/prerm nvidia-dkms/postrm`, shellcheck 0.9.0 (from `int/sc09/shellcheck_0.9.0-1_arm64.deb`, sha256 `01f85b20…`) | exit 0, no output |
| `gh pr checks 8` | `lint` pass (push run 50441666321 and pull_request run 50441670794, both on `a7a89fa`); `debs` skipped (no tag or `[build]`). CI log: `tests: 2337 passed, 0 failed, 1 skipped` |
| `sha256sum` of `dl/` against `sources` | `.dsc`, orig, diff and headers `.deb` all match; the `.config` inside the headers deb matches `BASE_CONFIG_FILE_SHA256` |
| Host | slate, Ubuntu 26.04, grub2-common 2.14-2ubuntu2.1 with `/usr/lib/grub/grub-sort-version`, dpkg, dkms 3.2.2-1ubuntu1. So `t-grub-order.sh` ran GRUB's real sort |
| rtx24, read-only (`ssh -o BatchMode=yes`) | running `7.0.0-2027-nvidia-bos`; `nvidia-compute-utils-620` 620.85.02-0ubuntu0.26.04.1; unit sha256 `5314d8d3…`, the same as `tests/fixtures/nvidia-persistenced-620.service`; no dkms, no `/etc/dkms`; `GRUB_DEFAULT=0`, `GRUB_FLAVOUR_ORDER=nvidia`; `gpiolib_acpi.ignore_wake=NVDA9221:00@20` on the command line |

### Probes and attacks

- **Mutation testing.** I ran 29 mutants, each in its own copy with its own TMPDIR, under
  `timeout -k 10 300 setsid`, and confirmed that each one changed the file. 27 were killed:
  - M01: unbuild before the purge (G-A1 reverted). 11 failures.
  - Persistenced: M02 no chmod, M03 no reload on write, M04 overwrite a foreign override, M05
    `--remove` keeps the override, M06 override after `update-grub`, M24 a stale override kept,
    M29 no reload on drop.
  - The fence: M08, the regex allows any kernel.
  - Unbuild: M09 no unbuild, M10 fixed arch.
  - M11: the rollback purges the other n1x kernels too (upgrade flow).
  - `--remove`: M12 purges an unrecorded DKMS package, M13 no running-kernel warning, M16 no
    simulation, M21 the state goes before update-grub, M22 no 7.3 refusal, M26 the fence is
    kept, M28 the purge-failure warning inverted.
  - Install: M14 `fresh` always set, M17 the simulation allows changes to installed packages,
    M27 any user-space version accepted.
  - Release names and the build: M19 `+n1x` release name (GRUB order), M20 no signature gate,
    M31 the signature gate passes with no modules.
  - M23: `apt-get` added to `FLOW_TOOLS` (caught by t-flow-path).

  Survivors: **M07** (G2-A2) and **M18** (G2-A3). For M07 I showed that it changes behaviour:
  with the apt-get stand-in recording what nvidia-dkms's postinst would see, the original prints
  `postinst sees fence: yes` and M07 prints `no`.
- **G-A1's premise, on real DKMS.** I ran slate's `/usr/sbin/dkms` 3.2.2 `unbuild`, as a
  non-root user, with `--dkmstree/--sourcetree/--installtree` in scratch. The kernel
  `7.0.0-2027.28-n1x1` had no headers, no `build` link and no `modules.dep`, as after a purge,
  with an `arm64` build installed. `unbuild` exited 0, deleted `updates/dkms/nvidia.ko.zst` and
  left `nvidia/620.85.02: added`. Reading the DKMS source agrees: `read_conf` reads
  `source/dkms.conf` and `do_depmod` skips a kernel without `modules.dep`. So purging first,
  then unbuilding, is safe.
- **G-A3's trap, negative control.** I appended top-level `dkms status` and `apt-get --version`
  calls to `t-remove-flow.sh` in a copy. slate has both tools for real. The run failed with
  `FAIL no flow test ran a host tool that changes the system`, naming both calls.
- **A failing `systemctl`** (stand-in `fail-systemctl`): G2-A1.
- **GRUB order:** `t-grub-order.sh` ran with grub 2.14's `grub-sort-version` and 10_linux's
  pipeline (I checked it at `/etc/grub.d/10_linux:374`), with and without
  `GRUB_FLAVOUR_ORDER`, and the mutant M19 was caught.
- **Profile name:** `pkg.linux-n1x.nokerneldbg` matches `scripts/package/mkdebian:258`
  (`<!pkg.${sourcename}.nokerneldbg>`) in the reference tree.
- **No AI attribution:** `git grep -i` for claude, anthropic, co-authored, generated with,
  copilot and AI over the slice at `a7a89fa`, and over every commit message in the range. The
  only hit is "the generated debian/" in a comment.
- **300-line rule:** every file in the slice is under 300 lines. The largest are
  `tests/lib-flow.sh` (250) and `tests/t-build.sh` (242).

### Not verified

- A real `install.sh`/`--remove` run at this head. The rehearsal ran at earlier commits; see
  G2-A5.
- Booting, `modprobe` or `nvidia-smi`. Out of scope: the owner test-boots.
- The `debs` CI job. It did not run on this head, which is allowed by the workflow.
- That DKMS moves Canonical's prebuilt module aside when the DKMS version is newer. This is
  still only from reading DKMS's source, as the rehearsal says.

## Checklist Results

### 1. Panic & Crash Paths

No issues found. I checked:
- `set -euo pipefail` in every script;
- `PIPESTATUS` handling in `module_tail` and `i2c_hid_has_retry`;
- `deb_has` reading the whole listing (the SIGPIPE case is tested);
- arithmetic only on counters.

`check.sh` deliberately uses `set -uo pipefail` without `-e`.

### 2. Concurrency & Thread Safety

No issues found within the scope. There is a window between `apt-get -s` and the real
transaction (for example unattended-upgrades). It is short, and apt's lock serialises the
transactions. A purge that fails is handled and reported (G-A1's fix). Not a finding.

### 3. Resource Management

No issues found:
- `TMP` and `$T` are removed by EXIT traps, and `deb_md5sums`'s temporary directory is removed;
- owned files are written to a temporary file, then chmod 644, then moved into place (M02 and M30 are caught).

### 4. Error Handling & System Boundaries

- **G2-A1 (Minor), `scripts/lib-steps.sh:142` and `:149`.**
  - **Requirement:** the scripts' convention is that every step that changes the system ends
    with `|| die "<step> failed (see above); …"` (`update-initramfs`, `update-grub`, apt, the
    NVIDIA build). Here, `systemctl daemon-reload` in `persistenced_apply` and
    `persistenced_drop` is bare.
  - **Trigger:** daemon-reload fails, for example when the systemd bus is unavailable, or in a
    chroot or container like the rehearsal's, where `systemctl` was stubbed for this reason.
    `set -e` then ends the script:
    - install.sh exits 1 after "Refreshing every initramfs", with no ERROR line. It does not run
      `update-grub` or `grub_report`, and it never prints "Done".
    - `--remove` exits 1 after the purge and the initramfs refresh, again with no message. It
      does not run `update-grub`, and it keeps `/var/lib/n1x-kernel-ubuntu` and its record.
  - **Evidence:** reproduced with the stand-ins (`fail-systemctl`, which `lib-flow.sh` already
    supports). The install log ends with `update-initramfs -u -k all|systemctl daemon-reload`, and
    the err file is empty. The `--remove` log ends the same way, and `flow_ours` still shows
    the record.
  - **Impact:** the user gets no explanation. The kernel packages' own hooks have already run
    update-grub, so the boot order is right, and re-running recovers.
  - **Fix:** the override takes effect at the next boot anyway, so warn and continue:
    `systemctl daemon-reload || warn "systemctl daemon-reload failed; the nvidia-persistenced override takes effect at the next boot"`.
    Alternatively, `|| die` in the house style. Add a flow case with `fail-systemctl`.
- Everything else checked: every `die` names the step and what to do; apt's own output is shown;
  `dsc_check` prints both lists; `unsigned_modules` tells "unsigned", "cannot decompress" and
  "no modules" apart.

### 5. Input Validation & Security

No issues found:
- every download is SHA-256-checked (`--proto '=https'`), and the `.dsc` is cross-checked;
- the record file is matched with `grep -x` (tested against look-alike records);
- every file that install.sh owns has a marker line, and files that someone else wrote are
  refused (the fence) or left alone (the persistenced override, the dracut drop-in);
- `grub_setting` sources `/etc/default/grub` as root, as grub-mkconfig itself does;
- no new network access outside `build.sh`'s pinned fetches, and no added dependencies
  (`build-deps.txt` is unchanged).

### 6. Semantic Correctness

No issues found. I traced W1 and W3 to the code and the tests:
- **W1:** Canonical's pins and the `.dsc` check (t-build, t-build-flow); the base config from
  the headers deb, with its own SHA-256; no Omarchy keys (t-lib).
- **W3:**
  - names: `7.0.0-2027.28-n1x<N>` (t-lib);
  - the GRUB order with GRUB's real sort (t-grub-order);
  - the fence regex re-read the way DKMS reads it (t-nvidia), and checked against DKMS 3.2.2's
    `read_conf` and `BUILD_EXCLUSIVE_KERNEL` match;
  - the stock DKMS package at the user-space version (t-nvidia, t-install-flow);
  - the parked package's templates (t-build);
  - GRUB_DEFAULT never set (t-steps).
- **Rehearsal acceptance:**
  - installing next to Canonical's kernel, and `--remove` leaving it untouched: the flows
    assert this;
  - `full-upgrade` neither removes nor holds ours: shown in the rehearsal.

### 7. Architecture & Design

No issues found:
- the libraries are split by concern (lib-install reads, lib-steps changes, lib-nvidia has no
  side effects);
- `install.sh` can be sourced for the tests;
- GRUB policy stays read-only;
- the parked NVIDIA package is kept, not deleted, and isolated.

### 8. Test Quality

- **G2-A2 (Minor), `scripts/install.sh:102`, `scripts/lib-steps.sh:21–35`, `tests/lib-flow.sh:54–95`.**
  - **Requirement:** the contract asks for exhaustive tests of every changed behaviour. The
    fence's key property, in `lib-steps.sh:21–22` and `docs/install.md:34`, is that
    `/etc/dkms/nvidia.conf` exists *before* `nvidia-dkms-620-open` is installed. Otherwise its
    postinst builds for every kernel with headers, Canonical's included, and once the versions
    differ, DKMS's module shadows Canonical's prebuilt one.
  - **Evidence:** mutant M07 survives (2338/0). It keeps the foreign-file refusal before apt,
    but writes the fence after the apt install. Its behaviour differs: an apt-get stand-in that
    records the fence when nvidia-dkms-* is installed shows `yes` at the original code and `no`
    under M07. The only ordering check today is indirect: the refusal of someone else's file
    happens before apt.
  - **Fix:** have the apt-get stand-in log `fence:yes|no` when it installs `nvidia-dkms-*`, and
    assert `fence:yes` in t-install-flow's first-install case.
- **G2-A3 (Nit), `scripts/check.sh:93–96`, `tests/t-check-flow.sh:36`.**
  - **Problem:** `t-check-flow` always sets `PERSISTENCED_UNIT` to a missing file, so
    check.sh's persistenced line never runs whole. Mutant M18 (the block skipped) survives.
    `persistenced_status` itself is well tested in t-nvidia.
  - **Fix:** one healthy case with the fixture unit and an override from
    `persistenced_override`, expecting the OK line and 13 OK.
- **Otherwise strong:**
  - the flows assert full call logs and the state after them, and refusals assert that nothing
    changed;
  - the new t-persistenced-flow runs rtx24's byte-identical unit under `umask 077`;
  - t-upgrade-flow covers n1x1 then n1x2, `--remove` of both, and a failed n1x2 build that
    leaves n1x1 alone;
  - the closed PATH is checked by t-flow-path;
  - both sides of the invariants are tested.

### 9. Code Organization

- **G2-A6 (Nit), `tests/t-config-check.sh:3`.** The header says run.sh "defines eq, fails, $T,
  $P and $OSI". This range removed `P` and `OSI` from run.sh (they were in 89489ea's
  `tests/run.sh:43,45`). `tests/t-patch.sh:3`, slice B's file, has the same stale line. Fix:
  "defines eq, fails, skip and $T", as the other test files say.
- The docs, checked against the scripts:
  - **G2-A4 (Nit), `docs/install.md:142–143`.** For a manual purge of an old revision, it says
    to take the `arm64` DKMS build off "first", the order cf00af4 moved away from in `--remove`
    because a failed purge then leaves the kernel without its driver. Unbuilding after the
    purge works (probe above). Fix: "After the purge, take it off … (`--remove` does this)".
  - **G2-A5 (Nit), `docs/rehearsal/2026-12-18-canonical-rc5.md:211–240`.** The rehearsed
    `--remove` ran at `6ef3980`, when it unbuilt before the purge. "Not covered here" records
    one later change (`60fa93e`), but not cf00af4's purge-then-unbuild order. Fix: one bullet
    saying the order changed after the rehearsal and was checked only with DKMS 3.2.2 on
    scratch trees and the stand-ins.
  - Everything else in `docs/install.md` matches the scripts: steps 1–6, the record, `--remove`,
    the GRUB warnings, and the updates.

## Severity Summary

- **Critical:** none.
- **Major:** none.
- **Minor:**
  - G2-A1: `scripts/lib-steps.sh:142,149`, an unchecked `systemctl daemon-reload` stops install
    and `--remove` silently;
  - G2-A2: `scripts/install.sh:102` and `tests/lib-flow.sh:54–95`, the fence-before-install
    order is untested (M07 survives).
- **Nit:**
  - G2-A3: `scripts/check.sh:93–96`, the persistenced line is never run in t-check-flow (M18 survives);
  - G2-A4: `docs/install.md:142–143`, "first" for the manual unbuild;
  - G2-A5: `docs/rehearsal/2026-12-18-canonical-rc5.md:231–240`, the post-rehearsal change in
    `--remove`'s order is not noted;
  - G2-A6: `tests/t-config-check.sh:3` (and slice B's `tests/t-patch.sh:3`), the stale `$P`/`$OSI`.

## Prior finding resolutions (read after the assessment above)

I read `2026-12-18-canonical-rc5-exit-gate-A.md`, `-exit-gate-resolutions.md` and `-rereview.md`.

| ID | Status at a7a89fa | Evidence |
| --- | --- | --- |
| A-1 (ignore_wake advice) | fixed, holds | `lib-ec-wake.sh` keeps the parameter, and its WARN names Canonical's kernel sharing GRUB's command line; t-ec-wake asserts it never says "remove" |
| A-2 (orchestration tested only by grep) | fixed, holds | the flows run the scripts whole; 27/29 mutants killed (survivors G2-A2, G2-A3 are new gaps, not A-2's) |
| A-3 (signature gate passes with no modules) | fixed, holds | M31 (`n -gt 0` check removed) killed by 4 tests |
| A-4 (dracut wording) | fixed, holds | `install.sh:113–116`, `check.sh:69–72`, `docs/install.md:53–60` |
| A-5 (wrap) | fixed, holds | `docs/install.md` wraps cleanly |
| A-6 (line counts) | fixed, holds | every file in the slice is under 300 lines |
| R2-1 (flows could reach the host's dkms) | fixed, holds | `flow_path` is closed; t-flow-path passes; M23 killed |
| R2-2 | n/a | a slice-B doc |
| R2-3 (zstd guard) | fixed, holds | `t-build-flow.sh:127–134`; only the `.ko.zst` cases need zstd |
| G-A1 (unbuild before the purge) | **fixed** | `purge_kernels` (`lib-steps.sh:87–100`) purges first and unbuilds only on success, and warns when a kernel is left without a build. M01 (order reverted) is killed by 11 tests. Real DKMS 3.2.2 unbuilds a purged kernel's build (probe) |
| G-A2 (persistenced untested) | **fixed** | `t-persistenced-flow.sh` with rtx24's byte-identical unit; mutants M02–M06, M24 and M29 killed, including round 1's surviving daemon-reload mutant (M03) |
| G-A3 (trap overstated) | **fixed** | the trap is first on PATH for flow files (`run.sh:58–64`); the negative control on a host with real `dkms` and `apt-get` failed as expected |
| G-A4 (no upgrade flow) | **fixed** | `t-upgrade-flow.sh`, three cases; M11 killed by the upgrade and rollback tests |

**No earlier slice-A finding is unresolved or regressed.** New open findings: G2-A1 to G2-A6.

## What's Done Well

- G-A1 is fixed the right way. The safe order (purge, then unbuild) is backed by a reading of
  DKMS's own code, and a failed purge now says which kernel not to boot.
- The persistenced and upgrade flows use real data (rtx24's unit, byte for byte) and assert
  ordering (`daemon-reload` before `update-grub`), permissions under a hostile umask, and that
  someone else's files are left alone.
- The test harness guards itself: a closed PATH checked against every host tool that changes the
  system, plus a trap for the test files' own calls, and that guard is itself checked.
- `apt_sim_check` blocks a transaction that changes anything of Canonical's, on both install and
  remove, and both the successful path and the refusals are tested.
