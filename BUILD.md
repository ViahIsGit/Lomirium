# Building Toucharium

This guide explains how to reproduce every component of **Toucharium 0.1.0-alpha (Horizon)** by **DKLabs** — both via GitHub Actions (requiring no physical Mac) and locally on Linux or macOS.

## 1. Upstream Revision & License

- **Upstream Kernarium commit**: `66be6aed2249be376ee43760ae4b54e72cc95b9e` (`https://github.com/imxieyi/Kernarium`)
- **Upstream UBports APT channel**: `http://repo.ubports.com/ 24.04-2.x main`
- **Ubuntu Base**: `24.04.5` LTS ARM64 (`SHA-256: a91d5a93010193712d346d761372b7c9db6dfcf093893161c64ca107f05914f2`)
- **License**: `GPL-2.0-or-later` (see [`LICENSE`](LICENSE) and [`LICENSES/`](LICENSES/)).

---

## 2. Building on GitHub Actions (No Physical Mac Required)

Toucharium ships three automated workflows in `.github/workflows/`:

1. **`.github/workflows/build-rootfs.yml`** (Ubuntu 24.04 Linux runner):
   - Validates iOS C-ABI symbols, plists, and boot-ramdisk unit tests.
   - Builds `Toucharium-RootFS-arm64.tar.zst` and `Toucharium-RootFS-arm64.erofs`.
   - Boots the image in `qemu-system-aarch64` to verify Phases 1–4 and capture framebuffer screenshots.
   - Publishes rootfs, checksums, package list, and QEMU screenshots as workflow artifacts.
2. **`.github/workflows/build-ios.yml`** (macOS runner with Xcode 26/27):
   - Runs `swift test` on `GuestHost/Core` and `Toucharium/TouchariumCore`.
   - Prepares and builds Kernarium iOS runtime dependencies (`dependencies/prepare.sh`, `build.sh`, `build-ios-network.sh`, `build-apple-gpu.sh`).
   - Compiles `kernarium-ios-device` & `kernarium-ios-simulator` (`KRuntime_6_18_4K`) and packages XCFrameworks via `Kernarium/scripts/package-ios-frameworks.sh`.
   - Compiles `Toucharium.xcodeproj` for iOS Simulator and runs `TouchariumTests`.
   - Compiles Release for `iphoneos` and packages `Toucharium-0.1.0-alpha.ipa`:
     - **With Apple secrets** (`APPLE_CERTIFICATE_P12_BASE64`, `APPLE_CERTIFICATE_PASSWORD`, `APPLE_PROVISIONING_PROFILE_BASE64`, `APPLE_DEVELOPMENT_TEAM`): signs with an ephemeral CI keychain.
     - **Without Apple secrets**: builds an **unsigned IPA** (`CODE_SIGNING_ALLOWED=NO`) ready for AltStore, SideStore, or Sideloadly.
3. **`.github/workflows/release.yml`**:
   - Produces clean `Toucharium-Source.zip` via `git archive` (no caches or build artifacts) and SHA-256 checksums.

---

## 3. Building the ARM64 Ubuntu Touch RootFS Locally on Linux

### Prerequisites (Ubuntu 24.04 x86_64 or arm64)

```bash
sudo apt-get update
sudo apt-get install -y \
  qemu-user-static binfmt-support qemu-system-arm qemu-efi-aarch64 \
  erofs-utils zstd e2fsprogs cpio rsync curl ca-certificates \
  python3 python3-pil python3-requests jq imagemagick
```

### Build RootFS

```bash
bash tools/rootfs/toucharium/build-rootfs.sh
```

Works both as `root` (native chroot) and unprivileged via Linux user namespaces (`unshare -Urm`) + `fakeroot-tcp` + `finalize-tar.py`.

Outputs in `.build/toucharium-rootfs/`:
- `Toucharium-RootFS-arm64.tar.zst`
- `Toucharium-RootFS-arm64.erofs`
- `SHA256SUMS.rootfs`
- `installed-packages.tsv`

