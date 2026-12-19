# Review: Canonical rc5 base, slice A (machinery), round 1

## Summary

This diff moves the build, install, check and test machinery from kernel.org 7.3 with Omarchy's
recipe to Canonical's `linux-nvidia-bos` 7.0.0-2027.28 source package. It adds a DKMS fence
(`/etc/dkms/nvidia.conf`) for Ubuntu's stock `nvidia-dkms-620-open`, and it relies on GRUB's
version order instead of setting `GRUB_DEFAULT`.

The machinery is careful and mostly correct:

- the pins verify;
- GRUB ordering holds under GRUB 2.14's real `grub-sort-version`;
- the apt-simulation gate is well designed and well tested at the library level;
- shellcheck 0.9 and `tests/run.sh` are clean.

The most important problems:

- **A-1 (Major):** check.sh's ignore_wake advice would make Canonical's kernel, and our kernel's
  default "deep" sleep, wake every 4–5 s. The repository's own README says so.
- **A-2 (Major):** the top-level flows of `install.sh` and `check.sh` are tested only by grepping
  their source. Mutants that disable the apt simulation, the Secure Boot refusal, the checksum
  check and the rollback guard all survive the suite.

## Scope and Evidence

- **Review date:** 2026-12-18. **Description:** PR 1 (Canonical rc5 base), slice A: `sources`,
  `config/`, `.github/`, `scripts/`, the tests of those scripts, `docs/install.md` and
  `docs/rehearsal/*.md`.
- **Range:** base `89489ea17dcbdcdc8c02c4aa5f590d0b3a28bc20`, head
  `dee28827703ca634b00ea16d057f091dc045643d`, `89489ea..dee2882`. The worktree was clean
  (`git status --porcelain` was empty before the report was written). There were no uncommitted
  or untracked inputs.
- **Contract:** `n1x-loops-scratch/canonical-rc5-pr1/int/review-contract.md` (W1–W4, Acceptance).
- **Independence limitation:** the coordinator's observation C-1 is in the contract file. I read
  it before reviewing, so A-1 is not a blind finding. I verified it independently on rtx24 and
  against the README and TODO. All other findings came from my own reading before I compared
  them with anything.
- **Out of slice:** `patches/ubuntu`, the patch tests, README, TODO, `rebase.md` and
  `ec-s2idle-wake.md` belong to reviewer B. I read them only where they bear on the scripts.
- **Not changed in the diff:** `.github/workflows/build.yml`, `scripts/container-build.sh` and
  `scripts/build-deps.txt` (`git diff --stat` lists none of them). I reviewed them for fit with
  the new build.

### Commands and results

- `bash tests/run.sh` in the worktree: `tests: 2220 passed, 0 failed, 4 skipped` in 5.8 s. With
  shellcheck 0.9.0 on `PATH`: `2223 passed, 0 failed, 1 skipped`. The remaining skip is the
  pinned `.dsc` check, because there is no `build/dl`.
- Shellcheck 0.9.0, run as `shellcheck scripts/*.sh tests/*.sh nvidia-dkms/postinst
  nvidia-dkms/prerm nvidia-dkms/postrm`: exit 0, no output. `bash -n` on every script: clean.
- CI for `dee2882` (`gh run list --commit`): both runs succeeded. The log shows `tests: 2223
  passed, 0 failed, 1 skipped`, so the GRUB `version_sort` tests ran on the ubuntu-24.04
  runner. That CI run exercises 24.04's GRUB, not 2.14; my local run (below) is the 2.14
  evidence.
- **Pins:** I fetched the `.dsc` from the PPA into scratch. `sha256sum` gave
  `46e8d28d…a090bb`, which matches `CANONICAL_DSC_SHA256`, and `dsc_check` on it against
  `sources` printed `dsc_check-ok`. I did not download the orig, the diff or the headers `.deb`
  (about 260 MB); those rely on the rehearsal.
