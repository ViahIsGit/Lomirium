// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation

/// The seven guided setup wizard steps for installing Ubuntu Touch on Toucharium.
public enum SetupWizardStep: Int, CaseIterable, Codable, Sendable, Identifiable, Comparable {
    case selectVersion = 1
    case download = 2
    case verifyIntegrity = 3
    case extractImage = 4
    case configureDisk = 5
    case initialBoot = 6
    case liveSession = 7

    public var id: Int { rawValue }

    public static func < (lhs: SetupWizardStep, rhs: SetupWizardStep) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    public var title: String {
        switch self {
        case .selectVersion: return "Select Ubuntu Touch"
        case .download: return "Download System Image"
        case .verifyIntegrity: return "Verify SHA-256 Integrity"
        case .extractImage: return "Prepare RootFS Image"
        case .configureDisk: return "Configure Virtual Disk"
        case .initialBoot: return "Boot Ubuntu Touch"
        case .liveSession: return "Lomiri Ready"
        }
    }

    public var detail: String {
        switch self {
        case .selectVersion:
            return "Choose a compatible mainline Ubuntu Touch ARM64 release or import a local image."
        case .download:
            return "Downloading the system rootfs with resume support."
        case .verifyIntegrity:
            return "Checking the cryptographic SHA-256 digest before installation."
        case .extractImage:
            return "Staging the verified read-only ARM64 root filesystem inside the app sandbox."
        case .configureDisk:
            return "Creating the persistent ext4 virtual disk for user data, apps, and settings."
        case .initialBoot:
            return "Starting Linux 6.18 UML, systemd, D-Bus, Mir, and Lomiri."
        case .liveSession:
            return "Ubuntu Touch is installed and ready to run completely offline."
        }
    }
}

/// Persisted journal recording in-flight installation state so interrupted
/// downloads or mid-install terminations can be safely resumed or cleaned up.
public struct InstallationJournal: Codable, Sendable, Equatable {
    public enum Status: String, Codable, Sendable, Equatable {
        case inProgress
        case interrupted
        case completed
        case failed
    }

    public var release: UbuntuTouchRelease
    public var currentStep: SetupWizardStep
    public var status: Status
    public var downloadedBytes: Int64
    public var totalBytes: Int64
    public var hasResumeData: Bool
    public var startedAt: Date
    public var updatedAt: Date
    public var lastErrorMessage: String?

    public init(
        release: UbuntuTouchRelease,
        currentStep: SetupWizardStep = .download,
        status: Status = .inProgress,
        downloadedBytes: Int64 = 0,
        totalBytes: Int64? = nil,
        hasResumeData: Bool = false,
        startedAt: Date = Date(),
        updatedAt: Date = Date(),
        lastErrorMessage: String? = nil
    ) {
        self.release = release
        self.currentStep = currentStep
        self.status = status
        self.downloadedBytes = downloadedBytes
        self.totalBytes = totalBytes ?? release.sizeBytes
        self.hasResumeData = hasResumeData
        self.startedAt = startedAt
        self.updatedAt = updatedAt
        self.lastErrorMessage = lastErrorMessage
    }

    public var fractionCompleted: Double {
        guard totalBytes > 0 else { return 0 }
        return min(1.0, max(0.0, Double(downloadedBytes) / Double(totalBytes)))
    }
}

/// Installed system metadata written atomically once installation completes.
public struct InstalledSystemMetadata: Codable, Sendable, Equatable {
    public var releaseID: String
    public var displayName: String
    public var version: String
    public var channel: String
    public var ubuntuBase: String
    public var classification: InstalledGuestClassification
    public var rootfsFileName: String
    public var rootfsSHA256: String
    public var rootfsSizeBytes: Int64
    public var installedAt: Date
    public var lastBootedAt: Date?
    public var bootCount: Int

    public init(
        releaseID: String,
        displayName: String,
        version: String,
        channel: String,
        ubuntuBase: String,
        classification: InstalledGuestClassification,
        rootfsFileName: String,
        rootfsSHA256: String,
        rootfsSizeBytes: Int64,
        installedAt: Date = Date(),
        lastBootedAt: Date? = nil,
        bootCount: Int = 0
    ) {
        self.releaseID = releaseID
        self.displayName = displayName
        self.version = version
        self.channel = channel
        self.ubuntuBase = ubuntuBase
        self.classification = classification
        self.rootfsFileName = rootfsFileName
        self.rootfsSHA256 = rootfsSHA256
        self.rootfsSizeBytes = rootfsSizeBytes
        self.installedAt = installedAt
        self.lastBootedAt = lastBootedAt
        self.bootCount = bootCount
    }
}
