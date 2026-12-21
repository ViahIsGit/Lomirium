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

The QEMU tests used Linux 6.12.117 arm64, TCG, 3072 MiB, 540 × 960, VirtIO GPU, VirtIO input, user-mode networking and a test-only systemd unit. Initial tests on a candidate with the fixes supplied through the test ramdisk reached ztMETRO on Wayland, resolved example.com, fetched a local HTTP response, saved and recovered a user file across a restart, and shut down. A four-vCPU test used VirtIO MultiTouch to swipe the lock screen, tap Settings and return with the keyboard Escape key. The development overlay passed a read-only ext4 check after shutdown.

QEMU does not exercise the iPhone runtime. Physical testing is required for the iOS interpreter and optional JIT, Metal / VirGL performance, backgrounding, touch and keyboard forwarding, battery usage and upgrades with the user's signing identity. The console and settings remain available for these tests.