- **GRUB ordering:** I ran an independent probe through 10_linux's own pipeline (line 374 of the
  local `/etc/grub.d/10_linux`, grub2-common `2.14-2ubuntu2.1`) with `GRUB_FLAVOUR_ORDER=nvidia`.
  The output was `7.0.0-2028.29-n1x1 7.0.0-2028-nvidia-bos-64k 7.0.0-2028-nvidia-bos
  7.0.0-2027.28-n1x1 7.0.0-2027.28-n1x1.old 7.0.0-2027-nvidia-bos-64k 7.0.0-2027-nvidia-bos`.
  - I read `/usr/lib/grub/grub-sort-version`. It compares `apt_pkg.version_compare("<path> 2-0",
    …)` after the flavour index. The flavour regex is `[\s\S]*-<flavour>(\s*\d*)$`, so
    `nvidia` does not match `…-nvidia-bos 2`.
  - Ours beats Canonical's at the same ABI because `.` (0x2E) sorts above `-` (0x2D) after
    `…-2027`. 2028 beats 2027 numerically.
  - `t-grub-order.sh` pipes `/boot/vmlinuz-<release>` paths through the same sed and
    `version_sort` pipeline, so its method is faithful to 2.14.
  - The contract's ordering claims hold.
- **rtx24, read-only over ssh:**
  - running kernel `7.0.0-2027-nvidia-bos`;
  - the installed NVIDIA package set gives `nvidia_userspace_version 620` →
    `620.85.02-0ubuntu0.26.04.1` (rc 0);
  - `/proc/cmdline` has `gpiolib_acpi.ignore_wake=NVDA9221:00@20`, and
    `/sys/module/gpiolib_acpi/parameters/ignore_wake` reads `NVDA9221:00@20`;
  - `/sys/power/mem_sleep` is `s2idle [deep]`;
  - `/etc/default/grub.d` has `95-n1x-ec-ignore-wake.cfg` and `nvidia-flavour.cfg`
    (`GRUB_FLAVOUR_ORDER=nvidia`);
  - Canonical's config has `CONFIG_MODULE_COMPRESS_ZSTD=y` and no `MODULE_COMPRESS_ALL`, and
    there are 8546 `.ko.zst` files under `/lib/modules/7.0.0-2027-nvidia-bos/kernel`;
  - the initramfs generator is **dracut** 110-11ubuntu0.1, not initramfs-tools;
  - `nvidia-kernel-common-620` ships `/usr/share/initramfs-tools/hooks/framebuffer-nvidia` and
    activates the `update-initramfs` trigger.
- **Mutation testing:** in an isolated copy (scratch `rv-A/base`, without `.git` and with the
  slice-B tests removed; baseline `500 passed, 0 failed`), I ran 31 sed mutants. Of these, 15
  survived and 16 were killed. Details are under A-2.
- **Other probes:**
  - `unsigned_modules` on a directory holding only an unsigned `.ko.zst` prints 0 lines, and on
    an empty directory it also prints 0 (A-3);
  - the 300-line check, `git ls-files | … | xargs wc -l` (A-6).
- **Not done:**
  - no root access and no installs, so the rehearsal stands as the evidence for real apt, dpkg
    and DKMS behaviour;
  - the `mokutil` path and the fallback `dkms install` (60fa93e) never ran on a real system
    (the rehearsal says so too);
  - whether dracut puts DKMS's nvidia modules into the initramfs is unverified: the initrd is
    mode 600 on rtx24, and I had no root.
- **Scratch:** all probes and copies were under `n1x-loops-scratch/canonical-rc5-pr1/rv-A/` and
  were deleted at the end.

## Checklist Results

### 1. Panic & Crash Paths
No issues found. I checked the `set -euo pipefail` traps in `build.sh`, `install.sh` and the
libraries:

- `a || [[ $? -eq 1 ]] || die` (install.sh:84) reads the status of `a`, which is correct;
- `&&`-lists do not trip `set -e`;
- `deb_has` avoids `grep -q` SIGPIPE, and a test demonstrates the SIGPIPE failure;
- empty arrays under `set -u` are fine on bash ≥ 4.4 (26.04 has bash 5);
- `install --version | grep -q` cannot realistically SIGPIPE (one short line).

`gnuinstall` is always present on 26.04, because `coreutils-from-uutils` Pre-Depends on
`gnu-coreutils` (checked with `dpkg -s` on this 26.04 host).

### 2. Concurrency & Thread Safety
No issues found. Nothing runs in parallel. apt and dpkg take their own lock. If another apt
process holds it, the real install fails, and the existing rollback and `die` messages cover
that, including a rollback purge that also fails. `check.sh` is read-only.

