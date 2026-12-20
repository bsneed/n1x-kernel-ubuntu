# Review: NVIDIA 0009 on the rc5 base, round 2 (re-review of the round-1 resolutions)

Prior reports: [review-A](2026-12-19-nvidia-0009-review-A.md),
[review-B](2026-12-19-nvidia-0009-review-B.md); resolutions:
[initial-resolutions](2026-12-19-nvidia-0009-initial-resolutions.md), and the rehearsal's
["Review round 1: re-run"](../rehearsal/2026-12-19-nvidia-0009.md#review-round-1-re-run).

## Summary

`642c0fe..1ae5b06` resolves every round-1 item: A-01, A-02, B-01..B-09 and T-01 are fixed, and
the C-01 rebuttal holds. I checked each one in a chroot or a test run on a package I built from
`1ae5b06`, not by reading the builder's evidence. The main one, A-01, is closed:
- reviewer A's P6 (a failing `n1x2` over an installed `n1x1`) now leaves the kernel on Ubuntu's
  620.85.02, with the package `ii` and every later apt run at exit 0;
- `install.sh` stops with a clear note, and `check.sh` FAILs 0009;
- a failing reinstall at the same version and an unpack failure (old `postinst abort-upgrade`)
  also behave.

The new fence, which keeps Ubuntu's off a kernel only where ours is the active build, matches its
documented rule in all 896 states tried. Real dkms 3.2.2 refuses Ubuntu's build with exit 77 where
ours is active. All 21 mutants of the new code are killed. The gate passes.

"Warn and exit 0" is consistent with N3 and with `check.sh`, and I accept it. One residue is
**R2-01 (Minor)**: when Ubuntu's build fails too, the hook reports success, and its warning does
not say that the kernel now boots without a display driver. `docs/install.md` says it "boots with
a driver". Three nits: **R2-02** (a refused step-aside is reported as a build failure),
**R2-03** (`install.md` cites "N3") and **R2-04** (rebase.md's NVIDIA steps lose the checkout:
`$R` is never set, and step 1 `cd`s away).

## Scope and Evidence

- **Date / description:** 2026-12-19, round 2 of run rc5-nvidia-usbc-dp-1. It verifies the
  round-1 resolutions and reviews the surfaces they changed.
- **Reviewed commit:** `1ae5b065b51b7db72823a04c148882a22a621d00`. Range
  `642c0fe5..1ae5b065` (`git diff 642c0fe 1ae5b06`: 27 files, +786/−296). `642c0fe` only added
  the round-1 reports; round 1 reviewed `5a1a001`. PR #9 is a draft, base
  `bsneed/canonical-rc5-base` (`9cfb2ab`), and its head is `1ae5b06` (`gh pr view 9`).
- **Source state:** the worktree was clean (`git status` empty) before this report was written,
  and no uncommitted input is included. Every run used `git clone` of the checkout at `1ae5b06`
  in scratch (`R2/src`), never the shared checkout. The chroots bound that clone read-only as
  `/repo`.
- **Contract:** the owner's brief (N3, N5, B2, B3, 300 lines, no AI attribution). Our packaging,
  scripts, tests and docs are in scope. NVIDIA's source and 0009's design are not.
- **Independence:** I read the resolutions file at the start, before my own pass, so this review
  is not blind to the builder's claims. I did not rely on them: each verdict below rests on a run
  of mine against `1ae5b06`. The builder's chroot runs used packages built from its working tree
  (`SOURCE` `w2-working-tree`). Mine record `commit 1ae5b065…` (`s1-deb-source.txt`).

### Commands and results

| Check | Result |
| --- | --- |
| `bash tests/run.sh`, TMPDIR in scratch, W1's shellcheck 0.11.0 on PATH | `2541 passed, 0 failed, 1 skipped` (the `.dsc`), exit 0. Matches the resolutions file. |
| CI's list (`.github/workflows/build.yml`): `shellcheck scripts/*.sh tests/*.sh nvidia-dkms/{postinst,prerm,postrm,kernel-postinst,kernel-prerm}` | exit 0 |
| `bash -n` on the same list; `dash -n` and `shellcheck -s sh` on the five package scripts | clean |
| T-01: `tests/run.sh` with `TMPDIR=…/x/sub/../../tmp/dd` | `1ae5b06`: 2541/0/1. `5a1a001`: 2481 passed, 9 failed (all `t-build-flow`/nvidia path checks). |
| CI on PR #9 at `1ae5b06` (`gh pr checks 9`) | `lint` pass (both runs). `debs` skipped. |
| 300-line rule (`git ls-files`, minus patches, fixtures, reviews) | largest: README.md 301, ec-s2idle-wake.md 298, rehearsal 292, harness.c 290, rebase.md 289. New files: lib-nvidia-pkg.sh 105, t-nvidia-hook.sh 101, rebase-r8152.md 52, kernel-prerm 19. |
| AI attribution (commit message, `git diff` added lines) | none |
| C-01: `dpkg-deb -I` of `n1x-kernel-ubuntu-rc5/out/linux-{headers,image}-7.0.0-2027.28-n1x1*.deb` (read-only) | headers: `control` and `md5sums` only, no `Depends`. They ship `/lib/modules/K/build -> /usr/src/linux-headers-K`. Image: `preinst`, `postinst`, `prerm`, `postrm`, no `Depends`. Its postinst and prerm run `run-parts … /etc/kernel/X.d /usr/share/kernel/X.d` (one run-parts, both directories, no `--exit-on-error`). |

### Chroot probes

Each probe ran on a fresh `unshare --map-auto --map-root-user cp -a` copy, with my own runner
(`R2/bin/enter.sh`: repo and `W1/share` read-only). **S1** is W1's `rtx0` (PR #8's state)
after `install.sh --debs` with our `1ae5b06` package 620.85.02-n1x1. In S1, ours is
`installed` and active, `nvidia-drm` is `CED9B3E…`, and check.sh has 10 OK and 1 FAIL
(`nvidia-smi`, no GPU) with `OK NVIDIA 620.85.02 with patches/nvidia/0009`. The failing builds
are our package from `1ae5b06` with `false` before DKMS's `make`. Logs are in `R2/share/out/`.

