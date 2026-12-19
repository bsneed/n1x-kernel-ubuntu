# Resolution check: exit-gate review 2, slice A (G2-A1 to G2-A6), PR #8

Prior report: [2026-12-18-canonical-rc5-exit-gate2-A.md](2026-12-18-canonical-rc5-exit-gate2-A.md).

## Summary

Commit `5a87c2e` fixes all six slice-A findings from the second exit gate:

- **G2-A1:** a failed `systemctl daemon-reload` now warns, and install.sh and `--remove` carry
  on, as the coordinator decided.
- **G2-A2:** the fence-before-install order is now tested, and M07 is killed.
- **G2-A3:** check.sh's persistenced line now runs whole, and M18 is killed.
- **G2-A4 to G2-A6:** the doc and header text is now correct.

I checked each fix by running mutants in an isolated copy, not by reading the diff. The suite
and shellcheck pass.

The commit adds no correctness or safety defect. I found two new nits:

- **G2-A7:** "a chroot" is a poor example of a failing daemon-reload. systemd's `systemctl`
  skips online-only verbs in a chroot and exits 0, so no warning fires there.
- **G2-A8:** lib-flow.sh's list of `fail-NAME` files does not name `fail-systemctl`, which the
  new test depends on.

**Every G2-A finding is fixed. None is unresolved.**

## Scope and Evidence

- **Date:** 2026-12-19. The file name follows the 2026-12-18 series.
- **Commit checked:** `5a87c2e3fc84b24e62cfb80d5a02f62969032ca7`.
  - Its parent is `6025b7973f0e86d607789f96d21e7df74e8ddc6f`.
  - The gate-2 snapshot was `a7a89fa72f09179a02e8a578e86cd8c914b4c88d`.
  - `a7a89fa..6025b79` adds only review reports and a `docs/rebase.md` change, which was
    checked separately. Out of scope here.
- **Source state:** the worktree was clean, detached at `5a87c2e`. The only untracked input is
  this report, written after the checks.
- **Scope:**
  - this is a resolution check of G2-A1 to G2-A6, plus a search for new defects in the fix
    commit. It is not a full review;
  - the files are the commit's 9: `scripts/lib-steps.sh`, `tests/lib-flow.sh`,
    `tests/t-install-flow.sh`, `tests/t-persistenced-flow.sh`, `tests/t-check-flow.sh`,
    `tests/t-config-check.sh`, `tests/t-patch.sh`, `docs/install.md` and
    `docs/rehearsal/2026-12-18-canonical-rc5.md`;
  - I also read the context they rely on: install.sh's main and `do_remove`, `purge_kernels`,
    check.sh's NVIDIA block, `persistenced_status` and run.sh.
- **Independence:** I read the fix commit's message before checking. Every verdict below rests
  on runs, not on that message.
- **Isolation:** every mutant ran in its own copy of `git archive 5a87c2e`, with its own TMPDIR
  in scratch, under `timeout -k 10 600 setsid`. I confirmed that each mutant changed the file
  (by diff). Nothing ran install.sh, dkms, apt or systemctl for real, and nothing used sudo.

### Commands and results

| Command | Result |
| --- | --- |
| `bash tests/run.sh` in the worktree (TMPDIR in scratch, no shellcheck on PATH) | exit 0: `tests: 2338 passed, 0 failed, 4 skipped` (3 shellcheck, 1 `.dsc`). `git status` clean afterwards |
| `bash tests/run.sh` in the isolated copy (shellcheck 0.9.0 on PATH) | exit 0: `tests: 2341 passed, 0 failed, 1 skipped` (the `.dsc`). That is CI's 2337 at `a7a89fa`, plus the 4 new assertions |
| CI's `shellcheck scripts/*.sh tests/*.sh nvidia-dkms/postinst nvidia-dkms/prerm nvidia-dkms/postrm`, shellcheck 0.9.0 | exit 0, 0 bytes of output. The command matches `.github/workflows` line 26 |
| `wc -l` of the 9 changed files | largest: `tests/lib-flow.sh` (255) and `docs/rehearsal/…` (245). All are under 300 |
| `git show 5a87c2e \| grep -iE 'claude\|anthropic\|co-authored\|generated with\|copilot\|\bAI\b\|openai\|chatgpt'` | no hits, in the diff or the message |

