#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-or-later
#
# Build the Toucharium ARM64 Ubuntu Touch 24.04-2.x mainline rootfs.
#
# Uses official Ubuntu 24.04.5 LTS Base ARM64 (verified SHA-256) + official
# UBports 24.04-2.x APT repository (mainline Linux, zero Halium/Android blobs)
# + official preinstalled OpenStore Click apps + Toucharium virtual hardware
# adaptations (Virtio-GPU DRM/KMS + llvmpipe fallback, Virtio-input touch/keys,
# Virtio-vsock toucharium-agent, NetworkManager over SLiRP).
#
# Runs either as root (native chroot on CI runners) or unprivileged via proot
# + qemu-aarch64-static + finalize-tar.py.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"

OUTPUT_DIR="${OUTPUT_DIR:-$REPO_ROOT/.build/toucharium-rootfs}"
WORK_DIR="${WORK_DIR:-$OUTPUT_DIR/work}"
CACHE_DIR="${CACHE_DIR:-$OUTPUT_DIR/cache}"
UBUNTU_BASE_VERSION="24.04.5"
UBUNTU_BASE_TAR="ubuntu-base-${UBUNTU_BASE_VERSION}-base-arm64.tar.gz"
UBUNTU_BASE_URL="https://cdimage.ubuntu.com/ubuntu-base/releases/24.04/release/${UBUNTU_BASE_TAR}"
UBUNTU_BASE_SHA256="a91d5a93010193712d346d761372b7c9db6dfcf093893161c64ca107f05914f2"
UBPORTS_REPO_URI="http://repo.ubports.com/"
UBPORTS_ARCHIVE="24.04-2.x"
UBPORTS_KEYRING_URL="https://repo.ubports.com/keyring.gpg"
INSTALL_CLICKS="${INSTALL_CLICKS:-1}"
SKIP_EROFS="${SKIP_EROFS:-0}"

mkdir -p "$OUTPUT_DIR" "$WORK_DIR" "$CACHE_DIR" "$CACHE_DIR/apt-archives"
ROOTFS="$WORK_DIR/rootfs"

IS_ROOT=0
if [ "$(id -u)" -eq 0 ]; then
    IS_ROOT=1
fi

host_apt_get() {
    apt-get \
        -o Dir="$ROOTFS" \
        -o Dir::Etc::main="$ROOTFS/etc/apt/apt.conf" \
        -o Dir::Etc::parts="$ROOTFS/etc/apt/apt.conf.d" \
        -o Dir::Etc::sourcelist="$ROOTFS/etc/apt/sources.list" \
        -o Dir::Etc::sourceparts="$ROOTFS/etc/apt/sources.list.d" \
        -o Dir::Etc::TrustedParts="$ROOTFS/etc/apt/trusted.gpg.d" \
        -o Dir::Etc::preferencesparts="$ROOTFS/etc/apt/preferences.d" \
        -o Dir::State::status="$ROOTFS/var/lib/dpkg/status" \
        -o Dir::Cache::archives="$CACHE_DIR/apt-archives" \
        -o APT::Architecture=arm64 \
        -o APT::Architectures=arm64 \
        -o APT::Sandbox::User=root \
        -o Acquire::ForceIPv4=true \
        -o Acquire::Languages=none \
        -o Acquire::GzipIndexes=false \
        -o Acquire::By-Hash=no \
        -o Acquire::Retries=5 \
        "$@"
}

SHIM_DIR="$WORK_DIR/shims"

build_fakechown_shims() {
    mkdir -p "$SHIM_DIR" "$ROOTFS/usr/local/lib"
    gcc -shared -fPIC -nostdlib -O2 -o "$SHIM_DIR/libfakechown.so" "$SCRIPT_DIR/fakechown.c"
    aarch64-linux-gnu-gcc -shared -fPIC -nostdlib -O2 -o "$ROOTFS/usr/local/lib/libfakechown.so" "$SCRIPT_DIR/fakechown.c"
}

