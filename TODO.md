# TODO

Open work on n1x-kernel-ubuntu and the ASUS ProArt P16 (H7607BA, BIOS H7607BA.300) it was
validated on. Check items off here when they land; move anything that turns into a known
limitation into the README.

## Display

- [x] **Dell U4025QW at 5120x2160 120 Hz** (2026-11-22). Use the laptop's **HDMI** port. It runs
  `HDMI FRL (DSC)` at 120 Hz with VRR, and survives reboots, unplugs and replugs. Put the keyboard
  and mouse on the TS5 Plus, which then carries only USB and Ethernet. Through a USB4
  DisplayPort tunnel (the TS5 Plus's DP port, or the Dell's own Thunderbolt input) the link is
  unreliable:
  - The first tunnel after a boot or a full reconnect trains at HBR x4 (8640 Mb/s), where DSC
    fits only 60 Hz. Replugging the DP cable, or power-cycling the Dell, rebuilds the tunnel at
    HBR3 x4 (25920 Mb/s), and 120 Hz is offered. Seen on the dock's DP OUT (1:11) with the Dell's
    hub out of the path, so it isn't the Dell's Thunderbolt Daisy Chain setting or its inputs.
  - Best guess, not proven: the N1x DP IN's hardware DPCD auto-read (NVIDIA Bug 6102109) records
    the lower rate, and NVIDIA's software auto-read workaround (Realtek sinks; the Dell reports
    OUI 00:E0:4C) is applied only after that first read. Logs: rtx24 `/home/bsneed/work/testA/`.
  - Not reported to NVIDIA; the data isn't conclusive enough.
