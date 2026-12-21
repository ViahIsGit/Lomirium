> **Zyrium 0.2.0** uses [ztOS and ztMETRO](ZTOS.md). The following material records earlier Ubuntu Touch builds.

# Toucharium Compatibility Matrix

**Toucharium 0.1.0-alpha (Codename: Horizon)** by **DKLabs** (`space.dksocial.toucharium`)

> **Transparency Notice**: This matrix explicitly distinguishes between features **verified live on Linux/QEMU ARM64**, features **implemented in Swift/C++/Xcode for iOS Simulator and physical iOS devices (pending macOS Xcode CI & physical iPhone 16 / iOS 27.3 hardware validation)**, and hardware features **not supported** inside a non-jailbroken iOS sandbox. Unsupported features are never simulated.

---

## 1. Platform & Execution Environment

| Target Environment | Status | Verification Scope |
|---|---|---|
| **ARM64 Ubuntu Touch 24.04-2.x RootFS on Linux (`qemu-system-aarch64`)** | Verified locally (see `TEST-REPORT.md`) | Live boot of `Toucharium-RootFS-arm64.erofs` + `ext4-persist`, systemd, D-Bus, Mir, Lomiri, Mesa `llvmpipe`, Virtio-GPU/input/net, reboot persistence, real framebuffer screenshots |
| **iOS Simulator (Apple Silicon Mac, Xcode 26/27)** | Implemented — CI workflow ready (`build-ios.yml`) | Compiles via macOS GitHub Actions runner (`KRuntime_6_18_4K` Simulator slice + Mesa `llvmpipe` + `TouchariumTests` / `TouchariumUITests`). Not executed on this x86_64 Linux build host. |
| **iPhone 16 — iOS 27.3 (Priority Device, Sideloaded IPA)** | Implemented — Pending physical device test | Built for `iphoneos` ARM64 (`minOSVersion: 26.0`, no jailbreak, no LiveContainer). Requires macOS Xcode CI artifact (`Toucharium-0.1.0-alpha.ipa`) sideloaded via AltStore / SideStore. |
| **iOS 26.0+ Devices (General)** | Minimum target configured (`IPHONEOS_DEPLOYMENT_TARGET = 26.0`) | Uses iOS 26 Liquid Glass (`glassEffect`), standard public memory entitlements (`increased-memory-limit`, `extended-virtual-addressing`). |

---

## 2. Ubuntu Touch Core & Subsystem Compatibility

| Component | Status | Technical Details |
|---|---|---|
| **Linux Kernel** | Real Linux 6.18 UML (iOS) / Ubuntu 6.8 ARM64 (QEMU CI) | 4 KiB guest pages; built-in namespaces, cgroups v1/v2, Virtio-GPU DRM/KMS, Virtio-input, Virtio-blk, Virtio-net, Virtio-snd, Virtio-vsock. |
| **Init & System Services** | Supported (`systemd`, `udev`, `D-Bus`, `accountsservice`, `polkitd`, `repowerd`) | Boot reaches `graphical.target`; unavailable hardware units masked cleanly. |
| **Display Compositor** | Mainline Mir (`mir1-platform-graphics-mesa-kms16` + `lomiri-system-compositor` + `qtmir-qt5-mir1`) | Uses mainline DRM/KMS + Mesa (no Halium/libhybris). |
| **Desktop / Shell** | Original unmodified **Lomiri** (`lomiri`, `lomiri-greeter`, `lightdm`, `ubuntu-touch-session-mir`) | Authentic UBports 24.04-2.x Lomiri shell, launcher, indicators, and app lifecycle. |
| **Input Framework & OSK** | `maliit-framework`, `lomiri-keyboard` (EN/PT/ES/Emoji) + iOS virtual keyboard fallback | Direct 10-point multitouch + `TextGuestMetalView` + API 58 Bluetooth keyboard/mouse/trackpad. |
| **Graphics Acceleration (iOS Device)** | Implemented via Kernarium pipeline (`Virtio-GPU Virgl → virglrenderer → Mesa Zink → KosmicKrisp → Metal 4`) | Requires physical iOS 26+ Metal 4 device; untested on physical iPhone 16 until macOS IPA build is sideloaded. |
| **Software Rendering Fallback** | Supported (`Mesa llvmpipe`) | Automatically selected by `toucharium-device-init` when `/dev/dri/renderD128` is absent, on iOS Simulator, in QEMU TCG, or when user selects Software mode in Display settings (`toucharium.swrender=1`). |
| **Networking** | Supported (User-mode SLiRP + `NetworkManager`) | Works without root or VPN profiles; Ubuntu Touch boots fully offline after installation. |
| **Persistent Storage** | Supported (`UML_BOOT_UPPER=ext4-persist`, `UML_BOOT_GROW=1`) | Writable ext4 overlay persists across reboots with automatic `e2fsck` crash recovery and offline `resize2fs` expansion. |
| **Click Applications & OpenStore** | Supported (`click`, `click-service`, preinstalled OpenStore Clicks) | Preinstalled official arm64/all Clicks from OpenStore; AppArmor confinement requires optional custom kernel built with `toucharium-apparmor.fragment` (unmodified upstream kernel runs Smack/Landlock/Yama/BPF). |