run_in_rootfs() {
    local cmd="$1"
    if [ "$IS_ROOT" -eq 1 ]; then
        chroot "$ROOTFS" /usr/bin/env -i \
            HOME=/root \
            TERM=xterm \
            PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
            DEBIAN_FRONTEND=noninteractive \
            DEBCONF_NONINTERACTIVE_SEEN=true \
            LC_ALL=C.UTF-8 \
            /bin/bash -euxo pipefail -c "$cmd"
    else
        unshare -Urm --map-root-user bash -euo pipefail -c '
            rootfs="$1"
            cmd="$2"
            mount --rbind /dev "$rootfs/dev"
            mount --rbind /proc "$rootfs/proc"
            mount --rbind /sys "$rootfs/sys"
            chroot "$rootfs" /usr/bin/env -i \
                HOME=/root \
                TERM=xterm \
                PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
                LD_LIBRARY_PATH=/usr/local/lib \
                LD_PRELOAD=libfakechown.so \
                DEBIAN_FRONTEND=noninteractive \
                DEBCONF_NONINTERACTIVE_SEEN=true \
                LC_ALL=C.UTF-8 \
                /bin/bash -euxo pipefail -c "$cmd"
        ' _ "$ROOTFS" "$cmd"
    fi
}

unpack_debs_into_rootfs() {
    local deb_dir="$1"
    shift
    if [ "$#" -eq 0 ]; then
        return 0
    fi
    if [ "$IS_ROOT" -eq 1 ]; then
        dpkg --root="$ROOTFS" --force-architecture --force-depends --force-confdef --force-confold --unpack "$@"
    else
        LD_LIBRARY_PATH="$SHIM_DIR:/usr/local/lib" LD_PRELOAD=libfakechown.so \
            unshare -Urm --map-root-user dpkg --root="$ROOTFS" --force-architecture --force-depends --force-confdef --force-confold --unpack "$@"
    fi
}

RESUME_STAGE4D="${RESUME_STAGE4D:-0}"
RESUME_FROM_STEP5="${RESUME_FROM_STEP5:-0}"

