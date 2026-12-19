# Review: NVIDIA 0009 on the rc5 base, slice A (packaging and scripts), round 1 (R1-A)

## Summary

This change brings `patches/nvidia/0009` (USB-C connectors reported as DisplayPort) to the
Canonical rc5 base. It ships it as our own DKMS package, `n1x-nvidia-dkms-620-open`
620.85.02-n1x1. That package is DKMS module `nvidia`, the same module name as Ubuntu's stock
`nvidia-dkms-620-open`, so DKMS keeps only one of the two per kernel. Ours builds only for n1x
kernels, only under `arm64`, and only while `nvidia-kernel-common-620` is at 620.85.02.

The new `/etc/dkms/nvidia.conf` fence keeps stock off Canonical's kernels. On our kernels it
keeps stock off only while our source for the same NVIDIA version is installed and the user space
matches it. A kernel hook (`/usr/share/kernel/postinst.d/dkms-n1x-nvidia`) builds ours for new
n1x kernels, and the maintainer scripts hand each n1x kernel from stock to ours and back.

I ran the design against the real dkms 3.2.2 in copies of rtx24's PR #8 state. It holds up:

- install over PR #8's state works;
- the 620.85.03 user-space bump in one apt run works, and so does an Ubuntu-revision-only bump;
- the rebuild for 620.85.03 works;
- purging only our package works, and so does `--remove`;
- a new kernel works in both user-space states;
- in every case Canonical's modules stay byte-identical;
- N3 holds: nothing is pinned, held, kept back or removed.

Most important finding:

- **A-01 (Major):** a failed upgrade or reinstall of our package on an installed n1x kernel
  leaves that kernel (GRUB's default) with no NVIDIA driver. The fence then keeps stock from
  taking over. install.sh says only that "the apt transaction failed". Every later apt run, Ubuntu's
  upgrades included, exits 100 until our package is fixed or purged. I reproduced it.

## Scope and Evidence

- **Review date:** 2026-12-19. **Description:** R1-A, the initial review of slice A (packaging and
  scripts) for run rc5-nvidia-usbc-dp-1, draft PR #9.
- **Range:** base `9cfb2ab03879949e1f742ad8ac22bff2cae32ee2`, head
  `5a1a001d6325ae33349adbb2ff5d4936b482be28`, `git diff 9cfb2ab 5a1a001`. HEAD was `5a1a001`.
  Before this report was written, `git status --porcelain` showed only
  `?? docs/reviews/2026-12-19-nvidia-0009-review-B.md`, slice B's report. That is not an input,
  and I did not read it. There were no other uncommitted or untracked inputs.
- **Slice A scope:**
  - all of `nvidia-dkms/` (control, dkms.conf, postinst, prerm, postrm, kernel-postinst,
    patches/);
  - the changed `scripts/` (install.sh, lib-install.sh, lib-nvidia.sh, lib-steps.sh, lib.sh,
    lib-build.sh, build.sh, nvidia-dkms.sh, check.sh);
  - `sources` and `.github/workflows/build.yml`;
  - `patches/nvidia/0009` and the move of 0003–0008 and 0010 to `patches/nvidia/later/`.
- **Read but not reviewed:** tests and docs (slice B), only where they bear on slice A.
- **Vendored code:** NVIDIA's source and 0009's design. I checked only that they are taken
  correctly (pin, extraction, patch application).
- **Contract:** Brandon's brief as given in the review request (N1–N5, B1–B3, files under about
  300 lines, no AI attribution).
- **Memory:** I recalled these memories and checked each against the repository:
  - the agent brief for this PR (worktree, base, scope);
  - 0009's purpose;
  - the PR #8-era note that nvidia-kernel-common's framebuffer-nvidia hook copies the modules
    into an initramfs. This is outdated for 26.04 and the chroot; see "Verified clean".
- **Independence:** I recorded my findings (A-01, A-02) and the clean checks before I opened the
  builder's `W1b-report.md` and `W1-design-note.md`. I read both only for the Phase 2 comparison
  below. I did not read the rehearsal record (`docs/rehearsal/2026-12-19-nvidia-0009.md`), slice
  B's report, or W1's rehearsal outputs. I did read W1's rehearsal *helper* scripts (`rh-*.sh`,
  `share/rh/*.sh`) to reuse the fake-machine setup.

