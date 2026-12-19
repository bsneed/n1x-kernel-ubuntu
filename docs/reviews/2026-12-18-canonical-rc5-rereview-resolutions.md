# Resolutions: review round 2 (re-review) of the move to Canonical's 7.0.0-2027.28

[The re-review](2026-12-18-canonical-rc5-rereview.md) of `c115a6a` found every round-1 finding
resolved. It raised three new findings:

| ID | Severity | Resolution |
| --- | --- | --- |
| R2-1 | minor (safety) | **Fixed.** The flow tests could reach the host's real `dkms` when its stand-in was moved away to model "no DKMS".<br>They now run with a closed PATH (`tests/lib-flow.sh` `flow_path`). The PATH holds the stand-ins plus symlinks to an allowlist of ordinary tools (`FLOW_TOOLS`), and nothing from the host's PATH. A missing tool is logged as `not found: NAME`.<br>`tests/t-flow-path.sh` checks that the PATH stays closed and that "no dkms" really is absent.<br>`tests/run.sh` adds a negative control: while the `t-*-flow.sh` files run, logging fakes of every system-changing command sit at the end of PATH, and the suite fails if any of them is called.<br>On `c115a6a`'s lib-flow.sh the control fails (26 calls to `dkms status`). A mutant that appends the host PATH fails 4 checks. |
| R2-2 | nit | **Fixed.** `docs/ec-s2idle-test.md` now says that 0004's boot line means only that the ops are registered. With `ignore_wake` set, 0004 also logs the "no ACPI GPIO wake event" line once, at the first suspend-to-idle, and is inactive. |
| R2-3 | nit | **Fixed.** `tests/t-build-flow.sh`'s default modules are plain `.ko`. The `.ko.zst` case is guarded by `command -v zstd`. With zstd hidden from PATH the suite gives 2287 passed, 0 failed, 7 skipped; `c115a6a` gave 3 failed. |

Evidence for the fixes:
- `bash tests/run.sh`: 2300 passed, 0 failed, 1 skipped with shellcheck 0.9.0 on PATH, and 2297/0/4 without it.
- shellcheck 0.9.0, run with CI's command: clean.
- `scripts/` is unchanged, so no kernel input changed.