---

## 3. iOS Host Integration Matrix

| Feature | Support Level | Implementation / Honest Limitation |
|---|---|---|
| **Multitouch Touchscreen (10 points)** | Supported | `GuestDisplayView` → `kernarium_runtime_loader_send_touch` / `cancel_touch` → Virtio-input evdev. |
| **Native Gestos & Edge Swipes** | Supported | Direct touch coordinates forwarded to Lomiri edge gestures. |
| **Virtual Keyboard** | Supported | Native Lomiri Maliit OSK inside guest + toggleable iOS keyboard (`TextGuestMetalView` / `LinuxKeyboard`). |
| **Bluetooth Keyboard, Mouse & Trackpad** | Supported (Runtime API 58) | `GuestHardwareInput` → `hardwareKeyboard` / `hardwareMouse` / `hardwarePointer` enabled for Linux guests in `KernariumRuntime.mm`. |
| **Audio Output** | Supported | Kernarium Virtio-Sound (`SND_VIRTIO`) → PulseAudio inside Ubuntu Touch. |
| **Microphone Input** | Optional (On Explicit Permission) | Requests `AVAudioApplication.requestRecordPermission` only when user toggles Microphone on; forwards via `kernarium_runtime_loader_set_microphone`. |
| **Shared Clipboard** | Supported | Bidirectional iOS `UIPasteboard` ↔ Ubuntu Touch (`wl-copy`/`wl-paste`) over `AF_VSOCK` port `5600` (`toucharium-agent`). |
| **Files Import/Export & iOS Files App** | Supported | `UIFileSharingEnabled` + `GuestFilesSheet` over `AF_VSOCK` port `5600` sandboxed to `/home/phablet`. |
| **Portrait, Landscape & Fullscreen** | Supported | Auto-resize guest display + thermal-aware adaptive scaling. |
| **Haptic Feedback** | Supported (Host UI) | `UIImpactFeedbackGenerator` on Toucharium controls; guest `hfd-service` vibrator hardware is not bridged on Linux guests. |
| **JIT Acceleration** | Optional (StikDebug) | Works without JIT via Kernarium's threaded gadget interpreter. Real JIT detection (`debugger_attached`, `jit_matches_prepared`, `prepare_jit`) + `stikdebug://enable-jit` deep link. Not available on iOS Simulator. |
| **Cellular Modem / Telephony / SMS** | **Not Supported** | No baseband exposed to iOS apps; `ofono` & `ModemManager` masked so boot is unaffected. |
| **GPS / GNSS Receiver** | **Not Supported (Linux Guest)** | Upstream Kernarium GNSS device is Android-only; `gpsd` masked in Ubuntu Touch guest. |
| **Camera Passthrough** | **Not Supported (Linux Guest)** | Upstream Kernarium Virtio-camera is Android-only; guest camera apps have no camera device. |
| **Bluetooth Radio Passthrough** | **Not Supported (Linux Guest)** | Upstream BLE controller is Android-only; `bluetooth.service` & `bluebinder` masked. Bluetooth keyboards/mice work via iOS HID → Virtio-input instead. |
| **Biometrics / Fingerprint HAL** | **Not Supported** | `biometryd` masked cleanly. |