### Environment

- **Probes:** all in copies of `W1/chroot/rtx0` (rtx24's packages after PR #8's install.sh) under
  `R1A/c/`. I made the copies with `unshare --map-auto --map-root-user cp -a`.
- **Chroot runner:** my own copy of W1's `enter.sh`. It binds the checkout and `W1/share`
  **read-only** (a write test gave `Read-only file system` for both) and `R1A/share` read-write.
- **Kit in the chroot:**
  - dkms 3.2.2-1ubuntu1 (`cmp` with `W1/share/dkms-3.2.2` showed the same file);
  - debianutils 5.23.2;
  - `uname -m` aarch64, `dpkg --print-architecture` arm64, like rtx24;
  - initramfs-tools, not dracut as on rtx24. This doesn't matter here (see "Verified clean").
- **Package used:** I rebuilt our package from `5a1a001` with `scripts/nvidia-dkms.sh` and
  `SOURCE_DATE_EPOCH` set to the commit time. I used that build, not W1's `debs-final`.
- **Limits:**
  - nothing was booted, and rtx24 was not reachable;
  - the 620.85.03 bump is W1's fake (620.85.02 re-versioned);
  - the Ubuntu-revision bump is my own fake (`R1A/bin/rev-bump.sh`: Version fields changed to
    `…26.04.2`, contents unchanged).

### Commands and results

- **Gates** on a `git archive 5a1a001` export:
  - `bash -n` on every script and template: clean. `dash -n` on the four maintainer/hook
    templates: clean.
  - `W1/bin/shellcheck` 0.11.0, the CI command line: exit 0. The same with `-s sh` on the four
    templates: exit 0.
  - `bash tests/run.sh`: exit 0, `tests: 2486 passed, 0 failed, 5 skipped`. Four of the skips are
    the `shellcheck` checks (no shellcheck on `PATH`; I ran it separately above). The fifth is the
    `.dsc` check (no `build/dl`). This matches the builder's 2490/0/1 with shellcheck on `PATH`.
  - My first run had `TMPDIR=…/R1A/gate/../tmp`, a path with `..` in it. It gave `2477 passed, 9
    failed`, all in `t-build-flow.sh`: `flow_log` replaces `$FLOW` literally, but build.sh logs
    the path with `..` resolved. With a canonical `TMPDIR` (two different paths) it passed. This
    is test-harness fragility from my environment, not a product defect, and I don't count it as
    a finding. It is noted for slice B.
- **Source pin (N2):**
  - `sha256sum` of `W1/dl/nvidia-run/NVIDIA-kernel-module-source-620.85.02.tar.xz` gave
    `536c6c2d…bd9b8`, which equals `NVIDIA_SHA256`;
  - NVIDIA's published `…620.85.02.tar.xz.sha256sum`, fetched with `curl` from
    download.nvidia.com, gave the same sum.
- **Extraction and patch application:** I extracted the tarball, applied 0009 with
  `patch -Np1 --fuzz=0` (no offsets, no fuzz), and ran `diff -r` against my deb's
  `/usr/src/nvidia-620.85.02-n1x1`. The only differences are:
  - `utils.mk`'s DATE, NV_BUILD_USER and NV_BUILD_HOST pins;
  - `dkms.conf` and `patches/`, which we add.
- **W1's deb against mine:** `debs-final`'s deb records commit `9cfb2ab…-dirty`, not `5a1a001`.
  A `diff -r` of both unpacked debs differs only in `SOURCE` and the `DATE` line (and their
  md5sums). So the rehearsed package is the reviewed one in every packaging file.