| ID | Start | Action | Result |
| --- | --- | --- | --- |
| P6r | S1 | `install.sh --debs` with a failing 620.85.02-**n1x2** | Old prerm removes n1x1, and the n1x2 build fails (exit 10). The hook warns "…failed on 7.0.0-2027.28-n1x1 (exit 10; …/make.log). Once that is fixed: sudo /usr/share/kernel/postinst.d/dkms-n1x-nvidia …". It then installs Ubuntu's 620.85.02 (`nvidia-drm` `B31114D…`, link → `620.85.02/…/arm64`). n1x2 is `ii`, `dpkg --audit` exit 0, `apt-get install -f` and `dpkg --configure -a` exit 0. `install.sh` exits 1: "…stays installed with Ubuntu's NVIDIA driver nvidia/620.85.02, without patches/nvidia/0009…". check.sh: `FAIL … DKMS's nvidia for … is 620.85.02, not ours: patches/nvidia/0009 is not applied`. The hook run by hand still fails, exits 0 and keeps Ubuntu's. |
| P6r+bump | P6r | W1's fake 620.85.03 repository, `apt-get -y full-upgrade` | 17 upgraded, 1 new, exit 0, `apt-mark showhold` empty. Ubuntu's 620.85.03 is installed for our kernel, and n1x2 is `added`. check.sh: `WARN patches/nvidia/0009 is not applied: the NVIDIA user space is 620.85.03 … Rebuild it: docs/rebase.md`. |
| P6r+remove | P6r+bump | `install.sh --remove` | exit 0. "dkms-n1x-nvidia: removing nvidia/620.85.03 (arm64)" in the kernel's prerm. `dkms status` empty, `/etc/dkms/nvidia.conf` gone. |
| reinst | S1 | `dpkg -i` of a failing 620.85.02-**n1x1** over the good n1x1 (same version) | `dpkg -i` exit 0. The kernel gets Ubuntu's 620.85.02 (`B31114D…`), and n1x1 is `ii` and `added`. check.sh FAILs 0009 as in P6r. |
| unpack | S1 | `dpkg -i` of n1x2 plus `/usr/sbin/dkms` (a file of package `dkms`) | Old prerm removes n1x1 ("Deleting module … completely"), then "trying to overwrite '/usr/sbin/dkms'". The old postinst `abort-upgrade` re-adds and rebuilds n1x1, which ends `installed`, active, `CED9B3E…`. `dpkg -i` exit 1, n1x1 `ii`, `dpkg --audit` exit 0, check.sh `OK … 0009`. |
| both | S1, `/usr/bin/make` failing | `dpkg -i` of the good n1x1, then purge the kernel and `apt-get install ./image ./headers` | **R2-01.** Both runs exit 0 with "WARNING: nvidia/620.85.02 did not install for … either (exit 10): no NVIDIA driver for …". `modinfo nvidia` finds nothing. check.sh reports 4 FAIL. |
| c01 | S1 | (1) `apt-get install --reinstall ./image` | Kernel prerm `upgrade`: "removing nvidia/620.85.02-n1x1 (arm64)". DKMS's autoinstall skips (BUILD_EXCLUSIVE, aarch64), and our hook rebuilds ours: `installed`, active. |
| | | (2) `apt-get purge` image and headers (A-02) | "removing nvidia/620.85.02-n1x1 (arm64)", exit 0. `/lib/modules/K` and `/var/lib/dkms/nvidia/*/K` are gone, and only `nvidia/620.85.02-n1x1: added` is left. |
| | | (3) `apt-get install ./image ./headers`, one run | apt unpacks the headers (log line 16), then unpacks and configures the image (19, 20), and configures the headers after it (44). Ours is `installed`, active. |
| | | (4) `dpkg -i image headers` (image first) | Both unpack, then the image configures, then the headers. Ours is `installed`. |
| | | (5) image, then headers, in two apt runs | The image's hook prints "no headers for …; install linux-headers-…, then run sudo /usr/share/kernel/postinst.d/dkms-n1x-nvidia …". The headers' run builds nothing: `nvidia/620.85.02-n1x1: added`, no build. |
| fence-real | S1 | `dkms build -m nvidia -v 620.85.02` on our kernel (arm64, aarch64) and on Canonical's | All three exit 77 (BUILD_EXCLUSIVE), and ours stays installed. |

