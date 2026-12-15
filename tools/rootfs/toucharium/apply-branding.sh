#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-or-later
#
# Lomirium OS Persistent Branding Layer
# Maintained by DKLabs (Horizon — 0.1.1 Alpha)
#
# Applies persistent, offline-first default branding to a Lomirium ARM64
# Ubuntu Touch rootfs without breaking Ubuntu/UBports APT compatibility or
# locking/overwriting personal user preferences during updates.
#
# Usage:
#   apply-branding.sh --root /path/to/rootfs [--dry-run]

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
BRANDING_SRC="${BRANDING_SRC:-$SCRIPT_DIR/branding}"

# Official Lomirium OS branding identity
LOMIRIUM_DISPLAY_NAME="Lomirium OS"
LOMIRIUM_DEVELOPER="DKLabs"
LOMIRIUM_VERSION="0.1.1 Alpha"
LOMIRIUM_VERSION_SEMVER="0.1.1-alpha"
LOMIRIUM_CODENAME="Horizon"
LOMIRIUM_HOSTNAME="lomirium"
LOMIRIUM_THEME="dark"
LOMIRIUM_UITK_THEME="Lomiri.Components.Themes.SuruDark"
LOMIRIUM_ACCENT_NAME="purple"
LOMIRIUM_ACCENT_HEX="#8B5CF6"
LOMIRIUM_WALLPAPER_NAME="lomirium-horizon-oled.png"
LOMIRIUM_WALLPAPER_PATH="/usr/share/backgrounds/${LOMIRIUM_WALLPAPER_NAME}"
LOMIRIUM_WALLPAPER_URI="file://${LOMIRIUM_WALLPAPER_PATH}"
LOMIRIUM_BRANDING_DIR="/usr/share/lomirium/branding"

ROOTFS=""
DRY_RUN=0

usage() {
    cat <<EOF
Usage: $(basename "$0") --root <rootfs_dir> [--dry-run]

Applies persistent Lomirium OS branding defaults to an ARM64 Ubuntu Touch rootfs.
EOF
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        --root) ROOTFS="${2:-}"; shift 2 ;;
        --dry-run) DRY_RUN=1; shift ;;
        -h|--help) usage; exit 0 ;;
        *) echo "ERROR: Unknown argument: $1" >&2; usage >&2; exit 2 ;;
    esac
done

if [ -z "$ROOTFS" ] || [ ! -d "$ROOTFS" ]; then
    echo "ERROR: --root must point to an existing rootfs directory (got: '${ROOTFS}')." >&2
    exit 1
fi

for required in \
    "$BRANDING_SRC/$LOMIRIUM_WALLPAPER_NAME" \
    "$BRANDING_SRC/launcher-logo.svg" \
    "$BRANDING_SRC/lomirium-about-dark.svg" \
    "$BRANDING_SRC/lomirium-about-light.svg" \
    "$BRANDING_SRC/plymouth/lomirium.plymouth" \
    "$BRANDING_SRC/plymouth/lomirium.script" \
    "$BRANDING_SRC/plymouth/lomirium-logo.png" \
    "$BRANDING_SRC/plymouth/watermark.png" \
    "$BRANDING_SRC/plymouth/progress-track.png" \
    "$BRANDING_SRC/plymouth/progress-fill.png"; do
    if [ ! -f "$required" ]; then
        echo "ERROR: Missing branding asset: $required" >&2
        exit 1
    fi
done

if [ "$DRY_RUN" -eq 1 ]; then
    echo "[dry-run] Would apply ${LOMIRIUM_DISPLAY_NAME} (${LOMIRIUM_VERSION} ${LOMIRIUM_CODENAME}) branding to: $ROOTFS"
    exit 0
fi

echo "=== Applying ${LOMIRIUM_DISPLAY_NAME} persistent branding (${LOMIRIUM_VERSION} ${LOMIRIUM_CODENAME}) to ${ROOTFS} ==="

