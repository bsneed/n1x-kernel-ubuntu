# Review: Canonical rc5 base, round 2 (re-review of the round-1 resolutions)

Prior reports: [review-A](2026-12-18-canonical-rc5-review-A.md),
[review-B](2026-12-18-canonical-rc5-review-B.md); resolutions:
[initial-resolutions](2026-12-18-canonical-rc5-initial-resolutions.md).

## Summary

The fixes in `dee2882..c115a6a` resolve every round-1 finding (A-1..A-6, B-1..B-5, C-1). The
largest one, A-2, is now properly resolved. `install.sh`, `install.sh --remove`, `check.sh` and
`build.sh` run end to end against logging stand-ins. All 15 mutants that survived round 1 are now
killed, and so are 9 new mutants of the new code. The test seams leave production behaviour as it
was, and none of them lets an environment variable redirect `rm -rf "$STATE"`.

There are three new findings, none above Minor:
- **R2-1 (Minor):** the flow tests put the host's `PATH` after the stand-ins and move the `dkms`
  stand-in away to model "no DKMS yet". On a host that has `dkms`, the tests call the host's real
  `dkms`. That includes one `dkms unbuild -m nvidia ... -k 7.0.0-2027.28-n1x1`, and the suite
  still passes. I reproduced this with a logging fake `dkms`.
- **R2-2 (Nit):** a log-message claim in `docs/ec-s2idle-test.md` is wrong.
- **R2-3 (Nit):** `t-build-flow.sh` guards one zstd case, but all of its cases need zstd.

## Scope and Evidence

