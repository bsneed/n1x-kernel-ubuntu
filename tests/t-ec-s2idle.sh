# SPDX-License-Identifier: GPL-2.0-only
# Tests of patches/ubuntu/0004's suspend-to-idle wakeup filter by running it:
# tests/ec-s2idle/harness.c, built with the host's C compiler against the functions 0004 patches
# into the fixtures (Canonical's linux-nvidia-bos 7.0.0-2027.28 kernel/irq/pm.c,
# drivers/acpi/device_pm.c and gpiolib-acpi-core.c) and its new power_wrap_s2idle.c, so it tests
# whatever the patch says now. Each file's part of the patch is applied on its own; the power_wrap
# files it changes are fixtures too, the headers are too big to keep (build.sh applies the whole
# patch to the whole tree).
# Skipped only when there is no C compiler.
# Sourced by tests/run.sh, which defines eq, fails, skip and $T.
# shellcheck shell=bash

ECP=patches/ubuntu/0004-pm-s2idle-resume-n1x-laptops-for-ec-wakeups-not-every-ec-event.patch
ECS=$T/ec-s2idle
mkdir -p "$ECS/tree"
ECF=tests/fixtures/linux-nvidia-bos-7.0.0-2027.28
cp -R "$ECF/." "$ECS/tree/"

# patch_part FILE: the part of $ECP that patches FILE
patch_part() {
	awk -v f="$1" '/^diff --git / { on = ($3 == "a/" f) } /^-- $/ { on = 0 } on' "$ECP"
}
for f in kernel/irq/pm.c drivers/acpi/device_pm.c drivers/gpio/gpiolib-acpi-core.c \
	drivers/soc/mediatek/power_wrap/Makefile drivers/soc/mediatek/power_wrap/inc/power_wrap.h \
	drivers/soc/mediatek/power_wrap/power_wrap.c drivers/soc/mediatek/power_wrap/power_wrap_s2idle.c; do
	patch_part "$f" >"$ECS/part.patch"
	eq "s2idle harness: 0004 patches $f" 1 "$([[ -s $ECS/part.patch ]] && echo 1)"
	eq "s2idle harness: 0004's part applies to $f" 0 "$(apply_patch "$ECS/tree" "$ECS/part.patch" >/dev/null 2>&1; echo $?)"
done

# --- what the harness can't see: the header, the files, the declarations and the wiring --------
# Unmodified copies from Canonical's linux-nvidia-bos 7.0.0-2027.28 source (pm.c and device_pm.c
# are byte for byte kernel.org 7.3's too).
eq "0004 fixtures: Canonical's pm.c, device_pm.c, gpiolib-acpi-core.c" \
	"e6080439cec4e1c64e04b1d334a31dcad4a5531a880878d9905f8d6e4fd9118b 3d98db26ad1d11a19a2c25853dc20b2b108eaf6a963cc45a4edec80dd9370da9 5adf64796b81adf8ff879727a488008427fb0b93c9560d84fce2aedabb83a25d" \
	"$(sha256_of "$ECF/kernel/irq/pm.c") $(sha256_of "$ECF/drivers/acpi/device_pm.c") $(sha256_of "$ECF/drivers/gpio/gpiolib-acpi-core.c")"
eq "0004 fixtures: Canonical's power_wrap Makefile, power_wrap.h, power_wrap.c" \
	"06227f7c00fa495731187f2257d536541b0d3d8308fc1adb5ae15190ee2e804e 8c4c46dfb98362c33ca2254632c8ce052381ba9b73fd3e607ba883a3a020c0a9 3633edfec72cec43b276d793c628a245b35830632416fefe8c53626d37fbfb32" \
	"$(sha256_of "$ECF/drivers/soc/mediatek/power_wrap/Makefile") $(sha256_of "$ECF/drivers/soc/mediatek/power_wrap/inc/power_wrap.h") $(sha256_of "$ECF/drivers/soc/mediatek/power_wrap/power_wrap.c")"
eq "0004: not upstream" 1 "$(grep -c '^n1x-kernel-ubuntu: not upstream\.' "$ECP")"
eq "0004: why we carry it" 1 "$(grep -c '^Why we carry it: ' "$ECP")"
eq "0004: the evidence" 2 "$(grep -c -e 'PM: Triggering wakeup from IRQ 72' -e 'QEVT(0xFB) -> Notify(\\_TZ.THZ0, 0x81)' "$ECP")"
eq "0004: the header names the second wake event" 1 "$(grep -c '^0x5F, whose _EVT is Notify(\\_SB.PCI6.RP0.NVM, 1), a device check on$' "$ECP")"
eq "0004: signed off" 1 "$(grep -c '^Signed-off-by: Brandon Sneed <brandon@redf.net>$' "$ECP")"
eq "0004: the files it touches" "drivers/acpi/device_pm.c drivers/acpi/internal.h drivers/gpio/gpiolib-acpi-core.c drivers/soc/mediatek/power_wrap/Makefile drivers/soc/mediatek/power_wrap/inc/power_wrap.h drivers/soc/mediatek/power_wrap/power_wrap.c drivers/soc/mediatek/power_wrap/power_wrap_s2idle.c include/linux/acpi.h include/linux/interrupt.h kernel/irq/pm.c" \
	"$(sed -n 's|^+++ b/||p' "$ECP" | paste -sd' ' -)"
