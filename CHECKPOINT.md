> **Zyrium 0.2.0** uses [ztOS and ztMETRO](ZTOS.md). The following material records earlier Ubuntu Touch builds.

# Lomirium 0.1.0 Alpha (Horizon) — Checkpoint (Experimental ARM64 IPA Built & Published)

Updated: 2026-12-15T12:07:00Z
Workspace: `/home/antigravity/Toucharium` (branch `toucharium/horizon-0.1.0-alpha` → `origin/main` at `0beb0ee13`, upstream Kernarium base `66be6aed2249be376ee43760ae4b54e72cc95b9e`)
Repository: https://github.com/ViahIsGit/Lomirium
GitHub Release: https://github.com/ViahIsGit/Lomirium/releases/tag/v0.1.0-alpha
Classification: **Experimental Alpha — ARM64 IPA compiled and published; graphical Lomiri output unvalidated pending physical iOS device testing.**

---

## 1. Verified Published iOS IPA (GitHub Actions macOS ARM64)

- **Workflow Run**: https://github.com/ViahIsGit/Lomirium/actions/runs/49535622038 (passed in 2m42s with cached boot-base, deps, Linux 6.18.60 Darwin UML kernel, and packaged XCFrameworks)
- **IPA Download**: https://github.com/ViahIsGit/Lomirium/releases/download/v0.1.0-alpha/Lomirium-0.1.0-alpha.ipa
  - Size: `26821990` bytes (~25.6 MiB)
  - SHA-256: `bd9150100fbd40aaf394c9b1924fe7b45d80265e823e74c84f689936d926af6c`
  - Checksums asset: https://github.com/ViahIsGit/Lomirium/releases/download/v0.1.0-alpha/SHA256SUMS.ios
  - Bundle ID: `space.dksocial.lomirium`
  - Architecture: `arm64` (`iphoneos` Release, unsigned for signing/sideloading via SideStore / AltStore / Sideloadly)
  - Embedded Frameworks verified: `KRuntime_6_18_4K.framework`, `MesaEGL.framework`, `MesaGallium.framework`, `KosmicKrisp.framework`
- **Critical Pre-Release iOS Bugs Fixed (`6e7fce62c`, `0beb0ee13`)**:
  - Migrated sandbox root from `Application Support` (contains ASCII space rejected by Linux UML UBD cmdline) to `Library/Lomirium` with iCloud backup exclusion.
  - Replaced stacked `.sheet` modifiers behind `.fullScreenCover` with single modal sheet routing on both `HomeView` and `GuestSessionView`, plus boot-failure overlay with direct Kernel Console & Log Export access.
  - Moved multi-GB local `.erofs`/`.ext4` import and backup/restore off `@MainActor` to prevent iOS Watchdog kills.
  - Added HTTP 2xx validation on downloads, immutable `0444` permissions for imported `.ext4` rootfs images, stale `MTKView` / `restartPending` cleanup, zero-width slider guards, and StikDebug JIT opt-in.

---

## 2. Preserved Local RootFS & Release Artifacts (Do NOT Rebuild)

- **RootFS EROFS (`lz4hc,9`)**: `/home/antigravity/Lomirium-Release/Lomirium-RootFS-arm64.erofs` (also `.build/toucharium-rootfs/Lomirium-RootFS-arm64.erofs`)
  - Size: `1045880832` bytes (998 MiB, 1,108 configured ARM64 packages, `fsck.erofs` OK)
  - SHA-256: `c358ca9677ae99f64b7486e84b5b0f412866dd0b057a3554a73ea42c1bcf1f59`
- **RootFS TAR.ZST**: `/home/antigravity/Lomirium-Release/Lomirium-RootFS-arm64.tar.zst` (also `.build/toucharium-rootfs/Lomirium-RootFS-arm64.tar.zst`)
  - Size: `614868966` bytes (587 MiB)
  - SHA-256: `dd463496f756ae0f3b6ab6d924c7f84a50aa828385b5c1bba2e723027c729f39`
- **Note on large RootFS Release upload**: The VM's GitHub proxy blocks `uploads.github.com` (`HTTP 401`), so `Lomirium-0.1.0-alpha.ipa` and `SHA256SUMS.ios` were uploaded natively by GitHub Actions, while the large `Lomirium-RootFS-arm64.erofs` / `.tar.zst` remain preserved locally in `/home/antigravity/Lomirium-Release/` for direct import via iOS Files or manual drag-and-drop upload to Release `v0.1.0-alpha`.
- **QEMU Serial Logs**: `Logs/qemu-boot1-serial.log`, `Logs/qemu-boot2-serial.log` (QEMU graphics testing suspended by user direction).

---

## 3. Next Step (Physical iOS Hardware Validation)

1. Download `Lomirium-0.1.0-alpha.ipa` from Release `v0.1.0-alpha` and sign/install via SideStore, AltStore, or Sideloadly (no jailbreak / no LiveContainer).
2. Import `Lomirium-RootFS-arm64.erofs` via Setup Wizard → **Import Local ARM64 RootFS (.erofs / .ext4)** (or upload it to Release `v0.1.0-alpha` for one-tap in-app download).
3. Boot Lomirium and use **Developer Tools → Console & Terminal / Graphics & System / Export Logs** to capture real on-device kernel, Mir, and Lomiri telemetry.
