#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-or-later
#
# Prepares an official Ubuntu 24.04 ARM64 Linux kernel + initramfs in .build/qemu-boot/
# to boot-test Toucharium-RootFS-arm64.erofs with persistent ext4 overlay (ext4-persist)
# under qemu-system-aarch64 (Virtio-GPU, Virtio-blk, Virtio-input, Virtio-net).
#
# This kernel is used strictly for Linux/QEMU automated verification; on iOS,
# Toucharium runs Kernarium's embedded Linux 6.18 UML kernel (KRuntime_6_18_4K).

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
QEMU_DIR="${QEMU_DIR:-$REPO_ROOT/.build/qemu-boot}"
ROOTFS_WORK="${ROOTFS_WORK:-$REPO_ROOT/.build/toucharium-rootfs/work/rootfs}"

mkdir -p "$QEMU_DIR/debs" "$QEMU_DIR/extract" "$QEMU_DIR/initrd"

if [ -f "$QEMU_DIR/Image" ] && [ -f "$QEMU_DIR/initrd.cpio.gz" ] && [ "${FORCE_REBUILD:-0}" != "1" ]; then
    echo "QEMU ARM64 kernel & initrd already prepared in $QEMU_DIR"
    ls -lh "$QEMU_DIR/Image" "$QEMU_DIR/initrd.cpio.gz"
    exit 0
fi

echo "=== Fetching latest Ubuntu 24.04 ARM64 linux-image-generic + busybox-static ==="
python3 - "$QEMU_DIR/debs" <<'PYEOF'
import gzip, pathlib, re, sys, urllib.request

out_dir = pathlib.Path(sys.argv[1])
BASE = "http://ports.ubuntu.com/ubuntu-ports"
URLS = [
    f"{BASE}/dists/noble-updates/main/binary-arm64/Packages.gz",
    f"{BASE}/dists/noble/main/binary-arm64/Packages.gz",
    f"{BASE}/dists/noble/universe/binary-arm64/Packages.gz",
]

wanted = {}
def parse_packages(raw_bytes):
    text = gzip.decompress(raw_bytes).decode("utf-8", errors="replace")
    for stanza in text.split("\n\n"):
        pkg = ver = fn = dep = None
        for line in stanza.splitlines():
            if line.startswith("Package: "): pkg = line[9:].strip()
            elif line.startswith("Version: "): ver = line[9:].strip()
            elif line.startswith("Filename: "): fn = line[10:].strip()
            elif line.startswith("Depends: "): dep = line[9:].strip()
        if pkg and fn:
            yield pkg, ver, fn, dep or ""

all_pkgs = {}
for url in URLS:
    print(f"Fetching index: {url}")
    req = urllib.request.Request(url, headers={"User-Agent": "Toucharium-QEMU-Prep/0.1"})
    with urllib.request.urlopen(req, timeout=60) as resp:
        raw = resp.read()
    for pkg, ver, fn, dep in parse_packages(raw):
        if pkg not in all_pkgs:
            all_pkgs[pkg] = (ver, fn, dep)

# Resolve concrete linux-image-6.8.0-*-generic from linux-image-virtual
virt_dep = all_pkgs["linux-image-virtual"][2]
m = re.search(r"(linux-image-[0-9]+\.[0-9]+\.[0-9]+-[0-9]+-generic)", virt_dep)
assert m, f"Could not resolve concrete generic kernel from: {virt_dep}"
img_pkg = m.group(1)
kver = img_pkg.replace("linux-image-", "")
mod_pkg = f"linux-modules-{kver}"
extra_pkg = f"linux-modules-extra-{kver}"

# Also fetch kmod / busybox-static for initrd
pkgs_to_fetch = [img_pkg, mod_pkg, "busybox-static"]
if extra_pkg in all_pkgs:
    pkgs_to_fetch.append(extra_pkg)

for name in pkgs_to_fetch:
    if name not in all_pkgs:
        print(f"WARN: package {name} not found in index")
        continue
    ver, fn, _ = all_pkgs[name]
    dest = out_dir / pathlib.Path(fn).name
    if not dest.exists():
        dl_url = f"{BASE}/{fn}"
        print(f"Downloading {name} ({ver}) -> {dest.name}...")
        urllib.request.urlretrieve(dl_url, dest)
    else:
        print(f"Cached {dest.name}")

