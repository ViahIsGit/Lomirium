// SPDX-License-Identifier: GPL-2.0-or-later

import CryptoKit
import Foundation

/// Archive / image format supported by Zyrium rootfs distributions.
public enum RootFSImageFormat: String, Codable, Sendable, Equatable {
    /// Read-only compressed EROFS disk image booted directly as `/dev/ubda` (recommended).
    case erofs
    /// Compressed tar archive (`Zyrium-ztOS-arm64.tar.zst`) for inspection or conversion.
    case tarZstd = "tar.zst"
    /// Sealed read-only ext4 rootfs image.
    case ext4
}

/// Branding descriptor embedded in `manifests/ztos-manifest.json`.
public struct RootFSBrandingInfo: Codable, Sendable, Equatable {
    public let displayName: String
    public let developer: String
    public let defaultTheme: String
    public let accentColor: String
    public let defaultWallpaper: String

    public init(
        displayName: String = LomiriumIdentity.systemDisplayName,
        developer: String = LomiriumIdentity.developer,
        defaultTheme: String = "dark",
        accentColor: String = LomiriumIdentity.accentColorHex,
        defaultWallpaper: String = "/usr/local/share/backgrounds/ztos/Zyrium.png"
    ) {
        self.displayName = displayName
        self.developer = developer
        self.defaultTheme = defaultTheme
        self.accentColor = accentColor
        self.defaultWallpaper = defaultWallpaper
    }
}

/// Optional companion tar.zst archive descriptor.
public struct RootFSTarArchiveInfo: Codable, Sendable, Equatable {
    public let filename: String
    public let url: URL
    public let sizeBytes: Int64
    public let sha256: String
}

/// Versioned Zyrium rootfs release entry parsed from
/// `manifests/ztos-manifest.json`. Decodes both the current Zyrium schema
/// (`displayName`, `lomiriumVersion`, `erofsURL`, `branding`, `tarZst`) and
/// legacy pre-migration Toucharium manifests (`touchariumVersion`, `name`, `downloadURL`).
public struct GuestRelease: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let name: String
    public let version: String
    public let channel: String
    public let systemBase: String
    public let architecture: String
    public let format: RootFSImageFormat
    public let compression: String?
    public let downloadURL: URL
    public let sizeBytes: Int64
    public let sha256: String
    public let classification: InstalledGuestClassification
    public let minimumLomiriumVersion: String
    public let codename: String
    public let packageCount: Int?
    public let minimumStorageGB: Int
    public let branding: RootFSBrandingInfo?
    public let tarZst: RootFSTarArchiveInfo?
    public let releaseNotes: String

    public init(
        id: String,
        name: String,
        version: String,
        channel: String,
        systemBase: String,
        architecture: String,
        format: RootFSImageFormat,
        compression: String? = "lz4hc,9",
        downloadURL: URL,
        sizeBytes: Int64,
        sha256: String,
        classification: InstalledGuestClassification,
        minimumLomiriumVersion: String,
        codename: String = LomiriumIdentity.codename,
        packageCount: Int? = nil,
        minimumStorageGB: Int = 6,
        branding: RootFSBrandingInfo? = nil,
        tarZst: RootFSTarArchiveInfo? = nil,
        releaseNotes: String
    ) {
        self.id = id
        self.name = name
        self.version = version
        self.channel = channel
        self.systemBase = systemBase
        self.architecture = architecture
        self.format = format
        self.compression = compression
        self.downloadURL = downloadURL
        self.sizeBytes = sizeBytes
        self.sha256 = sha256.lowercased()
        self.classification = classification
        self.minimumLomiriumVersion = minimumLomiriumVersion
        self.codename = codename
        self.packageCount = packageCount
        self.minimumStorageGB = minimumStorageGB
        self.branding = branding
        self.tarZst = tarZst
        self.releaseNotes = releaseNotes
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case displayName
        case name
        case ubuntuTouchVersion
        case version
        case channel
        case base
        case legacyBase = "ubuntuBase"
        case architecture
        case format
        case compression
        case erofsURL
        case downloadURL
        case sizeBytes
        case sha256
        case classification
        case lomiriumVersion
        case touchariumVersion
        case minimumLomiriumVersion
        case minimumTouchariumVersion
        case codename
        case packageCount
        case minimumStorageGB
        case branding
        case tarZst
        case notes
        case releaseNotes
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(String.self, forKey: .id)
        self.name = try c.decodeIfPresent(String.self, forKey: .displayName)
            ?? c.decode(String.self, forKey: .name)
        let guestVersion = try c.decodeIfPresent(String.self, forKey: .ubuntuTouchVersion)
            ?? c.decodeIfPresent(String.self, forKey: .version)
            ?? LomiriumIdentity.upstreamUBportsChannel
        self.version = guestVersion
        self.channel = try c.decodeIfPresent(String.self, forKey: .channel) ?? guestVersion
        self.systemBase = try c.decodeIfPresent(String.self, forKey: .base)
            ?? c.decodeIfPresent(String.self, forKey: .legacyBase)
            ?? LomiriumIdentity.upstreamUbuntuBase
        self.architecture = try c.decodeIfPresent(String.self, forKey: .architecture) ?? "arm64"
        self.format = try c.decodeIfPresent(RootFSImageFormat.self, forKey: .format) ?? .erofs
        self.compression = try c.decodeIfPresent(String.self, forKey: .compression)
        if let erofs = try c.decodeIfPresent(URL.self, forKey: .erofsURL) {
            self.downloadURL = erofs
        } else {
            self.downloadURL = try c.decode(URL.self, forKey: .downloadURL)
        }
        self.sizeBytes = try c.decode(Int64.self, forKey: .sizeBytes)
        self.sha256 = (try c.decode(String.self, forKey: .sha256)).lowercased()
        self.classification = try c.decodeIfPresent(InstalledGuestClassification.self, forKey: .classification)
            ?? .ubuntuTouchMainline
        self.minimumLomiriumVersion = try c.decodeIfPresent(String.self, forKey: .lomiriumVersion)
            ?? c.decodeIfPresent(String.self, forKey: .minimumLomiriumVersion)
            ?? c.decodeIfPresent(String.self, forKey: .touchariumVersion)
            ?? c.decodeIfPresent(String.self, forKey: .minimumTouchariumVersion)
            ?? LomiriumIdentity.version
        self.codename = try c.decodeIfPresent(String.self, forKey: .codename) ?? LomiriumIdentity.codename
        self.packageCount = try c.decodeIfPresent(Int.self, forKey: .packageCount)
        self.minimumStorageGB = try c.decodeIfPresent(Int.self, forKey: .minimumStorageGB) ?? 6
        self.branding = try c.decodeIfPresent(RootFSBrandingInfo.self, forKey: .branding)
        self.tarZst = try c.decodeIfPresent(RootFSTarArchiveInfo.self, forKey: .tarZst)
        self.releaseNotes = try c.decodeIfPresent(String.self, forKey: .notes)
            ?? c.decodeIfPresent(String.self, forKey: .releaseNotes)
            ?? ""
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .displayName)
        try c.encode(version, forKey: .version)
        try c.encode(channel, forKey: .channel)
        try c.encode(systemBase, forKey: .base)
        try c.encode(minimumLomiriumVersion, forKey: .lomiriumVersion)
        try c.encode(codename, forKey: .codename)
        try c.encode(architecture, forKey: .architecture)
        try c.encode(format, forKey: .format)
        try c.encodeIfPresent(compression, forKey: .compression)
        try c.encode(downloadURL, forKey: .erofsURL)
        try c.encode(sizeBytes, forKey: .sizeBytes)
        try c.encode(sha256, forKey: .sha256)
        try c.encode(classification, forKey: .classification)
        try c.encodeIfPresent(packageCount, forKey: .packageCount)
        try c.encode(minimumStorageGB, forKey: .minimumStorageGB)
        try c.encodeIfPresent(branding, forKey: .branding)
        try c.encodeIfPresent(tarZst, forKey: .tarZst)
        try c.encode(releaseNotes, forKey: .notes)
    }

    public var isChecksumConfigured: Bool {
        sha256.count == 64 && sha256.allSatisfy(\.isHexDigit)
    }
}

