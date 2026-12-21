#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Run on a native arm64 Linux builder. Only the verified, disposable VM copy
# is mounted. Never run a guest executable on the host or mount a user disk.
set -euo pipefail
[[ $(uname -m) == aarch64 && $EUID != 0 ]]
here=$(cd "$(dirname "$0")" && pwd)
common="$here/../toucharium"
work=$(mktemp -d)
out="$PWD/.build/ztos"
mkdir -p "$out" "$work/root"
root="$work/root"
loop=
cleanup() {
    if mountpoint -q "$root"; then sudo umount "$root" || return; fi
    if [[ -n $loop ]]; then sudo losetup -d "$loop"; fi
    rm -rf -- "$work"
}
trap cleanup EXIT
cd "$work"
git clone -q --depth 1 --branch v1.8.9 https://github.com/erofs/erofs-utils.git
cd erofs-utils
test "$(git rev-parse HEAD)" = 81169bf3cfd26b8f2b3aa3b20da23971168a90a9
./autogen.sh
./configure --with-libzstd --enable-multithreading
make -j4
cd ..
gcc -O2 -Wall -Wextra -Werror -std=c11 "$common/gpu-compat/probe_virgl.c" \
    -o probe $(pkg-config --libs --cflags libdrm gbm egl glesv2)
curl -fLsS --retry 3 -o vm.zst \
    https://github.com/Zerone-Laboratories/ztOS/releases/download/v0.2.3-BETA-1.3/ztos-qemu.img.zst
echo 'c9a8adfb6c088f602106101664683f62a069c7edaadd8c6d901aeca15fcf82a6  vm.zst' | sha256sum -c
zstd -dq --sparse --rm vm.zst -o vm.img
loop=$(sudo losetup --find --show --partscan vm.img)
sudo udevadm settle
sudo lsblk -o NAME,PARTLABEL,FSTYPE,SIZE "$loop"
partition="$loop"p2
[[ $(sudo blkid -s PARTLABEL -o value "$partition") == ztos-root ]]
sudo mount -t ext4 -o nodev,nosuid,noexec "$partition" "$root"
git clone -q --depth 1 --filter=blob:none --no-checkout --single-branch --branch v0.2.3-BETA-1.3 \
    https://github.com/Zerone-Laboratories/ztOS.git source
git -C source sparse-checkout set --no-cone '/ztmetro/'
git -C source checkout -q
"$here/build-desktop.sh" "$root" "$work/source"
sudo bash "$here/configure.sh" "$root" "$work/probe" "$work/source/ztmetro"
sudo du -sh "$root"
sudo find "$root/var/lib/pacman/local" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' | sort > "$out/packages.txt"
image=Zyrium-ztOS-arm64.erofs
sudo ./erofs-utils/mkfs/mkfs.erofs --quiet -L ZYRIUM_ZTOS --workers=4 -zzstd,level=9 -C131072 -b4096 "$out/$image" "$root"
sudo chown "$(id -u):$(id -g)" "$out/$image"
ls -lh "$out/$image"
./erofs-utils/fsck/fsck.erofs --extract "$out/$image"
sudo tar --numeric-owner --acls --xattrs -C "$root" -cf - . | zstd -q -T3 -7 -f -o "$out/Zyrium-ztOS-arm64.tar.zst"
cd "$out"
sha256sum *.erofs *.tar.zst | tee SHA256SUMS.rootfs
python3 "$here/manifest.py"
