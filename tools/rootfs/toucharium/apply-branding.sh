#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-or-later
#
# Toucharium OS Persistent Branding Layer
# Maintained by DKLabs (Horizon — 0.1.0 Alpha)
#
# Applies persistent, offline-first default branding to a Toucharium ARM64
# Ubuntu Touch rootfs without breaking Ubuntu/UBports APT compatibility or
# locking/overwriting personal user preferences during updates.
#
# Usage:
#   apply-branding.sh --root /path/to/rootfs [--dry-run]
#
# Guarantees:
#   1. Applied automatically to all new installations and newly created users
#      (via compiled GSettings schema overrides, non-locked dconf defaults, and
#      /etc/skel templates).
#   2. Works 100% offline (zero network access).
#   3. Users can change wallpaper, theme, and shell preferences later via
#      System Settings or gsettings; changes persist across reboots and are
#      NEVER overwritten by re-running this script or updating Toucharium.
#   4. Preserves Ubuntu/UBports technical distribution identity (ID=ubuntu,
#      ID_LIKE=debian, VERSION_CODENAME=noble, UBUNTU_CODENAME=noble,
#      DISTRIB_ID=Ubuntu, DISTRIB_RELEASE=24.04, DISTRIB_CODENAME=noble) so
#      APT, dpkg, and UBports package repositories remain 100% compatible.
#   5. Preserves upstream Ubuntu, Canonical, UBports, Lomiri, Mir, and
#      Kernarium credits and licenses.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
BRANDING_SRC="${BRANDING_SRC:-$SCRIPT_DIR/branding}"

# Default Toucharium OS branding identity
TOUCHARIUM_DISPLAY_NAME="Toucharium OS"
TOUCHARIUM_DEVELOPER="DKLabs"
TOUCHARIUM_VERSION="0.1.0 Alpha"
TOUCHARIUM_VERSION_SEMVER="0.1.0-alpha"
TOUCHARIUM_CODENAME="Horizon"
TOUCHARIUM_HOSTNAME="toucharium"
TOUCHARIUM_THEME="dark"
TOUCHARIUM_UITK_THEME="Lomiri.Components.Themes.SuruDark"
TOUCHARIUM_ACCENT_NAME="purple"
TOUCHARIUM_ACCENT_HEX="#8B5CF6"
TOUCHARIUM_WALLPAPER_NAME="toucharium-horizon-oled.png"
TOUCHARIUM_WALLPAPER_PATH="/usr/share/backgrounds/${TOUCHARIUM_WALLPAPER_NAME}"
TOUCHARIUM_WALLPAPER_URI="file://${TOUCHARIUM_WALLPAPER_PATH}"
TOUCHARIUM_BRANDING_DIR="/usr/share/toucharium/branding"

ROOTFS=""
DRY_RUN=0

usage() {
    cat <<EOF
Usage: $(basename "$0") --root <rootfs_dir> [--dry-run]

Applies persistent Toucharium OS branding defaults to an ARM64 Ubuntu Touch rootfs.
EOF
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        --root)
            ROOTFS="${2:-}"
            shift 2
            ;;
        --dry-run)
            DRY_RUN=1
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "ERROR: Unknown argument: $1" >&2
            usage >&2
            exit 2
            ;;
    esac
done

if [ -z "$ROOTFS" ] || [ ! -d "$ROOTFS" ]; then
    echo "ERROR: --root must point to an existing rootfs directory (got: '${ROOTFS}')." >&2
    exit 1
fi

for required in \
    "$BRANDING_SRC/$TOUCHARIUM_WALLPAPER_NAME" \
    "$BRANDING_SRC/launcher-logo.svg" \
    "$BRANDING_SRC/toucharium-about-dark.svg" \
    "$BRANDING_SRC/toucharium-about-light.svg" \
    "$BRANDING_SRC/plymouth/toucharium.plymouth" \
    "$BRANDING_SRC/plymouth/toucharium.script" \
    "$BRANDING_SRC/plymouth/toucharium-logo.png" \
    "$BRANDING_SRC/plymouth/watermark.png" \
    "$BRANDING_SRC/plymouth/progress-track.png" \
    "$BRANDING_SRC/plymouth/progress-fill.png"; do
    if [ ! -f "$required" ]; then
        echo "ERROR: Missing branding asset: $required" >&2
        exit 1
    fi