# The approved design keeps platform policy in power_wrap: gpiolib, the IRQ core and ACPI stay
# generic (the caller names the event), and power_wrap names the EC's line once.
for f in kernel/irq/pm.c drivers/acpi/device_pm.c drivers/acpi/internal.h drivers/gpio/gpiolib-acpi-core.c \
	include/linux/acpi.h include/linux/interrupt.h; do
	eq "0004: no device or pin named in $f" 0 \
		"$(patch_part "$f" | grep '^+[^+]' | grep -c -i -e NVDA -e 'pin 20' -e 0x14 -e 0x5F -e '\<20\>')"
done
eq "0004: power_wrap names the EC's line, NVDA9221:00 pin 20, once" \
	$'+#define PWRAP_EC_GPIO_CONTROLLER\t"NVDA9221:00"|+#define PWRAP_EC_GPIO_PIN\t\t20' \
	"$(patch_part drivers/soc/mediatek/power_wrap/power_wrap_s2idle.c | grep -e NVDA9221 -e '[^0-9x]20$' | paste -sd'|' -)"
eq "0004: ... and uses it by those names only" 0 \
	"$(patch_part drivers/soc/mediatek/power_wrap/power_wrap_s2idle.c | grep '^+[^+#]' | grep -c -e NVDA9221 -e '[^0-9x]20\>')"
eq "0004: exports nothing" 0 "$(grep -c '^+EXPORT_SYMBOL' "$ECP")"
# Canonical's power_wrap has no pwrap_is_n1x_laptop() (Omarchy's): pwrap_s2idle_init() checks for
# NVDA0200 itself (the harness runs that gate), after the LPS0 notifications are set up.
eq "0004: power_wrap probe registers the ops" \
	$'+\tpwrap_s2idle_init(priv);' "$(patch_part drivers/soc/mediatek/power_wrap/power_wrap.c | grep '^+[^+]')"
eq "0004: ... after the LPS0 init, last before probe returns" \
	$'\tret = pwrap_lps0_init(priv);|\tif (ret)|\t\tdev_warn(dev, "failed to initialize sleep notifications: %d\\n", ret);||\tpwrap_s2idle_init(priv);||\treturn 0;|}' \
	"$(sed -n '/^\tret = pwrap_lps0_init(priv);$/,/^}$/p' "$ECS/tree/drivers/soc/mediatek/power_wrap/power_wrap.c" | paste -sd'|' -)"
eq "0004: power_wrap_s2idle.c tells the laptops by NVDA0200, as Omarchy's power_wrap does" 1 \
	"$(patch_part drivers/soc/mediatek/power_wrap/power_wrap_s2idle.c | grep -c '^+[[:space:]]*!acpi_dev_present("NVDA0200", NULL, -1))$')"
# shellcheck disable=SC2016 # a literal $(CONFIG_SUSPEND) in the Makefile
eq "0004: power_wrap_s2idle.o built with CONFIG_SUSPEND" '+power_wrap_drv-$(CONFIG_SUSPEND) += power_wrap_s2idle.o' \
	"$(patch_part drivers/soc/mediatek/power_wrap/Makefile | grep '^+[^+]')"
eq "0004: power_wrap.h declares pwrap_s2idle_init, with a stub" 2 \
	"$(patch_part drivers/soc/mediatek/power_wrap/inc/power_wrap.h | grep -c '^+.*void pwrap_s2idle_init(struct pwrap_driver_data \*priv')"
eq "0004: interrupt.h declares clear_wake_irq_pending" 1 \
	"$(patch_part include/linux/interrupt.h | grep -c '^+extern bool clear_wake_irq_pending(unsigned int irq);$')"
eq "0004: acpi.h declares its ACPI and gpiolib functions, with stubs" "2 2 2 2" \
	"$(for f in acpi_s2idle_set_wakeup acpi_gpio_s2idle_has_event acpi_gpio_s2idle_dispatch acpi_gpio_s2idle_rearm; do
		patch_part include/linux/acpi.h | grep -c "^+.* $f(void\|^+.* $f(bool\|^+.* $f(const char \*controller,"; done | paste -sd' ' -)"
eq "0004: acpi.h: the gpiolib functions need ACPI, GPIOLIB and PM_SLEEP" 1 \
	"$(patch_part include/linux/acpi.h | grep -c '^+#if defined(CONFIG_ACPI) && defined(CONFIG_GPIOLIB) && defined(CONFIG_PM_SLEEP)$')"
eq "0004: internal.h: acpi_s2idle_wakeup() outside sleep.c with CONFIG_SUSPEND" \
	$'+#ifdef CONFIG_SUSPEND|+bool acpi_s2idle_wakeup(void);|+#else|+#endif' \
	"$(patch_part drivers/acpi/internal.h | grep '^+[^+]' | paste -sd'|' -)"
