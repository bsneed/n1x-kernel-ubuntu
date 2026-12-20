# Resolutions: review round 2 of NVIDIA 0009 on the rc5 base

[The round-2 report](2026-12-19-nvidia-0009-rereview.md) reviewed `1ae5b06`. Each of its four
findings is fixed. Line numbers are of the tree with these fixes applied.

| ID | Severity | Resolution |
| --- | --- | --- |
| R2-01 | minor | Fixed. The hook still exits 0, as the report and round 1 both concluded. Its three "no NVIDIA driver for K" warnings now go through `nodriver` (`nvidia-dkms/kernel-postinst:60-63`), which adds what `nvidia_left_note` says: "so it boots without a display driver; GRUB boots it by default if it is the newest kernel. Boot Canonical's kernel from GRUB's Advanced options until this is fixed." Each warning then gives its own way out:<br>- no other version (`:71`): `sudo apt install nvidia-dkms-620-open`, then run the hook again;<br>- an older `/etc/dkms/nvidia.conf` (`:79`): `sudo bash scripts/install.sh` in the checkout writes the current one (check.sh's advice too), then run the hook again;<br>- Ubuntu's fails too (`:80`): its `make.log`, then run the hook again.<br>`docs/install.md:58-64` is now conditional: the kernel "boots with a driver, without 0009, if Ubuntu's builds; if that fails too, it has none, and the hook says so and how to boot Canonical's kernel".<br>Tests: `tests/t-nvidia-hook.sh:31-32` (`nodrv`) and the five no-driver assertions at `:47-48`, `:50-51`, `:64-65`, `:67-68` and `:70-71`. They cover all three warnings, the first two reached from both the 77 and the failed-build paths. Each matches the whole line (`grep -cxF`). |
| R2-02 | nit | Fixed. When another build's `dkms unbuild` fails after ours built, the loop now warns itself and names that build, its unbuild's exit status, and the way out (`nvidia-dkms/kernel-postinst:38-51`): "nvidia/V' (A') did not step aside on K (dkms unbuild exit N), so nvidia/V, built, is not installed over it. Once it is off K (sudo dkms unbuild …): sudo <hook> K". `aside` suppresses the make.log warning on that path (`:58`), and the kernel still gets "keeps nvidia/…" for the build that stayed.<br>Test: `tests/t-nvidia-hook.sh:76-81`. The DKMS sequence is unchanged. A new assertion checks the warning, the "keeps" line, that there are exactly 2 warnings, and that neither `make.log` nor "failed on" appears (`1\|1\|2\|0`). |
| R2-03 | nit | Fixed. `docs/install.md:63-64`: "…until it is fixed, and nothing of ours may block Ubuntu's upgrades." `N3` no longer appears in README, `docs/*.md` (apart from review and rehearsal records), `scripts/` or `nvidia-dkms/`. The tests' comments and test names still use it as the brief's label (`t-install-flow.sh`, `t-bump-flow.sh`, `t-check-flow.sh`, `t-nvidia-pkg.sh`, `t-nvidia-hook.sh`). The finding was about the user doc, so those are unchanged. |
| R2-04 | nit | Fixed. `docs/rebase.md:249` (step 1 opens with `R=$(pwd)  # the checkout`) and `:275` (step 4 starts with `cd "$R"`). Reading steps 1-5 through, three more paths did not resolve from step 1's `cd`, and they now do:<br>- step 2 edits `$R/sources` (`:258`);<br>- step 3 copies to `$R/tests/fixtures/…` (`:273`) and says "In the checkout (`$R`)" (`:261`);<br>- step 5 runs `check.sh` "in the checkout" after the reboot, and deletes `~/n1x-nvidia-620.85.03` by name, because the new shell has neither `$R` nor `$NV` (`:288-290`).<br>Step 3's `patch -d ~/…` and `<$R/…`, and step 4's `--tarball ~/…` and `--out out` (run in `$R`), resolve as written. |

Related records kept true:
- `docs/rehearsal/2026-12-19-nvidia-0009.md`, "Review round 1: re-run": its "nothing else changed" now also names the round-2 rewording. None of the messages it quotes changed: the build-failure warning and the "installing Ubuntu's" line are the same.
- `docs/reviews/2026-12-19-nvidia-0009-initial-resolutions.md`: a note says that round 2 reworded these messages and install.md's sentence, and that its line numbers are of `1ae5b06`.

## Evidence

- **New assertions fail without the fixes.** The pre-fix `kernel-postinst` (byte-identical to
  `git show HEAD:nvidia-dkms/kernel-postinst`) went into a copy of `scripts/`, `tests/` and
  `nvidia-dkms/` in scratch. `tests/t-nvidia-hook.sh` alone, with the new assertions, gives
  26 passed and 6 failed there. The 6 failures are exactly the five R2-01 assertions and the
  R2-02 one; the R2-02 one gives `0|1|2|1` against the expected `1|1|2|0`. The same file against
  the fixed hook gives 32 passed and 0 failed.
- **The gate** (`bash tests/run.sh` with `TMPDIR` in scratch and W1's shellcheck 0.11.0 on PATH):
  2542 passed, 0 failed, 1 skipped (Canonical's `.dsc`), exit 0. The baseline at `7abc185` was
  2541/0/1; the one extra pass is R2-02's new assertion.
- **shellcheck** 0.11.0 on CI's list (`.github/workflows/build.yml`): exit 0.
- **`sh -n` and `dash -n`** on the five package scripts: clean.
- **Not verified:** a chroot or hardware run of the new messages. They are reached only through
  `tests/lib-nvidia-pkg.sh`'s dkms stand-in.
