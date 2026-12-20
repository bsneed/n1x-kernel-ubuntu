# Exit-gate review: NVIDIA 0009 on the rc5 base, slice A (packaging and scripts)

## Summary

This change builds our own NVIDIA DKMS package, `n1x-nvidia-dkms-620-open` 620.85.02-n1x1. It is
NVIDIA's SHA-256-pinned source tarball with `patches/nvidia/0009`, and it builds only for n1x
kernels, only under `arm64`, and only while Ubuntu's 620 user space is at 620.85.02. A kernel hook
(`/usr/share/kernel/postinst.d/dkms-n1x-nvidia`) builds ours for each n1x kernel. When ours does not
build, the hook gives the kernel Ubuntu's `nvidia-dkms-620-open`. A removal hook cleans up when an
n1x kernel goes. `/etc/dkms/nvidia.conf` keeps Ubuntu's module off Canonical's kernels, and off an
n1x kernel whose active build is ours for the installed user space. install.sh, `--remove` and
check.sh know about the package.

I ran every flow the brief names against real dkms 3.2.2 and dpkg, in rootless copies of rtx24's
post-PR #8 state:
- install over PR #8's state;
- a one-run user-space bump to a fake 620.85.03;
- a stock reinstall, standing in for a revision-only bump;
- a rebuild of ours for the new version;
- a failed and an aborted upgrade of ours;
- purging only ours;
- `--remove`;
- purging the n1x kernel;
- a new kernel's hook chain, before and after the bump.

In every case our kernel ended with a matching driver where one was obtainable, Canonical's
modules were byte-identical, and nothing was held or removed. Seven targeted mutants of slice-A
code were all killed by the suite.

**Findings:** two minor, one nit; none critical or major.
- **EGA-01 (minor):** if Ubuntu moved the user space before install.sh first ran, check.sh says
  "not installed (sudo bash scripts/install.sh)" instead of "needs a rebuild". Running install.sh
  then changes nothing.
- **EGA-02 (minor):** purging ours when no Ubuntu DKMS source is present at the user space's version
  leaves the n1x kernel with no NVIDIA driver, and says nothing.
- **EGA-03 (nit):** a fresh install whose patched build fails is rolled back with "the N1x has no
  other display driver", although the hook had just installed Ubuntu's.

**Verdict: slice A passes the exit gate.** No critical or major issue. EGA-01 and EGA-02 are new
minor correctness and safety gaps in diagnostics and edge paths, not in the driver that a
realistic flow leaves on our kernel. Fix them soon; they don't block the gate.

## Scope and Evidence

- **Review date and description:** 2026-12-19, exit gate round 3 of run rc5-nvidia-usbc-dp-1,
  slice A (packaging and scripts), as a fresh, full review.
- **Range:** base `9cfb2ab03879949e1f742ad8ac22bff2cae32ee2` (`bsneed/canonical-rc5-base`, PR #8),
  head `6bee0a60814c56e147ca1d7688986d4eef41e6fd` (`9cfb2ab..6bee0a6`, five commits).
- **Source state:** the shared checkout at `6bee0a6`, clean except for the untracked
  `docs/reviews/2026-12-19-nvidia-0009-exit-gate-B.md` (slice B's report, not an input). I did all
  execution in a `git clone --no-checkout` of the checkout, checked out at `6bee0a6`, in scratch.
- **Slice:**
  - `nvidia-dkms/` (control, dkms.conf, postinst, prerm, postrm, kernel-postinst, kernel-prerm,
    patches/);
  - every changed file in `scripts/` (build.sh, check.sh, install.sh, lib.sh, lib-build.sh,
    lib-install.sh, lib-nvidia.sh, lib-steps.sh, nvidia-dkms.sh);
  - `sources` and `.github/workflows/build.yml`;
  - `patches/nvidia/0009` and `later/`.

  I read tests, docs and the rehearsal only where they bear on this slice.
- **Contract:** Brandon's brief as given (N1 to N5, B1 to B3, the 300-line rule, no AI
  attribution). Vendored NVIDIA source and 0009's design were checked only for being taken
  correctly.
- **Memory recalled:**
  - the PR's scope (never pin or hold the user space; fall back to stock; 0003-0008 and 0010 not
    applied);
  - 0009's purpose;
  - DKMS initramfs behaviour;
  - PR #8's state;
  - install.sh's step ordering.

  I checked each against the tree. No prior review conclusion came from memory.
