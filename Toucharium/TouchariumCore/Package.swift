// swift-tools-version: 6.0
// SPDX-License-Identifier: GPL-2.0-or-later

import PackageDescription

/// Pure Swift core domain logic for Toucharium (DKLabs Ubuntu Touch runtime for iOS).
/// Has zero UIKit, SwiftUI, or Kernarium C runtime dependency so `swift test` runs
/// directly on macOS CI runners as well as inside Toucharium.xcodeproj.
let package = Package(
    name: "TouchariumCore",
    defaultLocalization: "en",
    platforms: [.iOS("26.0"), .macOS("27.0")],
    products: [
        .library(name: "TouchariumCore", targets: ["TouchariumCore"]),
    ],
    dependencies: [
        .package(path: "../../GuestHost/Core"),
    ],
    targets: [
        .target(
            name: "TouchariumCore",
            dependencies: [
                .product(name: "GuestHostCore", package: "Core"),
            ]
        ),
        .testTarget(
            name: "TouchariumCoreTests",
            dependencies: ["TouchariumCore"]
        ),
    ]
)