(out_dir / "kernel-version.txt").write_text(kver + "\n")
PYEOF

KVER="$(cat "$QEMU_DIR/debs/kernel-version.txt")"
echo "Kernel version: $KVER"

rm -rf "$QEMU_DIR/extract" "$QEMU_DIR/initrd"
mkdir -p "$QEMU_DIR/extract" "$QEMU_DIR/initrd"

for deb in "$QEMU_DIR/debs"/*.deb; do
    dpkg-deb -x "$deb" "$QEMU_DIR/extract"
done

VMLINUZ="$(find "$QEMU_DIR/extract/boot" -maxdepth 1 -name 'vmlinuz-*' | head -n 1)"
test -f "$VMLINUZ"
# Ubuntu arm64 vmlinuz is gzip-compressed Image; decompress if gzip magic present
if file "$VMLINUZ" | grep -qi gzip; then
    gzip -dc "$VMLINUZ" > "$QEMU_DIR/Image"
else
    cp "$VMLINUZ" "$QEMU_DIR/Image"
fi

# Build minimal ARM64 initrd using BusyBox + e2fsprogs from rootfs (or host debs) + Toucharium boot-ramdisk/init
IRD="$QEMU_DIR/initrd"
mkdir -p "$IRD/bin" "$IRD/sbin" "$IRD/usr/bin" "$IRD/usr/sbin" "$IRD/lib" "$IRD/etc" "$IRD/dev" "$IRD/proc" "$IRD/sys" "$IRD/newroot" "$IRD/lib/modules"

BUSYBOX_BIN="$QEMU_DIR/extract/usr/bin/busybox"
[ -f "$BUSYBOX_BIN" ] || BUSYBOX_BIN="$QEMU_DIR/extract/bin/busybox"
cp "$BUSYBOX_BIN" "$IRD/bin/busybox"
chmod 0755 "$IRD/bin/busybox"
for cmd in sh ash mount umount mkdir mknod sleep switch_root echo cat grep sed awk cut head tail ls cp mv rm ln chmod chown sync modprobe insmod blkid dmesg ps ip; do
    ln -sf /bin/busybox "$IRD/bin/$cmd"
done
for cmd in modprobe insmod switch_root blkid; do
    ln -sf /bin/busybox "$IRD/sbin/$cmd"
done

# Copy kernel modules needed for Virtio-blk, EROFS, overlayfs, ext4, Virtio-GPU, Virtio-input, Virtio-net
if [ -d "$QEMU_DIR/extract/lib/modules/$KVER" ]; then
    cp -a "$QEMU_DIR/extract/lib/modules/$KVER" "$IRD/lib/modules/"
elif [ -d "$QEMU_DIR/extract/usr/lib/modules/$KVER" ]; then
    cp -a "$QEMU_DIR/extract/usr/lib/modules/$KVER" "$IRD/lib/modules/"
fi
# Generate modules.dep if depmod is available
if command -v depmod >/dev/null 2>&1; then
    depmod -b "$IRD" "$KVER" 2>/dev/null || true
fi

# Copy e2fsprogs binaries + shared libs from built ARM64 rootfs so UML_BOOT_UPPER=ext4-persist
# exercises REAL mkfs.ext4, e2fsck, dumpe2fs, resize2fs, and blkid!
if [ -d "$ROOTFS_WORK" ]; then
    for bin in mkfs.ext4 e2fsck dumpe2fs resize2fs blkid; do
        src=""
        for d in sbin usr/sbin bin usr/bin; do
            if [ -f "$ROOTFS_WORK/$d/$bin" ]; then src="$ROOTFS_WORK/$d/$bin"; break; fi
        done
        if [ -n "$src" ]; then
            rm -f "$IRD/sbin/$bin"
            cp -fL "$src" "$IRD/sbin/$bin"
            chmod 0755 "$IRD/sbin/$bin"
        fi
    done
    # Copy dynamic linker and required shared libs for e2fsprogs/blkid
    mkdir -p "$IRD/lib/aarch64-linux-gnu" "$IRD/usr/lib/aarch64-linux-gnu"
    cp -aL "$ROOTFS_WORK/lib/ld-linux-aarch64.so.1" "$IRD/lib/" 2>/dev/null || \
        cp -aL "$ROOTFS_WORK/usr/lib/aarch64-linux-gnu/ld-linux-aarch64.so.1" "$IRD/lib/ld-linux-aarch64.so.1" 2>/dev/null || true
    for libpat in libc.so.6 libm.so.6 libext2fs.so.* libe2p.so.* libcom_err.so.* libblkid.so.* libuuid.so.* libpthread.so.* libdl.so.* libgcc_s.so.*; do
        for f in "$ROOTFS_WORK"/usr/lib/aarch64-linux-gnu/$libpat "$ROOTFS_WORK"/lib/aarch64-linux-gnu/$libpat; do
            [ -e "$f" ] && cp -aL "$f" "$IRD/lib/aarch64-linux-gnu/" 2>/dev/null || true
        done
    done
fi

# Embed Toucharium's exact boot-ramdisk/init as /init.toucharium
cp "$REPO_ROOT/tools/rootfs/boot-ramdisk/init" "$IRD/init.toucharium"
chmod 0755 "$IRD/init.toucharium"

# Write QEMU /boot.env exercising Toucharium's persistent ext4 overlay mode!
cat > "$IRD/boot.env" <<'EOF'
UML_BOOT_ROOT=/dev/vda
UML_BOOT_ROOT_TYPE=erofs
UML_BOOT_UPPER=ext4-persist
UML_BOOT_UPPER_DEVICE=/dev/vdb
UML_BOOT_GROW=1
UML_BOOT_ENTRY=/sbin/init
EOF

# Wrapper /init loads virtio + erofs + overlay + drm modules, then execs /init.toucharium
cat > "$IRD/init" <<'EOF'
#!/bin/sh
export PATH=/sbin:/bin:/usr/sbin:/usr/bin
export LD_LIBRARY_PATH=/lib/aarch64-linux-gnu:/usr/lib/aarch64-linux-gnu
mount -t devtmpfs devtmpfs /dev 2>/dev/null || true
mount -t proc proc /proc 2>/dev/null || true
mount -t sysfs sysfs /sys 2>/dev/null || true

# Load storage, filesystem, graphics, input, and network modules for QEMU virt
for mod in \
    virtio virtio_ring virtio_pci_modern_dev virtio_pci_legacy_dev virtio_pci virtio_mmio \
    virtio_blk virtio_net virtio_input virtio_gpu \
    crc16 mbcache jbd2 ext4 erofs overlay \
    drm drm_kms_helper evdev vsock vmw_vsock_virtio_transport_common vmw_vsock_virtio_transport; do
    modprobe "$mod" 2>/dev/null || true
done

# Unmount before delegating to Toucharium's exact boot-ramdisk/init (which mounts dev/proc/sys itself)
umount /sys 2>/dev/null || true
umount /proc 2>/dev/null || true
umount /dev 2>/dev/null || true

exec /init.toucharium
EOF
chmod 0755 "$IRD/init"

# Keep kernel modules also exportable if guest needs virtio_gpu/virtio_input modules after switch_root
mkdir -p "$QEMU_DIR/modules-export"
if [ -d "$IRD/lib/modules/$KVER" ]; then
    cp -a "$IRD/lib/modules/$KVER" "$QEMU_DIR/modules-export/"
fi

# Pack initramfs (modules required for Virtio/EROFS/ext4/overlay/DRM/input are loaded before switch_root)
rm -rf "$IRD/payload"
(cd "$IRD" && find . -print0 | cpio --null -ov --format=newc 2>/dev/null | gzip -6 > "$QEMU_DIR/initrd.cpio.gz")
ls -lh "$QEMU_DIR/Image" "$QEMU_DIR/initrd.cpio.gz"
echo "=== QEMU ARM64 kernel & initrd ready ==="
