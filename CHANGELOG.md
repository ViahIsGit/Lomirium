# Changelog

## 0.2.1-alpha · Horizon · Fuji · build 7

- Show virtual Ethernet in the guest status bar, action centre and Settings. Use the iPhone's active connection via Kernarium. Display IPv4, gateway and DNS and offer a bounded reconnection.
- Replace the Galaxy S9 About page with Zyrium, DKLabs and ztOS credits plus live Linux, CPU, memory, graphics and uptime fields.
- Use the original Fuji PNG and the new mountain SVG in the guest and app. Keep the existing wallpaper path for upgraded installations.
- Show the active iOS network type, guard the image update against a concurrent boot and keep the existing user disk. Only resume a download with a matching image URL and hash.

## 0.2.0-alpha · Zyrium · Horizon · build 6

- Rename the project, app and release assets to Zyrium. Retain the iOS bundle ID, Kernarium, external JIT support and SwiftUI keyboard improvements.
- Install the ARM64 ztOS VM userspace as a verified EROFS with a separate EXT4 overlay. Keep all Ubuntu Touch data isolated for rollback.
- Use ztMETRO over Wayland, the existing VirGL rendering test, Mesa software fallback, DHCP and DNS.
- Add the Zyrium icon, OLED wallpaper and dark theme. Adapt diagnostics, recovery and file transfers for the ztOS user.
- Keep old catalogs and signing identifiers for previous releases.

## [0.1.3-alpha] — Keyboard

- Restore the app keyboard's requested focus when the guest display attaches and appears.
- Release keyboard focus for sheets and retain the keyboard safe area in full-screen mode.
- Enable the Ubuntu Touch on-screen keyboard with the virtual hardware keyboard present and migrate existing home preferences once.

## [0.1.2-alpha] — Horizon Hotfix

- Use the DNS servers learned from virtual Ethernet DHCP. Migrate the old build-host stub resolver on existing data disks and preserve manual DNS settings.
- Launch Morph Browser and Ubuntu Touch System Settings through Lomiri’s Wayland server with Mesa EGL.
- Bundle Galculator, Mousepad, Ristretto and Xarchiver in the ARM64 Ubuntu Touch image.
- Publish IPA build 4 and a matching EROFS. Preserve the existing bundle ID and data disk.

## [0.1.1-alpha] — Horizon Hotfix

### Build 3

- Verify VirGL with a GBM/EGL render and buffer swap on the VirtIO GPU. Keep software rendering available.
- Reuse Andarium’s shader cache configuration and lower the adaptive resolution when CPU rendering or emulation is expensive.
- Add a provider-neutral JIT connection workflow. Retain the StikDebug shortcut.
- Use the Horizon app emblem for the Launcher, System Settings and the Plymouth splash.

### Startup and recovery

- Select Mesa EGL in the system compositor and nested Mir session. Reserve TLS for Android compatibility probes in the user session.
- Bound virtual input retries and retain native pointer handling for QEMU tablets.
- Protect existing overlays, isolate ephemeral storage and request a clean systemd shutdown.
- Simplify Home, add recovery actions, boot diagnostics and virtual network status.
- See [validation and remaining limitations](HORIZON-HOTFIX.md).

## [0.1.0-alpha] — Horizon (2026-12-15)

### Identity & Branding
- Officially transitioned project identity from pre-release working name to **Lomirium** (`space.dksocial.lomirium`), **Lomirium OS 0.1.0 Alpha (Horizon)**, hostname `lomirium`, maintained by **DKLabs** — *"Lomirium — Ubuntu Touch on iOS. Free and open source."*
- Integrated official **Horizon** three-slab vector identity (`Branding/Lomirium-Horizon.svg`) with full Dark/OLED, Monochrome (true cutout mask), Transparent, Small, opaque 1024×1024 AppIcon, 3-layer `Horizon.icon`, and `Branding-Preview.png` contact sheet.
- Added idempotent offline persistent branding script (`tools/rootfs/toucharium/apply-branding.sh`) with exclusive 3200×3200 OLED black/purple/orange Horizon wallpaper (`/usr/share/backgrounds/lomirium-horizon-oled.png`), dark `SuruDark` default theme, `#8B5CF6` purple Launcher Home button with Horizon emblem, co-branded System Settings About logos, and OLED Horizon Plymouth boot splash — preserving 100% Ubuntu/UBports APT compatibility and user preference overrides.

### Runtime & Kernel (Kernarium API 58)
- Extended upstream `imxieyi/Kernarium` (`66be6aed`) to `KERNARIUM_RUNTIME_API_VERSION = 58U` adding `linux_boot_flags` (`PERSIST_OVERLAY`, `RECOVERY_MODE`, `SOFTWARE_RENDER`) and Virtio hardware keyboard, mouse, and pointer devices for Linux guests.
- Hardened `tools/rootfs/boot-ramdisk/init` persistent `ext4-persist` mode with `blkid` + `dumpe2fs` (`0xEF53`) ext4 detection, crash-safe `e2fsck`, and offline `resize2fs`, plus pre-mounted `devtmpfs` compatibility (`CONFIG_DEVTMPFS_MOUNT=y`).
- Enabled `CONFIG_SECURITY_APPARMOR=y` in `kernel/mainline-6.18/config/mainline.fragment` alongside Smack (selectively reused under GPL-2.0-or-later from `kobewang126/Kernarium`; full provenance in `UPSTREAM.md`).

### Ubuntu Touch 24.04-2.x RootFS & Upstream Compatibility
- Built verified ARM64 mainline rootfs from Ubuntu `24.04.5 LTS` + UBports `24.04-2.x` (**1,108 packages**): `Lomirium-RootFS-arm64.tar.zst` (587 MiB) and `Lomirium-RootFS-arm64.erofs` (998 MiB, `lz4hc,9`, `fsck.erofs` verified).
- Cross-compiled GPL-2.0-or-later `liblomirium-mir-gpu.so` (`mir_gpu_compat.c`) for UBports Mesa `24.0.9` (verified byte-for-byte ABI SHA-256 match).
- Integrated Mir KMS modeset probe override (`MIR_MESA_KMS_DISABLE_MODESET_PROBE=1`), Mir touchscreen display-wall mapping (`lomirium-input.service`), `repowerd-cli display on` (`lomirium-display.service`), AccountsService locale guard (`lomirium-locale.service`), udev DRM seat tags, and LightDM `ubuntu-touch` session configuration.
- Preserved 9 official OpenStore `.click` packages in build cache for installation on root-capable runners or inside booted guests.

### Native iOS SwiftUI App, CI & Distribution
- Migrated native iOS 26+ SwiftUI app, `LomiriumCore` Swift Package (including backward-compatible `lomiriumVersion` / `touchariumVersion` manifest decoder), tests, and `Lomirium.xcodeproj` (23 Swift files validated against 278 Kernarium C symbols).
- Updated GitHub Actions workflows (`.github/workflows/{build-rootfs,build-ios,release}.yml`), versioned `manifests/rootfs-manifest.json`, and AltStore/SideStore distribution feed (`sideload/lomirium-source.json` & `Distribution/lomirium-source.json`).
