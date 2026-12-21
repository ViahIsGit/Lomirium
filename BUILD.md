# Building Zyrium 0.2.1 Alpha

## ztOS userspace

The [Linux ARM64 workflow](.github/workflows/build-rootfs.yml) uses Ubuntu 24.04 ARM64 with sudo, loop devices and 16 GiB or more free workspace. Install the native dependencies listed in that workflow. From the repository root, run as an ordinary user.

```sh
export RELEASE_TAG=v0.2.1-alpha GITHUB_REPOSITORY=ViahIsGit/Lomirium
tools/rootfs/ztos/build.sh
(cd .build/ztos && sha256sum -c SHA256SUMS.rootfs)
```

The script verifies a pinned upstream VM disk, works on the temporary copy, and packages the second partition. It needs no iPhone data or Apple credentials. It writes the verified EROFS, companion archive, package inventory, hashes and catalog to `.build/ztos/`. The [technical notes](ZTOS.md) explain the storage and boot layout.

The [desktop builder](tools/rootfs/ztos/build-desktop.sh) checks out the upstream ztMETRO revision matching the disk and applies [the desktop patch](tools/rootfs/ztos/desktop.patch). It uses the host compiler, Git and Wayland scanner with the guest's ARM64 headers, protocol files and libraries. The VM mount stays noexec. The source of the shared route check and both Settings pages lives in [zyrium-link.h](tools/rootfs/ztos/zyrium-link.h) and [zyrium-pages.h](tools/rootfs/ztos/zyrium-pages.h).

For a new release, place the generated `ztos-manifest.json` under both `manifests/` and `Distribution/` before building iOS. Keep the old `rootfs-manifest.json` for existing Ubuntu clients. Set the matching release tag in both workflows. The asset steps only upload from main to a draft targeting the current commit. When staging iOS, move that draft to the app commit after the image is attached.

## Checks

```sh
python3 tools/rootfs/toucharium/validate-ios-project.py
python3 -m unittest tests/tooling/rootfs/test_ztos_guest.py tests/tooling/rootfs/test_boot_ramdisk_persist.py tests/tooling/rootfs/test_lomirium_resolver.py tests/tooling/rootfs/test_toucharium_keyboard.py
```

## iOS app

The [iOS workflow](.github/workflows/build-ios.yml) builds the boot base on Linux ARM64 and the IPA on macOS with Xcode 26. The historical source folder and Swift package names remain to keep the existing runtime and build scripts compatible.

### Local macOS Build
1. Build Kernarium dependencies, mainline Linux 6.18 UML kernel artifact, and boot ramdisk per [`Kernarium/README.md`](Kernarium/README.md) and package frameworks:
   ```bash
   Kernarium/scripts/package-ios-frameworks.sh
   ```
2. Copy [`Lomirium/Config/Developer.local.xcconfig.example`](Lomirium/Config/Developer.local.xcconfig.example) to `Lomirium/Config/Developer.local.xcconfig` (gitignored) and set your own `DEVELOPMENT_TEAM` if signing locally.
3. Run `LomiriumCore` unit tests:
   ```bash
   swift test --package-path Lomirium/LomiriumCore
   ```
4. Build for iOS Simulator:
   ```bash
   xcodebuild build \
     -project Lomirium/Zyrium.xcodeproj \
     -scheme Zyrium \
     -destination 'platform=iOS Simulator,name=iPhone 16'
   ```
5. Build unsigned sideload IPA (no Apple credentials required):
   ```bash
   xcodebuild archive \
     -project Lomirium/Zyrium.xcodeproj \
     -scheme Zyrium \
     -configuration Release \
     -destination 'generic/platform=iOS' \
     -archivePath .build/Zyrium.xcarchive \
     CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY=""
   mkdir -p .build/ipa/Payload
   cp -R .build/Zyrium.xcarchive/Products/Applications/Zyrium.app .build/ipa/Payload/
   (cd .build/ipa && zip -qry ../Zyrium-0.2.1-alpha.ipa Payload)
   ```
   Unsigned IPAs are **not directly installable** until signed with AltStore, SideStore, Sideloadly, or your own Apple Developer certificate.

### JIT provider testing

The app asks Kernarium to verify executable memory for the current RAM and vCPU configuration. A development or sideload signing profile must permit the provider to attach. The application accepts the runtime protocol through the external provider button. A compatible development launcher can set `LOMIRIUM_JIT_DEBUGGER=1` and turn on the app’s JIT preference to permit preparation at boot. An ordinary debugger attach is useful for debugging the app. It does not implement the memory preparation messages on its own.