eq "0004: device_pm.c: the flag only without sleep.c" 1 \
	"$(patch_part drivers/acpi/device_pm.c | grep -c '^+#if defined(CONFIG_SUSPEND) && !defined(CONFIG_ACPI_SYSTEM_POWER_STATES_SUPPORT)$')"

# extract FILE LIST: the blocks of FILE (in the patched tree) whose first line starts with a line
# of LIST, in the file's order. A line ending in ";" or a #define is a block of its own; anything
# else runs to the first line starting with "}". Fails, naming it, if a line of LIST doesn't start
# exactly one block.
extract() {
	awk 'NR == FNR { want[++n] = $0; next }
		!open { for (i = 1; i <= n; i++) if (index($0, want[i]) == 1) { seen[i]++; open = $0 !~ /;$/ && $0 !~ /^#define /; print; next } }
		open { print; if (/^}/) { open = 0; print "" } }
		END { for (i = 1; i <= n; i++) if (seen[i] != 1) { print "extract: " seen[i] + 0 " of " want[i] > "/dev/stderr"; bad = 1 }
			exit bad }' - "$ECS/tree/$1"
}
: >"$ECS/extract.err"
ec_extract() { # ec_extract FILE OUT: extract FILE's blocks listed on stdin into OUT
	eq "s2idle harness: $2 extracts" 0 "$(extract "$1" >"$ECS/$2" 2>>"$ECS/extract.err"; echo $?)"
}
ec_extract kernel/irq/pm.c pm-funcs.h <<'EOF'
void irq_pm_handle_wakeup(
static void resume_irq(
void rearm_wake_irq(
bool clear_wake_irq_pending(
EOF
ec_extract drivers/acpi/device_pm.c acpi-funcs.h <<'EOF'
static bool acpi_s2idle_wakeup_enabled;
void acpi_s2idle_set_wakeup(
bool acpi_s2idle_wakeup(
void acpi_pm_wakeup_event(
EOF
ec_extract drivers/gpio/gpiolib-acpi-core.c gpio-funcs.h <<'EOF'
struct acpi_gpio_event {
static LIST_HEAD(acpi_gpio_wake_events);
static DEFINE_MUTEX(acpi_gpio_wake_events_lock);
struct acpi_gpio_chip {
static irqreturn_t acpi_gpio_irq_handler(
static irqreturn_t acpi_gpio_irq_handler_evt(
static void acpi_gpiochip_request_irq(
void acpi_gpiochip_free_interrupts(
static struct acpi_gpio_event *acpi_gpio_find_wake_event(
static bool acpi_gpio_wake_irq_triggered(
bool acpi_gpio_s2idle_has_event(
bool acpi_gpio_s2idle_dispatch(
void acpi_gpio_s2idle_rearm(
EOF
ec_extract drivers/soc/mediatek/power_wrap/power_wrap_s2idle.c pwrap-funcs.h <<'EOF'
#define PWRAP_EC_GPIO_CONTROLLER
#define PWRAP_EC_GPIO_PIN
static struct device *pwrap_s2idle_dev;
static bool pwrap_s2idle_ec;
static int pwrap_s2idle_begin(
static int pwrap_s2idle_prepare(
static bool pwrap_s2idle_wake(
static void pwrap_s2idle_restore(
static void pwrap_s2idle_end(
static const struct platform_s2idle_ops pwrap_s2idle_ops = {
void pwrap_s2idle_init(
EOF
eq "s2idle harness: nothing missing or doubled" "" "$(cat "$ECS/extract.err")"

ecs_cc=
for c in "${CC:-}" cc gcc clang; do
	[[ -n $c ]] && command -v "$c" >/dev/null && { ecs_cc=$c; break; }
done
if [[ -z $ecs_cc ]]; then
	skip "s2idle harness" "no C compiler (cc, gcc or clang)"
else
	eq "s2idle harness: builds with $ecs_cc" "" "$("$ecs_cc" -std=gnu11 -Wall -Wno-unused-function \
		-Werror=implicit-function-declaration -Werror=incompatible-pointer-types -Werror=int-conversion \
		-I tests/ec-s2idle -I "$ECS" -o "$ECS/harness" tests/ec-s2idle/harness.c 2>&1)"
	if [[ -x $ECS/harness ]]; then
		eq "s2idle harness: runs to the end" 0 "$("$ECS/harness" >"$ECS/out" 2>&1; echo $?)"
		ecs_n=0
		while IFS=$'\t' read -r tag name want got; do
			case $tag in
			CHECK) eq "s2idle: $name" "$want" "$got"; ecs_n=$((ecs_n + 1)) ;;
			DONE) eq "s2idle harness: every check reported" "$name" "$ecs_n" ;;
			*) eq "s2idle harness: only checks on stdout" "" "$tag $name $want $got" ;;
			esac
		done <"$ECS/out"
		eq "s2idle harness: finished" 1 "$(grep -c '^DONE	' "$ECS/out")"
		unset ecs_n
	fi
fi
unset ECP ECS ECF ecs_cc
unset -f patch_part extract ec_extract