- **0009's rebase delta (N1):** the git diff of the patch adds only `Checked against 620.85.02:
  unchanged.` to the bracketed note. Authorship and message are kept, and the body is unchanged.
- **`ubuntu-7.0-dma-buf-invalidate-mappings.patch`:** I compared its `+`/`-`/context lines with
  Ubuntu's `buildfix_kernel_7.0-dma_buf_invalidate_mappings.patch` from the 620.85.02 stock
  package (in the chroot). The only difference is the `kernel-open/` path prefix in the diffstat
  and headers. It applies to the tarball at fuzz 0.
- **`patches/nvidia/later/`:** each patch alone, `--dry-run --fuzz=0`, on 620.85.02. 0003, 0004,
  0005, 0006 and 0010 apply; 0007 and 0008 fail. This matches the table in
  `patches/nvidia/README.md` (0007 needs 0005; 0008 is in 620.85.02).
- **`sources` claim:** Ubuntu's `/usr/src/nvidia-620.85.02` equals the tarball's `kernel-open/`
  except for:
  - the two NVIDIA `.o_binary` blobs, `dkms.conf`, `patches/` and `.gitignore`;
  - the two files 0009 changes in my copy.
- **dkms.conf against Ubuntu's stock dkms.conf** (in the chroot): the MAKE line, the five modules,
  `DEST_MODULE_LOCATION` and `PATCH_MATCH '^(7\.0\.0)'` are Ubuntu's. Ubuntu's other patch
  (`disable_fstack-clash…`, 4.x–5.12 only) is not carried, which is correct for 7.0.
- **dkms 3.2.2 source read for the claims the design depends on:**
  - `read_conf`/`safe_source` (590–855): dkms.conf, then `/etc/dkms/<module>.conf`, are sourced
    in bash subshells with `$module_version`, `$kernelver` and `$arch` set, and earlier variables
    are inherited;
  - `BUILD_EXCLUSIVE_*` gives exit 77 (`do_build` 1351);
  - `autoinstall` tries only the newest version, by `VER` (2809–2836).
    `VER 620.85.02-n1x1 > VER 620.85.02` and `VER 620.85.03 > VER 620.85.02-n1x1`;
  - the active slot is `kernel-<k>-<arch>` (`do_install` 1622, 1760);
  - `kernel_prerm` uses `uname -m` (393–418, 2977–3006);
  - Ubuntu's `nvidia-dkms-620-open` postinst passes `dpkg --print-architecture` (arm64) to
    `common.postinst`, and its prerm removes only its own version.
- **Hook order:** `run-parts --test --arg=7.0.0-2027.28-n1x1 /etc/kernel/postinst.d
  /usr/share/kernel/postinst.d` in the chroot prints `dkms`, `initramfs-tools`,
  `touch-reboot-required`, `xx-…`, `zz-update-grub`. run-parts merges both directories by name, so
  `dkms-n1x-nvidia` runs after `dkms` and before `initramfs-tools`. The kernel deb's postinst and
  prerm run both directories (`for dir in /etc/kernel /usr/share/kernel`).

### Probes in the chroot (each on a fresh copy of the state named)

| ID | Start state | Action | Result |
|---|---|---|---|
| P1 | rtx0 (PR #8: stock 620.85.02 active on n1x1 arm64; PR #8's old fence) | `install.sh --debs` (my 5a1a001 deb, rtx24's kernel debs), exit 0 | Fence rewritten. Stock "steps aside", ours `620.85.02-n1x1, …, arm64: installed`, stock `added`. Only `nvidia-drm.ko`'s srcversion changes (`B31114D…` → `CED9B3E…`). The hash list of `/lib/modules/7.0.0-2027-nvidia-bos` (8571 lines) is `7d768953…` before and after. |
| P2 | P1 | Fake 620.85.03 repo: `apt-get -s full-upgrade`, then `apt-get -y full-upgrade` | Simulation: 17 upgraded, 1 new, 0 removed, 0 kept back; `apt-mark showhold` empty. Applied, exit 0: stock 620.85.03 installed over ours in the arm64 slot, ours left `built`. Simulated-boot check.sh: `WARN patches/nvidia/0009 is not applied: the NVIDIA user space is 620.85.03 and n1x-nvidia-dkms-620-open is for 620.85.02, … Rebuild it: docs/rebase.md`. |
| P3 | P1 | Fake revision-only bump (`…26.04.2`), `full-upgrade` | 16 upgraded, exit 0. Stock's postinst gets 77 on both kernels (fence). Ours stays installed; check.sh `OK NVIDIA 620.85.02 with patches/nvidia/0009`. |
| P4 | P1 | `apt-get purge n1x-nvidia-dkms-620-open` | Prerm removes ours; postrm "handing … back to nvidia/620.85.02", which builds and installs. check.sh: `WARN … not installed`. |
| P5 | P1 | `install.sh --remove`, exit 0 | One purge of both kernel packages, ours and stock (installed by install.sh). dpkg removed the headers first, so our postrm built nothing. dkms status empty; fence, persistenced override and state gone; Canonical's hash list unchanged. |
| P6 | P1 | `install.sh --debs` with a 620.85.02-**n1x2** deb whose DKMS build fails (MAKE prefixed with `false`) | **A-01.** |
| P7 | P1, ours unbuilt for n1x1 | `dpkg-reconfigure linux-image-…n1x1` (a kernel install's hooks) | DKMS's hook: "Autoinstall … nvidia/620.85.02-n1x1 … (aarch64)", BUILD_EXCLUSIVE, skipped. Our hook builds and installs ours under arm64. |
| P2b | P2, stock unbuilt for n1x1 | Same reconfigure | DKMS's hook installs stock 620.85.03 under **aarch64**. Our hook gets 77, sees an installed build and exits 0. check.sh WARN as in P2. |
| P8 | P2b (stock under aarch64) | `install.sh` with a rebuilt 620.85.03-n1x1 (fake 620.85.03 tarball, rebase.md path), exit 0 | "nvidia/620.85.03 (aarch64) steps aside", ours installed under arm64; no `original_module` left. check.sh OK. |
| P9 | P2 | `install.sh` with the 620.85.02-n1x1 deb (user space moved on) | Warns `patches/nvidia/0009 is not applied …; install.sh installs Ubuntu's nvidia-dkms-620-open 620.85.03 … instead`. Exit 0, stock stays. |
| P10 | rtx0 with the n1x kernel purged (fresh) | `install.sh` with the failing n1x2 deb | Rollback works: "taking linux-image… linux-headers… off again". Kernel purged; our package then configures (no n1x kernel), `ii`. GRUB boots Canonical's. |
| P11 | P1 | `apt-get purge linux-image-…n1x1 linux-headers-…n1x1` | **A-02.** |
| P12 | P1 | `unmkinitramfs` of n1x1's initrd, before and after purging only ours | No `nvidia*.ko` of the GPU driver in the initrd (framebuffer-nvidia is inactive), so nothing goes stale. |

