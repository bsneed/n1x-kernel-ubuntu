# n1x-kernel-ubuntu

Canonical's RTX Spark kernel for the NVIDIA N1x laptops (`linux-nvidia-bos` 7.0.0-2027.28, from
[ppa:canonical-nvidia/rtx-spark](https://launchpad.net/~canonical-nvidia/+archive/ubuntu/rtx-spark)),
rebuilt with the fixes in [`patches/ubuntu/`](patches/ubuntu/README.md) and packaged as Ubuntu
26.04 arm64 `.deb`s that install next to Canonical's kernel. The fixes: i2c-hid retries a failed
probe and i2c-mt65xx keeps reads off the SoC's I2C DMA, so the ProArt P16's keyboard and touchpad
come up; suspend-to-idle sleeps through the embedded controller's housekeeping; and r8152 drives
Realtek's RTL8157 and RTL8159 USB Ethernet chips.

Canonical's kernel stays installed and keeps updating with `sudo apt full-upgrade`. When
Canonical publishes a new kernel, boot theirs to see what it fixes, then rebuild this one on
their new source with only the patches still needed ([docs/rebase.md](docs/rebase.md)).

**Status:** built and rehearsed on 2026-12-18 in an Ubuntu 26.04 arm64 chroot, **not yet booted
on any machine**. That rehearsal
([docs/rehearsal/2026-12-18-canonical-rc5.md](docs/rehearsal/2026-12-18-canonical-rc5.md))
built the full patch set (0002, 0003, 0004, 0010–0018) in 22 minutes, and installed, upgraded and
removed a trial kernel with `0003` alone next to Canonical's kernel on a copy of the P16's packages.
The NVIDIA package was rehearsed the same way on 2026-12-19, an NVIDIA update included
([docs/rehearsal/2026-12-19-nvidia-0009.md](docs/rehearsal/2026-12-19-nvidia-0009.md)).
Not in this kernel: Omarchy's USB4/Thunderbolt dock support and its DRIPS (deepest idle state)
work, each a later PR ([TODO.md](TODO.md)).

Until 7.3.6-n1x10 this repository built kernel.org 7.3 with Omarchy's `linux-omarchy-aarch64`
recipe and a patched NVIDIA driver. That history is in git and in the docs it left behind
([docs/nvidia-gb20b-suspend.md](docs/nvidia-gb20b-suspend.md),
[docs/mt7925-reset-panic.md](docs/mt7925-reset-panic.md)).

## What's in it

| Piece | What it is |
|---|---|
| `linux-image-7.0.0-2027.28-n1x1`, `linux-headers-7.0.0-2027.28-n1x1` | Canonical's `linux-nvidia-bos` 7.0.0-2027.28 source package (upstream 7.0.14) + `patches/ubuntu/`, on Canonical's own config of that kernel + `config/n1x.config`, built with the kernel's `make bindeb-pkg`. |
| `n1x-nvidia-dkms-620-open` 620.85.02-n1x1 | NVIDIA's open kernel modules 620.85.02 (NVIDIA's source tarball) + [`patches/nvidia/0009`](patches/nvidia/README.md), USB-C outputs reported as DisplayPort, as a DKMS package that DKMS builds for our kernels only, and only while the NVIDIA user space is 620.85.02. Otherwise Ubuntu's stock `nvidia-dkms-620-open`, at the user space's version, builds instead. |

Every input is pinned in [`sources`](sources): Canonical's `.dsc`, orig tarball and diff, the
headers package the base config comes from, and NVIDIA's tarball, each by SHA-256. `build.sh`
also checks that the `.dsc` lists exactly those files with those sums.

### Next to Canonical's kernel

`uname -r` is `<Canonical's version>-n1x<N>`: `7.0.0-2027.28-n1x1`, where Canonical's is
`7.0.0-2027-nvidia-bos`. The packages have their own names (source `linux-n1x`) and no
`Provides`, `Conflicts`, `Replaces`, `Breaks` or `Depends`, and none of Canonical's packages names
them, so apt never takes them for Canonical's: `apt full-upgrade` neither upgrades nor removes
them, and `apt autoremove` keeps them (installed from files, no metapackage depends on them).
`/proc/version_signature` names this build too. Canonical's kernel, its signed image, its
prebuilt NVIDIA modules and its metapackages stay as they are; `install.sh` refuses any apt
transaction that would change them.

### NVIDIA

