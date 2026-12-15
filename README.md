# Toucharium by DKLabs

**Codename: Horizon** • **Version: `0.1.0-alpha`** • **Bundle ID: `space.dksocial.toucharium`**

Toucharium is an open-source native SwiftUI iOS application maintained by **DKLabs** that runs a **real ARM64 Ubuntu Touch Linux system** (Linux kernel, `systemd`, `D-Bus`, **Mir** compositor, **Lomiri** desktop/mobile shell, Qt5/Qt6, Maliit, Mesa, and authentic Ubuntu Touch applications) **locally and offline on iOS** without jailbreak or LiveContainer.

> Toucharium is **not** a WebView mockup, theme, or remote desktop stream. It executes a genuine ARM64 Linux kernel and mainline UBports `24.04-2.x` Ubuntu Touch userspace directly on-device using the **Kernarium** runtime infrastructure.

---

## Key Capabilities

- **Real Ubuntu Touch 24.04-2.x (Mainline ARM64)**: Official Ubuntu `24.04.5` LTS ARM64 base + UBports `24.04-2.x` mainline packages (`lomiri`, `mir1-platform-graphics-mesa-kms16`, `qtmir-qt5-mir1`, `ubuntu-touch-session-mir`, `lomiri-system-settings`, `maliit-framework`, `lomiri-keyboard`, `morph-browser-qt6`, and preinstalled OpenStore Click apps) — zero Halium or Android blobs.
- **Kernarium Runtime Extended for Persistent Linux Guests (API 58)**:
  - Embedded Linux `6.18.60` UML kernel (`KRuntime_6_18_4K.framework`) + threaded ARM64 gadget interpreter (works **without JIT** or jailbreak).
  - Optional **JIT** via **StikDebug** (`stikdebug://enable-jit`) with genuine status detection.
  - Persistent ext4 writable overlay (`UML_BOOT_UPPER=ext4-persist`) with automatic `e2fsck` crash recovery and offline `resize2fs` safe disk growth (`UML_BOOT_GROW=1`).
  - Enabled Virtio hardware keyboard, mouse, and trackpad input for Linux guests.
  - Recovery Mode (`systemd.unit=rescue.target`) and explicit Mesa LLVMpipe software rendering flag (`toucharium.swrender=1`).
- **Native iOS 26+ SwiftUI Interface**:
  - Pure OLED black (`#000000`) theme with purple (`#8B5CF6`) and orange (`#F97316`) Horizon accents, Dynamic Type, and native iOS 26 Liquid Glass (`glassEffect`).
  - Guided 7-step Setup Wizard (manifest version selection, resumable download, streaming SHA-256 verification, staging, persistent disk configuration, first boot, live Lomiri display) + interrupted install recovery.
  - Full 10-section Settings (Performance, Display, Storage with safe grow / SHA-256 backup & restore / local image import / reinstall / confirmed factory reset, Input, Audio + Microphone, Network, JIT, Advanced, Developer Tools, About).
  - Real `AF_VSOCK` (port `5600`) bridge (`toucharium-agent`) for bidirectional clipboard sync, iOS Files import/export, live guest diagnostics, and graceful shutdown/reboot.

---

## Architecture