### Other probes

- **Fence and dkms.conf against every dpkg state** (`R1A/bin/fence-probe.sh`). I sourced the
  install.sh fence text and our dkms.conf as DKMS does, with a stand-in `dpkg-query` printing the
  `${db:Status-Abbrev}${Version}` of `nvidia-kernel-common-620`, with our 620.85.02-n1x1 source
  present:

  | State | Stock 620.85.02 | Ours |
  |---|---|---|
  | `ii`, `hi`, `iU`, `iF`, `iW`, `it`, `iiR` at 620.85.02 (any Ubuntu revision, with an epoch too) | excluded | builds |
  | `iH`, `rc`, `ri`, `un`, `dpkg-query` failing, `ii 620.85.03` | builds | excluded |

  The two are exact complements in every state tried, so neither both nor neither.
- **Mutants** on fresh exports, `tests/run.sh` each. All five were killed:

  | Mutant | Result |
  |---|---|
  | Fence ignores the user space | 4 failed |
  | dkms.conf without `BUILD_EXCLUSIVE_ARCH` | 2 failed |
  | Hook without the step-aside `dkms unbuild` | 1 failed |
  | postrm without `-a arm64` | 2 failed |
  | Hook turning a build failure into exit 0 | 1 failed |

### Not verified

- Anything on hardware: the boot, USB-C outputs as DP-N, nvidia-smi.
- A real Ubuntu 620.85.03; the bump is a re-versioned 620.85.02.
- build.sh end to end (only its stand-in flow tests ran), and CI for `5a1a001`.
- apt's removal order in `--remove` on rtx24 itself; the chroot removed the headers first (P5).

## Checklist Results

### 1. Panic & Crash Paths

No issues found. I traced the shell failure paths under `set -e` and `set -euo pipefail`:

- The hook's step-aside loop is in a pipeline whose status is the loop's. A failed `dkms unbuild`
  in its last iteration stops the hook before `dkms install`, a loud failure.
- install.sh's `"${NVTEST[@]}"` (build.sh) is safe under `set -u` on bash ≥ 4.4.
- `n1x_nvidia_deb`'s glob with no match and `sums_list`'s `./` and `*` forms are handled.
- `nvidia_dkms_version ''` prints nothing, which check.sh handles.