# Mount virtual filesystems tracker when running as real root
MOUNTS=()
cleanup_mounts() {
    if [ "$IS_ROOT" -eq 1 ]; then
        for (( idx=${#MOUNTS[@]}-1 ; idx>=0 ; idx-- )); do
            umount -lf "${MOUNTS[idx]}" 2>/dev/null || true
        done
    fi
}
trap cleanup_mounts EXIT

if [ "$RESUME_STAGE4D" != "1" ] && [ "$RESUME_FROM_STEP5" != "1" ]; then
echo "=== [1/8] Fetching & verifying Ubuntu Base ${UBUNTU_BASE_VERSION} ARM64 ==="
if [ ! -f "$CACHE_DIR/$UBUNTU_BASE_TAR" ]; then
    curl -4 -fsSL -o "$CACHE_DIR/$UBUNTU_BASE_TAR.tmp" "$UBUNTU_BASE_URL"
    mv "$CACHE_DIR/$UBUNTU_BASE_TAR.tmp" "$CACHE_DIR/$UBUNTU_BASE_TAR"
fi
echo "${UBUNTU_BASE_SHA256}  ${CACHE_DIR}/${UBUNTU_BASE_TAR}" | sha256sum --check -

if [ ! -f "$CACHE_DIR/ubports-keyring.gpg" ]; then
    curl -4 -fsSL -o "$CACHE_DIR/ubports-keyring.gpg" "$UBPORTS_KEYRING_URL"
fi

echo "=== [2/8] Extracting clean Ubuntu Base ARM64 tree ==="
if [ -d "$ROOTFS" ]; then
    chmod -R u+w "$ROOTFS" 2>/dev/null || true
    rm -rf "$ROOTFS"
fi
mkdir -p "$ROOTFS"
if [ "$IS_ROOT" -eq 1 ]; then
    tar --numeric-owner -xzf "$CACHE_DIR/$UBUNTU_BASE_TAR" -C "$ROOTFS"
else
    tar --no-same-owner --no-same-permissions -xzf "$CACHE_DIR/$UBUNTU_BASE_TAR" -C "$ROOTFS"
    chmod 0755 "$ROOTFS/bin" "$ROOTFS/usr/bin" "$ROOTFS/sbin" "$ROOTFS/usr/sbin" 2>/dev/null || true
    chmod 1777 "$ROOTFS/tmp" "$ROOTFS/var/tmp"
    build_fakechown_shims
fi

# Prevent services from starting during image construction
cat > "$ROOTFS/usr/sbin/policy-rc.d" <<'EOF'
#!/bin/sh
exit 101
EOF
chmod 0755 "$ROOTFS/usr/sbin/policy-rc.d"

# Ensure DNS works inside chroot
cp --remove-destination /etc/resolv.conf "$ROOTFS/etc/resolv.conf"

if [ "$IS_ROOT" -eq 1 ]; then
    mount -t proc proc "$ROOTFS/proc" && MOUNTS+=("$ROOTFS/proc")
    mount -t sysfs sysfs "$ROOTFS/sys" && MOUNTS+=("$ROOTFS/sys")
    mount --bind /dev "$ROOTFS/dev" && MOUNTS+=("$ROOTFS/dev")
    mount --bind /dev/pts "$ROOTFS/dev/pts" && MOUNTS+=("$ROOTFS/dev/pts")
fi

echo "=== [3/8] Configuring Ubuntu Noble + UBports ${UBPORTS_ARCHIVE} APT repos ==="
mkdir -p "$ROOTFS/etc/apt/trusted.gpg.d" "$ROOTFS/etc/apt/sources.list.d" "$ROOTFS/etc/apt/preferences.d" "$ROOTFS/etc/apt/apt.conf.d"
rm -f "$ROOTFS/etc/apt/sources.list.d/ubuntu.sources"
cp "$CACHE_DIR/ubports-keyring.gpg" "$ROOTFS/etc/apt/trusted.gpg.d/ubports.gpg"

cat > "$ROOTFS/etc/apt/apt.conf.d/99toucharium-build" <<'EOF'
APT::Sandbox::User "root";
Acquire::ForceIPv4 "true";
Acquire::Languages "none";
Acquire::Retries "5";
Dpkg::Options {
   "--force-confdef";
   "--force-confold";
}
EOF

cat > "$ROOTFS/etc/apt/sources.list" <<'EOF'
deb http://ports.ubuntu.com/ubuntu-ports noble main restricted universe multiverse
deb http://ports.ubuntu.com/ubuntu-ports noble-updates main restricted universe multiverse
deb http://ports.ubuntu.com/ubuntu-ports noble-security main restricted universe multiverse
EOF

cat > "$ROOTFS/etc/apt/sources.list.d/ubports.list" <<EOF
deb ${UBPORTS_REPO_URI} ${UBPORTS_ARCHIVE} main
EOF

cat > "$ROOTFS/etc/apt/preferences.d/ubports.pref" <<EOF
Package: *
Pin: origin repo.ubports.com
Pin: release o=UBports,a=${UBPORTS_ARCHIVE}
Pin-Priority: 2000
EOF

TOUCHARIUM_CORE_PKGS=(
    fakeroot
    systemd systemd-sysv dbus dbus-user-session udev kmod
    sudo locales tzdata ca-certificates curl wget gnupg
    iproute2 iputils-ping dnsutils net-tools netplan.io network-manager
    alsa-utils pulseaudio pulseaudio-utils rtkit
    libnss-extrausers accountsservice polkitd upower
    mesa-utils mesa-utils-bin libegl-mesa0 libgles2 libgl1-mesa-dri mesa-vulkan-drivers
    libgbm1 libdrm2 xwayland wl-clipboard
    qml-module-qtquick-controls2 qmlscene
    fonts-ubuntu fonts-dejavu-core fonts-noto-color-emoji fonts-liberation
    python3 python3-dbus python3-gi python3-requests
)

TOUCHARIUM_UT_PKGS=(
    mir1-graphics-drivers-desktop
    mir1-platform-graphics-mesa-kms16
    mir1-platform-input-evdev7
    mir-graphics-drivers-desktop
    lomiri-system-compositor
    qtmir-qt5-mir1
    libqt5gui5-gles libqt5quick5-gles
    qtwayland5 qt6-wayland
    qtubuntu-qt6
    qmlscene-ubports
    ubuntu-touch-session-mir
    ubuntu-touch-session
    ubuntu-touch-settings
    lomiri
    lomiri-greeter
    lomiri-app-launch
    lomiri-app-launch-tools
    lomiri-system-settings
    lomiri-url-dispatcher
    lomiri-content-hub
    lomiri-download-manager
    lomiri-thumbnailer-service
    lomiri-polkit-agent
    lomiri-wallpapers
    lomiri-sounds
    suru-icon-theme
    maliit-framework
    maliit-server-qt5
    maliit-inputcontext-qt5
    maliit-inputcontext-qt6
    lomiri-keyboard
    lomiri-keyboard-english
    lomiri-keyboard-portuguese
    lomiri-keyboard-spanish
    lomiri-keyboard-emoji
    ayatana-indicator-datetime
    ayatana-indicator-display
    ayatana-indicator-keyboard
    ayatana-indicator-messages
    ayatana-indicator-power
    ayatana-indicator-session
    ayatana-indicator-sound
    lomiri-indicator-network
    lomiri-indicator-transfer
    lomiri-indicator-transfer-download-manager
    morph-browser-qt6
    morph-webapp-container-qt6
    deviceinfo-tools
    deviceinfo-extras
    repowerd fscrypt
    click
    click-service
    click-apparmor
    apparmor-easyprof-ubuntu
    ubuntu-sdk-libs
    lightdm
    openssh-client
    libinput-tools evtest
    galculator mousepad ristretto xarchiver
    nano less procps psmisc lsof strace
)

echo "=== [4/8] Installing Ubuntu Touch 24.04-2.x mainline packages (Mir + Lomiri + Qt + Maliit + Mesa + Apps) ==="
mkdir -p "$CACHE_DIR/apt-archives/partial"
EMPTY_ARCHIVE_DIR="$WORK_DIR/empty-archives"
mkdir -p "$EMPTY_ARCHIVE_DIR/partial"
host_apt_get update

echo "--- Stage 4a: Base dist-upgrade ---"
mapfile -t UPGRADE_DEBS < <(
    host_apt_get -o Dir::Cache::archives="$EMPTY_ARCHIVE_DIR" --print-uris -y --allow-downgrades dist-upgrade | awk '/^'\''http/ {print $2}'
)
host_apt_get --download-only -y --allow-downgrades dist-upgrade
if [ "${#UPGRADE_DEBS[@]}" -gt 0 ]; then
    DEB_PATHS=()
    for f in "${UPGRADE_DEBS[@]}"; do DEB_PATHS+=("$CACHE_DIR/apt-archives/$f"); done
    unpack_debs_into_rootfs "$CACHE_DIR/apt-archives" "${DEB_PATHS[@]}"
    run_in_rootfs 'dpkg --configure -a'
fi

echo "--- Stage 4b: Downloading full Ubuntu Touch 24.04-2.x package set natively ---"
mapfile -t INSTALL_DEBS < <(
    host_apt_get -o Dir::Cache::archives="$EMPTY_ARCHIVE_DIR" --print-uris -y --no-install-recommends install "${TOUCHARIUM_CORE_PKGS[@]}" "${TOUCHARIUM_UT_PKGS[@]}" | awk '/^'\''http/ {print $2}'
)
host_apt_get --download-only -y --no-install-recommends install "${TOUCHARIUM_CORE_PKGS[@]}" "${TOUCHARIUM_UT_PKGS[@]}"

echo "--- Stage 4c: Unpacking ${#INSTALL_DEBS[@]} ARM64 packages natively on host ---"
# Unpack & configure early Pre-Depends (fakeroot, adduser, init-system-helpers, debconf, perl)
# before main batches so preinst scripts (e.g. usermetricsservice calling addgroup) succeed.
EARLY_DEBS=()
OTHER_DEBS=()
for f in "${INSTALL_DEBS[@]}"; do
    case "$f" in
        *fakeroot*|adduser_*)
            EARLY_DEBS+=("$CACHE_DIR/apt-archives/$f")
            ;;
        *)
            OTHER_DEBS+=("$CACHE_DIR/apt-archives/$f")
            ;;
    esac
done
if [ "${#EARLY_DEBS[@]}" -gt 0 ]; then
    echo "Unpacking ${#EARLY_DEBS[@]} early Pre-Depends packages (adduser + fakeroot)..."
    unpack_debs_into_rootfs "$CACHE_DIR/apt-archives" "${EARLY_DEBS[@]}"
    run_in_rootfs 'dpkg --configure adduser libfakeroot fakeroot'
fi

# Unpack remaining packages in batches to avoid command line length limits
BATCH_SIZE=80
RETRY_DEBS=()
for (( i=0; i<${#OTHER_DEBS[@]}; i+=BATCH_SIZE )); do
    BATCH=("${OTHER_DEBS[@]:i:BATCH_SIZE}")
    echo "Unpacking batch $((i/BATCH_SIZE + 1)) (${#BATCH[@]} packages)..."
    if ! unpack_debs_into_rootfs "$CACHE_DIR/apt-archives" "${BATCH[@]}"; then
        RETRY_DEBS+=("${BATCH[@]}")
    fi
done
if [ "${#RETRY_DEBS[@]}" -gt 0 ]; then
    echo "Retrying ${#RETRY_DEBS[@]} packages after first unpack pass..."
    unpack_debs_into_rootfs "$CACHE_DIR/apt-archives" "${RETRY_DEBS[@]}"
fi
else
    echo "=== Reusing existing unpacked rootfs in $ROOTFS (RESUME_STAGE4D=${RESUME_STAGE4D}, RESUME_FROM_STEP5=${RESUME_FROM_STEP5}) ==="
    if [ "$IS_ROOT" -eq 0 ]; then
        build_fakechown_shims
    fi
fi

if [ "$RESUME_FROM_STEP5" != "1" ]; then
    echo "--- Stage 4d: Configuring ARM64 packages inside chroot ---"
    run_in_rootfs 'dpkg --configure -a || dpkg --configure -a'
else
    echo "--- Skipping Stage 4d (RESUME_FROM_STEP5=1; packages already configured) ---"
fi

echo "=== [5/8] Creating phablet user & Ubuntu Touch extrausers layout ==="
run_in_rootfs '
locale-gen en_US.UTF-8 || true
echo "LANG=en_US.UTF-8" > /etc/default/locale
echo "toucharium" > /etc/hostname
cat > /etc/hosts <<HOSTS
127.0.0.1 localhost
127.0.1.1 toucharium
::1 localhost ip6-localhost ip6-loopback
HOSTS

# Ensure required groups exist
for g in video render input audio sudo adm dialout plugdev dip netdev systemd-journal; do
    getent group "$g" >/dev/null || groupadd "$g"
done

# Create phablet user (standard Ubuntu Touch UID 32011)
if ! id phablet >/dev/null 2>&1; then
    adduser --gecos "Ubuntu Touch" --disabled-password --uid 32011 phablet
fi
# Set phablet password without relying on PAM chauthtok inside unprivileged userns
PHABLET_HASH="$(openssl passwd -6 phablet 2>/dev/null || true)"
if [ -n "$PHABLET_HASH" ]; then
    usermod -p "$PHABLET_HASH" phablet
else
    echo "phablet:phablet" | chpasswd
fi
usermod -a -G tty,sudo,adm,dialout,plugdev,audio,dip,video,render,input,netdev,systemd-journal phablet

# Also configure extrausers NSS support (Ubuntu Touch convention)
mkdir -p /var/lib/extrausers
touch /var/lib/extrausers/passwd /var/lib/extrausers/group /var/lib/extrausers/shadow /var/lib/extrausers/gshadow
chmod 0644 /var/lib/extrausers/passwd /var/lib/extrausers/group
chmod 0640 /var/lib/extrausers/shadow /var/lib/extrausers/gshadow
if ! grep -q extrausers /etc/nsswitch.conf; then
    sed -E -i \
        -e "s/^(group:.*)(files|compat)/\1\2 extrausers/" \
        -e "s/^(passwd:.*)(files|compat)/\1\2 extrausers/" \
        -e "s/^(shadow:.*)(files|compat)/\1\2 extrausers/" \
        /etc/nsswitch.conf
fi

# Passwordless sudo for phablet in developer/testing workflows
cat > /etc/sudoers.d/toucharium-phablet <<SUDOERS
phablet ALL=(ALL) NOPASSWD: ALL
SUDOERS
chmod 0440 /etc/sudoers.d/toucharium-phablet

mkdir -p /home/phablet/Desktop /home/phablet/Documents /home/phablet/Downloads \
         /home/phablet/Music /home/phablet/Pictures /home/phablet/Videos \
         /home/phablet/.config /home/phablet/.local/share
chown -R 32011:32011 /home/phablet
'

echo "=== [6/8] Installing Toucharium mainline overlay, persistent branding & virtual hardware services ==="
rsync -aK "$SCRIPT_DIR/overlay/" "$ROOTFS/"
python3 "$SCRIPT_DIR/patch-session.py" "$ROOTFS"
python3 "$SCRIPT_DIR/ember/install.py" --root "$ROOTFS"
chmod 0755 "$ROOTFS/usr/local/bin/toucharium-agent" "$ROOTFS/usr/local/libexec/toucharium-device-init"

# Apply persistent Lomirium OS branding (Horizon — 0.1.2 Alpha by DKLabs)
bash "$SCRIPT_DIR/apply-branding.sh" --root "$ROOTFS"

# Build and install Mir GBM compatibility shim (GPL-2.0-or-later)
if [ "$(uname -m)" = "aarch64" ]; then
    MIR_CC="gcc"
else
    MIR_CC="aarch64-linux-gnu-gcc"
fi
if [ -f "$SCRIPT_DIR/gpu-compat/mir_gpu_compat.c" ]; then
    mkdir -p "$ROOTFS/usr/lib/aarch64-linux-gnu"
    "$MIR_CC" -shared -fPIC -O2 -Wall -Wextra \
        -o "$ROOTFS/usr/lib/aarch64-linux-gnu/liblomirium-mir-gpu.so" \
        "$SCRIPT_DIR/gpu-compat/mir_gpu_compat.c" -ldl -lpthread
    chmod 0755 "$ROOTFS/usr/lib/aarch64-linux-gnu/liblomirium-mir-gpu.so"
fi

# Use the target toolchain's pkg-config paths when cross-compiling.
virgl_cflags="$(pkg-config --cflags libdrm gbm egl glesv2)"
virgl_libs="$(pkg-config --libs libdrm gbm egl glesv2)"
read -r -a VIRGL_CFLAGS <<< "$virgl_cflags"
read -r -a VIRGL_LIBS <<< "$virgl_libs"
"$MIR_CC" -std=c11 -O2 -Wall -Wextra -Werror "${VIRGL_CFLAGS[@]}" \
    "$SCRIPT_DIR/gpu-compat/probe_virgl.c" "${VIRGL_LIBS[@]}" \
    -o "$ROOTFS/usr/libexec/lomirium-probe-virgl"

run_in_rootfs '
chmod 0600 /etc/NetworkManager/system-connections/lomirium.nmconnection || exit 1
chmod 0755 /usr/libexec/lomirium-qtmir-startup /usr/libexec/lomirium-configure-* || exit 1
test -s /etc/fscrypt.conf || exit 1
test -s /usr/share/glvnd/egl_vendor.d/50_mesa.json || exit 1
test -s /usr/lib/aarch64-linux-gnu/qt5/plugins/platforms/libqpa-mir1server.so || exit 1
# The config is from fscrypt setup on ARM64. OverlayFS does not support fscrypt metadata.
chmod 0644 /etc/fscrypt.conf
# Enable Toucharium services
systemctl enable toucharium-device-init.service || true
systemctl enable toucharium-agent.service || true
systemctl enable NetworkManager.service || true
systemctl enable lightdm.service || true
ln -sf /usr/lib/systemd/system/lightdm.service /etc/systemd/system/display-manager.service
systemctl set-default graphical.target

# Disable/mask hardware-specific daemons whose physical hardware does not exist
# inside the virtualized Kernarium/QEMU environment so boot never stalls or fails.
for unit in \
    ofono.service \
    ModemManager.service \
    bluetooth.service \
    bluebinder.service \
    gpsd.service \
    gpsd.socket \
    biometryd.service \
    usb-moded.service \
    lxc-android-config.service \
    android-mount.service \
    waydroid-container.service \
    hfd-service.service \
    sensorfw.service \
    systemd-networkd-wait-online.service \
    NetworkManager-wait-online.service \
    keep-display-on-during-boot.service \
    getty@tty1.service; do
    systemctl mask "$unit" 2>/dev/null || true
done

# Enable serial console getty on ttyS0 (Kernarium) and ttyAMA0 (QEMU aarch64)
systemctl enable serial-getty@ttyS0.service 2>/dev/null || true
systemctl enable serial-getty@ttyAMA0.service 2>/dev/null || true

# Ensure GSettings schemas & dconf database are compiled inside the guest
glib-compile-schemas /usr/share/glib-2.0/schemas || true
dconf update || true
chown -R 32011:32011 /home/phablet || true
'

if [ "$INSTALL_CLICKS" = "1" ]; then
    echo "=== [7/8] Fetching & preinstalling official Ubuntu Touch OpenStore Click apps ==="
    mkdir -p "$ROOTFS/usr/share/click/preinstalled"
    python3 - "$SCRIPT_DIR/clicks.list" "$CACHE_DIR/clicks" <<'PYEOF'
import json, pathlib, sys, urllib.request

clicks_list = pathlib.Path(sys.argv[1]).read_text().splitlines()
out_dir = pathlib.Path(sys.argv[2])
out_dir.mkdir(parents=True, exist_ok=True)

BASE = "https://open-store.io/api/v4/apps"
UA = {"User-Agent": "Lomirium-RootFS-Builder/0.1.2-alpha"}
for app_id in [c.strip() for c in clicks_list if c.strip() and not c.startswith("#")]:
    try:
        req = urllib.request.Request(f"{BASE}/{app_id}", headers=UA)
        with urllib.request.urlopen(req, timeout=20) as resp:
            if resp.status != 200:
                print(f"WARN: OpenStore lookup failed for {app_id}: HTTP {resp.status}")
                continue
            data = json.loads(resp.read().decode("utf-8")).get("data", {})
        downloads = data.get("downloads", [])
        chosen = None
        for preferred_channel in ("noble", "focal"):
            for d in downloads:
                if d.get("channel") == preferred_channel and d.get("architecture") in ("arm64", "all"):
                    chosen = d
                    break
            if chosen:
                break
        if not chosen:
            for d in downloads:
                if d.get("architecture") in ("arm64", "all"):
                    chosen = d
                    break
        if not chosen:
            print(f"WARN: No arm64/all Click package found for {app_id}")
            continue
        fname = f"{app_id}_{chosen['version']}_{chosen['architecture']}.click"
        dest = out_dir / fname
        if not dest.exists():
            print(f"Downloading {fname} ({chosen.get('channel')})...")
            dl_req = urllib.request.Request(chosen["download_url"], headers=UA)
            tmp = out_dir / (fname + ".tmp")
            with urllib.request.urlopen(dl_req, timeout=60) as dl, tmp.open("wb") as f:
                while True:
                    chunk = dl.read(65536)
                    if not chunk:
                        break
                    f.write(chunk)
            tmp.rename(dest)
        else:
            print(f"Cached {fname}")
    except Exception as exc:
        print(f"WARN: skipping {app_id}: {exc}")
PYEOF

    mkdir -p "$ROOTFS/tmp/toucharium-clicks"
    cp -f "$CACHE_DIR"/clicks/*.click "$ROOTFS/tmp/toucharium-clicks/" 2>/dev/null || true
    run_in_rootfs '
    for click in /tmp/toucharium-clicks/*.click; do
        [ -f "$click" ] || continue
        echo "Preinstalling click: $(basename "$click")"
        click install --force-missing-framework --root=/usr/share/click/preinstalled --all-users --allow-unauthenticated "$click" || \
            echo "WARN: click install failed for $click"
    done
    rm -rf /tmp/toucharium-clicks
    '
else
    echo "=== [7/8] Skipping Click apps (INSTALL_CLICKS=0; cached .click packages preserved) ==="
fi

echo "=== [8/8] Cleaning caches, resetting machine-id, and packaging artifacts ==="
# Record installed package manifest for provenance before unmounting
dpkg-query --admindir="$ROOTFS/var/lib/dpkg" -W -f='${Package}\t${Version}\t${Architecture}\n' > "$OUTPUT_DIR/installed-packages.tsv"

# Unmount virtual filesystems and apt archive cache before cleanup/archiving
cleanup_mounts
MOUNTS=()

rm -f "$ROOTFS/usr/sbin/policy-rc.d"
rm -f "$ROOTFS/usr/local/lib/libfakechown.so"
rm -f "$ROOTFS/etc/apt/apt.conf.d/99toucharium-build"
rm -rf "$ROOTFS/var/cache/apt/archives/"*.deb "$ROOTFS/var/lib/apt/lists/"* "$ROOTFS/tmp/"* "$ROOTFS/var/tmp/"*
rm -f "$ROOTFS/etc/machine-id"
: > "$ROOTFS/etc/machine-id"
chmod 0444 "$ROOTFS/etc/machine-id"
mkdir -p "$ROOTFS/var/lib/dbus"
ln -sf /etc/machine-id "$ROOTFS/var/lib/dbus/machine-id"

# Discard the host resolver copied for chroot downloads. At boot, DHCP
# supplies the servers to NetworkManager over the virtual Ethernet interface.
ln -sfn /run/NetworkManager/resolv.conf "$ROOTFS/etc/resolv.conf"

# Append Lomirium image build provenance while preserving branding identity fields
touch "$ROOTFS/etc/lomirium-release"
sed -i '/^UBUNTU_BASE=/d;/^UBUNTU_TOUCH_CHANNEL=/d;/^ARCH=/d;/^BUILT_AT=/d' "$ROOTFS/etc/lomirium-release"
cat >> "$ROOTFS/etc/lomirium-release" <<EOF
UBUNTU_BASE=${UBUNTU_BASE_VERSION}
UBUNTU_TOUCH_CHANNEL=${UBPORTS_ARCHIVE}
ARCH=arm64
BUILT_AT=$(date -u +%Y-%m-%dT%H:%M:%SZ)
EOF

TAR_RAW="$WORK_DIR/Lomirium-RootFS-arm64.tar"
TAR_ZST="$OUTPUT_DIR/Lomirium-RootFS-arm64.tar.zst"
EROFS_IMG="$OUTPUT_DIR/Lomirium-RootFS-arm64.erofs"

rm -f "$TAR_RAW" "$TAR_ZST" "$EROFS_IMG"

if [ "$IS_ROOT" -eq 1 ]; then
    python3 "$SCRIPT_DIR/finalize-tar.py" --root "$ROOTFS" --output "$TAR_RAW"
else
    python3 "$SCRIPT_DIR/finalize-tar.py" --root "$ROOTFS" --output "$TAR_RAW" --unprivileged
fi

echo "Compressing $TAR_ZST (zstd -10)..."
zstd -T0 -10 -f -o "$TAR_ZST" "$TAR_RAW"

if [ "$SKIP_EROFS" != "1" ]; then
    if [ "$IS_ROOT" -eq 1 ]; then
        echo "Building $EROFS_IMG directly from rootfs tree (mkfs.erofs -zlz4hc,9)..."
        mkfs.erofs -zlz4hc,9 "$EROFS_IMG" "$ROOTFS"
    else
        echo "Building $EROFS_IMG from tar stream (mkfs.erofs --tar=f -zlz4hc,9)..."
        mkfs.erofs --tar=f -zlz4hc,9 "$EROFS_IMG" "$TAR_RAW"
    fi
    fsck.erofs "$EROFS_IMG"
fi

rm -f "$TAR_RAW"
(cd "$OUTPUT_DIR" && sha256sum Lomirium-RootFS-arm64.tar.zst $([ -f Lomirium-RootFS-arm64.erofs ] && echo Lomirium-RootFS-arm64.erofs) > SHA256SUMS.rootfs)
ls -lh "$OUTPUT_DIR"
cat "$OUTPUT_DIR/SHA256SUMS.rootfs"
echo "=== Lomirium OS Ubuntu Touch 24.04-2.x ARM64 rootfs build complete ==="