### Mutants and probes

Every mutant below was killed, except M18b.

| ID | Change (isolated copy) | Result |
| --- | --- | --- |
| A1-bare-both | both `daemon-reload \|\| warn …` reverted to a bare `systemctl daemon-reload` | **killed**, 2 failures: both `daemon-reload fails` cases |
| A1-bare-apply | `persistenced_apply` only | **killed** by the install case |
| A1-bare-drop | `persistenced_drop` only | **killed** by the `--remove` case |
| A1-true-both | `\|\| true` (carries on, but no warning) | **killed**, 2 failures (the warning counts) |
| A1-die-both | `\|\| die` (the decision rejected by the coordinator) | **killed**, 2 failures |
| M07 | the refusal of someone else's fence before apt is kept; `nvidia_dkms_conf_apply` moves after the apt install | **killed**, 1 failure: `install: /etc/dkms/nvidia.conf is there before …`, expected `fence:yes`, got `fence:no` |
| M07b | the fence is written before apt, moved aside during the apt install, then put back | **killed** by the same assertion |
| V1 (test side) | the stand-in never writes `$FLOW/fence` | the assertion fails (`actual: []`), so it does not pass without the stand-in's record |
| V2 | install.sh installs only the debs, never `nvidia-dkms-620-open` | 54 failures, the fence assertion among them (`actual: []`) |
| M18 | check.sh's persistenced block skipped (`if false`) | **killed**, 1 failure: `check: install.sh's nvidia-persistenced override is OK, after the DKMS lines` |
| M18b | check.sh prints a fixed OK line instead of `persistenced_status`'s verdict | **survives**. This is expected: the fix adds only the healthy case, as G2-A3 asked. The WARN verdicts are covered by `persistenced_status`'s unit tests in `t-nvidia.sh:168–180`. Not a finding |

#### Probe G2-A1

This probe ran install.sh, then `--remove`, with lib-flow's `fail-systemctl` stand-in. I read
the actual output:

- **install:**
  - exit 0. The log continues past the reload: `… update-initramfs -u -k all|systemctl daemon-reload|update-grub`;
  - the err file holds only
    `WARNING: systemctl daemon-reload failed (see above); systemd reads the nvidia-persistenced override at the next boot`;
  - `grub_report` and `Done. Reboot into 7.0.0-2027.28-n1x1 …` are printed;
  - the override is written, mode 644.
- **`--remove`:**
  - exit 0. The log is `… purge …|update-initramfs -u -k all|systemctl daemon-reload|update-grub`;
  - it warns `… systemd goes back to the packaged nvidia-persistenced unit at the next boot`;
  - it prints `Removed. GRUB boots the newest of Canonical's kernels again.`;
  - the override is gone, `flow_ours` reports `none`, and the state directory is removed.

#### Probe G2-A3

This probe captured check.sh's real output in the new case. It shows
`OK nvidia-persistenced override without the ordering cycle (F/override)` just before
`== Keyboard and touchpad …`, and `Result: 13 OK, 0 WARN, 0 FAIL`. That is exactly the test's
sed-derived expectation (match=yes), and it is `persistenced_status`'s OK string
(`lib-nvidia.sh:169`).

### Not verified

- Real `systemctl` behaviour. I did not run it, as the brief requires. The chroot point in
  G2-A7 rests on the string `Running in chroot, ignoring command '%s'` in this host's
  `libsystemd-shared-259.so`, and on systemd's verb dispatch as I know it (online-only verbs
  return 0 in a chroot). I did not execute it.