### 2. Concurrency & Thread Safety

Not applicable. This is no long-running service, and apt/dpkg serialise the package scripts. The
only "concurrency" is ordering inside one dpkg run, which category 6 covers.

### 3. Resource Management

- **A-02 (Minor):** an apt purge of an n1x kernel leaves our DKMS build behind (P11).

Otherwise no issues found. Temp dirs (`TMP` with an EXIT trap, nvidia-dkms.sh's `WORK`, build.sh's
`HDRS`) are removed on success. A failed `nvidia-dkms.sh` leaves `$OUTDIR/nvidia-dkms`, which is
inside `build/` and removed by the next run.

### 4. Error Handling & System Boundaries

- **A-01 (Major):** the failure path of an upgrade of our package (P6).

Other paths are handled:

- install.sh's fresh-install rollback (P10);
- the refusals before any change (missing deb, unlisted sums, same version with other files,
  mismatched user space);
- postrm's failed hand-back, which only warns (it must not fail a removal) and is tested;
- the `dpkg-query` failure in the fence and dkms.conf (probe above).

### 5. Input Validation & Security

No issues found. The package scope and its new capabilities:

- The new download is SHA-256-pinned and checked before use, against NVIDIA's own published sum.
- The tarball is extracted into the package work tree and patched with `--fuzz=0`.
- The kernel hook takes the kernel release from run-parts and acts only when it matches the n1x
  regex. The paths it builds (`/var/lib/dkms/nvidia/$V/source`, `/lib/modules/$K/build`) come
  from that release and the substituted version.
- No new network access at install time.
- The maintainer scripts and the hook run only `dkms` and `dpkg-query`.
- No new dependency beyond `dkms` and `g++`, both from Ubuntu's archive.

### 6. Semantic Correctness

No issues found beyond A-01. The handover rules match dkms 3.2.2 and Ubuntu's scripts as they
actually run: P1–P5, P7–P9, the state table and the source reading above. N3 in detail:

- `control` has no relation to any NVIDIA package.
- With a moved user space, apt upgraded 17 and removed or kept back none (P2). Nothing pins or
  holds.
- Our kernel ends with stock at the new version (P2, P2b), and check.sh says plainly that 0009 is
  not applied and needs a rebuild.
- An Ubuntu-revision-only bump keeps 0009 (P3).
- Canonical's kernels never get a DKMS build: their hash list is unchanged in P1 and P5, and stock
  got 77 for them in P2 and P3.

check.sh's verdict in each state reached:

| State | check.sh says |
|---|---|
| P1, P3, P8 | OK |
| P2, P2b, P9 | WARN, rebuild |
| P4 | WARN, not installed |
| Stock active while ours matches | FAIL (unit-tested, and the hook mutant) |
| PR #8's old fence | WARN "older install.sh" (`cmp` against the current text) |
| No fence | FAIL |

### 7. Architecture & Design

No issues found. A single module name with our own version is the right call. The arm64-only rule
keeps one active slot. The fence is complementary to dkms.conf. The kernel hook sits where dkms's
"newest version only" autoinstall can't reach. The design note's rejected alternatives (a separate
module name, or the same name without a handover) explain why. The arm64 slot has a cost, which
A-02 records.

### 8. Test Quality

Covered by slice B. From slice A's side:

- The five mutants of the core gates were all killed.
- A-01's sequence (old prerm on `upgrade`, then a failing new postinst) has no test.
  `t-nvidia-pkg.sh` tests "ours fails to build: fails, and Ubuntu's build stays installed" only
  where stock is still installed. "postinst: only on configure" asserts the `abort-upgrade` no-op
  that A-01 points at.
- The `TMPDIR`-with-`..` fragility in `t-build-flow.sh` is noted above.

### 9. Code Organization

No issues found:

- Every slice-A file is under 300 lines (`lib-nvidia.sh` 251 is the largest).
- No AI attribution in the diff.
- Comments say what each piece is for, in the repository's style.
- The n1x release regex is repeated in dkms.conf, kernel-postinst and postrm. Each comment points
  back to `NVIDIA_DKMS_KERNELS`, and they are standalone shell that can't source lib-nvidia.sh, so
  I don't count this as a finding.

