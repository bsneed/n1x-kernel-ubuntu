# Rebasing on a new Canonical kernel

What to do each time Canonical publishes a new `linux-nvidia-bos` in
[ppa:canonical-nvidia/rtx-spark](https://launchpad.net/~canonical-nvidia/+archive/ubuntu/rtx-spark):
boot theirs to see what it fixes, then rebuild ours on their source with only the patches it
still needs. The examples move from 7.0.0-2027.28 to a made-up 7.0.0-2028.29; put in the real
version. When Ubuntu updates NVIDIA instead, see [NVIDIA: a new user space](#nvidia-a-new-user-space).

Nothing here is automated, and the procedure has not been run yet: 7.0.0-2027.28 is the first
Canonical base.

## 1. Notice the new kernel

`sudo apt full-upgrade` brings it as `linux-image-<ABI>-nvidia-bos` (with its modules, headers
and prebuilt `linux-modules-nvidia-620-open-<ABI>-nvidia-bos`). Compare what is installed with
the base in `sources`:

```sh
dpkg-query -W -f '${Package} ${Version}\n' 'linux-image-*-nvidia-bos'
grep '^CANONICAL_VERSION=' sources
```

A new ABI (`7.0.0-2028-nvidia-bos`) sorts above ours in GRUB, so the next boot is Canonical's
([README](../README.md#grub-which-kernel-boots)). A new upload under the same ABI (7.0.0-2027.29)
keeps the release `7.0.0-2027-nvidia-bos`, which sorts below ours: GRUB keeps booting ours, and
you boot theirs from the menu or with `grub-reboot`.

## 2. Boot Canonical's kernel and see what it fixes

Run it for a few days if you can: the I2C fault shows on some boots only. What to look at:

- **What changed**: Canonical's changelog, `debian.nvidia-bos/changelog` in their tree (step 4
  unpacks it into `build/linux-nvidia-bos-<version>/`). Look for i2c-hid, i2c-mt65xx,
  power_wrap or s2idle, gpiolib-acpi and r8152.
- **Keyboard and touchpad (0002, 0003)**: do they come up on every boot, and does the log show
  I2C timeouts?

  ```sh
  journalctl -k -b | grep -E 'i2c_hid|i2c-mt65xx|failed to fetch HID descriptor'
  ```

- **Suspend (0004)**: `cat /sys/power/mem_sleep`; whether `power_wrap` or ACPI now registers
  suspend-to-idle ops; and, with `gpiolib_acpi.ignore_wake=NVDA9221:00@20` off the command line
  for this check only, whether suspend, "deep" and suspend-to-idle, still ends 4–5 s in
  (`echo 1 | sudo tee /sys/power/pm_debug_messages`, then
  `journalctl -k -b | grep 'Triggering wakeup'`). How to take it off and put it back is in
  [ec-s2idle-test.md](ec-s2idle-test.md#the-staged-check-on-the-laptop); put it back after. The
  parameter can go for good only once no kernel that is booted needs it (TODO.md).
- **RTL8157/RTL8159 (0010–0018)**: does Canonical's r8152 know them?

  ```sh
  modinfo r8152 | grep -i -e 8157 -e 815a
  modinfo -F firmware r8152 | grep -e 8157 -e 8159
  ```

- **NVIDIA**: which branch its prebuilt modules are (`dpkg-query -W
  'linux-modules-nvidia-*-<ABI>-nvidia-bos'`). A new branch means `NVIDIA_BRANCH` in `sources`
  changes too, and `/etc/dkms/nvidia.conf` and `scripts/lib-nvidia.sh` need reading against it.
- **Anything else** you were waiting for (USB4 docks, DRIPS): these decide whether a later PR is
  still needed.

## 3. Pin the new source in `sources`

On any machine, in an empty directory outside the checkout, download the source package and the
headers package from the PPA's pool. The orig tarball is named after the upstream version
(`7.0.0`) and changes only when Canonical moves to a new upstream release; take every name from
the `.dsc`.

```sh
V=7.0.0-2028.29                # Canonical's version
ABI=${V%.*}                    # 7.0.0-2028
POOL=https://ppa.launchpadcontent.net/canonical-nvidia/rtx-spark/ubuntu/pool/main/l/linux-nvidia-bos
mkdir /tmp/n1x-rebase-$V && cd /tmp/n1x-rebase-$V
curl -fLO "$POOL/linux-nvidia-bos_$V.dsc"
sed -n '/^Checksums-Sha256:/,/^[^ ]/p' linux-nvidia-bos_$V.dsc
curl -fLO "$POOL/linux-nvidia-bos_${V%%-*}.orig.tar.gz"
curl -fLO "$POOL/linux-nvidia-bos_$V.diff.gz"
curl -fLO "$POOL/linux-headers-$ABI-nvidia-bos_${V}_arm64.deb"
sha256sum *
dpkg-deb --fsys-tarfile "linux-headers-$ABI-nvidia-bos_${V}_arm64.deb" |
	tar -xO "./usr/src/linux-headers-$ABI-nvidia-bos/.config" | sha256sum
```

Check that:

- the `.dsc`'s `Checksums-Sha256` lists exactly the orig tarball and the `.diff.gz`, with the sums
  `sha256sum` printed. `build.sh` accepts only that pair (`dsc_check`; format 1.0, as Canonical's
  kernels are). Another file there (a `.debian.tar.xz`) means `build.sh` needs changing first.
- the headers package has the SHA-256 apt has for it (`apt-cache show
  linux-headers-$ABI-nvidia-bos=$V | grep SHA256`, from the PPA's signed index), and its `.config`
  the same SHA-256 as the laptop's `/boot/config-$ABI-nvidia-bos`.

Then edit `sources`:

| Key | New value |
|---|---|
| `CANONICAL_VERSION` | `7.0.0-2028.29` |
| `CANONICAL_DSC`, `CANONICAL_DSC_SHA256` | `linux-nvidia-bos_7.0.0-2028.29.dsc` and its SHA-256 |
| `CANONICAL_ORIG`, `CANONICAL_ORIG_SHA256` | the orig tarball the `.dsc` names, and its SHA-256 |
| `CANONICAL_DIFF`, `CANONICAL_DIFF_SHA256` | `linux-nvidia-bos_7.0.0-2028.29.diff.gz` and its SHA-256 |
| `BASE_CONFIG_URL`, `BASE_CONFIG_SHA256` | `$POOL/linux-headers-7.0.0-2028-nvidia-bos_7.0.0-2028.29_arm64.deb` and its SHA-256 |
| `BASE_CONFIG_PATH` | `usr/src/linux-headers-7.0.0-2028-nvidia-bos/.config` |
| `BASE_CONFIG_FILE_SHA256` | the SHA-256 of that `.config` |
| `N1X_REVISION` | `1`, with a line in the comment above it: the new base, which patches it carries and which it dropped |
| `NVIDIA_N1X_REVISION` | raised by one: the NVIDIA package is rebuilt from the new commit, which it records, so it is other files under the same version (TODO.md) |

The comments in `sources`, `config/n1x.config`'s header and `tests/t-lib.sh` name 7.0.0-2027.28
too; `t-lib.sh` checks the pinned release and file names, so update its expectations with them.

## 4. See which patches still apply

The checkout now has changes, so:

```sh
bash scripts/build.sh --prepare-only --allow-dirty
```

downloads and checks the pins, unpacks Canonical's tree into `build/linux-nvidia-bos-<version>/`,
applies `patches/ubuntu/` in name order and configures, then stops. It stops at the first patch
that fails, naming it: `NNNN-....patch does not apply (already applied upstream, or no longer
fits)`.

Don't tell which on that tree. `apply_patch` (`--forward`) skips a file whose changes are already
there but still patches the patch's other files, so in `build/` a patch that Canonical carries
only in part reverses cleanly, and looks carried in full. Unpack a fresh tree instead, apply only
the patches before it, and try it there in reverse and forward, as dry runs:

```sh
P=patches/ubuntu/NNNN-....patch
T=/tmp/n1x-carried-$V
rm -rf "$T"
dpkg-source --no-copy -x build/dl/linux-nvidia-bos_$V.dsc "$T"
(cd "$T" && bash debian.nvidia-bos/reconstruct)
for p in patches/ubuntu/*.patch; do
	[ "$p" = "$P" ] && break
	patch -d "$T" -p1 --forward --batch --fuzz=0 --quiet < "$p"
done
patch -d "$T" -p1 -R --forward --batch --dry-run --fuzz=0 < "$P"; echo "reverse: $?"
patch -d "$T" -p1 --forward --batch --dry-run --fuzz=0 < "$P"; echo "forward: $?"
```

`--forward` keeps `patch` from asking, or from turning a reverse run into a forward one. Each run
names every file it checks and says which it would skip (`Reversed (or previously applied) patch
detected`, `Unreversed patch detected`) and which hunks fail.

0010–0018 are one series, in which each later patch rewrites lines of the earlier ones: when P is
one of them, its reverse run alone can't tell, and
[rebase-r8152.md](rebase-r8152.md) says how to judge the series instead.

- **Reverse 0: Canonical carries it.** Only when the whole patch reverses cleanly, every file and
  every hunk. Delete the patch, its tests and its fixtures, add a line to
  [patches/ubuntu/README.md](../patches/ubuntu/README.md) under the table saying when and why it
  went, and say so in the `N1X_REVISION` note. For 0010–0018, `tests/t-r8152.sh` expects exactly
  that series, so drop the patches Canonical has from `r8152_series` (or the whole test, with its
  `r8152.c` fixture, when all of them went).
- **Reverse 1, but some files or hunks reverse cleanly: Canonical carries part of it.** For
  0010–0018, only when [rebase-r8152.md](rebase-r8152.md)'s loop printed no `carried:` and the
  changelog names none of the series. Don't delete it. Rebase it to the hunks that remain: take out what reversed cleanly,
  keep the rest, and check the result on a fresh tree again (forward 0). Say in its header and
  its doc what Canonical took and in which version, and drop the tests and fixtures of what went.
- **Reverse 1 and nothing reverses: it no longer fits.** Refresh it against the new tree, keeping
  its header, and say what changed in the header and in its doc. Its files in `build/` may hold
  the hunks that did apply; refresh it against the fresh tree.

Run `--prepare-only` again (it unpacks afresh every time) until every patch applies and
`config-check.sh` passes; a line of `config/n1x.config` that Canonical changed shows there.

## 5. Refresh the test fixtures

The patch tests apply each patch to copies of the files it touches, from
`tests/fixtures/linux-nvidia-bos-<version>/`, and pin each file's SHA-256, so they test the file
`build.sh` will patch. For the new base, make `tests/fixtures/linux-nvidia-bos-7.0.0-2028.29/`
from a fresh, unpatched tree, unpacked as `build.sh` does (`dpkg-source -x`, then the reconstruct
script `debian/debian.env` names), with the same files as the old one for the patches that
remain:

```sh
dpkg-source -x build/dl/linux-nvidia-bos_$V.dsc /tmp/linux-nvidia-bos-$V
(cd /tmp/linux-nvidia-bos-$V && bash debian.nvidia-bos/reconstruct)
```


| Fixture | Used by |
|---|---|
| `drivers/hid/i2c-hid/i2c-hid-core.c` | 0002: `tests/t-patch.sh`, `tests/t-i2c-hid-retry.sh` |
| `drivers/i2c/busses/i2c-mt65xx.c` | 0003: `tests/t-patch.sh`, `tests/t-i2c-mt65xx.sh` |
| `kernel/irq/pm.c`, `drivers/acpi/device_pm.c`, `drivers/gpio/gpiolib-acpi-core.c`, `drivers/soc/mediatek/power_wrap/{Makefile,inc/power_wrap.h,power_wrap.c}` | 0004: `tests/t-ec-s2idle.sh`, `tests/ec-s2idle/harness.c` |
| `drivers/net/usb/r8152.c` | 0010–0018: `tests/t-r8152.sh` |

Then move every test to the new directory and its SHA-256s (`grep -rn
linux-nvidia-bos-7.0.0-2027.28 tests/`), delete the old directory, and look at what each test
expects of the stock code: a test that records Canonical's code before a patch (0002's untouched
functions, 0003's compatibles, r8152's result after the series) fails when Canonical changed that
code, and that is a change to read, not just a number to update. `tests/t-build.sh` also checks
the real `.dsc` when `build/dl` has it.

```sh
bash tests/run.sh
shellcheck scripts/*.sh tests/*.sh nvidia-dkms/postinst nvidia-dkms/prerm nvidia-dkms/postrm nvidia-dkms/kernel-postinst nvidia-dkms/kernel-prerm
```

Commit, so that the build runs from a clean checkout.

## 6. Build, install, check

```sh
bash scripts/build.sh            # or bash scripts/container-build.sh
```

Copy `out/` to the laptop if it was built elsewhere, then:

```sh
sudo bash scripts/install.sh
sudo reboot
bash scripts/check.sh
```

`install.sh` installs `7.0.0-2028.29-n1x1` next to every installed kernel, Canonical's and the
previous n1x one included, and DKMS builds the NVIDIA driver for it. It sorts above Canonical's
`7.0.0-2028-nvidia-bos` and above our previous release, so GRUB boots it. Then go through step 2's
list again on ours.

## 7. Purge the previous release

When the new one is good, purge our previous release, never the running kernel (`uname -r`).
Our NVIDIA package's removal hook takes DKMS's NVIDIA builds for it off
([install.md](install.md#updates)):

```sh
sudo apt purge linux-image-7.0.0-2027.28-n1x1 linux-headers-7.0.0-2027.28-n1x1
```

Canonical's own older kernels go as apt removes them (`apt autoremove`), as usual.

## NVIDIA: a new user space

When Ubuntu updates NVIDIA 620 (`nvidia-kernel-common-620` and the rest, 620.85.03 say),
`apt full-upgrade` takes it as usual and DKMS builds Ubuntu's `nvidia-dkms-620-open` 620.85.03
for our kernel, so it boots with a matching driver, but without `patches/nvidia/0009`:
`check.sh` warns `patches/nvidia/0009 is not applied: the NVIDIA user space is 620.85.03 and
n1x-nvidia-dkms-620-open is for 620.85.02` (or, where `install.sh` never installed ours, `...
is not installed, and this checkout builds it for 620.85.02, not for the NVIDIA user space
620.85.03`). To get 0009 back, rebuild our package on that version:

1. Download NVIDIA's tarball and its published SHA-256, in an empty directory outside the
   checkout (in the checkout it would be an untracked file: the package would record a `-dirty`
   commit, and `build.sh` refuses such a checkout):

   ```sh
   R=$(pwd)  # the checkout
   NV=620.85.03
   URL=https://download.nvidia.com/XFree86/NVIDIA-kernel-module-source/NVIDIA-kernel-module-source-$NV.tar.xz
   mkdir ~/n1x-nvidia-$NV && cd ~/n1x-nvidia-$NV
   curl -fLO "$URL" && curl -fLO "$URL.sha256sum"
   sha256sum NVIDIA-kernel-module-source-$NV.tar.xz; cat NVIDIA-kernel-module-source-$NV.tar.xz.sha256sum
   tar -xf NVIDIA-kernel-module-source-$NV.tar.xz
   ```

2. Pin it in `$R/sources`: `NVIDIA_VERSION` (`$NV`, the user space's upstream version),
   `NVIDIA_URL`, `NVIDIA_SHA256` (the sum both printed), and `NVIDIA_N1X_REVISION` back at `1`,
   with a line in the comment above it.
3. Check the patches on it. In the checkout (`$R`):
   - 0009: `patch -d ~/n1x-nvidia-$NV/NVIDIA-kernel-module-source-$NV -p1 --dry-run --fuzz=0
     <$R/patches/nvidia/0009-report-usb-c-connectors-as-displayport.patch`. If it applies, add
     `Checked against 620.85.03: unchanged.` to its bracketed note; if not, rebase it there,
     keeping its author, and say what changed in the note. If NVIDIA reports USB-C connectors as
     DisplayPort itself, drop 0009 and the package. Update the table in
     [patches/nvidia/README.md](../patches/nvidia/README.md) for `later/`.
   - Ubuntu's DKMS build of that version: its `dkms.conf` and `patches/`, which the update
     installed in `/usr/src/nvidia-$NV/` (from `debian/dkms_nvidia_open.conf` and
     `debian/open-kernel/patches/` of Ubuntu's `nvidia-graphics-drivers-620` source package).
     Compare its patches with `nvidia-dkms/patches/` (theirs have no `kernel-open/` in their
     paths), and carry over each one whose `PATCH_MATCH` takes our kernels (or that has none):
     put it in `nvidia-dkms/patches/` as `ubuntu-<its name without buildfix_kernel_, _ as ->`,
     with `kernel-open/` in its paths, and give it a `PATCH[n]`/`PATCH_MATCH[n]` pair in
     `nvidia-dkms/dkms.conf`, with Ubuntu's `PATCH_MATCH`. DKMS applies only what `PATCH[]`
     lists, and so does step 4's test build, for its kernel. Copy its `dkms.conf`
     to `$R/tests/fixtures/nvidia-dkms-620-open-$NV.dkms.conf`, delete the old one, and point
     `tests/t-nvidia-pkg.sh` at it: it checks that `nvidia-dkms/dkms.conf` builds as Ubuntu's,
     with the same patches for our kernels, so one not carried over fails it.
4. `cd "$R"`, `bash tests/run.sh`, then commit, so the package records a clean commit. A full
   `scripts/build.sh` rebuilds the kernel too, and a kernel built from another commit is other
   files under the same version, which `install.sh` refuses (raise `N1X_REVISION` then, for a
   new kernel release). To keep the installed kernel, build the NVIDIA package alone, against its
   headers, next to its packages from the last build (`out/` of that commit):

   ```sh
   SOURCE_DATE_EPOCH=$(git log -1 --format=%ct) bash scripts/nvidia-dkms.sh \
   	--tarball ~/n1x-nvidia-$NV/NVIDIA-kernel-module-source-$NV.tar.xz --out out \
   	--test-kernel /usr/src/linux-headers-7.0.0-2027.28-n1x1
   (cd out && sha256sum ./*.deb >SHA256SUMS)
   ```

5. `sudo bash scripts/install.sh`, `sudo reboot`, then `bash scripts/check.sh` in the checkout:
   it shows `OK NVIDIA 620.85.03 with patches/nvidia/0009 (DKMS nvidia/620.85.03-n1x1)`. Delete
   `~/n1x-nvidia-620.85.03` (the new shell has no `$NV`).
