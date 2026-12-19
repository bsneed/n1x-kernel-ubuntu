# Resolution check 2: exit-gate review 2, slice A (G2-A7, G2-A8) and the gate-2 resolutions, PR #8

Prior report: [2026-12-18-canonical-rc5-exit-gate2-resolution-check-A.md](2026-12-18-canonical-rc5-exit-gate2-resolution-check-A.md).

## Summary

Commit `ee7e08f` fixes both nits from slice A's first resolution check, and adds the second exit
gate's resolutions record.

- **G2-A7: fixed.** I ran real `systemctl daemon-reload` in unprivileged namespaces. In a chroot
  it prints `Running in chroot, ignoring command 'daemon-reload'` and exits 0. With no systemd as
  PID 1, or with no manager socket, it exits 1. The new examples ("systemd not PID 1, as in a
  container, or its bus down/unavailable") are the cases that really fail.
- **G2-A8: fixed.** The header now lists all nine `fail-NAME` switches that the stand-ins honour.
- **The resolutions doc is accurate,** with one nit:
  - **G2-A9 (Nit):** "Only 0004's commit message changed in `patches/`" leaves out
    `patches/ubuntu/README.md`, which also changed. The build doesn't apply that file, so the
    conclusion (no kernel input changed) still holds.

The suite passes (2341 passed, 0 failed, 1 skipped) and shellcheck 0.9.0 is clean. This is a
targeted check, not a full review.

## Scope and Evidence

- **Date:** 2026-12-19. The file name follows the 2026-12-18 series.
- **Commit checked:** `ee7e08f985f544b85af278e9c8256c32c0db92cd`, parent
  `5a87c2e3fc84b24e62cfb80d5a02f62969032ca7`.
- **Source state:** the worktree was clean, detached at `ee7e08f`. The only untracked input is
  this report, written after the checks.
- **Scope:**
  - G2-A7 and G2-A8;
  - every statement in `docs/reviews/2026-12-18-canonical-rc5-exit-gate2-resolutions.md`,
    checked against:
    - the four gate-2 reports (exit-gate2-A, exit-gate2-B, resolution-check-A and
      resolution-check-B);
    - commits `6fc77e7`, `5a87c2e` and `ee7e08f`;
    - the code;
  - CI's gates on the head.
- **Independence:** I read the commit message and the resolutions doc before checking. Every
  verdict below rests on runs or on diffs, not on those texts.
- **Isolation:**
  - the systemctl probes ran under `unshare -rm` (and `-p --mount-proc`), with a tmpfs over
    `/run`, so the host's manager sockets were unreachable. There was no sudo;
  - afterwards, `systemctl is-system-running` said `running` and the host's `/run` was
    unchanged;
  - scratch and TMPDIR were under `n1x-loops-scratch/canonical-rc5-pr1/verify-g2a/`, which I
    emptied afterwards.

### Commands and results

| Command | Result |
| --- | --- |
| `bash tests/run.sh` in the worktree, with shellcheck 0.9.0 first on PATH and TMPDIR in scratch | exit 0: `tests: 2341 passed, 0 failed, 1 skipped`. The skip is `dsc` (no `build/dl`); the three shellcheck tests ran |
| CI's `shellcheck scripts/*.sh tests/*.sh nvidia-dkms/postinst nvidia-dkms/prerm nvidia-dkms/postrm` with 0.9.0 (`.github/workflows` line 26) | exit 0, 0 bytes of output |
| `wc -l` of the commit's 5 files | the largest is `tests/lib-flow.sh` with 256. All are under 300 |
| `git show ee7e08f \| grep -inE 'claude\|anthropic\|co-authored\|generated with\|copilot\|\bAI\b\|openai\|chatgpt\|llm'` | one hit: check-A's own record of that grep command (line 88). There is no attribution in the diff or the message |
| `git diff --stat 1d81097 ee7e08f -- patches config sources` | two files: 0004 (+9/−5) and `patches/ubuntu/README.md` (+22/−9) |
| 0004 at `1d81097` and at `ee7e08f`, from its `---` line on | identical. Both hunks are in the commit message (above line 205/209) |
| `git diff 1d81097 ee7e08f -- scripts/build.sh scripts/lib-build.sh` | only the post-build signature gate (`unsigned_modules`, `module_tail`). It doesn't change what is built. `lib.sh`, `container-build.sh`, `build-deps.txt` and `nvidia-dkms/` are unchanged |
| This head's `unsigned_modules` on the rehearsal image (`int/a1/out/…deb`, SHA-256 `e6cff56ea6f772dc…`, `SOURCE` 1d81097), extracted to scratch | exit 0: 8546 `.ko` and 0 unsigned outside `drivers/staging`. So the stricter gate added after `1d81097` accepts that build |
| `docs/rebase.md`'s changelog command, verbatim, on Canonical's `debian.nvidia-bos/changelog` (7.0.0-2027.28, `ref/`) | no output. `grep` exits 1, and the changelog has 2 lines with `r8152`. It names none of the subjects |

### The systemctl probes (G2-A7)

The probes used the host's systemd 259 (259.9-0ubuntu0.1). Each probe below ran under
`timeout 60`.

| Probe | Setup | Output | Exit |
| --- | --- | --- | --- |
| A | `unshare -rm`, not a chroot, `/run` empty | `System has not been booted with systemd as init system (PID 1). Can't operate.` | 1 |
| A′ | own PID ns (PID 1 is bash), not a chroot, `/run` empty | the same | 1 |
| E | own PID ns, not a chroot, `/run/systemd/system` present, no manager socket | `Failed to connect to system scope bus via local transport: No such file or directory` | 1 |
| B′ | own PID ns, chroot (binds of `/usr` and `/etc`), `/proc` mounted | `Running in chroot, ignoring command 'daemon-reload'` | **0** |
| B″ | as B′, with `SYSTEMD_IGNORE_CHROOT=1` | not booted with systemd as PID 1 | 1 |
| C | chroot, no `/proc` | warns that `/proc/` is not mounted, then `Running in chroot, ignoring command 'daemon-reload'` | **0** |

Probe B (a chroot in a user namespace, without its own PID ns) exited 1. But there, host PID 1's
`/proc/1/root` can't be read, so systemctl can't detect the chroot. A real chroot entered as root
can read it, which is B′. Both kinds of real chroot (B′ and C) exit 0, so the old example was
wrong and the new ones are right.

## Checklist Results

These results cover only `ee7e08f`.

### 1. Panic & Crash Paths

Not applicable. The commit changes only comments and docs.

### 2. Concurrency & Thread Safety

Not applicable. The commit has no code change.

### 3. Resource Management

Not applicable. The commit has no code change.

### 4. Error Handling & System Boundaries

**G2-A7: fixed.**
- `scripts/lib-steps.sh:129–131` and `docs/install.md:70–72` now give "systemd not PID 1, as in a
  container" and "its bus down" (install.md: "unavailable") as the cases where the reload fails.
- Probes A, A′ and E show that each of these fails (exit 1), which triggers the `|| warn`.
- Probes B′ and C show that a chroot exits 0, so no warning fires there. The examples now match
  what systemd does.

Context, not a finding: containers that run systemd as PID 1 (nspawn, LXD) reload normally. The
text states the condition (systemd not PID 1) and gives a container only as an example of it,
which is accurate.

### 5. Input Validation & Security

Not applicable. The commit adds no inputs, capabilities or dependencies.

### 6. Semantic Correctness

I checked the resolutions doc line by line.

- **Opening paragraphs.** Both slices passed with no Critical or Major finding: exit-gate2-A's
  "Verdict: PASS" and exit-gate2-B's "passes the exit gate", with both severity summaries showing
  none. Every earlier finding is fixed, with no regression:
  - exit-gate2-A's table covers A-1 to A-6, R2-1, R2-3 and G-A1 to G-A4;
  - exit-gate2-B's table covers G-B1, G-B2, B-1 to B-5 and R2-2.

  The links to the two checks resolve.
- **G2-B1 and G2-B2.** These rows match `6fc77e7`'s diff:
  - the `awk` joins folded `Subject:` headers, and `tr` undoes the wrapping;
  - the new rules give "compare by hand" when the changelog names a subject, and "partly
    carried" only when it names none;
  - `stopped:` names the three upstream IDs.

  They also match check-B: bash and zsh, the G2-B1 row, and the verbatim and nothing-carried
  rows unchanged. I reproduced the claim that the real changelog names none of the subjects
  (see the table above).
- **G2-A1 to G2-A6.** These rows match check-A's resolution table and probes:
  - A1-bare, A1-true and A1-die are killed;
  - M07 and M07b are killed, and V1 shows that the assertion fails when nothing is recorded;
  - M18 is killed. The case uses rtx24's unit and install.sh's override with "13 OK"
    (`tests/t-check-flow.sh:49–53`);
  - the rehearsal diff is +5/−0, and says "DKMS 3.2.2's `unbuild` on scratch trees … and with
    the tests' stand-ins";
  - the headers name eq, fails, skip and `$T`.
- **G2-A7 and G2-A8.** These rows match this commit. G2-A7's reason, that a chroot is skipped
  with exit 0, is confirmed by probes B′ and C.
- **Evidence.**
  - The test counts are reproduced exactly: 2341 passed, 0 failed, 1 skipped (`.dsc`).
  - shellcheck is reproduced clean.
  - No kernel input has changed since `1d81097`: `config/` and `sources` are unchanged, and
    0004's patch body is byte-identical from `---` on. The build-script changes are only the
    post-build gate, and that gate accepts the rehearsal image.
- **G2-A9 (Nit, new), `docs/reviews/2026-12-18-canonical-rc5-exit-gate2-resolutions.md:31`.**
  - **Problem:** "Only 0004's commit message changed in `patches/`" is literally untrue.
    `patches/ubuntu/README.md` also changed (+22/−9) between `1d81097` and `ee7e08f`.
  - **Impact:** none on the conclusion. `apply_patch_dir` (`scripts/lib.sh:103`) applies only
    `*.patch`, so the README is no kernel input. A reader who runs the cited `git diff` sees two
    files where the doc promises one. Slice B's report (`exit-gate2-B.md:101`) words it the same
    way.
  - **Fix:** "Only 0004's commit message changed among the patches (`patches/ubuntu/README.md`
    changed too, but the build doesn't apply it)".

**Not verified:** "Slice A's first run stopped partway when its session died, and left no
findings. It was run again from scratch, without seeing the earlier attempt." No report in
`docs/reviews/` records that first run. exit-gate2-A's Independence note says only that it read
no earlier reports before its findings. This is the coordinator's own account, and I can neither
confirm nor refute it from the repository.

Context, not a finding: "the rehearsal's `.deb`s … are still the build of this branch" means the
same kernel inputs, as the rehearsal itself frames it (`docs/rehearsal/…:74`). A rebuild at
`ee7e08f` would not match those SHA-256s byte for byte, because `SOURCE_DATE_EPOCH` and
`out/SOURCE` come from the commit (`scripts/build.sh:52–54, 128`).

### 7. Architecture & Design

Not applicable. The commit has no code change.

### 8. Test Quality

**G2-A8: fixed.** I grepped `tests/lib-flow.sh` for `fail-`. The stand-ins honour these
switches:
- `fail-sim` (line 70);
- `fail-apt-$verb` (74). install.sh calls `${APT[@]}` only with `install` (`install.sh:104`)
  and `purge` (`lib-steps.sh:91`), so that gives `fail-apt-install` and `fail-apt-purge`;
- `fail-dkms-install` (128);
- `fail-update-grub` (159);
- `fail-$c` (166), for `update-initramfs`, `systemctl`, `grub-set-default` and `grub-reboot`.

That makes nine, and the header at lines 24–26 lists exactly those nine.

### 9. Code Organization

No issues found. The comment rewrap in `lib-steps.sh` keeps the file's style. All the changed
files are under 300 lines.

## Severity Summary

- **Critical:** none.
- **Major:** none.
- **Minor:** none.
- **Nit:** G2-A9, `docs/reviews/2026-12-18-canonical-rc5-exit-gate2-resolutions.md:31`. The
  sentence "only 0004's commit message changed in `patches/`" leaves out
  `patches/ubuntu/README.md`.

## Prior Finding Resolutions

| ID | Status at ee7e08f | Evidence |
| --- | --- | --- |
| G2-A7 (Nit) | **fixed** | Probes A, A′ and E fail with exit 1, which are the new examples. B′ and C (chroots) exit 0, which was the old, wrong example. The text is at `lib-steps.sh:129–131` and `install.md:70–72` |
| G2-A8 (Nit) | **fixed** | The header lists all nine switches that the stand-ins honour (grep above) |

G2-A1 to G2-A6 were found fixed at `5a87c2e` by the prior check. `ee7e08f` changes none of their
code or tests, and the suite still passes.

**G2-A7 and G2-A8 are fixed. G2-A9 (Nit) is new and open.**

## What's Done Well

- The G2-A7 wording names the condition (systemd not PID 1, or its bus down) rather than an
  environment, which is how systemctl actually decides.
- The resolutions record cites commits for each fix and gives evidence counts that reproduce
  exactly.
