# SPDX-License-Identifier: GPL-2.0-only
# Tests of patches/ubuntu/0010-0018, the backport of upstream's RTL8159 (10GbE USB) support to
# r8152, on the r8152.c of Canonical's linux-nvidia-bos 7.0.0-2027.28 (7.0.14). Patches
# 0002-0009 don't touch drivers/net/usb, so the fixture is the file as build.sh has it when
# 0010 goes on. Sourced by tests/run.sh, which defines eq, fails and $T.
# shellcheck shell=bash

# The series: patch, upstream commit, author, upstream tag, committer (a netdev maintainer).
# In name order, which is upstream's.
r8152_series='0010-r8152-add-2500baset-eee-status-configuration-support.patch e8e83b67960c20a9e60d4181631509d59f03488b mail@birger-koblitz.de v7.1 kuba@kernel.org
0011-r8152-add-helper-functions-for-pla-usb-ocp-registers.patch d16133f177fea620d6b413990683b6a8b2641be5 hsu.chih.kai@realtek.com v7.1 pabeni@redhat.com
0012-r8152-add-helper-functions-for-phy-ocp-registers.patch 7db154aa58e18bb663cc317f0b62631f8b3d2b87 hsu.chih.kai@realtek.com v7.1 pabeni@redhat.com
0013-r8152-add-helper-functions-for-sram2.patch 86f5dd4e0ff282a0acf1f058e947fd5f4ba58a9d hsu.chih.kai@realtek.com v7.1 kuba@kernel.org
0014-r8152-add-support-for-5gbit-link-speeds-and-eee.patch ebe5fd2ed20af5ae176dd41dd4a85a3cdc738b8a mail@birger-koblitz.de v7.1 pabeni@redhat.com
0015-r8152-add-support-for-the-rtl8157-hardware.patch fd3c7d080df53136c7e7e37f753fb7bd4640ca42 mail@birger-koblitz.de v7.1 pabeni@redhat.com
0016-r8152-add-support-for-10gbit-link-speeds-and-eee.patch 9774acd5fa5d6e78f62694ac5e2dca3ca3c11a8e mail@birger-koblitz.de v7.2 kuba@kernel.org
0017-r8152-add-support-for-the-rtl8159-chip.patch ad2a55b63b41af6431bfdde611ca5cf79e21ff51 mail@birger-koblitz.de v7.2 kuba@kernel.org
0018-r8152-add-firmware-upload-capability-for-rtl8157-rtl8159.patch a51e171e176c21b91272ac44b57ef1a26aaf2222 mail@birger-koblitz.de v7.2 kuba@kernel.org'

eq "r8152: the series is 0010-0018 and nothing else in that range" \
	"$(cut -d' ' -f1 <<<"$r8152_series" | paste -sd' ' -)" \
	"$(cd patches/ubuntu && printf '%s\n' 001[0-9]-*.patch | paste -sd' ' -)"

while read -r n sha mail tag committer; do
	Q=patches/ubuntu/$n
	eq "$n: upstream's format-patch first line" "From $sha Mon Sep 17 00:00:00 2001" "$(sed -n 1p "$Q")"
	eq "$n: upstream's author kept" 1 "$(sed -n '2,3p' "$Q" | grep -c "^From: .* <$mail>\$")"
	eq "$n: upstream's date kept" 1 "$(sed -n 3p "$Q" | grep -c '^Date: [A-Z][a-z][a-z], [0-9]* [A-Z][a-z][a-z] 2026 ')"
	eq "$n: names its upstream commit and tag" 1 \
		"$(grep -A1 "^n1x-kernel-ubuntu: upstream commit $sha\$" "$Q" | grep -c "^($tag-rc1, in $tag)\.")"
	eq "$n: says it is carried unchanged" 1 "$(grep -A1 ' Carried$' "$Q" | grep -c '^unchanged: ')"
	eq "$n: why we carry it" 1 "$(grep -c '^Why we carry it: ' "$Q")"
	eq "$n: drop it when Canonical's kernel carries the commit" 1 \
		"$(grep -c "^Drop it when Canonical's linux-nvidia-bos kernel carries this commit\$" "$Q")"
	eq "$n: upstream's message follows the header" 1 "$(grep -c '^Upstream message:$' "$Q")"
	eq "$n: upstream's trailers kept (author's sign-off, the Link, the committer's sign-off last)" "1 1 1" \
		"$(grep -c "^Signed-off-by: .* <$mail>\$" "$Q") $(grep -c '^Link: https://patch.msgid.link/' "$Q") $(grep '^Signed-off-by: ' "$Q" | tail -1 | grep -c "<$committer>\$")"
	eq "$n: touches only r8152.c" "drivers/net/usb/r8152.c" "$(sed -n 's|^+++ b/||p' "$Q" | sort -u)"
done <<<"$r8152_series"

