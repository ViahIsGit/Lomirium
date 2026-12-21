#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Compile on the native ARM64 builder against the exact Arch headers and libraries.
# Only the host compiler and protocol generator execute during this step.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
root=$(realpath "$1")
test "$(uname -m)" = aarch64
test "$(git -C "$2" rev-parse HEAD)" = ecb3e50a5a93f8281f9ac12159dd1190909ae03d
git -C "$2" apply --check "$here/desktop.patch"
git -C "$2" apply "$here/desktop.patch"
cd "$2/ztmetro"
cp "$here/zyrium-pages.h" settings/
cp "$here/zyrium-link.h" .
proto="$root/usr/share/wayland-protocols/stable"
wayland-scanner server-header "$proto/xdg-shell/xdg-shell.xml" xdg-shell-protocol.h
for name in xdg-shell viewporter; do
    xml="$proto/$name/$name.xml"
    wayland-scanner client-header "$xml" "core/$name-client-protocol.h"
    wayland-scanner private-code "$xml" "core/$name-protocol.c"
done
flags=(--sysroot="$root" -std=c11 -O2 -Wall -Wno-unused-parameter -DHAVE_ZTOS_IAL
       -I"$root/usr/lib/glib-2.0/include" -L"$root/usr/lib" -Wl,-rpath-link,"$root/usr/lib")
for inc in wlroots-0.20 glib-2.0 libdrm pixman-1 cairo pango-1.0 gdk-pixbuf-2.0 \
           harfbuzz freetype2 libpng16 librsvg-2.0 fribidi; do
    flags+=("-I$root/usr/include/$inc")
done
common=(retro/dotmatrix.c retro/dm-chrome.c retro/dm-wrap.c
    -Wl,--wrap=cairo_fill,--wrap=cairo_fill_preserve,--wrap=cairo_stroke,--wrap=cairo_stroke_preserve,--wrap=cairo_paint
    -lztos-ial -lxkbcommon -lEGL -lGLESv2 -lrsvg-2 -lgdk_pixbuf-2.0 -lpangocairo-1.0 -lpango-1.0
    -lgobject-2.0 -lglib-2.0 -lcairo -lm -pthread)
gcc "${flags[@]}" -Icore -o settings/ztsettings settings/ztsettings.c core/zrnmetrocore.c \
    core/zrnmetrogpu.c core/xdg-shell-protocol.c core/viewporter-protocol.c \
    "${common[@]}" -lwayland-client -lwayland-egl
gcc "${flags[@]}" -I. -DWLR_USE_UNSTABLE -o ztmetro ztmetro.c retro/dm-launcher.c \
    "${common[@]}" -lwlroots-0.20 -lwayland-server -lpixman-1 -ldrm
for bin in ztmetro settings/ztsettings; do
    readelf -h "$bin" | grep AArch64
    readelf -d "$bin" | grep NEEDED
done
