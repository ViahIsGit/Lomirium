> **Zyrium 0.2.0** uses [ztOS and ztMETRO](ZTOS.md). The following material records earlier Ubuntu Touch builds.

# Ubuntu Touch Porting Notes (`PORTING.md`)

**Lomirium OS 0.1.0 Alpha (Horizon)** runs mainline ARM64 Ubuntu Touch (`24.04-2.x` on Ubuntu `24.04.5 LTS` Noble) without Halium, Android proprietary blobs, or LineageOS vendor partitions.

---

## 1. Architecture Stack

```
Lomirium.app (Native SwiftUI, iOS 26+, space.dksocial.lomirium)
├── Virtual Machine Manager & Setup Wizard (SHA-256 + EROFS + ext4-persist)
├── Kernarium Runtime (GPL-2.0-or-later, API 58)
│   ├── ARM64 User-Mode Linux (mainline 6.18 + AppArmor enabled)
│   ├── Interpreter (default, no JIT required) & Optional JIT (StikDebug)
│   ├── Virtio-GPU (Metal / KosmicKrisp / Vulkan / Zink / Mesa + llvmpipe fallback)
│   ├── Virtio-blk (RO EROFS /dev/ubda + RW persistent ext4 /dev/ubdb)
│   ├── Virtio-input (Multitouch, hardware keyboard, mouse, trackpad)
│   ├── Audio & SLiRP User Networking
└── Lomirium OS Guest (Ubuntu Touch 24.04-2.x ARM64, 1,108 packages)
    ├── systemd + D-Bus + udev + NetworkManager + polkit + upower
    ├── LightDM (type=unity, user-session=ubuntu-touch, lsc-wrapper)
    ├── Mir 1.8.3 / 2.20.2 + Mesa 24.0.9 + liblomirium-mir-gpu.so (GPL-2.0)
    ├── Qt 5 / Qt 6 + QtMir + Lomiri Shell & Greeter + Maliit OSK
    └── Persistent Lomirium OS Branding Layer (apply-branding.sh)
```

---

## 2. Key Technical Porting Adaptations

### 2.1 Mainline Kernel & Security Subsystems
- **AppArmor**: Enabled via `CONFIG_SECURITY_APPARMOR=y` in `kernel/mainline-6.18/config/mainline.fragment` (selectively reused from `kobewang126/Kernarium`, GPL-2.0-or-later) while keeping Smack default for generic Linux guests; Ubuntu Touch selects AppArmor via `lsm=` at boot. Custom Virtio-GPU uevent read rule installed at `/usr/share/apparmor/hardware/graphics.d/lomirium-virtio`.
- **Namespaces, Cgroups, Shared Memory, Unix Sockets**: Supported by mainline Linux 6.18 UML / 6.8 QEMU kernels; systemd boots cleanly with `dbus-user-session`, `systemd-logind`, and `polkitd`.
- **Persistent Overlay (`UML_BOOT_UPPER=ext4-persist`)**: Implemented in `tools/rootfs/boot-ramdisk/init`. Detects existing ext4 partitions using both `blkid` and `dumpe2fs -h` (`0xEF53` superblock magic) to prevent accidental re-formatting after unclean power cuts, runs `e2fsck -p` (falling back to `-y` when status ≥ 4), and supports offline `resize2fs` (`UML_BOOT_GROW=1`).

