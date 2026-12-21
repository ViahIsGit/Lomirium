# Zyrium upstream sources and licenses

The DKLabs app and the Kernarium / Andarium host remain GPL-2.0-or-later. The host uses the historical bundle ID and source tree. The guest is a separate Linux distribution.

- [Zerone Laboratories ztOS](https://github.com/Zerone-Laboratories/ztOS/tree/ecb3e50a5a93f8281f9ac12159dd1190909ae03d), [release v0.2.3-BETA-1.3](https://github.com/Zerone-Laboratories/ztOS/releases/tag/v0.2.3-BETA-1.3). The userspace, applications and ztMETRO are [GPL-3.0-or-later](https://github.com/Zerone-Laboratories/ztOS/blob/v0.2.3-BETA-1.3/LICENSE). The archive includes upstream ztMETRO sources under `/usr/src/ztmetro`. [Upstream source archive](https://github.com/Zerone-Laboratories/ztOS/archive/refs/tags/v0.2.3-BETA-1.3.tar.gz).
- The 0.2.1 Settings and compositor builds use [the upstream ztMETRO files](https://github.com/Zerone-Laboratories/ztOS/tree/ecb3e50a5a93f8281f9ac12159dd1190909ae03d/ztmetro) and [the Zyrium changes and build recipe](tools/rootfs/ztos). The upstream C files carry their own GPL-2.0-or-later headers. The original Fuji wallpaper was supplied for Zyrium. The mountain and sun mark is an editable SVG.
- The [Arch Linux ARM packages](https://archlinuxarm.org/packages) retain their individual terms. See `packages.txt` in the release for exact versions, the guest package database and `/usr/share/licenses`. [Arch Linux ARM package recipes](https://github.com/archlinuxarm/PKGBUILDs).
- The host supplies the Linux kernel. The VM boot loader, stock kernel and Samsung-specific kernel are not used by Zyrium. See [the guest adapter](tools/rootfs/ztos) and [the build instructions](BUILD.md).
- [erofs-utils v1.8.9](https://github.com/erofs/erofs-utils/tree/81169bf3cfd26b8f2b3aa3b20da23971168a90a9) is a build-time tool.

## Inherited host and archived Lomirium 0.1.x guest


**Lomirium** (0.1.0 Alpha — Horizon, by DKLabs) is a free, open-source project built on top of multiple upstream open-source projects. DKLabs does not claim upstream runtime, kernel, compositor, or OS components as original creations. Every selectively reused patch or adaptation is verified for license compatibility, documented below, and preserves upstream copyrights and notices.

---

## 1. Upstream Repositories & Pinned Commits

| Project | Repository URL | Branch / Tag | Pinned Commit | License | Role in Lomirium |
|---|---|---|---|---|---|
| **Kernarium & Andarium** (`imxieyi/Kernarium`) | https://github.com/imxieyi/Kernarium | `main` (base) | `66be6aed2249be376ee43760ae4b54e72cc95b9e` *(remote HEAD inspected: `7c5d3382c3bdda81eb94c5da0f95de3b5493b41e`)* | GPL-2.0-or-later | Primary ARM64 User-Mode Linux iOS runtime, Metal/KosmicKrisp/Virtio-GPU pipeline, virtual storage/input/audio/network, boot ramdisk, mainline 6.18 kernel patch series |
| **Toucharium** (`kobewang126/Kernarium`) | https://github.com/kobewang126/Kernarium | `release` (`v3.0`) | `c86faa29ce00dda0aa63b7010b2c725fff12a32d` | GPL-2.0-or-later *(with `lomiri-grid-unit.qml.in` GPL-3.0-only — not copied)* | Reference fork for Ubuntu Touch on Kernarium; selectively reused GPL-2.0-or-later guest graphics/Mir/input/LightDM/systemd/kernel adaptations |
| **Ubuntu Base 24.04.5 LTS ARM64** | https://cdimage.ubuntu.com/ubuntu-base/releases/24.04/release/ | `24.04.5` (`noble`) | SHA-256 `a91d5a93010193712d346d761372b7c9db6dfcf093893161c64ca107f05914f2` | Individual Debian/Ubuntu package licenses (`/usr/share/doc/*/copyright`) | Base ARM64 userspace and APT repositories |
| **UBports Ubuntu Touch 24.04-2.x** | http://repo.ubports.com/ (`24.04-2.x`), https://gitlab.com/ubports | `24.04-2.x` | APT package manifest in `installed-packages.tsv` (1,108 packages) | GPL-3.0 / LGPL-3.0 / GPL-2.0 / Apache-2.0 (per package) | Mainline Ubuntu Touch userspace: Lomiri, Mir 1.8.3 / 2.20.2, QtMir, Qt 5/6, Maliit, System Settings, Morph Browser, Mesa 24.0.9 UBports |
| **Mir Display Server** | https://github.com/canonical/mir | Packaged via UBports 24.04-2.x (`mir1-*` 1.8.3, `mir-*` 2.20.2) | Packaged | GPL-2.0 / GPL-3.0 / LGPL-3.0 | System compositor (`lomiri-system-compositor`) and Wayland/Mir backend |

---

## 2. Selective Reuse from `kobewang126/Kernarium` (`release`, `c86faa29ce00dda0aa63b7010b2c725fff12a32d`)

All reused code from `kobewang126/Kernarium` was audited file-by-file and verified to be explicitly licensed under **GPL-2.0-or-later** (compatible with Kernarium and Lomirium's **GPL-2.0-or-later** license). No proprietary App Store IPA binaries were inspected or extracted, and no blind branch merges were performed.

| Upstream File(s) | License | Lomirium Target | Modifications Made | Technical Motivation | Compatibility & Test Status |
|---|---|---|---|---|---|
| `kernel/mainline-6.18/config/mainline.fragment` | GPL-2.0-or-later | `kernel/mainline-6.18/config/mainline.fragment` | Added `CONFIG_SECURITY_APPARMOR=y` alongside `CONFIG_SECURITY_SMACK=y` so Ubuntu Touch activates AppArmor via `lsm=` without disturbing generic Linux/Smack tests | Ubuntu Touch click confinement and systemd units expect AppArmor support in kernel | Compatible with mainline 6.18 fragment; verified syntax |
| `tools/rootfs/ubuntu-touch/gpu-compat/gpu_compat.cpp` | GPL-2.0-or-later | `tools/rootfs/lomirium/gpu-compat/mir_gpu_compat.c` -> `/usr/lib/aarch64-linux-gnu/liblomirium-mir-gpu.so` | Ported cleanly to C11 + POSIX `pthread_mutex_t` so it cross-compiles directly with `aarch64-linux-gnu-gcc`; retains exact `gbm_dri_device` offset/size safety guard (`malloc_usable_size == 456`, offset `368`) and updates stderr tag to `Lomirium` | UBports Mesa `24.0.9-0ubuntu0.1+0~20250617143103.2+ubports~dev~1.gbp48a5fc` leaves Mir's GBM image validation callbacks uninitialized on virtual DRM/Virtio-GPU; SHA-256 of `libgbm.so.1.0.0` (`bb2af01c...`) and `libEGL_mesa.so.0.0.0` (`50a68284...`) in our `24.04-2.x` rootfs is byte-for-byte identical to the pinned PDK 470 Mesa! | Verified 100% byte-for-byte Mesa ABI SHA-256 match on `24.04-2.x`; cross-compiled ARM64 ELF verified |
| `tools/rootfs/ubuntu-touch/configure-input.py` | GPL-2.0-or-later | `overlay/usr/libexec/lomirium-configure-input` + `lomirium-input.service` | Extended device name matching beyond `"Kernarium Touchscreen"` to also map `"QEMU Virtio Tablet"` and `"Virtio Tablet"` onto Mir display-wall mode (`mapping_mode = 1`) on both `/run/mir_socket` and `/run/user/32011/mir_socket_trusted` | Mir defaults touchscreen mapping to output ID 0 (not the virtual KMS connector), causing touch events to miss the display unless explicitly mapped to the active display wall in both system and nested Mir servers | Tested in live QEMU ARM64 boot (see `TEST-REPORT.md`) |
| `tools/rootfs/ubuntu-touch/configure-locale.py` | GPL-2.0-or-later | `overlay/usr/libexec/lomirium-configure-locale` + `lomirium-locale.service` + `accounts-daemon.service.d/90-lomirium-locale.conf` | Preserved intact with Lomirium unit naming; restores `LANG=C.UTF-8` only when unset without replacing bind-mounted inode | Prevents `AccountsService.SetLanguage` D-Bus calls from stalling during first Lomiri session | Tested in live QEMU ARM64 boot |
| `tools/rootfs/ubuntu-touch/setup.py` (selected policies) | GPL-2.0-or-later | `overlay/etc/default/lsc-wrapper.d/90-lomirium.conf`, `overlay/etc/systemd/system/lomirium-display.service`, `overlay/etc/udev/rules.d/70-lomirium-virtual-devices.rules`, `overlay/usr/share/apparmor/hardware/graphics.d/lomirium-virtio`, `overlay/etc/deviceinfo/default.yaml`, `overlay/etc/ubuntu-touch-session.d/android.conf`, `overlay/etc/NetworkManager/system-connections/lomirium.nmconnection` | Adapted unit/file names to Lomirium; combined with `24.04-2.x` LightDM (`user-session=ubuntu-touch`) and software-renderer (`llvmpipe`) fallback | Fixes 5 concrete virtualized Ubuntu Touch boot blockers: (1) `MIR_MESA_KMS_DISABLE_MODESET_PROBE=1` for virtual DRM/KMS, (2) `repowerd-cli display on` preventing screen blanking/input drop, (3) `TAG+="seat"` on `/dev/dri/card*`, (4) DeviceInfo `defaults: default:` + legacy `android.conf` phone form factor, (5) AppArmor read rule for `virtio-uml.0/uevent` | Tested in live QEMU ARM64 boot |
| `Kernarium/Runtime/` hardware input concept (`96025a7`) | GPL-2.0-or-later | `Kernarium/Runtime/KernariumRuntime.h` & `KernariumRuntime.mm` (API 58) | Independently implemented on top of newer `imxieyi/Kernarium` API 57 base (`66be6aed`), keeping newer upstream APIs (51–57) intact rather than downgrading to `kobewang126`'s API 45 fork point | Enables Virtio hardware keyboard, mouse, and pointer devices for Linux guests while retaining latest `imxieyi/Kernarium` audio, GPU hold, and JIT engine improvements | C++20 syntax/ABI static assertions pass; macOS/Xcode runtime build pending macOS CI |

---

## 3. Comparison: `kobewang126/Kernarium` PDK 24.04-1.x vs. Lomirium `24.04-2.x` RootFS

- **Toucharium (`kobewang126/Kernarium`)** repacks the pinned UBports `24.04-1.x` PDK raw disk image (build 470, 25 GB raw image requiring manual user download + Linux VM repacking for App Store external import).
- **Lomirium (`DKLabs/Lomirium`)** builds a clean, reproducible **Ubuntu 24.04.5 LTS + UBports `24.04-2.x`** mainline ARM64 rootfs directly from official APT repositories (1,108 packages, 998 MiB EROFS `lz4hc,9`, 587 MiB `.tar.zst`) with automated in-app download + SHA-256 verification and persistent Lomirium OS branding.
- **Verified ABI Compatibility**: Both images ship the exact same UBports Mesa 24.0.9 ARM64 build (`24.0.9-0ubuntu0.1+0~20250617143103.2+ubports~dev~1.gbp48a5fc`), making the GPL-2.0-or-later Mir GBM image-validation shim (`mir_gpu_compat.c`) directly compatible with Lomirium's `24.04-2.x` rootfs.
- **Not Reused**: `kobewang126/Kernarium`'s App Store-specific restrictions (stripping JIT/console/mirroring), PDK-470-pinned `Shell.qml` binary hash patches (`lomiri-grid-unit.qml.in`, GPL-3.0-only), and Toucharium branding assets were intentionally **not** imported.