# Upstream's subject of each, as the patch carries it (format-patch may fold it).
subject() { sed -n '/^Subject: /,/^$/p' "patches/ubuntu/$1" | sed 's/^Subject: \[PATCH\] //; s/^ //' | paste -sd' ' - | sed 's/ $//'; }
eq "r8152: the RTL8159 commits' subjects" \
	"r8152: Add support for 10Gbit Link Speeds and EEE|r8152: Add support for the RTL8159 chip|r8152: Add firmware upload capability for RTL8157/RTL8159" \
	"$(subject 0016-r8152-add-support-for-10gbit-link-speeds-and-eee.patch)|$(subject 0017-r8152-add-support-for-the-rtl8159-chip.patch)|$(subject 0018-r8152-add-firmware-upload-capability-for-rtl8157-rtl8159.patch)"
unset -f subject

K=$T/linux-nvidia-bos
mkdir -p "$K/drivers/net/usb"
F=tests/fixtures/linux-nvidia-bos-7.0.0-2027.28/drivers/net/usb/r8152.c
C=$K/drivers/net/usb/r8152.c
cp "$F" "$C"
eq "r8152 fixture: Canonical 7.0.0-2027.28's r8152.c" eadb18f8cd8a08e0e45edbe09d7fca7e8836eadc188f4ad69c612c42137ca324 "$(sha256_of "$F")"
eq "r8152 fixture: no RTL8157 or RTL8159 yet" "0 0 0 0 0" \
	"$(grep -c 'RTL_VER_16' "$C") $(grep -c 'RTL_VER_17' "$C") $(grep -c 'VENDOR_ID_REALTEK, 0x8157)' "$C") $(grep -c 'VENDOR_ID_REALTEK, 0x815a)' "$C") $(grep -c 'rtl8159-1.fw' "$C")"
fn() { sed -n "/^$1/,/^}\(;\)\?\$/p" "$C"; } # fn START: the function or table starting with START
# What happens when the firmware file is missing (Ubuntu 26.04 and linux-firmware have no
# rtl8159-1.fw): stock code the series must leave as it is.
fw_path() { fn 'static void rtl8152_apply_firmware('; fn 'static int rtl8152_request_firmware('; fn 'static void rtl_hw_phy_work_func_t('; }
fw_path_was=$(fw_path)
eq "r8152 fixture: the firmware path extracts (3 functions)" 3 "$(grep -c '^}' <<<"$fw_path_was")"

r8152_n=0
while read -r n _; do
	eq "$n applies in order with --fuzz=0" 0 "$(apply_patch "$K" "patches/ubuntu/$n" >/dev/null 2>&1; echo $?)"
	r8152_n=$((r8152_n + 1))
done <<<"$r8152_series"
eq "r8152: all nine applied" 9 "$r8152_n"
eq "r8152: the result (upstream 7.2's r8152.c but for 115553b80f77, b7ebbf9f7aea and f93836b23677)" \
	6214020b35485d5e7e662b9c91a0e5133d6b8ba640198fe2631af3108995658c "$(sha256_of "$C")"

eq "r8152: binds the RTL8157 (0bda:8157) and the RTL8159 (0bda:815a)" "1 1" \
	"$(fn 'static const struct usb_device_id rtl8152_table' | grep -c '{ USB_DEVICE(VENDOR_ID_REALTEK, 0x8157) },') $(fn 'static const struct usb_device_id rtl8152_table' | grep -c '{ USB_DEVICE(VENDOR_ID_REALTEK, 0x815a) },')"
eq "r8152: detects them as RTL_VER_16 and RTL_VER_17" "1 1" \
	"$(fn 'static u8 __rtl_get_hw_ver' | grep -A1 'case 0x1030:' | grep -c 'version = RTL_VER_16;') $(fn 'static u8 __rtl_get_hw_ver' | grep -A1 'case 0x2020:' | grep -c 'version = RTL_VER_17;')"
eq "r8152: names the RTL8157 and RTL8159 firmware" \
	"#define FIRMWARE_8157_1		\"rtl_nic/rtl8157-1.fw\"|#define FIRMWARE_8159_1		\"rtl_nic/rtl8159-1.fw\"|MODULE_FIRMWARE(FIRMWARE_8157_1);|MODULE_FIRMWARE(FIRMWARE_8159_1);" \
	"$(grep -e '^#define FIRMWARE_815[79]_1' -e '^MODULE_FIRMWARE(FIRMWARE_815[79]_1);' "$C" | paste -sd'|' -)"
eq "r8152: requests rtl8159-1.fw for RTL_VER_17" 1 \
	"$(fn 'static int rtl_fw_init' | grep -A1 'case RTL_VER_17:' | grep -c 'rtl_fw->fw_name.*= FIRMWARE_8159_1;')"
eq "r8152: reports and advertises 10G" "1 1" \
	"$(grep -c 'cmd->base.speed = SPEED_10000;' "$C") $(grep -c 'linkmode_set_bit(ETHTOOL_LINK_MODE_10000baseT_Full_BIT, eee->supported);' "$C")"
