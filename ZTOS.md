# Zyrium 0.2.0 Alpha · Horizon

DKLabs renamed the iOS app and Xcode target to Zyrium. The repository URL and bundle identifier `space.dksocial.lomirium` remain stable. The [SVG mark](Branding/Zyrium-Mark.svg) has editable paths and gradients. SwiftUI uses its vector asset and the Icon Composer source uses the same SVG. Xcode compiles the device-specific icon. The [Horizon wallpaper](Branding/Zyrium-Horizon.png) is separate from the mark.

## What boots

The loader verifies the [ztOS ARM64 QEMU release](https://github.com/Zerone-Laboratories/ztOS/releases/tag/v0.2.3-BETA-1.3) against SHA-256 `c9a8adfb6c088f602106101664683f62a069c7edaadd8c6d901aeca15fcf82a6`. The [conversion script](tools/rootfs/ztos/build.sh) uses the `ztos-root` partition in a private copy, drops EFI and VM kernel files and removes physical mounts from fstab. Kernarium provides the kernel, virtual hardware and initramfs. The guest keeps Arch Linux ARM, pacman, greetd, ztMETRO, Wayland and the upstream apps. The host keeps the interpreter, optional JIT, existing GPU bridge, keyboard, clipboard, file sharing, diagnostics and backup controls. See [upstream source and licensing](UPSTREAM.md).

The [guest configuration](tools/rootfs/ztos/configure.sh) disables SSH, the whole-disk updater, automatic Android downloads and guest sleep. The upstream local account is `zerone` with initial password `toor`. Users should run `passwd` after setup.

## Installation and rollback

The app filters its [own catalog](manifests/ztos-manifest.json) for ARM64 ztOS EROFS downloads, verifies SHA-256 and checks the `ZYRIUM_ZTOS` volume label. Local imports rely on the label and filesystem header for compatibility. Check their digest separately before import.

The new app stores downloads, state, backups and the persistent disk in `Library/Zyrium-ztOS`. It leaves `Library/Lomirium` alone. The existing initramfs initializes only explicitly marked new disks. It checks previously formatted ext4 volumes before mounting. A clean shutdown syncs the backing store without trying to remount overlayfs as a physical phone partition.

Back up and export files before updating. Reinstalling 0.1.3 in the same signed app container allows rollback if iOS keeps that container. Deleting the app may remove both systems. Personal files, installed packages and settings are never merged across the distributions.

## Boot and recovery fixes

- The first QEMU boot reached a real EGL failure. The session could not open `/dev/dri/renderD128` after the inherited device initialization tightened the permissions. wlroots opens this node even with software rendering. The image build adds zerone to render and verifies membership. We kept the normal seat permissions.
- The guest checks VirtIO 3D and attempts a GBM/EGL swap before selecting VirGL. ztMETRO uses GLES2 with Mesa llvmpipe and two worker threads when needed. The shell scales to the preferred DRM mode. Developer Tools restarts the combined shell and compositor via greetd.
- There is no Samsung SSP in this virtual machine. The guest uses coru's per-boot stop flag to avoid a spurious phone recovery dialog. SSH and the unattended Waydroid download are disabled.
- NetworkManager obtains DHCP and DNS on virtual Ethernet. The system uses its live resolver file. The unused systemd-resolved sockets follow the disabled service. Actual iPhone traffic uses the host connection.
- The guest agent targets zerone, uses the current Wayland socket, and executes file requests under the session UID. File access is limited to the guest home. Logs include the current journal and the ztMETRO log, with a warning about earlier sessions.

## Evidence and limits

The [ARM64 image build](https://github.com/ViahIsGit/Lomirium/actions/runs/50776840781) verified the source digest, the AArch64 ELF, the ext4 partition identity and the compressed EROFS data. The package inventory contains 577 entries. The release contains both hashes in `SHA256SUMS.rootfs`.

The [Linux and macOS build](https://github.com/ViahIsGit/Lomirium/actions/runs/50832050622) passed the C interface, asset, boot ramdisk and Swift tests. We downloaded the IPA and checked the release SHA-256, ZIP integrity, ARM64 executable, Horizon icon declaration, embedded catalog and runtime frameworks. Build 6 has no provisioning profile. Sign it for the device before installing.

### ARM64 guest tests

We downloaded the same EROFS attached to the release, checked SHA-256 `4db578b6df9d10c5372de5674321234726eb8bde482ba62048d89438b1d3fea1` and booted it read-only. QEMU used TCG, the ARM64 virt machine, Debian Linux 6.12.117, 3072 MiB, 540 × 960, VirtIO GPU, VirtIO MultiTouch, a virtual keyboard and user-mode networking. The test ramdisk loaded the kernel modules before running the [project init script](tools/rootfs/boot-ramdisk/init) byte for byte. It installed a temporary systemd test unit to exercise the guest agent through its Unix socket, print service and session logs, sync and power off. The graphical fixes came from the release EROFS.

- On a new 1 GiB test disk the init script recognized the new-disk marker and created ext4. With two vCPUs and no 3D capability, ztMETRO reported OpenGL ES 3.2 on Mesa llvmpipe, six tiles on Wayland and a completed splash transition.
- The QEMU monitor sent a single contact swipe from 47%, 85% to 47%, 10% of the display. A tap at 18%, 14% opened Settings. A keyboard Escape event returned to Start. The [framebuffer captures](TEST-REPORT.md) show the results.
- The guest agent accepted a software recovery request. The ztMETRO PID changed from 456 to 916, the compositor reported six tiles again and a new lock screen appeared. The virtual machine stayed up.
- DHCP supplied the guest address, gateway and DNS server. The resolver returned addresses for `example.com`. An HTTP request reached the QEMU host. The guest sees Ethernet, so Wi-Fi can read “off” in Settings while the network works. These checks cover DNS and local HTTP. Browser navigation and public HTTPS remain unverified.
- The agent wrote and read a seven-byte file in the guest Documents directory and refused to read a path outside the home directory. After a normal poweroff we reused the disk with four vCPUs. The boot log reported `UML_BOOT_PERSIST_CHECK`, the file still contained `Horizon`, and offline `e2fsck -fn` completed all five passes without errors after both shutdowns.

In a separate two-vCPU boot with VirtIO 3D enabled, both the EGL probe and ztMETRO selected `virgl (LLVMPIPE (LLVM 19.1.7, 256 bits))`. With OpenGL ES 3.2 the first frame appeared 43.159 s after kernel boot. ztMETRO reported six tiles and dismissed its splash. QEMU forwarded the 3D commands to software rendering on the Linux host. This verifies the VirGL path. It cannot quantify acceleration from the iPhone GPU.

**Software fallback boots**

| vCPUs | Disk | First ztMETRO frame since kernel boot | Result |
|---|---|---|---|
| 1 | New | 108.289 s | Splash removed. Two libseat pings to logind timed out. |
| 2 | New | 58.390 s | Splash removed. Settings, Escape and software recovery passed. |
| 4 | Reused | 81.314 s | Splash removed. Two libseat pings timed out. A timer interrupt took 14.9 ms. |
| 6 | New | 111.586 s | Splash removed. A timer interrupt took 66.7 ms. |

Each software test reached the Wayland session, reported zero failed systemd units at the check and logged a kernel poweroff. No RCU stall appeared during these runs. The libseat timeouts were nonfatal and the timer messages remain visible. The cause of the iPhone stalls is still open.

See [selected boot logs and disk checks](docs/zyrium/qemu-arm64.txt) for the measured results. The host had two CPU cores available and some tests overlapped. These short boots do not measure sustained performance.

### iPhone validation

QEMU uses a different CPU engine and kernel. Physical testing is required for the iOS interpreter and optional JIT, Metal / VirGL performance, backgrounding, touch and keyboard forwarding, battery usage, iOS network changes, clean shutdown through the host and upgrades with the user's signing identity. The console and settings remain available for these tests.