- CI on `5a87c2e`. I did not query it.

## Checklist Results

These results cover only the fix commit.

### 1. Panic & Crash Paths

No issues found. The `||` on `systemctl` removes a `set -e` exit. It adds none. The new test
code uses `cat` only on a file that the case itself creates, and the fence assertion fails
cleanly when the file is missing (V1).

### 2. Concurrency & Thread Safety

Not applicable. The commit changes no shared state and adds no concurrency.

### 3. Resource Management

No issues found. t-check-flow removes its `$FLOW/unit` and `$FLOW/override` after the new case,
and the later cases still pass with their 11/12 OK counts. `$FLOW/fence` lives under `$FLOW`,
which `flow_stubs` wipes (`rm -rf`).

### 4. Error Handling & System Boundaries

**G2-A1: fixed.**
- Both reload sites warn, then carry on.
- Install and `--remove` exit 0, run `update-grub` (and `grub_report` on install), and
  `--remove` clears its record (probe above).
- Two tests cover the fix, one for install and one for `--remove`. Each half is killed by its
  own test (A1-bare-apply, A1-bare-drop), so reverting to a bare reload fails the suite.
- The `|| true` and `|| die` variants are killed as well.

The warning is accurate, because systemd loads unit files at boot:
- the override is a full unit in `/etc/systemd/system` (`install.sh:13`). It shadows the
  packaged unit the next time systemd loads its units, at boot at the latest;
- after the drop, the packaged unit is the only one left;
- "(see above)" refers to `systemctl`'s own error on stderr, which install.sh doesn't redirect.

**G2-A7 (Nit, new), `scripts/lib-steps.sh:129` and `docs/install.md:70`.**
- **Problem:** the text gives "a chroot" as an example of a failing daemon-reload. systemd's
  `systemctl` treats daemon-reload as an online-only verb. In a chroot it logs
  `Running in chroot, ignoring command 'daemon-reload'` and exits 0, so no warning fires
  there. This is from inspection only (see Not verified).
- **Impact:** none on behaviour. The reader is misled about when the warning appears.
- **Fix:** give examples that really fail, for example "(systemd not running as PID 1, as in
  a container, or its bus unavailable)".

### 5. Input Validation & Security

Not applicable. There are no new inputs, no new capabilities and no new dependencies.

### 6. Semantic Correctness

- **G2-A4: fixed.** `docs/install.md:144` now says "After the purge, take it off …
  (`--remove` does this)". That matches `purge_kernels` (`lib-steps.sh:87–100`): apt purges
  first, and `nvidia_dkms_unbuild` runs only when the purge succeeds. `nvidia_dkms_unbuild`
  runs `dkms unbuild … -a <arch>`, with the architecture `dkms status` shows.
- **G2-A5: fixed.** The new bullet in the rehearsal's "Not covered here" is accurate:
  - at `6ef3980`, `do_remove` ran `nvidia_dkms_unbuild` before `"${APT[@]}" purge` (checked
    with `git show 6ef3980:scripts/install.sh`, lines 156–158);
  - `cf00af4` ("Purge our kernels before taking their NVIDIA builds off …") comes after it;
  - "DKMS 3.2.2 `unbuild` on scratch trees (no headers, no `build` link, no `modules.dep`)"
    matches the gate-2 probe.

  The bullet makes the only change to the rehearsal record (`git diff --numstat`: 5 lines
  added, 0 deleted, all in "Not covered here"). No recorded result is altered.
- The new install.md text in step 5 is accurate, apart from G2-A7's example. That text covers
  the reload after a write or a delete, the warning when the reload fails, and that
  `--remove` does the same.

### 7. Architecture & Design

No issues found. The fix stays in `persistenced_apply` and `persistenced_drop`, and the
stand-in records the fence where the apt-get stand-in already models nvidia-dkms's postinst.

### 8. Test Quality

