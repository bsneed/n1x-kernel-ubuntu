# i2c-mt65xx on the MT8901, driven like Windows drives it (patches/ubuntu/0003)

What `patches/ubuntu/0003` changes in the P16's I2C controller driver, why, and what is and
isn't known. It is in kernel 7.3.0-n1x7 and later (unchanged in 7.3.6-n1x9; its error paths
changed in 7.3.6-n1x10). **Status:** the same code, as an out-of-tree module on 7.3.0-n1x6,
bound all four HID devices on a P16 boot where DMA reads were hanging and ran the stress below
clean. It was the P16's daily kernel as 7.3.0-n1x7 from 2026-11-23 to 2026-12-02 and as
7.3.6-n1x9 since, keyboard and touchpad working. The error paths 7.3.6-n1x10 changes (timeouts,
a short FIFO read, stopping the DMA channel) have never run on hardware; they are tested in
user space against a fake controller (`tests/t-i2c-mt65xx.sh`). 7.3.6-n1x10 is not booted yet.
Since the move to Canonical's linux-nvidia-bos 7.0.0-2027.28 kernel, 0003 goes on that tree,
unchanged ([On Canonical's kernel](#on-canonicals-kernel)); no boot of it has been seen yet.

## What goes wrong

[i2c-hid-probe-retry.md](i2c-hid-probe-retry.md) describes the symptom: on some boots the
P16's keyboard, touchpad, touchscreen and hotkey device fail their probe or come up with a
broken report descriptor. That document first read it as the devices being "slow, not dead".
They aren't slow. The fault is on the host side, in the SoC:

- **The controller hangs, not the device.** In a hung transfer SCL is held low by the
  controller's own pad (flipping the pad to GPIO input releases the line, 16 of 16 times). It is
  waiting on its APDMA channel.
- **DMA on one controller disturbs another.** With DMA transfers running on two of the
  NVDA0200 controllers at once, transfers hang, lose the tail of a read, or come back with
  bytes that the *other* controller's device sent.
- **`TRANSAC_COMP` can beat the DMA.** The controller raises it when the bus is done; the
  APDMA channel may not have written the last partial 16-byte chunk to memory yet. The driver
  unmaps the buffer and returns a read with a zeroed tail. hid then rejects the report
  descriptor ("unbalanced collection", "unknown main item").
- **No DMA, no failure.** Transfers of up to 16 bytes through the FIFO never failed. Neither
  did address-only (NACKed) transfers.
- **It is a state.** A boot is either clean (every transfer works, for hours) or bad; a bad
  state can also fade or appear within a boot. Nothing in the I2C or APDMA registers tells the
  two apart. What causes it is not known.

Windows on the same machine and BIOS never shows it, and its event log has no I2C or HID error.

## What Windows does differently

From the disassembly of `nvi2c.sys` (MediaTek's driver for the same IP):

| | Windows `nvi2c.sys` | Linux `i2c-mt65xx` (`mt8901_compat`) before 0003 |
|---|---|---|
| Controller and DMA reset | Before every transfer (DMA reset, soft reset, full register init) | At probe, at resume, after a timeout |
| Transfers of <= 16 bytes | FIFO, no DMA | DMA, always |
| Timeout, retry, bus recovery | None | 2 s timeout |
| Bus speed | 400 kHz from ACPI | 400 kHz from ACPI |

## What 0003 does

Four `mtk_i2c_compatible` fields, set only in `mt8901_compat`:

- `reinit_per_xfer`: `mtk_i2c_transfer()` calls `mtk_i2c_init_hw()` once, before the first
  message. Not before each message: the messages of one transfer make one repeated-start chain
  on the bus, and a reset between two of them would break it. (n1x7 to n1x9 reset before each
  message, which broke every transfer of two or more messages other than the combined
  write-then-read; i2c-hid sends none, `i2ctransfer` can.)
- `fifo_depth = 16`: a message that sends at most 16 bytes goes through
  `mtk_i2c_do_transfer_fifo()`: DMA off in `CONTROL`, bytes written to and read from
  `DATA_PORT`. A read can be of any length: the controller holds the bus while its FIFO is
  full and goes on when there is room (`FIFO_STAT` bits 4:0 count the bytes in the FIFO, bits
  14:10 the bytes taken out), so `mtk_i2c_fifo_read()` empties the FIFO while the read runs.
  This goes further than Windows, which uses DMA above 16 bytes. What still takes the DMA path
  is a message that writes more than 16 bytes, alone or before a read, and a zero-length
  message, alone or as either half of a write-then-read; for that one
  `i2c_get_dma_safe_msg_buf()` gives no buffer, so it fails with `-ENOMEM` before any DMA
  starts, as without 0003.
- `dma_rx_done_wait`: after `TRANSAC_COMP` on a DMA read that wasn't NACKed, poll the RX
  channel (enable bit clear, or the RX bit of its `INT_FLAG` set) 1000 times,
  `usleep_range(20, 30)` apart: at least 20 ms. If it never finishes, the transfer times out
  (`-ETIMEDOUT`) instead of returning a short buffer.
- `stop_dma_before_unmap`: when a DMA transfer times out (no `TRANSAC_COMP` in the adapter's
  2 s, or the RX channel above never finishing), stop the channel before its buffers are
  unmapped and the bounce buffer of a client without `I2C_M_DMA_SAFE` is freed. Stock does it
  the other way round: it unmaps and frees, then resets, so a write the channel still owes
  lands on an unmapped IOVA or in freed memory. `mtk_i2c_stop_dma()` does the warm reset the
  multi-message path already uses (`HANDSHAKE_RST | WARM_RST`; the channel finishes its burst,
  stops and clears `WARM_RST`), polls for that up to 100 times `usleep_range(10, 20)` apart,
  then `mtk_i2c_init_hw()` (stock's reset after a timeout, the channel's hard reset included).
  Only if the channel's enable bit then reads clear are the buffers unmapped and handed back;
  if not, they are leaked and the driver logs `DMA channel still running after a reset, its
  buffers leak`. A NACKed transfer keeps stock's order: nothing was read, so the RX channel
  has nothing to write. Windows has no such path; it resets before every transfer and has no
  timeout.

The other compatibles keep stock's code, including its order on a timeout; the user-space
test compares every one of them against stock, message shape by shape.

What a transfer on the MT8901 can return, against `Documentation/i2c/fault-codes.rst` and
0002's retryable set (`-ETIMEDOUT`, `-ENXIO`, `-EBADMSG`):

| Code | When | 0002 |
|---|---|---|
| `-ETIMEDOUT` | no `TRANSAC_COMP` in 2 s, on either path; a FIFO read that completes with bytes missing (before n1x10: `-EIO`); a DMA read whose channel never finishes | retried |
| `-ENXIO` | `ACKERR` or `HS_NACKERR`, on either path | retried |
| `-ENOMEM` | a zero-length message, or a failed DMA mapping, as stock | not retried |

An arbitration loss is not reported, by stock or by 0003.

0002 stays: a transfer can still fail, and its probe retry is what picks that up.

## On Canonical's kernel

The packaging moved from kernel.org 7.3.6 with Omarchy's patches (1000 adds `mt8901_compat` and
its ACPI match, 1095 suspend and resume) to Canonical's linux-nvidia-bos 7.0.0-2027.28
(upstream 7.0.14). Canonical's `i2c-mt65xx.c` carries the same MT8901 support, word for word:
`mt8901_compat` (with its fixed 124.8 MHz parent clock), the `NVDA0200` ACPI match, and power
through NVIDIA's power-wrap (pwrap) driver. 0003 applies to it unchanged but for line offsets.
The one difference from the 7.3.6 file is that 7.0's `mtk_i2c_transfer()` enables no bus
regulator before its clocks; 0003's reset per transfer still comes with the clocks on, before
the first message. `tests/t-patch.sh` and `tests/t-i2c-mt65xx.sh` run against an unmodified copy
of Canonical's file (`tests/fixtures/linux-nvidia-bos-7.0.0-2027.28`), with all of their checks
as before; the fake drops its regulator stubs, which nothing calls now.

Canonical's suspend and resume, which 0003 leaves alone: `suspend_noirq` marks the adapter
suspended (from then on the I2C core fails a transfer with `-ESHUTDOWN` before the driver sees
it), asks pwrap to power the controller down and unprepares its clocks. `resume_noirq` asks
pwrap to power it up, enables the clocks, runs `mtk_i2c_init_hw()` and marks the adapter
resumed; `resume` runs that again if the noirq resume didn't happen or failed. So the first
transfer after a resume starts from a reset controller, and on the MT8901 0003 resets it once
more, as before every transfer.

## Evidence

7.3.0-n1x6 had 0003 with only transfers of up to 16 bytes in each direction off DMA. Its
second boot on the P16 was a bad one: all four devices bound, then the long reads hung, about
15 in 5 minutes (the touchpad's 71-byte input reports, a 259-byte feature report, the
keyboard's input reports). Nothing that went through the FIFO failed. The keyboard, after a
read of its was cut off, raised its interrupt about 130 times a second and answered every read
with zeros until i2c-hid was rebound to it; the touchpad recovered by itself.

On that same boot, with reads of any length through the FIFO: 60 1342-byte report descriptor
reads on i2c-4 and 60 144-byte reads on i2c-2 at the same time, all good, and no transfer
timeout. With long reads switched back to DMA in the same minute, 1 of 10 hung.

What didn't help, so isn't in the patch: a mutex across the controllers (worse), a reset after
the transfer without waiting for the DMA, a fixed delay after the read, DMA buffers below 4 GB,
and `RX_LEN` as the "done" test (it reads 0 either way).

## Not known

- What puts the SoC in the bad state, and how often a boot starts in it when nothing is
  stressing the bus. Earlier counts were taken with tests that themselves seem to make the
  next boot bad.
- Whether 0003 covers the first seconds of a bad boot as well as it covers the stress.
- Whether the FIFO can be fed during a long write the way it is emptied during a long read.
  If so, DMA can go altogether.
- i2c-hid doesn't reset a device after a failed read, so a device that a cut-off read confused
  (the keyboard, above) stays dead until it is rebound.
- Windows' PEP writes a `SuspendMode` flag to firmware that Linux's port doesn't. Untested.
  Canonical's pwrap suspend and resume (above) is the same code Omarchy's 1095 had.
- How the error paths behave on the real controller: a timeout, a short FIFO read, and whether
  the warm reset stops a channel that is stuck (the fake one in the test does what the stock
  driver's multi-message path assumes). None has been seen on hardware.
- A FIFO read of up to 16 bytes takes them without checking `FIFO_STAT`, as the FIFO path
  always has: if `TRANSAC_COMP` came with fewer bytes in the FIFO, it would read past them.
  Through the FIFO the bytes arrive before `TRANSAC_COMP`, and it has not been seen; the test
  records it as a known limit.

## Checking a boot

```sh
sudo dmesg | grep -iE 'i2c-mt65xx|i2c_hid|unbalanced|unknown main'
for d in MKB0001 ASTH0001 3030443150435341 313030304B544C49; do
	ls /sys/bus/i2c/devices/i2c-$d:00/ | grep -c '^0018:'
done
```

Four `1`s and no timeout or descriptor lines is a clean boot.
