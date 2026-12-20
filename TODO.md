# TODO

Open work on n1x-kernel-ubuntu, now Canonical's `linux-nvidia-bos` 7.0.0-2027.28 with
`patches/ubuntu` (7.0.0-2027.28-n1x1), and the ASUS ProArt P16 H7607BA (rtx24, BIOS
H7607BA.305) it runs on. Check items off here when they land; move anything that turns into a
known limitation into the README. What only concerned the 7.3/Omarchy kernels (up to
7.3.6-n1x10) is in git history; the USB4 dock items moved to the USB4 PR below.

## This kernel

- [ ] **First boot of 7.0.0-2027.28-n1x1 on rtx24.** `bash scripts/check.sh` clean (running
  kernel, GRUB's first entry, NVIDIA 620.85.02 from DKMS with `patches/nvidia/0009`, the DKMS
  fence, the nvidia-persistenced unit, 0002 in i2c-hid, and `gpiolib_acpi.ignore_wake` OK, from
  `/etc/default/grub.d/95-n1x-ec-ignore-wake.cfg`). Then:
  - the USB-C outputs (DP alt mode, a dock) are `DP-N`, not `Unknown-N`, and a closed lid on a
    dock with a display stays up (0009);
  - 0002's log lines (`probe failed`, `probe retry N succeeded`, `giving up`) over several boots,
    and 0003's (`transfer timeout`, `read N of M bytes`, `DMA channel still running after a
    reset`, the first two at debug level) on a bad boot
    ([docs/i2c-hid-probe-retry.md](docs/i2c-hid-probe-retry.md#its-log-lines));
  - a suspend and resume in "deep" (the default) and in suspend-to-idle, once while 0002 has a
    probe deferred (PENDING): its retry work must stop before Canonical's pwrap powers the I2C
    controllers down and start again after they are back
    ([docs/i2c-hid-probe-retry.md](docs/i2c-hid-probe-retry.md#on-canonicals-kernel));
  - Wi-Fi, audio, the HDMI output (120 Hz with DSC worked on 7.3 + NVIDIA 620), `nvidia-smi`;
  - boot Canonical's kernel once from GRUB's Advanced options, and once with `grub-reboot`,
    which with `GRUB_DEFAULT=0` should work on 26.04's grub (README, GRUB) but is untried.
- [ ] **Stage 0004's suspend-to-idle test** on rtx24, as
  [docs/ec-s2idle-test.md](docs/ec-s2idle-test.md#the-staged-check-on-the-laptop) lays out:
  choose s2idle (`echo s2idle | sudo tee /sys/power/mem_sleep`), take `ignore_wake` off for the
  test only (rename `/etc/default/grub.d/95-n1x-ec-ignore-wake.cfg` to `....cfg.off`,
  `sudo update-grub`; that takes it off Canonical's kernel too, so boot only ours meanwhile),
  `pm_debug_messages` on, a persistent journal (`Storage=persistent`). Minutes with the lid open
  and closed, on AC and battery; then 15–30 minutes, hours, overnight on battery. Put the file
  back afterwards (`sudo update-grub`), whatever the result. Then decide whether to make s2idle
  the default (`mem_sleep_default=s2idle`).
- [ ] **When `ignore_wake` could go for good**: only once no kernel that is booted needs it.
  GRUB gives every kernel the same command line; Canonical's kernel, booted after each of its
  releases, wakes 4–5 s into every suspend without it, "deep" (the default) included, and 0004
  doesn't touch "deep" on ours. Recheck at each Canonical release
  ([docs/rebase.md](docs/rebase.md), step 2) and once "deep" is understood (next item).
- [ ] **Why "deep" also ended 4–5 s in on Canonical's kernel** (rtx24's journal of 2026-12-18,
  a boot without `ignore_wake`). 0004 doesn't touch "deep". Boot Canonical's kernel without
  `ignore_wake`, with `pm_debug_messages` on, and see which IRQ wakes it; Omarchy's 1113 says
  PSCI `SYSTEM_SUSPEND` returns at once on the MT8901 firmware.
- [ ] **RTL8159 firmware.** Watch linux-firmware for `rtl_nic/rtl8159-1.fw` (and
  `rtl8157-1.fw`; neither is there as of December 2026, netdev thread "rtl_nic: request for
  rtl8159-1.fw"). When it lands and Ubuntu 26.04 doesn't ship it, add `n1x-firmware-rtl8159`:
  Architecture all, the file in `/usr/lib/firmware/updates/rtl_nic/` (so it never conflicts with a
  later linux-firmware), the licence from linux-firmware's `WHENCE` in
  `/usr/share/doc/n1x-firmware-rtl8159/`, the linux-firmware commit and the file's SHA-256 pinned
  in `sources`, version `<date>-n1x<rev>`. It isn't needed in the initramfs. Until then the
  RTL8159 links at up to 5G. 0010–0018 have not met an RTL8157 or RTL8159 adapter yet.
- [ ] **`scripts/build-deps.txt` alone is not proven sufficient**: the build ran in a chroot that
  also had clang, lld, llvm, pahole, rustfmt, libstd-rust-dev and bpftool. Build in a clean
  `ubuntu:26.04` container (`scripts/container-build.sh`) and add what is missing.
- [ ] Check the GitHub Actions arm64 `debs` job on this base; if it can't finish within Actions'
  limits, drop or rework it and update the README's CI paragraph.
- [ ] The first rebase on Canonical's next upload, following [docs/rebase.md](docs/rebase.md),
  and fix that procedure where it is wrong.

## Next PRs

- [ ] **USB4 PR**: Omarchy's N1x USB4 host-router driver (`USB4_PLATFORM_NHI` and what it
  needs) on Canonical's kernel, so Thunderbolt docks get DisplayPort, USB 3 and PCIe tunnels. On
  7.3 it worked with a CalDigit TS5 Plus and a Dell U4025QW, with open issues to recheck then:
  - a tunnelled display trained at HBR x4 (60 Hz) on the first connect after a boot, and at HBR3
    x4 (120 Hz) only after a replug (best guess: the DP IN's DPCD auto-read, NVIDIA Bug
    6102109; logs in rtx24 `/home/bsneed/work/testA/`);
  - dock display hotplug: a stale connector after unplug (`AuxChCtl Failing`, `Zombie? 1`), no
    picture on the other port with a WARN in `nvidia_drm` (`__nv_drm_handle_flip_event`;
    rtx24 `/home/bsneed/work/replug-1628/`), and once a 2-minute stall behind
    `irq/…-pciehp`;
  - `thunderbolt-platform NVDA8100: RX overflow for ring 0` on connect.
- [ ] **DRIPS PR**: the deepest idle state in suspend-to-idle (Omarchy's s2idle work), after
  0004's test above.
- [ ] **The NVIDIA patches not applied** (`patches/nvidia/later/`, status on 620.85.02 in
  [patches/nvidia/README.md](patches/nvidia/README.md#not-applied-later)):
  - 0004–0007 (dock displays over USB4) come back with the USB4 PR, rebased onto the
    then-current 620 release; Omarchy's 620 rebase of 0005 sets `bRetrainAfterUnplug` in the plug
    path, where ours (as 615's original) sets it on unplug; whether to tell them is open;
  - 0008 is in 620.85.02: delete it then;
  - 0003 (OLED eDP brightness over AUX) is its own PR, once an N1x OLED panel is shown to need
    it;
  - 0010 (system suspend on GB20B): 620.85.02 no longer lists GB20B as power-management
    unsupported. Confirm with a suspend on rtx24 (no `PM suspend notifier failed: 0x56` in
    `journalctl -k`), then delete it. If a later release lists GB20B again, it comes back with
    the suspend work; Omarchy's `nvidia-0010` exempts every GB20B where ours exempts only
    10de:2e03/2e06/2e13: keep ours narrow unless NVIDIA says GB10 (2E12) suspends too.
- [ ] `n1x-nvidia-dkms-620-open` records the commit it was built from (`SOURCE`), so every
  rebuild from a new commit needs `NVIDIA_N1X_REVISION` raised even when the modules are
  unchanged; decide whether the commit belongs in it.
- [ ] Ubuntu's next NVIDIA 620 update leaves `patches/nvidia/0009` unapplied until our package
  is rebuilt on it ([docs/rebase.md](docs/rebase.md#nvidia-a-new-user-space)); see whether a CI job can do that
  rebuild when Ubuntu publishes one.

## Keyboard and touchpad (I2C DMA)

The cause is on the host: in some state of the SoC the I2C controllers' DMA hangs transfers, cuts
reads short or mixes up controllers, while transfers through the FIFO never fail; Windows on the
same firmware never shows it. 0003 keeps reads and short writes off that DMA; 0002 retries a
failed probe ([docs/i2c-mt65xx-windows-parity.md](docs/i2c-mt65xx-windows-parity.md)). Validated
on 7.3 over one bad boot and a few good ones. Still to do:

- [ ] watch this kernel over days of boots and lid closes; one clean boot proves little here;
- [ ] 0003's error paths (a timeout, a short FIFO read, stopping the DMA channel before its
  buffers go back) have run only against the fake controller in `tests/t-i2c-mt65xx.sh`;
- [ ] a FIFO read of up to 16 bytes doesn't check `FIFO_STAT`: if `TRANSAC_COMP` ever came with
  fewer bytes in the FIFO it would read past them (not seen; the harness records it);
- [ ] transfers that send more than 16 bytes still use DMA: see whether the FIFO can be fed
  during a write, and drop DMA altogether;
- [ ] i2c-hid should reset a device after a failed read (a keyboard whose read was cut off stayed
  dead until it was rebound);
- [ ] 0002 sends no HID RESET before a retry until a valid HID descriptor has been read: accept
  that, or hard-code the command registers of the P16's four devices (open by decision, R1-02 of
  the PR #3 exit gate);
- [ ] while 0002 has a probe deferred the device has no `power/wakeup`, so a udev rule that
  writes it at bind time gets an error and its setting is lost when the device comes up;
- [ ] after a give-up of 0002 the device stays bound, so recovering it by hand takes unbind then
  bind;
- [ ] Windows' PEP writes a `SuspendMode` flag to firmware that Linux's port doesn't: untested,
  and the one lead left on the cause;
- [ ] report the DMA fault to ASUS and NVIDIA;
- [ ] `scripts/check.sh` checks the module for 0002 but not for 0003;
- [ ] check that `/etc/dracut.conf.d/50-i2c-hid-early.conf` is gone on rtx24.

## Power and suspend

- [ ] **Unattended wake from s2idle.** On 7.3 with BIOS 300, only the internal keyboard and the
  power button woke the P16; RTC alarms (rtc0; rtc1 returns EIO), Wake-on-LAN through the dock,
  USB devices on the dock and Wi-Fi WoWLAN did not. BIOS 300's DSDT gives the PCIe root ports
  (`RP0`) `_S0W 0x04` but no `_PRW` (seankd3/asus-proart-p16-rtx-spark-linux#10). Recheck on
  BIOS 305; then try an SSDT override from the initramfs that adds `_PRW`.
- [ ] **SD reader warning on resume** (`Trying to free already-free IRQ 322`, mmc0, `sdhci-pci`,
  via pciehp), seen on 7.3: recheck on this kernel.
- [ ] **BIOS update.** The README's 7.3 validation was on BIOS 300; rtx24 has run 305 since
  2026-11-30. The BIOS-300 baseline (ACPI dump, `check.sh` outputs) is in
  `/home/bsneed/work/bios-300-baseline/` on rtx24 and spark1. Diff 305's tables for `_PRW`.
- [ ] **Long-sleep audio test.** Suspend for 30+ minutes and check the mic, headphone jack and
  tweeters. If they die, try proart-p16-linux's `optional/sleep-audio.sh`.
- [ ] nvidia-powerd isn't in Ubuntu's arm64 620 packages (620.73.04; recheck 620.85.02).
  NVIDIA's aarch64 `.run` has it (2.0), but it exited at once on the P16 without reporting NVPCF.
- [ ] *(optional)* **615 without `RMSkipACPIBattCap` on AC**, for
  NVIDIA/open-gpu-kernel-modules#1521.

## Upstream and reporting

- [ ] Before sending 0004 upstream, make `acpi_gpio_wake_irq_triggered()` ask the IRQ core
  whether a wake IRQ fired, instead of reading "wakeup set and no longer armed", which misreads
  nested-thread IRQs (PR #5's exit gate, G-02; [docs/ec-s2idle-wake.md](docs/ec-s2idle-wake.md)).
- [ ] Report 0002 to linux-input, 0003 to linux-i2c and linux-mediatek, 0004 to linux-acpi,
  linux-gpio and the IRQ maintainers (and to Canonical, whose power_wrap it extends).
- [ ] The NVIDIA bug drafted in `docs/nvidia-gb20b-suspend.md` needs no filing if a suspend on
  620.85.02 confirms the source (GB20B is off the power-management-unsupported list there);
  otherwise confirm first whether DGX Spark's GB10 (10de:2e12) is a GB20B (`PMC_BOOT_42` as root
  on spark1).
- [ ] Comment on NVIDIA/open-gpu-kernel-modules#1521 with our dock / charger / battery GPU clock
  table and the override result.
- [ ] Comment on seankd3/asus-proart-p16-rtx-spark-linux#10 with the `_PRW` finding.
- [ ] Open a PR to LeonMarzollDev/proart-p16-linux from `bsneed/install-lsp-plugins` (installs
  `lsp-plugins-lv2`, which PipeWire needs for the speaker crossover).
- [ ] Follow Ubuntu's [LP #2175497](https://bugs.launchpad.net/bugs/2175497) (the
  nvidia-persistenced ordering cycle; drop the override from `install.sh` once a fixed
  `nvidia-compute-utils-620` is published) and
  [LP #2175498](https://bugs.launchpad.net/bugs/2175498) (empty Show Apps grid; plain Ubuntu).
- [ ] Tell Leon how his DKMS modules (proart-battery, proart-audio, hid-asus-proart) fare on this
  kernel, once that is known.

## Repo

- [ ] `install.sh` doesn't check the free space in `/boot` before installing the kernel (an
  initramfs per kernel); Ubuntu's own kernel packages don't either.

## rtx24 housekeeping

- [ ] Remove passwordless sudo (`/etc/sudoers.d/90-bsneed-nopasswd`) once bring-up is done.
- [ ] Decide on the touchpad (TP) firmware update MyASUS offers. Skipped for now: Leon's libinput
  quirk and haptics are tuned to the current firmware.
- [ ] *(optional)* proart-p16-linux's `optional/ui-control.sh` (ydotool) for remote GUI testing.
- [ ] *(optional)* Secure Boot with our own MOK key for the kernel and DKMS modules.
