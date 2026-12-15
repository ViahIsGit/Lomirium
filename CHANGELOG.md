# Changelog

All notable changes to **Toucharium by DKLabs** are documented in this file.

## [0.1.0-alpha] — Codename: Horizon (2026-12-14)

### Added
- **Core Architecture & Upstream Integration**:
  - Forked and integrated upstream **Kernarium** (`66be6aed2249be376ee43760ae4b54e72cc95b9e`) and `GuestHost` infrastructure while preserving all upstream licenses (`GPL-2.0-or-later`) and attributions.
  - Extended `tools/rootfs/boot-ramdisk/init` with persistent ext4 overlay support (`UML_BOOT_UPPER=ext4-persist`), automatic `e2fsck` crash recovery, and offline `resize2fs` auto-growth (`UML_BOOT_GROW=1`).
  - Extended `KernariumRuntime.h` / `KernariumRuntime.mm` to Runtime API `58`: added `linux_boot_flags` (`KERNARIUM_RUNTIME_LINUX_PERSIST_OVERLAY`, `KERNARIUM_RUNTIME_LINUX_RECOVERY_MODE`, `KERNARIUM_RUNTIME_LINUX_SOFTWARE_RENDER`) and enabled Virtio hardware keyboard, mouse, and pointer devices for Linux guests.
  - Added optional `kernel/mainline-6.18/config/toucharium-apparmor.fragment` documenting Smack vs AppArmor kernel LSM configuration.
- **Ubuntu Touch 24.04-2.x Mainline ARM64 RootFS (`tools/rootfs/toucharium/`)**:
  - Reproducible rootfs builder combining official Ubuntu Base `24.04.5` LTS ARM64 and official UBports `24.04-2.x` mainline packages (systemd, D-Bus, udev, Mir, Lomiri, Qt5/Qt6, Maliit, NetworkManager, PulseAudio, Mesa, Morph Browser, Lomiri System Settings, preinstalled OpenStore Click apps).
  - Guest `toucharium-device-init` auto-detecting Virtio-GPU 3D vs Mesa LLVMpipe software fallback.
  - Guest `toucharium-agent` daemon (`AF_VSOCK` port `5600` + Unix socket) for host-guest clipboard sync, sandboxed `/home/phablet` file import/export, diagnostics, and graceful poweroff/reboot.
  - Automated QEMU ARM64 Phases 1–4 live boot test harness (`prepare-qemu-kernel.sh`, `test-qemu-boot.py`).
- **Native SwiftUI iOS Application (`Toucharium/`, `space.dksocial.toucharium`)**:
  - Pure Swift `TouchariumCore` SwiftPM package + XCTest suite (`TouchariumCoreTests`).
  - Native SwiftUI iOS 26+ OLED pure black + purple/orange Horizon aesthetic with Liquid Glass (`glassEffect`).
  - Home screen with Toucharium Horizon icon, installed OS metadata, real last-session preview PNG capture (`kernarium_runtime_set_frame_sink`), Start/Stop/Restart controls, live JIT status, and sandbox storage meter.
  - 7-step Setup Wizard with versioned rootfs manifest selection, resumable `URLSession` download, streaming SHA-256 verification, local `.erofs`/`.ext4` import, virtual disk setup, and interrupted installation recovery.
  - Complete 10-section Settings (Performance, Display, Storage with safe grow-only resize / SHA-256 backup & restore / reinstall / confirmed factory reset, Input, Audio + Microphone permission, Network, JIT + StikDebug integration, Advanced, Developer Tools, About).
  - Developer Tools with live kernel console, interactive `ttyS0` serial terminal, graphics/DRM diagnostics, log export, and Recovery Mode (`rescue.target`) boot.
  - Original minimalist geometric Toucharium "Horizon" icon (`Horizon.icon` iOS 26 layered vector bundle + `AppIcon.appiconset` default/dark/tinted PNGs + `sideload/toucharium.png`).
- **CI/CD & Distribution**:
  - GitHub Actions workflows for Linux rootfs building & QEMU verification (`build-rootfs.yml`), macOS Xcode runtime/Simulator/unsigned-or-signed IPA compilation (`build-ios.yml`), and clean source archiving (`release.yml`).
  - AltStore / SideStore source feed (`sideload/toucharium-source.json`) and versioned rootfs manifest (`manifests/rootfs-manifest.json`).
