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
2. Installs our `n1x-nvidia-dkms-620-open` (NVIDIA's open modules with `patches/nvidia/0009`)
   and Ubuntu's `nvidia-dkms-620-open` at exactly the version of the NVIDIA 620 user space that
   is installed (`nvidia-kernel-common-620`'s; every installed 620 package must have that
   version, or it stops and says which don't; another version's `nvidia-firmware-620-*`, which
   an update leaves behind until `apt autoremove`, doesn't count), unless Ubuntu's is installed
   already. Both are DKMS module `nvidia`, ours as `nvidia/620.85.02-n1x1`, Ubuntu's as
   `nvidia/620.85.02`. Nothing is pinned, held or blocked: when Ubuntu updates NVIDIA,
   `apt full-upgrade` updates `nvidia-dkms-620-open` with the rest, as without us.
   Ours builds only for n1x kernels, on arm64, while `nvidia-kernel-common-620` is installed at
   the version it was built for: its `dkms.conf` asks dpkg (and if that fails, or the versions
   differ, it excludes itself, so Ubuntu's stays eligible). If the user space is another version
   already (Ubuntu updated NVIDIA after our package was built), `install.sh` warns that 0009 is
   not applied, installs Ubuntu's alone, and goes on as before; rebuild ours
   ([rebase.md](rebase.md#nvidia-a-new-user-space)).
   Before the apt transaction it writes `/etc/dkms/nvidia.conf`, which DKMS reads after a
   module's own `dkms.conf`. For Ubuntu's module (not ours) `BUILD_EXCLUSIVE_KERNEL` limits it to
   n1x kernels (`X.Y.Z-ABI.UPLOAD-n1xN`), and to none on a kernel whose active DKMS build is ours
   of that same version, while the user space is at that version. Without the first, `nvidia-dkms-620-open` builds for every kernel
   with headers, Canonical's too: there that is a wasted build while the versions match (DKMS
   keeps Canonical's prebuilt `linux-modules-nvidia-620-open-*` module of the same version), and
   once DKMS's version is newer than Canonical's prebuilt modules, DKMS moves Canonical's module
   aside and installs its own under `updates/dkms`, which takes precedence. Without the second,
   a reinstall of `nvidia-dkms-620-open` would build over ours; with it, Ubuntu's still builds
   for a kernel where ours did not. If someone else wrote that file,
   `install.sh` stops. If DKMS already has the NVIDIA driver for a Canonical kernel (from
   before), it says so and leaves it.
3. Has our package's kernel hook (`/usr/share/kernel/postinst.d/dkms-n1x-nvidia`, which runs
   after DKMS's own for every kernel installed, with `install.sh` or without) build ours for our
   kernel: if ours builds, it takes every other `nvidia` build off that kernel and installs ours;
   if ours excludes itself and the kernel has no NVIDIA build, it installs Ubuntu's newest
   instead. If ours fails to build or install, the hook warns, with DKMS's `make.log` and the
   command to run it again, and gives the kernel Ubuntu's newest (or keeps the build it has), so
   the kernel boots with a driver, without 0009, if Ubuntu's builds; if that fails too (or does
   not build there either), it has none, and the hook says so and how to boot Canonical's kernel. It never fails the kernel's or
   our package's installation: a failed postinst would leave apt half-configured until it is
   fixed, and nothing of ours may block Ubuntu's upgrades. Our package's postinst runs
   the hook on `abort-upgrade` too, so a failed upgrade of our package (its new version's
   `preinst` failing, say) restores the old version's build. Then `install.sh` checks that DKMS
   installed the driver it expects for our kernel, as `modinfo` sees it, under `updates/dkms`.
   If the apt transaction or that check fails, it purges the kernel packages it installed in
   this run, so GRUB doesn't boot a kernel without the driver it was installed for (with none,
   or with Ubuntu's where ours failed), takes off what DKMS built for it, and stops. A kernel installed before stays, and `install.sh` says which driver it has
   now (Ubuntu's, DKMS's build from before, or none) and how to go back to Canonical's kernel.
   Headers installed after their image, in a later run of apt, get no NVIDIA build: the headers
   package has no maintainer scripts, so nothing runs the hook. The image's hook says so; run
   `sudo /usr/share/kernel/postinst.d/dkms-n1x-nvidia <release>` then.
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

`scripts/check.sh` says which driver our running kernel has: `OK NVIDIA 620.85.02 with
patches/nvidia/0009` while ours applies, a WARN naming the two versions and docs/rebase.md once
the user space has moved on, and a FAIL if ours matches the user space but DKMS has another
build active for the kernel (run `install.sh` again).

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
included), `n1x-nvidia-dkms-620-open`, and `nvidia-dkms-620-open` if `install.sh` installed it, in one apt transaction that
it simulates first: it stops if apt would remove anything else or install anything, so
Canonical's kernel, its prebuilt NVIDIA modules (which also provide `nvidia-dkms-620-open` to
`nvidia-driver-620-open`) and its metapackages stay. Then it deletes `/etc/dkms/nvidia.conf`
and the nvidia-persistenced override if `install.sh` wrote them, refreshes every initramfs, runs
`update-grub` (GRUB then boots Canonical's newest kernel) and deletes
`/var/lib/n1x-kernel-ubuntu`. After the purge it takes off what is left of DKMS's NVIDIA builds
for our kernels (`dkms unbuild`), which the kernel's removal doesn't do once our package is gone
(see Updates);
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
  builds the new version for our kernel, as ours (for the old version) now excludes itself and
  the fence lets Ubuntu's through: our kernel boots with a driver that matches the user space,
  without 0009. `check.sh` warns until ours is rebuilt on the new version
  ([rebase.md](rebase.md#nvidia-a-new-user-space)) and installed. Run `install.sh` again after an NVIDIA update. It keeps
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
  removal drops its initramfs and GRUB entry, and our package's removal hook
  (`/usr/share/kernel/prerm.d/dkms-n1x-nvidia`, which the image's prerm runs) takes every DKMS
  `nvidia` build for it off, ours and Ubuntu's, under either architecture. DKMS 3.2.2's own
  `kernel_prerm` looks only under `uname -m`'s (`aarch64`), and DKMS builds the packages' under
  dpkg's (`arm64`), so without the hook they would stay in `dkms status` and
  `/lib/modules/<release>/updates/dkms`.
- **Our NVIDIA package alone**: `sudo apt purge n1x-nvidia-dkms-620-open` takes its builds off
  every kernel and hands each n1x kernel that is left without one to Ubuntu's
  `nvidia-dkms-620-open` at the user space's version (DKMS builds it there), so our kernel keeps
  a driver, without 0009. A kernel it can't hand back (no headers, Ubuntu's package not
  installed at that version, or its build fails) is left without one: the removal warns, as the
  hook does, and says what to install.