# Upstream binds these in vendor mode through r8152's cfgselector (its usb_device_driver picks the
# vendor configuration for every device rtl8152_table lists), not with cdc_ether/r8153_ecm
# blacklist entries; the series leaves that mechanism as it is.
eq "r8152: the cfgselector still matches on rtl8152_table" 1 \
	"$(fn 'static struct usb_device_driver rtl8152_cfgselector_driver' | grep -c '\.id_table = rtl8152_table,')"

# Without rtl8159-1.fw: request_firmware() (which logs "Direct firmware load for ... failed with
# error -2") fails, r8152 warns "unable to load firmware patch rtl_nic/rtl8159-1.fw (-2)" and keeps
# the error, the PHY work retries only on -ENODEV and otherwise sets the PHY up anyway, applying
# the firmware is a no-op, and 10G stays supported and advertised (upstream: the PHY then links
# at up to 5G).
eq "r8152 no firmware: request, apply and the PHY work are stock" "$fw_path_was" "$(fw_path)"
eq "r8152 no firmware: requests with request_firmware(), which warns" 1 \
	"$(fn 'static int rtl8152_request_firmware(' | grep -c 'rc = request_firmware(&rtl_fw->fw, rtl_fw->fw_name, &tp->intf->dev);')"
eq "r8152 no firmware: r8152 warns and keeps the error" "1 1" \
	"$(fn 'static int rtl8152_request_firmware(' | grep -c '"unable to load firmware patch %s (%ld)\\n",') $(fn 'static int rtl8152_request_firmware(' | grep -c 'rtl_fw->fw = ERR_PTR(rc);')"
eq "r8152 no firmware: the PHY work retries only on -ENODEV, then sets the PHY up" \
	"if (rtl8152_request_firmware(tp) == -ENODEV && tp->rtl_fw.retry) {|tp->rtl_ops.hw_phy_cfg(tp);|rtl8152_set_speed(tp, tp->autoneg, tp->speed, tp->duplex," \
	"$(fn 'static void rtl_hw_phy_work_func_t(' | grep -e 'rtl8152_request_firmware' -e 'hw_phy_cfg(tp)' -e 'rtl8152_set_speed(' | tr -d '\t' | paste -sd'|' -)"
eq "r8152 no firmware: applying it is a no-op" "if (IS_ERR_OR_NULL(rtl_fw->fw))|return;" \
	"$(fn 'static void rtl8152_apply_firmware(' | grep -m1 -A1 'if (' | tr -d '\t' | paste -sd'|' -)"
eq "r8152 no firmware: the RTL8157/RTL8159 PHY setup applies it in both PHY states and goes on" \
	"rtl8152_apply_firmware(tp, true);|rtl8152_apply_firmware(tp, false);|set_bit(PHY_RESET, &tp->flags);" \
	"$(fn 'static void r8157_hw_phy_cfg(' | grep -e 'rtl8152_apply_firmware' -e 'set_bit(PHY_RESET' | tr -d '\t' | paste -sd'|' -)"
eq "r8152 no firmware: RTL_VER_17 gets only a name, no pre/post hooks" "rtl_fw->fw_name= FIRMWARE_8159_1;|break;" \
	"$(fn 'static int rtl_fw_init' | grep -A2 'case RTL_VER_17:' | sed 1d | tr -d '\t' | paste -sd'|' -)"
eq "r8152 no firmware: 10G is set up whatever the firmware" "1 0" \
	"$(fn 'static int rtl_ops_init' | grep -c 'tp->support_10000full	= 1;') $(fn 'static int rtl_ops_init' | grep -c 'rtl_fw')"
unset -f fn fw_path

cp "$C" "$T/r8152-series.c"
while read -r n _; do
	fails "$n again on a tree that has it fails" apply_patch "$K" "patches/ubuntu/$n"
done <<<"$r8152_series"
eq "r8152: applying the series again leaves the file" "" "$(diff "$T/r8152-series.c" "$C")"
mkdir -p "$T/r8152-dir"
cp patches/ubuntu/001[0-8]-*.patch "$T/r8152-dir/"
fails "r8152: the series as a patch dir on a tree that has it fails" apply_patch_dir "$K" "$T/r8152-dir"
eq "r8152: ... and names 0010" "0010-r8152-add-2500baset-eee-status-configuration-support.patch does not apply (already applied upstream, or no longer fits)" \
	"$(apply_patch_dir "$K" "$T/r8152-dir" 2>&1 >/dev/null)"
# Out of order: the RTL8159 commit doesn't go on without the RTL8157 one.
cp "$F" "$C"
# (patch --batch keeps the hunks that fit, so the file is not left as it was; the build stops.)
fails "r8152: 0017 on the fixture without 0010-0016 fails" apply_patch "$K" patches/ubuntu/0017-r8152-add-support-for-the-rtl8159-chip.patch
unset K F C Q r8152_series r8152_n n sha mail tag committer fw_path_was