- **Date / description:** 2026-12-18, follow-up review of the round-1 fixes.
- **Commits:** base `dee28827703ca634b00ea16d057f091dc045643d` (round 1's reviewed head). Head
  `c115a6aa087b376a6e3993d0e2c7b5eb4491b34b`. Range `dee2882..c115a6a` (27 files, +1922/−297).
  The checkout is a detached worktree. It was clean before this report was written, and no
  uncommitted inputs are included.
- **Contract:** `n1x-loops-scratch/canonical-rc5-pr1/int/review-contract.md` (PR 1, W1–W4, C-1).
- **Order:** I read the whole code and doc diff and recorded my findings before opening the
  resolutions file.
- **Context limitation:** the round-1 reports were read after my diff pass. They are inputs to
  this review, so the second half of the review is not blind.

### Commands and results

| Check | Result |
| --- | --- |
| `bash tests/run.sh` (worktree, no shellcheck on PATH) | `2286 passed, 0 failed, 4 skipped`, rc 0 |
| `bash tests/run.sh` with shellcheck 0.9.0 on PATH | `2289 passed, 0 failed, 1 skipped` (Canonical's `.dsc` not downloaded). Matches the resolutions file. |
| `shellcheck` 0.9.0 (`int/sc09/x/usr/bin/shellcheck`), CI's command | clean, rc 0 |
| 0004 hunks: `sed -n '/^diff --git/,$p'` at both commits, sha256 | identical, `55eba8e0…22571`. `git diff` touches only header lines 162-187. |
| 300-line rule (`git ls-files`, minus patches, fixtures, reviews, LICENSE) | largest: README.md 299, harness.c 290, ec-s2idle-wake.md 274 |
| AI attribution (`git grep`, commit bodies `dee2882..c115a6a`) | none |
| rtx24 (read-only) | Running `7.0.0-2027-nvidia-bos`. `/proc/cmdline` has `gpiolib_acpi.ignore_wake=NVDA9221:00@20`. `mem_sleep` is `s2idle [deep]`. `/proc/interrupts` line `69: … mt-eint 20 Edge ACPI:Event`, and `138: … mt-eint 95`. `95-n1x-ec-ignore-wake.cfg` is in grub.d. dracut 110-11ubuntu0.1 is installed; initramfs-tools, `dkms` and `nvidia-dkms-620-open` are not. `/usr/src/nvidia-620.85.02` has no `acpi_scan_lock_*`, `acpi_bus_scan`, `acpi_dev_clear_dependencies` or `acpi_device_hotplug` (grep rc 0, no files). |

### Mutation runs (A-2)

Each mutant ran in a fresh `git archive c115a6a` copy under the scratch directory with
`timeout -k 10 400 bash tests/run.sh`. Each sed was checked to have changed the file. The baseline
in the same kind of copy is `2286 passed, 0 failed`. **All 24 were killed.**

| ID | Mutation | Failed / first failing test |
| --- | --- | --- |
| M12 | `: apt_simulate install …` (no simulation) | 13 — install: simulates, installs … |
| M16 | `true \|\| die` for Secure Boot | 1 — refuses with Secure Boot on |
| M18 | `sha256sum -c` → `true` | 1 — refuses a package that doesn't match SHA256SUMS |
| M08 | same-version rebuild check → `true \|\|` | 2 — rebuilt under the same version: stops before apt |
| M15 | `\|\| die "Ubuntu 26.04 only"` → `\|\| true` | 1 — refuses another Ubuntu |
| M01a | drop `[[ $fresh -eq 0 ]] \|\|` before rollback after apt fails (install.sh:105) | 4 — re-run, apt fails: … leaves the working kernel |
| M01b | the same, after NVIDIA fails to build (install.sh:109) | 3 — re-run, NVIDIA doesn't build: … |
| M02 | drop the dpkg-status check before `purge+=("$nvdkms")` | 1 — remove: the recorded DKMS package, purged already … |
| M03 | always add `nvidia-dkms-620-open=…` | 4 — re-run: no DKMS package to add … |
| M17 | drop `rm -rf "$STATE"` | 1 — remove: its record and the DKMS setting are gone |
| M34 | record regex → `nvidia-dkms-.*` | 3 — remove: a record of 'nvidia-dkms-620' … |
| M09 | check.sh DKMS fence → `if true` | 2 — check: no DKMS setting fails |
| M10 | check.sh: drop the `updates/dkms` path condition | 1 — check: a module not under updates/dkms … |
| M06 | build.sh: `true dsc_check` | 1 — build: a .dsc that lists other sums … |
| M26 | `KDEB_SOURCENAME=linux` | 1 — build: unpacks, patches, configures … |
| M32 | drop config-check of `n1x.config` | 1 — build: an option of config/n1x.config … |
| N01 | `unsigned_modules`: drop the no-modules check | 4 — build: no modules (staging's aside) stops it |
| N02 | `module_tail`: ignore the decompressor's status | 4 — unsigned modules: a .ko.zst that isn't zstd fails |
| N03 | `find` without `*.ko.zst` | 4 — build: an unsigned .ko.zst stops it |
| N04 | `--remove` without `nvidia_dkms_unbuild` | 1 — remove: simulates the purge, unbuilds … |
| N05 | `install_rollback` without unbuild | 2 — rollback: unbuilds DKMS's nvidia for it … |
| N06 | install without `nvidia_dkms_conf_apply` | 6 — install: records … keeps DKMS off Canonical's kernels |
| N07 | always write the record | 1 — DKMS package already there: not asked for, not recorded |
| N08 | ignore_wake check: any non-empty value counts as set | 7 — check: a P16 without ignore_wake warns … |

### Other attacks attempted

- **Env redirection of a root-run install.sh.** `STATE`, `GRUB_FILE`, `GRUB_DROPINS`, `GRUB_CFG`
  and `OS_RELEASE` are assigned unconditionally (`install.sh:35-37`). The tests set them only
  after sourcing, so the environment can't redirect `rm -rf "$STATE"` (`install.sh:158`). The new
  env-overridable names are `PERSISTENCED_UNIT` and `PERSISTENCED_OVERRIDE`
  (`lib-nvidia.sh:132-133`). They follow the existing pattern of `NVIDIA_DKMS_CONF` and
  `EARLY_DRACUT`, and they matter only if root passes them on purpose: Ubuntu's sudo
  `env_reset` drops them otherwise. Their writer and deleter act only on a file that carries
  the marker (`persistenced_is_ours`). check.sh's overrides are read-only. Not a finding.
- **Main guard.** `[[ ${BASH_SOURCE[0]} != "$0" ]] || main "$@"`. Under `sudo bash
  scripts/install.sh` and `sudo ./scripts/install.sh`, `BASH_SOURCE[0]` equals `$0`, so `main`
  runs. The `.` lines now use `${BASH_SOURCE[0]}`, which is the same path in those invocations.
  Production behaviour is unchanged.
- **Host commands reachable from the flow tests.** See R2-1. I used a logging fake `dkms` at the
  end of `PATH`. `apt-get`, `dpkg`, `dpkg-query`, `modinfo`, `uname`, `mokutil`, `nvidia-smi`,
  `update-grub`, `update-initramfs`, `systemctl`, `grub-set-default` and `grub-reboot` always
  have stand-ins. `curl`, `dpkg-source` and `make` have stand-ins in the build flow. The other
  host tools the scripts call are read-only (`dpkg-deb`, `sha256sum`, `git` on the fake checkout,
  `nproc`, coreutils).
- **No zstd.** I ran the suite with a `PATH` of symlinks to `/usr/bin` and `/usr/sbin` without
  zstd. See R2-3.
- **B-2 procedure.** I ran it on `cp -al` copies of the pristine tree with 0002 and 0003 applied.

  | Case | Reverse | Forward | patch output |
  | --- | --- | --- | --- |
  | 0004 not carried | 1 | 0 | 9× "Unreversed" |
  | only 0004's `kernel/irq/pm.c` carried | 1 | 1 | forward: 1× "Reversed (or previously applied)"; reverse: 8× "Unreversed", so pm.c reverses |
  | fully carried | 0 | 1 | |

  The doc's three outcomes match these results.
- **New doc claims checked against the patch and rtx24:**
  - IRQ 69 on Canonical's kernel;
  - `s2idle [deep]`;
  - dracut and no initramfs-tools;
  - GRUB reads `grub.d/*.cfg`, so a `.cfg.off` file is ignored;
  - the 620.85.02 search (B-4);
  - the ignore_wake messages in 0004 (see R2-2).
- **Not verified:** whether dracut puts the NVIDIA modules in our initramfs (`lsinitrd` needs
  root, and our kernel isn't installed on rtx24). The docs now say this was not read. I ran no
  hardware, boot or s2idle tests (out of scope).

## Checklist Results

### 1. Panic & Crash Paths
No issues found. I checked `module_tail` and `unsigned_modules`: a decompressor failure and an
empty module set both fail with a message on stderr, and build.sh dies with "cannot check the
module signatures". I also checked build.sh's new count (`wc -l <<<"$UNSIGNED"` runs only when
the list is non-empty), install.sh's `main`, and the `EXIT` trap, which is now set inside `main`
and is still global.

### 2. Concurrency & Thread Safety
Not applicable. The changes are sequential shell code and docs. `run.sh` runs the flow tests
serially in separate `$T/flow-*` directories.

### 3. Resource Management
No issues found. `TMP` is still created after `require_root` and removed on `EXIT`. The flow tests
work inside run.sh's `$T`, which is removed on exit. `flow_deb` removes its staging root.

### 4. Error Handling & System Boundaries
No issues found in the scripts. `unsigned_modules` now tells "unreadable" apart from "unsigned" and
from "nothing checked", which was A-3's gap. `check.sh`'s FAIL text "an initramfs may hold another"
is now hedged to match what was verified (A-4).

### 5. Input Validation & Security
- **R2-1 (Minor):** test hermeticity. The flow tests can call the host's `dkms`, including
  `unbuild`.
- The env seams were reviewed above. They don't expose `rm -rf "$STATE"` and are not a finding.
- No new dependencies, network access or capabilities in the scripts. The build-flow `curl` stub
  exits 22.

### 6. Semantic Correctness
- **R2-2 (Nit):** `docs/ec-s2idle-test.md:36-38` says that with `ignore_wake` set, mtk_pwrap logs
  "… is no ACPI GPIO wake event …" "at the first suspend-to-idle **instead**" of the boot line.
  Both lines are logged (details below).
- ignore_wake messages (C-1): the OK and WARN branches agree with the README, `ec-s2idle-wake.md`,
  TODO, the 0004 header, patches/ubuntu/README and rtx24's state. The only file still mentioning
  removal is `rebase.md:48`, which correctly says "only once no kernel that is booted needs it".

### 7. Architecture & Design
No issues found. The `main` guard and overridable paths are the minimum seams for running the
scripts whole. `lib-flow.sh` keeps all the stand-ins in one place, and the textual order tests
were removed in favour of behaviour tests. The one textual check left
(`t-steps.sh`: no `grub-set-default`, `grub-reboot`, `GRUB_DEFAULT=saved` or `pci=`) has a
reason, stated in its comment.

### 8. Test Quality
- **R2-1** (above): the "no dkms yet" model depends on the host having no `dkms`. On a host that
  has one, a real `dkms unbuild` is issued and the suite still passes.
- **R2-3 (Nit):** `tests/t-build-flow.sh:125` guards only the `zst-unsigned` case on `command -v
  zstd`. The make stand-in's default module set (`t-build-flow.sh:45`) also pipes through `zstd`.
  Without zstd, 3 build-flow tests fail instead of being skipped (reproduced: `2274 passed, 3
  failed, 7 skipped`).
- Otherwise the flow tests are strong:
  - they assert the full call log on the happy path, a re-run, the rollbacks, the refusals and
    `--remove`;
  - they cover both sides (successful installs as well as refusals with no changing call);
  - they cover the record-validation edge cases, the running kernel, and leftover 7.3 kernels.
- The mutation table above shows that the guards round 1 listed are now caught by behaviour tests.

### 9. Code Organization
No issues found. Every file in scope is under 300 lines. The `ec-s2idle-wake.md` split is logical:
mechanism in one file, testing in the other, cross-linked.

## New findings

### R2-1 (Minor): the flow tests can run the host's real `dkms`, including `unbuild`, and still pass

**Location:**
- `tests/lib-flow.sh:172`: `flow_machine` moves `bin/dkms` to `bin/dkms.off` to model "no DKMS
  until nvidia-dkms-*-open is installed";
- `tests/lib-flow.sh:182` builds `PATH="$FLOW/bin:$PATH"`;
- `scripts/lib-nvidia.sh:89` (`command -v dkms`).

**Requirement:**
- The suite claims stand-ins for the system tools (`lib-flow.sh:2-4`).
- `t-steps.sh:137-139` states the rule that a test must not run the host's real tool.

**Trigger:**
- Run `bash tests/run.sh` on a machine with `dkms` on `PATH`. rtx24 will be one after its first
  install, because `nvidia-dkms-620-open` brings `dkms`. So will any Ubuntu box with an NVIDIA
  DKMS driver.
- Until the apt stand-in installs the DKMS package, `nvidia_dkms_status` finds the host's `dkms`.
- In "fresh, apt fails: purges our kernel again" (`t-install-flow.sh:54-57`), the apt stand-in
  fails before it swaps `dkms.off` back. `install_rollback` then runs `nvidia_dkms_unbuild
  7.0.0-2027.28-n1x1` against the host.

**Evidence (reproduced):** I put a logging fake `dkms` at the end of `PATH`. It reports `nvidia/620.85.02,
7.0.0-2027.28-n1x1, aarch64: installed`, which is what rtx24's real `dkms status` would report
after an install. The suite printed `2286 passed, 0 failed`. The fake logged 26× `status -m nvidia`
and 1× `unbuild -m nvidia -v 620.85.02 -k 7.0.0-2027.28-n1x1 -a aarch64`.

**Impact:**
- As a normal user, dkms should refuse the unbuild, so the visible effects are a warning and test
  results that depend on the host's DKMS state.
- Run as root (`sudo bash tests/run.sh`, or CI in a root container that has dkms), it would take
  the NVIDIA module off the host's installed n1x kernel. The N1x has no other display driver.
- The test can't notice, because the host's `dkms` doesn't write to `$FLOW/log`.

**Fix (simplest):** keep a `dkms` stand-in on `PATH` at all times, and model "no dkms" with a flag
file. For example, the stand-in exits 127 when `$FLOW/no-dkms` exists, and
`nvidia_dkms_status`'s `command -v` test is exercised separately in `t-nvidia`-style unit tests.
Or keep `dkms.off`, and have `flow_install` fail the test if `command -v dkms` resolves outside
`$FLOW/bin` while `dkms.off` exists. Either way, add a test that `PATH` reaches no host `dkms`.

### R2-2 (Nit): ec-s2idle-test.md says the "no ACPI GPIO wake event" line replaces the boot line; both are logged

**Location:** `docs/ec-s2idle-test.md:35-38`.

**Evidence:**
- In 0004, `pwrap_s2idle_init()` always logs `dev_info(… "suspend-to-idle sleeps through the
  events of the EC on %s pin %u")` when it registers the ops (patch line 648). It doesn't depend
  on `ignore_wake`, which is evaluated only in `->begin()`.
- `pwrap_s2idle_begin()` adds `dev_info_once(… "%s pin %u is no ACPI GPIO wake event: …")` at the
  first s2idle (patch line 565-566).

**Impact:** with the parameter set, which is rtx24's normal state, the boot line still claims
suspend-to-idle sleeps through the EC's events. Someone reading the journal may conclude that
0004 is active.

**Fix:** "With `ignore_wake` set it also logs … at the first suspend-to-idle; the boot line then
only means the ops are registered." The 0004 hunks are unchanged and need no change.

### R2-3 (Nit): `t-build-flow.sh` guards one zstd case, but every case needs zstd

**Location:** `tests/t-build-flow.sh:45`, which is the default module set and runs `sig | zstd
-qc`, and `:125-130`, the only `command -v zstd` guard.

**Evidence:** with zstd removed from `PATH`, three tests fail and are not skipped:
- "build: unpacks, patches, configures and packages our kernel";
- "build: out/ has the two packages …";
- "… --allow-dirty".

The resulting counts are `2274 passed, 3 failed, 7 skipped`. `t-modsign.sh` handles the same
absence by skipping. CI's runner has zstd, so this matters only off CI.

**Fix:** make the default module set `.ko` only and put the `.ko.zst` signed case under the
existing guard. Or skip the build flow without zstd, as it already does without `dpkg-deb` or
`git`.

## Severity Summary

- **Critical:** none.
- **Major:** none.
- **Minor:** R2-1: `tests/lib-flow.sh:172,182`, `scripts/lib-nvidia.sh:89`,
  `tests/t-install-flow.sh:54-57`.
- **Nit:**
  - R2-2: `docs/ec-s2idle-test.md:35-38`;
  - R2-3: `tests/t-build-flow.sh:45,125`.

## Prior Finding Resolutions

| ID | Verdict | Evidence |
| --- | --- | --- |
| A-1 / B-1 / C-1 | **Resolved** | `lib-ec-wake.sh:21-25`: OK while the EC pin is set ("kept for Canonical's kernel and for deep sleep; 0004 is inactive while it is set"). The WARN for a missing pin names Canonical's kernel sharing GRUB's command line, which was C-1's point. The text no longer says to remove it, and `t-ec-wake.sh` asserts that. Both branches and the prefix/neighbour pins are tested, and t-check-flow runs it whole; mutant N08 was killed. B-1's other locations all agree now: the README (0004 bullet and Known issues), `ec-s2idle-wake.md:68-77`, `patches/ubuntu/README.md:14`, the 0004 header, the check.sh header and TODO. The README:89 "replaces" claim is gone. |
| A-2 | **Resolved** | t-install-flow, t-remove-flow, t-check-flow and t-build-flow run the scripts whole. The 15 round-1 survivors (M12, M16, M18, M08, M15, M01 at both sites, M02, M03, M17, M34, M09, M10, M06, M26, M32) and 9 new mutants are all killed (table above). The grep-only order tests are removed. One weakness in the new harness is R2-1. It doesn't affect the mutation results, but it is a new defect of the fix. |
| A-3 | **Resolved** | `lib-build.sh:53-87`: `.ko.zst`, `.ko.xz` and `.ko.gz` are decompressed. The check fails when there are no modules or a module can't be decompressed, and `build.sh:119-120` dies on either. Covered by t-modsign and t-build-flow (both cases); mutants N01-N03 killed. |
| A-4 | **Resolved** (with an open question that is disclosed) | The comments in `install.sh:113-116` and `check.sh:69-72`, and `docs/install.md:53-60,119-125`, name dracut. I confirmed dracut and the absence of initramfs-tools on rtx24. The Updates section gives the initramfs refresh as a reason to re-run install.sh. Whether dracut includes NVIDIA in our initramfs is still unread (root-only), and the docs say so. |
| A-5 | **Resolved** | `docs/install.md:110-111` is rewrapped. |
| A-6 / B-3 | **Resolved** | `ec-s2idle-wake.md` is 274 lines and `ec-s2idle-test.md` 100. README is 299. Nothing outside the exempt paths is over 300. |
| B-2 | **Resolved** | `rebase.md:120-157`: a fresh unpack, the earlier patches applied, then reverse and forward dry runs with `--forward --batch`, and three outcomes. A partial carry is rebased, not deleted. I reproduced all three outcomes (table above). The snippet's `debian.nvidia-bos/reconstruct` matches `debian/debian.env` in the pristine tree. |
| B-4 | **Resolved** | `ec-s2idle-wake.md:181-184` and the 0004 header name 620.85.02 as searched. My grep of `/usr/src/nvidia-620.85.02` on rtx24 found none of the lock takers. |
| B-5 | **Resolved** | `ec-s2idle-test.md:23-31` uses `IRQ <n>` and says how to find it, with 69 and 72. rtx24 confirms 69. `ec-s2idle-wake.md:23` notes that the 72 in the historical log is 7.3's number. |

**Prior findings left unresolved: none.** New findings open: R2-1, R2-2, R2-3.

## What's Done Well

- **The A-2 rework replaces grep tests with behaviour tests.** The call log asserted exactly per
  scenario makes "nothing was changed" a checked fact instead of a claim. Every listed guard now
  has a test that fails when it goes.
- **`unsigned_modules` separates three outcomes** (unsigned, unreadable, nothing checked) and
  reports each one differently. Its tests include a signed module stored under a compressed name.
- **The ignore_wake rewrite fixes the root cause, not just the message.** It reverses which state
  counts as healthy, and the docs, the patch header, the TODO and the check all tell one story. The
  staged test now says to put the parameter back.
- **The 0004 change is header-only, as claimed.** Its hunks are byte-identical to dee2882's.
- **The new rebase procedure explains its own failure mode** (`--forward` partly applying in
  `build/`) and gives a check whose three outcomes I could reproduce.
