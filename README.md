<p align="center"><img src="Branding/Zyrium-Mark.svg" width="144" alt="Zyrium"></p>
<h1 align="center">Zyrium</h1>
<p align="center">ztOS on iPhone · DKLabs · 0.2.1 Alpha · Horizon · Fuji</p>
<p align="center"><a href="README.pt-BR.md">Português</a> · <a href="https://github.com/ViahIsGit/Lomirium/releases/tag/v0.2.1-alpha">Downloads</a> · <a href="ZTOS.md">Technical notes</a> · <a href="BUILD.md">Build</a> · <a href="UPSTREAM.md">Credits</a></p>

**Zyrium is the new name of Lomirium.** It runs [ztOS](https://github.com/Zerone-Laboratories/ztOS) by Zerone Laboratories locally on iOS 26 or later. The ARM64 system uses Arch Linux ARM, greetd and the ztMETRO Wayland desktop. The SwiftUI app retains the Horizon colors, Kernarium runtime, touch and keyboard controls, guest files, clipboard, backups, console and Developer Tools.

<img align="right" src="Branding/Zyrium-Horizon.png" width="150" alt="Fuji wallpaper">

## Updating from 0.2.0

Shut down ztOS and back up your files. Install the IPA with the same signing identity, keeping the existing app container. Select **Update ztOS · Keep data** on the Zyrium home screen. The new guest Settings pages require the updated EROFS. The app keeps the existing ext4 disk. Previously selected custom wallpapers retain their settings.

## Ethernet and About

Choose Wi-Fi in iPhone Settings. Zyrium shows the active iOS connection under **Settings → Network**. In ztOS open **Settings → Ethernet** for the IPv4 address, gateway and DNS. **Reconnect Ethernet** asks NetworkManager to activate the link again and checks DNS. The virtual Ethernet adapter follows the host connection, including cellular. The iPhone controls Wi-Fi scanning.

**Settings → about** shows the Zyrium version, running Linux kernel, CPU, memory, graphics and credits. The new SVG mark accompanies the original 3840 × 2160 Fuji wallpaper.

## Install the alpha

1. Back up your stopped guest and export personal files before upgrading. Keep the same signing identity and app container if updating Lomirium. Deleting the app can erase **both** installations.
2. Download [Zyrium-0.2.1-alpha.ipa](https://github.com/ViahIsGit/Lomirium/releases/download/v0.2.1-alpha/Zyrium-0.2.1-alpha.ipa). Sign it with a compatible sideloading tool or your Apple development account before installing.
3. In **ztOS Setup**, select **Download & Install**. Alternatively, import [Zyrium-ztOS-arm64.erofs](https://github.com/ViahIsGit/Lomirium/releases/download/v0.2.1-alpha/Zyrium-ztOS-arm64.erofs) from Files after verifying SHA-256. The upstream QEMU disk and the companion tar archive cannot boot directly in this app.
4. Start with **2 vCPUs, 3072 MiB, Automatic graphics and Interpreter**. The virtual Ethernet adapter uses the active iOS connection, which may include cellular data. The guest has no direct control of the iPhone Wi-Fi radio.
5. The upstream local account is `zerone`, initial password `toor`. Change the password with `passwd` after first boot. SSH is disabled by default.

ztOS uses its own ext4 data disk. The old Ubuntu Touch overlay, settings, backups and download state remain separate. Personal files are not copied automatically. To return to the earlier system, reinstall [Lomirium 0.1.3](https://github.com/ViahIsGit/Lomirium/releases/tag/v0.1.3-alpha) over the app using the same identity and container.

[QEMU screenshots and ARM64 boot tests](TEST-REPORT.md) · [Serial log excerpts](docs/zyrium/qemu-arm64.txt)

## Runtime and recovery

Automatic graphics checks VirtIO 3D, EGL and a real buffer swap before selecting VirGL. The fallback is Mesa llvmpipe. **Developer Tools → Recovery** restarts ztMETRO through greetd or changes rendering until reboot. Save open work first. Use the console to inspect the current boot and export diagnostics.

JIT is optional. An external provider must implement the Kernarium executable-memory protocol. Performance, hardware graphics, touch and stability on iPhone still require physical validation. See the [test report](TEST-REPORT.md).

The bundle ID remains `space.dksocial.lomirium`. The distribution URLs retain the GitHub repository name. [App icon](Branding/Zyrium-Mark.svg) · [Wallpaper](Branding/Zyrium-Horizon.png) · [Changelog](CHANGELOG.md)

## Licenses

Zyrium and the [Kernarium / Andarium](https://github.com/imxieyi/Kernarium) host are GPL-2.0-or-later. The independent ztOS userspace and applications are GPL-3.0-or-later. The guest includes software under individual licenses. [Source, revisions and historical Ubuntu Touch credits](UPSTREAM.md).
