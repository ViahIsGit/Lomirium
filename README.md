<p align="center">
  <img src="Branding/Lomirium-Horizon-Transparent.svg" alt="Lomirium Horizon Logo" width="160" />
</p>

<h1 align="center">Lomirium</h1>

<p align="center">
  <strong>Lomirium — Ubuntu Touch on iOS. Free and open source.</strong><br/>
  <code>0.1.0-alpha</code> (Codename: <strong>Horizon</strong>) · Experimental Build · Maintained by <strong>DKLabs</strong><br/>
  Bundle ID: <code>space.dksocial.lomirium</code> · License: <code>GPL-2.0-or-later</code>
</p>

<p align="center">
  <a href="README.pt-BR.md">Português (Brasil)</a> ·
  <a href="BUILD.md">Build Guide</a> ·
  <a href="TEST-REPORT.md">Test Report</a> ·
  <a href="UPSTREAM.md">Upstream Credits</a> ·
  <a href="CHECKPOINT.md">Checkpoint</a>
</p>

---

> [!WARNING]
> **Experimental Alpha Build**: ARM64 Linux kernel boot, persistent EROFS + ext4 overlay, systemd, D-Bus, LightDM, Mir (`lomiri-system-compositor` `540x960` on Mesa EGL 1.5 / LLVMpipe), and persistent Lomirium OS branding have been verified via serial console in QEMU ARM64. **Graphical Lomiri rendering has NOT yet been validated visually on QEMU or physical iOS hardware.** Physical iPhone 16 (iOS 27.3, min iOS 26.0) is the active validation target.

## Overview

**Lomirium** is a free, open-source native SwiftUI iOS application by **DKLabs** designed to run **real ARM64 Ubuntu Touch (`24.04-2.x` mainline)** — Linux kernel, `systemd`, `D-Bus`, **Mir**, **Lomiri**, Qt, Maliit, and Mesa — **locally and offline on iOS** without jailbreak, without LiveContainer, without ads/paywalls, and without remote streaming or WebViews.

Built on the GPL-2.0-or-later [**Kernarium**](https://github.com/imxieyi/Kernarium) runtime with selective GPL-2.0-or-later Ubuntu Touch virtual-device compatibility adaptations documented in [UPSTREAM.md](UPSTREAM.md).

## Verified vs. Experimental Status

| Component | Status | Details |
|---|---|---|
| Ubuntu Touch `24.04-2.x` ARM64 RootFS (`1,108` packages) | **Verified (Linux + QEMU serial)** | Read-only EROFS (`lz4hc,9`, `fsck.erofs` OK) + persistent ext4 overlay (`e2fsck` recovery without reformatting) |
| Persistent Lomirium OS Branding (Dark OLED, `#8B5CF6`, Horizon) | **Verified live in guest** | Applies to new users automatically; user wallpaper overrides persist; preserves `ID=ubuntu` / `noble` APT compatibility |
| Native SwiftUI iOS App (`Lomirium/`) + Diagnostics | **Static/ABI verified; macOS IPA CI ready** | 23 Swift files validated against 278 Kernarium C symbols; includes kernel console, boot/Mir/Lomiri diagnostics, `ShareLink` log export, Recovery Mode, JIT detection |
| Graphical Lomiri Session on iOS / Kernarium Metal/KosmicKrisp | **Experimental (Pending iPhone 16 test)** | To be tested directly on physical iPhone 16 using the macOS CI-built IPA |

## Building the Experimental IPA via GitHub Actions (No Local Mac Required)

1. Push this repository to GitHub (`main` branch).
2. Create GitHub Release `v0.1.0-alpha` and upload the separate RootFS assets (`Lomirium-RootFS-arm64.erofs`, `Lomirium-RootFS-arm64.tar.zst`, `rootfs-manifest.json`, `SHA256SUMS`).
3. Open **Actions → Build Lomirium iOS ARM64 Runtime & Experimental IPA → Run workflow** (optionally set `release_tag` to `v0.1.0-alpha`).
4. Download `Lomirium-0.1.0-alpha.ipa` (unsigned ARM64 IPA for sideloading via **SideStore**, **AltStore**, or **Sideloadly** — or signed automatically when Apple signing secrets are configured in GitHub Secrets).

See [BUILD.md](BUILD.md) for local macOS/Xcode and Linux RootFS reproduction instructions.

## Installing on iPhone (Sideload)

1. Sign and install `Lomirium-0.1.0-alpha.ipa` via SideStore, AltStore, or Sideloadly (iOS 26.0+ required; tested target: iPhone 16 on iOS 27.3; no jailbreak or LiveContainer required).
2. Open **Lomirium** and run the Setup Wizard to automatically download `Lomirium-RootFS-arm64.erofs` (verified with SHA-256) or import a local `.erofs` file via iOS Files.
3. Optional JIT: connect via **StikDebug** when available; Lomirium also supports the Kernarium interpreter fallback without JIT.
4. For physical-device debugging, open **Developer Tools** (`>_`) to view live kernel/serial logs, query guest Mir/Lomiri diagnostics, boot **Recovery Mode**, or tap **Export Logs**.

## Upstream Credits & License

Lomirium is released under **GPL-2.0-or-later** ([LICENSE](LICENSE)) and builds upon:
- [**Kernarium & Andarium**](https://github.com/imxieyi/Kernarium) (`GPL-2.0-or-later`, commit `66be6aed2249`)
- Selective GPL-2.0-or-later Ubuntu Touch compatibility adaptations from [**kobewang126/Kernarium**](https://github.com/kobewang126/Kernarium/tree/release) (`c86faa29ce00`, fully itemized in [UPSTREAM.md](UPSTREAM.md))
- **Ubuntu 24.04.5 LTS**, **UBports Ubuntu Touch 24.04-2.x**, **Lomiri**, **Canonical Mir**, and **Mesa**
