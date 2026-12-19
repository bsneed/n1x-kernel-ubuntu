# Exit-gate review: Canonical rc5 base, slice A (machinery)

## Summary

This slice moves the build to Canonical's `linux-nvidia-bos` 7.0.0-2027.28 source package, with
pinned SHA-256 sums, a `.dsc` cross-check, `reconstruct`, a config fragment check and a module
signature gate. It installs our kernel next to Canonical's, with a simulated and checked apt
transaction. It fences Ubuntu's `nvidia-dkms-620-open` to our kernels with
`/etc/dkms/nvidia.conf`, and it adds a `--remove`, a `check.sh`, and whole-flow tests on a
closed PATH.

The machinery is careful and well tested. I checked several claims against the real tools:
- the DKMS fence, through DKMS 3.2.2's own `safe_source` and `BUILD_EXCLUSIVE_KERNEL` match;
- the GRUB order, through grub 2.14's `grub-sort-version` and 10_linux's pipeline;
- rtx24's real state.

39 of 40 targeted mutants were killed. I found no new critical or major issue. There are two
minor findings and two nits:
- **G-A1 (minor):** `--remove` unbuilds the NVIDIA DKMS module before the purge. If the purge
  then fails, our kernel stays installed as GRUB's default, with no NVIDIA driver, and the error
  doesn't say so.
- **G-A2 (minor, pre-existing):** nothing tests the nvidia-persistenced override path, which
  rtx24 takes.

**Verdict: slice A passes the exit gate.** No new correctness or safety issue blocks it. G-A1 is a
recoverable edge in a failure path, and should be fixed soon, not as a gate blocker.

## Scope and Evidence

- **Review date / description:** 2026-12-18, exit gate, slice A (machinery) of PR #8
  (`bsneed/canonical-rc5-base`), as a fresh, full review of a frozen snapshot.
- **Range:** base `89489ea17dcbdcdc8c02c4aa5f590d0b3a28bc20`, head
  `37795dbaca1a33a82a980ca399058ed250c4d1f7` (`89489ea..37795db`). The PR head on GitHub is the
  same SHA.
- **Source state:** a detached worktree at `37795db`, clean (`git status --porcelain` was empty
  before this report was written). There were no staged, unstaged or untracked inputs.
- **Slice:**
  - `sources`, `config/`, `.github/`;
  - all of `scripts/`;
  - `tests/run.sh`, `tests/lib-flow.sh`, `tests/t-*-flow.sh`, `t-flow-path.sh`, `t-lib.sh`,
    `t-install.sh`, `t-steps.sh`, `t-nvidia.sh`, `t-grub.sh`, `t-grub-order.sh`, `t-build.sh`,
    `t-modsign.sh`, `t-ec-wake.sh` and `t-i2c-hid.sh`;
  - `docs/install.md` and `docs/rehearsal/2026-12-18-canonical-rc5.md`, against the scripts.
- **Contract:** `n1x-loops-scratch/canonical-rc5-pr1/int/review-contract.md` (W1, W3, and the
  acceptance items about tests, CI and the 300-line rule). I judged the current code on C-1.
- **Independence:** I formed the findings below, and ran all the commands and probes, before
  reading `docs/reviews/2026-12-18-canonical-rc5-*.md`. The comparison with those reviews is in
  its own section at the end.

### Commands and results