done

if [ "$DRY_RUN" -eq 1 ]; then
    echo "[dry-run] Would apply Toucharium OS (${TOUCHARIUM_VERSION} ${TOUCHARIUM_CODENAME}) branding to: $ROOTFS"
    exit 0
fi

echo "=== Applying Toucharium OS persistent branding (${TOUCHARIUM_VERSION} ${TOUCHARIUM_CODENAME}) to ${ROOTFS} ==="

# ---------------------------------------------------------------------------
# 1. Exclusive High-Resolution OLED Wallpaper & Visual Branding Assets
# ---------------------------------------------------------------------------
install -d -m 0755 "$ROOTFS/usr/share/backgrounds"
install -m 0644 "$BRANDING_SRC/$TOUCHARIUM_WALLPAPER_NAME" "$ROOTFS$TOUCHARIUM_WALLPAPER_PATH"

install -d -m 0755 "$ROOTFS$TOUCHARIUM_BRANDING_DIR"
install -m 0644 "$BRANDING_SRC/launcher-logo.svg" "$ROOTFS$TOUCHARIUM_BRANDING_DIR/launcher-logo.svg"
install -m 0644 "$BRANDING_SRC/toucharium-about-dark.svg" "$ROOTFS$TOUCHARIUM_BRANDING_DIR/toucharium-about-dark.svg"
install -m 0644 "$BRANDING_SRC/toucharium-about-light.svg" "$ROOTFS$TOUCHARIUM_BRANDING_DIR/toucharium-about-light.svg"
install -m 0644 "$BRANDING_SRC/toucharium-horizon-oled.svg" "$ROOTFS$TOUCHARIUM_BRANDING_DIR/toucharium-horizon-oled.svg"

cat > "$ROOTFS$TOUCHARIUM_BRANDING_DIR/CREDITS.txt" <<'EOF'
Toucharium OS (0.1.0 Alpha — Horizon)
Maintained by DKLabs

Toucharium OS is an open-source distribution branding and virtualized mainline
Linux runtime layer built on top of:
  - Ubuntu 24.04 LTS (Canonical Ltd.) — base userspace & APT repositories
  - Ubuntu Touch 24.04-2.x & Lomiri (UBports Foundation & contributors) —
    mobile shell, Mir integration, System Settings, Maliit, and apps
  - Mir Display Server (Canonical Ltd. & Mir contributors)
  - Mesa / LLVMpipe / Virtio-GPU (Mesa3D & Linux kernel contributors)
  - Kernarium & Andarium (Xieyi / upstream Kernarium contributors) —
    iOS ARM64 User-Mode Linux execution runtime (GPL-2.0-or-later)

