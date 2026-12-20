# Resolutions: exit gate of NVIDIA 0009 on the rc5 base

The exit gate reviewed `6bee0a6` in two slices: [slice A](2026-12-19-nvidia-0009-exit-gate-A.md)
(packaging and scripts) and [slice B](2026-12-19-nvidia-0009-exit-gate-B.md) (tests, docs and
the rehearsal). Both passed, with no critical or major finding. Every minor finding and nit is
resolved below.

| ID | Severity | Resolution |
| --- | --- | --- |
| EGA-01 | minor | **Fixed.** `nvidia_patch_status` takes an 8th argument, the version this checkout builds ours for. check.sh passes `NVIDIA_VERSION` (`scripts/check.sh:98-99`). When ours is not installed and that version is not the user space's, check.sh now says `patches/nvidia/0009 is not applied: n1x-nvidia-dkms-620-open is not installed, and this checkout builds it for 620.85.02, not for the NVIDIA user space 620.85.03, so DKMS uses Ubuntu's unpatched driver (USB-C outputs show as Unknown-N). Rebuild it: docs/rebase.md` (`scripts/lib-nvidia.sh:196-198`). With a matching user space it still says to run install.sh.<br>Tests: unit cases in `tests/t-nvidia.sh:140-149` (a newer and an older user space, the matching case, and the installed cases unchanged), and a check-flow case for the state the reviewer reproduced (`tests/t-check-flow.sh:115-118`). `docs/rebase.md:240-243` quotes both lines. |
| EGA-02 | minor | **Fixed.** `nvidia-dkms/postrm` now finds the installed n1x kernels by the image's `/lib/modules/K/kernel`, not by `build/` (the headers' link), so a kernel without headers is seen too (`:23`). For each one left with no installed build, it warns through `nodriver`, the hook's text, with the way out (`:14-16`):<br>- no headers (`:31`, `:33`): `sudo apt install linux-headers-K`, then `dkms install …`; or `linux-headers-K nvidia-dkms-620-open` if Ubuntu's source is absent too;<br>- no Ubuntu source at the user space's version, or no user space (`:36`): `sudo apt install nvidia-dkms-620-open`;<br>- Ubuntu's build fails (`:42`).<br>It still exits 0. The package scripts run without the repo, so the text is duplicated; `tests/t-nvidia-pkg.sh:132-134` pins postrm's `nodriver()` byte-equal to kernel-postinst's.<br>Tests (`tests/t-nvidia-pkg.sh:104-134`): both of the reviewer's cases, plus a failed build, no user space, Ubuntu's already installed, Canonical's kernel, headers left from a removed image, and no dkms. `docs/install.md:183-187` says so. |
| EGA-03 | nit | **Fixed.** When a fresh install's driver check fails and the kernel still has another installed build (Ubuntu's, given by the hook), install.sh reads it before the rollback. It then dies with `… install.sh took K off again rather than leave it on DKMS's nvidia/620.85.02, which is not the driver this install is for (Ubuntu's, without patches/nvidia/0009)` (`scripts/install.sh:130-140`). The "no other display driver" text is kept for the case with no driver at all. The header (`:26-30`) and `docs/install.md:68-70` now say a new kernel is taken off when it lacks the driver chosen for it, even if it has Ubuntu's.<br>`nvidia_installed_version` (`scripts/lib-steps.sh:109-113`) is shared with `nvidia_left_note`.<br>Tests (`tests/t-install-flow.sh:82-98`): the whole messages for no driver, Ubuntu's, and another build of ours. |
| EGB-01 | minor | **Fixed, both parts.**<br>(1) The test build applies what our dkms.conf's `PATCH[]`/`PATCH_MATCH[]` list for the test kernel, not a hard-coded name (`scripts/nvidia-dkms.sh:79-87`). The release comes from the headers' `include/config/kernel.release`. The selection is `dkms_patches` (`scripts/lib-build.sh:125-137`), DKMS 3.2.2's `read_conf` rule copied (`/usr/sbin/dkms:806-810` of 3.2.2, in W1's rtx0 chroot). A `PATCH[]` with no file, or a patch that does not apply, stops the build. Unit tests: `tests/t-build.sh:11-21`. Flow tests (`tests/t-build-flow.sh:205-214`): a matching extra patch applied, a non-matching one not applied, a missing file refused.<br>(2) `dkconf` prints every `PATCH[i]` DKMS applies for our kernel, as `PATCH NAME MATCH`. NAME drops Ubuntu's `buildfix_kernel_` and our `ubuntu-` prefix, with `_` as `-` (`tests/t-nvidia-pkg.sh:33-45`). `docs/rebase.md:272-280` step 3 now says each carried patch needs a `PATCH[n]`/`PATCH_MATCH[n]` pair and gives the file name to use. Reviewer B's G01 and G02 are killed. |
| EGB-02 | minor | **Fixed.** Ours' 19 status cases are now two lists (`tests/t-nvidia-conf.sh:46-51`). The fence runs over both lists, plus two dpkg-query failures, with ours active (`:74-89`). For each one it asserts `build skip` (ours builds, Ubuntu's steps aside) or `skip build`. F06 (`[ih]??*`) is killed, by `iH` and `in`. |
| EGB-03 | nit | **Fixed.** The 7.3 and debug-flavour hook case now has headers for both kernels (`tests/t-nvidia-hook.sh:21-23`). The rmhook case gives both a build (`:99-102`), so only the kernel pattern keeps the hooks off them. H09 and R04 are killed by t-nvidia-hook.sh alone. |
| EGB-04 | nit | **Fixed.** When ours is not for the user space (77) and Ubuntu's skips too (77), the hook now warns through `nodriver`. The warning names a `BUILD_EXCLUSIVE_*` setting in Ubuntu's dkms.conf or `/etc/dkms/nvidia.conf` (`nvidia-dkms/kernel-postinst:79-86`). The "older install.sh" wording is kept only where ours failed for another reason (`rc != 77`), the case it is true for. The test asserts the whole new warning, one warning in all, and no "older install.sh" (`tests/t-nvidia-hook.sh:45-50`). `docs/install.md:61-62` says so. |
| EGB-05 | nit (pre-existing) | **Fixed.** `tests/t-steps.sh:7-10` sources `lib-nvidia.sh` and `lib-install.sh` before `lib-steps.sh`. Run alone: 54 passed, 0 failed. Before the fix it failed (`NVIDIA_DKMS_MARK: unbound variable`). |

The rehearsal (`docs/rehearsal/2026-12-19-nvidia-0009.md:202-204, 244-248`) notes what changed
after it ran: the postrm's new warnings and the image-based kernel lookup, the hook's 77/77
warning, and the test build's extra `applied` line. None of the lines it quotes was reworded.

Evidence:
- `bash tests/run.sh` (TMPDIR in scratch, W1's shellcheck 0.11.0 on PATH): 2585 passed, 0 failed,
  1 skipped (`dsc`: no `build/dl`). The baseline at `9461f60` was 2542/0/1.
- shellcheck 0.11.0 on CI's list: clean. `sh -n` and `dash -n` on the five package scripts:
  clean. `bash -n` on `scripts/*.sh tests/*.sh`: clean.
- The new tests on the pre-fix tree (`9461f60`'s scripts, this change's `tests/`): 20 assertions
  fail. They cover each of EGA-01, EGA-02, EGA-03, EGB-01 (1) and EGB-04, and the postrm/hook
  text pin. EGB-05: the pre-fix t-steps.sh fails alone.
- Mutants, each in a copy with one change:
  - G01 and G02 (Ubuntu's fixture gains a 7.0 patch, or one for all kernels): killed by
    t-nvidia-pkg (55/1 each); at `9461f60` they survive (49/0).
  - F06 (the fence's `[ih]??*`): killed by t-nvidia-conf (324/2); at `9461f60` it survives the
    same files (389/0).
  - H09 and R04 (the hooks' kernel pattern unanchored): killed by t-nvidia-hook alone (32/1 and
    31/2); at `9461f60` they survive it (33/0).
- Real dpkg and dkms 3.2.2: three rootless copies of W1's `r1` (ours installed), with the new
  postrm in dpkg's info directory.
  - Ubuntu's DKMS package removed, then ours purged: the "DKMS has no Ubuntu nvidia 620.85.02"
    warning, exit 0.
  - The kernel's headers removed, then ours purged: the "no headers" warning with the
    `dkms install` command, exit 0.
  - Image, headers, ours and Ubuntu's purged in one apt run (as `--remove` does): the image
    went before ours, and there was no warning.

  The copies were deleted afterwards.
- No kernel input changed. `nvidia-dkms/dkms.conf` is unchanged.

## The owner's ruling and the verification

EGA-01 and EGA-02 were raised as new correctness findings at the exit gate, which the brief says
go to the owner. The owner ruled (2026-12-19): fix all eight and verify them once. That one
verification is the last review on PR #9. If it finds a fix wrong or incomplete, correct that fix,
confirm it with its tests, and stop, without another reviewer. Then mark the PR ready once CI on
the final head is final and green.

The verification is in
[2026-12-19-nvidia-0009-exit-gate-verification.md](2026-12-19-nvidia-0009-exit-gate-verification.md).
It was done at `d1fc06a`, and all eight are VERIFIED-FIXED: each fix was reverted, and its new
tests then failed. `tests/run.sh` passes 2585/0/1. Outside scope it notes one ordering already
disclosed above: a purge that removes ours before the n1x image could print a "no NVIDIA driver"
warning for a kernel about to go. That is a message only, not reproduced, and left as is.

After the verification, CI's lint failed on `d1fc06a`. Its shellcheck, older than the local
0.11.0, flagged SC2015 on a line the EGB fix added (`scripts/nvidia-dkms.sh`, the
`kernel.release` read). The line was rewritten as an assignment and a separate test, which
behaves the same: a missing or empty `kernel.release` still dies, and a probe checked both cases
and the good one. `tests/run.sh` passes 2585/0/1 and shellcheck exits 0. Per the ruling, no
further review was run.