### 3. Resource Management
- **A-3 (Minor):** the module-signature gate passes when it finds no modules.
- No other issues. `TMP` is removed by the EXIT trap on every `die`. Rewrites of
  `nvidia.conf` and the persistenced unit are atomic (tmp, then `mv`). `fetch` writes to a
  `.part` file first. `build/` is documented as disposable.

### 4. Error Handling & System Boundaries
- **A-4 (Minor):** the initramfs rationale is wrong on 26.04, and the advice to re-run
  `install.sh` after an NVIDIA update omits it.
- Otherwise good. Every system call that changes something has a specific `die` message that
  says what to do next. `apt-get -s` runs before every transaction. `dsc_check` and
  `base_config` name both checksums. `nvidia_userspace_version` names the packages that
  disagree.

### 5. Input Validation & Security
No issues found.

- Downloads use `--proto =https`, and every input is pinned by SHA-256; I independently
  re-verified the `.dsc` pin.
- The inline-signed `.dsc` signature is not verified, but the `.dsc` itself is hash-pinned, so
  that is unnecessary.
- `reconstruct` runs Canonical's script from the pinned diff. `grub_setting` sources
  `/etc/default/grub` as grub-mkconfig does.
- No new network, subprocess or environment capabilities beyond the purpose of the build and
  install.
- No new dependencies: `dpkg-source` comes from `dpkg-dev`, which is already in
  `build-deps.txt`.

### 6. Semantic Correctness
- **A-1 (Major):** the `ignore_wake` WARN tells the user to remove a parameter that Canonical's
  kernel, and our kernel's default "deep" sleep, still need.
- **A-4 (Minor):** see category 4.
- **Verified correct:**
  - The GRUB ordering claims, by probe and source reading.
  - The DKMS fence regex: it matches only `X.Y.Z-ABI.UPLOAD-n1xN`. The rehearsal shows DKMS
    3.2.2 honouring it ("BUILD_EXCLUSIVE directive which does not match this kernel").
  - The `apt_sim_check` semantics: no removals, no version changes except ours, NVIDIA 620
    packages only at the user-space version, and remove mode allows only listed purges.
  - The `installed-by-install.sh` record, so `--remove` purges `nvidia-dkms-620-open` only if
    `install.sh` installed it and dpkg still knows it.
  - `nvidia_for_release` requires `installed` plus `modinfo` under `updates/dkms`.
  - Rollback happens only for a fresh image.
- **Same-ABI respins** (7.0.0-2027.29 keeps the `-2027-` release name, so ours stays first) are
  documented in README:256 and rebase.md:24.
- **Remove path:** it refuses a 7.3 install first. It unbuilds `arm64` builds that DKMS's
  removal hook misses, then purges, then removes the fence. Canonical's packages are protected
  by the simulation, and the rehearsal confirms they were untouched.

### 7. Architecture & Design
No issues found.

- The split works: `lib-install.sh` reads the system, `lib-steps.sh` changes it, `lib-nvidia.sh`
  and `grub.sh` are pure, and `install.sh` orchestrates.
- Dropping `GRUB_DEFAULT` handling and the `pci=` padding matches the contract's decisions;
  `t-steps` asserts that no `grub-set-default` or `pci=` remains.
- The parked `nvidia-dkms.sh` now checks its own keys, and `load_sources` no longer requires
  them.
- All scripts are under 300 lines. A-6 covers the docs.

### 8. Test Quality
- **A-2 (Major):** the orchestration in `install.sh` and `check.sh` is checked only textually,
  so 15 of 31 mutants survive.
- The libraries are tested well. Highlights:
  - `apt_sim_check` is checked against every Canonical package name rtx24 has;
  - the DKMS fence is re-read the way DKMS's `safe_source` reads it;
  - `dsc_check`, `unpack_source` and `reconstruct` run on a real format 1.0 source package;
  - `deb_has` has its SIGPIPE regression test;
  - the GRUB order is checked through GRUB's own `version_sort`.
- **Pre-existing, outside the diff:** `persistenced_apply` and `persistenced_drop` in
  `lib-steps.sh` have no tests. They are unchanged in this diff, so this is not counted as a
  finding.

### 9. Code Organization
- **A-5 (Nit):** an unwrapped line in `docs/install.md:104`.
- **A-6 (Minor, cross-cutting):** the 300-line rule in `docs/`.
- No dead code was found in scope. The Omarchy and 7.3 machinery is removed, and `t-build` and
  `t-lib` assert that.