### Other attacks attempted

- **Fence matrix** (`R2/bin/fence.sh`). I sourced `1ae5b06`'s `nvidia_dkms_conf_text` as dkms
  3.2.2's `read_conf` does: bash, with `module_version`, `kernelver`, `arch` and `dkms_tree` set
  (dkms 3.2.2: `read_conf` 593-608 makes `kernelver` and `arch` locals and sources
  `/etc/dkms/<module>.conf` after dkms.conf, 629-639; `dkms_tree` is a global, 3157; the active link
  is relative, `ln -s "$module_version/$kernelver/$arch"`, 1761). The matrix covered:
  - 2 kernels × 2 Ubuntu versions;
  - 7 link states: none; ours n1x1 or n1x2; Ubuntu's .02 or .03; ours of .03; dangling;
  - our source present or absent × 8 `nvidia-kernel-common-620` states (`ii`, `iU`, `iF` with an
    epoch, `hi`, `iH`, `rc`, `ii` 620.85.03, `dpkg-query` failing);
  - both architectures.

  That is 896 cases, with **0 mismatches** against the rule "excluded iff not an n1x kernel, or
  the arm64 link is ours of the same upstream version, with its source in `/usr/src` and the user
  space at that version". (My first run had 8 "mismatches" from a typo in my own rule for the
  dangling link, `n1x1` and not `620.85.02-n1x1`. I fixed the rule, not the input.) With
  `dkms_tree` unset, the fence uses `NVIDIA_DKMS_TREE`.
