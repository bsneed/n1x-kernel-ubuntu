# Exit-gate review 2, slice B: resolution check of G2-B1 and G2-B2

## Summary

This check covers the `docs/rebase.md` step 4 change that answers G2-B1 and G2-B2 from
[2026-12-18-canonical-rc5-exit-gate2-B.md](2026-12-18-canonical-rc5-exit-gate2-B.md). The change
adds three things: a paragraph saying the series loop prints nothing when Canonical's last
carried patch differs from ours, a changelog command that prints the series subjects Canonical's
changelog names, and reworded rules. I ran the doc's blocks verbatim in bash and zsh.

- **G2-B1: fixed.** The case that went wrong (0010, 0011 and Canonical's own 0012 in the tree)
  now prints three subjects and leads to "compare by hand".
- **G2-B2: fixed.** `stopped:` now gives both causes.
- The verbatim 0010–0012 case still leads to "carried". The nothing-carried case still leads to
  "no longer fits", with no false "carried".
- **No new findings.**

This is a targeted check, not a full review.

## Scope and Evidence

- **Date:** the check ran 2026-12-19. The file name keeps the 2026-12-18 series date, as the
  brief set.
- **Source state:** a detached worktree at `6fc77e7534790df3a06b6822b8512a4b8e155364`, clean
  (`git status --porcelain --untracked-files=all` was empty before this report was written).
- **Change checked:** `git diff a7a89fa72f09179a02e8a578e86cd8c914b4c88d 6fc77e7 -- docs/rebase.md`.
  The commit in between, `16f8c53be6d57db6353b146c01ea70efd581aad4`, only adds the review report
  that raised the findings.
- **Independence:** I read the findings' text and their reproduction table in the prior report
  before running anything, because the brief points to them. I wrote the scenarios below myself.
- **Platform:** aarch64. `awk` is mawk (Ubuntu's default). bash, zsh 5.x and busybox awk were
  also used. gawk is not installed.

### Commands and results

1. **Extracting the blocks.** I copied the three step-4 blocks byte for byte with `sed -n` from
   `docs/rebase.md`: lines 128–138 (`P=…`), 154–163 (the series loop) and 173–176 (the
   changelog command). I ran them unchanged, with two exceptions. First, `T` lay under the
   scratch directory, not `/tmp`, as the brief requires. Second, the doc's `P=`/`T=` lines were
   replaced by `P=patches/ubuntu/0010-…patch` and `V=7.0.0-2027.28`.

2. **The changelog command on Canonical's real 7.0.0-2027.28 changelog.** I pointed `T` at the
   pristine `ref/linux-nvidia-bos-7.0.0` tree.
   - **Result:** no output in bash or zsh, as expected. The changelog has only two r8152 lines,
     "handle the return value of usb_reset_device()" and "fix incorrect register write to
     USB_UPHY_XTAL", and neither is in the series.
   - **Folded patch copies:** the same run against the folded and prefixed copies of item 3 also
     printed nothing.

3. **Subject extraction.**
   - **Real patches:** the command's `awk` part, run alone on the real 0010–0018, printed all
     nine subjects in full with `[PATCH] ` stripped. That held under mawk, under busybox awk
     (through a PATH shim) and under zsh. None of the real subjects is folded.
   - **Edited copies:** to test folding and prefixes, I edited copies of the patches:
     - 0013 got `[PATCH 4/9]`;
     - 0014 was folded twice, the second continuation starting with a tab;
     - 0016 got `[PATCH 7/9]`, folded right after the prefix;
     - 0018 got `[PATCH v2 9/9]` and was folded once, git style.
   - **Result:** the copies gave the same nine lines as the real patches (`diff` empty) under
     mawk, busybox awk and zsh.

4. **The changelog command on a copy of Canonical's changelog with series entries added** in
   Canonical's style. The added entries were wrapped at the width Canonical uses, with a 6-space
   continuation:
   - 0013, with the prefix `NVIDIA: SAUCE: `;
   - 0014, on one line;
   - 0016, wrapped before its last word and with the `NVIDIA: SAUCE: ` prefix;
   - 0018, wrapped before `RTL8157/RTL8159`.

   **Result:** in bash and zsh, the command printed exactly those four subjects. That held both
   for the folded and prefixed copies of item 3 and for the real patches.

5. **Step 4 end to end in a copy of the worktree** (`git archive HEAD`, with `build/dl/`
   symlinked to the pinned `.dsc`, `.orig.tar.gz` and `.diff.gz`). A `dpkg-source` wrapper first
   on PATH ran the real `/usr/bin/dpkg-source` and then changed the unpacked tree to stand for
   "Canonical carries X". When the case called for it, the wrapper also put series entries into
   `debian.nvidia-bos/changelog` (0010 and 0011 plain, 0012 with `NVIDIA: SAUCE:` and wrapped).
   Every run printed the wrapper's "applied" line; its error path was seen once, in a discarded
   first attempt where the shell did not split the case name.

   | Canonical's tree has | Changelog | Shell | Reverse | Forward | Loop | Changelog command | The doc's rule gives | Right? |
   |---|---|---|---|---|---|---|---|---|
   | 0010, 0011 and its own 0012 (one added line in `ocp_reg_w0w1`) | series entries | bash, zsh | 1 (hunk 3 of 10 FAILED) | 1 | nothing | 0010, 0011 and 0012 | no `carried:` but a subject: compare by hand | **yes** (G2-B1) |
   | the same | real | bash | 1 (1/10) | 1 | nothing | nothing | partly carried | no (see "Residual" below) |
   | 0010–0012 verbatim | series entries | bash | 1 (1/10) | 1 | carried 0012, 0011, 0010 | the three subjects | carried | yes |
   | 0010–0012 verbatim | real | zsh | 1 (1/10) | 1 | carried 0012, 0011, 0010 | nothing | carried | yes |
   | nothing of the series; a context line of 0010's hunk 1 changed | real | bash, zsh | 1 (10/10 FAILED) | 1 (hunk 1 FAILED) | nothing | nothing | no longer fits | **yes**, not misread as carried |
   | the same | an unrelated entry with "r8152: Add helper functions for SRAM2 access on RTL8156B" and "r8152: add helper functions for sram2" | bash | 1 (10/10) | 1 | nothing | "r8152: Add helper functions for SRAM2" | compare by hand | false positive, on the safe side |

   - **The doc's own number reproduces:** 0010–0012 makes 0010's reverse run fail 1 hunk of 10.
   - **False positives:** a subject inside a longer, unrelated changelog line matches, because
     `grep -F` matches substrings. The rule then says to compare by hand. That costs some work
     and can't delete or rebase a patch wrongly. The lower-case near miss "sram2" did not
     match.
   - **Residual:** the fix relies on Canonical's changelog naming the subject. If Canonical
     carries the series under other subjects, G2-B1's misreading comes back (row 2). Canonical's
     changelog lists each commit's subject, prefixes such as `NVIDIA: SAUCE:` still match, and a
     backport keeps upstream's subject. So I don't count this as a finding.

6. **Failure modes of the changelog command.** I tried two:
   - `T` unset;
   - running from outside the checkout (bash: awk "cannot open"; zsh: "no matches found").

   Each printed an error on stderr, printed nothing on stdout, and exited 0. Its empty output
   then reads as "no subject". This is recorded as context, not a finding: the error shows, and
   the step's other blocks need the same `T` and working directory and fail loudly without them.

7. **Hyphen wraps.** Canonical's changelog also breaks lines after a hyphen: 36 places, for
   example `idle-` / `capable`. There, `tr` gives `idle- capable`, so "`tr` undoes the
   wrapping" isn't true for every subject. None of 0010–0018's nine subjects has a hyphen, so
   this can't trigger for the series the command covers. It is context, not a finding.

8. **Reading for consistency.** The new paragraph, the "No `carried:` line and no subject" and
   "No `carried:` line but a subject" sentences, and the partly-carried bullet's new condition
   ("the loop above printed no `carried:` and the changelog names none of the series") agree.
   - **`stopped:` always follows a `carried:`:** the first patch the loop picks has just
     reversed in a dry run, so its real reverse succeeds. "No `carried:` but `stopped:`" can't
     happen, and "Either way" covers the two by-hand cases.
   - **The commits in the `stopped:` sentence:** the three IDs, 115553b80f77, b7ebbf9f7aea and
     f93836b23677, match `tests/t-r8152.sh:69`.
   - **Other mentions of the changelog:** step 2's mention (`rebase.md:32-34`) doesn't
     contradict the new text.
   - **The G2-B2 case was not re-run.** The loop is unchanged and upstream v7.2's `r8152.c` is
     not in the scratch area. I checked only that the new wording covers the reproduction
     recorded in the prior report (`carried:` 0018–0016, `stopped:` 0015, caused by the later
     commits).

9. **Links and anchors in `docs/rebase.md`:**
   - `../README.md#grub-which-kernel-boots`;
   - `ec-s2idle-test.md#the-staged-check-on-the-laptop`;
   - `../patches/ubuntu/README.md`;
   - `install.md#updates`.

   All four resolve, checked with a GitHub-slug check. A bad anchor I added as a negative control
   was caught. No other doc links to an anchor in `rebase.md`, and its headings are unchanged.

10. **The test suite.** `bash tests/run.sh` (with TMPDIR under scratch) gave
    `tests: 2334 passed, 0 failed, 4 skipped`, exit 0.
    - **Skips:** shellcheck ×3, not installed; and `dsc`, because there's no `build/dl/` in the
      checkout.
    - **Same as the prior report:** 2334/0/4.
    - **No test covers the doc's commands.** The suite doesn't run them, so items 2–5 are the
      only evidence for them.

## Checklist Results

Scoped to this docs change.

1. **Panic & Crash Paths:** not applicable (shell commands in a doc). Failure modes are in item 6.
2. **Concurrency & Thread Safety:** not applicable.
3. **Resource Management:** no issues found. The changelog command writes nothing, and the
   loop's tree is unpacked afresh, as the doc already says.
4. **Error Handling & System Boundaries:** no finding. A missing `T` or working directory
   surfaces on stderr only (item 6), and I counted that as context.
5. **Input Validation & Security:** no issues found. `grep -F` takes the subjects as fixed
   strings, and nothing is executed from the changelog.
6. **Semantic Correctness:** G2-B1 and G2-B2 are fixed (items 4, 5 and 8). There are no
   regressions in the carried and nothing-carried cases. The residuals are in items 5 to 7.
7. **Architecture & Design:** no issues found. The check sits where the misreading happened,
   and only for 0010–0018.
8. **Test Quality:** not applicable to the change. It is untested by the suite, as all of step 4
   is (item 10).
9. **Code Organization:** no issues found.

## Severity Summary

There are no new findings. Critical: none. Major: none. Minor: none. Nit: none.

## Prior Finding Resolutions

| ID | Status | Evidence |
|---|---|---|
| G2-B1 (Minor) | **Fixed** | Item 5, row 1, in bash and zsh: no `carried:`, the changelog command names 0010–0012 (one entry wrapped and prefixed), and the doc's rule says compare by hand. It no longer says rebase 0010. The verbatim and nothing-carried cases keep their outcomes (rows 3–5). It relies on the changelog naming the series (row 2), as the finding's suggested fix did. |
| G2-B2 (Nit) | **Fixed** | `rebase.md:183-185` now gives "or later commits in Canonical's tree changed its lines", naming the three upstream commits `t-r8152.sh` names. The action, compare by hand, is unchanged. |

Unresolved: none.

## What's Done Well

- The command handles what the prior fix suggestion left open:
  - folded `Subject:` headers;
  - `[PATCH n/9]` and `[PATCH v2 n/9]` prefixes;
  - Canonical's wrapping, through `tr`;
  - the different behaviour of mawk, busybox awk and zsh.

  It does this without a helper function.
- Treating a changelog hit as "compare by hand" rather than "carried" means a false positive
  costs only time.

## Scratch

`verify-g2b/` held:

- the extracted blocks;
- the `dpkg-source` wrapper and the case driver;
- the copied worktree and the folded patch copies;
- the synthetic changelog inserts;
- the logs and the unpacked trees.

All of it was deleted after this report was written. The empty `verify-g2b/` directory, which
existed before the check, is left. Nothing is kept.
