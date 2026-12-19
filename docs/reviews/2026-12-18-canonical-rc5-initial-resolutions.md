# Resolutions: review round 1 of the move to Canonical's 7.0.0-2027.28

Round 1 reviewed `dee2882` in two slices:
- [review-A](2026-12-18-canonical-rc5-review-A.md): build, install, GRUB and NVIDIA scripts and their tests;
- [review-B](2026-12-18-canonical-rc5-review-B.md): patches and docs.

C-1 was the coordinator's own note. Both reviewers confirmed it, as A-1 and B-1.

| ID | Severity | Resolution |
| --- | --- | --- |
| A-1 / B-1 / C-1 | major | Fixed. On the ProArt P16, check.sh no longer tells you to remove `gpiolib_acpi.ignore_wake`.<br>With the parameter set it reports OK: the parameter is kept for Canonical's kernel and for deep sleep, and 0004 is inactive while it is set.<br>Without it, check.sh WARNs that suspend on Canonical's kernel, and in deep sleep, wakes within seconds (`scripts/lib-ec-wake.sh`).<br>Tests: `tests/t-ec-wake.sh` covers both branches; `tests/t-check-flow.sh` runs check.sh as a whole.<br>Docs: README, TODO, `docs/ec-s2idle-wake.md`, `patches/ubuntu/README.md` and the 0004 header now say to keep the parameter, and the 0004 header change touches the header only (its hunks are byte-identical). |
| A-2 | major | Fixed. The top-level flows now run in tests against stand-in system commands (`tests/lib-flow.sh`):<br>`tests/t-install-flow.sh` covers install, re-run, rollback and refusals;<br>`tests/t-remove-flow.sh` covers `install.sh --remove`;<br>`tests/t-check-flow.sh` covers check.sh;<br>`tests/t-build-flow.sh` covers build.sh.<br>Test seams: install.sh runs `main` only when executed; check.sh and lib-nvidia.sh take overridable paths.<br>All 15 surviving mutants from review-A are now killed, along with five new ones; the grep-only order tests are gone. |
| A-3 | minor | Fixed. `unsigned_modules` (`scripts/lib-build.sh`) decompresses `.ko.zst`, `.ko.xz` and `.ko.gz`. It fails when there is no module outside `drivers/staging`, or when a module can't be read. Tests: `tests/t-modsign.sh`, `tests/t-build-flow.sh`. |
| A-4 | minor | Fixed (comments and docs). rtx24's initramfs is dracut's: dracut 110-11ubuntu0.1 is installed, initramfs-tools is not, and `update-initramfs` belongs to dracut.<br>In rtx24's journal NVIDIA loads after the switch to the root file system, so it comes from `/lib/modules`.<br>The comments in install.sh and check.sh, and `docs/install.md`, say so. install.sh's `update-initramfs -u -k all` is unchanged and still needed. |
| A-5 | nit | Fixed. Rewrapped the long line in `docs/install.md`. |
| A-6 / B-3 | minor / nit | Fixed. Moved the hardware-test detail out of `docs/ec-s2idle-wake.md` (now 274 lines) into `docs/ec-s2idle-test.md` (100). README is 299 lines. |
| B-2 | minor | Fixed. `docs/rebase.md` now checks a failing patch on a freshly unpacked tree, with only the earlier patches applied; a partial carry is rebased, not deleted. Coordinator check on a fresh unpack of 7.0.0-2027.28, using 0004:<br>not carried: reverse 1, forward 0;<br>only `kernel/irq/pm.c` carried: reverse 1, forward 1, with pm.c reported "previously applied";<br>fully carried: reverse 0. |
| B-4 | nit | Fixed. `docs/ec-s2idle-wake.md` and the 0004 header now name NVIDIA 620.85.02 as the version searched. |
| B-5 | nit | Fixed. The example log uses `IRQ <n>`: 69 on Canonical's kernel, 72 on 7.3. |

Evidence for the fixes:
- `bash tests/run.sh`: 2289 passed, 0 failed, 1 skipped (Canonical's `.dsc` not downloaded), with shellcheck 0.9.0 on PATH.
- shellcheck 0.9.0, run with CI's command: clean.
- No kernel input changed, so the full build recorded in `docs/rehearsal/2026-12-18-canonical-rc5.md` still stands.