**G2-A2: fixed.**
- M07 and the variant M07b are killed, each by exactly the new assertion.
- The assertion does not pass vacuously:
  - it sits right after `flow_machine` (which removes and recreates `$FLOW`) and one
    `flow_install`, so it cannot see a stale `$FLOW/fence` from an earlier case;
  - when the stand-in records nothing (V1), or nvidia-dkms is never installed (V2), it fails
    with an empty value;
  - the stand-in checks `$FLOW/dkms/nvidia.conf`, the same path `flow_install` gives install.sh
    as `NVIDIA_DKMS_CONF`.

**G2-A3: fixed.** M18 is killed, and the expected line is check.sh's real output (G2-A3
probe). M18b's survival is noted above. It is outside the finding's scope, and the unit tests
cover it.

The G2-A1 tests check both sides: the run succeeds (exit 0, `update-grub` and `Done`/`Removed`,
the override written or deleted, the record cleared), and it warns.

### 9. Code Organization

**G2-A6: fixed.** `tests/t-config-check.sh:3` and `tests/t-patch.sh:3` now say "eq, fails,
skip and $T", which run.sh defines (lines 17, 20, 28 and 38). No file under `tests/` uses
`$P` or `$OSI`, and no header still names them.

**G2-A8 (Nit, new; the omission predates the commit), `tests/lib-flow.sh:24–25`.**
- **Problem:** the header lists the `fail-NAME` files as `fail-apt-install, fail-apt-purge,
  fail-sim, fail-dkms-install, fail-update-initramfs, fail-update-grub`. The new
  t-persistenced-flow cases depend on `fail-systemctl`. The stand-in loop
  `for c in update-initramfs systemctl grub-set-default grub-reboot` generates it, together
  with `fail-grub-set-default` and `fail-grub-reboot`, but the header doesn't list them.
- **Impact:** a reader looking up the new test's switch won't find it in the header.
- **Fix:** add `fail-systemctl` (and the two grub ones) to the list.

## Severity Summary

- **Critical:** none.
- **Major:** none.
- **Minor:** none.
- **Nit:**
  - G2-A7: `scripts/lib-steps.sh:129` and `docs/install.md:70`, "a chroot" is a poor example
    of a failing daemon-reload;
  - G2-A8: `tests/lib-flow.sh:24–25`, the `fail-NAME` list omits `fail-systemctl`.

## Prior Finding Resolutions

| ID | Status at 5a87c2e | Evidence |
| --- | --- | --- |
| G2-A1 (Minor) | **fixed** | probe: install and `--remove` exit 0 with the warning, `update-grub` runs, and the record is cleared; A1-bare-apply, A1-bare-drop, A1-bare-both, A1-true-both and A1-die-both are all killed |
| G2-A2 (Minor) | **fixed** | M07 and M07b are killed by `install: /etc/dkms/nvidia.conf is there before …`; V1 and V2 show that it is not vacuous |
| G2-A3 (Nit) | **fixed** | M18 is killed; the expected line equals check.sh's output |
| G2-A4 (Nit) | **fixed** | `docs/install.md:144` "After the purge", matching `purge_kernels` |
| G2-A5 (Nit) | **fixed** | the new bullet is accurate against `6ef3980` and `cf00af4`; the rehearsal diff is +5/−0, in "Not covered here" only |
| G2-A6 (Nit) | **fixed** | both headers now match run.sh; no `$P` or `$OSI` remains |

**No G2-A finding is unresolved.** G2-A7 and G2-A8 are new nits, both open.

## What's Done Well

- The G2-A1 tests check both halves separately, with the exact warning text, and also check
  what must still happen (`update-grub`, `Done`/`Removed`, the record cleared). Each half of
  the fix has its own killing test.
- The fence record is made inside the apt-get stand-in, at the moment nvidia-dkms's postinst
  would run. So the test checks the order itself, not a symptom of it.
- The check.sh case derives its expectation from the all-well line with one inserted line,
  so the placement and the count of 13 are both checked.