### 2.2 Graphics Pipeline (Mir + Mesa 24.0.9 + Virtio-GPU + LLVMpipe Fallback)
- **Mir KMS Modeset Probe**: `/etc/default/lsc-wrapper.d/90-lomirium.conf` sets `MIR_MESA_KMS_DISABLE_MODESET_PROBE=1` (adapted from `kobewang126/Kernarium`, GPL-2.0-or-later) so `lomiri-system-compositor` initializes cleanly on virtual Virtio-GPU DRM/KMS connectors (`/dev/dri/card0`).
- **Mir GBM Image Validation Shim (`liblomirium-mir-gpu.so`)**: Cross-compiled for ARM64 from GPL-2.0-or-later `tools/rootfs/toucharium/gpu-compat/mir_gpu_compat.c` (adapted from `kobewang126/Kernarium/tools/rootfs/ubuntu-touch/gpu-compat/gpu_compat.cpp`). Verified 100% byte-for-byte ABI match against UBports `24.04-2.x` `libgbm.so.1.0.0` (`bb2af01c...`) and `libEGL_mesa.so.0.0.0` (`50a68284...`). Self-guarding and preloaded into Lomiri shell/greeter user units.
- **Software Rendering Fallback**: `toucharium-device-init` checks `/proc/cmdline` (`toucharium.swrender=1`) and `/dev/dri/renderD128` at early boot, writing `/run/toucharium-graphics.env` (`LIBGL_ALWAYS_SOFTWARE=1`, `GALLIUM_DRIVER=llvmpipe`, `MESA_LOADER_DRIVER_OVERRIDE=kms_swrast`) when hardware Virgl/KosmicKrisp acceleration is unavailable or disabled.
- **Seat & Device Permissions**: `/etc/udev/rules.d/70-lomirium-virtual-devices.rules` tags `/dev/dri/card*` with `TAG+="uaccess", TAG+="seat"` and grants `video`/`render`/`input` group access.

### 2.3 Virtual Touchscreen, Display & Hardware Service Adaptation
- **Mir Display-Wall Touch Mapping**: `lomirium-input.service` runs `/usr/libexec/lomirium-configure-input` (adapted from `kobewang126/Kernarium`, GPL-2.0-or-later) against both `/run/mir_socket` and `/run/user/32011/mir_socket_trusted`, mapping `"Kernarium Touchscreen"`, `"QEMU Virtio Tablet"`, and `"Virtio Tablet"` to display-wall mode (`1`).
- **Display Wake**: `lomirium-display.service` executes `/usr/sbin/repowerd-cli display on` while `keep-display-on-during-boot.service` (which blocked `graphical.target` for 300s) is masked.
- **Absent Physical Hardware**: `ofono`, `ModemManager`, `bluetooth`, `bluebinder`, `gpsd`, `biometryd`, `usb-moded`, `lxc-android-config`, `android-mount`, `waydroid-container`, `hfd-service`, and `sensorfw` are masked cleanly so boot never stalls waiting for non-existent cellular/GPS/modem hardware.
- **LightDM Session Alignment**: `/etc/lightdm/lightdm.conf.d/90-phablet.conf` sets `autologin-user=phablet`, `user-session=ubuntu-touch`, and `greeter-session=lomiri-greeter` matching UBports `52-ubuntu-touch.conf`, with `/etc/X11/default-display-manager` set to `/usr/sbin/lightdm`.
- **AccountsService Locale Guard**: `lomirium-locale.service` ensures `LANG=C.UTF-8` exists before `accounts-daemon.service` starts so first-session language calls never stall.

### 2.4 Persistent Lomirium OS Branding (`apply-branding.sh`)
- Configured strictly through **non-locked defaults** (`90_lomirium-branding.gschema.override`, `/etc/dconf/db/local.d/10-lomirium-branding` with `user-db:user` first, `/etc/skel/.config/{lomiri-ui-toolkit,ubuntu-ui-toolkit}/theme.ini`, and `/etc/xdg/`).
- Applied automatically to all new installations and newly created users, works 100% offline, never overwrites personal user preferences on updates, and preserves `ID=ubuntu`, `ID_LIKE=debian`, `VERSION_CODENAME=noble`, `UBUNTU_CODENAME=noble`, `DISTRIB_ID=Ubuntu`, `DISTRIB_RELEASE=24.04`, and `DISTRIB_CODENAME=noble` for 100% Ubuntu/UBports APT compatibility.
- **OpenStore Click Packages**: 9 official Click packages (`calculator`, `calendar`, `clock`, `filemanager`, `gallery`, `music`, `openstore`, `terminal`, `weather`) are downloaded and archived in `.build/toucharium-rootfs/cache/clicks/`. Their installation inside unprivileged user namespaces hits `os.setgroups()` `PermissionError`; installation is intentionally deferred to a root-capable CI runner or booted guest (`pkcon install-local`) without blocking the core system boot.
