#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
shared="$here/../toucharium/overlay"
root=$1
mountpoint -q "$root"
[[ $(findmnt -nro SOURCE "$root") == /dev/loop*p2 ]]
cd "$root"
install -m755 "$3/settings/ztsettings" usr/local/bin/ztsettings
install -m755 "$3/ztmetro" usr/local/bin/ztmetro
cat etc/ztos/user.conf
stat -c "%A %n" usr/local/bin/ztmetro
test -f usr/local/bin/ztmetro
readelf -h usr/local/bin/ztmetro | grep AArch64
grep '^zerone:' etc/passwd
grep ztmetro-session etc/greetd/config.toml
grep -q '/etc/ztos/session.env' usr/local/bin/ztmetro-session ||
    sed -i '1a. /etc/ztos/session.env' usr/local/bin/ztmetro-session
test -e usr/lib/systemd/systemd
[[ -L usr/bin/init ]] || ln -s ../lib/systemd/systemd usr/bin/init
# Kernarium provides its own 4 KiB kernel, initramfs and virtual hardware.
# Exclude the VM's EFI boot files and corresponding kernel package.
rm -rf boot/* usr/lib/modules/* var/cache/pacman/pkg/* var/lib/pacman/local/linux-aarch64-[0-9]*
rm -f etc/machine-id var/lib/dbus/machine-id etc/ssh/ssh_host_* var/lib/systemd/random-seed
: > etc/machine-id
# The phone hook remounts / as if it were ext4. Our / is overlayfs.
# Flush the underlying persistent mount and let systemd unmount the layers.
cat > usr/lib/systemd/system-shutdown/ztos-root-ro <<'SH'
#!/bin/sh
sync
if [ -d /.uml-state ]; then
    sync -f /.uml-state || sync
fi
SH
chown 0:0 usr/lib/systemd/system-shutdown/ztos-root-ro
chmod 0755 usr/lib/systemd/system-shutdown/ztos-root-ro
# wlroots opens renderD* directly even on llvmpipe. Restrict access to
# the session user via the render group rather than world-writable DRM.
# Apply at image build time. A boot-time sysusers pass may be skipped on
# preconfigured VM images with an existing /etc/.updated stamp.
echo 'm zerone render' | systemd-sysusers --root="$root" -
grep -E '^render:[^:]*:[0-9]+:([^,]+,)*zerone(,|$)' etc/group
echo '# Root and persistent data mounted by Kernarium.' > etc/fstab
install -Dm755 "$2" usr/libexec/lomirium-probe-virgl
install -Dm755 "$shared/usr/local/libexec/toucharium-device-init" usr/local/libexec/toucharium-device-init
install -Dm755 "$shared/usr/local/bin/toucharium-agent" usr/local/bin/toucharium-agent
install -Dm644 "$here/session.env" etc/ztos/session.env
units=etc/systemd/system
install -m644 "$shared/$units/toucharium-agent.service" "$units/"
mkdir -p "$units"/{greetd.service.d,toucharium-agent.service.d,multi-user.target.wants,graphical.target.wants}
cat > "$units/toucharium-device-init.service" <<'UNIT'
[Unit]
Description=Probe the Zyrium VirtIO GPU for ztMETRO
After=systemd-udev-trigger.service

[Service]
Type=oneshot
ExecStart=/usr/local/libexec/toucharium-device-init graphics
TimeoutStartSec=35
RemainAfterExit=yes
UNIT
printf '[Unit]\nWants=toucharium-device-init.service\nAfter=toucharium-device-init.service\n' > "$units/greetd.service.d/lomirium.conf"
printf '[Service]\nEnvironment=LOMIRIUM_GUEST=ztos\n' > "$units/toucharium-agent.service.d/guest.conf"
ln -sfn ../toucharium-agent.service "$units/multi-user.target.wants/"
ln -sfn /usr/lib/systemd/system/graphical.target "$units/default.target"
ln -sfn /usr/lib/systemd/system/greetd.service "$units/display-manager.service"
ln -sfn /usr/lib/systemd/system/NetworkManager.service "$units/multi-user.target.wants/"
# Avoid a whole-disk OTA, unsolicited Android downloads, and remote logins
# with the upstream VM password. iOS owns suspend and resume.
for unit in sshd.service sshd.socket ztos-update-{apply,check}.service ztos-update-check.timer \
    ztos-waydroid-{images,boot,network}.service waydroid-container.service zrnperfd.service \
    sleep.target suspend.target hibernate.target hybrid-sleep.target suspend-then-hibernate.target \
    NetworkManager-wait-online.service systemd-resolved.service \
    systemd-resolved-monitor.socket systemd-resolved-varlink.socket; do
    ln -sfn /dev/null "$units/$unit"
done
mkdir -p etc/systemd/user
ln -sfn /dev/null etc/systemd/user/ztos-waydroid-session.service
nm=etc/NetworkManager
install -Dm600 "$shared/$nm/system-connections/lomirium.nmconnection" "$nm/system-connections/lomirium.nmconnection"
install -Dm644 "$shared/$nm/conf.d/90-lomirium-dns.conf" "$nm/conf.d/90-lomirium-dns.conf"
ln -sfn /run/NetworkManager/resolv.conf etc/resolv.conf
sed -i 's/^hosts:.*/hosts: files dns myhostname/' etc/nsswitch.conf
# The ztMETRO parser accepts 24-bit RGB. Disable the expensive frosted
# bars by default. The guest can change these choices in Settings.
install -Dm644 "$here/../../../Branding/Zyrium-Horizon.png" usr/local/share/backgrounds/ztos/Zyrium.png
install -Dm644 "$here/../../../Branding/Zyrium-Mark.svg" usr/share/icons/hicolor/scalable/apps/zyrium.svg
# ztMETRO looks up this distribution icon at a hard-coded path.
# Bind the new mark only for the graphical session, leaving Arch files intact.
cat >> "$units/greetd.service.d/lomirium.conf" <<'UNIT'

