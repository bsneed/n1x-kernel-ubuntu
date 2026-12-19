# Resolutions: exit gate of the move to Canonical's 7.0.0-2027.28

The exit gate reviewed `37795db` in two slices: [slice A](2026-12-18-canonical-rc5-exit-gate-A.md)
(the machinery) and [slice B](2026-12-18-canonical-rc5-exit-gate-B.md) (the patches and the
docs). Slice A passed. Slice B failed on G-B1.

G-B1 was a new correctness finding in the third review round. It went to the owner, who ruled:
fix every finding, then run a fresh full exit-gate review.

| ID | Severity | Resolution |
| --- | --- | --- |
| G-B1 | major | **Fixed.** `docs/rebase.md` step 4 judged a dependent series one patch at a time, so a carried 0010 looked like a partial carry. A loop now runs on the fresh tree. It finds the last r8152 patch that reverses on its own, then reverses from there down to the failing patch, printing `carried:` or `stopped:` for each. The rules for 0002–0004 are unchanged.<br>Checked with the doc's own commands on fresh unpacks of 7.0.0-2027.28:<br>(a) nothing carried: no longer fits;<br>(b) only 0004's pm.c carried: partly carried;<br>(c) all of 0004: carried;<br>(d) 0010–0015, (e) 0010–0018 and (f) 0010–0012 carried: each found carried down to 0010. The old rule got (f) wrong as well. |
| G-B2 | minor | **Fixed.** `docs/ec-s2idle-wake.md` has a new section, "Adding the parameter". It writes `/etc/default/grub.d/95-n1x-ec-ignore-wake.cfg` (byte-identical to rtx24's, SHA-256 `4b206d51…`), runs `update-grub`, and says how to verify the result. README links to it. |
| G-A1 | minor | **Fixed.** `--remove` and the install rollback now purge first (`purge_kernels`, `scripts/lib-steps.sh`). Leftover DKMS builds come off only after a successful purge. This is safe because DKMS 3.2.2's `unbuild` needs only `/var/lib/dkms`.<br>If the purge fails and one of our kernels is left without a build, a warning says to boot Canonical's kernel.<br>Covered by four flow tests and unit tests; 6 mutants killed. |
| G-A2 | minor | **Fixed.** `tests/t-persistenced-flow.sh` covers the override path with rtx24's real unit file (byte-identical to the fixture): apply, re-apply, a changed unit, drop, a foreign override, and `--remove`. 9 mutants killed, including the reviewer's surviving `daemon-reload` mutant. |
| G-A3 | nit | **Fixed.** While the flow files run, the host-tool trap is now first on PATH, so it catches a test file's own call to a system tool on any host. The comments say what each guard does: the scripts' closed `flow_path`, checked by `t-flow-path.sh`, is what keeps them off the host's tools.<br>This corrects the round-2 resolution's description of the negative control: at `37795db` that control caught only tools the host lacks. |
| G-A4 | nit | **Fixed.** `tests/t-upgrade-flow.sh` covers three cases: n1x2 installed next to n1x1; `--remove` of both in one transaction; and a failed n1x2 NVIDIA build that leaves n1x1 alone. 3 mutants killed. |

Evidence:
- `bash tests/run.sh`: 2337 passed, 0 failed, 1 skipped with shellcheck 0.9.0 on PATH. It still passes with the host's real `dkms` on PATH.
- shellcheck 0.9.0, run with CI's command: clean.
- No kernel input changed.
