# Review B, round 1: tests, docs and rehearsal of NVIDIA 0009 on the rc5 base

## Summary

The commit brings `patches/nvidia/0009` (USB-C outputs reported as DisplayPort) to NVIDIA
620.85.02. It ships it as `n1x-nvidia-dkms-620-open`, a DKMS package for the n1x kernels only.
When Ubuntu moves the 620 user space, DKMS falls back to Ubuntu's stock `nvidia-dkms-620-open`.

This slice covers the tests, the docs, the rehearsal, N4's per-patch table and 0009's rebase
delta. They hold up well:

- **0009.** It is taken exactly. The two files it touches are byte-identical in 620.85.02 to the
  patch's pre-images, so "Checked against 620.85.02: unchanged" is literally true.
- **N4 table.** Every claim is right, by my own dry runs on NVIDIA's tarball.
- **Rehearsal.** Its quoted outputs match the logs and chroot states. The package it rehearsed
  has the same contents as one built from 5a1a001; only `SOURCE` differs.
- **Tests.** `tests/run.sh` passes (2490/0/1). 24 of 30 mutations of the changed scripts and
  packaging are caught.

No finding is critical or major. The most useful findings:

- **B-01 (minor).** The rebase.md NVIDIA procedure is not runnable as written. It names a
  nonexistent Ubuntu source path, and it downloads the tarball into the checkout. That makes the
  package record `<commit>-dirty` and makes the next `build.sh` refuse.
- **B-02 to B-06 (minor).** Five test gaps. Each lets a plausible defect pass `tests/run.sh`.
  For two of them (B-03, B-04) I showed by probe that the mutant gives the wrong outcome: no
  NVIDIA driver, or an `OK` for a module that is not installed.

## Scope and evidence

- **Review date:** 2026-12-19. Round 1, slice B (tests, docs, rehearsal) of run
  rc5-nvidia-usbc-dp-1.
- **Comparison:** base `9cfb2ab03879949e1f742ad8ac22bff2cae32ee2` (bsneed/canonical-rc5-base),
  head `5a1a001d6325ae33349adbb2ff5d4936b482be28` (bsneed/rc5-nvidia-usbc-dp, draft PR #9), range
  `9cfb2ab..5a1a001`.
  - The worktree `/home/bsneed/work/n1x-kernel-ubuntu-nvidia` was at the head, clean, with no
    staged, unstaged or untracked input.
  - This report is the only file I wrote in it. All runs used `git archive 5a1a001` copies under
    the R1B scratch.
- **Contract:** Brandon's brief (N1–N5, B1–B3), as quoted in the review request.
- **In scope:**
  - `tests/` (every changed or new file);
  - README.md, TODO.md, docs/install.md, docs/rebase.md, docs/nvidia-gb20b-suspend.md,
    docs/rehearsal/2026-12-19-nvidia-0009.md;
  - patches/nvidia/README.md, and 0009's header and note;
  - 0009's delta against its 620.73.04 version.
- **Out of scope (slice A):** the packaging and scripts as such. I read them to judge the tests
  and docs.
- NVIDIA's source and 0009's design were checked for correct taking only.

### Independence and context limits

- I recorded my findings before reading the builder's report
  (`rc5-nvidia-usbc-dp/W1b-report.md`) and design note (`W1-design-note.md`). I read both only
  after B-01 to B-09 were set; they changed no finding. The comparison is under "Builder's claims"
  below.
- Project memory was searched at the start. Two older memories disagree about whether 0007
  applies to 620.85.02. I did not rely on either and ran the dry runs myself.
- The commit message and PR body were not used as evidence.

### Commands and results

1. **Test suite.** `bash tests/run.sh` in a copy of 5a1a001, with `TMPDIR` in scratch:
   - without shellcheck: **2486 passed, 0 failed, 5 skipped** (4 shellcheck, 1 `.dsc`);
   - with W1's shellcheck 0.11.0 on `PATH`: **2490 passed, 0 failed, 1 skipped** (the absent
     `build/dl/*.dsc`). This matches the builder's figure.
2. **Lint.** `shellcheck scripts/*.sh tests/*.sh nvidia-dkms/{postinst,prerm,postrm,kernel-postinst}`
   (0.11.0): exit 0.
