// SPDX-License-Identifier: GPL-2.0-or-later

import CryptoKit
import Foundation

/// Archive / image format supported by Toucharium rootfs distributions.
public enum RootFSImageFormat: String, Codable, Sendable, Equatable {
    /// Read-only compressed EROFS disk image booted directly as `/dev/ubda` (recommended).
    case erofs
    /// Compressed tar archive (`Toucharium-RootFS-arm64.tar.zst`) for inspection or conversion.
    case tarZstd = "tar.zst"
    /// Sealed read-only ext4 rootfs image.
    case ext4
}

/// Versioned Ubuntu Touch rootfs release entry parsed from `manifests/rootfs-manifest.json`.
public struct UbuntuTouchRelease: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let name: String
    public let version: String
    public let channel: String
    public let ubuntuBase: String
    public let architecture: String
    public let format: RootFSImageFormat
    public let downloadURL: URL
    public let sizeBytes: Int64
    public let sha256: String
    public let classification: InstalledGuestClassification
    public let minimumTouchariumVersion: String
    public let releaseNotes: String

    public init(
        id: String,
        name: String,
        version: String,
        channel: String,
        ubuntuBase: String,
        architecture: String,
        format: RootFSImageFormat,
        downloadURL: URL,
        sizeBytes: Int64,
        sha256: String,
        classification: InstalledGuestClassification,
        minimumTouchariumVersion: String,
        releaseNotes: String
    ) {
        self.id = id
        self.name = name
        self.version = version
        self.channel = channel
        self.ubuntuBase = ubuntuBase
        self.architecture = architecture
        self.format = format
        self.downloadURL = downloadURL
        self.sizeBytes = sizeBytes
        self.sha256 = sha256.lowercased()
        self.classification = classification
        self.minimumTouchariumVersion = minimumTouchariumVersion
        self.releaseNotes = releaseNotes
    }

    public var isChecksumConfigured: Bool {
        sha256.count == 64 && sha256.allSatisfy(\.isHexDigit)
    }
}

/// Versioned rootfs manifest downloaded from the distribution host (never bundled inside the IPA).
public struct RootFSManifest: Codable, Sendable, Equatable {
    public let schemaVersion: Int
    public let generatedAt: String
    public let releases: [UbuntuTouchRelease]

    public init(schemaVersion: Int, generatedAt: String, releases: [UbuntuTouchRelease]) {
        self.schemaVersion = schemaVersion
        self.generatedAt = generatedAt
        self.releases = releases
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
            return "The rootfs manifest contains no available Ubuntu Touch releases."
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