## Findings

### A-01 (Major): a failed upgrade of our package leaves our kernel without an NVIDIA driver, and Ubuntu's driver is fenced off

**Location:**

- `nvidia-dkms/prerm:7-10` removes the old version, with its installed build, on `upgrade`;
- `nvidia-dkms/kernel-postinst:55` (`*) exit "$rc"`);
- `nvidia-dkms/postinst:6` (`configure` only, so `abort-upgrade` restores nothing);
- the fence in `scripts/lib-nvidia.sh:114-116`;
- install.sh's failure path at `scripts/install.sh:122-125` (rollback only when `fresh`).

**Requirement:** brief focus "anything that could leave our kernel without a matching NVIDIA
driver"; "--remove, and failure or partial-failure paths and rollback". N3: nothing we install may
block an upgrade of Ubuntu's packages.

**Failure scenario:**

1. Our kernel and our package 620.85.02-n1x1 are installed, so stock has already stepped aside.
2. install.sh installs a new revision (n1x2: a patch fix, or the revision bump that
   `sources`/rebase.md require for any rebuild from a new commit), or the user reinstalls ours.
3. The old prerm `upgrade` runs `dkms remove nvidia/620.85.02-n1x1 --all`, which deletes the five
   `.ko` from our kernel.
4. The new postinst's build fails, for example on a full disk, OOM, or a compiler or header
   change. The hook exits with the build's status and the postinst fails.
5. Our kernel now has no NVIDIA module. Stock is only `added`. The fence keeps stock off, because
   `/usr/src/nvidia-620.85.02-n1x2/dkms.conf` exists and the user space matches.
