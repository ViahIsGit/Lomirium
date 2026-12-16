<p align="center">
  <img src="Branding/Lomirium-Horizon-Transparent.svg" alt="Lomirium Horizon Logo" width="160" />
</p>

<h1 align="center">Lomirium</h1>

<p align="center">
  <strong>Lomirium — Ubuntu Touch on iOS. Free and open source.</strong><br/>
  <code>0.1.3-alpha</code> (Codename: <strong>Horizon</strong>) · Experimental Build · Maintained by <strong>DKLabs</strong><br/>
  Bundle ID: <code>space.dksocial.lomirium</code> · License: <code>GPL-2.0-or-later</code>
</p>

<p align="center">
  <a href="README.pt-BR.md">Português (Brasil)</a> ·
  <a href="BUILD.md">Build Guide</a> ·
  <a href="TEST-REPORT.md">Test Report</a> ·
  <a href="UPSTREAM.md">Upstream Credits</a> ·
  <a href="CHECKPOINT.md">Checkpoint</a>
</p>

## 0.1.3 Alpha — Keyboard

The app restores the on-screen keyboard focus when the guest display appears and leaves space for it. Ubuntu Touch keeps Maliit available with its virtual keyboard device, including a one-time migration for existing homes. Physical iPhone validation remains pending.

## 0.1.2 Alpha — Horizon Hotfix

Use IPA build 4 with the EROFS from the same release. The bundle ID is `space.dksocial.lomirium`. Back up the stopped guest. Use **Settings → Storage → Import Compatible Image** to replace the EROFS and keep the user disk. [Release downloads](https://github.com/ViahIsGit/Lomirium/releases/tag/v0.1.2-alpha)

- **Graphics.** Automatic probes VirtIO GPU through DRM and renders and swaps a GBM/EGL surface before choosing VirGL. On iPhone the shared Kernarium renderer uses Zink and KosmicKrisp over Metal. The guest can fall back to llvmpipe. Developer Tools displays the probe result.
- **Performance.** Adaptive resolution uses up to 65% of the native scale with the interpreter or software rendering. Native resolution remains available. Lomirium enables the same host shader cache used by Andarium.
- **JIT.** In **Settings → JIT & Execution Engine**, choose **Connect External JIT Provider** while the VM is stopped. Attach a provider that implements Kernarium’s executable-memory protocol to the displayed process and return to Lomirium. Wait for **JIT Ready**. StikDebug has a convenience button. Providers that only attach or detach require further integration. The interpreter remains the default.
- **Networking.** NetworkManager configures IP and DNS over virtual Ethernet using DHCP. Ubuntu uses the iPhone’s active connection, including Wi-Fi. The upgrade migrates the invalid resolver from older images and preserves manually configured DNS.
- **Apps.** Morph Browser and Ubuntu Touch System Settings use Lomiri’s Wayland socket. The image includes Galculator, Mousepad, Ristretto and Xarchiver for calculations, text, images and archives.
- **Branding.** The Launcher, About screen and Plymouth splash use the Horizon app mark.

[Technical report and validation](HORIZON-HOTFIX.md). Older results below refer to the previous build.
---

> [!WARNING]
> This is an alpha build. The Actions IPA needs compatible signing before installation on an iPhone. See the [technical report](HORIZON-HOTFIX.md) for the QEMU results and remaining device checks.

## Overview

**Lomirium** is a free, open-source native SwiftUI iOS application by **DKLabs** designed to run **real ARM64 Ubuntu Touch (`24.04-2.x` mainline)** — Linux kernel, `systemd`, `D-Bus`, **Mir**, **Lomiri**, Qt, Maliit, and Mesa — **locally and offline on iOS (iOS 26.0+)** without jailbreak, without LiveContainer, without ads/paywalls, and without remote streaming or WebViews.

Built on the GPL-2.0-or-later [**Kernarium**](https://github.com/imxieyi/Kernarium) runtime with selective GPL-2.0-or-later Ubuntu Touch virtual-device compatibility adaptations documented in [UPSTREAM.md](UPSTREAM.md).

## Verified vs. Experimental Status

| Component | Status | Details |
|---|---|---|
| Ubuntu Touch `24.04-2.x` ARM64 RootFS (`1,108` packages) | **Verified (Linux + QEMU serial)** | Read-only EROFS (`lz4hc,9`, `fsck.erofs` OK) + persistent ext4 overlay (`e2fsck` recovery without reformatting) |
| Persistent Lomirium OS Branding (Dark OLED, `#8B5CF6`, Horizon) | **Verified live in guest** | Applies to new users automatically; user wallpaper overrides persist; preserves `ID=ubuntu` / `noble` APT compatibility |
| Native SwiftUI iOS App (`Lomirium/`) + Diagnostics | **Static/ABI verified; macOS IPA CI configured** | 23 Swift files validated against 278 Kernarium C symbols; includes kernel console, boot/Mir/Lomiri diagnostics, `ShareLink` log export, Recovery Mode, JIT detection |
| Graphical Lomiri Session on iOS / Kernarium Metal/KosmicKrisp | **Experimental (Pending physical iOS test)** | Pending on-device validation with the ARM64 experimental IPA |

## Documentation

- [BUILD.md](BUILD.md) — Local macOS/Xcode and Linux RootFS reproduction instructions
- [PORTING.md](PORTING.md) — Mainline Ubuntu Touch `24.04-2.x` porting notes
- [COMPATIBILITY.md](COMPATIBILITY.md) — Subsystem and hardware compatibility matrix
- [TEST-REPORT.md](TEST-REPORT.md) — Honest test provenance across Linux, QEMU, and iOS
- [UPSTREAM.md](UPSTREAM.md) — Upstream repositories, commits, reused files, and licenses

## Upstream Credits & License

Lomirium is released under **GPL-2.0-or-later** ([LICENSE](LICENSE)) and builds upon:
- [**Kernarium & Andarium**](https://github.com/imxieyi/Kernarium) (`GPL-2.0-or-later`, commit `66be6aed2249`)
- Selective GPL-2.0-or-later Ubuntu Touch compatibility adaptations from [**kobewang126/Kernarium**](https://github.com/kobewang126/Kernarium/tree/release) (`c86faa29ce00`, fully itemized in [UPSTREAM.md](UPSTREAM.md))
- **Ubuntu 24.04.5 LTS**, **UBports Ubuntu Touch 24.04-2.x**, **Lomiri**, **Canonical Mir**, and **Mesa**
