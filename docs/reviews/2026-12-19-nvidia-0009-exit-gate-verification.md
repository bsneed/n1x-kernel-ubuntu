# Verification of the exit-gate fixes: NVIDIA 0009 on the rc5 base (V1)

## Summary

This checks only the eight exit-gate findings, [EGA-01 to EGA-03](2026-12-19-nvidia-0009-exit-gate-A.md)
and [EGB-01 to EGB-05](2026-12-19-nvidia-0009-exit-gate-B.md). They were raised against `6bee0a6`
and fixed in `d1fc06a`. It is not a fresh review.

**All eight are VERIFIED-FIXED.** For each fix I reverted it, or applied the reviewer's mutant,
in a scratch copy of `d1fc06a` and ran the full suite. Each revert or mutant fails a test that
belongs to that finding. Where it matters, the same mutant against the pre-fix tests passes.

## Scope and evidence

- **Date:** 2026-12-19.
- **Source:** `d1fc06a4d99dd53e8a492db68fd827d30c3cb96b` (the fixes). The findings were raised
  against `6bee0a60814c56e147ca1d7688986d4eef41e6fd`.
- **Range verified:** `git diff 6bee0a6 d1fc06a` (24 files; code and tests outside
  `docs/reviews/`).
- **Uncommitted inputs:** none. The checkout was clean before this report was written.
- **Branch:** `bsneed/rc5-nvidia-usbc-dp` (PR #9; base `bsneed/canonical-rc5-base`). GitHub was not
  consulted.
- **Independence:** I read both findings reports and the diff, and formed the verdicts below,
  before I read `2026-12-19-nvidia-0009-exit-gate-resolutions.md` and `W4-report.md`. I then
  compared their claims with my results. They agree (see the end).
- **Method:**
  - `git archive d1fc06a` went into scratch (`…/V1/src`).
  - Each probe was a fresh copy with one change, refused if it was a no-op. It ran the full
    `tests/run.sh` under `timeout`, and the names of the failing tests were recorded.
  - Every revert used the file's own hunk of `git diff 6bee0a6 d1fc06a`, applied with
    `patch -R`, or the `6bee0a6` copy of the file.
  - Nothing ran against the shared checkout except the suite and the read-only checks.
  - The scratch is deleted.

### Commands and results

| Command | Result |
| --- | --- |
| `TMPDIR=…/V1/tmp PATH=…/W1/bin:$PATH bash tests/run.sh` (shared checkout, at `d1fc06a`) | **2585 passed, 0 failed, 1 skipped** (`dsc`: no `build/dl/…dsc`), exit 0 |
| the same suite in the scratch copy, without shellcheck on PATH (the probes' baseline) | 2580 passed, 0 failed, 6 skipped, exit 0. The 5 extra skips are shellcheck's |
| shellcheck 0.11.0 on `scripts/*.sh tests/*.sh` and the five `nvidia-dkms/` scripts | exit 0, no output |
| `dash -n` on postrm, kernel-postinst, kernel-prerm, postinst, prerm | clean |
| t-steps.sh alone (a copy holding only `tests/t-steps.sh`), at `d1fc06a`, then with `6bee0a6`'s t-steps.sh | 54/0/0, exit 0; with the old file, exit 1, `NVIDIA_DKMS_MARK: unbound variable` |
| `/usr/sbin/dkms` (3.2.2-1ubuntu1, this host), `read_conf` at lines 803-811 | the same `PATCH`/`PATCH_MATCH` loop as `dkms_patches` (`scripts/lib-build.sh:129-137`) |
| line counts | rebase.md 296, install.md 187, rehearsal 300, postrm 45, install.sh 217 |

### The probes: 20 mutants on `d1fc06a`, full suite each

"Killed by" lists every failing assertion.

| Probe | Change | Result |
| --- | --- | --- |
| A1 | revert `nvidia_patch_status` (lib-nvidia.sh hunk) | killed (3): `check: … our package never installed: 0009's line says to rebuild it…`; `0009: ours not installed, this checkout's for another user space: needs a rebuild`; `0009: ... or an older one` |
| A1b | revert only check.sh (no 8th argument) | killed (18): every check-flow 0009 case. An unset BUILDS mis-routes "not installed" |
| A2 | `6bee0a6`'s postrm | killed (8): the six new postrm cases, plus `postrm's no-driver warning is kernel-postinst's` and `... which both have` |
| A2b | postrm silent when Ubuntu's source is absent | killed (3): `Ubuntu's DKMS module not there…`, `... and a kernel without headers…`, `no user space…` |
| A2c | postrm loops over `*/build` again, not `*/kernel` | killed (4), including `headers left of a removed kernel (no kernel/): not a kernel` |
| A2d | postrm silent for a kernel without headers | killed (2): both no-headers cases |
| A3 | revert the install.sh hunk | killed (2): `fresh, the hook installs Ubuntu's, not ours: says it took the kernel off…`; `fresh, the hook leaves another build of ours: names it, not as Ubuntu's` |
| A3b | always die with "no other display driver" | killed (the same 2) |
| B1b | revert nvidia-dkms.sh (the dma patch by name again) | killed (2, t-build-flow): `the test build applies each patch dkms.conf lists…`; `a PATCH[] that nvidia-dkms/patches doesn't have stops it, before make` |
| G01 | Ubuntu's fixture gains `PATCH[2]` with `PATCH_MATCH[2]="^(7\.0\.0)"` | killed: `dkms.conf: make line, modules, destination, and the patches for our kernel … are Ubuntu's` (t-nvidia-pkg), and t-build's `dkms patches: … its 7.0 build fix only` |
| G01-old | G01, with `6bee0a6`'s t-nvidia-pkg.sh | the old dkconf comparison **passes**. That is the original gap. Only the new t-build unit test, plus an unrelated old-test/new-postrm mismatch, fail |
| G02 | the fixture gains an all-kernel `PATCH[2]` | killed (3), including the dkconf comparison |
| F06 | the fence's `[ih][iUFWt]?*)` becomes `[ih]??*)` (lib-nvidia.sh:113) | killed (2): `fence: … 'iH 620.85.02-0ubuntu1', ours active: ours skips, Ubuntu's builds`, and the same for `'in …'` |
| F06-old | F06, with `6bee0a6`'s t-nvidia-conf.sh | **survives**: exit 0, 2559/0/6. That is the original gap |
| H09 | kernel-postinst:16's pattern loses its `$` | killed: `hook: nor a 7.3 n1x kernel, nor a debug flavour` (behavioural), and t-nvidia.sh's textual grep |
| H09-old | H09, with `6bee0a6`'s t-nvidia-hook.sh | the old debug-flavour case **passes**. It is caught only by the textual grep (and by the old 77/77 assertion, which the EGB-04 fix makes fail anyway) |
| R04 | kernel-prerm:11's pattern loses its `$` | killed: `rmhook: Canonical's kernel, a 7.3 n1x kernel, a debug flavour: nothing`, `rmhook: a kernel without builds: nothing`, and the textual grep |
| R04-old | R04, with `6bee0a6`'s t-nvidia-hook.sh | the old rmhook case **passes**. Same as H09-old |
| B4 | revert the kernel-postinst hunk | killed (1): `hook: ... which skips too: success, and warns that the kernel has no driver…` |
| B4b | the 77/77 branch silenced (`:`) | killed (the same 1) |

## Verdicts

### EGA-01: VERIFIED-FIXED

- **Code:**
  - `scripts/lib-nvidia.sh:196-199`: when ours is not installed and `$builds != $us`, it prints
    "is not installed, and this checkout builds it for X, not for the NVIDIA user space Y, …
    Rebuild it: docs/rebase.md";
  - `scripts/check.sh:99` passes `"$NVIDIA_VERSION"`. `load_sources` runs at `:28` under `set -u`.
    A1b shows that the argument is required.
- **Tests that fail without the fix:** A1 kills three new cases, the unit cases for a newer and
  an older user space, and the check-flow case for the reviewer's reproduced state. The
  matching-user-space case still says to run install.sh (`t-nvidia.sh`, "this checkout's for the
  user space").
- **Docs:** rebase.md:240-243 quotes the new line.

### EGA-02: VERIFIED-FIXED

- **The loop:** `nvidia-dkms/postrm` finds n1x kernels by `/lib/modules/K/kernel`, which our image
  ships (`scripts/build.sh:123` stages `linux-image-$RELEASE/lib/modules`). It no longer uses the
  headers' `build/`, so a kernel without headers is no longer skipped silently.
- **The warnings:** it warns through `nodriver`, the hook's text, for each kernel it leaves
  without a driver:
  - no headers;
  - no Ubuntu source, or no user space;
  - a failed hand-back.
- **Exit status:** it still exits 0. `dkms install … || r=$?` is safe under `set -e`.
- **Tests:** A2, A2b, A2c and A2d each fail tests in `t-nvidia-pkg.sh`. A test pins
  `nodriver()` byte-equal across postrm and kernel-postinst (it fails under A2).
- **Real dpkg/dkms:** I did not re-run the fixer's chroot probes (c1-c3). They are recorded in
  `W4-report.md`; I treat them as the fixer's claims.

### EGA-03: VERIFIED-FIXED

- **Code:** `scripts/install.sh:130-140` reads `nvidia_installed_version "$RELEASE"` before
  `install_rollback`, which unbuilds. When another build exists, install.sh dies saying it "took
  K off again rather than leave it on DKMS's nvidia/X, which is not the driver this install is
  for". It adds "(Ubuntu's, without patches/nvidia/0009)" unless X is `*-n1x*`. "No other display
  driver" is kept for the case with no build.
- **Header and docs:** the header (`:26-30`) and install.md:68-70 now say that a new kernel goes
  even when it has Ubuntu's.
- **Tests:** A3 and A3b kill both new t-install-flow cases. The existing "no other display
  driver" case is now matched whole (`grep -cxF`).

### EGB-01: VERIFIED-FIXED (both parts)

- **(1) The test build:** `scripts/nvidia-dkms.sh:79-87` applies `dkms_patches "$TREE/dkms.conf"
  RELEASE`, with RELEASE taken from the headers' `include/config/kernel.release`.
  - It dies on a listed patch with no file, or on one that doesn't apply.
  - `dkms_patches` is DKMS 3.2.2's `read_conf` loop. I compared it with this host's
    `/usr/sbin/dkms:803-811`.
  - B1b kills both new t-build-flow cases.
- **(2) The check:** `dkconf` now lists every patch DKMS applies for our kernel, by normalised name.
  - G01 and G02 are killed by the dkconf comparison.
  - G01 against the old t-nvidia-pkg.sh leaves the comparison green, which is the gap the finding
    named.
- **The docs:** rebase.md step 3 (`:272-280`) now names the `PATCH[n]`/`PATCH_MATCH[n]` pair, the
  file name and the `kernel-open/` paths. The name rule (`ubuntu-` plus Ubuntu's name without
  `buildfix_kernel_`, `_` as `-`) reproduces the existing `ubuntu-7.0-dma-buf-invalidate-mappings.patch`.

### EGB-02: VERIFIED-FIXED

`tests/t-nvidia-conf.sh` defines `US_BUILDS` and `US_SKIPS` once. It runs the fence over both
lists, plus two dpkg-query failures, with ours active, and asserts `build skip` or `skip build`.
- F06 is killed by the `iH` and `in` cases.
- F06 against `6bee0a6`'s t-nvidia-conf.sh survives the whole suite (exit 0).

### EGB-03: VERIFIED-FIXED

The hook's debug-flavour and 7.3 cases now have headers (`pk_setup "$N1" 7.3.6-n1x10 "$N1-dbg"`).
The rmhook case gives both kernels a build. So:
- H09 and R04 are now killed by behavioural t-nvidia-hook assertions;
- with `6bee0a6`'s t-nvidia-hook.sh, those same cases passed under H09 and R04.

### EGB-04: VERIFIED-FIXED

- **Code:** `nvidia-dkms/kernel-postinst:79-86` handles a 77 from Ubuntu's install.
  - `rc != 77`: it keeps the "older install.sh" `nodriver`.
  - Both 77: it now warns through `nodriver`, naming `BUILD_EXCLUSIVE_*` in Ubuntu's dkms.conf
    or `/etc/dkms/nvidia.conf`.
- **Test:** the test was renamed. It asserts the whole new warning, one warning in all, and no
  "older install.sh". B4 and B4b kill it.

### EGB-05: VERIFIED-FIXED

`tests/t-steps.sh:7-10` sources `lib-nvidia.sh` and `lib-install.sh` before `lib-steps.sh`. Alone,
it gives 54/0/0, exit 0. With the `6bee0a6` file it exits 1 (`NVIDIA_DKMS_MARK: unbound
variable`).

## Comparison with the fixer's claims (read after the verdicts above)

`exit-gate-resolutions.md` and `W4-report.md` agree with what I reproduced:
- the suite count, 2585/0/1;
- G01, G02, F06, H09 and R04 killed on the final tree and surviving the pre-fix tests;
- EGB-05's failure alone before the fix.

I did not re-run their "new tests on 9461f60's scripts: 20 failures" figure. My reverts show the
same thing per finding. Their real-dpkg chroot probes (c1-c3) were not repeated (see above).

## Observed outside scope

No serious issue. One note, already disclosed by the fixer (W4-report, "An untested ordering"),
recorded here only so that it isn't lost:

- **What can happen:** the new postrm warns for every n1x kernel that still has
  `/lib/modules/K/kernel` and no installed build. If, in one `--remove` purge, dpkg removed ours
  before the n1x image, or Ubuntu's `nvidia-dkms-620-open` before ours, it would print a
  "no NVIDIA driver for K" warning for a kernel that is about to be purged.
- **Impact:** it is a misleading message only; nothing is left broken.
- **Evidence:** three real removal runs (W1 rr, EGA's remove probe, W4 c3) removed the image
  first. I did not reproduce or test this ordering.

## Scratch

`/home/bsneed/work/n1x-scratch/rc5-nvidia-usbc-dp/V1/` (the copies, the probes, the logs and tmp)
is deleted. This report is the only artefact.

**Result: EGA-01, EGA-02, EGA-03 and EGB-01 to EGB-05 are all VERIFIED-FIXED at `d1fc06a`. The
suite passes 2585/0/1.**
