# Lomirium ARM64 Ubuntu Touch 24.04-2.x Mainline RootFS

This directory builds and tests the real ARM64 **Ubuntu Touch 24.04-2.x** mainline root filesystem booted by **Lomirium by DKLabs** (`space.dksocial.lomirium`).

## Architecture

- **Base**: Official Ubuntu Base `24.04.5` LTS ARM64 (`ports.ubuntu.com`, verified SHA-256).
- **Ubuntu Touch Layer**: Official UBports `24.04-2.x` APT repository (`http://repo.ubports.com/`, pinned at priority 2000), mainline Linux userspace — **zero Halium or Android proprietary blobs**.
- **Display & Shell Stack**: Mir (`mir1-graphics-drivers-desktop`, `mir1-platform-graphics-mesa-kms16`, `mir1-platform-input-evdev7`, `mir-graphics-drivers-desktop`), `lomiri-system-compositor`, `qtmir-qt5-mir1`, `ubuntu-touch-session-mir`, `lomiri`, `lomiri-greeter`, `lightdm`, `lomiri-system-settings`, `maliit-framework`, `lomiri-keyboard`, `morph-browser-qt6`, `ayatana-indicator-*`, `mesa` (Virgl/Zink + LLVMpipe software fallback).
- **Preinstalled OpenStore Click Apps**: Declared in [`clicks.list`](clicks.list) and installed via `click install --root=/usr/share/click/preinstalled`.
- **Virtual Hardware Adaptation (`overlay/`)**:
  - `toucharium-device-init.service`: Initializes `/dev/dri/*` & `/dev/input/*` permissions, tests the VirtIO GPU capability and exercises EGL with GBM before selecting VirGL or llvmpipe, exports `/run/toucharium-graphics.env` and `/run/toucharium-renderer`.
  - `toucharium-agent.service`: Host-guest JSON-RPC daemon listening on `AF_VSOCK` port `5600` (and `/run/toucharium-agent.sock`) for clipboard sync, sandboxed `/home/phablet` file import/export, live diagnostics, and clean shutdown/reboot.
  - Hardware-specific daemons without virtual backing (`ofono`, `ModemManager`, `bluetooth`, `bluebinder`, `gpsd`, `biometryd`, `usb-moded`, `lxc-android-config`, `android-mount`, `waydroid-container`, `hfd-service`, `sensorfw`) are masked so boot never stalls.

## Building

```bash
bash tools/rootfs/toucharium/build-rootfs.sh
```

Outputs in `.build/toucharium-rootfs/`:
- `Toucharium-RootFS-arm64.tar.zst` — compressed archive with normalized ownership/SUID modes (`finalize-tar.py`)
- `Toucharium-RootFS-arm64.erofs` — read-only Zstandard-compressed EROFS disk image booted directly by Kernarium/Toucharium
- `SHA256SUMS.rootfs` — SHA-256 digests
- `installed-packages.tsv` — complete dpkg manifest

## Live QEMU ARM64 Verification

```bash
bash tools/rootfs/toucharium/prepare-qemu-kernel.sh
python3 tools/rootfs/toucharium/test-qemu-boot.py \
  --erofs .build/toucharium-rootfs/Toucharium-RootFS-arm64.erofs \
  --kernel-dir .build/qemu-boot \
  --screenshots-dir Screenshots \
  --report-json .build/qemu-boot-report.json
```

This boots the exact `Toucharium-RootFS-arm64.erofs` with Toucharium's `tools/rootfs/boot-ramdisk/init` (`UML_BOOT_UPPER=ext4-persist`) under `qemu-system-aarch64` with Virtio-GPU, Virtio-tablet, Virtio-keyboard, Virtio-blk, and Virtio-net SLiRP, captures real framebuffer PNG screenshots via QMP `screendump`, and validates persistence across reboot.


### VirGL testing

Add `--virgl` when running `test-qemu-boot.py` with a GL-capable GTK display. The harness uses `virtio-gpu-gl-pci` and records whether the Lomiri session opens. Without the option it exercises the 2D VirtIO GPU. Append `toucharium.swrender=1` to validate explicit software mode with a 3D device. The console and `/run/lomirium-egl-probe.log` identify the renderer. On iPhone, the host side is the shared Kernarium Zink/KosmicKrisp renderer documented in [Apple graphics support](../../../docs/graphics.md).

`branding/launcher-logo.svg` follows `Branding/Lomirium-Horizon-Small.svg`. The light and dark About logos and Plymouth use the same Horizon emblem. The wallpaper, launcher accent and SuruDark settings are part of the guest’s branding defaults.

Lomiri keeps its on-screen keyboard available with the virtual hardware
keyboard present. An existing persistent home receives this setting once at
shell startup, after which changes made by the user persist.


The [Ember drawer](ember/README.md) provides a QML adaptation of the supplied
EmberLauncher design, backed by Lomiri's installed application model. The
rootfs builder installs it with a checked stock-shell backup for restoration.


CI publishes the importable EROFS image in `lomirium-rootfs-erofs` with
maximum ZIP compression. The TAR.ZST inspection archive is published in
`lomirium-rootfs-archive`. Local import uses the extracted `.erofs` image.
