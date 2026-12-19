# Resolutions: second exit gate of the move to Canonical's 7.0.0-2027.28

The second exit gate was a fresh, full review of `a7a89fa`, in two slices:
[slice A](2026-12-18-canonical-rc5-exit-gate2-A.md) (the machinery) and
[slice B](2026-12-18-canonical-rc5-exit-gate2-B.md) (the patches and the docs). Both passed, with
no critical or major finding. Slice A's first run stopped partway when its session died, and left
no findings. It was run again from scratch, without seeing the earlier attempt.

Every earlier finding (rounds 1 and 2, and G-A1 to G-A4, G-B1 and G-B2 from the first gate) was
found fixed, with no regressions. Each new finding below was fixed and then checked by a separate
review: [slice A's check](2026-12-18-canonical-rc5-exit-gate2-resolution-check-A.md) and
[slice B's check](2026-12-18-canonical-rc5-exit-gate2-resolution-check-B.md).

| ID | Severity | Resolution |
| --- | --- | --- |
| G2-B1 | minor | **Fixed** (`6fc77e7`). `docs/rebase.md` step 4: when the series loop prints no `carried:`, a command now lists the series' subjects that Canonical's changelog names. It joins folded `Subject:` headers and Canonical's wrapped lines. If any is named, compare by hand; "partly carried, rebase" applies only when none is. Checked by running the doc's blocks verbatim in bash and zsh: the G2-B1 case now leads to "compare by hand", and the verbatim and nothing-carried cases are unchanged. Canonical's real 7.0.0-2027.28 changelog names none of the subjects. |
| G2-B2 | nit | **Fixed** (`6fc77e7`). `stopped:` now also says that later commits in Canonical's tree may have changed the patch's lines, naming upstream's 115553b80f77, b7ebbf9f7aea and f93836b23677. |
| G2-A1 | minor | **Fixed** (`5a87c2e`). A failed `systemctl daemon-reload` in the nvidia-persistenced step now warns and carries on: systemd reads unit files at the next boot, and install.sh and `--remove` still run `update-grub` and finish. Flow cases with `fail-systemctl` cover install and `--remove`. Bare, `true` and `die` variants are killed. |
| G2-A2 | minor | **Fixed** (`5a87c2e`). The apt-get stand-in records whether `/etc/dkms/nvidia.conf` exists when it installs `nvidia-dkms-*`, and the first install asserts that it does. The fence-after-apt mutant M07 and a variant are killed, and the assertion fails when nothing is recorded. |
| G2-A3 | nit | **Fixed** (`5a87c2e`). `t-check-flow` has a case with rtx24's unit and install.sh's override, expecting check.sh's real OK line (13 OK). M18 is killed. |
| G2-A4 | nit | **Fixed** (`5a87c2e`). `docs/install.md`: take the DKMS build off after the manual purge, as `--remove` does. |
| G2-A5 | nit | **Fixed** (`5a87c2e`). The rehearsal's "Not covered here" notes that `--remove`'s order changed after the rehearsal (`cf00af4`). It also notes that the new order was checked only with DKMS 3.2.2 on scratch trees and with the stand-ins. No recorded result changed. |
| G2-A6 | nit | **Fixed** (`5a87c2e`). The headers of `t-config-check.sh` and `t-patch.sh` name what run.sh defines: eq, fails, skip and `$T`. |
| G2-A7 | nit | **Fixed** (`ee7e08f`). Raised by slice A's check: "a chroot" was a wrong example, because `systemctl` skips daemon-reload in a chroot and exits 0. The comment and install.md now give systemd not running as PID 1 (a container) or its bus unavailable. Checked in [check 2](2026-12-18-canonical-rc5-exit-gate2-resolution-check-A2.md) with real `systemctl` runs in namespaces. |
| G2-A8 | nit | **Fixed** (`ee7e08f`). Raised by slice A's check: lib-flow.sh's header now lists `fail-systemctl`, `fail-grub-set-default` and `fail-grub-reboot`, all nine switches the stand-ins honour (check 2). |
| G2-A9 | nit | **Fixed** (this commit). Raised by check 2: the evidence below left out that `patches/ubuntu/README.md` also changed. It now says so. `apply_patch_dir` (`scripts/lib.sh`) applies only `*.patch`, so that file isn't a build input. |

Evidence at `ee7e08f`:
- `bash tests/run.sh` with shellcheck 0.9.0 on PATH: 2341 passed, 0 failed, 1 skipped (the
  `.dsc` check, with no `build/dl`).
- shellcheck 0.9.0, run with CI's command: clean.
- No kernel input changed since the rehearsal build from `1d81097`. In `patches/`, only 0004's
  commit message and `patches/ubuntu/README.md` (which the build doesn't apply) changed, and
  `config/` and `sources` are unchanged. So the rehearsal's `.deb`s (image `e6cff56e…`,
  headers `c9b0ca4f…`) are still the build of this branch.
