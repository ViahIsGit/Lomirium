# Ubuntu Touch Mainline Porting Guide for Toucharium

This document details how **Toucharium (Horizon 0.1.0-alpha)** adapts **Ubuntu Touch 24.04-2.x** to run on mainline Linux inside the **Kernarium** runtime on iOS (and QEMU ARM64 during Linux CI testing) without Halium, Android blobs, or LineageOS images.

## 1. Upstream Base & Design Philosophy

- **Kernarium Runtime Base**: Upstream commit `66be6aed2249be376ee43760ae4b54e72cc95b9e`.
- **Guest Kernel on iOS**: Linux `6.18.60` User-Mode Linux (`KRuntime_6_18_4K.framework`) compiled as native ARM64 Mach-O `__TEXT,__uml_elf`, using 4 KiB guest pages inside Apple's 16 KiB host pages.
- **ARM64 Userspace Execution**: Kernarium's threaded gadget interpreter (works without JIT or jailbreak) with optional JIT acceleration via StikDebug (`prepare_jit` / `jit_matches_prepared`).
- **Ubuntu Touch Userspace**: Official Ubuntu `24.04.5` LTS ARM64 base + official UBports `24.04-2.x` mainline APT repository (`http://repo.ubports.com/`). No Halium (`lxc-android-config`, `libhybris`, Android binder HALs) is required.

---

## 2. Kernel Feature Compatibility Audit (`mainline-6.18` UML)

Audited directly against [`kernel/common/config/darwin-uml.fragment`](kernel/common/config/darwin-uml.fragment) and [`kernel/mainline-6.18/config/mainline.fragment`](kernel/mainline-6.18/config/mainline.fragment):

| Subsystem | Kernel Config Status | Notes for Ubuntu Touch |
|---|---|---|
| **Namespaces** | Built-in (`USER_NS`, `PID_NS`, `NET_NS`, `IPC_NS`, `UTS_NS`, `TIME_NS`, `CGROUP_NS`) | Full systemd sandboxing & user namespaces supported. |
| **Cgroups v1 & v2** | Built-in (`CGROUPS`, `MEMCG`, `PIDS`, `FREEZER`, `BPF`, `CGROUP_DEVICE`) | systemd unified cgroup v2 hierarchy mounts cleanly. |
| **DRM / Virtio-GPU** | Built-in (`DRM`, `DRM_VIRTIO_GPU`, `DRM_VIRTIO_GPU_KMS`, `DRM_FBDEV_EMULATION`) | Exposes `/dev/dri/card0` (and `renderD128` when 3D Virgl/Venus is active) for Mir Mesa KMS + Mesa EGL/GLES2. |
| **Shared Memory** | Built-in (`TMPFS_XATTR`, `TMPFS_POSIX_ACL`, `SYSVIPC`, `MEMFD_CREATE`) | Required by Wayland/Mir `wl_shm` buffers, PulseAudio, and Qt. |
| **Unix Sockets & vsock** | Built-in (`UNIX`, `VIRTIO_VSOCKETS`) | Powers D-Bus, Mir/Wayland sockets, and `toucharium-agent` on `AF_VSOCK` port `5600`. |
| **Input Devices** | Built-in (`INPUT_EVDEV`, `INPUT_UINPUT`, `VIRTIO_INPUT`) | 10-point multitouch touchscreen + virtual keyboard + (API 58) hardware keyboard, mouse, and absolute pointer. |
| **Virtual Terminals** | Built-in (`VT`, `TTY`, `tty0`–`tty63`, `ttyS0`) | LightDM binds VT7; serial console runs on `ttyS0` (Kernarium) / `ttyAMA0` (QEMU). |
| **systemd Requirements** | Built-in (`DEVTMPFS`, `AUTOFS_FS`, `FANOTIFY`, `EPOLL`, `SIGNALFD`, `TIMERFD`) | Full `systemd` PID 1 + `udev` + `logind` boot cleanly. |
| **AppArmor vs Smack** | Upstream `mainline.fragment` enables **Smack** (`CONFIG_SECURITY_SMACK=y`, `CONFIG_LSM="landlock,lockdown,yama,loadpin,safesetid,smack,ipe,bpf"`) | Linux exclusive LSM slots prevent enabling both Smack and AppArmor simultaneously without rebuilding the kernel. Toucharium preserves all upstream LSMs intact (never disables security globally) and provides an optional [`kernel/mainline-6.18/config/toucharium-apparmor.fragment`](kernel/mainline-6.18/config/toucharium-apparmor.fragment) for AppArmor-enabled custom kernel builds. On unmodified upstream `KRuntime_6_18_4K`, Ubuntu Touch userspace degrades `aa-exec`/Click confinement cleanly without stalling boot. |

---

## 3. Runtime Extensions Added for Toucharium (API 57 → API 58)