3. **B1 reproduced.** `SOURCE_DATE_EPOCH=<9cfb2ab's time> bash scripts/nvidia-dkms.sh --tarball
   W1/dl/nvidia-run/NVIDIA-kernel-module-source-620.85.02.tar.xz --out R1B/b1out --test-kernel
   <copy of W1/b1/hdr>/usr/src/linux-headers-7.0.0-2027.28-n1x1`:
   - exit 0 in 61 s, with `applied 0009-report-usb-c-connectors-as-displayport.patch`;
   - vermagic `7.0.0-2027.28-n1x1 SMP preempt mod_unload modversions aarch64`.
   - `diff -r` of the unpacked deb against the rehearsal's (`W1/share/debs-final`, SHA-256
     `baa6a077…`, as the rehearsal says) differs only in `SOURCE` and its md5sum line:
     `383478…` (my copy's commit) against `9cfb2ab…-dirty`.
4. **Source pin.**
   - `sha256sum` of the tarball is `536c6c2d…f9bd9b8`, as `sources` pins.
   - NVIDIA's published
     `…/NVIDIA-kernel-module-source-620.85.02.tar.xz.sha256sum` (fetched) gives the same.
   - The tarball's `kernel-open/` against rtx0's `/usr/src/nvidia-620.85.02` (Ubuntu's): identical
     apart from Ubuntu's `dkms.conf`, `patches/` and two `.o_binary`, and the tarball's
     `.gitignore`. This matches the `sources` comment.
5. **0009 (N1).**
   - `git hash-object` of 620.85.02's `kernel-open/nvidia-drm/nvidia-drm-connector.c` and
     `nvidia-drm-utils.c` gives `e5391930…` and `b14947f4…`, the patch's own `index` pre-images.
   - `patch --dry-run --fuzz=0` applies it with no offset.
   - The diff `9cfb2ab..5a1a001` of the patch adds only the note line. Author, date and message
     are kept.
6. **N4 dry runs** (`patch -p1 --dry-run --fuzz=0 -N`, each alone on the extracted 620.85.02
   tarball, plus `-R` to test for "already applied"):
   - 0003, 0004, 0005, 0006 and 0010 apply forward, and do not reverse;
   - 0007 alone fails (1 of 3 and 1 of 4 hunks). On a copy, 0005 then 0007 apply, as do
     0004–0007 in order, and the whole set 0003–0007, 0009, 0010 in order;
   - 0008 neither applies nor reverses. 620.85.02's `nvkms-kapi-sync.c:473-475` has
     `nvKmsKapiFree(cb)` under `NVOS_STATUS_ERROR_ALREADY_SIGNALLED`, which is the patch's fix
     without its comment.
   - 0010's premise:
     - `g_gpu_nvoc.c:963-966` binds `gpuIsPowerManagementUnsupported` to `_e661f0`
       (`return NV_TRUE`, `g_gpu_nvoc.h:5748`) only for "GH100 | GB100 | GB102 | GB110 | GB112 |
       GR100";
     - every other chip gets `_d69453` (`NV_FALSE`).
     - docs/nvidia-gb20b-suspend.md and the README table say exactly this.
7. **Ubuntu's 7.0 build fix.**
   - `nvidia-dkms/patches/ubuntu-7.0-dma-buf-invalidate-mappings.patch` against rtx0's
     `buildfix_kernel_7.0-dma_buf_invalidate_mappings.patch`, with paths and `index` lines
     normalised: only the three hunk headers differ (new line numbers).
   - Ours applies to the tarball at fuzz 0 with no offset. Ubuntu's needs offsets of 71 and 3.
   - Our `dkms.conf`'s MAKE line, module list, `DEST_MODULE_LOCATION` and `PATCH_MATCH` are
     Ubuntu's 620.85.02 `dkms.conf`'s.
8. **Mutation testing.**
   - 30 mutations of the changed scripts and packaging, each applied with `perl` to its own copy
     of the tree. Each mutation was checked to have changed the file, and then the whole
     `tests/run.sh` ran with shellcheck.
   - 24 were caught. The IDs, the mutations and the tests that caught them are listed under
     "Verified clean" below.
   - 6 survived: M04, M05, M07, M12, M19 and M30. They are behind B-02 to B-05.
9. **Survivor probes.** I added tests in further copies, for the original and for the M07 and
   M19 mutants:
   - P1 (hook, exit-77 path): DKMS has `nvidia/620.85.02: added` and `nvidia/620.85.02-n1x1:
     added`, and ours skips;
   - P3 (check.sh): ours only `built` on the running kernel.
   - Both distinguish the original from its mutant (B-03, B-04).
10. **Rehearsal against its evidence.** I compared each quoted output with `W1/share/rh/out/*`:
    the `r1-*`, `rb-*`, `rc-*`, `rn-*`, `rk-*`, `rkb-*`, `ro-*`, `rp-*` and `rr-*` logs, states
    and hash lists. Details are under "Verified clean".
11. **Real DKMS behaviour**, read from rtx0's `/usr/sbin/dkms` (3.2.2):
    - `read_conf`/`safe_source` (593-640, 540-588) source the module's `dkms.conf`, then
      `/etc/dkms/<module>.conf`, each in a subshell with `$module_version` and `$kernelver` set;
    - `DEST_MODULE_LOCATION` is overridden to `/updates/dkms` on Ubuntu but must still begin
      with `/kernel`, `/updates` or `/extra` (509-532, 750-766);
    - without `-k` or `--all`, `kernelver` defaults to `uname -r` and `arch` to `uname -m`
      (410-418).
12. **rebase.md step 3 probe.** A tarball downloaded into the checkout root (as the step's
    `curl -fLO` does) turns `source_commit` into `<HEAD>-dirty`, because `*.tar.xz` is not in
    `.gitignore`. `build.sh:54` then refuses: "the checkout has changes or untracked files".

## Checklist results

### 1. Panic & crash paths

No issues found in the tests' and docs' scope. The stand-ins and probes run under `set -u` in
places, and every flow test captures the exit status rather than relying on `set -e`. I found no
unguarded expansion that makes a test pass by crashing.

### 2. Concurrency & thread safety

Not applicable to the tests, apart from parallel runs. Six concurrent `tests/run.sh` runs (the
mutation batches), each in its own tree with its own `mktemp -d`, did not interfere: every
unmutated control was green.

### 3. Resource management

No issues found.

- `tests/run.sh` removes its `$T` on exit.
- `nvidia-dkms.sh` removes `$OUTDIR/nvidia-dkms` and any older deb of ours in `$OUTDIR` (checked
  while assessing rebase.md step 3).
- B-01 (b) covers the 100 MB tarball the rebase procedure leaves in the checkout.

### 4. Error handling & system boundaries

- B-05: the stand-in dkms hides whether prerm passes `--all`.
- Otherwise, the tests drive the error paths of the hook, postinst, postrm, `nvidia_for_release`,
  `nvidia_userspace_version`, the SHA256SUMS listing and our deb's presence. Each is checked for
  its exit status and its message.

### 5. Input validation & security

No issues found in scope.

- The source pin is right: SHA-256 checked against NVIDIA's published sum.
- The test stand-ins cannot reach host tools. `tests/run.sh`'s HOST_TRAP and `t-flow-path.sh`
  passed, and the final "no flow test ran a host tool" check was green.

### 6. Semantic correctness (docs against code and behaviour)

- B-01 (rebase.md procedure), B-07 (install.md imprecision) and B-08 (0007's status).
- Every other claim in README.md, install.md, rebase.md, TODO.md, patches/nvidia/README.md and
  docs/nvidia-gb20b-suspend.md that I checked holds. The list is under "Verified clean".

### 7. Architecture & design

B-09 (file length). The rest is slice A's.

### 8. Test quality

- B-02, B-03, B-04, B-05 and B-06.
- Strengths, which mutation runs confirmed:
  - `t-nvidia-conf.sh` exercises dkms.conf and the fence across 20 dpkg states;
  - `t-nvidia-pkg.sh` runs the real maintainer scripts as `sh`;
  - the flow tests assert full call logs.

### 9. Code organisation

- B-09.
- The stand-ins are documented, and `lib-flow.sh` lists every `fail-*` switch, including the new
  `fail-hook`.

## Findings

### B-01 (Minor): docs/rebase.md's NVIDIA procedure is not runnable as written

**Where:** `docs/rebase.md:277-313`, chiefly :295 and :305-310.

**Requirement:** N3, "docs/rebase.md must give the procedure", and the brief's "complete and
runnable".

**Problem and evidence:**

- **(a) A wrong path.** Step 2 says to compare `nvidia-dkms/patches/` with "`debian/dkms_nvidia/patches`
  of Ubuntu's `nvidia-graphics-drivers-620`". No such directory exists. Listing
  `nvidia-graphics-drivers-620_620.85.02-0ubuntu0.26.04.1.debian.tar.xz` shows the patches in
  `debian/open-kernel/patches/` (`buildfix_kernel_7.0-dma_buf_invalidate_mappings.patch`,
  `disable_fstack-clash-protection_fcf-protection.patch`), and the dkms.conf in
  `debian/dkms_nvidia_open.conf` (template `debian/templates/dkms_nvidia_open.conf.in`).
- **(b) The download lands in the checkout.** Step 3 runs `curl -fLO …620.85.03.tar.xz` and then
  `bash scripts/nvidia-dkms.sh`, a relative path, so both run in the checkout root. `*.tar.xz`
  is not ignored. Probe (command 12): one untracked tarball turns `source_commit` from `383478…`
  into `383478…-dirty`.
  - The package then records `<commit>-dirty` in `SOURCE`. Nothing says to commit step 1's
    `sources` edit and step 2's note first, so it would also say `-dirty` because of those.
  - The next `scripts/build.sh`, for example for the next Canonical base, dies with "the
    checkout has changes or untracked files" until the 100 MB tarball is removed.
  - The kernel procedure above it (§3) downloads "in an empty directory outside the checkout".
    This step departs from that.
- **(c) Wrong order.** Steps 1 and 2 need the tarball: its SHA-256, then `tar -xf` and the 0009
  dry run. Only step 3 gives the download command.

**Fix:**

- Name `debian/open-kernel/patches/` and `debian/dkms_nvidia_open.conf`. B-02 covers comparing
  the dkms.conf too.
- Download first, in step 1, into an empty directory outside the checkout, or into the ignored
  `build/dl/`. Pass that path to `--tarball`.
- Add "commit `sources` and 0009's note" before step 3's build.

### B-02 (Minor): dkms.conf's build directives and the test build's patch step are untested

**Where:** `nvidia-dkms/dkms.conf:5,12-13,15-28` and `scripts/nvidia-dkms.sh:75-76`. The tests
are `tests/t-nvidia-pkg.sh:23-27` and `tests/t-build-flow.sh:79-80,172-173`.

**Requirement:** B2, "exhaustive tests of every changed behaviour".

dkms.conf:5 also claims "The make line, modules and destination are Ubuntu's", and nothing
enforces it.

**Evidence:** these mutants pass the whole suite (2490/0):

| Mutant | Change |
|---|---|
| M04 | `PATCH_MATCH[0]='^(9\.9)'` |
| M05 | `DEST_MODULE_LOCATION[$i]="/nowhere"` |
| M30 | drop `apply_patch "$WORK/test" …ubuntu-7.0-dma-buf…` from `nvidia-dkms.sh` |

The tests check only `PACKAGE_NAME`, `PACKAGE_VERSION`, the user space line and the
`BUILD_EXCLUSIVE_*` behaviour.

**Impact:**

- Real DKMS 3.2.2 rejects M05's location (dkms:760-764).
- M04 would leave the 7.0 build fix unapplied on the laptop alone, since `build.sh`'s test build
  applies it unconditionally.
- An edit to MAKE or `BUILT_MODULE_*` is caught only on a laptop, where `install.sh` rolls the
  kernel back, or by a rehearsal. The kernel hook path has no rollback.
- The impact today is low. The design note says Canonical's 2027.28 builds without the dma-buf
  fix.

**Fix:**

- Keep Ubuntu's 620.85.02 `dkms.conf` as a fixture.
- Add a test that our directives, apart from name, version and `BUILD_EXCLUSIVE_*`, equal its
  directives. Or at least assert that `PATCH_MATCH[0]` matches `7.0.0-2027.28-n1x1`, and that
  each `DEST_MODULE_LOCATION` begins with `/kernel` or `/updates`.
- Have rebase.md's NVIDIA step 2 compare dkms.conf as well as the patches.

### B-03 (Minor): the hook's exclusion of our own versions on the exit-77 path is untested

**Where:** `nvidia-dkms/kernel-postinst:45` (`grep -v -- '-n1x[0-9]'`). The tests are
`tests/t-nvidia-pkg.sh:118-124`.

**Requirement:**

- B2;
- N3: when ours can't build, the kernel must get Ubuntu's matching driver.

**Evidence:**

- M07 (the `grep -v` removed) survives the suite. In the existing tests the newest version is
  always Ubuntu's 620.85.03, or ours is not in `dkms status`.
- Probe P1: DKMS has `nvidia/620.85.02: added` and `nvidia/620.85.02-n1x1: added`, no build for
  the kernel, and ours exits 77.
  - Original: `build 620.85.02-n1x1 … | install 620.85.02 … arm64`, and the kernel gets Ubuntu's
    620.85.02.
  - M07: `install 620.85.02-n1x1 …`, which exits 77 again. The hook exits 0 and the kernel has no
    NVIDIA driver.
- Realistic trigger: ours excludes itself while the user space is still 620.85.02, for example
  when `dpkg-query` fails or reports a state the case pattern rejects. `sort -V` then puts
  `620.85.02-n1x1` above `620.85.02`.

**Fix:** add P1's case to `t-nvidia-pkg.sh`: Ubuntu's version equal to ours's upstream version,
with ours `added`.

### B-04 (Minor): check.sh's 0009 verdict counts only installed builds, and no test checks that

**Where:** `scripts/check.sh:97` (`awk '$3 == "installed"'`). The test is
`tests/t-check-flow.sh:82-84`.

**Requirement:**

- B2: "each check.sh verdict included";
- N3: check.sh must say plainly when 0009 is not applied.

**Evidence:**

- M19 (`awk '{ print $1 }'`: every state counts) survives. The existing "only built, not
  installed" test asserts the other FAIL line, not the 0009 line.
- Probe P3: ours `built` but not installed for the running kernel.
  - Original: `FAIL … DKMS's nvidia for <R> is none, not ours: patches/nvidia/0009 is not applied`.
  - M19: `OK NVIDIA 620.85.02 with patches/nvidia/0009 (DKMS nvidia/620.85.02-n1x1)`, a false OK.
- Realistic trigger: the hook's `dkms build` succeeds and its `dkms install` fails, or a manual
  `dkms build`.

**Fix:** in that test, also assert the 0009 FAIL line ("… is none, not ours …").

### B-05 (Minor): the dkms stand-in ignores `--all` and `-k` on remove, so prerm's `--all` is untested

**Where:** `nvidia-dkms/prerm:9`. The stand-in is `tests/t-nvidia-pkg.sh:73` (`remove)` deletes
every line of the version whatever the flags), and its log (:64) records no flags.

**Requirement:**

- B2;
- --remove and a purge of ours must take our builds off.

**Evidence:**

- M12 (prerm without `--all`) survives.
- Real dkms 3.2.2 without `-k` or `--all` acts on `uname -r` under `uname -m` (dkms:410-418).
  So prerm would remove nothing for the n1x kernels' arm64 builds. Package removal then leaves
  `/var/lib/dkms/nvidia/620.85.02-n1x1/<kernel>/arm64` behind, with its source gone, and postrm
  sees the kernel as still having an installed build.
- The stand-in hides exactly the behaviour this flag exists for.

**Fix:** have the stand-in log its arguments as given (`remove $*`), and assert
`remove 620.85.02-n1x1 --all`. Or emulate dkms: without `--all` or `-k`, remove nothing.

### B-06 (Minor): two bump-path install.sh runs are rehearsed but not tested

**Where:** `tests/t-install-flow.sh:97-107` (the only bump case, which starts from a machine
without our package) and `tests/t-upgrade-flow.sh` (no bump).

**Requirement:** B2, "exhaustive tests of every changed behaviour, including the bump path".

**Missing cases** (by inspection: `grep` finds no flow test with our package installed at an
older version, or with a bumped machine that has ours):

- **(i)** install.sh re-run on a bumped machine with our old package installed (the rehearsal's
  "installs neither package and leaves DKMS as it was");
- **(ii)** rebase.md step 4: our rebuilt `620.85.03-n1x1` installed over the installed
  `620.85.02-n1x1` while Ubuntu's 620.85.03 is active. The hook must hand the kernel over, and
  `deb_vs_installed` must treat the new version as new.

Only the rehearsal (`rb-bump-6-install.log`, `rn-1-install.log`) covers them. I did not write a
mutant that only these cases would catch, so this is a coverage gap found by inspection, not a
demonstrated escape.

**Fix:** add both to `t-install-flow.sh` with the existing stand-ins:

- `flow_machine`, install, bump `dpkg-db` and `dkms-status`, then re-run;
- then a `flow_deb` of `620.85.03-n1x1` in `debs/` and a re-run.

### B-07 (Nit): docs/install.md simplifies two conditions

**Where:** `docs/install.md:45-46` and `:57`.

**Problem:**

- **(a)** "and to none while our package's source for that same version is in `/usr/src`". The
  fence (`lib-nvidia.sh:114-115`) also requires the user space to be at that version. Without
  that, Ubuntu's module of the same version still builds, which `t-nvidia-conf.sh:75` tests.
- **(b)** "if ours excludes itself, it installs Ubuntu's newest instead". The hook does so only
  when the kernel has no `nvidia` build installed (`kernel-postinst:44`); otherwise it leaves the
  existing build.

**Fix:**

- (a) "…in `/usr/src` and the user space is at that version";
- (b) "…and the kernel has no NVIDIA build, it installs Ubuntu's newest instead".

### B-08 (Nit): patches/nvidia/README.md's 0007 row doesn't give its status on 620.85.02

**Where:** `patches/nvidia/README.md:27` ("Not alone: it is written on top of 0005.").

**Requirement:** N4, "whether 620.85.02 contains it".

**Evidence (command 6):** 620.85.02 does not contain 0007. It applies at fuzz 0 on top of 0005,
and in the 0004–0007 order. The builder's design note says "only on top of 0004–0006"; 0005
alone is enough.

**Fix:** "Not in 620.85.02. Applies on top of 0005 (and in order with 0004–0006)."

### B-09 (Nit): docs/rebase.md and README.md exceed the ~300-line limit

**Where:** `docs/rebase.md` (274 lines at 9cfb2ab, 313 at 5a1a001) and `README.md` (300, then
305).

**Requirement:** the brief's "Files stay under ~300 lines".

The builder disclosed this and kept the NVIDIA procedure in rebase.md, because N3 puts it there.
That is a reasonable call, but the limit is the owner's.

**Fix:** move §7 ("Purge the previous release") or the NVIDIA section's
command block into its own file linked from rebase.md. Or have the owner accept the overrun.

## Severity summary

| Severity | IDs |
|---|---|
| Critical | none |
| Major | none |
| Minor | B-01 (`docs/rebase.md:295,305`); B-02 (`nvidia-dkms/dkms.conf:5,22,28`, `scripts/nvidia-dkms.sh:75`); B-03 (`nvidia-dkms/kernel-postinst:45`); B-04 (`scripts/check.sh:97`, `tests/t-check-flow.sh:82`); B-05 (`tests/t-nvidia-pkg.sh:73`, `nvidia-dkms/prerm:9`); B-06 (`tests/t-install-flow.sh:97-107`) |
| Nit | B-07 (`docs/install.md:45,57`); B-08 (`patches/nvidia/README.md:27`); B-09 (`docs/rebase.md`, `README.md`) |

## Verified clean

- **N1, 0009's delta.** Body unchanged. Pre-image blobs identical in 620.85.02. Applies with no
  offset at fuzz 0. Author (Ryan Hughes), date and message kept. The note states the check.
- **N4.** These match my dry runs and source reads:
  - patches/nvidia/README.md's table;
  - TODO.md's per-patch PR assignment: 0004–0007 to the USB4 PR, 0008 deleted (in 620.85.02),
    0003 its own PR, 0010 pending a suspend;
  - docs/nvidia-gb20b-suspend.md's note.
  - `apply_patch_dir`'s flags are as the README says (`--forward --fuzz=0`). `later/` is not
    applied: `t-build-flow.sh`'s non-applying `later/0010-y.patch`, and M25 caught.
- **Source choice (N2).** The pin, NVIDIA's published sum, and the `kernel-open/` identity with
  Ubuntu's tree are as the `sources` comment says. Ubuntu's arm64 orig is 401,901,165 bytes
  (".dsc"), consistent with "400 MB". I did not open it to confirm it holds the `.run`.
- **Rehearsal (B3).** Each quoted output and table matches its log:
  - **install** (`r1-1-install.log`, `r1-*-state.txt`, hash lists). The srcversion
    `B31114D…` becomes `CED9B3E…` for `nvidia-drm.ko` only. Canonical's `7d768953…`, 8571 lines,
    is unchanged.
  - **apt simulations:** the four `rb-bump-1-*` files are byte-identical to `rc-bump-1-*`, so
    with and without ours give the same output. 0 removals; `showhold` empty.
    `apt-get upgrade` holds back 17 on both: Ubuntu's new firmware package name, as the doc
    says.
  - **full-upgrade:** Ubuntu's 620.85.03 installed in the arm64 slot, ours left "built"
    (`rb-bump-4-state.txt`).
  - **check.sh before and after the bump:** OK, then the plain "0009 is not applied … Rebuild it:
    docs/rebase.md" WARN (`rb-bump-2/5/8`). This satisfies N3's check.sh requirement.
  - **rebuild** (`rn-1-install.log`, `rn-2-state.txt`, `rn-4-apt.txt`).
  - **kernel without install.sh** (`rk-*`, `rkb-*`, the latter under aarch64 as the doc shows).
  - **--remove** of ours against PR #8's (`rr-*` and `rp-*`): DKMS `c73d52b4…` on both; Canonical
    unchanged; /boot differs only in Canonical's initrd.
  - **purge only ours** (`ro-*`): DKMS back to rtx0's state, except the fence's new text and a
    rebuilt `make.log`, by a diff of the hash lists against `r1-0.hashes`. nvidia-drm is back to
    `B31114D…`.
  - The "Not covered here" list is honest: no boot, a fake 620.85.03, no full `build.sh`.
- **B1.** Reproduced (command 3).
- **The docs' main claims.**
  - Fence semantics (README:65-71, install.md step 2). Ours builds only for n1x/arm64 at the
    matching user space; Ubuntu's never builds for Canonical's kernels. Both hold under
    `t-nvidia-conf.sh` and real DKMS in the rehearsal.
  - `apt purge n1x-nvidia-dkms-620-open` alone hands our kernel back to Ubuntu's: `ro-*`.
  - `--remove` purges ours whenever dpkg has it (`^[ir]`); M22 caught.
  - check.sh's three verdicts, as install.md:91-94 describes them; `nvidia_patch_status` is
    tested in `t-nvidia.sh:131-141` and in flows.
  - The rebase.md kernel table's new `NVIDIA_N1X_REVISION` row agrees with `deb_vs_installed`
    and install.sh's message.
  - rebase.md step 3's out/ handling works: `nvidia-dkms.sh` deletes the older deb of ours from
    `--out`, so `n1x_nvidia_deb` finds one.
- **Mutations caught** (24 of 30):

  | IDs | Mutation | Caught by |
  |---|---|---|
  | M01, M02, M03, M29 | dkms.conf's user space gate, the status pattern, the arch gate, the epoch strip | `t-nvidia-conf.sh` |
  | M06, M08, M09, M10, M27 | hook: step-aside loop, the 77 exit, keep installed, unbuild before build, the source check | `t-nvidia-pkg.sh` |
  | M11, M28 | postrm: skip kernels with a driver, the source check | `t-nvidia-pkg.sh` |
  | M13 | postinst's leftover cleanup | `t-nvidia-pkg.sh` |
  | M14, M15 | the fence's user space condition, the fence for `*-n1x*` | `t-nvidia-conf.sh` |
  | M16, M17 | `nvidia_patch_status` FAIL changed to WARN; the loaded-srcversion guard | `t-nvidia.sh`, `t-check-flow.sh` |
  | M18 | the old firmware skip | `t-nvidia.sh`, `t-check-flow.sh`, `t-install-flow.sh` |
  | M20 | check.sh's `cmp` of the fence text | `t-check-flow.sh` |
  | M21 | install.sh's version match | `t-install-flow.sh` |
  | M22 | --remove's `^[ir]` | `t-remove-flow.sh` |
  | M23, M24 | `nvidia_for_release`'s recheck and `-a arm64` | `t-steps.sh`, flows |
  | M25 | `apply_patch_dir` replaced by fuzzy, non-failing patching | `t-build-flow.sh` |
  | M26 | the SHA256SUMS listing | `t-install-flow.sh` |

- **Stand-in fidelity.** `t-nvidia-conf.sh`'s `dk()` sources both files in one shell. DKMS sources
  each in a subshell and re-reads only `dkms_conf_variables`. For these two files the result is
  the same: the fence recomputes its own `n1x_us` and only sets `BUILD_EXCLUSIVE_KERNEL`. The
  `VAR[0]="value"` round trip keeps the two patterns (`\.` and the trailing `$`) unchanged.
  B-05 is the one stand-in that hides behaviour.

## Not verified

- **rtx24 itself.** It was not contacted. The rehearsal's `rtx0` stands in for its state.
- **The script version behind each rehearsal step.** The rehearsal says the scripts were "this
  branch's working tree on top of 9cfb2ab", and its first bump run was before the firmware fix.
  I verified the package contents against 5a1a001, and that the quoted messages are the ones the
  committed code prints. I could not prove that each `install.sh`/`check.sh` run used exactly
  5a1a001's scripts.
- **"A second build, and a third from the final tree, gave the same SHA-256."** Two build logs
  exist (`W1/logs/b1-build*.log`). My own rebuild matches in content, not in SHA, because
  `SOURCE` differs.
- **Run times** quoted in the rehearsal (79 s, 60 s, 86 s and others) are not in the logs I read.
- **Booting, displays (`DP-N`), a real 620.85.03, CI's workflow, `build.sh` end to end** — as
  the rehearsal and the builder say.

## Builder's claims (read after the findings above)

- **Agrees with what I reproduced:** 2490/0/1 tests, shellcheck clean, B1 (1:04 against my 61 s;
  the same vermagic), the deb's SHA-256, N4's table, the 0010 premise, and 0009 unchanged.
- **Gave context for B-02:** the design note says our kernel builds without the dma-buf fix, so
  B-02's present impact is low.
- **Disclosed B-09 already** (deviation 11), and also the `-dirty` `SOURCE` (deviation 10).
- **One discrepancy:** the design note's "0007: applies only on top of 0004–0006" is looser than
  the facts. 0005 alone suffices, which the README's own wording gets right (B-08).
- **Not in the builder's report:** B-01 to B-08.

## Notes for slice A (not reviewed in depth)

- `nvidia-dkms/postrm:9` reads `nvidia-kernel-common-620`'s version without its status. dkms.conf
  and the fence check `[ih][iUFWt]`. The `[ -d …/source ]` guard on the next line makes this
  harmless as far as I can see.

## What's done well

- **One DKMS module name, versioned apart, in one arch slot.** The design note says this choice
  was found by running the alternatives. The rehearsal then shows real DKMS doing the right thing
  at every transition.
- **The N3 reasoning.** The firmware leftover was found by the rehearsal, fixed, and backed by
  tests that fail without the fix. It is the kind of real-world fault a stand-in alone would
  never have shown.
- **`t-nvidia-conf.sh` and `t-nvidia-pkg.sh`.** They test the shipped templates as `sh`/bash
  against stand-ins, including every dpkg state, failures, and exit 77. Most mutations die there.
- **The rehearsal doc.** It is exact and honest about its limits. Its numbers match the
  evidence, down to the srcversions and hash lists.

## Scratch kept as evidence

Under `/home/bsneed/work/n1x-scratch/rc5-nvidia-usbc-dp/R1B/`:

- `bin/`: `mut.sh`, `runmuts.sh`, `muts.tsv` (the 30 mutations), `probe.sh`, `b1.sh`, `dirty.sh`;
- `mut/results.txt` and `mut/M*.diff` (each mutation as applied), plus `mut/M04.log`,
  `M05.log`, `M07.log`, `M12.log`, `M19.log` and `M30.log` (the survivors' full test runs);
- `probe-orig.log`, `probe-m07.log`, `probe-m19.log` (P1 and P3), `b1.log` (B1), `run1.log`
  (the suite).