- **Independence:** I recorded EGA-01 to EGA-03 in `EGA/out/initial-findings.md` (2026-12-19,
  before 17:56) and only then opened the earlier reports. I read them from 17:56 on. I did not
  read slice B's exit-gate report.

### Commands and results

| Check | Result |
| --- | --- |
| `nvidia-dkms.sh --test-kernel` (rc5 out/ headers), `SOURCE_DATE_EPOCH` of `6bee0a6` | exit 0, 61 s, `applied 0009-…`, five modules, vermagic `7.0.0-2027.28-n1x1 SMP preempt mod_unload modversions aarch64` (B1) |
| second build, no test kernel | same SHA-256 `dc70e51a4393…` (reproducible) |
| deb fields | Depends `dkms, g++`; no Provides, Conflicts, Breaks, Replaces or Pre-Depends |
| `bash tests/run.sh` (TMPDIR in scratch, no shellcheck on PATH) | 2537 passed, 0 failed, 6 skipped, exit 0 |
| the same, with W1's shellcheck 0.11.0 on PATH | 2542 passed, 0 failed, 1 skipped (`.dsc` not downloaded), exit 0 |
| shellcheck 0.11.0, CI's list | exit 0 |
| `bash -n` (scripts, tests); `dash -n` on the five package scripts | clean |
| shellcheck on the rendered `/etc/dkms/nvidia.conf` and our rendered `dkms.conf` | clean; dkms.conf has two SC2004 style notes (`[$i]`), DKMS-conventional |
| file lengths (scripts, nvidia-dkms, tests) | all under 300 |
| tarball SHA-256 against NVIDIA's published `.sha256sum` (one public GET) | equal, `536c6c2d…` |
| 0009 against 620.85.02 at fuzz 0 | applies, no offset; its diff body is byte-identical to `9cfb2ab`'s, only the note was added |
| `later/` each alone, and 0004-0007 in order | 0003, 0004, 0005, 0006 and 0010 apply; 0007 fails alone and applies after 0005 or 0004-0006; 0008 fails, and its fix is in `nvkms-kapi-sync.c:473-475` |
| 0010's premise | `g_gpu_nvoc.c`: `gpuIsPowerManagementUnsupported` is true for GH100, GB100, GB102, GB110, GB112 and GR100 only |
| `nvidia-dkms/patches` against Ubuntu's 620.85.02 `buildfix_kernel_7.0-dma_buf_invalidate_mappings.patch` | same hunks; only the `index` lines and line numbers differ (regenerated for the tarball) |

### Chroot probes (dkms 3.2.2, debianutils run-parts 5.23.2, each on its own copy)

The base was `W1/chroot/rtx0`, copied with `unshare … cp -a`, and the runner was my own
`EGA/bin/enter.sh`. It binds my clone read-only at `/repo` and `EGA/share` at `/scratch`, not the
shared checkout. The debs were mine from `6bee0a6`, plus rc5's kernel debs. Variants were repacked
from my deb: `n1x2` with a failing `MAKE`, `n1x2` with a failing preinst, and `620.85.03-n1x1`.

| Probe | Result |
| --- | --- |
| install over rtx0 | 79 s, exit 0. "nvidia/620.85.02 (arm64) steps aside"; ours active (`kernel-…-arm64 -> 620.85.02-n1x1`), nvidia-drm srcversion `CED9B3E9…` |
| one-run bump to 620.85.03 (`full-upgrade`) | 17 upgraded, 1 new, 0 removed, `showhold` empty, exit 0. Ubuntu's 620.85.03 built and installed on our kernel, ours `built`. check.sh: `WARN patches/nvidia/0009 is not applied: … Rebuild it: docs/rebase.md` |
| ours rebuilt (620.85.03-n1x1) after the bump | "nvidia/620.85.03 (aarch64) steps aside"; ours active; check.sh `OK NVIDIA 620.85.03 with patches/nvidia/0009` |
| stock reinstall after that (as a revision-only bump) | stock excluded on both kernels (BUILD_EXCLUSIVE); ours stays active |
| new kernel's hook chain (builds taken off, then `run-parts` of both dirs) | order `dkms`, `dkms-n1x-nvidia`, `initramfs-tools`, …; autoinstall (aarch64) skips ours; the hook installs ours (arm64). After the bump: autoinstall installs 620.85.03 (aarch64); the hook exits quietly (77) |
| Ubuntu's 620.85.02 under both aarch64 and arm64, then install.sh | both step aside; no `original_module` left; purging ours restores Ubuntu's cleanly |
| failed upgrade n1x1→n1x2 (build fails) | the hook falls back to Ubuntu's; ours `ii`, `dpkg --audit` and `apt-get check` exit 0; install.sh dies naming Ubuntu's driver; check.sh FAILs 0009 |
| aborted upgrade (n1x2 preinst fails) | apt exits 100; the old postinst (`abort-upgrade`) re-adds and rebuilds n1x1 (active) |
| `apt-get purge` of ours | prerm removes ours; postrm "handing … back to nvidia/620.85.02", installed |
| `apt-get purge` of the n1x image and headers | "dkms-n1x-nvidia: removing nvidia/620.85.02-n1x1 (arm64)"; no `/lib/modules/K`, no DKMS entry for K |
| `install.sh --remove` | exit 0; DKMS empty; `/etc/dkms/nvidia.conf`, the override and the state are gone; stock purged (it was installed by install.sh) |
| Canonical's `/lib/modules/7.0.0-2027-nvidia-bos` (files and links hashed) | identical to rtx0 in every probe that doesn't upgrade Canonical's packages (install, purge, remove, kernel purge, failed and aborted upgrade, hook, double-build) |