## Findings

### A-1 (Major): check.sh tells the user to remove `ignore_wake`, which Canonical's kernel and our default "deep" sleep still need

**Location:** `scripts/lib-ec-wake.sh:19`. The message is shown by `scripts/check.sh:96-98`.

**Requirement:** W4 asks for documentation on how to boot Canonical's kernel or ours, and the
check's advice must not contradict the repository's documented state. The owner's workflow
(contract) is to boot Canonical's kernel on each release. GRUB also boots Canonical's kernel by
default after every new ABI (W3).

**What goes wrong:**

- The WARN says: "remove NVDA9221:00@20 from the kernel command line". It does not say that
  `GRUB_CMDLINE_LINUX_DEFAULT` is shared by every kernel.
- README:200-208 says that without the parameter, Canonical's kernel wakes 4–5 s into every
  suspend, and that ours may do the same in "deep". "Deep" is the default (rtx24:
  `s2idle [deep]`), and 0004 does not touch it.
- TODO.md leaves the decision open ("whether the grub.d file can go for good: Canonical's kernel
  shares the command line and wakes every 4–5 s without it").
- **Realistic sequence:** the user runs `check.sh` on n1x1, sees the WARN, deletes
  `95-n1x-ec-ignore-wake.cfg` and runs `update-grub`. The next `apt full-upgrade` brings
  7.0.0-2028, which GRUB boots by default, and every suspend now ends after 4–5 s. Suspend in
  "deep" on our own kernel may also break.
- `docs/ec-s2idle-wake.md:68` ("Remove that parameter with the first kernel that has 0004") is
  in slice B and carries the same advice.

**Evidence:**

- rtx24's `/proc/cmdline` has `gpiolib_acpi.ignore_wake=NVDA9221:00@20`, the parameter file
  reads `NVDA9221:00@20`, and `mem_sleep` is `s2idle [deep]`.
- On rtx24, `ec_ignore_wake_status` therefore returns the WARN, which is a permanent state on
  the target.

**Fix:** state the tradeoff instead of the instruction. For example:

- `WARN … the lid can't wake the laptop; GRUB gives every kernel this command line, and
  Canonical's kernel (and "deep") wake 4–5 s into suspend without it (README, Known issues).
  Remove it only for the s2idle test in TODO.md`; or
- report OK/INFO while `mem_sleep` is `deep`, and WARN only when `[s2idle]` is selected.

Update the `t-ec-wake.sh` expectation to match. This is C-1, which holds.

### A-2 (Major): install.sh and check.sh are tested only by grepping their source; critical guards can be removed without a failing test

**Location:**

- `tests/t-steps.sh:314-348`, which uses `body`, `line_of` and `before`, all of which are greps;
- `tests/t-i2c-hid.sh:93-98`;
- `tests/t-build.sh:190-213`;
- no test runs `do_install`, `do_remove` or the body of `check.sh`.

**Requirement:** the contract's acceptance asks for "exhaustive tests for every changed
behaviour". `install.sh` and `check.sh` are the most changed behaviour in the diff.

**Evidence:** each mutant below ran in an isolated copy with `bash tests/run.sh`. Every listed
one **survived**, with the result `500 passed, 0 failed`.

| id | mutation | consequence on a real machine |
| --- | --- | --- |
| M12 | `apt_simulate install …` → `: apt_simulate install …` (install.sh:113) | The install never simulates. A transaction that removes Canonical's kernel goes ahead. The textual "simulates before it changes anything" test still passes, because it only finds the string. |
| M16 | `! secure_boot_enabled \|\| die` → `true \|\| die` | The Secure Boot refusal is gone, and the kernel won't boot. |
| M18 | `sha256sum --quiet -c SHA256SUMS` → `true` | Packages are no longer verified. |
| M08 | the same-version rebuild check (install.sh:84) → `true \|\|` | apt silently skips a rebuilt `.deb`. |
| M15 | `die "Ubuntu 26.04 only"` → `true` | The OS check is gone. |
| M01 | drop `[[ $fresh -eq 0 ]] \|\|` before `install_rollback` | A failed re-run purges an already-working kernel. |
| M02 | drop the dpkg-status check before `purge+=("$nvdkms")` | `--remove` asks apt to purge a package that is not installed. |
| M03 | always add `nvidia-dkms-620-open=…` to the install | Behaviour changes, untested. |
| M17 | drop `rm -rf "$STATE"` in `do_remove` | A stale record is left behind. |
| M34 | `grep -x "nvidia-dkms-[0-9]*-open"` → `"nvidia-dkms-.*"` | The record's validation is weakened. |
| M09 | check.sh: the DKMS fence check → `if true` | A missing fence is reported OK. |
| M10 | check.sh: drop the `updates/dkms` path condition | A non-DKMS module is reported as DKMS's. |
| M06, M26, M32 | build.sh: drop `dsc_check`; `KDEB_SOURCENAME=linux`; drop the `config-check` of `n1x.config` | The build gates are not exercised. M06 is mitigated by the hash pins and by `dpkg-source`'s own check. |

The 16 killed mutants (M04, M07, M11, M13, M14, M19, M20, M22–M25, M27, M29–M31, M33) were caught by:

- the unit tests of the libraries; and
- the textual order tests, but only where the mutation deleted or reordered the matched string.

M04 (deleting `update-initramfs` in `do_install`) was caught only incidentally, by
`t-i2c-hid`'s ordering test.

**Fix:**

1. Make the paths that `install.sh` hard-codes overridable, as the libraries already do:
   `STATE`, `GRUB_FILE`, `GRUB_CFG`, `/etc/os-release`, and the `EUID` check in
   `require_root`.
2. Add a `t-install-flow.sh` that runs `bash scripts/install.sh` and `--remove` end to end with
   `PATH` stand-ins for `apt-get`, `dpkg`, `dpkg-query`, `dpkg-deb`, `dkms`, `modinfo`,
   `mokutil`, `update-initramfs`, `update-grub` and `systemctl` that log their calls. Assert:
   - the call log for the happy path, a reinstall, an apt failure on a fresh install, and an
     apt failure on a reinstall;
   - Secure Boot on, a checksum mismatch and a simulation that would remove Canonical's
     kernel, each with no mutating call;
   - `--remove` with and without the record.
3. Do the same for `check.sh` with fake `/sys` and `/etc` roots.

The textual tests can then go.

### A-3 (Minor): the module-signature gate passes when it finds no `*.ko`

**Location:** `scripts/lib-build.sh:55-62` (`find "$1" -name '*.ko'`) and
`scripts/build.sh:119-120`.

**Requirement:** `build.sh` promises to refuse a build with unsigned modules (the rehearsal's
first fault: "8546 modules, 0 signed").

**Trigger:** Canonical's config has `CONFIG_MODULE_COMPRESS_ZSTD=y` (read on rtx24), and their
own packages ship 8546 `.ko.zst` files. `docs/rebase.md` re-pins Canonical's config on every
release. If a future config sets `CONFIG_MODULE_COMPRESS_ALL=y`, `modules_install` writes
`.ko.zst`. `find` then matches nothing, `UNSIGNED=0`, and the gate passes with every module
unchecked. The same happens if `bindeb-pkg` ever installs modules somewhere else under
`$MODULES`.

**Evidence:** a probe directory holding only an unsigned `a.ko.zst` gives
`unsigned_modules … | wc -l` → `0`. An empty directory also gives `0`.

**Fix:** count the modules checked and `die` when there are none, for example
`n=$(find "$MODULES" -name '*.ko*' ! -path '*/drivers/staging/*' | wc -l); [[ $n -gt 0 ]]`.
Also check compressed modules by decompressing their tail (`zstd -dcq` or `xz -dc`, as
`i2c_hid_has_retry` already does), or fail on any `*.ko.zst`. Add tests for both cases.

### A-4 (Minor): the initramfs rationale names an initramfs-tools hook that 26.04 does not run, and the NVIDIA-update advice omits it

**Location:**

- `scripts/install.sh:128`, a new comment: "(nvidia-kernel-common's hook)";
- `scripts/check.sh:64`, the same claim, pre-existing;
- `docs/install.md:113-115`.

**Requirement:** the rationale should be correct on Ubuntu 26.04, and the update procedure
should be complete.

**Evidence:** rtx24 uses **dracut** 110-11ubuntu0.1. `initramfs-tools` is not installed, and
`/usr/sbin/update-initramfs` is dracut's wrapper. `framebuffer-nvidia` is an initramfs-tools
hook (`/usr/share/initramfs-tools/hooks/`), and it copies only `updates/dkms/nvidia*`. So the
cited mechanism does not run on the target.

**Unverified:** whether dracut puts DKMS's nvidia modules into the initramfs at all. Without
root I could not read the initrd, which is mode 600.

**Consequence:**

- **If dracut does not include them:** the comments are wrong, and `check.sh`'s "initramfs holds
  another" FAIL text points at the wrong cause.
- **If dracut does include them:** an NVIDIA update through `apt full-upgrade` rebuilds DKMS for
  our kernel. The dracut wrapper's deferred `update-initramfs -u` then regenerates only the
  highest-versioned kernel. Once Canonical's next ABI is installed, that is theirs, so our
  initramfs keeps the old `nvidia.ko` and conflicts with the new user space. `docs/install.md`
  tells users to re-run `install.sh` after an NVIDIA update, which does `update-initramfs -u -k
  all`, but it gives only the persistenced override as the reason, so a user may skip it.

**Fix:** check `lsinitrd /boot/initrd.img-7.0.0-2027.28-n1x1 | grep nvidia` on rtx24 after the
first install. Correct the comments to name dracut's behaviour. In `docs/install.md` (Updates),
state that re-running `install.sh` also refreshes every initramfs, including ours.

### A-5 (Nit): an unwrapped line in docs/install.md

**Location:** `docs/install.md:104`.

The line "`off (`dkms unbuild`), which the kernel's removal doesn't (see Updates). It warns if it
removed the running kernel: reboot then. It also`" is about 150 columns long. The rest of the
file wraps at about 96. Rewrap it.

### A-6 (Minor, cross-cutting, slice B's file): over the 300-line repository rule

**Location:** `docs/ec-s2idle-wake.md` (332 lines, new in this diff). README.md has 302 lines.

**Requirement:** the contract's acceptance says files stay under about 300 lines and that larger
ones are split logically.

**Evidence:** `git ls-files | grep -v -e '^patches/' -e '^tests/fixtures/' | xargs wc -l`.
Everything in slice A is under 300; the largest is `tests/t-build.sh` at 269 lines. The older
`docs/reviews/*` and `LICENSE` are historical or exempt.

**Fix:** split `ec-s2idle-wake.md`, for example by moving the test procedure ("Watching it
decide" onward) into its own file. Reviewer B owns this file.

## Severity Summary

- **Critical:** none.
- **Major:**
  - A-1: `scripts/lib-ec-wake.sh:19` (and `check.sh:96-98`);
  - A-2: `tests/t-steps.sh:314-348`, `tests/t-build.sh:190-213`, `scripts/install.sh`,
    `scripts/check.sh`.
- **Minor:**
  - A-3: `scripts/lib-build.sh:55-62`, `scripts/build.sh:119-120`;
  - A-4: `scripts/install.sh:128`, `scripts/check.sh:64`, `docs/install.md:113-115`;
  - A-6: `docs/ec-s2idle-wake.md`.
- **Nit:** A-5: `docs/install.md:104`.

## Prior Finding Resolutions

Not applicable: this is round 1 for this PR.

## What's Done Well

- `apt_simulate` and `apt_sim_check` check the actual transaction before any change. The tests
  cover every Canonical package name rtx24 has, in both remove and change form.
- The DKMS fence:
  - it is written before `nvidia-dkms-620-open` is installed;
  - it refuses a foreign `/etc/dkms/nvidia.conf`;
  - its test re-reads it the way DKMS's `safe_source` does;
  - the rehearsal shows DKMS 3.2.2 honouring it for Canonical's kernel.
- `dsc_check` plus `unpack_source` plus `reconstruct`. The rehearsal's two build faults (no
  module signatures after `dpkg-source -x`, and SIGPIPE in `grep -q`) each became a guard with a
  regression test.
- The GRUB ordering test uses GRUB's own `version_sort` through 10_linux's exact pipeline,
  including `.old` handling and `GRUB_FLAVOUR_ORDER`, rather than an approximation. It holds on
  2.14.
- The `--remove` cleanup of `arm64`-arch DKMS builds, which DKMS's own `kernel_prerm` misses.
  It was found in the rehearsal and fixed with a test.
- The rehearsal document says plainly what it did not cover: boot, the `mokutil` path, and the
  fallback `dkms install` that came after the runs.
