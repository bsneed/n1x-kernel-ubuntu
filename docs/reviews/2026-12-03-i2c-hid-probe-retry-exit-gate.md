# Review: i2c-hid probe retry and i2c-mt65xx (PR #3), exit gate

Follow-up to [2026-11-23-i2c-hid-probe-retry-initial.md](2026-11-23-i2c-hid-probe-retry-initial.md)
(R1-01–R1-07) and [2026-11-23-i2c-hid-probe-retry-rereview.md](2026-11-23-i2c-hid-probe-retry-rereview.md)
(R2-01–R2-03), and of their resolution records. This is the fresh full review that closes the
fix rounds of PR #3. Recorded 2026-12-03; how each finding was resolved is in
[2026-12-03-i2c-hid-probe-retry-exit-gate-resolutions.md](2026-12-03-i2c-hid-probe-retry-exit-gate-resolutions.md).

## Summary

**FAIL.** One blocker in `patches/ubuntu/0003` (F2), two should-fix findings in its error paths
(F1, F3), one in its test coverage (F4), and two nits (F5, F6).

State of the earlier findings at this head:

- R1-01 and R1-03–R1-07: fixed.
- R1-02: open by decision. 0002 sends no HID RESET before a retry until a valid HID
  descriptor has been read, because the command register comes only from it; the owner is
  to decide whether to accept that or hard-code the command registers of the P16's four
  devices.
- R2-01–R2-03: unresolved at this head.

Never reviewed before this round: `3918f1d` (retries for 5 minutes, not 2), `7e60c7f` (retry
on a bad report descriptor), `9a11f8a` and `0fb0086` (0003, both commits), and `9d2b0ba` (the
docs on what the dead devices really were).

What was checked and found fine:

- The suite on a fresh clone of `9d2b0ba`: 758 tests passed.
- 0002's report-descriptor check: 7 mutants, all killed by the retry harness.
- 0003 changes only `mt8901_compat`; no other compatible's initialiser or code path.
- 0002's lifetime rules (the work cancelled and waited for on remove, shutdown, suspend and
  hibernation; nothing freed twice; nothing a never-up device lacks is touched) hold.

6 findings: 1 blocker, 3 should-fix, 2 nits.

## Scope and Evidence

- **Description:** exit-gate full review of draft PR #3 (`bsneed/i2c-hid-probe-retry`).
- **Head:** `9d2b0ba`.
- **Repository:** public.

## Findings

### F1 (Should-fix): a short FIFO read fails with -EIO, which 0002 doesn't retry

When a FIFO read completes with bytes missing, 0003 resets the controller and returns `-EIO`.
0002 retries a probe only on `-ETIMEDOUT`, `-ENXIO` and `-EBADMSG`, so a descriptor read cut
short this way fails the probe for good, the failure 0003 and 0002 exist for. Return
`-ETIMEDOUT`, and check every code 0003 can return against
`Documentation/i2c/fault-codes.rst` and 0002's retryable set; list them in the patch header.

### F2 (Blocker): after a DMA timeout the buffers go back before the channel is reset

On a DMA timeout, including 0003's new one where the RX channel is still busy after
`TRANSAC_COMP`, `mtk_i2c_do_transfer()` unmaps the buffers and frees the bounce buffer, and
only then does `mtk_i2c_init_hw()` reset the channel. A write the channel still owes can land
on an unmapped IOVA or in freed memory. Stop and reset the controller and channel first, make
sure the channel is quiescent, and only then unmap. Keep it to the MT8901, or argue in the
header that it is strictly safer everywhere.

### F3 (Should-fix): the reset runs before every message, not every transfer

`reinit_per_xfer` resets the controller in `mtk_i2c_do_transfer()`, which runs once per
message, so a transfer of several messages (other than the combined write-then-read) is reset
between messages, in the middle of its repeated-start chain. Reset once, in
`mtk_i2c_transfer()` before the message loop. The docs and header that say the per-message
reset only matters for "three or more" messages are wrong too.

### F4 (Should-fix): 0003 has no test

(a) `t-patch.sh` checks nothing of 0003. Add a 7.3.6 `i2c-mt65xx.c` fixture; check that 0003
applies with `--fuzz=0`, that only `mt8901_compat` gains fields and every other compatible is
unchanged, that an already-applied 0003 fails, and its drop line.

(b) Run the real code in user space against a fake controller, as the retry harness does for
0002. Cover every message shape, the FIFO read loop, every error code, F2's order of events,
F3's one reset per transfer, DMA_EN restored after the FIFO path, and every non-MT8901
compatible keeping the stock path. It must fail against the unfixed 0003.

### F5 (Nit): 0002 still says the devices are slow

Its comment over the DMI table says the devices "answer later", and its header "The devices
are slow, not dead". `9d2b0ba` says in the docs that this was wrong; say it in the patch too,
and update the line `t-patch.sh` pins.

### F6 (Nit): 0003's header and comments overstate or misstate

- "Only a transfer that sends more than 16 bytes still uses DMA": zero-length messages do
  too.
- The RX DMA wait is "up to 20 ms": 1000 polls of `usleep_range(20, 30)` is at least 20 ms.
- The stock comment "always use DMA mode." is now wrong for the MT8901.
- The parity doc's status line is stale: 0003 ran as the daily kernel from 2026-11-23 to
  2026-12-02 (7.3.0-n1x7) and since then as 7.3.6-n1x9, keyboard and touchpad working. Say
  also that its error paths were never exercised on hardware.
