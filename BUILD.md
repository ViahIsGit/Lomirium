# Building Lomirium (`0.1.1-alpha` — Horizon)

**Lomirium** (`space.dksocial.lomirium`, maintained by DKLabs) is a free and open-source iOS ARM64 application that runs real Ubuntu Touch (`24.04-2.x`, Mir + Lomiri) locally using the GPL-2.0-or-later Kernarium runtime.

> **No physical Mac required for end users or Linux contributors**: GitHub Actions workflows in [`.github/workflows/`](.github/workflows/) build the ARM64 rootfs on Linux runners and the iOS runtime + SwiftUI app + IPA on macOS Xcode runners.

---

## 1. Repository Layout

- `Lomirium/` — Native SwiftUI iOS app (`Lomirium.xcodeproj`, scheme `Lomirium`, min iOS 26.0, priority device iPhone 16 / iOS 27.3), `LomiriumCore` Swift Package, unit tests (`LomiriumTests`), UI tests (`LomiriumUITests`), `Horizon.icon`, and `Assets.xcassets`.
- `Kernarium/` — Upstream Kernarium C/C++/Objective-C++ ARM64 User-Mode Linux runtime (`KernariumRuntime.h` API 58 with persistent Linux ext4 overlay, recovery mode, software render toggle, and Virtio keyboard/mouse/pointer support).
- `kernel/mainline-6.18/` — Mainline Linux 6.18 UML kernel patch series and config fragments (`mainline.fragment` with `CONFIG_SECURITY_APPARMOR=y`, plus `lomirium-apparmor.fragment`).
- `tools/rootfs/boot-ramdisk/` — Guest early-boot `/init` supporting `UML_BOOT_UPPER=ext4-persist`, `blkid` + `dumpe2fs` (`0xEF53`) ext4 detection, crash-safe `e2fsck`, and offline `resize2fs`.
- `tools/rootfs/toucharium/` — Reproducible Ubuntu Touch `24.04-2.x` ARM64 rootfs builder (`build-rootfs.sh`), persistent branding script (`apply-branding.sh`), GPL-2.0-or-later Mir/Mesa GBM shim (`gpu-compat/mir_gpu_compat.c`), QEMU ARM64 kernel builder (`prepare-qemu-kernel.sh`), automated boot harness (`test-qemu-boot.py`), and static iOS/ABI validator (`validate-ios-project.py`).
- `Branding/` — Official **Horizon** master SVG (`Lomirium-Horizon.svg`), Dark/OLED, Monochrome, Transparent, Small variants, opaque `Lomirium-AppIcon-1024.png`, and `Branding-Preview.png`.

---

## 2. Building the ARM64 Ubuntu Touch RootFS (Linux Host or CI)

### Prerequisites (Ubuntu 24.04 x86_64 or arm64)
```bash
sudo apt-get update
sudo apt-get install -y pkg-config libdrm-dev libgbm-dev libegl-dev libgles-dev \
  curl zstd erofs-utils qemu-user-static binfmt-support \
  gcc gcc-aarch64-linux-gnu libc6-dev-arm64-cross \
  librsvg2-bin libglib2.0-bin dconf-cli python3 python3-pil rsync
```

### Full Build (from scratch)
```bash
bash tools/rootfs/toucharium/build-rootfs.sh
```

### Incremental Resume Modes (reusing cached 1,108 configured ARM64 packages)
```bash
# Resume package configuration without re-downloading or re-unpacking:
RESUME_STAGE4D=1 bash tools/rootfs/toucharium/build-rootfs.sh

# Re-apply overlay, apply-branding.sh, and repackage .tar.zst + .erofs (~70s):
INSTALL_CLICKS=0 RESUME_FROM_STEP5=1 bash tools/rootfs/toucharium/build-rootfs.sh

# Re-apply persistent Lomirium OS branding standalone to an existing rootfs tree:
bash tools/rootfs/toucharium/apply-branding.sh --root .build/toucharium-rootfs/work/rootfs
```

Outputs in `.build/toucharium-rootfs/`:
- `Lomirium-RootFS-arm64.tar.zst` (zstd level 10 archive)
- `Lomirium-RootFS-arm64.erofs` (read-only EROFS `lz4hc,9`, verified with `fsck.erofs`)
- `SHA256SUMS.rootfs` and `installed-packages.tsv` (1,108 packages)