# ---------------------------------------------------------------------------
# 1. Exclusive High-Resolution OLED Wallpaper & Horizon Vector Branding
# ---------------------------------------------------------------------------
install -d -m 0755 "$ROOTFS/usr/share/backgrounds"
install -m 0644 "$BRANDING_SRC/$LOMIRIUM_WALLPAPER_NAME" "$ROOTFS$LOMIRIUM_WALLPAPER_PATH"
# Remove stale pre-migration filename if present so Background picker stays clean
rm -f "$ROOTFS/usr/share/backgrounds/toucharium-horizon-oled.png"

install -d -m 0755 "$ROOTFS$LOMIRIUM_BRANDING_DIR"
install -m 0644 "$BRANDING_SRC/launcher-logo.svg" "$ROOTFS$LOMIRIUM_BRANDING_DIR/launcher-logo.svg"
install -m 0644 "$BRANDING_SRC/lomirium-about-dark.svg" "$ROOTFS$LOMIRIUM_BRANDING_DIR/lomirium-about-dark.svg"
install -m 0644 "$BRANDING_SRC/lomirium-about-light.svg" "$ROOTFS$LOMIRIUM_BRANDING_DIR/lomirium-about-light.svg"
install -m 0644 "$BRANDING_SRC/lomirium-horizon-oled.svg" "$ROOTFS$LOMIRIUM_BRANDING_DIR/lomirium-horizon-oled.svg"

cat > "$ROOTFS$LOMIRIUM_BRANDING_DIR/CREDITS.txt" <<'EOF'
Lomirium OS (0.1.1 Alpha — Horizon)
Lomirium — Ubuntu Touch on iOS. Free and open source.
Maintained by DKLabs

Lomirium OS is a free, open-source distribution branding and virtualized
mainline Linux runtime layer built on top of:
  - Ubuntu 24.04.5 LTS (Canonical Ltd.) — base userspace & APT repositories
  - Ubuntu Touch 24.04-2.x & Lomiri (UBports Foundation & contributors) —
    mobile shell, Mir integration, System Settings, Maliit, and apps
  - Mir Display Server (Canonical Ltd. & Mir contributors)
  - Mesa / LLVMpipe / Virtio-GPU (Mesa3D & Linux kernel contributors)
  - Kernarium & Andarium (imxieyi / Kernarium contributors, GPL-2.0-or-later)
  - Selective GPL-2.0-or-later Ubuntu Touch virtual-device compatibility
    components adapted from kobewang126/Kernarium (see UPSTREAM.md)