### Run Static Validation & Tooling Tests on Linux

```bash
python3 tools/rootfs/toucharium/validate-ios-project.py
python3 -m unittest tests/tooling/rootfs/test_boot_ramdisk_persist.py -v
python3 -m unittest tests/tooling/kernarium/test_automation_payload.py -v
```

### Run Live QEMU ARM64 Boot Tests

```bash
bash tools/rootfs/toucharium/prepare-qemu-kernel.sh
python3 tools/rootfs/toucharium/test-qemu-boot.py \
  --erofs .build/toucharium-rootfs/Toucharium-RootFS-arm64.erofs \
  --kernel-dir .build/qemu-boot \
  --screenshots-dir Screenshots \
  --report-json .build/qemu-boot-report.json
```

---

## 4. Building the iOS App Locally on macOS

### Prerequisites
- Apple silicon Mac running macOS 26/27+ with Xcode 26/27+
- Homebrew tools: `cmake`, `ninja`, `meson`, `pkg-config`, `nasm`, `zstd`

### Steps

```bash
# 1. Run SwiftPM unit tests
swift test --package-path GuestHost/Core
swift test --package-path Toucharium/TouchariumCore

# 2. Prepare & build Kernarium iOS runtime dependencies
./dependencies/prepare.sh
./dependencies/build.sh --platform ios-device
./dependencies/build.sh --platform ios-simulator
./dependencies/build-ios-network.sh --sdk iphoneos
./dependencies/build-ios-network.sh --sdk iphonesimulator
./dependencies/build-apple-gpu.sh --sdk iphoneos
./dependencies/build-apple-gpu.sh --sdk iphonesimulator

# 3. Build Kernarium Linux runtime & package XCFrameworks
cmake --preset kernarium-ios-device && cmake --build --preset kernarium-ios-device
cmake --preset kernarium-ios-simulator && cmake --build --preset kernarium-ios-simulator
./Kernarium/scripts/package-ios-frameworks.sh --sdk device --sdk simulator

# 4. Build & test for iOS Simulator
xcodebuild build-for-testing \
  -project Toucharium/Toucharium.xcodeproj \
  -scheme Toucharium \
  -configuration Debug \
  -destination "generic/platform=iOS Simulator" \
  EXCLUDED_ARCHS=x86_64 CODE_SIGNING_ALLOWED=NO

# 5. Build unsigned IPA for sideloading (or omit CODE_SIGNING_ALLOWED=NO with your local team)
xcodebuild build \
  -project Toucharium/Toucharium.xcodeproj \
  -scheme Toucharium \
  -configuration Release \
  -sdk iphoneos \
  -destination "generic/platform=iOS" \
  -derivedDataPath .build/xcode-derived-ios \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY=""

mkdir -p .build/ipa/Payload
cp -R .build/xcode-derived-ios/Build/Products/Release-iphoneos/Toucharium.app .build/ipa/Payload/
(cd .build/ipa && zip -qry ../Toucharium-0.1.0-alpha.ipa Payload)
```

---

## 5. Sideloading on iPhone (AltStore / SideStore)

1. Install **SideStore** or **AltStore** on your iPhone (iOS 26.0+, recommended iPhone 16 / iOS 27.3). No jailbreak and no LiveContainer required.
2. Add the Toucharium source URL (`sideload/toucharium-source.json`) or import `Toucharium-0.1.0-alpha.ipa` directly.
3. Open **Toucharium** — the 7-step Setup Wizard downloads (or imports from iOS Files) the verified `Toucharium-RootFS-arm64.erofs` image and configures persistent `userdata.ext4` storage automatically.
4. *(Optional JIT)*: Install **StikDebug** and tap **Enable JIT via StikDebug** on Toucharium's Home screen or in **Settings → JIT**. Toucharium works out of the box without JIT via Kernarium's threaded gadget interpreter.
