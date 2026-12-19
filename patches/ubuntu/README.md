# patches/ubuntu

Kernel patches this packaging carries on top of Canonical's `linux-nvidia-bos` (the version
pinned in [`sources`](../../sources)). `scripts/build.sh` unpacks Canonical's source package with
`dpkg-source -x`, runs Canonical's reconstruct script, then applies every `*.patch` here in name
order with `patch -Np1 --fuzz=0` (`apply_patch_dir` in `scripts/lib.sh`). A patch that is already
in the tree fails the build instead of being reverted; [docs/rebase.md](../../docs/rebase.md)
says what to do then.

| Patch | What | Drop when |
|---|---|---|
| `0002-hid-i2c-hid-retry-a-failed-probe-on-the-asus-proart-p16.patch` | Ours, not upstream (still to be reported to linux-input). On the ProArt P16 H7607BA (DMI), i2c-hid retries a probe that fails with -ETIMEDOUT or -ENXIO, or reads a report descriptor that is cut short or garbage (checked before the HID device is added; -EBADMSG), in the background instead of giving up: retries start 5 s apart (back to back when one takes longer), none later than 300 s after the failure. It is the net under 0003: a transfer the controller's DMA hangs or cuts short can still fail a probe. After a give-up, unbind then bind the device to try again. [docs/i2c-hid-probe-retry.md](../../docs/i2c-hid-probe-retry.md). | Upstream retries such probes, or 0003's cause is fixed in firmware |
| `0003-i2c-mt65xx-drive-the-mt8901-like-the-windows-driver.patch` | Ours, not upstream (still to be reported to linux-i2c). For `mt8901_compat` only, i2c-mt65xx does what the vendor's Windows driver does: resets the controller and its DMA channel once before every transfer (not between the messages of one), sends every read, and every message that sends up to 16 bytes, through the FIFO with no DMA, and waits for the RX DMA channel to finish before it hands back a read. What still takes DMA is a message that writes more than 16 bytes and a zero-length message (which fails with -ENOMEM, as without the patch). After a DMA timeout it stops the channel before its buffers are unmapped and handed back, and leaks them if the channel won't stop. Its transfers fail only with -ETIMEDOUT, -ENXIO or -ENOMEM. On the P16 the SoC's I2C DMA sometimes hangs a transfer or cuts off the tail of a read, which is what leaves the keyboard, touchpad and hotkeys dead; 0002 stays as the net under it. [docs/i2c-mt65xx-windows-parity.md](../../docs/i2c-mt65xx-windows-parity.md). | Upstream does this for the MT8901, or firmware fixes the DMA fault |
| `0004-pm-s2idle-resume-n1x-laptops-for-ec-wakeups-not-every-ec-event.patch` | Ours, not upstream. On N1x laptops (MT8901 with `NVDA0200`, not the GB10 desktops) Canonical's power_wrap gets suspend-to-idle ops like x86's `sleep.c`: `->begin()`/`->end()` hold `acpi_scan_lock`, and when the EC's event line (`NVDA9221:00` pin 20) alone woke it, `->wake()` runs its `_EVT` while still suspended and resumes only if that reported a wakeup (lid opened, power button `Notify(0x02)`, low battery) or another source fired, so the EC's housekeeping no longer ends s2idle. Pin 0x5F (NVMe device check) always resumes. If that line is no wake event, the ops do nothing. Adds `clear_wake_irq_pending()` and an `IRQS_REPLAY` fix to the IRQ core, the event lookup and dispatch to gpiolib-acpi, and `acpi_s2idle_set_wakeup()`. Acts only in s2idle (Canonical defaults to deep). It doesn't replace `gpiolib_acpi.ignore_wake=NVDA9221:00@20`, which stays on the command line for Canonical's kernel and for deep (they wake 4–5 s into every suspend without it; [README](../../README.md#known-issues)); while it is set, the ops do nothing. Ported from PR #5 (7.3 + Omarchy): `pwrap_s2idle_init()` checks `NVDA0200` itself. [docs/ec-s2idle-wake.md](../../docs/ec-s2idle-wake.md), tested as [docs/ec-s2idle-test.md](../../docs/ec-s2idle-test.md) says. | Upstream or Canonical handles ACPI GPIO events in s2idle on arm64, or the firmware stops raising the EC's wake line for housekeeping |
| `0010-r8152-add-2500baset-eee-status-configuration-support.patch` … `0016-r8152-add-support-for-10gbit-link-speeds-and-eee.patch` | Upstream, unchanged (no conflict resolutions; line offsets only): e8e83b67960c, d16133f177fe, 7db154aa58e1, 86f5dd4e0ff2, ebe5fd2ed20a, fd3c7d080df5 (v7.1) and 9774acd5fa5d (v7.2). 2.5G EEE, register helpers, 5G and 10G link speeds and EEE, and the RTL8157 (0bda:8157). The groundwork 0017 and 0018 are written on; none of it is in 7.0.y stable or Canonical's 7.0.14. `tests/t-r8152.sh`. | Canonical's kernel carries the commits (each patch then fails as already applied) |
| `0017-r8152-add-support-for-the-rtl8159-chip.patch` | Upstream ad2a55b63b41 (v7.2), unchanged (line offsets only): the RTL8159 (0bda:815a), 10GbE over USB. | Canonical's kernel carries the commit |
| `0018-r8152-add-firmware-upload-capability-for-rtl8157-rtl8159.patch` | Upstream a51e171e176c (v7.2), unchanged (line offsets only): loads the PHY firmware `rtl_nic/rtl8159-1.fw` (`rtl8157-1.fw` for the RTL8157). Neither file is in Ubuntu 26.04's or upstream linux-firmware; without it r8152 logs `unable to load firmware patch rtl_nic/rtl8159-1.fw (-2)` and the RTL8159 links at up to 5G. | Canonical's kernel carries the commit |

0001, upstream's fix for the MT7925 reset panic (c182bfe944eb), went at 7.3.6-n1x9, when the base
was kernel.org 7.3.6, which has it (7.3.2's 3c287de98388)
([docs/mt7925-reset-panic.md](../../docs/mt7925-reset-panic.md)). The numbers of the others stay;
0005–0009 are kept for the EC work, 0010–0019 for the r8152 backport.

What Ubuntu's user space needs from the config is in `config/n1x.config`.

Name a patch `NNNN-short-description.patch`. Give it a git-format header that says why this
packaging carries it (a line starting `Why we carry it: `; Canonical's kernel doesn't have it) and
a line starting `Drop it when` that says when it can go. `tests/t-patch.sh` checks every patch's
name, git-format first line and drop line; each patch's own tests check its `Why we carry it`
line. A backport keeps upstream's author, date, message and trailers, with a
note at the top naming the upstream commit and the release it is in (`tests/t-r8152.sh` checks
this for 0010–0018).