### Mutants (each on a copy, `tests/run.sh`, shellcheck on PATH): 7 of 7 killed

| ID | Mutation | Killed by |
| --- | --- | --- |
| M1 | fence: drop the user-space condition (`lib-nvidia.sh:124`) | 4 `fence:` tests |
| M2 | dkms.conf: a held (`hi`) user space no longer counts (`:41`) | `ours: builds with … 'hi …'` |
| M3 | postinst: no `abort-upgrade` (`:9`) | 2 (pkg, upgrade aborted) |
| M4 | hook: a failed step-aside reads as success (`:42`) | 2 `hook:` tests |
| M5 | check: ours not active becomes WARN (`lib-nvidia.sh:200`) | 8 check tests |
| M6 | postrm: a `built` build counts as installed (`:18`) | `postrm: hands … back` |
| M7 | kernel-prerm: the n1x pattern never matches (`:11`) | 4 `rmhook:` tests |

### Not applicable or not done

- **CI:** CI on GitHub was not consulted. The gate ran locally on the reviewed SHA.
- **B3 on rtx24 and boot-level behaviour:** rtx24 wasn't reachable. There was no real GPU,
  initramfs boot, Secure Boot or nvidia-smi; check.sh ran on a simulated boot (`fakeboot.sh`).
- **The 620.85.03 bump:** the repository is W1's stand-in (620.85.02 contents re-versioned). The
  rebuild of ours for 620.85.03 is a repack of 620.85.02 source, so its "module 620.85.02, want
  620.85.03" FAIL is an artefact of the stand-in.
- **The revision-only bump:** simulated by a reinstall of stock. That runs the same prerm
  `upgrade` and postinst sequence; the fence reads only the upstream version (both mutants M1 and
  M2 confirm the tests pin that).
- **Upgrade of ours combined with a bump in one apt run:** not reachable. Ours is a local deb that
  only install.sh installs, and install.sh requires a consistent user space first.

## Checklist Results

### 1. Panic & Crash Paths
No issues found. The scope was `set -e` in the five package scripts (every fallible command is
guarded, in an `if`, or has `|| …`; the hook and kernel-prerm always exit 0), `set -euo pipefail`
in install.sh and nvidia-dkms.sh, and quoting of release and version strings. I reproduced the
hook and the postinst exiting 0 on a failed build, and apt staying healthy.

### 2. Concurrency & Thread Safety
No issues found. Scope: dpkg-query inside dkms.conf and nvidia.conf while dpkg runs. It reads the
status and journal without a lock; the bump probe shows the right versions mid-run. DKMS's
`last_mvka` cache reads the conf once per module, version, kernel and arch in a process. Nothing
runs concurrently with apt.