- [x] **Red and orange messages at boot** (2026-11-21). The coloured text was systemd's status
  lines, not the kernel (`quiet` keeps kernel messages off the console). Fixed on rtx24; after a
  reboot PID 1 logs no warnings:
  - Red `Dependency failed for sssd-*.socket` x6: sssd ships enabled with no `/etc/sssd/sssd.conf`.
    Fix: `systemctl disable sssd-{nss,autofs,pac,pam,ssh,sudo}.socket`. Plain Ubuntu, not ours.
  - Orange `sysinit.target: Found ordering cycle`: Ubuntu's `nvidia-compute-utils-620` orders
    `nvidia-persistenced` (after `sysinit.target`) `Before=systemd-backlight@backlight:nvidia_0`
    (before it). Fix: `/etc/systemd/system/nvidia-persistenced.service`, the packaged unit minus
    that line (an empty `Before=` drop-in can't reset the list).
  - Kernel side, journal only, all harmless: BIOS 300 firmware bugs (ACPI thermal "No valid trip
    points" x8, GICv3 illegal GSI2, arch_timer without EL2 virtual timer, ACPI `_STA` error on a
    PCIe NVMe slot), SoundWire probe deferral (-517), Cirrus dummy regulators, SMMU/MPAM/DMA-mask
    info.
- [x] **Ship the nvidia-persistenced override in `scripts/install.sh`** (2026-11-21): generated
  from the packaged unit on every run, removed by `--remove`, checked by `check.sh`.
- [x] Report the nvidia-persistenced ordering cycle against Ubuntu's nvidia-graphics-drivers-620
  (2026-11-21, [LP #2175497](https://bugs.launchpad.net/bugs/2175497)). Drop the override from
  `install.sh` once a fixed `nvidia-compute-utils-620` is published.
- [x] **README: AppArmor differs from stock Ubuntu** (2026-11-21, Known issues).
- [ ] *(moot with HDMI)* **Dock hotplug with a display on the USB4 tunnel.** Seen 2026-11-21/22 on
  7.3 + NVIDIA 620, only when the Dell is carried over the tunnel:
  - On a cable unplug, `nvidia-modeset` logs `AuxChCtl Failing` and `DPCONN> Zombie? 1` and keeps
    the connector alive, so GNOME doesn't fall back to the internal panel (or does so late).
    Turning the Dell off (DP adapter unplug, USB4 link stays up) falls back instantly.
  - On a replug, GNOME's modeset waits about 30 s for the dock's PCIe tunnel
    (`pciehp: Slot(0): Card present / Link Up`); PipeWire underruns (audio blips) at that moment.
  - The port next to HDMI brought no picture once, with a WARN in `nvidia_drm`
    (`__nv_drm_handle_flip_event`); dmesg in rtx24 `/home/bsneed/work/replug-1628/`.
  - Once, ~6 min after a replug, NetworkManager, tailscaled and kernel workers hung >2 min on a
    mutex held by `irq/315-pciehp`. Worth watching for with the dock carrying only USB/Ethernet.

## Kernel

- [x] **Move the base to 7.3.2 or newer and drop `patches/ubuntu/0001`** (2026-12-02, 7.3.6-n1x9).
  Omarchy's recipe moved to kernel.org 7.3.6 (7.3.6-24); 0001 is in it and is gone
  ([docs/mt7925-reset-panic.md](docs/mt7925-reset-panic.md#dropped-at-736-n1x9)).
- [ ] **Test 7.3.6-n1x10 on rtx24** (built on spark1, not installed): keyboard and touchpad over
  boots (0003's error paths and 0002's wakeup while deferred changed), Wi-Fi, USB4 dock, NVIDIA
  620 DKMS, s2idle. 7.3.6-n1x9 (0002 rebased, 0003 unchanged) has been rtx24's daily kernel
  since 2026-12-02, keyboard and touchpad working; the rest of this list is not recorded as
  checked on it. The s2idle
  run should show each PCIe device that was runtime-suspended before it coming back after it:
  the USB4 dock's tunnelled devices (10GbE, its USB), Wi-Fi, the NVIDIA GPU and the SD reader.
  7.3.6 has "PM: suspend: Do not call suspend_ops->begin()/end() for s2idle", so PSCI's
  `begin()` no longer runs for s2idle and `pm_suspend_via_firmware()` is false during it, for
  every driver. Read in the built 7.3.6 tree, not seen on hardware: the PCI and ACPI resume
  paths read `pm_resume_via_firmware()` and `pm_suspend_no_platform()`, which s2idle on the N1x
  leaves as 7.3 did (never set and always set), so the devices above should behave as on n1x7;
  of the drivers that read the flag that changed, only NVMe's is for hardware the P16 has. After
  the change an NVMe drive is no longer shut down for s2idle on PSCI systems. 1119's commit
  message reports, from a P16's owner (omarchy-pkgs#4271) and a Surface Laptop Ultra, that the
  SoC then leaves its deepest state every 0.5 s and draws 11–14 W asleep instead of under 2 W;
  not seen on rtx24. Omarchy's 1119 shuts the drive down again on machines whose DMI
  `sys_vendor` is exactly `ASUS` and `product_family` exactly `ProArt P16`. rtx24 matches: read
  on 2026-12-02 (BIOS H7607BA.305), `sys_vendor` `ASUS`, `product_family` `ProArt P16`,
  `product_name` `ProArt P16 H7607BA`, `board_name` `H7607BA`, NVMe Samsung PM9C1a
  (144d:a80d). Still to check on n1x9 or n1x10: that s2idle shuts the drive down with no `nvme.quirks=`,
  and the power it draws asleep, as a figure of its own. There is none to compare it with:
  7.3.0-n1x7 drew about 6 W in lid-closed s2idle in late November 2026, but on BIOS
  H7607BA.300, which hid the deeper idle states; BIOS 305 exposes them, and no clean long
  sleep-power figure for n1x7 on 305 is recorded here. n1x9 and n1x10 don't carry PR #5's
  `patches/ubuntu/0004`, so on BIOS 305 every s2idle ends 4-5 s in unless
  `gpiolib_acpi.ignore_wake=NVDA9221:00@20` is on the kernel command line: run this test with
  it, and wake the laptop with a key or the power button, since with it opening the lid doesn't.
- [ ] Omarchy's `nvidia-0010` (7.3.6-24) exempts every GB20B from 620's power-management
  block; ours exempts only 10de:2e03/2e06/2e13. Keep ours narrow unless NVIDIA says GB10
  (2E12) suspends too; mention theirs in the NVIDIA report.
- [ ] Decide whether to tell Omarchy that its 620 rebase of `nvidia-0005` (7.3.6-24) sets
  `bRetrainAfterUnplug = true` in `notifyLongPulseInternal()`'s plug path, after the OUI
  handshake, where its 615 original set it in the unplug code, which 620 moved into
  `notifyLongPulseUnplug()` (ours is there; README, Patches). Not filed.

## Power and suspend

- [ ] **Unattended wake from s2idle.** Only the internal keyboard and the power button wake the
  P16. RTC alarms (rtc0; rtc1 returns EIO), Wake-on-LAN through the dock, USB devices on the dock
  and Wi-Fi WoWLAN do not. BIOS 300's DSDT gives the PCIe root ports (`RP0`) `_S0W 0x04` but no
  `_PRW` (see seankd3/asus-proart-p16-rtx-spark-linux#10). Try an SSDT override from the initramfs
  that adds `_PRW`, then retest Wi-Fi and dock wake.
- [x] **Closing the lid suspends** (2026-11-22). BIOS 300's EC helpers (`RWEC` & co.) read their
  own request back (`Local0 = FFAC = Local0` with fields on the request buffer), so `LID0._LID` is
  always "open" and lid events never arrive. proart-p16-linux's `proart_battery` 1.9 reads EC
  register 0xE0 over FF-A and registers an "ASUS ProArt P16 Lid Switch" when ACPI's lid is broken
  (BIOS .303 reportedly fixes the AML). Sent to Leon as LeonMarzollDev/proart-p16-linux#6; installed
  on rtx24 via DKMS for all kernels. Opening the lid wakes it.
- [ ] **s2idle wakes on its own with the lid closed.** Every wake, lid-open included, comes in on
  IRQ 72 (`mt-eint` GPIO 20, "ACPI:Event", the EC event line); logind re-suspends after its 30 s
  holdoff. Seen 2 times in 4 runs, both on AC (charger events suspected), none on battery. Same as
  omarchy issue #18755 on BIOS .303; omarchy-pkgs#1958 works on coordinated s2idle. Costs battery,
  not safety.
- [ ] **SD reader warning on resume:** `Trying to free already-free IRQ 322` (mmc0, `sdhci-pci`, via
  pciehp on resume). Predates proart_battery 1.9; the reader comes back. Kernel side.
- [ ] **Internal keyboard and touchpad dead after some boots since touchpad firmware
  V1.26.0918.1** (installed by Windows 2026-11-22). `i2c_hid_acpi ... failed to fetch HID
  descriptor: -110` (or -6) on MKB0001, ASTH0001, the touchscreen and the touchpad, on cold
  boots and restarts alike, so nothing at shutdown causes it (PR #2's shutdown quirk and early
  i2c-hid load didn't help and are gone). The cause is on the host: in some state of the SoC
  the I2C controllers' DMA hangs transfers, cuts reads short or mixes up controllers, while
  transfers through the FIFO never fail; Windows on the same firmware never shows it. What puts
  the SoC in that state is not known.
  `patches/ubuntu/0003` (7.3.0-n1x7) makes i2c-mt65xx reset the controller before every
  transfer, as the Windows driver does, and send every read and every message that sends up to
  16 bytes through the FIFO with no DMA
  ([docs/i2c-mt65xx-windows-parity.md](docs/i2c-mt65xx-windows-parity.md)).
  `patches/ubuntu/0002` (since n1x5) stays under it: i2c-hid retries a failed probe or a bad
  report descriptor, 5 s apart for up to 300 s
  ([docs/i2c-hid-probe-retry.md](docs/i2c-hid-probe-retry.md)).
  On rtx24: n1x6, with only the short transfers off DMA, still hung about 15 long reads in 5
  minutes of a bad boot and left the keyboard dead; on that same boot the n1x7 driver ran 120
  long reads clean. n1x7's first boot and first suspend and resume were clean. Still to do:
  - watch n1x7 and later (n1x9 has 0003 unchanged, n1x10 changes only its error paths) over
    days of boots and lid closes; one clean boot proves little here;
  - 0003's error paths (a timeout, a short FIFO read, stopping the DMA channel before its
    buffers go back) have never run on hardware, only against the fake controller in
    `tests/t-i2c-mt65xx.sh`: look for `transfer timeout`, `read N of M bytes` and `DMA channel
    still running after a reset` in a bad boot's dmesg (the first two at debug level);
  - a FIFO read of up to 16 bytes doesn't check `FIFO_STAT`: if `TRANSAC_COMP` ever came with
    fewer bytes in the FIFO it would read past them (not seen; the harness records it as a
    known limit);
  - transfers that send more than 16 bytes still use DMA: see whether the FIFO can be fed
    during a write, and drop DMA altogether;
  - i2c-hid should reset a device after a failed read (a keyboard whose read was cut off
    stayed dead until it was rebound);
  - [x] reset the controller only before the first message of a repeated-start chain
    (2026-12-03, 7.3.6-n1x10: once per transfer);
  - report 0003 to linux-i2c and linux-mediatek, and 0002 to linux-input;
  - 0002 sends no HID RESET before a retry until a valid HID descriptor has been read, since
    the command register comes only from it: accept that, or hard-code the command registers
    of the P16's four devices (open by decision, R1-02 of the PR #3 exit gate);
  - while 0002 has a probe deferred the device has no `power/wakeup`, so a udev rule that
    writes it at bind time gets an error and its setting is lost when the device comes up;
  - Windows' PEP writes a `SuspendMode` flag to firmware that Linux's port doesn't: untested,
    and the one lead left on the cause;
  - report the DMA fault to ASUS and NVIDIA;
  - `scripts/check.sh` checks the module for 0002 but not for 0003;
  - check that `install.sh` removed `/etc/dracut.conf.d/50-i2c-hid-early.conf` on rtx24;
  - after a give-up of 0002 the device stays bound, so recovering it by hand takes unbind then
    bind (a plain bind gets -EBUSY); releasing the driver from the retry work would deadlock
    against remove.
- [ ] **BIOS update.** rtx24 has run H7607BA.305 since 2026-11-30. The README's validation was
  on 300 and is not recorded as repeated on 305. The BIOS-300 baseline (ACPI dump and both
  `check.sh` outputs) is in `/home/bsneed/work/bios-300-baseline/` on rtx24 and spark1. Diff
  305's tables for `_PRW`, then rerun the regression and wake tests.
- [ ] **Long-sleep audio test.** Suspend for 30+ minutes and check the mic, headphone jack and
  tweeters. If they die, try proart-p16-linux's `optional/sleep-audio.sh`.
- [ ] **Re-verify s2idle with patch 0010 revision 2** (`NVIDIA_N1X_REVISION=2`, scoped to
  10de:2e03/2e06/2e13): a real suspend/resume on rtx24 with the dock, as for revision 1. A
  `pm_test=devices` s2idle cycle passed on 2026-11-21 (the PM notifier no longer refuses).
- [ ] *(optional)* **615 without `RMSkipACPIBattCap` on AC**, for a definitive answer on
  NVIDIA/open-gpu-kernel-modules#1521. On 7.3 + 620 the override made no difference (glmark2
  terrain ~2.5 GHz / 38 W with and without it).

## Upstream and reporting

- [ ] File the NVIDIA bug drafted in `docs/nvidia-gb20b-suspend.md`: 620.73.04 marks GB20B as
  power-management-unsupported and patch 0010 restores working s2idle.
- [ ] Confirm whether DGX Spark's GB10 (10de:2e12) is a GB20B (`PMC_BOOT_42` as root on spark1).
  0010 now exempts only the N1x laptop IDs either way; the answer belongs in the NVIDIA report.
- [ ] Comment on NVIDIA/open-gpu-kernel-modules#1521 with our dock / charger / battery GPU clock
  table and the override result.
- [ ] Comment on seankd3/asus-proart-p16-rtx-spark-linux#10 with the `_PRW` finding, and the SSDT
  result if there is one.
- [ ] Open a PR to LeonMarzollDev/proart-p16-linux from `bsneed/install-lsp-plugins` (installs
  `lsp-plugins-lv2`, which PipeWire needs for the speaker crossover).
- [ ] Follow Ubuntu's [LP #2175498](https://bugs.launchpad.net/bugs/2175498)
  (gnome-shell-ubuntu-extensions, filed 2026-11-21): the Show Apps grid is empty after
  50.26.04.8ubuntu. Plain Ubuntu, not ours.
- [ ] Tell Leon how his DKMS modules fare on 7.3: proart-battery and proart-audio still needed;
  hid-asus-proart replaces the kernel's hid-asus but lacks Omarchy's 1104 (backlight off in sleep)
  and 1109 (Copilot key).

## Repo and CI

- [ ] Check the GitHub Actions arm64 `debs` job (runs 44958464353 on main, 44971485550 on
  `bsneed/review-fixes`). If it can't finish within
  Actions' limits, drop or rework it and update the README's CI paragraph.
- [x] Work through the code-review findings (2026-11-21, branch `bsneed/review-fixes`; every
  finding's resolution is in `docs/reviews/2026-11-21-initial-resolutions.md`, and those of the
  exit-gate review in `docs/reviews/2026-11-21-exit-gate-resolutions.md`).
- [x] ~~Make the postinst build for every kernel with headers.~~ Not needed on 26.04: its dkms
  (3.2.2-1ubuntu1) ships `autoinstall_all_kernels="yes"`, so DKMS's `common.postinst` already
  builds for every kernel with headers. `install.sh`'s `dkms_all_kernels` stays as the check
  that fails loudly.
- [ ] The DKMS package records the commit it was built from (`SOURCE`), so every rebuild from
  a new commit needs `NVIDIA_N1X_REVISION` raised, even when the modules are unchanged (it went
  to 3 for kernel revision 2 alone). Decide whether the commit belongs in that package.
- [ ] `install.sh` doesn't check the free space in `/boot` before installing the kernel (an
  initramfs per kernel); Ubuntu's own kernel packages don't either.
- [ ] *(optional)* `--remove` removes `nvidia-n1x-dkms-620-open` and the 620 user space
  (`name-`), so dpkg keeps their `rc` records (the container rehearsal of the exit-gate fixes).
  docs/install.md now says "removes". Our package has no conffiles, so purging it (`name_`)
  would only drop that record; for the 620 user space, check first that a purge in the same
  transaction as 615's install can't delete a conffile 615 now owns.
- [ ] `--remove` puts Ubuntu's `nvidia-dkms-620-open` back while 7.3 is still installed, so DKMS
  builds Ubuntu's modules for 7.3 too; purging 7.3 afterwards leaves `/lib/modules/7.3.0-n1x1`
  with them and a `dkms status` entry (seen in the exit-gate container rehearsal; `dkms
  kernel_prerm` removed nothing). Check on hardware, and consider purging the kernel packages
  before the NVIDIA restore, or `dkms remove` for the purged release.

## rtx24 housekeeping

- [ ] Remove passwordless sudo (`/etc/sudoers.d/90-bsneed-nopasswd`) once bring-up is done.
- [ ] Decide on the touchpad (TP) firmware update MyASUS offers. Skipped for now: Leon's libinput
  quirk and haptics are tuned to the current firmware.
- [ ] *(optional)* proart-p16-linux's `optional/ui-control.sh` (ydotool) for remote GUI testing.
- [ ] *(optional)* Secure Boot with our own MOK key for the kernel and DKMS modules.