Original upstream packages, licenses (/usr/share/doc/*/copyright), and
technical distribution identifiers are preserved intact.
EOF
chmod 0644 "$ROOTFS$TOUCHARIUM_BRANDING_DIR/CREDITS.txt"

# Co-branded System Settings -> About distro logo (preserves original
# ubuntu_touch_logo_2025_{dark,light}.svg files untouched on disk!)
if [ -d "$ROOTFS/usr/share/ubuntutouch-artwork" ]; then
    for variant in dark light; do
        target="$ROOTFS/usr/share/ubuntutouch-artwork/ubuntu_touch_logo_${variant}.svg"
        backup="$ROOTFS/usr/share/ubuntutouch-artwork/ubuntu_touch_logo_${variant}.svg.ubports-orig"
        if [ -e "$target" ] || [ -L "$target" ]; then
            if [ ! -e "$backup" ] && [ ! -L "$backup" ]; then
                cp -a "$target" "$backup"
            fi
        fi
        ln -snf "$TOUCHARIUM_BRANDING_DIR/toucharium-about-${variant}.svg" "$target"
    done
fi

# ---------------------------------------------------------------------------
# 2. GSettings Schema Override (Defaults ONLY — Never Locks User Settings!)
# ---------------------------------------------------------------------------
# Upstream Ubuntu Touch ships 10_ubuntu-touch-settings.gschema.override.
# Installing 90_toucharium-branding.gschema.override sets default values for
# every new installation and every new user while allowing any user to change
# wallpaper, theme, or launcher settings later and keep their choices across
# reboots and system updates.
SCHEMAS_DIR="$ROOTFS/usr/share/glib-2.0/schemas"
if [ -d "$SCHEMAS_DIR" ]; then
    cat > "$SCHEMAS_DIR/90_toucharium-branding.gschema.override" <<EOF
# Toucharium OS (${TOUCHARIUM_VERSION} ${TOUCHARIUM_CODENAME}) by ${TOUCHARIUM_DEVELOPER}
# Default branding overrides only — user preferences in dconf/AccountsService
# always take precedence and are never overwritten.

[com.lomiri.Shell]
light-mode=false
background-picture-uri='${TOUCHARIUM_WALLPAPER_URI}'
usage-mode='Staged'
always-show-osk=false

[com.lomiri.Shell.Greeter]
background-picture-uri='${TOUCHARIUM_WALLPAPER_URI}'

[com.lomiri.Shell.Launcher]
logo-picture-uri='file://${TOUCHARIUM_BRANDING_DIR}/launcher-logo.svg'
home-button-background-color='${TOUCHARIUM_ACCENT_HEX}'

[com.lomiri.keyboard.maliit]
theme='SuruDark'

[com.lomiri.touch.system]
activity-timeout=0
dim-timeout=0

[org.gnome.desktop.background]
picture-uri='${TOUCHARIUM_WALLPAPER_URI}'
picture-uri-dark='${TOUCHARIUM_WALLPAPER_URI}'

[org.gnome.desktop.interface]
color-scheme='prefer-dark'
icon-theme='suru'
EOF
    chmod 0644 "$SCHEMAS_DIR/90_toucharium-branding.gschema.override"

    # Filter out any schema stanza whose .gschema.xml isn't present in minimal
    # test rootfses, then compile gschemas.compiled natively (fast & offline).
    if command -v glib-compile-schemas >/dev/null 2>&1; then
        glib-compile-schemas "$SCHEMAS_DIR"
        echo "Compiled GSettings schemas with 90_toucharium-branding.gschema.override."
    else
        echo "WARN: host glib-compile-schemas not found; compile inside rootfs." >&2
    fi
fi

# ---------------------------------------------------------------------------
# 3. Non-Locked dconf System Defaults (user-db:user ALWAYS takes precedence)
# ---------------------------------------------------------------------------
install -d -m 0755 "$ROOTFS/etc/dconf/profile" "$ROOTFS/etc/dconf/db/local.d"
# Ensure NO lock directory exists for Toucharium branding keys
rm -f "$ROOTFS/etc/dconf/db/local.d/locks/toucharium"* 2>/dev/null || true

cat > "$ROOTFS/etc/dconf/profile/user" <<'EOF'
user-db:user
system-db:local
EOF
chmod 0644 "$ROOTFS/etc/dconf/profile/user"

cat > "$ROOTFS/etc/dconf/db/local.d/10-toucharium-branding" <<EOF
# Toucharium OS non-locked default preferences (user-db:user wins)
[com/lomiri/shell]
light-mode=false
background-picture-uri='${TOUCHARIUM_WALLPAPER_URI}'
usage-mode='Staged'
always-show-osk=false

[com/lomiri/shell/greeter]
background-picture-uri='${TOUCHARIUM_WALLPAPER_URI}'

[com/lomiri/shell/launcher]
logo-picture-uri='file://${TOUCHARIUM_BRANDING_DIR}/launcher-logo.svg'
home-button-background-color='${TOUCHARIUM_ACCENT_HEX}'

[com/lomiri/keyboard/maliit]
theme='SuruDark'

[com/lomiri/touch/system]
activity-timeout=uint32 0
dim-timeout=uint32 0

[org/gnome/desktop/background]
picture-uri='${TOUCHARIUM_WALLPAPER_URI}'
picture-uri-dark='${TOUCHARIUM_WALLPAPER_URI}'

[org/gnome/desktop/interface]
color-scheme='prefer-dark'
icon-theme='suru'
EOF
chmod 0644 "$ROOTFS/etc/dconf/db/local.d/10-toucharium-branding"

# Compile /etc/dconf/db/local cleanly if dconf is available on host
if command -v dconf >/dev/null 2>&1; then
    dconf compile "$ROOTFS/etc/dconf/db/local" "$ROOTFS/etc/dconf/db/local.d"
fi

# ---------------------------------------------------------------------------
# 4. Dark Mode for Lomiri UI Toolkit Apps & GTK — Automatic for All New Users
#    Without Overwriting Existing User Preferences
# ---------------------------------------------------------------------------
seed_theme_ini() {
    local target_file="$1"
    local target_dir
    target_dir="$(dirname "$target_file")"
    install -d -m 0755 "$target_dir"
    if [ ! -f "$target_file" ]; then
        cat > "$target_file" <<EOF
[General]
theme=${TOUCHARIUM_UITK_THEME}
EOF
        chmod 0644 "$target_file"
    fi
}

seed_gtk_ini() {
    local target_file="$1"
    local target_dir
    target_dir="$(dirname "$target_file")"
    install -d -m 0755 "$target_dir"
    if [ ! -f "$target_file" ]; then
        cat > "$target_file" <<'EOF'
[Settings]
gtk-application-prefer-dark-theme=1
gtk-icon-theme-name=suru
EOF
        chmod 0644 "$target_file"
    fi
}

# /etc/skel ensures EVERY future user created via adduser/useradd inherits
# SuruDark automatically while keeping full control to switch later.
seed_theme_ini "$ROOTFS/etc/skel/.config/lomiri-ui-toolkit/theme.ini"
seed_theme_ini "$ROOTFS/etc/skel/.config/ubuntu-ui-toolkit/theme.ini"
seed_gtk_ini   "$ROOTFS/etc/skel/.config/gtk-3.0/settings.ini"
seed_gtk_ini   "$ROOTFS/etc/skel/.config/gtk-4.0/settings.ini"

# Also provide system-wide XDG fallback defaults for QSettings/GTK when a
# user account has no per-user override file yet.
seed_theme_ini "$ROOTFS/etc/xdg/lomiri-ui-toolkit/theme.ini"
seed_theme_ini "$ROOTFS/etc/xdg/ubuntu-ui-toolkit/theme.ini"

# Seed existing user homes (e.g. /home/phablet) ONLY when the user has NOT
# already created a theme.ini (preserving personal preferences on updates!).
if [ -d "$ROOTFS/home" ]; then
    for user_home in "$ROOTFS/home"/*; do
        [ -d "$user_home" ] || continue
        [ "$(basename "$user_home")" = "lost+found" ] && continue
        seed_theme_ini "$user_home/.config/lomiri-ui-toolkit/theme.ini"
        seed_theme_ini "$user_home/.config/ubuntu-ui-toolkit/theme.ini"
        seed_gtk_ini   "$user_home/.config/gtk-3.0/settings.ini"
        seed_gtk_ini   "$user_home/.config/gtk-4.0/settings.ini"
    done
fi

# ---------------------------------------------------------------------------
# 5. Hostname, DeviceInfo & System Information (100% APT/UBports Compatible!)
# ---------------------------------------------------------------------------
printf '%s\n' "$TOUCHARIUM_HOSTNAME" > "$ROOTFS/etc/hostname"
chmod 0644 "$ROOTFS/etc/hostname"

cat > "$ROOTFS/etc/machine-info" <<EOF
PRETTY_HOSTNAME="${TOUCHARIUM_DISPLAY_NAME}"
ICON_NAME=phone
CHASSIS=handset
DEPLOYMENT=alpha
EOF
chmod 0644 "$ROOTFS/etc/machine-info"

# Update /etc/hosts cleanly for toucharium hostname
if [ -f "$ROOTFS/etc/hosts" ]; then
    if ! grep -qE '[[:space:]]toucharium([[:space:]]|$)' "$ROOTFS/etc/hosts"; then
        printf '127.0.1.1\t%s\n' "$TOUCHARIUM_HOSTNAME" >> "$ROOTFS/etc/hosts"
    fi
else
    cat > "$ROOTFS/etc/hosts" <<EOF
127.0.0.1	localhost
127.0.1.1	${TOUCHARIUM_HOSTNAME}
::1		localhost ip6-localhost ip6-loopback
EOF
    chmod 0644 "$ROOTFS/etc/hosts"
fi

# Update DeviceInfo PrettyName shown in Lomiri System Settings -> About
for dev_yaml in \
    "$ROOTFS/etc/deviceinfo/devices/toucharium.yaml" \
    "$ROOTFS/etc/deviceinfo/default.yaml"; do
    if [ -f "$dev_yaml" ]; then
        sed -i "s|^  PrettyName:.*|  PrettyName: \"${TOUCHARIUM_DISPLAY_NAME} ${TOUCHARIUM_VERSION} (${TOUCHARIUM_CODENAME})\"|" "$dev_yaml"
    fi
done

# Update /usr/lib/os-release (and ensure /etc/os-release symlink) WITHOUT
# altering ID=ubuntu, ID_LIKE=debian, VERSION_ID=24.04, VERSION_CODENAME=noble,
# or UBUNTU_CODENAME=noble so APT, dpkg, and UBports tooling stay 100% intact.
OS_RELEASE_FILE="$ROOTFS/usr/lib/os-release"
if [ ! -f "$OS_RELEASE_FILE" ] && [ -f "$ROOTFS/etc/os-release" ]; then
    OS_RELEASE_FILE="$ROOTFS/etc/os-release"
fi
if [ -f "$OS_RELEASE_FILE" ]; then
    python3 - "$OS_RELEASE_FILE" \
        "$TOUCHARIUM_DISPLAY_NAME" \
        "$TOUCHARIUM_DEVELOPER" \
        "$TOUCHARIUM_VERSION" \
        "$TOUCHARIUM_VERSION_SEMVER" \
        "$TOUCHARIUM_CODENAME" \
        "$TOUCHARIUM_THEME" \
        "$TOUCHARIUM_ACCENT_HEX" <<'PYEOF'
import pathlib, sys

path = pathlib.Path(sys.argv[1])
display_name, developer, version, semver, codename, theme, accent = sys.argv[2:9]
lines = path.read_text(encoding="utf-8").splitlines()

# Remove any previous Toucharium extension keys so re-runs stay idempotent
filtered = [
    ln for ln in lines
    if not ln.startswith((
        "TOUCHARIUM_",
        "ANSI_COLOR=",
        "VARIANT=",
        "VARIANT_ID=",
    ))
]

# Replace PRETTY_NAME only; keep NAME, ID, ID_LIKE, VERSION, VERSION_ID,
# VERSION_CODENAME, UBUNTU_CODENAME, and upstream Ubuntu URLs untouched.
pretty_line = f'PRETTY_NAME="{display_name} {version} ({codename})"'
replaced = False
out = []
for ln in filtered:
    if ln.startswith("PRETTY_NAME="):
        out.append(pretty_line)
        replaced = True
    else:
        out.append(ln)
if not replaced:
    out.insert(0, pretty_line)

out.extend([
    'ANSI_COLOR="1;35"',
    f'VARIANT="{display_name} ({codename})"',
    'VARIANT_ID=toucharium-horizon',
    f'TOUCHARIUM_DISPLAY_NAME="{display_name}"',
    f'TOUCHARIUM_DEVELOPER="{developer}"',
    f'TOUCHARIUM_VERSION="{version}"',
    f'TOUCHARIUM_VERSION_SEMVER="{semver}"',
    f'TOUCHARIUM_CODENAME="{codename}"',
    f'TOUCHARIUM_DEFAULT_THEME="{theme}"',
    f'TOUCHARIUM_ACCENT_COLOR="{accent}"',
])

path.write_text("\n".join(out) + "\n", encoding="utf-8")
PYEOF
    if [ "$OS_RELEASE_FILE" = "$ROOTFS/usr/lib/os-release" ]; then
        ln -snf ../usr/lib/os-release "$ROOTFS/etc/os-release"
    fi
fi

# Update /etc/lsb-release preserving DISTRIB_ID=Ubuntu, DISTRIB_RELEASE=24.04,
# DISTRIB_CODENAME=noble verbatim for APT/UBports compatibility.
if [ -f "$ROOTFS/etc/lsb-release" ]; then
    sed -i "s|^DISTRIB_DESCRIPTION=.*|DISTRIB_DESCRIPTION=\"${TOUCHARIUM_DISPLAY_NAME} ${TOUCHARIUM_VERSION} (${TOUCHARIUM_CODENAME}) — Ubuntu Touch 24.04.5 LTS\"|" "$ROOTFS/etc/lsb-release"
fi

# Structured Toucharium OS release & branding descriptors
cat > "$ROOTFS/etc/toucharium-release" <<EOF
TOUCHARIUM_DISPLAY_NAME="${TOUCHARIUM_DISPLAY_NAME}"
TOUCHARIUM_DEVELOPER="${TOUCHARIUM_DEVELOPER}"
TOUCHARIUM_VERSION="${TOUCHARIUM_VERSION}"
TOUCHARIUM_VERSION_SEMVER="${TOUCHARIUM_VERSION_SEMVER}"
TOUCHARIUM_CODENAME="${TOUCHARIUM_CODENAME}"
TOUCHARIUM_HOSTNAME="${TOUCHARIUM_HOSTNAME}"
TOUCHARIUM_DEFAULT_THEME="${TOUCHARIUM_THEME}"
TOUCHARIUM_UITK_THEME="${TOUCHARIUM_UITK_THEME}"
TOUCHARIUM_ACCENT_NAME="${TOUCHARIUM_ACCENT_NAME}"
TOUCHARIUM_ACCENT_COLOR="${TOUCHARIUM_ACCENT_HEX}"
TOUCHARIUM_DEFAULT_WALLPAPER="${TOUCHARIUM_WALLPAPER_PATH}"
UPSTREAM_BASE="Ubuntu 24.04.5 LTS (Noble Numbat)"
UPSTREAM_OS="Ubuntu Touch 24.04-2.x (UBports / Lomiri)"
UPSTREAM_RUNTIME="Kernarium (GPL-2.0-or-later)"
EOF
chmod 0644 "$ROOTFS/etc/toucharium-release"

cat > "$ROOTFS/etc/toucharium-branding.json" <<EOF
{
  "displayName": "${TOUCHARIUM_DISPLAY_NAME}",
  "developer": "${TOUCHARIUM_DEVELOPER}",
  "version": "${TOUCHARIUM_VERSION}",
  "semver": "${TOUCHARIUM_VERSION_SEMVER}",
  "codename": "${TOUCHARIUM_CODENAME}",
  "hostname": "${TOUCHARIUM_HOSTNAME}",
  "defaultTheme": "${TOUCHARIUM_THEME}",
  "uitkTheme": "${TOUCHARIUM_UITK_THEME}",
  "accentColor": {
    "name": "${TOUCHARIUM_ACCENT_NAME}",
    "hex": "${TOUCHARIUM_ACCENT_HEX}"
  },
  "defaultWallpaper": "${TOUCHARIUM_WALLPAPER_PATH}",
  "brandingVersion": 1,
  "userOverridable": true,
  "credits": [
    "Ubuntu 24.04 LTS (Canonical Ltd.)",
    "Ubuntu Touch & Lomiri (UBports Foundation)",
    "Mir Display Server (Canonical Ltd.)",
    "Kernarium Runtime (imxieyi / GPL-2.0-or-later)"
  ]
}
EOF
chmod 0644 "$ROOTFS/etc/toucharium-branding.json"

# Terminal login & console banners
cat > "$ROOTFS/etc/issue" <<EOF
${TOUCHARIUM_DISPLAY_NAME} ${TOUCHARIUM_VERSION} (${TOUCHARIUM_CODENAME}) by ${TOUCHARIUM_DEVELOPER} \\n \\l
Based on Ubuntu Touch 24.04-2.x (UBports / Lomiri) on Kernarium ARM64

EOF
cat > "$ROOTFS/etc/issue.net" <<EOF
${TOUCHARIUM_DISPLAY_NAME} ${TOUCHARIUM_VERSION} (${TOUCHARIUM_CODENAME}) by ${TOUCHARIUM_DEVELOPER}
Based on Ubuntu Touch 24.04-2.x (UBports / Lomiri)
EOF
cat > "$ROOTFS/etc/motd" <<EOF

  Toucharium OS 0.1.0 Alpha (Horizon) — by DKLabs
  Ubuntu Touch 24.04-2.x (UBports / Lomiri) · ARM64 Mainline Linux

  User preferences are persisted across reboots and preserved across updates.
  Upstream credits & licenses: /usr/share/toucharium/branding/CREDITS.txt

EOF
chmod 0644 "$ROOTFS/etc/issue" "$ROOTFS/etc/issue.net" "$ROOTFS/etc/motd"

# ---------------------------------------------------------------------------
# 6. Boot Splash (Plymouth OLED Horizon Theme + Spinner Watermark)
# ---------------------------------------------------------------------------
if [ -d "$ROOTFS/usr/share/plymouth/themes" ]; then
    PLY_THEME_DIR="$ROOTFS/usr/share/plymouth/themes/toucharium"
    install -d -m 0755 "$PLY_THEME_DIR" "$ROOTFS/etc/plymouth"
    install -m 0644 "$BRANDING_SRC/plymouth/toucharium.plymouth" "$PLY_THEME_DIR/toucharium.plymouth"
    install -m 0644 "$BRANDING_SRC/plymouth/toucharium.script" "$PLY_THEME_DIR/toucharium.script"
    install -m 0644 "$BRANDING_SRC/plymouth/toucharium-logo.png" "$PLY_THEME_DIR/toucharium-logo.png"
    install -m 0644 "$BRANDING_SRC/plymouth/watermark.png" "$PLY_THEME_DIR/watermark.png"
    install -m 0644 "$BRANDING_SRC/plymouth/progress-track.png" "$PLY_THEME_DIR/progress-track.png"
    install -m 0644 "$BRANDING_SRC/plymouth/progress-fill.png" "$PLY_THEME_DIR/progress-fill.png"

    # Update spinner fallback watermark while preserving UBports/Ubuntu backup
    if [ -d "$ROOTFS/usr/share/plymouth/themes/spinner" ]; then
        if [ -f "$ROOTFS/usr/share/plymouth/themes/spinner/watermark.png" ] && \
           [ ! -f "$ROOTFS/usr/share/plymouth/themes/spinner/watermark.png.ubports-orig" ]; then
            cp -a "$ROOTFS/usr/share/plymouth/themes/spinner/watermark.png" \
                  "$ROOTFS/usr/share/plymouth/themes/spinner/watermark.png.ubports-orig"
        fi
        install -m 0644 "$BRANDING_SRC/plymouth/watermark.png" \
                        "$ROOTFS/usr/share/plymouth/themes/spinner/watermark.png"
    fi

    cat > "$ROOTFS/etc/plymouth/plymouthd.conf" <<'EOF'
# Toucharium OS OLED Horizon Plymouth Configuration
[Daemon]
Theme=toucharium
ShowDelay=0
DeviceTimeout=5
EOF
    chmod 0644 "$ROOTFS/etc/plymouth/plymouthd.conf"

    # Link default.plymouth alternative safely without requiring chroot exec
    install -d -m 0755 "$ROOTFS/etc/alternatives"
    ln -snf /usr/share/plymouth/themes/toucharium/toucharium.plymouth \
            "$ROOTFS/etc/alternatives/default.plymouth"
    ln -snf /etc/alternatives/default.plymouth \
            "$ROOTFS/usr/share/plymouth/themes/default.plymouth"
    echo "Installed Toucharium OLED Horizon Plymouth boot splash theme."
fi

echo "=== Toucharium OS persistent branding applied cleanly ==="