/// Versioned rootfs manifest shared between the online catalog and the bundled fallback.
public struct RootFSManifest: Codable, Sendable, Equatable {
    public let schemaVersion: Int
    public let generatedAt: String
    public let releases: [GuestRelease]

    public init(schemaVersion: Int, generatedAt: String, releases: [GuestRelease]) {
        self.schemaVersion = schemaVersion
        self.generatedAt = generatedAt
        self.releases = releases
    }

    public static func ztOSReleases(from data: Data) throws -> [GuestRelease] {
        let releases = try decode(from: data).releases.filter {
            $0.classification == .ztOS && $0.architecture == "arm64" && $0.format == .erofs &&
            $0.sizeBytes > 0 && $0.isChecksumConfigured && $0.downloadURL.scheme == "https"
        }
        guard !releases.isEmpty else { throw RootFSManifestError.emptyReleaseList }
        return releases
    }

    public static func decode(from data: Data) throws -> RootFSManifest {
        let decoder = JSONDecoder()
        let manifest = try decoder.decode(RootFSManifest.self, from: data)
        guard manifest.schemaVersion == 1 else {
            throw RootFSManifestError.unsupportedSchemaVersion(manifest.schemaVersion)
        }
        guard !manifest.releases.isEmpty else {
            throw RootFSManifestError.emptyReleaseList
        }
        return manifest
    }
}

public enum RootFSManifestError: Error, LocalizedError, Equatable {
    case unsupportedSchemaVersion(Int)
    case emptyReleaseList
    case checksumMismatch(expected: String, actual: String)
    case invalidChecksumFormat(String)

    public var errorDescription: String? {
        switch self {
        case .unsupportedSchemaVersion(let version):
            return "Unsupported rootfs manifest schema version: \(version)"
        case .emptyReleaseList:
            return "The rootfs manifest contains no available ztOS releases."
        case .checksumMismatch(let expected, let actual):
            return "SHA-256 verification failed. Expected \(expected.prefix(12))..., got \(actual.prefix(12))...."
        case .invalidChecksumFormat(let value):
            return "Manifest SHA-256 value is not a valid 64-character hex digest: \(value)"
        }
    }
}

/// Streaming SHA-256 file verifier that hashes multi-gigabyte images without
/// loading them into iOS application RAM.
public enum ChecksumVerifier: Sendable {
    public static func sha256Hex(ofFileAt url: URL, chunkSize: Int = 1_048_576) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let chunk = try handle.read(upToCount: chunkSize) ?? Data()
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        let digest = hasher.finalize()
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    public static func verify(fileAt url: URL, expectedSHA256: String) throws -> String {
        let normalized = expectedSHA256.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard normalized.count == 64 && normalized.allSatisfy(\.isHexDigit) else {
            throw RootFSManifestError.invalidChecksumFormat(expectedSHA256)
        }
        let actual = try sha256Hex(ofFileAt: url)
        guard actual == normalized else {
            throw RootFSManifestError.checksumMismatch(expected: normalized, actual: actual)
        }
        return actual
    }
}