- **Mutants** (`R2/bin/mutants.sh`). Each ran on its own copy of the `1ae5b06` clone, with the
  full suite and shellcheck on PATH; each sed was checked to have changed the file. The baseline
  is 2541/0. **All 21 were killed:**

  | ID | Mutation | Failed | First failing check |
  | --- | --- | --- | --- |
  | F1 | fence reads `kernel-K-aarch64` | 5 | Ubuntu's steps aside where ours is active (arm64) |
  | F2 | fence without the our-source test | 3 | without our source, Ubuntu's builds |
  | F3 | fence without the user-space test | 4 | Ubuntu's builds while the user space is not 620.85.02 |
  | H1 | hook: a failure (not 77) exits 0 at once, no fallback | 11 | ours fails: warns …, Ubuntu's |
  | H2 | hook: a failure exits 1 | 6 | ours fails on a kernel with no driver: Ubuntu's |
  | H3 | hook: a refused step-aside ignored | 1 | Ubuntu's won't step aside: ours not installed over it |
  | H4 | hook: no "keeps the build it has" branch | 5 | ours built but not for this user space |
  | H5 | hook: `grep -v -n1x` dropped (B-03's M07) | 6 | ours skipped, Ubuntu's of the same version below it |
  | H6 | hook: warns on a fenced 77 | 1 | … which skips too (fenced): no warning |
  | P1 | postinst on `configure` only | 4 | abort-upgrade: adds ours back |
  | R1 | kernel-prerm: arm64 builds only | 3 | rmhook: any version and architecture |
  | R2 | kernel-prerm does nothing | 4 | rmhook: any version and architecture |
  | B1 | `nvidia-dkms.sh` doesn't package the prerm hook | 1 | the kernel prerm hook, executable, filled in |
  | C1 | check.sh counts every state (B-04's M19) | 2 | built, not installed: 0009's line fails |
  | U1 | prerm without `--all` (B-05's M12) | 6 | prerm: removes … (--all) |
  | D1 | `PATCH_MATCH[0]='^(9\.9)'` (B-02's M04) | 2 | dkms.conf: … are Ubuntu's |
  | D2 | `DEST_MODULE_LOCATION=/nowhere` (B-02's M05) | 1 | dkms.conf: … are Ubuntu's |
  | D3 | test build skips the dma patch (B-02's M30) | 4, then run.sh stops | build: unpacks, patches, … packages NVIDIA |
  | I1 | install.sh's non-fresh dies without `nvidia_left_note` | 3 | re-run, apt fails: … keeps ours |
  | I2 | install.sh rolls back an installed kernel | 2 | re-run, NVIDIA doesn't build: … no driver now |
  | L1 | `nvidia_left_note`'s ours/Ubuntu's branches swapped | 1 | re-run, apt fails: … keeps ours |

  Each mutant was caught by an ordinary example test; no property-based tests are involved.
- **Hook order.** `/etc/kernel/postinst.d` in rtx0 holds `dkms`, `initramfs-tools`,
  `xx-update-initrd-links` and `zz-update-grub`. The image runs them and
  `/usr/share/kernel/postinst.d` in one `run-parts`, so our hook runs after DKMS's and before
  `zz-update-grub`, and its exit status doesn't stop update-grub (no `--exit-on-error`).
  `zz-update-grub` exits early in a container, so GRUB was not regenerated in the chroot. The
  GRUB effect in R2-01 is from reading the hooks.

## Checklist Results

### 1. Panic & Crash Paths
No issues found. I traced `set -e` through `kernel-postinst`:
- every `dkms` call is guarded (`|| rc=$?`, `|| true`, `|| src=$?`);
- the step-aside `while` runs in a pipeline whose status is captured (`done || rc=$?`);
- `s=$(… | tail -1) || s=` cannot fail.

So the hook exits 0 on every path past its guards. The H1/H2 mutants and P6r, reinst and both
confirm it. `kernel-prerm` has no `set -e` and ends in `exit 0`. `postinst` can still fail on
`dkms add`, which is correct: the package is unusable then.

### 2. Concurrency & Thread Safety
Not applicable: the scripts run under dpkg's lock. The one ordering question is the fence read
while the link changes, and dkms re-reads the conf per build.

### 3. Resource Management
No issues found. A-02 is fixed: c01(2) leaves nothing in `/lib/modules/K` or DKMS's tree. P6r's
`--remove` leaves `dkms status` empty. The kernel reinstall unbuilds and rebuilds (c01(1)). The
fallback leaves our failed version `added`, and the next upgrade's prerm removes it (it removes
any version `dkms status -v` lists).

### 4. Error Handling & System Boundaries
R2-01, R2-02. Otherwise the new messages carry the failing exit status, the `make.log` path,
the retry command and what the kernel runs now. The C-01 two-run case prints the command.

### 5. Input Validation & Security
No issues found. The hooks act only on kernels matching the n1x release pattern; the tests pass
the 7.3 release, a `-dbg` flavour and Canonical's kernel. The new capabilities are a prerm hook
calling `dkms unbuild` and a fence `readlink` under DKMS's own tree. Both are scoped to module
`nvidia` and n1x kernels. There are no new dependencies, and `control` still names no NVIDIA
package. Nothing pins or holds: `showhold` was empty after the bump.

### 6. Semantic Correctness
R2-01 (a doc claim and an understated warning). Otherwise:
- the fence matches its doc in every case tried;
- `check.sh`'s verdict is consistent with every probe end state: FAIL 0009 in the fallback, WARN
  "Rebuild it" after a user-space move, OK after the unpack failure;
- B-07's rewordings now match the code.

### 7. Architecture & Design
No issues found. The fallback lives in the hook, which already owned "which nvidia build a
kernel gets". The fence's new condition reads DKMS's own active link, not a parallel record. The
prerm hook mirrors the postinst one and is packaged by the same loop. `install.sh` keeps PR #8's
fresh-install rollback (`t-install-flow`, mutant I2).

### 8. Test Quality
No issues found in the new tests:
- `lib-nvidia-pkg.sh`'s dkms stand-in models dkms 3.2.2's `--all`/`-k`/`-a`, "no `-k` = running
  kernel" and a refused `build`;
- `t-nvidia-pkg.sh` runs the dpkg sequences (old prerm upgrade, new postinst configure, retry,
  abort-upgrade);
- the dkms.conf check is against a verbatim fixture of Ubuntu's.

All 21 mutants are killed. Two notes, not findings:
- t-nvidia-hook.sh:75-77 enshrines R2-02's message ("failed on … (exit 1; ");
- under mutant D3, `tests/run.sh` stops after 4 FAILs without its summary line (a `dpkg-deb`
  error in `t-build-flow`). That is still a failing run, but later checks did not run.

### 9. Code Organization
R2-03, R2-04 (docs). The r8152 section moved to `docs/rebase-r8152.md` verbatim, apart from its
link wording and the "Reverse 0" cross-reference, which exists at rebase.md:150.

## New findings

### R2-01 (Minor): with Ubuntu's build failing too, the hook reports success, and neither it nor install.md says the kernel boots without a display driver

**Where:**
- `nvidia-dkms/kernel-postinst:60,68,69` (the three "no NVIDIA driver for K" warnings, then
  `exit 0` at :71);
- `docs/install.md:59-61` ("gives the kernel Ubuntu's newest (or keeps the build it has), so
  the kernel boots with a driver, without 0009").

**Requirement:**
- N3: "our kernel must still boot with a matching NVIDIA driver";
- the round-2 brief: "warn and exit 0" must not hide a failure the user must see;
- category 6: docs must match behaviour.

**Scenario (reproduced, probe "both").** A common-mode build failure makes ours and Ubuntu's
both fail: a full `/var`, a broken compiler, or headers that don't build. Then:
1. A by-hand install of an n1x kernel (`apt-get install ./linux-image… ./linux-headers…`, the
   "without install.sh" path README and install.md describe), or a reinstall of our package,
   exits **0**.
2. The kernel has no `nvidia` module (`modinfo: ERROR: Module nvidia not found`).
3. The only signal is `dkms-n1x-nvidia: WARNING: nvidia/620.85.02 did not install for
   7.0.0-2027.28-n1x1 either (exit 10): no NVIDIA driver for 7.0.0-2027.28-n1x1`.

On the laptop, `zz-update-grub` runs in the same `run-parts`, whatever our hook returns, and the
n1x kernel sorts first, so GRUB boots it by default. The N1x has no other display driver (as
install.sh's own rollback message says), so the next boot is blind. `check.sh` would FAIL, but it
can't be run from that boot without a display.

**Why it is not a policy finding.** I agree with the resolution's argument. Exiting non-zero
changes nothing about GRUB (run-parts continues). It only adds a half-configured package that
fails every later apt run, which N3 rules out. `install.sh` is unaffected: `nvidia_for_release`
catches the state, and `nvidia_left_note` says exactly this. The residue is that the by-hand path
gets a warning that understates the impact, and install.md says the kernel "boots with a driver"
when it may not.

**Fix:** keep `exit 0`. In the three no-driver warnings, give the consequence and the way out, as
`nvidia_left_note` does: "… so it boots without a display driver; GRUB boots it by default if it
is the newest kernel. Boot Canonical's kernel from GRUB's Advanced options until this is fixed".
In install.md, write "so the kernel boots with a driver, without 0009, if Ubuntu's builds; if that
fails too, it has none, and the hook says so". A hook test on the no-driver lines (t-nvidia-hook.sh
:45-49, :62-69) already exists to extend.

### R2-02 (Nit): a refused step-aside is reported as a failed build, pointing at make.log

**Where:** `nvidia-dkms/kernel-postinst:41-42,51`; asserted by `tests/t-nvidia-hook.sh:74-77`.

When ours builds but another build's `dkms unbuild` fails, the loop exits 1. The hook then warns
"nvidia/620.85.02-n1x1, with … patches/nvidia, failed on K (exit 1; …/build/make.log)", but the
build succeeded and make.log shows success. The warning sends the user to the wrong log.

**Fix:** set `why` to say which build didn't step aside (the `echo` before the unbuild already
names it) and don't mention make.log on that path; adjust the test's expected text.

### R2-03 (Nit): docs/install.md cites "N3", a label of the review contract

**Where:** `docs/install.md:62-63` ("and N3 (nothing of ours may block Ubuntu's upgrades) rules
that out"). No file in the repository defines N3 (`grep -rn '\bN3\b'` finds only this line).

**Fix:** drop the label and keep the parenthesis: "and nothing of ours may block Ubuntu's
upgrades".

### R2-04 (Nit): rebase.md's NVIDIA steps leave the checkout and never set `$R`

**Where:** `docs/rebase.md:251` (`mkdir ~/n1x-nvidia-$NV && cd ~/n1x-nvidia-$NV`), `:260-262`
("In the checkout (`R`, below)" and `<$R/patches/nvidia/0009-…`), `:274-284` (step 4's
`bash tests/run.sh` and `bash scripts/nvidia-dkms.sh`, relative paths).

**Problem (by inspection):** `R` is assigned nowhere in rebase.md, so step 3's `patch` reads
`/patches/nvidia/…`. Followed literally from step 1's `cd`, step 4's relative commands run in
`~/n1x-nvidia-$NV` and fail with "No such file or directory". B-01 asked for a runnable
procedure. Its three points are fixed; this one is new with the rewrite.

**Fix:** start step 1 with `R=$(pwd)  # the checkout`, and start step 4 with `cd "$R"`.

## Round-1 verdicts

| ID | Severity | Verdict | Evidence |
| --- | --- | --- | --- |
| A-01 | Major | **Verified fixed** | P6r, reinst, unpack and P6r+bump (above); mutants F1-F3, H1-H6, P1, I1, I2, L1 killed. Failing n1x2 or n1x1: Ubuntu's driver, `ii`, apt exit 0, `install.sh` exit 1 with the note, check.sh FAIL 0009. Unpack failure: abort-upgrade restores n1x1. The fence lets Ubuntu's build only where ours is not active (896-case matrix, real dkms 77 in S1). Residue: R2-01. |
| A-02 | Minor | **Verified fixed** | c01(2): the purge leaves nothing, and the hook says so. c01(1): a kernel reinstall rebuilds ours. P6r+remove: the hook takes Ubuntu's 620.85.03 off too. Mutants R1, R2, B1 killed. The docs dropped the manual `dkms unbuild` (README:263-268, install.md Updates, rebase.md §7). |
| C-01 | question | **Rebuttal accepted** | The headers deb has no maintainer scripts and no `Depends`, and carries `/lib/modules/K/build`. Only the image's postinst runs hooks, and only the headers' unpack matters. c01(3): in one `apt-get install` the headers configure *after* the image (log lines 20, 44), yet ours is installed, because they were unpacked first (16). Same for `dpkg -i image headers`. Two runs build nothing and the hook prints the command (c01(5)), as `docs/install.md:71-73` documents. |
| B-01 | Minor | **Verified fixed** | rebase.md:235-289: download first, outside the checkout, with NVIDIA's `.sha256sum`; Ubuntu's real paths (`debian/dkms_nvidia_open.conf`, `debian/open-kernel/patches/`); commit before the build; `--tarball` with the outside path. `nvidia-dkms.sh` deletes the previous `${PKG}_*.deb` from `out/`, so `n1x_nvidia_deb` finds one. New nit: R2-04. |
| B-02 | Minor | **Verified fixed** | t-nvidia-pkg.sh compares dkms.conf with the verbatim fixture. Mutants D1 (M04), D2 (M05) and D3 (M30) are killed. |
| B-03 | Minor | **Verified fixed** | t-nvidia-hook.sh:38-41. Mutant H5 (M07) is killed (6 failures). |
| B-04 | Minor | **Verified fixed** | t-check-flow.sh asserts the 0009 FAIL line for built-not-installed and for ours-built, Ubuntu's-installed. Mutant C1 (M19) is killed. |
| B-05 | Minor | **Verified fixed** | The stand-in logs `--all` and models no-`-k` as the running kernel. Mutant U1 (M12) is killed (6 failures). |
| B-06 | Minor | **Verified fixed** | `tests/t-bump-flow.sh` covers (i) a re-run after the bump (installs neither NVIDIA package, DKMS unchanged, warns) and (ii) 620.85.03-n1x1 over 620.85.02-n1x1, and a re-run. I read it, and it passes. lib-flow's apt stand-in now runs the old prerm on a version change. I didn't write a mutant for these two cases specifically. |
| B-07 | Nit | **Verified fixed** | install.md:45-46 and :58 now match the fence and the hook (the fence matrix and t-nvidia-hook). |
| B-08 | Nit | **Verified fixed** | patches/nvidia/README.md:27 reads "Not in 620.85.02. Applies on top of 0005 (and in order with 0004–0006)." I did not re-run the patch application; round-1 B's evidence stands. |
| B-09 | Nit | **Verified fixed** | rebase.md is 289 lines and README.md 301 (was 313 and 305), within "~300". The r8152 section moved verbatim (diffed). |
| T-01 | note | **Verified fixed** | run.sh:19 `realpath`. With a `..` TMPDIR, `1ae5b06` gives 2541/0, and `5a1a001` gives 2481/9. |

No round-1 item is unresolved. The new findings R2-01..R2-04 are open.

## Severity Summary

| Severity | Findings |
| --- | --- |
| Critical | none |
| Major | none |
| Minor | R2-01: `nvidia-dkms/kernel-postinst:60,68,69,71`, `docs/install.md:59-61` |
| Nit | R2-02: `nvidia-dkms/kernel-postinst:41-42,51`, `tests/t-nvidia-hook.sh:74-77`; R2-03: `docs/install.md:62-63`; R2-04: `docs/rebase.md:251,260-262,274-284` |

## Verified clean

- The gate: tests (2541/0/1), CI's shellcheck list with kernel-prerm added in both steps,
  `bash -n`, `dash -n` and `shellcheck -s sh`. CI lint passes on PR #9 at `1ae5b06`.
- The kernel-postinst fallback on every failure path I could reach: build failure, install
  failure, refused step-aside, Ubuntu's fenced by an old conf, Ubuntu's failing, nothing else
  in DKMS. Tests and mutants cover each, and P6r and reinst confirm them for real.
- The fence's active-build condition against dkms 3.2.2 (`$kernelver`, `$arch`, `$dkms_tree`,
  the relative `kernel-K-arm64` link) and every dpkg state of the user space I tried. Real
  dkms refuses Ubuntu's where ours is active and lets it build where ours is not (P6r).
- postinst on `abort-upgrade` after an unpack failure (real dpkg). `abort-remove` and
  `abort-deconfigure` are covered by tests only.
- kernel-prerm and its packaging: mode 755 and `@…@` filled in (`t-build-flow`, B1). It runs in
  the image's prerm on purge and on reinstall (`upgrade`), and the reinstall's postinst rebuilds.
- install.sh's non-fresh failure path: it keeps the kernel, names its driver (Ubuntu's, ours from
  before, or none) and stops before initramfs and GRUB. The fresh path still rolls back.
- N3 after a fallback: the 620.85.03 bump installs with no holds, and the kernel gets Ubuntu's
  .03. check.sh WARNs "Rebuild it: docs/rebase.md" and the rebuild procedure is in rebase.md.
  `--remove` from there exits 0 and leaves nothing.
- Canonical's kernel: no DKMS build for it in any probe (fence-real exit 77), and the hooks
  skip it.
- The moved docs (`rebase-r8152.md`) and their links. No AI attribution. No file above ~300
  lines.

## Not verified

- Hardware: a boot of either driver, DP-N connectors, nvidia-smi (rtx24 not used).
- `zz-update-grub` and GRUB's default after a hook run. The hook exits in a container, so R2-01's
  GRUB consequence is from reading the hooks and run-parts, not a run.
- A real Ubuntu 620.85.03 or revision bump. W1's fake re-versions 620.85.02.
- `abort-remove` and `abort-deconfigure` with real dpkg (unit tests only).
- Upgrading from a `5a1a001`-built package: its postinst has no `abort-upgrade`, so an unpack
  failure on the way to `1ae5b06` would leave nothing built. That package was never released, so
  I did not probe it.
- `build.sh` end to end, and the `debs` CI job (skipped).

## What's Done Well

- The fallback reuses DKMS's own active link as the fact the fence decides on, so "ours is the
  kernel's driver" has one source of truth.
- The hook's messages name the exit status, the log, the exact retry command and what the kernel
  runs instead. install.sh's `nvidia_left_note` distinguishes the three end states.
- The dkms stand-in now models the dkms 3.2.2 behaviours the code relies on (`--all`, running
  kernel without `-k`, a refused rebuild), and the tests run the dpkg sequences.
- Every round-1 mutant that survived is now killed, and so is every mutant of the new code I
  wrote.

## Scratch

All under `/home/bsneed/work/n1x-scratch/rc5-nvidia-usbc-dp/R2/` (1.6 MB, text only):
- `bin/`: `enter.sh`, `gate.sh`, `mkdeb.sh`, `setup.sh`, `s1.sh`, `probe.sh`, `fence.sh`,
  `mutants.sh`, `t01.sh`, `waitdone.sh`;
- `out/`: gate logs, `mutants.txt`, `mut-*.log` and `mut-*.diff`, the deb build logs;
- `share/out/`: every probe's logs, state and check.sh output, plus `fence.txt`, `t01.txt` and
  `s1-fence-real.txt`;
- `ctl/img/`: the kernel image's maintainer scripts.

The chroot copies (S1 and the five probes), the clones, the debs and the temporary trees are
deleted. Nothing under W1/, R1A/ or W2/ was modified. In the checkout I wrote only this report;
there were no git writes.