Original upstream packages, licenses (/usr/share/doc/*/copyright), and
technical distribution identifiers are preserved intact.
EOF
chmod 0644 "$ROOTFS$LOMIRIUM_BRANDING_DIR/CREDITS.txt"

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
        ln -snf "$LOMIRIUM_BRANDING_DIR/lomirium-about-${variant}.svg" "$target"
    done
fi

# ---------------------------------------------------------------------------
# 2. GSettings Schema Override (Defaults ONLY — Never Locks User Settings!)
# ---------------------------------------------------------------------------
SCHEMAS_DIR="$ROOTFS/usr/share/glib-2.0/schemas"
if [ -d "$SCHEMAS_DIR" ]; then
    rm -f "$SCHEMAS_DIR/90_toucharium-branding.gschema.override"
    cat > "$SCHEMAS_DIR/90_lomirium-branding.gschema.override" <<EOF
# Lomirium OS (${LOMIRIUM_VERSION} ${LOMIRIUM_CODENAME}) by ${LOMIRIUM_DEVELOPER}
# Default branding overrides only — user preferences in dconf/AccountsService
# always take precedence and are never overwritten.

[com.lomiri.Shell]
light-mode=false
background-picture-uri='${LOMIRIUM_WALLPAPER_URI}'
usage-mode='Staged'
always-show-osk=false

[com.lomiri.Shell.Greeter]
background-picture-uri='${LOMIRIUM_WALLPAPER_URI}'

[com.lomiri.Shell.Launcher]
logo-picture-uri='file://${LOMIRIUM_BRANDING_DIR}/launcher-logo.svg'
home-button-background-color='${LOMIRIUM_ACCENT_HEX}'

[com.lomiri.keyboard.maliit]
theme='SuruDark'

[com.lomiri.touch.system]
activity-timeout=0
dim-timeout=0

[org.gnome.desktop.background]
picture-uri='${LOMIRIUM_WALLPAPER_URI}'
picture-uri-dark='${LOMIRIUM_WALLPAPER_URI}'

[org.gnome.desktop.interface]
color-scheme='prefer-dark'
icon-theme='suru'
EOF
    chmod 0644 "$SCHEMAS_DIR/90_lomirium-branding.gschema.override"

    if command -v glib-compile-schemas >/dev/null 2>&1; then
        glib-compile-schemas "$SCHEMAS_DIR"
        echo "Compiled GSettings schemas with 90_lomirium-branding.gschema.override."
    fi
fi

# ---------------------------------------------------------------------------
# 3. Non-Locked dconf System Defaults (user-db:user ALWAYS takes precedence)
# ---------------------------------------------------------------------------
install -d -m 0755 "$ROOTFS/etc/dconf/profile" "$ROOTFS/etc/dconf/db/local.d"
rm -f "$ROOTFS/etc/dconf/db/local.d/10-toucharium-branding" 2>/dev/null || true
rm -f "$ROOTFS/etc/dconf/db/local.d/locks/lomirium"* "$ROOTFS/etc/dconf/db/local.d/locks/toucharium"* 2>/dev/null || true

cat > "$ROOTFS/etc/dconf/profile/user" <<'EOF'
user-db:user
system-db:local
EOF
chmod 0644 "$ROOTFS/etc/dconf/profile/user"

cat > "$ROOTFS/etc/dconf/db/local.d/10-lomirium-branding" <<EOF
# Lomirium OS non-locked default preferences (user-db:user wins)
[com/lomiri/shell]
light-mode=false
background-picture-uri='${LOMIRIUM_WALLPAPER_URI}'
usage-mode='Staged'
always-show-osk=false

[com/lomiri/shell/greeter]
background-picture-uri='${LOMIRIUM_WALLPAPER_URI}'

[com/lomiri/shell/launcher]
logo-picture-uri='file://${LOMIRIUM_BRANDING_DIR}/launcher-logo.svg'
home-button-background-color='${LOMIRIUM_ACCENT_HEX}'

[com/lomiri/keyboard/maliit]
theme='SuruDark'

[com/lomiri/touch/system]
activity-timeout=uint32 0
dim-timeout=uint32 0

[org/gnome/desktop/background]
picture-uri='${LOMIRIUM_WALLPAPER_URI}'
picture-uri-dark='${LOMIRIUM_WALLPAPER_URI}'

[org/gnome/desktop/interface]
color-scheme='prefer-dark'
icon-theme='suru'
EOF
chmod 0644 "$ROOTFS/etc/dconf/db/local.d/10-lomirium-branding"

if command -v dconf >/dev/null 2>&1; then
    dconf compile "$ROOTFS/etc/dconf/db/local" "$ROOTFS/etc/dconf/db/local.d"
fi

# ---------------------------------------------------------------------------
# 4. Dark Mode for Lomiri UI Toolkit Apps & GTK — Automatic for All New Users
#    Without Overwriting Existing User Preferences
# ---------------------------------------------------------------------------
seed_theme_ini() {
    local target_file="$1"
    install -d -m 0755 "$(dirname "$target_file")"
    if [ ! -f "$target_file" ]; then
        cat > "$target_file" <<EOF
[General]
theme=${LOMIRIUM_UITK_THEME}
EOF
        chmod 0644 "$target_file"
    fi
}

seed_gtk_ini() {
    local target_file="$1"
    install -d -m 0755 "$(dirname "$target_file")"
    if [ ! -f "$target_file" ]; then
        cat > "$target_file" <<'EOF'
[Settings]
gtk-application-prefer-dark-theme=1
gtk-icon-theme-name=suru
EOF
        chmod 0644 "$target_file"
    fi
}

seed_theme_ini "$ROOTFS/etc/skel/.config/lomiri-ui-toolkit/theme.ini"
seed_theme_ini "$ROOTFS/etc/skel/.config/ubuntu-ui-toolkit/theme.ini"
seed_gtk_ini   "$ROOTFS/etc/skel/.config/gtk-3.0/settings.ini"
seed_gtk_ini   "$ROOTFS/etc/skel/.config/gtk-4.0/settings.ini"
seed_theme_ini "$ROOTFS/etc/xdg/lomiri-ui-toolkit/theme.ini"
seed_theme_ini "$ROOTFS/etc/xdg/ubuntu-ui-toolkit/theme.ini"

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
printf '%s\n' "$LOMIRIUM_HOSTNAME" > "$ROOTFS/etc/hostname"
chmod 0644 "$ROOTFS/etc/hostname"

cat > "$ROOTFS/etc/machine-info" <<EOF
PRETTY_HOSTNAME="${LOMIRIUM_DISPLAY_NAME}"
ICON_NAME=phone
CHASSIS=handset
DEPLOYMENT=alpha
EOF
chmod 0644 "$ROOTFS/etc/machine-info"

cat > "$ROOTFS/etc/hosts" <<EOF
127.0.0.1	localhost
127.0.1.1	${LOMIRIUM_HOSTNAME}
::1		localhost ip6-localhost ip6-loopback
EOF
chmod 0644 "$ROOTFS/etc/hosts"

for dev_yaml in \
    "$ROOTFS/etc/deviceinfo/devices/lomirium.yaml" \
    "$ROOTFS/etc/deviceinfo/devices/toucharium.yaml" \
    "$ROOTFS/etc/deviceinfo/default.yaml"; do
    if [ -f "$dev_yaml" ]; then
        sed -i "s|PrettyName:.*|PrettyName: \"${LOMIRIUM_DISPLAY_NAME} ${LOMIRIUM_VERSION} (${LOMIRIUM_CODENAME})\"|" "$dev_yaml"
    fi
done

# Preserve ID=ubuntu, ID_LIKE=debian, VERSION_ID=24.04, VERSION_CODENAME=noble,
# UBUNTU_CODENAME=noble verbatim so APT/dpkg/UBports stay 100% compatible!
OS_RELEASE_FILE="$ROOTFS/usr/lib/os-release"
if [ ! -f "$OS_RELEASE_FILE" ] && [ -f "$ROOTFS/etc/os-release" ]; then
    OS_RELEASE_FILE="$ROOTFS/etc/os-release"
fi
if [ -f "$OS_RELEASE_FILE" ]; then
    python3 - "$OS_RELEASE_FILE" \
        "$LOMIRIUM_DISPLAY_NAME" \
        "$LOMIRIUM_DEVELOPER" \
        "$LOMIRIUM_VERSION" \
        "$LOMIRIUM_VERSION_SEMVER" \
        "$LOMIRIUM_CODENAME" \
        "$LOMIRIUM_THEME" \
        "$LOMIRIUM_ACCENT_HEX" <<'PYEOF'
import pathlib, sys

path = pathlib.Path(sys.argv[1])
display_name, developer, version, semver, codename, theme, accent = sys.argv[2:9]
lines = path.read_text(encoding="utf-8").splitlines()

filtered = [
    ln for ln in lines
    if not ln.startswith((
        "TOUCHARIUM_",
        "LOMIRIUM_",
        "ANSI_COLOR=",
        "VARIANT=",
        "VARIANT_ID=",
    ))
]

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
    'VARIANT_ID=lomirium-horizon',
    f'LOMIRIUM_DISPLAY_NAME="{display_name}"',
    f'LOMIRIUM_DEVELOPER="{developer}"',
    f'LOMIRIUM_VERSION="{version}"',
    f'LOMIRIUM_VERSION_SEMVER="{semver}"',
    f'LOMIRIUM_CODENAME="{codename}"',
    f'LOMIRIUM_DEFAULT_THEME="{theme}"',
    f'LOMIRIUM_ACCENT_COLOR="{accent}"',
])

path.write_text("\n".join(out) + "\n", encoding="utf-8")
PYEOF
    if [ "$OS_RELEASE_FILE" = "$ROOTFS/usr/lib/os-release" ]; then
        ln -snf ../usr/lib/os-release "$ROOTFS/etc/os-release"
    fi
fi

if [ -f "$ROOTFS/etc/lsb-release" ]; then
    sed -i "s|^DISTRIB_DESCRIPTION=.*|DISTRIB_DESCRIPTION=\"${LOMIRIUM_DISPLAY_NAME} ${LOMIRIUM_VERSION} (${LOMIRIUM_CODENAME}) — Ubuntu Touch 24.04.5 LTS\"|" "$ROOTFS/etc/lsb-release"
fi

cat > "$ROOTFS/etc/lomirium-release" <<EOF
LOMIRIUM_DISPLAY_NAME="${LOMIRIUM_DISPLAY_NAME}"
LOMIRIUM_DEVELOPER="${LOMIRIUM_DEVELOPER}"
LOMIRIUM_VERSION="${LOMIRIUM_VERSION}"
LOMIRIUM_VERSION_SEMVER="${LOMIRIUM_VERSION_SEMVER}"
LOMIRIUM_CODENAME="${LOMIRIUM_CODENAME}"
LOMIRIUM_HOSTNAME="${LOMIRIUM_HOSTNAME}"
LOMIRIUM_DEFAULT_THEME="${LOMIRIUM_THEME}"
LOMIRIUM_UITK_THEME="${LOMIRIUM_UITK_THEME}"
LOMIRIUM_ACCENT_NAME="${LOMIRIUM_ACCENT_NAME}"
LOMIRIUM_ACCENT_COLOR="${LOMIRIUM_ACCENT_HEX}"
LOMIRIUM_DEFAULT_WALLPAPER="${LOMIRIUM_WALLPAPER_PATH}"
UPSTREAM_BASE="Ubuntu 24.04.5 LTS (Noble Numbat)"
UPSTREAM_OS="Ubuntu Touch 24.04-2.x (UBports / Lomiri)"
UPSTREAM_RUNTIME="Kernarium (GPL-2.0-or-later)"
EOF
chmod 0644 "$ROOTFS/etc/lomirium-release"
# Keep read-only compatibility symlink for legacy tooling during migration
ln -snf lomirium-release "$ROOTFS/etc/toucharium-release"

cat > "$ROOTFS/etc/lomirium-branding.json" <<EOF
{
  "displayName": "${LOMIRIUM_DISPLAY_NAME}",
  "developer": "${LOMIRIUM_DEVELOPER}",
  "version": "${LOMIRIUM_VERSION}",
  "semver": "${LOMIRIUM_VERSION_SEMVER}",
  "codename": "${LOMIRIUM_CODENAME}",
  "hostname": "${LOMIRIUM_HOSTNAME}",
  "defaultTheme": "${LOMIRIUM_THEME}",
  "uitkTheme": "${LOMIRIUM_UITK_THEME}",
  "accentColor": {
    "name": "${LOMIRIUM_ACCENT_NAME}",
    "hex": "${LOMIRIUM_ACCENT_HEX}"
  },
  "defaultWallpaper": "${LOMIRIUM_WALLPAPER_PATH}",
  "brandingVersion": 2,
  "userOverridable": true,
  "credits": [
    "Ubuntu 24.04.5 LTS (Canonical Ltd.)",
    "Ubuntu Touch & Lomiri (UBports Foundation)",
    "Mir Display Server (Canonical Ltd.)",
    "Kernarium Runtime (imxieyi / GPL-2.0-or-later)",
    "Selective virtual-device compatibility components (kobewang126/Kernarium, GPL-2.0-or-later)"
  ]
}
EOF
chmod 0644 "$ROOTFS/etc/lomirium-branding.json"

cat > "$ROOTFS/etc/issue" <<EOF
${LOMIRIUM_DISPLAY_NAME} ${LOMIRIUM_VERSION} (${LOMIRIUM_CODENAME}) by ${LOMIRIUM_DEVELOPER} \\n \\l
Lomirium — Ubuntu Touch on iOS. Free and open source.

EOF
cat > "$ROOTFS/etc/issue.net" <<EOF
${LOMIRIUM_DISPLAY_NAME} ${LOMIRIUM_VERSION} (${LOMIRIUM_CODENAME}) by ${LOMIRIUM_DEVELOPER}
Lomirium — Ubuntu Touch on iOS. Free and open source.
EOF
cat > "$ROOTFS/etc/motd" <<EOF

  Lomirium OS 0.1.1 Alpha (Horizon) — by DKLabs
  Ubuntu Touch 24.04-2.x (UBports / Lomiri) · ARM64 Mainline Linux
  Free and open source. Runs locally and offline.

  Upstream credits & licenses: /usr/share/lomirium/branding/CREDITS.txt

EOF
chmod 0644 "$ROOTFS/etc/issue" "$ROOTFS/etc/issue.net" "$ROOTFS/etc/motd"

# ---------------------------------------------------------------------------
# 6. Boot Splash (Plymouth OLED Horizon Theme + Spinner Watermark)
# ---------------------------------------------------------------------------
if [ -d "$ROOTFS/usr/share/plymouth/themes" ]; then
    PLY_THEME_DIR="$ROOTFS/usr/share/plymouth/themes/lomirium"
    install -d -m 0755 "$PLY_THEME_DIR" "$ROOTFS/etc/plymouth"
    install -m 0644 "$BRANDING_SRC/plymouth/lomirium.plymouth" "$PLY_THEME_DIR/lomirium.plymouth"
    install -m 0644 "$BRANDING_SRC/plymouth/lomirium.script" "$PLY_THEME_DIR/lomirium.script"
    install -m 0644 "$BRANDING_SRC/plymouth/lomirium-logo.png" "$PLY_THEME_DIR/lomirium-logo.png"
    install -m 0644 "$BRANDING_SRC/plymouth/watermark.png" "$PLY_THEME_DIR/watermark.png"
    install -m 0644 "$BRANDING_SRC/plymouth/progress-track.png" "$PLY_THEME_DIR/progress-track.png"
    install -m 0644 "$BRANDING_SRC/plymouth/progress-fill.png" "$PLY_THEME_DIR/progress-fill.png"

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
# Lomirium OS OLED Horizon Plymouth Configuration
[Daemon]
Theme=lomirium
ShowDelay=0
DeviceTimeout=5
EOF
    chmod 0644 "$ROOTFS/etc/plymouth/plymouthd.conf"

    install -d -m 0755 "$ROOTFS/etc/alternatives"
    ln -snf /usr/share/plymouth/themes/lomirium/lomirium.plymouth \
            "$ROOTFS/etc/alternatives/default.plymouth"
    ln -snf /etc/alternatives/default.plymouth \
            "$ROOTFS/usr/share/plymouth/themes/default.plymouth"
    echo "Installed Lomirium OLED Horizon Plymouth boot splash theme."
fi

echo "=== ${LOMIRIUM_DISPLAY_NAME} persistent branding applied cleanly ==="
