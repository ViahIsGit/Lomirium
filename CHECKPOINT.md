# Lomirium 0.1.0 Alpha (Horizon) — Checkpoint (Experimental IPA Build Ready)

Updated: 2026-12-15T09:10:00Z
Workspace: `/home/antigravity/Toucharium` (branch `toucharium/horizon-0.1.0-alpha`, upstream Kernarium base `66be6aed2249be376ee43760ae4b54e72cc95b9e`)
Classification: **Experimental Alpha — Graphical output unvalidated; physical iPhone 16 is the active test target.**

---

## 1. Preserved Artifacts (Unchanged — Do NOT Rebuild)

- **RootFS EROFS (`lz4hc,9`)**: `.build/toucharium-rootfs/Lomirium-RootFS-arm64.erofs`
  - Size: `1045880832` bytes (998 MiB, 1,108 configured ARM64 packages, `fsck.erofs` OK)
  - SHA-256: `c358ca9677ae99f64b7486e84b5b0f412866dd0b057a3554a73ea42c1bcf1f59`
- **RootFS TAR.ZST**: `.build/toucharium-rootfs/Lomirium-RootFS-arm64.tar.zst`
  - Size: `614868966` bytes (587 MiB)
  - SHA-256: `dd463496f756ae0f3b6ab6d924c7f84a50aa828385b5c1bba2e723027c729f39`
- **RootFS Manifests**: `manifests/rootfs-manifest.json`, `Distribution/rootfs-manifest.json`
- **Persistent Disk & Caches**: `.build/qemu-boot/userdata.ext4`, `.build/toucharium-rootfs/cache/apt-archives/` (1,043 `.deb`s), `.build/toucharium-rootfs/cache/clicks/` (9 `.click` apps)
- **Official Horizon Branding**: `Branding/Lomirium-Horizon.svg`, variants, `Lomirium-AppIcon-1024.png`, `Branding-Preview.png`, `Lomirium/Lomirium/Assets/Horizon.icon`
- **QEMU Serial Logs**: `Logs/qemu-boot1-serial.log`, `Logs/qemu-boot2-serial.log`

---

## 2. CI / macOS ARM64 IPA Build Readiness

- Added `--runtimes linux` to `Kernarium/scripts/package-ios-frameworks.sh` so macOS CI builds and packages ONLY the Linux runtime (`KRuntime_6_18_4K.xcframework`) + `MesaEGL.xcframework` + `MesaGallium.xcframework` + `KosmicKrisp.xcframework` without spending CI time on the unused Android runtime.
- Updated `.github/workflows/build-ios.yml` to use exact verified upstream Kernarium scripts:
  1. `validate-and-boot-base` (`ubuntu-24.04-arm`): validates project C-ABI/plists/tests and builds verified `uml-boot-base-aarch64.cpio.gz`.
  2. `build-ios-ipa` (`macos-latest` / `macos-26`): builds `ios-network` (`--platform ios`), `apple-gpu-vulkan-experiment` (`--platform ios`), `kernel-host-tools`, Darwin UML Linux 6.18 ARM64 kernel (with `CONFIG_SECURITY_APPARMOR=y`), `cmake --preset kernarium-ios-device`, `package-ios-frameworks.sh --sdk device --runtimes linux`, and compiles `Lomirium.xcodeproj` (`Release`, `-sdk iphoneos`, Bundle ID `space.dksocial.lomirium`, unsigned for AltStore/SideStore/Sideloadly signing or signed if Apple secrets are provided) into `Lomirium-0.1.0-alpha.ipa` + `SHA256SUMS.ios`.
- Preserved all physical-device diagnostics in `Lomirium/` (`DeveloperToolsView`: kernel console, boot logs, live guest Mir/Lomiri diagnostics via `toucharium-agent`, `ShareLink` log export, Recovery Mode, JIT status, software render fallback, persistent overlay protection without reformatting).

---

## 3. Blocker for Triggering GitHub Actions macOS Build

- **GitHub plugin is not yet connected in this session** (`Connected plugins: none`).
- Once the user connects GitHub via the plugin card and sends a follow-up message:
  1. Run `gh auth status` to sync git/gh credentials.
  2. Create or attach the target repository (e.g. `DKLabs/Lomirium` or personal repo via `create_github_repository`) and push branch `main` + tag `v0.1.0-alpha`.
  3. Trigger `.github/workflows/build-ios.yml` (passing `release_tag: v0.1.0-alpha`) to compile the ARM64 Kernarium runtime and `Lomirium-0.1.0-alpha.ipa` on macOS.
  4. Upload `Lomirium-RootFS-arm64.erofs`, `Lomirium-RootFS-arm64.tar.zst`, `Lomirium-Source.zip`, updated `rootfs-manifest.json` (pointing to real verified GitHub Release URLs), and `SHA256SUMS` to GitHub Release `v0.1.0-alpha`.
