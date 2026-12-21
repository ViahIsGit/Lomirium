# Zyrium 0.2.0 Alpha · Horizon

The [technical report](ZTOS.md) describes the ztOS 0.2.3-BETA-1.3 test setup, the device checks still required and the [ARM64 logs](docs/zyrium/qemu-arm64.txt). Both the [guest build](https://github.com/ViahIsGit/Lomirium/actions/runs/50776840781) and the [iOS build](https://github.com/ViahIsGit/Lomirium/actions/runs/50832050622) passed. The four local Python suites ran 19 tests for distribution metadata, SVG consistency, guest integration, keyboard, persistence and resolver handling. The resolver suite covers the legacy Ubuntu configuration. The ztOS DNS check ran inside the booted VM.

## QEMU framebuffer captures

These are direct captures of the release EROFS with 2 vCPUs, VirtIO input and Mesa llvmpipe. Select a capture to inspect the full 540 × 960 frame.

| Lock | After swipe | Settings | After Escape | After recovery |
|---|---|---|---|---|
| [![Lock screen](docs/zyrium/lock.png)](docs/zyrium/lock.png) | [![ztMETRO Start](docs/zyrium/home.png)](docs/zyrium/home.png) | [![Settings](docs/zyrium/settings.png)](docs/zyrium/settings.png) | [![Start after Escape](docs/zyrium/escape.png)](docs/zyrium/escape.png) | [![Lock after restarting ztMETRO](docs/zyrium/recovery.png)](docs/zyrium/recovery.png) |

## Earlier Ubuntu Touch builds

# Lomirium 0.1.2 Alpha — Horizon

The release image contains 1,128 ARM64 packages. The EROFS passed the GitHub Actions integrity check. The [technical report](HORIZON-HOTFIX.md) records the DNS and GUI launch changes and the earlier boot investigation.

| Test | Result |
|---|---|
| Resolver migration | Five tests passed for the old systemd-resolved stub, a dangling systemd link, a missing resolver, custom servers and custom symlinks. |
| DHCP DNS on QEMU ARM64 | The release EROFS obtained `10.0.2.15` and DNS `10.0.2.3` over virtual Ethernet. `getent ahostsv4 example.com` returned addresses. Direct internet HTTPS was unavailable from the test host and guest. |
| Local HTTP | A guest HTTP request reached a server on the QEMU host through the virtual Ethernet gateway. |
| Settings and Morph on Wayland | In the Weston 13 fixture on QEMU ARM64 with Mesa and llvmpipe, the Settings launcher opened a Wayland surface and submitted buffers after the TLS fix. Morph registered a Wayland window. Both processes stayed alive until the 110-second test limit. The browser request for the test page was not observed. |
| iPhone 16 | Build 4 needs on-device verification of the Lomiri home screen, browser page rendering, Wi-Fi DNS, touch and keyboard, Metal performance, JIT providers, and an orderly shutdown. |

[ARM64 image workflow](https://github.com/ViahIsGit/Lomirium/actions/runs/49784944656) · [ARM64 IPA workflow](https://github.com/ViahIsGit/Lomirium/actions/runs/49786239507)

---

# Lomirium 0.1.0 Alpha (Horizon) — Test & Verification Report

**Build Classification**: **Experimental Alpha** (ARM64 iOS IPA compiled & published; ARM64 userspace/kernel/Mir verified via serial in QEMU; **graphical output on Lomiri NOT yet validated in QEMU or on physical iOS hardware**).
**Target Environment for Next Verification**: Physical iOS ARM64 device (min iOS 26.0, sideloaded IPA, no jailbreak, no LiveContainer).

---

## 1. Environment Separation (Strict Provenance)

| Environment | Status | Scope Verified |
|---|---|---|
| **Linux x86_64 Build Host** | **VERIFIED** | RootFS assembly (1,108 ARM64 packages), EROFS `lz4hc,9` (`fsck.erofs`), `.tar.zst` SHA-256, `mir_gpu_compat.c` ARM64 cross-compile, `validate-ios-project.py` (23 Swift files vs 278 C symbols), `test_boot_ramdisk_persist.py` (5/5), C++20 `KernariumRuntime.h` API 58 syntax/ABI checks. |
| **QEMU ARM64 TCG (`qemu-system-aarch64`)** | **PARTIAL (Serial PASS / Graphics UNVALIDATED)** | Boot 1 serial login, EROFS + persistent ext4 overlay (`UML_BOOT_PERSIST_FORMAT` on Boot 1, `UML_BOOT_PERSIST_CHECK` + `e2fsck` on Boot 2 without reformatting), systemd 255.4, D-Bus, udev, NetworkManager (`enp0s6 10.0.2.15/24`), PulseAudio, repowerd, LightDM 1.30.0 autologin (`phablet` UID 32011), Mir 1.8.2 (`lomiri-system-compositor` `540x960` on Mesa EGL 1.5 / llvmpipe), persistent Lomirium OS branding & new-user inheritance. **QMP framebuffer screenshots showed QEMU placeholder `"Display output is not active."` — graphical rendering is NOT validated.** QEMU graphics testing suspended by user direction to prioritize physical iOS testing on Kernarium's native Metal/KosmicKrisp/Zink backend. |
| **macOS Xcode CI (GitHub Actions)** | **VERIFIED (`49535622038`)** | Compiled Linux 6.18.60 ARM64 Darwin UML kernel (`CONFIG_SECURITY_APPARMOR=y` + BTF), `ios-network`, Apple GPU stack (`MesaEGL`, `MesaGallium`, `KosmicKrisp` Metal 4), `KRuntime_6_18_4K.xcframework`, and `Lomirium.xcodeproj` (`Release`, `-sdk iphoneos`, Xcode 26.6 / `iPhoneOS26.5.sdk`, `arm64`, Bundle ID `space.dksocial.lomirium`). Verified all 4 embedded frameworks inside `Lomirium.app/Frameworks/` and attached unsigned `Lomirium-0.1.0-alpha.ipa` + `SHA256SUMS.ios` to GitHub Release `v0.1.0-alpha`. |
| **iOS Simulator** | **NOT RUN** | Build prioritized physical `iphoneos` ARM64 device target. |
| **Physical iOS Device / Kernarium Runtime** | **PENDING HARDWARE TEST** | Unsigned `Lomirium-0.1.0-alpha.ipa` is live on GitHub Release `v0.1.0-alpha` for sideload signing and real on-device testing. |

---

## 2. Verified Artifacts & Integrity (SHA-256)

| Artifact | Path / URL | Size (bytes) | SHA-256 | Verification |
|---|---|---|---|---|
| Unsigned ARM64 IPA | https://github.com/ViahIsGit/Lomirium/releases/download/v0.1.0-alpha/Lomirium-0.1.0-alpha.ipa | `26821990` | `bd9150100fbd40aaf394c9b1924fe7b45d80265e823e74c84f689936d926af6c` | Built in CI run `49535622038`; `arm64`, `space.dksocial.lomirium`, 4 embedded frameworks verified |
| RootFS EROFS (`lz4hc,9`, 57,487 inodes) | `.build/toucharium-rootfs/Lomirium-RootFS-arm64.erofs` | `1045880832` | `c358ca9677ae99f64b7486e84b5b0f412866dd0b057a3554a73ea42c1bcf1f59` | `fsck.erofs` OK + mounted live in QEMU ARM64 |
| RootFS TAR.ZST | `.build/toucharium-rootfs/Lomirium-RootFS-arm64.tar.zst` | `614868966` | `dd463496f756ae0f3b6ab6d924c7f84a50aa828385b5c1bba2e723027c729f39` | `sha256sum` verified |
| Mesa 24.0.9 ABI match (`libgbm.so.1.0.0`) | Guest `/usr/lib/aarch64-linux-gnu/libgbm.so.1.0.0` | — | `bb2af01ce02c0b007f954f308c2ddd2ceb8b2d5746eda2a10ccd8960996f6756` | Exact match with `kobewang126/Kernarium` shim |
| Mesa 24.0.9 ABI match (`libEGL_mesa.so.0.0.0`) | Guest `/usr/lib/aarch64-linux-gnu/libEGL_mesa.so.0.0.0` | — | `50a68284279be49a203637fcd538d838294f83688efb4b5f134bc17610421e0c` | Exact match with `kobewang126/Kernarium` shim |

---

## 3. Live Guest Telemetry Captured in QEMU ARM64 (Boot 1)

- **Kernel**: `Linux lomirium 6.8.0-155-generic #155-Ubuntu SMP PREEMPT_DYNAMIC aarch64`
- **Memory**: `MemTotal: 2006836 kB`, `MemAvailable: 1642764 kB` (~364 MiB active)
- **Networking**: `enp0s6 UP 10.0.2.15/24` (DHCP via NetworkManager)
- **Display Server (Mir 1.8.2 / `lomiri-system-compositor`)**:
  - Detected `Output 1: Virtual connected, used`, `Current mode 540x960`
  - `GLRenderer: EGL vendor: Mesa Project`, `EGL version: 1.5`, `GL renderer: llvmpipe (LLVM 17.0.6, 128 bits)`, `OpenGL ES 3.2 Mesa 24.0.9`
  - Opened `/run/mir_socket`
- **Persistent Branding Verified Live**:
  - `hostname`: `lomirium`
  - `/etc/os-release`: `PRETTY_NAME="Lomirium OS 0.1.0 Alpha (Horizon)"`, preserving `ID=ubuntu`, `ID_LIKE=debian`, `VERSION_CODENAME=noble`, `UBUNTU_CODENAME=noble`
  - `phablet` GSettings: `light-mode=false`, `background-picture-uri='file:///usr/share/backgrounds/lomirium-horizon-oled.png'`, `home-button-background-color='#8B5CF6'`, `maliit-theme='SuruDark'`
  - New user `brandtest` inherited dark/Horizon defaults and successfully overrode wallpaper via `gsettings set`.
- **Logs Preserved**: `Logs/qemu-boot1-serial.log`, `Logs/qemu-boot2-serial.log`.

---

## 4. Known Limitations & Open Items for Physical iPhone 16 Testing

1. **Graphical output unvalidated**: Lomiri shell visuals have not yet been verified visually; on-device testing with Kernarium's native Metal/KosmicKrisp/Zink backend and `Developer Tools` (`Console & Terminal`, `Graphics & System`, `Export Logs`, `Recovery Mode`) is required.
2. **OpenStore Click apps deferred**: 9 downloaded `.click` packages (`calculator`, `calendar`, `clock`, `filemanager`, `gallery`, `music`, `openstore`, `terminal`, `weather`) are preserved in build cache for later installation inside a compatible environment (`os.setgroups()` limitation in unprivileged userns).
3. **`10_libhybris.json` GLVND ordering**: Present in Ubuntu Touch rootfs ahead of `50_mesa.json`; watch `Developer Tools -> Export Logs` on iPhone 16 if any EGL client probes libhybris before Mesa.
4. **AppArmor preserved**: `CONFIG_SECURITY_APPARMOR=y` is enabled in `kernel/mainline-6.18/config/mainline.fragment` and AppArmor remains enabled in the distributed rootfs (diagnostic `systemd.mask=apparmor.service` was temporary for QEMU TCG only).
5. **Hardware services**: Modem, GPS, NFC, cellular telephony, and camera hardware are unavailable on virtualized iOS guests and non-blocking at boot.