```text
Toucharium.app (space.dksocial.toucharium — iOS 26+, SwiftUI + Liquid Glass)
├── TouchariumCore (SwiftPM pure domain logic + TouchariumCoreTests)
├── Native SwiftUI Interface (Home, 7-step Setup Wizard, Live Session, 10-section Settings, Dev Tools)
├── GuestHost (Reused upstream display, multitouch, hardware keyboard/mouse, runtime loader)
├── Kernarium Runtime (API 58 — KRuntime_6_18_4K, MesaEGL, MesaGallium, device-only KosmicKrisp)
│   ├── Native ARM64 Linux 6.18 UML Kernel
│   ├── ARM64 Gadget Interpreter + Optional StikDebug JIT
│   ├── Graphics: Virtio-GPU (Virgl → Zink → KosmicKrisp → Metal 4) + Mesa LLVMpipe fallback
│   ├── Storage: Read-only EROFS rootfs + Persistent ext4 overlay (ext4-persist)
│   ├── Input: 10-point Multitouch + Virtual Keyboard + Bluetooth Keyboard/Mouse/Trackpad
│   ├── Audio: Virtio-Sound + Optional Microphone (with iOS permission)
│   ├── Network: User-mode SLiRP + AF_VSOCK (port 5600) host-guest agent
└── Ubuntu Touch 24.04-2.x Mainline Guest (ARM64)
    ├── systemd + udev + D-Bus + NetworkManager + PulseAudio
    ├── toucharium-device-init + toucharium-agent
    ├── Mir (mesa-kms / gbm-kms) + Wayland + Qt5/Qt6 + QtMir
    └── Unmodified Lomiri Shell + Maliit Keyboard + System Settings + Morph Browser + Click Apps
```

---

## Project Layout

- [`Toucharium/`](Toucharium/) — Native SwiftUI iOS application, `TouchariumCore` SwiftPM package, `TouchariumTests`, `TouchariumUITests`, `Horizon.icon`, and `Toucharium.xcodeproj`
- [`tools/rootfs/toucharium/`](tools/rootfs/toucharium/) — ARM64 Ubuntu Touch 24.04-2.x mainline rootfs builder, guest overlay (`toucharium-agent`, `toucharium-device-init`), static iOS project validator, and QEMU ARM64 Phases 1–4 verification suite
- [`tools/rootfs/boot-ramdisk/`](tools/rootfs/boot-ramdisk/) — Per-run Linux initramfs extended with `UML_BOOT_UPPER=ext4-persist`
- [`Kernarium/Runtime/`](Kernarium/Runtime/) — Kernarium C/ObjC++ runtime extended to API 58 for Linux boot flags and Linux hardware input
- [`GuestHost/`](GuestHost/) — Shared upstream Swift/ObjC++ guest display, input, and runtime loader components
- [`.github/workflows/`](.github/workflows/) — Automated GitHub Actions pipelines for Linux rootfs + QEMU tests, macOS runtime + Simulator tests + IPA packaging, and clean source releases
- [`sideload/toucharium-source.json`](sideload/toucharium-source.json) — AltStore / SideStore repository source
- [`manifests/rootfs-manifest.json`](manifests/rootfs-manifest.json) — Versioned SHA-256 rootfs download manifest

---

## Documentation

- [`BUILD.md`](BUILD.md) — Building on GitHub Actions, Linux rootfs, macOS Xcode, and sideloading via AltStore / SideStore
- [`PORTING.md`](PORTING.md) — Mainline Linux 6.18 UML compatibility audit, Mir/Lomiri graphics pipeline, and virtual hardware adaptation
- [`COMPATIBILITY.md`](COMPATIBILITY.md) — Honest compatibility matrix (Linux/QEMU verified vs iOS Simulator vs physical iPhone 16 / iOS 27.3 vs unsupported hardware)
- [`TEST-REPORT.md`](TEST-REPORT.md) — Real executed test results, logs, memory readings, and QEMU framebuffer screenshots
- [`CHANGELOG.md`](CHANGELOG.md) — Release history for `0.1.0-alpha` (Horizon)

---

## Credits & Licensing

Toucharium is free and open-source software licensed under **`GPL-2.0-or-later`** (see [`LICENSE`](LICENSE) and [`LICENSES/`](LICENSES/)).

- Built directly upon [**Kernarium** and **Andarium**](https://github.com/imxieyi/Kernarium) by `imxieyi` (upstream revision `66be6aed2249be376ee43760ae4b54e72cc95b9e`). All upstream copyright notices and license headers are preserved.
- Guest operating system packages come from [**UBports / Ubuntu Touch**](https://ubports.com/) (`24.04-2.x`), [**Lomiri**](https://lomiri.com/), [**Canonical Mir**](https://github.com/canonical/mir), [**Ubuntu**](https://ubuntu.com/), and [**Mesa**](https://mesa3d.org/).