6. install.sh skips the rollback (the kernel isn't fresh) and dies with "the apt transaction
   failed (see above); fix that and run install.sh again". It doesn't say that GRUB's default
   kernel now has no display driver, or how to recover.
7. The package stays half-configured (`iF`), so every later apt run reconfigures it, fails again
   and exits 100.

The same window opens if the new package fails to unpack: dpkg's `old-postinst abort-upgrade`
re-adds nothing.

**Evidence (P6, reproduced):** `R1A/share/out/p6.log`; the repeat with the full-upgrade is in the
session log. Excerpt:

```
Module nvidia/620.85.02-n1x1 for kernel 7.0.0-2027.28-n1x1 (arm64):
Before uninstall, this module version was ACTIVE on this kernel.
Deleting /lib/modules/7.0.0-2027.28-n1x1/updates/dkms/nvidia.ko
…
Building module(s)...(bad exit status: 1)
dpkg: error processing package n1x-nvidia-dkms-620-open (--configure):
ERROR: the apt transaction failed (see above); fix that and run install.sh again
install.sh exit 1
-- dkms status
nvidia/620.85.02: added
nvidia/620.85.02-n1x2: added
iF  n1x-nvidia-dkms-620-open 620.85.02-n1x2
modinfo: ERROR: Module nvidia not found.            # modinfo -k 7.0.0-2027.28-n1x1 -n nvidia
```

Then, on the same state, an Ubuntu revision bump (`apt-get -y full-upgrade`):

```
Setting up n1x-nvidia-dkms-620-open (620.85.02-n1x2) ...
dpkg: error processing package n1x-nvidia-dkms-620-open (--configure):
Setting up nvidia-kernel-common-620 (620.85.02-0ubuntu0.26.04.2) ...
Errors were encountered while processing:
 n1x-nvidia-dkms-620-open
full-upgrade exit 100
```

Ubuntu's packages did upgrade, but the run fails. unattended-upgrades and scripted upgrades see
the failure on every run. `sudo apt purge n1x-nvidia-dkms-620-open` (postrm hands back to stock,
P4) or `--remove` recovers, but nothing tells the user to do that.

The fresh-install path is fine: rollback purges the kernel, P10. So is the 620.85.03 rebuild path:
there the old ours is inactive, so its prerm leaves stock in place.

**Suggested correction** (any one of these closes the window; the first is the smallest):

1. **In `kernel-postinst`, make a failed build of ours fall back like exit 77.** Make the fence
   let stock build for a kernel that ours is not *installed* on. The fence has `$kernelver`, so
   it can exclude stock only when `/var/lib/dkms/nvidia/kernel-$kernelver-arm64` points into a
   `${module_version}-n1x*` directory, on top of the existing source and user-space conditions.
   Then, on any non-zero, non-77 status, the hook runs the same `dkms install -v <newest stock> -a
   arm64` as the 77 branch. After that, either still exit non-zero (loud) or exit 0 with a
   warning that 0009 is not applied.
2. **In `install.sh`'s non-fresh failure branch,** hand our kernel back to stock (`dkms install
   -m nvidia -v "$dkver" -k "$RELEASE" -a arm64`, which works once the fence allows it), or at
   least warn as `purge_kernels` does that `$RELEASE` has no NVIDIA driver and that `sudo apt
   purge n1x-nvidia-dkms-620-open` restores stock.
3. **Add a `t-nvidia-pkg.sh` or flow test** of the upgrade sequence: old prerm `upgrade`, new
   postinst with a failing build, and the driver state afterwards.

### A-02 (Minor): an apt purge of an n1x kernel leaves our DKMS build and its modules behind

**Location:**

- `nvidia-dkms/kernel-postinst` (builds under arm64), with no matching prerm hook in the package;
- `scripts/lib-steps.sh:57` (stock under arm64 too);
- documented as a manual step in `README.md:263-271`, `docs/install.md:152-166` and
  `docs/rebase.md:264-273`.

**Requirement:** PR #8's behaviour is kept otherwise (N5). Checklist category 3: resources
cleaned up on removal.

**Failure scenario:**

1. A new n1x kernel is installed and gets ours through the hook. The user later purges the old
   n1x kernel with `apt purge`, as the docs show.
2. DKMS's `kernel_prerm` hook unbuilds only under `uname -m` (aarch64), so our arm64 build stays.
3. `dkms status` keeps listing `nvidia/620.85.02-n1x1` as `installed` for a kernel that no longer
   exists. `/lib/modules/<old>/updates/dkms/nvidia*.ko` (27 MB) and
   `/var/lib/dkms/nvidia/620.85.02-n1x1/<old>` (31 MB) stay, once per removed kernel.

Under PR #8, a kernel installed after install.sh got stock from DKMS's own hook under aarch64, and
`kernel_prerm` cleaned that up. This change moves every n1x build to arm64, so the leak now
happens on every kernel upgrade unless the user runs the documented `dkms unbuild` first.
`--remove` is not affected: `nvidia_dkms_unbuild` cleans up after it.

**Evidence (P11):**

```
dpkg: warning: while removing linux-image-7.0.0-2027.28-n1x1, directory '/lib/modules/7.0.0-2027.28-n1x1' not empty so not removed
nvidia/620.85.02-n1x1, 7.0.0-2027.28-n1x1, arm64: installed
kernel-7.0.0-2027.28-n1x1-arm64 -> 620.85.02-n1x1/7.0.0-2027.28-n1x1/arm64
27M  /lib/modules/7.0.0-2027.28-n1x1
31M  /var/lib/dkms/nvidia/620.85.02-n1x1
```

**Suggested correction:** ship `/usr/share/kernel/prerm.d/dkms-n1x-nvidia` next to the postinst
hook. The kernel deb's prerm runs that directory, as its postinst runs `postinst.d`. For an n1x
release it would run `dkms unbuild -m nvidia -v <v> -k "$1" -a arm64` for every arm64 build
`dkms status -m nvidia -k "$1"` lists, which is `nvidia_dkms_unbuild`'s logic. Then drop the
manual `dkms unbuild` step from the three docs.

## Severity Summary

| Severity | Findings |
|---|---|
| Critical | none |
| Major | A-01: `nvidia-dkms/prerm:7-10`, `nvidia-dkms/kernel-postinst:55`, `nvidia-dkms/postinst:6`, `scripts/lib-nvidia.sh:114-116`, `scripts/install.sh:122-125` |
| Minor | A-02: `nvidia-dkms/kernel-postinst` (no prerm counterpart), `scripts/lib-steps.sh:57`, docs as listed |
| Nit | none |

## Phase 2: comparison with the builder's report and design note (read after the findings above)

- **Gate counts:** the builder reported 2490/0/1 with shellcheck on `PATH`. I got 2486/0/5
  without it (the four shellcheck skips). That is consistent.
- **B1:** the builder used `nvidia-dkms.sh --test-kernel` against the extracted headers. I did not
  repeat the test build. DKMS built ours against the installed `linux-headers-7.0.0-2027.28-n1x1`
  in P1 and P7 (and the 620.85.03 tree in P8), which is the build that matters on the laptop.
- **Builder deviation 10:** "the deb records 9cfb2ab-dirty". Confirmed. Content otherwise equals
  a 5a1a001 build (see above).
- **Builder deviation 8:** any rebuild from a new commit needs `NVIDIA_N1X_REVISION` raised.
  Confirmed. install.sh refuses loudly before changing anything, so this is not a finding. But it
  makes the n1x1 → n1x2 upgrade the *routine* path, not a rare one, which is why A-01 matters.
- **Design note:**
  - Risk 1 (a kernel installed without install.sh gets no driver) is closed by the shipped hook,
    confirmed in P7 and P2b.
  - Risk 3 (`--remove` may build stock for a kernel being purged) did not occur in P5.
  - Neither document rehearses a failed build on an already-installed kernel, the A-01 case. The
    rollback rehearsals cover only the fresh case.
- **Agreement:** the builder's other claims I reproduced independently agree with mine:
  - install, bump, revision bump, purge only ours, `--remove`;
  - the later/ table;
  - the pin;
  - 0009 unchanged.

## Verified clean

- The tarball pin against NVIDIA's published sum. Extraction, and 0009 applied at fuzz 0 with no
  offset.
- The package contents equal the tarball plus 0009, plus our dkms.conf, patches/ and utils.mk pins.
- dkms.conf matches Ubuntu's stock dkms.conf.
- The dma-buf patch equals Ubuntu's apart from paths.
- patches/nvidia/later statuses.
- `control`: no NVIDIA relations, so nothing can be held back. The rename keeps `legacy_install`
  and `nvidia_branch_of` from misreading it.
- install over PR #8's state, including PR #8's old fence (P1).
- The user-space bump in one apt run, the N3 fallback and check.sh's WARN (P2, P2b).
- Ubuntu-revision-only bumps (P3).
- Purge of only ours (P4) and `--remove` (P5); Canonical's kernel and modules are unchanged.
- The kernel hook in both user-space states (P7, P2b) and its run-parts order.
- The 620.85.03 rebuild with an aarch64 stock build stepped aside (P8).
- install.sh with a moved user space (P9). The fresh-install rollback (P10).
- The fence and dkms.conf are complementary in every dpkg state tried, including a failing
  `dpkg-query`.
- No pins or holds: `apt-mark showhold` empty, no `preferences.d` written by any script.
- The initramfs: neither the chroot's initramfs-tools initrd (P12) nor, per the PR #8 review,
  rtx24's dracut initrd holds the NVIDIA GPU modules. So dropping `update-initramfs` from the
  maintainer scripts (builder deviation 4) leaves nothing stale. The memory that says otherwise is
  out of date for 26.04.
- PR #8 behaviour kept otherwise: install.sh's diff is limited to the NVIDIA selection, the sums
  check and messages. The fence without our source behaves as PR #8's (P4, P5).
- shellcheck 0.11.0 and `bash -n`/`dash -n` clean. The CI workflow adds kernel-postinst to both
  steps.

## Could not verify

- Hardware: the boot, DP-N connector names, nvidia-smi, and the WARN's disappearance (rtx24 not
  reachable).
- A real Ubuntu 620.85.03 or 620.85.02 revision bump, which could change stock's maintainer
  scripts. Both rehearsals used re-versioned 620.85.02 packages.
- A full `build.sh` run, and CI on `5a1a001`.

## Scratch

- I deleted all chroot copies, debs, fake repositories and extracted trees under
  `/home/bsneed/work/n1x-scratch/rc5-nvidia-usbc-dp/R1A/`.
- Kept as evidence for A-01 and A-02 (text only, a few hundred KB):
  - `R1A/share/out/*.log` and `*.txt`: the probe logs, including `p6.log` for A-01;
  - `R1A/bin/`: enter.sh, rev-bump.sh, fence-probe.sh, mutants.sh.
- Nothing under W1/ was modified. No tracked file in the checkout was changed. No git writes.