1. **Persistent ext4 Overlay (`UML_BOOT_UPPER=ext4-persist`)**:
   - Upstream Kernarium's Linux runtime (`Kernarium/Runtime/KernariumRuntime.mm`) formatted `/dev/ubdb` via `mkfs.ext4 -F` on every boot (`UML_BOOT_UPPER=ext4`), erasing all guest modifications.
   - Toucharium added `UML_BOOT_UPPER=ext4-persist` to [`tools/rootfs/boot-ramdisk/init`](tools/rootfs/boot-ramdisk/init):
     - Formats `/dev/ubdb` **once** on first boot (`UML_BOOT_PERSIST_FORMAT`).
     - On subsequent boots, verifies filesystem integrity with `e2fsck -p` (falling back to `-y` on unclean crash recovery) (`UML_BOOT_PERSIST_CHECK`).
     - When `UML_BOOT_GROW=1` and the host safely grew `userdata.ext4`, runs offline `resize2fs` automatically before mounting the overlay.
   - Upstream `UML_BOOT_UPPER=ext4`, `tmpfs`, and `none` modes remain 100% unchanged.
2. **Linux Boot Flags (`kernarium_runtime_boot.linux_boot_flags`, API 58)**:
   - `KERNARIUM_RUNTIME_LINUX_PERSIST_OVERLAY` (`1 << 0`): selects `ext4-persist` + `UML_BOOT_GROW=1`.
   - `KERNARIUM_RUNTIME_LINUX_RECOVERY_MODE` (`1 << 1`): boots `systemd.unit=rescue.target`.
   - `KERNARIUM_RUNTIME_LINUX_SOFTWARE_RENDER` (`1 << 2`): passes `toucharium.swrender=1` so the guest selects Mesa `llvmpipe`.
3. **Linux Hardware Input Support**:
   - Enabled `hardwareKeyboard`, `hardwareMouse`, `hardwarePointer`, `hardwareInput`, and `ActiveHardwareInputRun` in `KernariumRuntime.mm` for Linux guests (previously compiled only under `#if KERNARIUM_RUNTIME_ANDROID_GUEST`), enabling Bluetooth keyboard, mouse, and trackpad forwarding via `GuestHardwareInput`.

---

## 4. Graphics Pipeline Adaptation (Mir + Lomiri + Mesa)

Andarium's Android SurfaceFlinger/HWComposer stack is **not** compatible with Ubuntu Touch's Mir/Lomiri compositor. Toucharium adapts the mainline Linux DRM/KMS path:

- **Physical iOS Device (Hardware Accelerated)**:
  `Lomiri (Qt5/Qt6 + QtMir) → Mir (mesa-kms / gbm-kms) → Guest Mesa EGL/GLES2 (virgl) → Linux Virtio-GPU DRM/KMS → vhost-user → virglrenderer → Mesa Zink (Vulkan) → KosmicKrisp (Metal 4) → MTKView`
- **Fallback / iOS Simulator / QEMU TCG (Software Rendering)**:
  `Lomiri → Mir (mesa-kms / gbm-kms) → Guest Mesa EGL/GLES2 (llvmpipe) → Virtio-GPU DRM dumb/fb buffers → MTKView / QEMU display`
- **Automatic Backend Selection (`toucharium-device-init`)**:
  At boot before LightDM starts, `/usr/local/libexec/toucharium-device-init` checks `/proc/cmdline` (`toucharium.swrender=1`) and `/dev/dri/renderD128` availability. When 3D render nodes are absent or software mode is requested, it writes `LIBGL_ALWAYS_SOFTWARE=1` and `GALLIUM_DRIVER=llvmpipe` into `/run/toucharium-graphics.env` (sourced by LightDM and Lomiri user sessions) and records the active renderer in `/run/toucharium-renderer`.

---

## 5. Virtual Hardware & Service Adaptation

Ubuntu Touch targets mobile phones with modems, GPS receivers, Android camera HALs, and vibration hardware. Inside a virtualized iOS sandbox, these physical devices do not exist. To prevent boot stalls or systemd degradation:

- **Masked hardware-only units**: `ofono.service`, `ModemManager.service`, `bluetooth.service`, `bluebinder.service`, `gpsd.service`, `gpsd.socket`, `biometryd.service`, `usb-moded.service`, `lxc-android-config.service`, `android-mount.service`, `waydroid-container.service`, `hfd-service.service`, `sensorfw.service`, `NetworkManager-wait-online.service`, `systemd-networkd-wait-online.service`.
- **DeviceInfo profile**: `/etc/deviceinfo/devices/toucharium.yaml` & `default.yaml` declare `DeviceType: phone`, `GridUnit: 24`, `SupportedOrientations: [Portrait, Landscape, InvertedLandscape]`, `MirServer: mir1` / mainline KMS settings.
- **Networking**: `/lib/netplan/01-network-manager-all.yaml` hands Virtio-Net Ethernet (`eth0` / `enp*`) over Kernarium's user-mode SLiRP stack to `NetworkManager`, enabling full offline boot and seamless online access without root or VPN profiles.
- **Input Rules**: `/etc/udev/rules.d/59-toucharium-input.rules` tags Virtio touchscreen/tablet, keyboard, and pointer devices for `libinput` and grants `input` group permissions.
