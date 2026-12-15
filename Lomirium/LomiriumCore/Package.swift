// swift-tools-version: 6.0
// SPDX-License-Identifier: GPL-2.0-or-later

import PackageDescription

/// Pure Swift core domain logic for Lomirium (DKLabs Ubuntu Touch runtime for iOS).
/// Has zero UIKit, SwiftUI, or Kernarium C runtime dependency so `swift test` runs
/// directly on macOS CI runners as well as inside Lomirium.xcodeproj.
let package = Package(
    name: "LomiriumCore",
    defaultLocalization: "en",
    platforms: [.iOS("26.0"), .macOS("26.0")],
    products: [
        .library(name: "LomiriumCore", targets: ["LomiriumCore"]),
    ],
    dependencies: [
        .package(path: "../../GuestHost/Core"),
    ],
    targets: [
        .target(
            name: "LomiriumCore",
            dependencies: [
                .product(name: "GuestHostCore", package: "Core"),
            ]
        ),
        .testTarget(
            name: "LomiriumCoreTests",
            dependencies: ["LomiriumCore"]
        ),
    ]
)
