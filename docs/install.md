# Installing, removing and updating

What `scripts/install.sh` does, what `--remove` undoes, and how updates work. The
[README](../README.md) has the short version and the commands.

The kernel is Canonical's RTX Spark kernel (`linux-nvidia-bos`, the one Ubuntu installs on the
N1x laptops as `7.0.0-2027-nvidia-bos`) with this repository's patches, packaged as
`linux-image-7.0.0-2027.28-n1x1` and `linux-headers-7.0.0-2027.28-n1x1`. It installs next to
Canonical's kernel, which stays installed and untouched.

## What install.sh does

It needs Ubuntu 26.04 on arm64 with an RTX Spark N1X GPU, and Secure Boot off: the kernel is
signed with a throwaway build key, which shim and the firmware don't trust, so `install.sh`
stops if `mokutil --sb-state` reports it on. It also stops, before changing anything, on a
machine that still has an install of the 7.3 n1x kernels (7.3.6-n1x10 and before:
`/var/lib/n1x-kernel-ubuntu/previous-kernel` or `nvidia-before`, the `nvidia-n1x-dkms-620-open`
package, or the apt pin `/etc/apt/preferences.d/n1x-kernel-ubuntu-nvidia`): run
`sudo bash scripts/install.sh --remove` from that release's checkout first.

It checks the packages in `out/` against `SHA256SUMS` (a package rebuilt under a version that
is already installed is refused; raise `N1X_REVISION` in `sources`) and simulates the whole
apt transaction (`apt-get -s`). It stops if apt can't do it, would remove any package, would
change the version of any installed package other than ours (so Canonical's kernel, its
prebuilt NVIDIA modules and its metapackages stay as they are), or would install an NVIDIA
620 package of another version than the installed user space. Then it:

1. Installs the kernel and headers packages.
2. Installs Ubuntu's `nvidia-dkms-620-open` at exactly the version of the NVIDIA 620 user space
   that is installed (`nvidia-kernel-common-620`'s; every installed 620 package must have that
   version, or it stops and says which don't), unless it is installed already. DKMS builds the
   NVIDIA modules for our kernel from it. It doesn't pin anything: when Ubuntu updates NVIDIA,
   `apt full-upgrade` updates `nvidia-dkms-620-open` with the rest and DKMS rebuilds.
   Before that it writes `/etc/dkms/nvidia.conf`, which DKMS reads after the module's own
   `dkms.conf`: `BUILD_EXCLUSIVE_KERNEL` limits the `nvidia` DKMS module to n1x kernels
   (`X.Y.Z-ABI.UPLOAD-n1xN`). Without it, `nvidia-dkms-620-open` builds for every kernel with
   headers, Canonical's too: there that is a wasted build while the versions match (DKMS keeps
   Canonical's prebuilt `linux-modules-nvidia-620-open-*` module of the same version), and once
   DKMS's version is newer than Canonical's prebuilt modules, DKMS moves Canonical's module
   aside and installs its own under `updates/dkms`, which takes precedence. With the file,
   DKMS skips Canonical's kernels and they keep their prebuilt modules. If someone else wrote
   that file, `install.sh` stops. If DKMS already has the NVIDIA driver for a Canonical kernel
   (from before), it says so and leaves it.
3. Checks that DKMS built and installed the NVIDIA driver for our kernel (and builds it if the
   package hooks didn't), as `modinfo` sees it, under `updates/dkms`. DKMS knows the module by
   the upstream version (`nvidia/620.85.02`). If the apt transaction or that build fails, it
   purges the kernel packages it just installed, so GRUB doesn't boot a kernel without a
   display driver, then takes off what DKMS built for it, and stops.
4. On the ProArt P16, deletes `/etc/dracut.conf.d/50-i2c-hid-early.conf` if `install.sh` wrote
   it (the unreleased kernels 7.3.0-n1x3 and n1x4 loaded i2c-hid early from the initramfs); the
   probe retry in `patches/ubuntu/0002` replaces it
   ([i2c-hid-probe-retry.md](i2c-hid-probe-retry.md)). A file of that name you wrote yourself is
   left alone, with a warning. Then it refreshes every initramfs (`update-initramfs -u -k all`),
   so each one is built from the modules now installed for its kernel, the NVIDIA ones from DKMS
   included. Ubuntu 26.04 makes the initramfs with dracut (rtx24 has dracut 110-11ubuntu0.1 and no
   `initramfs-tools`), and `update-initramfs` there is dracut's wrapper, so initramfs-tools hooks
   such as `nvidia-kernel-common-620`'s `framebuffer-nvidia` don't run. dracut's `drm` module takes
   only `drivers/gpu/drm` modules, and on rtx24 NVIDIA loads after the switch to the root file
   system (journal: root at 1.67 s, NVRM at 6.03 s), so from `/lib/modules`; the initramfs itself
   (root-only) was not read.
5. Writes `/etc/systemd/system/nvidia-persistenced.service` when Ubuntu's unit needs it.
   `nvidia-compute-utils-620`'s unit (620.85.02 too) says
   `Before=systemd-backlight@backlight:nvidia_0.service` but runs after `sysinit.target`, which
   that backlight unit runs before: on the N1x, whose panel backlight is the NVIDIA GPU's,
   systemd reports `Found ordering cycle` at every boot and drops a job to break it. A drop-in
   can't take an entry out of `Before=`, so the file is the packaged unit without that line,
   with a header saying so. Every run of `install.sh` writes it again from the installed unit
   (run it after an NVIDIA update), and deletes it once the packaged unit no longer has the
   line. An override you wrote yourself is left alone. After writing or deleting it, it runs
   `systemctl daemon-reload`; if that fails (systemd not running as PID 1, as in a container, or
   its bus unavailable), it warns and goes on, and systemd reads the change at the next boot.
   `--remove` does the same.
6. Runs `update-grub` and says which kernel GRUB boots by default.

It records in `/var/lib/n1x-kernel-ubuntu/installed-by-install.sh` that it installed
`nvidia-dkms-620-open`, so that `--remove` takes away only what it added.

## GRUB

`install.sh` doesn't change GRUB's settings. With Ubuntu's `GRUB_DEFAULT=0` GRUB boots its
first entry, the newest kernel by GRUB's version sort (`/etc/grub.d/10_linux`, `version_sort
-r`, which is Debian version order). `7.0.0-2027.28-n1x1` sorts above Canonical's
`7.0.0-2027-nvidia-bos`, so GRUB boots ours by default and Canonical's is in "Advanced options".
Canonical's next kernel (`7.0.0-2028-nvidia-bos`) sorts above ours, so after an update to it
GRUB boots theirs until ours is rebuilt on it (`7.0.0-2028.<upload>-n1x1`, which sorts above
it again). Our revisions sort by number (`n1x10` above `n1x9`), and a `.old` image after its
own kernel. `tests/t-grub-order.sh` checks this with GRUB's own sort.

`install.sh` warns, and leaves things as they are, when:

- `GRUB_DEFAULT` is not `0` (for example `saved`, which boots the entry saved last): GRUB may
  then not boot our kernel; `sudo grub-reboot` boots it once, `GRUB_DEFAULT=0` follows the
  version order again.
- after `update-grub`, `grub.cfg`'s first entry is not our kernel: a newer kernel,
  `GRUB_FLAVOUR_ORDER` naming Canonical's flavour (`nvidia-bos`; a flavour named there goes first
  whatever its version) or `GRUB_TOP_LEVEL`. rtx24's `GRUB_FLAVOUR_ORDER=nvidia` (from
  `dgx-desktop-kernel-configuration`) matches kernels ending in `-nvidia` only, so it changes
  nothing here.
- a 7.3 n1x kernel (`7.3.6-n1x10` and before) is still installed: it sorts above every 7.0
  kernel, so GRUB would boot it, and it has no NVIDIA driver any more. Purge it:
  `sudo apt purge linux-image-7.3.6-n1x10 linux-headers-7.3.6-n1x10`.

## What --remove does

It purges every n1x kernel package (`linux-image/headers-*-n1x*`, a 7.3 one left behind
included) and `nvidia-dkms-620-open` if `install.sh` installed it, in one apt transaction that
it simulates first: it stops if apt would remove anything else or install anything, so
Canonical's kernel, its prebuilt NVIDIA modules (which also provide `nvidia-dkms-620-open` to
`nvidia-driver-620-open`) and its metapackages stay. Then it deletes `/etc/dkms/nvidia.conf`
and the nvidia-persistenced override if `install.sh` wrote them, refreshes every initramfs, runs
`update-grub` (GRUB then boots Canonical's newest kernel) and deletes
`/var/lib/n1x-kernel-ubuntu`. After the purge it takes off what is left of DKMS's NVIDIA builds
for our kernels (`dkms unbuild`), which the kernel's removal doesn't always do (see Updates);
`nvidia-dkms-620-open`'s own removal takes every build. DKMS unbuilds from its own tree, so
that works with the kernel gone, and a purge that fails (another apt holding the dpkg lock, a
package script failing) leaves our kernel with its NVIDIA driver. Then `--remove` stops, and
says to run it again. apt may have removed `nvidia-dkms-620-open` before it failed. If an image
of ours is then still in `/boot` without a DKMS build, `--remove` says so: until a re-run
succeeds, boot Canonical's kernel from GRUB's Advanced options. It warns if it removed the
running kernel: reboot then. It also refuses a 7.3 install, as `install.sh` does.

## Updates

- **Canonical's kernels**: unaffected. A new one installs as usual with its prebuilt NVIDIA
  modules, sorts above ours and becomes GRUB's default; DKMS doesn't build for it.
  `apt full-upgrade` never removes ours (they were installed from files, so no metapackage
  depends on them, and `apt autoremove` keeps them).
- **NVIDIA**: Ubuntu updates `nvidia-dkms-620-open` together with the user space, and DKMS
  rebuilds the modules for our kernel. Run `install.sh` again after an NVIDIA update. It keeps
  the nvidia-persistenced override in step, and it refreshes every initramfs, ours included
  (`update-initramfs -u -k all`), which the update itself may not do: a plain `update-initramfs
  -u` (the trigger's) regenerates only the newest kernel's by default, which is Canonical's once
  its next ABI is installed. If our initramfs carries the NVIDIA modules, a stale one would hold
  the old `nvidia.ko`.
- **This kernel**: a `patches/ubuntu` patch or a config change goes with `N1X_REVISION` raised
  in `sources`; a new Canonical upload goes with `CANONICAL_VERSION` and the other pins, and
  `N1X_REVISION` back at 1. Each is a new package name, so it installs next to the previous
  one and, sorting above it, becomes GRUB's default. Purge an old one by its release, image and
  headers in one command: `sudo apt purge linux-image-7.0.0-2027.28-n1x1
  linux-headers-7.0.0-2027.28-n1x1`. Never purge the running kernel (`uname -r`). The image's
  removal drops its initramfs and GRUB entry, but not always DKMS's NVIDIA build for it: DKMS
  3.2.2's `kernel_prerm` looks for it under `uname -m`'s architecture (`aarch64`), which finds
  a build the kernel's own DKMS hook made, but not one `nvidia-dkms`'s postinst made, under
  dpkg's (`arm64`); that one stays in `dkms status` and `/lib/modules/<release>/updates/dkms`.
  After the purge, take it off, with the architecture `dkms status` shows:
  `sudo dkms unbuild nvidia/620.85.02 -k 7.0.0-2027.28-n1x1 -a arm64` (`--remove` does this).