### 3. Resource Management
No issues found. Kernel purge, `--remove`, and purging ours leave no DKMS entry or module files for
removed kernels (A-02's leak is gone). nvidia-dkms.sh removes its work tree and test build. My
probe's `rm -rf` of the chroot copies confirmed nothing outside scratch was written.

### 4. Error Handling & System Boundaries
**EGA-02** (minor). Otherwise clean:
- every hook warning names the failure, `make.log`, the retry command and the driver kept;
- install.sh's non-fresh failure notes match the state left (checked for "keeps Ubuntu's");
- the abort and failed-upgrade paths;
- `dpkg-query` failure in both confs: Ubuntu's may build (fence) and ours excludes itself.

### 5. Input Validation & Security
No issues found.
- The tarball is SHA-256-pinned and equals NVIDIA's published sum, and build.sh checks it before
  use.
- The kernel release patterns are anchored and identical in dkms.conf, kernel-postinst,
  kernel-prerm and postrm, and they match only `X.Y.Z-A.B-n1xN`. Canonical's `7.0.0-2027-nvidia-bos`
  doesn't match.
- New capabilities: one download (NVIDIA's, pinned), DKMS builds as root through hooks, and writes
  under `/usr/src`, `/var/lib/dkms`, `/lib/modules/<n1x>` and `/etc/dkms`. All are justified by N2.
- No new dependencies besides `dkms` and `g++`.

### 6. Semantic Correctness
**EGA-01** (minor) and **EGA-03** (nit). N3 verified:
- **No pins or holds:** `showhold` is empty, the bump removes nothing, and the control file has no
  relations to NVIDIA packages.
- **Fallback:** a bump gives our kernel Ubuntu's driver at the new version.
- **check.sh:** WARNs "not applied … Rebuild it", except in EGA-01's state.
- **N2:** Canonical's prebuilt modules are untouched.
- **N4:** the `later/` claims of `patches/nvidia/README.md` are verified above.
- **N1:** authorship kept, with a "Checked against 620.85.02: unchanged" note, and the diff is
  unchanged.

### 7. Architecture & Design
No issues found. The split is sound:
- DKMS's own hooks build under `uname -m`;
- ours and Ubuntu's postinst build under `arm64`;
- the hook arbitrates per kernel.

The step-aside before install avoids DKMS's original-module archiving, which I probed with a
double build. Policy stays where DKMS reads it (dkms.conf, `/etc/dkms/nvidia.conf`), and
install.sh only checks results.

### 8. Test Quality
EGA-01's state has no test: `tests/t-nvidia.sh:138` covers "not installed" only with a matching
user space. Otherwise the mutants above show the slice-A logic is pinned by the suite. Slice B
covers the rest.

### 9. Code Organization
No issues found. Files are under 300 lines. The n1x release regex is repeated in four package
scripts, by necessity: they run without the repo, and each comment points to
`NVIDIA_DKMS_KERNELS`.

## Findings

### EGA-01 (minor): check.sh points to install.sh, not to a rebuild, when ours was never installed and the user space is another version

- **Location:**
  - `scripts/lib-nvidia.sh:195-196`: `nvidia_patch_status` tests `[[ -z $ours ]]` before
    comparing versions;
  - `scripts/check.sh:96-100`.
- **Requirement:** N3: "check.sh must say plainly that 0009 is not applied and needs a rebuild."
- **Scenario:**
  1. Ubuntu moves the 620 user space (to 620.85.03) before install.sh runs on a machine: rtx24
     before this lands, or after `--remove` and a later reinstall.
  2. install.sh warns "Rebuild it", installs only Ubuntu's DKMS, and does not install ours.
  3. check.sh then says `WARN patches/nvidia/0009 is not applied: n1x-nvidia-dkms-620-open is not
     installed (sudo bash scripts/install.sh)`.
  4. Following that advice changes nothing, and the needed rebuild goes unmentioned.
- **Impact:** guidance only. The kernel has a matching (unpatched) driver.
- **Evidence (reproduced):** `EGA/out/nb-2-install.log` and `nb-3-check.txt`, on rtx0 plus the
  fake bump, then install.sh:

  ```
  WARNING: patches/nvidia/0009 is not applied: the NVIDIA user space is 620.85.03 and … is for 620.85.02 … Rebuild it: docs/rebase.md. …
  WARN patches/nvidia/0009 is not applied: n1x-nvidia-dkms-620-open is not installed (sudo bash scripts/install.sh)
  ```

- **Fix:** check.sh has `NVIDIA_VERSION` from `load_sources`. Pass it to `nvidia_patch_status`.
  When ours is empty and `NVIDIA_VERSION` is not the user space's version, print
  `nvidia_unpatched_note`'s rebuild text, with "is not installed" added. Then add a `t-nvidia.sh`
  case for that state.
- **New correctness/safety issue:** yes, minor (correctness of a diagnostic, in new code).

### EGA-02 (minor): purging ours can leave an n1x kernel with no NVIDIA driver, silently

- **Location:** `nvidia-dkms/postrm:12`
  (`[ -d "/var/lib/dkms/nvidia/$us/source" ] || exit 0`) and `:14`
  (`[ -e "$b/include" ] || continue`).
- **Requirement:** the brief's focus on anything that leaves our kernel without a driver, and the
  convention the hook sets (R2-01's `nodriver`: say it boots without a display driver, and how out).
- **Scenario:**
  1. Ours is active on our kernel, and Ubuntu's `nvidia-dkms-620-open` is not installed: the user
     removed it, which apt allows because nothing depends on it.
  2. The user purges ours. The prerm takes our build off the kernel.
  3. The postrm finds no Ubuntu source at the user space's version and exits 0 with no message.
- **The same happens** for an n1x kernel without headers.
- **Impact:** GRUB's default kernel then boots with no display driver, and nothing says so.
  check.sh FAILs only after that boot.
- **Evidence (reproduced):** `EGA/out/nostock-1.log`:

  ```
  Removing n1x-nvidia-dkms-620-open (620.85.02-n1x1) ...
  Purging configuration files for n1x-nvidia-dkms-620-open (620.85.02-n1x1) ...
  purge exit 0
  modinfo: modinfo: ERROR: Module nvidia not found.
  ```

- **Fix:** in the postrm, for each n1x kernel with no installed nvidia build, print the hook's
  `nodriver` text instead of exiting or continuing silently:
  - no Ubuntu source: `sudo apt install nvidia-dkms-620-open`;
  - no headers: install `linux-headers-K`.

  It must still exit 0. Test both in `t-nvidia-pkg.sh`.
- **New correctness/safety issue:** yes, minor (a safety diagnostic missing in new code). The
  driver is not obtainable without a package install, so no flow here loses a driver it could
  have had.

### EGA-03 (nit): a fresh install's rollback says the N1x has no other display driver while it has Ubuntu's

- **Location:** `scripts/install.sh:131-132`, and the header at `:26-28` ("If our kernel ends up
  without the NVIDIA driver, it is taken off again").
- **Scenario:**
  1. A first install of a release, with ours selected.
  2. Ours fails to build, and the hook installs or keeps Ubuntu's.
  3. `nvidia_for_release` (ours) fails, so install.sh rolls the kernel back. That is reasonable:
     the install asked for 0009. But it dies with "…did not build for 7.0.0-2027.28-n1x1 …, and the
     N1x has no other display driver".
- **Impact:** the message is false at that point, and the header suggests a kernel that has a
  driver stays.
- **Evidence (reproduced):** `EGA/out/fresh-bad-1.log`. The hook printed "keeps nvidia/620.85.02",
  then install.sh printed "taking … off again" and the message above.
- **Fix:** word the die for the ours case as "ours (0009) did not build for RELEASE; install.sh
  takes it off again rather than leave it on Ubuntu's driver". Make the header say a fresh kernel
  is taken off when its target driver does not build.
- **New correctness/safety issue:** no.

## Severity Summary

| Severity | Findings |
| --- | --- |
| Critical | none |
| Major | none |
| Minor | EGA-01 (`scripts/lib-nvidia.sh:195-196`, `scripts/check.sh:96-100`); EGA-02 (`nvidia-dkms/postrm:12`, `:14`) |
| Nit | EGA-03 (`scripts/install.sh:131-132`, `:26-28`) |

## Earlier findings (read from 17:56, after the findings above)

I read `review-A`, `initial-resolutions`, `rereview` and `rereview-resolutions`, and `review-B`
only for findings IDs. None of EGA-01 to EGA-03 was raised before. Every earlier slice-A finding
is still resolved at `6bee0a6`:

| ID | Status at `6bee0a6` | Evidence |
| --- | --- | --- |
| A-01 (major) failed upgrade leaves no driver, stock fenced | Fixed | bb probe: fallback to Ubuntu's, ours `ii`, `dpkg --audit` 0; abort-upgrade probe rebuilds n1x1; fence now by active link (M1 killed); `postinst:9` handles the abort-* states (M3 killed) |
| A-02 (minor) kernel purge leaves our build | Fixed | kpurge probe: "removing nvidia/620.85.02-n1x1 (arm64)", nothing left; M7 killed |
| C-01 (question) headers in a separate run | Resolution holds | the headers deb has no maintainer scripts; the hook prints the "install linux-headers-K, then run …" line (`kernel-postinst:19-22`) |
| R2-01 (minor) no "boots without a display driver" warning | Fixed | `nodriver` at `kernel-postinst:60-63`, used on all three no-driver paths (`:71`, `:79`, `:80`) |
| R2-02 (nit) refused step-aside reported as a build failure | Fixed | `kernel-postinst:38-51`, its own warning, `aside` suppresses `make.log`; M4 killed |

B-01 to B-09, R2-03 and R2-04 are slice B's (docs and tests). I didn't re-check them; slice B does.

## Verified clean

- B1: builds against our kernel's headers, reproducibly. No AI attribution in the reviewed
  commits' files.
- Install over PR #8's state, the one-run bump, the stock reinstall, the rebuild for 620.85.03, the
  failed and aborted upgrade of ours, purging ours, purging the kernel and `--remove`, in real
  dpkg and dkms. In each, our kernel ends with the expected driver.
- Canonical's modules were unchanged in each probe. Nothing was held, pinned or removed by the
  bump.
- The dkms.conf and nvidia.conf logic:
  - `$kernelver`, `$module_version` and `$dkms_tree` as DKMS sets them in `read_conf` and
    `safe_source`;
  - the `kernel-K-arm64` link;
  - `db:Status-Abbrev` states (M2);
  - DKMS's `VER` ordering: `620.85.02-n1x1` sorts above `620.85.02`, so autoinstall tries only ours
    and skips it under aarch64.
- The arm64 and aarch64 slots: autoinstall (aarch64) never builds ours; a stock aarch64 build is
  stepped aside; dkms's `check_version_sanity` keeps a same-version double install from archiving
  files.
- check.sh's verdicts: OK (ours active), WARN (bumped), FAIL (ours not active), WARN (not
  installed), and EGA-01's state.

## Could not verify

- A boot on rtx24 or any N1x: real nvidia_drm srcversion, the USB-C connector names, and the WARN
  gone.
- A real Ubuntu 620 bump; I used W1's re-versioned stand-in.
- A real Ubuntu-revision-only bump; I used a reinstall stand-in.
- GitHub CI state at `6bee0a6`.

## Evidence kept (text only; chroot copies, debs, extracted trees and the clone deleted)

All of it is under `/home/bsneed/work/n1x-scratch/rc5-nvidia-usbc-dp/EGA/`.

- **Scripts in `bin/`:**
  - `enter.sh`: the runner, binding the clone read-only;
  - `mkdeb.sh`, `mkrev.sh`, `mk303.sh`: building and repacking the debs;
  - `khash.sh`: the hash of Canonical's modules;
  - `sc.sh`: shellcheck and the `-n` checks;
  - `mutants.sh`.
- **Probe scripts in `share/`:** `state.sh`, `inst.sh`, `bump.sh`, `purge.sh`, `kpurge.sh`,
  `dbl.sh`, `hook.sh`, `reinst.sh`, `nostock.sh`, `fresh-bad.sh`, and W1's `env.sh` and
  `fakeboot.sh`.
- **Logs in `out/`:**
  - the build: `build-deb.log`;
  - the test suite: `tests-run.log`, `tests-run-sc.log`;
  - install over rtx0: `a-*`;
  - the bump: `bump-1…5`;
  - the hook chain: `hook-1.log`, `hook-bump-1.log`;
  - the double build: `dbl-1.log`;
  - the failed upgrade: `bb-*`;
  - the aborted upgrade: `rev-badpreinst*`;
  - purging ours: `purge-1.log`;
  - purging the kernel: `kpurge-1.log`;
  - `--remove`: `remove-*`;
  - EGA-01: `nb-*`;
  - EGA-02: `nostock-1.log`;
  - EGA-03: `fresh-bad-1.log`;
  - the mutants: `mutants.txt`, `mut-M*.diff` and `.log`;
  - `initial-findings.md`.
- **In `x/`:** the rendered confs, the old 0009 diff, the kernel deb's control scripts, and DKMS's
  `VER` probe.

## What's Done Well

- The arbitration is in one place, the per-kernel hook. It is idempotent, always exits 0, and
  every way out of it says what the kernel runs now and how to retry. That turns A-01's half-
  configured-apt failure into a clean fallback.
- The fence keys on DKMS's own active link plus the user-space version, instead of on our source
  being present. That is what makes stock both blocked in the steady state and available in a
  fallback (mutants M1 and M2 prove the tests pin it).
- Moving every n1x build to `arm64` and shipping a matching removal hook fixes the per-arch
  cleanup gap in DKMS's own hooks, without touching Canonical's kernels.
- The control file has no relations to NVIDIA packages. A version mismatch excludes the build
  instead of forbidding the upgrade, so N3 holds by construction, not by procedure.
