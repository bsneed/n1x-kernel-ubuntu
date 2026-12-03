# Resolutions: i2c-hid probe retry and i2c-mt65xx (PR #3), exit gate (2026-12-03)

How each finding of [2026-12-03-i2c-hid-probe-retry-exit-gate.md](2026-12-03-i2c-hid-probe-retry-exit-gate.md)
(of `9d2b0ba`, FAIL), and the earlier findings still open at that head, were resolved. The
fixes are on branch `bsneed/i2c-error-paths`, cut from `bsneed/omarchy-7.3.6` (PR #6) at
`c73b2f5`, because 7.3.6 is the kernel the P16 runs; they ship as 7.3.6-n1x10. Tests are in
`tests/t-*.sh` (`bash tests/run.sh`).

Each regression test was written first and run against the patch before its fix; the
"before" column is what it gave there.

| ID | Severity | Resolution | Test, before → after | Commit |
|---|---|---|---|---|
| F1 | Should-fix | Fixed. A FIFO read that completes with bytes missing resets the controller and returns `-ETIMEDOUT`, as a DMA read whose channel never finishes already did; 0002 retries it. Every code a transfer on the MT8901 can return is in 0003's header and `docs/i2c-mt65xx-windows-parity.md`: `-ETIMEDOUT` (no `TRANSAC_COMP` in 2 s on either path, a short FIFO read, an RX channel that never finishes; retried), `-ENXIO` (`ACKERR`/`HS_NACKERR` on either path; retried), `-ENOMEM` (a zero-length message or a failed mapping, as stock; not retried). No `-EIO`; an arbitration loss is not reported, by stock or by 0003. 0002 and its tests are unchanged. | `cases-errors.c`, `cases-fifo.c`: five short-read cases return -5, 5 failures → 0 | 89f8e25 |
| F2 | Blocker | Fixed, for `mt8901_compat` only (new field `stop_dma_before_unmap`); the other compatibles keep stock's order, since the change is tested only against a fake of the MT8901. See [F2's order](#f2s-order-of-operations). | `cases-errors.c` `f2_case`: every timeout gave `unmap-tx unmap-rx put-wr put-rd stopped` and a late write to unmapped memory, 15 failures → 0; hardened in 53de61c | 64ebdca, 53de61c |
| F3 | Should-fix | Fixed. `mtk_i2c_transfer()` calls `mtk_i2c_init_hw()` once, before the message loop; `mtk_i2c_do_transfer()` no longer does. An error inside the loop still resets in `mtk_i2c_do_transfer()` and ends the transfer. The "three or more messages" statement is gone from the header and the docs: every chain of two or more messages other than the combined write-then-read was hit. | `cases-path.c`: a reset per message on every chain (w2 w3, r4 w2, w2 @r4, r20 r20, w2 r4 w3, w17 w2 r20, w2 w17), 27 failures → 0 | af7da26 |
| F4 (a) | Should-fix | Fixed. `tests/fixtures/linux-7.3.6/drivers/i2c/busses/i2c-mt65xx.c` is 7.3.6's file with Omarchy's 1000 and 1095 hunks for it (equal to the built tree's file with 0003 reversed). `t-patch.sh` checks its hash, 0003's header and drop line, that 0003 applies with `--fuzz=0` and touches only that file, that only `mt8901_compat` gains the four fields, that the 12 other compatibles, `mtk_i2c_init_hw()`, the IRQ handler and both match tables are unchanged, and that an already-applied 0003 fails without being reverted. | `t-patch.sh` | 34f6762 |
| F4 (b) | Should-fix | Fixed. `tests/t-i2c-mt65xx.sh` extracts the real types and functions from the fixture with 0003 applied and runs them against a fake controller (`tests/i2c-mt65xx/`). See [Harness coverage](#harness-coverage). Against the unfixed 0003 (the one at `c73b2f5`, with `mtk_i2c_stop_dma()` dropped from the function list), the final harness fails 66 checks. | `t-i2c-mt65xx.sh`: 514 checks | 7ebb020, with the F1–F3 commits and 53de61c |
| F5 | Nit | Fixed. 0002's comment over the DMI table and its header give the true account: the devices answer; the SoC's I2C DMA hangs or cuts transfers short. Its drop line names the firmware fix of that DMA fault. `t-patch.sh` pins "The devices answer; the SoC's I2C DMA doesn't." | `t-patch.sh` | 65dcf7d |
| F6 | Nit | Fixed. 0003's header and comments: the exact messages still on DMA (a write of more than 16 bytes, alone or before a read; a zero-length message, alone or as either half of a write-then-read, which fails with `-ENOMEM` before any DMA, as stock); the RX wait is at least 20 ms; "always use DMA mode." is now "DMA mode, but for what mtk_i2c_fits_fifo() sends through the FIFO"; the error paths are said never to have been seen on hardware. The parity doc's status gives the daily-kernel history (7.3.0-n1x7 from 2026-11-23 to 2026-12-02, 7.3.6-n1x9 since, keyboard and touchpad working) and that the changed error paths never ran on hardware. | — | 7693c98, e3d77ea |
| R1-02 | Minor | Not changed, by decision. 0002 can send a HID RESET before a retry only once a valid HID descriptor has been read, because the command register comes only from that descriptor. The owner decides whether to accept that or hard-code the command registers of the P16's four devices; TODO.md has the item. | — | — |
| R2-01 | — | Fixed. While a probe is deferred the device is not wakeup-capable (`device_wakeup_disable()` then `device_set_wakeup_capable(dev, false)`), as stock leaves a device whose probe failed, so `power/wakeup` is gone and a write can't arm a wake IRQ nothing would handle. A retry that brings it up gives back the capability if it had it, then the wakeup if it was enabled. Give-up, remove and shutdown leave it not capable. Known limit, documented: a write to `power/wakeup` while deferred is refused, so a udev rule that sets it at bind time gets an error. | `cases-wakeup.c` and updated snapshots: 48 failures → 0 | 0771bb2 |
| R2-02 | — | Fixed. `i2c_hid_irq()` and `ihid_core_panel_follower_work()`, which the retry harness fakes, are pinned unchanged by `t-patch.sh`'s `stock()` (11 blocks). | `t-patch.sh` | 1665e72 |
| R2-03 | — | Fixed. The retry harness separates fields with 0x1f, which is not IFS whitespace, so an empty expected value stays a field; with a tab the two values of such a check were read swapped. | `t-i2c-hid-retry.sh` | ea066b2 |

None was rejected or deferred; R1-02 stays open for the owner, as before.

## F2's order of operations

On a timeout of a DMA transfer on the MT8901 (no `TRANSAC_COMP` within the adapter's 2 s, or
the RX channel not finishing within its 1000 polls):

1. The interrupt mask is cleared, as stock does first.
2. `mtk_i2c_stop_dma()`: `HANDSHAKE_RST | WARM_RST` to the channel's `RST`. A warm reset lets
   the channel finish the burst it has started, then stop, and the channel clears `WARM_RST`
   when it has; stock's multi-message path relies on the same.
3. Poll `RST` for `WARM_RST` clear, up to 100 times `usleep_range(10, 20)`.
4. `mtk_i2c_init_hw()`: what stock does after any timeout, the channel's hard reset
   (`HANDSHAKE_RST | HARD_RST`) and the controller's soft reset included.
5. Read the channel's `EN`: clear means it is stopped (the test `dma_rx_done_wait` already
   uses). Only then are the buffers unmapped and handed back (the bounce buffer of a client
   without `I2C_M_DMA_SAFE` copied back and freed), and the transfer returns `-ETIMEDOUT`.
6. If `EN` still reads set, the buffers stay mapped and allocated, the driver logs
   `DMA channel still running after a reset, its buffers leak`, and returns `-ETIMEDOUT`.

Why the channel is quiescent before the unmap: the write it owes completes during step 2's
warm reset, which step 3 waits out; step 4's hard reset stops anything the warm one didn't;
step 5 checks the result rather than assuming it. A NACKed transfer keeps stock's order: no
byte was read, so the RX channel has nothing to write.

## Harness coverage

`tests/t-i2c-mt65xx.sh` (514 checks) builds the extracted code twice, with 0003 and without
(`-DSTOCK`), against `tests/i2c-mt65xx/` (all files under 300 lines):

- Which path each message takes on the MT8901: reads and writes of 0, 1, 15, 16, 17 and
  65535 bytes; write-then-read with 1, 16 and 17-byte writes; zero-length halves; chains of 2
  and 3 messages.
- The FIFO read loop: data late, in pieces, never, with `TRANSAC_COMP`, more than asked; a
  write-then-read; the polled read giving up at 2 s.
- Every error code by path: timeout, short read, NACK (FIFO read, write and write-then-read;
  DMA write and write-then-read), zero-length message, failed TX or RX mapping.
- F2: the order of the channel stop, the unmaps and the buffers' return on every timeout
  (owing 8 bytes or nothing, RX never finishing with and without a bounce buffer, a write
  timeout, a warm reset done after 3 and 100 polls or not in 100, a warm reset that doesn't
  stop it, a channel nothing stops); no reset after the unmap; `CONTROL` as `init_hw` left it.
- F3: one reset per transfer, before the first message; none between messages; a chain
  broken by an error ends with one more reset.
- The RX DMA wait: 1001 reads of `EN`, 20 ms at the sleeps' minimum; a channel 3 polls late
  gives the whole read.
- After the FIFO path: DMA on again in `CONTROL`, `INTR_MASK`, the DMA registers.
- Every other compatible: register writes, events and results identical to stock for 27
  shapes and 10 outcomes each (3510 lines), and a timeout on mt8192 in stock's order.
- Known limit, recorded, not changed: a FIFO read of up to 16 bytes doesn't check
  `FIFO_STAT`, so a `TRANSAC_COMP` that came early would read the empty FIFO (TODO.md).

Mutants, each one line of 0003 or 0002 changed in place, run against the final harnesses: all
13 killed.

| Mutant | Checks failed |
|---|---|
| F1: short FIFO read returns `-EIO` | 5 |
| F2: the channel is never stopped first | 33 |
| F2: `mtk_i2c_stop_dma()` ignores `EN` | 5 |
| F2: no wait for `WARM_RST` | 2 |
| F2: no warm reset | 2 |
| F2: stock's reset after the unmap kept for the MT8901 | 12 |
| F2: the stop applied to every `apdma_sync` SoC | 3 |
| F3: no reset before the transfer | 84 |
| FIFO threshold `>=` for `>` | 6 |
| RX wait of 1 poll for 1000 | 4 |
| R2-01: capability not taken away | 48 |
| R2-01: capability not given back | 30 |
| R2-01: capability given to a device that never had it | 5 |

## Verification

- `bash tests/run.sh` on spark1: 826 passed, 0 failed, 3 skipped at `c73b2f5`; 1415 passed,
  0 failed, 3 skipped at the head of this work.
- shellcheck 0.11.0 and 0.9.0 (CI's) on `scripts/*.sh tests/*.sh nvidia-dkms/{postinst,prerm,postrm}`:
  clean.
- Kernel 7.3.6-n1x10 and DKMS 620.73.04-n1x11 built with `scripts/container-build.sh` on
  spark1 from a clean clone of the pushed branch; see the PR for the packages and hashes.
- Not verified: none of 0003's error paths, nor 0002's wakeup handling while deferred, can be
  made to happen on the P16 on demand. They are tested only in user space. 7.3.6-n1x10 has not
  been installed or booted.