| Check | Result |
| --- | --- |
| `bash -n` on CI's file list | clean |
| shellcheck 0.9.0 (`int/sc09`), CI's command | exit 0, no output |
| `bash tests/run.sh` in the worktree (no shellcheck on PATH) | 2297 passed, 0 failed, 4 skipped (`.dsc` not downloaded; 3× no shellcheck); rc 0 |
| the same in an isolated copy, with shellcheck 0.9.0 and `/usr/sbin:/sbin` (the host's real `dkms`) on PATH | 2300 passed, 0 failed, 1 skipped; rc 0 |
| CI on `37795db` (`gh pr checks 8`; lint job log) | lint pass, `tests: 2300 passed, 0 failed, 1 skipped`; debs skipped (not a `[build]` push) |
| File lengths in the slice | longest: `tests/t-build.sh` 242, `tests/lib-flow.sh` 230, `docs/rehearsal/...` 240; all under 300 |

### Probes against real tools

- **The DKMS fence.** I extracted DKMS 3.2.2's `safe_source` from the host's `/usr/sbin/dkms`
  (lines 540ff) and ran it on the file `nvidia_dkms_conf_text` writes. The value round-trips
  intact. The match DKMS uses (`[[ $1 =~ $BUILD_EXCLUSIVE_KERNEL ]]`, line 815) gives:
  - built: `7.0.0-2027.28-n1x1` and `7.0.0-2027.28-n1x12`;
  - excluded: `7.0.0-2027-nvidia-bos`, `7.0.0-2028-nvidia-bos` and `7.3.6-n1x10`.

  DKMS reads `/etc/dkms/$module.conf` after the module's `dkms.conf` (lines 628–637). Ubuntu's
  `common.postinst` skips exit status 77 (line 248), and so does autoinstall (line 2869).
- **The GRUB order.** The host has grub2-common 2.14-2ubuntu2.1, and its
  `/usr/lib/grub/grub-sort-version` is the python `apt_pkg` comparison of `"<path> 2-0"`.
  `t-grub-order.sh` runs 10_linux's real pipeline through it; it ran locally and in CI, not
  skipped. The Debian comparison of `.28-n1x1` against `-nvidia-bos` is decided by `.` > `-`,
  so ours sorts above Canonical's at the same ABI. 2027 < 2028, so Canonical's next ABI sorts
  above ours.
- **rtx24, read-only:**
  - running `7.0.0-2027-nvidia-bos`; `GRUB_DEFAULT=0`;
    `/etc/default/grub.d/nvidia-flavour.cfg` has `GRUB_FLAVOUR_ORDER=nvidia`, which the tests
    model;
  - the cmdline has `gpiolib_acpi.ignore_wake=NVDA9221:00@20`;
  - no `/etc/dkms`, no dkms; `nvidia-dkms-620-open` is `un`, with candidate
    620.85.02-0ubuntu0.26.04.1 from the PPA;
  - every `ii` NVIDIA 620 package is at 620.85.02-0ubuntu0.26.04.1, and the prebuilt
    `linux-modules-nvidia-620-open-*` are at 7.0.0-2027.28+1000. `nvidia_userspace_version`
    ignores those (`linux-*`);
  - Canonical's config has `CONFIG_MODULE_SIG=y`, `# CONFIG_MODULE_SIG_FORCE is not set` and
    `LOCK_DOWN_IN_SECURE_BOOT=y`. With Secure Boot off, which install.sh enforces, the unsigned
    (or MOK-signed) DKMS nvidia module loads;
  - the packaged `nvidia-persistenced.service` has the `Before=systemd-backlight@...` line
    (line 5), so install.sh would take the `persistenced_apply` write path there (G-A2).
- **Flows (probes of mine, in an isolated copy, with `tests/lib-flow.sh`'s stand-ins):**
  - **Upgrade:** install n1x1; raise `N1X_REVISION` to 2; install n1x2; then `--remove`. n1x2
    installs next to n1x1, with a DKMS build for n1x2 only, and Canonical's kernel stays.
    `--remove` simulates, then unbuilds and purges both of ours and `nvidia-dkms-620-open`.
    Afterwards dpkg has exactly Canonical's kernel and the user space. This is correct, but no
    test covers it (G-A4).
  - **`--remove` with a failed purge:** reproduces G-A1.

### Mutation testing

The mutants ran in an isolated `git archive` copy under `gate-A/`, one fresh copy per mutant,
each checked to be a real change (no no-op mutants). 40 mutants; 39 killed. The killers were:

| Area | Mutants and the check that killed them |
| --- | --- |
| the DKMS fence | regex unanchored at `^` / at `$`: "dkms conf: one directive" and "not for x…/…-dbg"; conf written after apt instead of before: the refusal-before-apt flow; foreign-file refusal removed; idempotent rewrite removed |
| `apt_sim_check` | remove allowed in install mode; version check removed; refusal ignored in `apt_simulate`: flow and unit tests |
| install flow | rollback on every failure; Secure Boot check gone; SHA256SUMS check gone; same-version rebuild check gone; the update-initramfs step gone; the DKMS record written even when the package was there |
| remove flow | `refuse_legacy` gone; simulation gone; unbuild gone; `rm -rf $STATE` moved before update-grub; the dpkg-status check of the recorded package gone; reboot note |
| `n1x_kernel_pkgs` | regex unanchored |
| `nvidia_for_release` | the `updates/dkms` path check gone |
| `nvidia_dkms_builds` / `_foreign` | kernel filter gone |
| `nvidia_userspace_version` | mismatch check gone |
| build gates | the staging exclusion; module_tail's decompressor status; the unsigned-modules die; the `.dsc` sum comparison; `--forward` in `apply_patch`; the release-config check |
| GRUB | `grub_first_kernel` always succeeds; `grub_report` always "ours" |
| check.sh | fence check reduced to "file exists" |
| P16 helpers | ignore_wake pin match; ownership check of the early-load drop-in |
| **survived** | `systemctl daemon-reload` removed from `persistenced_apply` (G-A2) |

One mutant (M37, Secure Boot "enabled" matched loosely) made `t-remove-flow.sh` abort the whole
suite under `set -e` (an `rm` of a missing record). The suite still failed (rc 1), so the mutant
counts as killed. It shows that a broken install aborts the suite rather than failing only its
own checks; that is acceptable.

### Not done / not applicable

- No real install, boot, `modprobe` or `nvidia-smi`: no root, by the rules. Real-system evidence
  is the rehearsal document's, which ran in a rootless chroot at earlier commits (`6ef3980`,
  `455c573`, `1d81097`). I didn't re-run it.
- I didn't run a real `build.sh` (22 min, and no download); `t-build-flow.sh` covers its flow.
- `scripts/container-build.sh` and `nvidia-dkms.sh` (parked) were read, not run.

## Checklist Results

### 1. Panic & Crash Paths (set -e, pipefail, quoting)

No issues found. I traced every pipeline that could die of SIGPIPE under `pipefail`:
- `deb_has` reads the whole listing;
- `i2c_hid_has_retry` greps to /dev/null, not with `-q`;
- `module_tail` uses `tail -c`, which reads all its input;
- `deb_md5sums`'s `tar -t | grep -qx` sees a few hundred bytes, written in one flush. A false
  negative there would also only take the equivalent computed-md5 path.

`&&` lists in `if` bodies (install.sh:137) don't trip `set -e`. The `|| [[ $? -eq 1 ]] || die`
at install.sh:69 is correct. Quoting is consistent, and the one deliberate word split
(install.sh:148) is annotated.

### 2. Concurrency & Thread Safety

Not applicable as threads. The relevant concurrency is with other package managers. apt itself
holds the dpkg lock during the transaction. The one ordering hazard against a concurrent
failure is G-A1. Writes to /etc go through a temporary file and `mv` (lib-steps.sh:85–89 and
113–115).

### 3. Resource Management

No issues found. `TMP` has an EXIT trap (install.sh:178–179); `deb_md5sums` removes its own
temporary directory, and `build/` is documented as disposable. `run.sh` cleans `$T`. My probes
created no files outside `$T` or the scratch directory.

### 4. Error Handling & System Boundaries

- **G-A1 (Minor), `scripts/install.sh:148–150`.**
  - **Problem:** `--remove` runs `nvidia_dkms_unbuild` for our kernels, then
    `"${APT[@]}" purge`. If the real purge fails after a successful simulation, our kernel stays
    installed. Example triggers:
    - another apt or dpkg holds the lock (`apt-get` doesn't wait for it by default);
    - a maintainer script fails;
    - dpkg is in an interrupted state.

    The kernel stays first in `grub.cfg`, the default with `GRUB_DEFAULT=0`, but DKMS's
    `nvidia.ko` for it is gone. install.sh:110 itself says the N1x has no other display driver.
  - **Evidence:** reproduced with the stand-ins (`gate-A/probe-remove.sh`, since deleted). After
    `flow_install --remove` with `fail-apt-purge`:
    - rc 1;
    - `dkms status` is empty;
    - `linux-image-7.0.0-2027.28-n1x1` is still installed;
    - the only message is "purging … failed (see above); fix that and run --remove again".
  - **Impact:** if the user reboots before re-running, the default boot has no NVIDIA driver.
    Booting Canonical's kernel from GRUB's Advanced options recovers.
  - **Fix (simplest):** on that failure, say so:

    ```bash
    "${APT[@]}" purge "${purge[@]}" || die "purging ${purge[*]} failed (see above). DKMS's NVIDIA build for $(...) is already off, so don't boot that kernel: run --remove again first, or boot Canonical's kernel from GRUB's Advanced options"
    ```

    Alternatively, unbuild only after a successful purge, keeping the `arm64` clean-up. When
    `nvidia-dkms-620-open` is itself in the purge list, its prerm removes every build anyway.
  - **Test:** extend "remove: a failed purge stops it" to assert the message.
- Everything else checked:
  - every `die` names the step and what to do;
  - `apt_simulate` shows apt's own output;
  - `dsc_check` prints both lists;
  - `unsigned_modules` distinguishes "unsigned" from "cannot read or decompress" from
    "no modules".

### 5. Input Validation & Security

No issues found, after checking these:
- downloads are `https` only (`--proto '=https'`) and verified by SHA-256 every time;
- the `.dsc` must list exactly the pinned files;
- `dpkg-source -x` then checks them again;
- Canonical's `reconstruct` runs only from the pinned and verified tree.

**Capabilities and test seams.**
- **The seams:** `lib-install.sh`, `lib-nvidia.sh`, `lib-i2c-hid.sh` and `lib-ec-wake.sh` take
  their paths from the environment (`DPKG_INFO`, `PCI_ROOT`, `SB_EFIVAR`, `NVIDIA_DKMS_CONF`,
  `PERSISTENCED_*`, `EARLY_DRACUT`, `DMI_PRODUCT`, `LEGACY_*`). install.sh runs `main` only when
  executed (install.sh:185). In production, `sudo` (sudo-rs on 26.04) resets the environment, so
  these keep their defaults.
- **The residual exposure:** someone deliberately running `sudo -E` with such variables
  exported. I found no realistic trigger, so this is not a finding.
- **Absolute paths:** no production path calls a tool by absolute path, so the closed PATH
  holds.

### 6. Semantic Correctness

No new issues found. Verified:
- the fence matches only `X.Y.Z-ABI.UPLOAD-n1xN`, the names `kernel_release` produces (it
  rejects `~`/`+`);
- the GRUB order holds for every case the contract names, including rtx24's
  `GRUB_FLAVOUR_ORDER`;
- `apt_sim_check` refuses any removal or version change outside our packages, and any NVIDIA
  620 package at another version;
- `fresh` keeps a working kernel through a failed re-run;
- the DKMS record is written only when install.sh adds the package, and is honoured only when
  dpkg still has it;
- the upgrade path n1x1 → n1x2 is correct (my probe);
- C-1 is addressed: `lib-ec-wake.sh` reports the parameter as the expected state, and its
  absence WARNs that Canonical's kernel, which gets the same command line, wakes within
  seconds.

`docs/install.md` matches the scripts step for step: preflight; simulation; the fence before
the DKMS package; rollback only for a fresh install; the early-load drop before the initramfs
refresh; persistenced; GRUB; and `--remove`'s order, which includes the unbuild before the purge
that G-A1 is about. The rehearsal states honestly what it did not cover.

### 7. Architecture & Design

No issues found. The responsibilities split cleanly:
- `lib-install.sh` reads the system;
- `lib-steps.sh` changes it;
- `lib-nvidia.sh` holds pure NVIDIA policy;
- `grub.sh` reads GRUB.

The policy sits in the right place: DKMS's own `BUILD_EXCLUSIVE_KERNEL`, not a wrapper, and
GRUB left untouched.

### 8. Test Quality

- **G-A2 (Minor, pre-existing), `scripts/lib-steps.sh:101–123`.**
  - **Problem:** `persistenced_apply` and `persistenced_drop` have no test. The flows pin
    `PERSISTENCED_UNIT` to a missing file (`tests/lib-flow.sh:212`, `t-check-flow.sh:236`), so
    they always take the "no cycle" branch. rtx24's packaged unit has the cycle line, so the
    untested write path (override, `chmod`, `mv`, `daemon-reload`) is the one production takes.
    The foreign-override branch and the refresh branch are untested too.
  - **Evidence:** a mutant that drops `systemctl daemon-reload` from the write path survived
    (2297/0).
  - **Context:** unchanged since the base, so pre-existing. The rehearsal did run it once
    ("Wrote …", "Removed …").
  - **Fix:** one flow case with `PERSISTENCED_UNIT` set to `tests/fixtures/nvidia-persistenced-620.service`.
    Assert that the override equals `persistenced_override` and that the log has
    `systemctl daemon-reload`. Then check a re-run (no log entry), a foreign override (kept, with
    a warning) and `--remove` (deleted, reload logged).
- **G-A3 (Nit), `tests/run.sh:119–121, 133` and `tests/lib-flow.sh:8`.**
  - **Problem:** the comments say the `HOST_TRAP` fakes make "any call to one fail the run" and
    that run.sh "traps any that gets through". But the trap directory is appended after the
    host's PATH (run.sh:133). So it catches only tools the host lacks; on a host with
    `apt-get` or `dkms` on PATH, the host tool runs first. And it is never on `flow_path`, so it
    can't see the scripts' calls at all.
  - **Why this is only a nit:** the actual guarantee is `flow_path`. It is closed, and
    `t-flow-path.sh` checks it; my run with `/usr/sbin` on PATH stayed green. So there is no
    exposure today.
  - **Fix:** either say plainly that the trap only catches the suite's own top-level calls of
    tools missing on this host, or put the trap first on the suite's PATH while flow files run.
- **G-A4 (Nit), `tests/t-install-flow.sh`.** No flow covers the upgrade the contract names: a
  new `N1X_REVISION` installed next to the old one, then `--remove` purging both. My probe shows
  it behaves correctly. Add it as a regression test, since it exercises `fresh=1` next to an
  installed kernel and the multi-kernel unbuild.
- **Otherwise strong:**
  - the flows assert full call logs, not just exit codes;
  - refusals assert that nothing changed;
  - the fence is re-read the way DKMS reads it;
  - the GRUB order uses GRUB's own sort;
  - both sides of the invariants are tested: a successful install as well as the refusals.

### 9. Code Organization

No issues found. All files in the slice are under 300 lines. The parked `nvidia-dkms.sh` is
clearly labelled, and its keys are checked only there. The patterns are consistent: a marker
line for owned files, temporary file plus `mv`, `|| return 0` guards.

## Severity Summary

- **Critical:** none.
- **Major:** none.
- **Minor:**
  - G-A1: `scripts/install.sh:148–150`, the NVIDIA build is gone after a failed `--remove`
    purge, without a warning;
  - G-A2 (pre-existing): `scripts/lib-steps.sh:101–123`, the persistenced override path is
    untested.
- **Nit:**
  - G-A3: `tests/run.sh:119–121,133` and `tests/lib-flow.sh:8` overstate the host-tool trap;
  - G-A4: `tests/t-install-flow.sh` has no upgrade (n1x1 → n1x2) flow.

## Comparison with earlier rounds (read after the assessment above)

I read `review-A`, `review-B`, `rereview`, and the two resolution files.

- **A-1 / B-1 / C-1 (ignore_wake advice):** still fixed. The current `lib-ec-wake.sh` and its
  tests (M22 killed) say to keep the parameter.
- **A-2 (orchestration tested only textually):** still fixed. All 15 of round 1's mutant classes
  map onto mutants I ran, and all were killed.
- **A-3 (signature gate passes with no modules):** still fixed. "an empty tree fails" and
  "staging's alone" pass, and M11 and M12 were killed.
- **A-4, A-5, A-6:** still fixed (comments, wrap, line counts).
- **R2-1 (flows could reach the host's dkms):** still fixed. `flow_path` is closed and checked
  by `t-flow-path.sh`, and the suite stayed green with the host's real `dkms` on PATH. The
  resolution's "negative control" (the `HOST_TRAP` fakes) is weaker than described (G-A3). It
  detected the old leak only because `dkms` wasn't on the reviewer's PATH. This is a
  qualification of that evidence, not a regression.
- **R2-2, R2-3:** R2-3 holds (`.ko.zst` is guarded by `command -v zstd`). R2-2 is a doc in the
  other slice.
- **Review-A's pre-existing note on `persistenced_apply` / `persistenced_drop`:** still open.
  It is G-A2 here, now with a surviving mutant and with rtx24 shown to take that path.
- **G-A1:** none of the earlier rounds raised it; round 2's mutants N04/N05 tested only that the
  unbuild happens.

**No earlier finding has regressed.**

## What's Done Well

- The DKMS fence is DKMS's own mechanism, written before the package is installed, refused when
  someone else's file is there, checked by `check.sh`, and tested the way DKMS parses it.
- Every apt transaction is simulated and checked against an allow-list before anything
  changes. The flow tests show "nothing was changed" in the call log for every refusal.
- The GRUB order is tested through GRUB's real `grub-sort-version`, including rtx24's flavour
  setting and `.old` images.
- The module signature gate fails closed: no modules, an unreadable module, or a missing
  decompressor all fail.
- The closed-PATH flow harness is a good piece of test engineering. The stand-ins model rtx24's
  "no dkms until the DKMS package" exactly.
- The rehearsal document distinguishes what ran from what was read in source.
