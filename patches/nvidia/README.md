# patches/nvidia

NVIDIA open kernel module patches for `n1x-nvidia-dkms-620-open`, our DKMS package of NVIDIA's
own source tarball at the version pinned in [`sources`](../../sources) (`NVIDIA_VERSION`).
`scripts/nvidia-dkms.sh` applies every `*.patch` here, not in `later/`, in name order with
`patch -Np1 --fuzz=0` (`apply_patch_dir` in `scripts/lib.sh`). The package is used only while
the installed NVIDIA user space has the same version; otherwise DKMS builds Ubuntu's
`nvidia-dkms-620-open` and these patches are not applied ([README](../../README.md#nvidia),
[docs/rebase.md](../../docs/rebase.md#nvidia-a-new-user-space)).

| Patch | What | Drop when |
|---|---|---|
| `0009-report-usb-c-connectors-as-displayport.patch` | Omarchy's (Ryan Hughes), not upstream. nvidia-drm has no DRM connector type for USB-C, so every USB-C output (DisplayPort alt mode, a USB4 DP tunnel) is "Unknown": compositors name it Unknown-N, and systemd-logind doesn't count it as an external display, so a closed lid on a dock still suspends. Reports them as DisplayPort, with DP's connector properties. Rebased onto 620.73.04; unchanged on 620.85.02. | NVIDIA reports USB-C connectors as DisplayPort |

## Not applied: `later/`

Kept for the PRs that need them, not applied. A patch moves back here (renumbered if need be)
with the PR that brings it back, checked against the then-current `NVIDIA_VERSION`. As of
620.85.02 (`patch --dry-run --fuzz=0`, each alone on NVIDIA's tarball):

| Patch | What | Status on 620.85.02 | Where it goes |
|---|---|---|---|
| `0003-set-oled-edp-brightness-over-aux.patch` | Omarchy's (Spencer Bull). Sets an eDP 1.5 OLED panel's brightness as a target luminance over AUX, for panels without a PWM input (Dell XPS 16). | Applies. | The OLED eDP brightness fix, once a P16 (or other N1x OLED) is shown to need it. |
| `0004-drive-both-displays-of-a-dock-on-one-n1x-usb4-port.patch` | Omarchy's (Ryan Hughes). Both displays of a dock on one N1x USB4 port. | Applies. | USB4 PR ([TODO.md](../../TODO.md#next-prs)): needs the USB4 host-router driver this kernel lacks. |
| `0005-retrain-the-link-after-the-sink-was-unplugged.patch` | Omarchy's (Ryan Hughes). Retrain a DP link after its sink was unplugged. | Applies. | USB4 PR. |
| `0006-set-a-mode-afresh-on-a-sink-that-comes-back-through-a-usb4-tunnel.patch` | Omarchy's (Ryan Hughes). A full modeset for a sink that comes back through a USB4 tunnel. | Applies. | USB4 PR. |
| `0007-train-a-tunnelled-link-again-when-the-sink-cannot-decode-it.patch` | Omarchy's (Ryan Hughes). Retrain a tunnelled link whose symbol error counters saturate. | Not in 620.85.02. Applies on top of 0005 (and in order with 0004–0006). | USB4 PR. |
| `0008-free-the-semaphore-surface-callback-when-the-waiter-is-already-signalled.patch` | JD Daniels. A kmalloc-64 leak per composited frame in nvidia-modeset. | In 620.85.02: `nvKmsKapiRegisterSemaphoreSurfaceCallback()` frees the record on `NVOS_STATUS_ERROR_ALREADY_SIGNALLED` (the patch then doesn't apply). | Nowhere: delete it with the USB4 PR. |
| `0010-let-the-n1x-gpu-go-through-system-suspend-again.patch` | Ours. 620.73.04 listed GB20B as power-management-unsupported, so every system suspend failed with `0x56`; this exempts the N1x laptops' IDs ([docs/nvidia-gb20b-suspend.md](../../docs/nvidia-gb20b-suspend.md)). | Applies, but its premise is gone: 620.85.02's `gpuIsPowerManagementUnsupported()` returns true for GH100, GB100, GB102, GB110, GB112 and GR100 only (`src/nvidia/generated/g_gpu_nvoc.c`), not GB20B or GB20C. Not yet confirmed by a suspend on the P16. | Nowhere, once a suspend on 620.85.02 confirms it (TODO.md); back with the suspend work if a later release lists GB20B again. |

Name a patch `NNNN-short-description.patch` with a git-format header that keeps its author, and
a bracketed `[n1x-kernel-ubuntu: ...]` note at the end of the message for each rebase that
changed it ("Checked against X: unchanged." when it didn't).
