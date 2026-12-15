// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation

/// Immutable product identity, versioning, and upstream provenance for Toucharium.
public enum TouchariumIdentity: Sendable {
    public static let appName = "Toucharium"
    public static let developer = "DKLabs"
    public static let bundleIdentifier = "space.dksocial.toucharium"
    public static let version = "0.1.0-alpha"
    public static let buildNumber = "1"
    public static let codename = "Horizon"
    public static let minimumIOSVersion = "26.0"
    public static let priorityTestIOSVersion = "27.3"
    public static let priorityDevice = "iPhone 16"

    /// Upstream Kernarium commit this Toucharium build derives from.
    public static let upstreamKernariumRepository = "https://github.com/imxieyi/Kernarium"
    public static let upstreamKernariumCommit = "66be6aed2249be376ee43760ae4b54e72cc95b9e"
    public static let upstreamUBportsChannel = "24.04-2.x"
    public static let upstreamUbuntuBase = "24.04.5 LTS (Noble ARM64)"
    public static let licenseIdentifier = "GPL-2.0-or-later"

    /// AF_VSOCK port served by `/usr/local/bin/toucharium-agent` inside the guest.
    public static let guestAgentVsockPort: UInt32 = 5600
}

/// Honest classification of the installed guest operating system mode.
public enum InstalledGuestClassification: String, Codable, Sendable, Equatable {
    /// Official UBports 24.04-2.x mainline Ubuntu Touch packages + Lomiri + Click apps.
    case ubuntuTouchMainline = "ubuntu-touch-mainline"
    /// Experimental Ubuntu ARM64 + Lomiri fallback session (explicitly labeled as such).
    case experimentalUbuntuLomiri = "experimental-ubuntu-lomiri"

    public var displayBadge: String {
        switch self {
        case .ubuntuTouchMainline:
            return "Ubuntu Touch (Mainline)"
        case .experimentalUbuntuLomiri:
            return "Experimental: Ubuntu + Lomiri"
        }
    }
}