`install.sh` installs `n1x-nvidia-dkms-620-open` and Ubuntu's `nvidia-dkms-620-open` at the
version of the installed `nvidia-kernel-common-620` (unless it is there already), and pins,
holds and blocks nothing. Both are DKMS module `nvidia`; for each n1x kernel DKMS builds ours
while the user space is 620.85.02, and Ubuntu's otherwise. `/etc/dkms/nvidia.conf`, written
first, keeps Ubuntu's off Canonical's kernels (they keep their prebuilt
`linux-modules-nvidia-620-open-*` modules) and, while ours applies, off ours. A kernel hook of
our package builds ours for any n1x kernel installed later, with `install.sh` or without.

When Ubuntu updates NVIDIA, `apt full-upgrade` moves the user space and `nvidia-dkms-620-open`
together as usual, and DKMS builds Ubuntu's new version for our kernel: it boots with a matching
driver, without 0009 (USB-C outputs show as `Unknown-N` again). `check.sh` warns that 0009 is
not applied until our package is rebuilt on the new version
([docs/rebase.md](docs/rebase.md#nvidia-a-new-user-space)). The other NVIDIA patches of the 7.3 kernels wait in
`patches/nvidia/later/` for the PRs that need them, USB4 docks above all
([patches/nvidia/README.md](patches/nvidia/README.md#not-applied-later)).

### Patches

Applied in name order on Canonical's tree after `dpkg-source -x` and Canonical's reconstruct
script, with `patch -Np1 --fuzz=0` (`apply_patch_dir`). A patch Canonical already carries
fails the build. Each patch's header says why it is carried and when to drop it; the
[table in patches/ubuntu](patches/ubuntu/README.md) has the drop conditions.

- **0002** (ours, not upstream): on the ProArt P16 H7607BA (DMI), i2c-hid retries a probe that
  fails with a timeout or reads a bad report descriptor, every 5 s for up to 300 s, instead of
  giving up on the keyboard, touchpad, touchscreen or hotkey device for the whole boot. It is the
  net under 0003 ([docs/i2c-hid-probe-retry.md](docs/i2c-hid-probe-retry.md)).
- **0003** (ours, not upstream): i2c-mt65xx drives the MT8901's I2C controllers the way the
  vendor's Windows driver does: it resets the controller before every transfer and sends every
  read, and every short write, through the FIFO instead of the SoC's I2C DMA, which on some boots
  hangs transfers and leaves the keyboard and touchpad dead
  ([docs/i2c-mt65xx-windows-parity.md](docs/i2c-mt65xx-windows-parity.md)).
- **0004** (ours, not upstream): on N1x laptops (MT8901 with `NVDA0200`), Canonical's power_wrap
  gets suspend-to-idle ops like x86's: when the EC's event line alone woke the CPU, its `_EVT`
  runs while still suspended, and the laptop resumes only if it reported a wakeup (lid opened,
  power button, low battery) or another source fired. It acts only in suspend-to-idle, not in
  "deep", Canonical's default, and does nothing while `gpiolib_acpi.ignore_wake=NVDA9221:00@20`
  is set, which stays for now ([Known issues](#known-issues),
  [docs/ec-s2idle-wake.md](docs/ec-s2idle-wake.md)). Ported from PR #5 (7.3 + Omarchy).
- **0010–0018** (upstream, unchanged): upstream's RTL8157 (0bda:8157) and RTL8159 (0bda:815a)
  support in r8152, from Linux 7.1 and 7.2, which Canonical's 7.0.14 doesn't have. 0018 loads the
  PHY firmware `rtl_nic/rtl8159-1.fw`, which no linux-firmware ships yet; without it the RTL8159
  links at up to 5G (see [Known issues](#known-issues)).

0001, the MT7925 reset-panic fix, went at 7.3.6-n1x9 (7.3.6 had it). Numbers 0005–0009 are left
for the EC work.

### Config

The base is Canonical's own config of this kernel, the `.config` in
`linux-headers-7.0.0-2027-nvidia-bos` 7.0.0-2027.28 (the same file as the P16's
`/boot/config-7.0.0-2027-nvidia-bos`), checked by SHA-256. `config/n1x.config` keeps the N1x
platform options as checks and changes one thing: kernel crash logs stay out of UEFI variables
(`CONFIG_EFI_VARS_PSTORE_DEFAULT_DISABLE=y`). The build fails if any line does not survive
`olddefconfig` (`scripts/config-check.sh`). Modules are signed with a key made during the build
and thrown away, so Secure Boot must be off.

## Supported hardware

| Machine | BIOS | Result |
|---|---|---|
| ASUS ProArt P16 H7607BA: RTX Spark N1X with the 18-core CPU and the 5120-core GPU (10de:2e06) | H7607BA.305 | Not yet booted with this kernel. Canonical's 7.0.0-2027-nvidia-bos runs on it. |

`install.sh` refuses to run without one of the three N1X GPUs (10de:2e03, 2e06, 2e13) and warns
on any machine but the P16 H7607BA. 0002 acts only on the P16 H7607BA; 0004 on N1x laptops
(MT8901 with `NVDA0200`, not the GB10 desktops) whose EC event line is a wake source. Other N1x
laptops are untested here. On the P16, set it up with
[proart-p16-linux](https://github.com/LeonMarzollDev/proart-p16-linux) as usual; how its DKMS
modules (battery, audio, keyboard) fare on this kernel has not been checked.

## Build

On Ubuntu 26.04 arm64:

```sh
sudo apt-get install $(cat scripts/build-deps.txt)
bash scripts/build.sh            # out/*.deb, out/SHA256SUMS, out/SOURCE
```

Or on any arm64 machine with Docker, in a clean `ubuntu:26.04` container:

```sh
bash scripts/container-build.sh
```

`build.sh` takes `--jobs N`, `--prepare-only` (unpack, patch and configure, then stop) and
`--allow-dirty` (build from a checkout with changes; it refuses otherwise, since the commit goes
into `out/SOURCE` and the build timestamps). `build/` holds the downloads, Canonical's tree and
the object tree; delete it when you're done. The trial build of the rehearsal took 28 minutes
with `--jobs 18` in an Ubuntu 26.04 arm64 environment. That environment had more packages than
`scripts/build-deps.txt`, so the list is not yet proven sufficient alone (TODO.md).

The `debs` job in `.github/workflows/build.yml` runs the same build on GitHub's
`ubuntu-24.04-arm` runner in an `ubuntu:26.04` container, on tags, by hand
(`workflow_dispatch`), or for a commit whose message contains `[build]`, and uploads `out/`.

## Install

On the laptop, running Canonical's kernel and its NVIDIA 620 driver, with the packages in `out/`
(or elsewhere, with `--debs DIR`):

```sh
sudo bash scripts/install.sh
sudo reboot                      # GRUB boots 7.0.0-2027.28-n1x1 (it sorts first)
bash scripts/check.sh            # kernel, GRUB, NVIDIA, and on the P16 keyboard and suspend
```

Secure Boot must be off; `install.sh` stops if it is on. It checks the packages against
`SHA256SUMS`, simulates the whole apt transaction and stops before changing anything if apt would
remove anything or change any package but ours. Then it installs the kernel,
`n1x-nvidia-dkms-620-open` and `nvidia-dkms-620-open`, checks that DKMS built our driver for our
kernel (and takes our kernel off again if not), refreshes every initramfs, writes an nvidia-persistenced unit without Ubuntu's
ordering cycle when needed, and runs `update-grub`. A machine that still has the 7.3 kernels'
install is refused until that release's `install.sh --remove` has run.
[docs/install.md](docs/install.md) has every step.

## GRUB: which kernel boots

`install.sh` doesn't change GRUB's settings. With Ubuntu's `GRUB_DEFAULT=0`, GRUB boots its first
entry, the newest kernel by GRUB's version sort. `7.0.0-2027.28-n1x1` sorts above Canonical's
`7.0.0-2027-nvidia-bos`, so ours boots by default. Canonical's next ABI,
`7.0.0-2028-nvidia-bos`, sorts above ours, so after `apt full-upgrade` brings it GRUB boots
Canonical's until ours is rebuilt on it (`7.0.0-2028.<upload>-n1x1`). `tests/t-grub-order.sh`
checks this order with sort, dpkg and, where GRUB is installed, GRUB's own `version_sort`.

`install.sh` and `check.sh` warn, and leave things as they are, when `GRUB_DEFAULT` is not `0`
(with `saved`, GRUB boots the entry saved last), or when `grub.cfg`'s first entry is not ours:
a newer kernel, `GRUB_TOP_LEVEL`, or a `GRUB_FLAVOUR_ORDER` that names `nvidia-bos` (a flavour
named there goes first whatever its version). The P16's `GRUB_FLAVOUR_ORDER=nvidia`, from
`dgx-desktop-kernel-configuration`, matches kernels ending in `-nvidia` only, so it changes
nothing here.

To boot Canonical's kernel instead:

- **From the menu.** The P16's menu is hidden with a timeout of 0. Press Esc (or hold Shift) as
  GRUB starts, then choose "Advanced options for Ubuntu" and "Ubuntu, with Linux
  7.0.0-2027-nvidia-bos".
- **Once, from a running system:**
  `sudo grub-reboot 'Advanced options for Ubuntu>Ubuntu, with Linux 7.0.0-2027-nvidia-bos'`,
  then reboot. The next boot after that is GRUB's default again. This works with
  `GRUB_DEFAULT=0`: Ubuntu 26.04's `/etc/grub.d/00_header` (grub 2.14-2ubuntu2.1) reads
  `next_entry` from `grubenv` whatever `GRUB_DEFAULT` is. Not yet tried on the P16.

## Known issues

- **USB4/Thunderbolt docks** fall back as they do on Canonical's kernel: neither has a driver for
  the N1x USB4 host routers (Omarchy's, `USB4_PLATFORM_NHI`), so docks get no USB4 tunnels,
  DisplayPort included. That driver comes in a later PR.
- **Suspend and the EC's wake line.** On the P16 (BIOS 305), Canonical's kernel ends every
  suspend, "deep" and suspend-to-idle alike, 4–5 s in (why "deep" does is not known), unless the
  kernel command line has `gpiolib_acpi.ignore_wake=NVDA9221:00@20`. With it, suspend-to-idle
  stayed asleep (1.7 to 36 minutes in the P16's journal of 2026-12-18), but opening the lid no
  longer wakes the laptop. Keep it: GRUB gives every kernel the same command line (here from
  `/etc/default/grub.d/95-n1x-ec-ignore-wake.cfg`; [how to add
  it](docs/ec-s2idle-wake.md#adding-the-parameter)), Canonical's kernel needs it, and ours should
  default to "deep" too (Canonical's config; `s2idle [deep]`), which 0004 doesn't touch. With it,
  0004's ops do nothing and ours suspends like Canonical's; without it, 0004 should keep
  suspend-to-idle asleep and let the lid wake it, untested so far
  ([docs/ec-s2idle-test.md](docs/ec-s2idle-test.md), TODO.md); `check.sh` warns when it is missing.
- **I2C DMA.** On some boots the SoC's I2C DMA hangs transfers to the P16's keyboard, touchpad,
  touchscreen and hotkey device (it is not the devices; Windows never shows it). 0003 keeps reads
  off that DMA and 0002 retries a probe that still fails for up to 5 minutes. It is a
  mitigation, validated on 7.3 over one bad boot and a few good ones, not a fix of the cause, and
  not yet run on this kernel. Canonical's kernel can leave them dead until the next boot.
- **RTL8159 at up to 5G.** r8152 asks for `rtl_nic/rtl8159-1.fw`, which is in neither Ubuntu
  26.04's linux-firmware nor upstream linux-firmware (a netdev thread of November 2026, "rtl_nic:
  request for rtl8159-1.fw", asks for it). The kernel logs
  `unable to load firmware patch rtl_nic/rtl8159-1.fw (-2)` and the RTL8159 links at up to 5G.
  Not tested with an RTL8157 or RTL8159 adapter.
- **Modules Canonical ships separately.** The ZFS, nvidia-fs and mstflint modules come with
  Canonical's kernel as `linux-main-modules-{zfs,nvidia-fs,mstflint}-*` packages built outside its
  kernel tree. `bindeb-pkg` builds only the tree's own modules, so this kernel has none of them:
  don't boot it from ZFS.
- **Secure Boot** must be off: the kernel and its modules are signed with a throwaway key.
- `bindeb-pkg` makes no `linux-image-*-dbg` package (it is turned off: gigabytes of debug info).

## FAQ

- **Red "Dependency failed for sssd-…socket" lines at boot?** Stock Ubuntu 26.04, not this
  kernel: sssd's sockets are enabled with no `/etc/sssd/sssd.conf`. If you don't use sssd,
  silence them with `sudo systemctl disable sssd-{nss,autofs,pac,pam,ssh,sudo}.socket`.
- **An orange "Found ordering cycle" line at boot?** Ubuntu's nvidia-persistenced unit;
  `install.sh` takes care of it ([step 5](docs/install.md#what-installsh-does)). Run `install.sh`
  again after an NVIDIA update.

## Remove

```sh
sudo bash scripts/install.sh --remove
sudo reboot
```

This purges every n1x kernel package, `n1x-nvidia-dkms-620-open`, and `nvidia-dkms-620-open` if
`install.sh` installed it, in one apt transaction it checks first, takes DKMS's builds for our
kernels off, deletes what `install.sh` wrote, and runs `update-grub`. Canonical's kernels, their
NVIDIA modules and their metapackages stay ([details](docs/install.md#what---remove-does)).
`sudo apt purge n1x-nvidia-dkms-620-open` alone keeps our kernel and hands it to Ubuntu's driver.

## Updates

- **Canonical's kernels** update with `sudo apt full-upgrade` as usual, with their prebuilt NVIDIA
  modules. A new ABI sorts above ours and becomes GRUB's default: boot it, see what it fixes, then
  rebuild ours on it ([docs/rebase.md](docs/rebase.md)). A new upload under the same ABI
  (7.0.0-2027.29, say) keeps the release name `7.0.0-2027-nvidia-bos`, so ours stays first.
- **NVIDIA**: Ubuntu updates `nvidia-dkms-620-open` with the user space and DKMS builds it for
  our kernel, without 0009 (above). Rebuild ours on the new version
  ([docs/rebase.md](docs/rebase.md#nvidia-a-new-user-space)) and run `install.sh` again: it installs it, keeps the
  nvidia-persistenced unit in step and refreshes every initramfs, ours included
  ([docs/install.md](docs/install.md#updates)).
- **This kernel**: each new release (`N1X_REVISION` raised, or a new Canonical base) is a new
  package name. `sudo bash scripts/install.sh` installs it next to the previous one and it sorts
  above it. After a good boot, purge the old one by its release, never the running kernel
  (`uname -r`), taking DKMS's build off first when `dkms status` lists it under `arm64`
  ([docs/install.md](docs/install.md#updates)):

  ```sh
  sudo dkms unbuild nvidia/620.85.02-n1x1 -k 7.0.0-2027.28-n1x1 -a arm64
  sudo apt purge linux-image-7.0.0-2027.28-n1x1 linux-headers-7.0.0-2027.28-n1x1
  ```

## Tests

```sh
bash tests/run.sh                # the helpers in scripts/ and the patches: tests/t-*.sh
shellcheck scripts/*.sh tests/*.sh nvidia-dkms/postinst nvidia-dkms/prerm nvidia-dkms/postrm nvidia-dkms/kernel-postinst
```

The patch tests apply each patch to the files of Canonical's tree it touches
(`tests/fixtures/linux-nvidia-bos-7.0.0-2027.28/`, pinned by SHA-256) and run 0002's, 0003's and
0004's code against fake devices (`tests/i2c-hid-retry`, `tests/i2c-mt65xx`, `tests/ec-s2idle`).
CI's `lint` job runs both on every push.

## Credits

- Canonical: the RTX Spark kernel (`linux-nvidia-bos`), its config and packaging, and Ubuntu's
  NVIDIA packages. This repository rebuilds their kernel with a few patches.
- NVIDIA: the N1x platform and its open
  [GPU kernel modules](https://github.com/NVIDIA/open-gpu-kernel-modules).
- Birger Koblitz and Chih Kai Hsu (Realtek): upstream's RTL8157/RTL8159 support in r8152
  (0010–0018), and the netdev maintainers who merged it.
- [Omarchy](https://github.com/omacom/omarchy-pkgs): the `linux-omarchy-aarch64` recipe this
  repository built until 7.3.6-n1x10, its N1x patches (Birk Skyum and the Omarchy authors), and
  the NVIDIA N1x display patches in `patches/nvidia/` (0009, Ryan Hughes, and those in `later/`).
- The ProArt P16 work this builds on:
  [LeonMarzollDev/proart-p16-linux](https://github.com/LeonMarzollDev/proart-p16-linux),
  [johannhartmann/asus-proart-p16-rtx-spark-linux](https://github.com/johannhartmann/asus-proart-p16-rtx-spark-linux)
  and [seankd3/asus-proart-p16-rtx-spark-linux](https://github.com/seankd3/asus-proart-p16-rtx-spark-linux).

## License

GPL-2.0-only, as the kernel. The NVIDIA open kernel modules in `n1x-nvidia-dkms-620-open` are
dual MIT/GPL-2.0.