[Service]
BindReadOnlyPaths=/usr/share/icons/hicolor/scalable/apps/zyrium.svg:/usr/share/pixmaps/archlinux-logo.svg
UNIT
# The QEMU target lacks the Samsung SSP. Use the upstream per-boot
# stop flag so coru keeps serving other requests without a recovery prompt.
install -d "$units/ztoscoru.service.d"
cat > "$units/ztoscoru.service.d/virtio.conf" <<'UNIT'
[Service]
ExecStartPre=/usr/bin/touch /run/ztoscsf-sensorhub.stopped
UNIT
echo zyrium > etc/hostname
sed -i -e 's/^id=Lomirium Ethernet$/id=Zyrium Ethernet/' \
    -e '/^\[ipv4\]/a route-metric=50\nnever-default=false\ndhcp-timeout=30' \
    -e '/^\[ipv6\]/,$s/^method=auto$/method=disabled/' "$nm/system-connections/lomirium.nmconnection"
# SLiRP offers DHCPv4. Discard any disabled-network flag from the upstream VM.
rm -f var/lib/NetworkManager/NetworkManager.state
for config in {etc/skel,home/zerone}/.config/ztmetro/config; do
    test -f "$config"
    sed -i -E '/^(accent|theme|frost|start_wallpaper|lock_wallpaper) *=/d' "$config"
    cat >> "$config" <<'THEME'

accent = 8B5CF6
theme = dark
frost = off
start_wallpaper = /usr/local/share/backgrounds/ztos/Zyrium.png
lock_wallpaper = /usr/local/share/backgrounds/ztos/Zyrium.png
THEME
done
# Allow the explicit local recovery console to run when root is locked.
mkdir -p "$units/rescue.service.d"
printf '[Service]\nEnvironment=SYSTEMD_SULOGIN_FORCE=1\n' > "$units/rescue.service.d/local-console.conf"
for path in usr/lib/systemd/system/{NetworkManager,greetd}.service usr/bin/{python3,wl-copy,wl-paste} usr/local/bin/ztmetro-session; do
    ls -l "$path"
done
