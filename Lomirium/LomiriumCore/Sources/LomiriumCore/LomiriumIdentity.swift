// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation

/// Immutable product identity, versioning, and upstream provenance for Zyrium.
public enum LomiriumIdentity: Sendable {
    public static let appName = "Zyrium"
    public static let systemDisplayName = "Zyrium"
    public static let slogan = "Zyrium — ztOS on iOS. Free and open source."
    public static let developer = "DKLabs"
    public static let bundleIdentifier = "space.dksocial.lomirium"
    public static let hostname = "zyrium"
    public static let version = "0.2.1-alpha"
    public static let displayVersion = "0.2.1 Alpha — Horizon • Fuji"
    public static let buildNumber = "7"
    public static let codename = "Horizon"
    public static let accentColorHex = "#8B5CF6"
    public static let minimumIOSVersion = "26.0"
    public static let priorityTestIOSVersion = "27.2.1"
    public static let priorityDevice = "iPhone 16"

    /// Upstream repositories & pinned commits documented in UPSTREAM.md.
    public static let intendedRepository = "https://github.com/ViahIsGit/Lomirium"
    public static let upstreamKernariumRepository = "https://github.com/imxieyi/Kernarium"
    public static let upstreamKernariumCommit = "66be6aed2249be376ee43760ae4b54e72cc95b9e"
    public static let upstreamTouchariumReferenceRepo = "https://github.com/kobewang126/Kernarium"
    public static let upstreamTouchariumReferenceCommit = "c86faa29ce00dda0aa63b7010b2c725fff12a32d"
    public static let ztOSVersion = "0.2.3-BETA-1.3"
    public static let ztOSBase = "Arch Linux ARM"
    public static let ztOSRepository = "https://github.com/Zerone-Laboratories/ztOS"
    // Retained to decode archived 0.1.x catalogs.
    public static let upstreamUBportsChannel = "24.04-2.x"
    public static let upstreamUbuntuBase = "24.04.5 LTS (Noble ARM64)"
    public static let licenseIdentifier = "GPL-2.0-or-later"

    /// AF_VSOCK port served by `/usr/local/bin/toucharium-agent` inside the guest.
    public static let guestAgentVsockPort: UInt32 = 5600
}

/// Honest classification of the installed guest operating system mode.
public enum InstalledGuestClassification: String, Codable, Sendable, Equatable {
    case ztOS = "ztos-arm64"
    /// Official UBports 24.04-2.x mainline Ubuntu Touch packages + Lomiri.
    case ubuntuTouchMainline = "ubuntu-touch-mainline"
    /// Experimental Ubuntu ARM64 + Lomiri fallback session (explicitly labeled as such).
    case experimentalUbuntuLomiri = "experimental-ubuntu-lomiri"

    public var displayBadge: String {
        switch self {
        case .ztOS:
            return "ztOS · ztMETRO"
        case .ubuntuTouchMainline:
            return "Lomirium OS · Ubuntu Touch (Mainline)"
        case .experimentalUbuntuLomiri:
            return "Experimental: Ubuntu + Lomiri"
        }
    }
}