---

## 3. Running ARM64 Boot Validation in QEMU (Linux)

> Note: QEMU ARM64 validates the Linux guest userspace, EROFS + persistent ext4 overlay, `systemd`, `D-Bus`, `LightDM`, `Mir`, `Lomiri`, and branding. It does **not** replace Kernarium or physical iPhone hardware validation.

```bash
# 1. Build ARM64 test kernel + compact 3.6 MiB initrd embedding boot-ramdisk/init
bash tools/rootfs/toucharium/prepare-qemu-kernel.sh

# 2. Boot Lomirium-RootFS-arm64.erofs + persistent ext4 userdata + QMP screenshots
python3 tools/rootfs/toucharium/test-qemu-boot.py \
  --erofs .build/toucharium-rootfs/Lomirium-RootFS-arm64.erofs \
  --kernel-dir .build/qemu-boot \
  --userdata .build/qemu-boot/userdata.ext4 \
  --screenshots-dir Screenshots \
  --report-json .build/qemu-boot/boot-report.json
```

---

## 4. Building the iOS Application & IPA (macOS with Xcode 26+ or GitHub Actions)

### Local macOS Build
1. Build Kernarium dependencies, mainline Linux 6.18 UML kernel artifact, and boot ramdisk per [`Kernarium/README.md`](Kernarium/README.md) and package frameworks:
   ```bash
   Kernarium/scripts/package-ios-frameworks.sh
   ```
2. Copy [`Lomirium/Config/Developer.local.xcconfig.example`](Lomirium/Config/Developer.local.xcconfig.example) to `Lomirium/Config/Developer.local.xcconfig` (gitignored) and set your own `DEVELOPMENT_TEAM` if signing locally.
3. Run `LomiriumCore` unit tests:
   ```bash
   swift test --package-path Lomirium/LomiriumCore
   ```
4. Build for iOS Simulator:
   ```bash
   xcodebuild build \
     -project Lomirium/Lomirium.xcodeproj \
     -scheme Lomirium \
     -destination 'platform=iOS Simulator,name=iPhone 16'
   ```
5. Build unsigned sideload IPA (no Apple credentials required):
   ```bash
   xcodebuild archive \
     -project Lomirium/Lomirium.xcodeproj \
     -scheme Lomirium \
     -configuration Release \
     -destination 'generic/platform=iOS' \
     -archivePath .build/Lomirium.xcarchive \
     CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY=""
   mkdir -p .build/ipa/Payload
   cp -R .build/Lomirium.xcarchive/Products/Applications/Lomirium.app .build/ipa/Payload/
   (cd .build/ipa && zip -qry ../Lomirium-0.1.1-alpha-unsigned.ipa Payload)
   ```
   Unsigned IPAs are **not directly installable** until signed with AltStore, SideStore, Sideloadly, or your own Apple Developer certificate.

### GitHub Actions CI
- [`.github/workflows/build-rootfs.yml`](.github/workflows/build-rootfs.yml) — Builds and checksums `Lomirium-RootFS-arm64.{tar.zst,erofs}` on `ubuntu-24.04-arm`. Push builds upload an EROFS candidate. Manual publication from main requires an existing release.
- [`.github/workflows/build-ios.yml`](.github/workflows/build-ios.yml) — Runs the LomiriumCore tests, validates project metadata and ABI references, builds the ARM64 boot base and device runtime, and produces signed IPA (when `APPLE_*` secrets exist) or unsigned IPA otherwise.
- [`.github/workflows/release.yml`](.github/workflows/release.yml) — Packages `Lomirium-Source.zip`, `SHA256SUMS`, manifest, and release assets.


### JIT provider testing

The app asks Kernarium to verify executable memory for the current RAM and vCPU configuration. A development or sideload signing profile must permit the provider to attach. The application accepts the runtime protocol through the external provider button. A compatible development launcher can set `LOMIRIUM_JIT_DEBUGGER=1` and turn on the app’s JIT preference to permit preparation at boot. An ordinary debugger attach is useful for debugging the app. It does not implement the memory preparation messages on its own.
