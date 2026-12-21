// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation

/// Detected container format of a candidate guest rootfs image.
public enum DetectedImageFormat: String, Sendable, Equatable {
    case erofs
    case ext4
    case zstdArchive
    case unknown
}

/// Summary of sandbox storage consumed by Zyrium.
public struct StorageBreakdown: Sendable, Equatable {
    public let rootfsBytes: Int64
    public let userDiskAllocatedBytes: Int64
    public let userDiskLogicalBytes: Int64
    public let backupsBytes: Int64
    public let cacheAndLogsBytes: Int64
    public let hostAvailableBytes: Int64

    public var totalUsedBytes: Int64 {
        rootfsBytes + userDiskAllocatedBytes + backupsBytes + cacheAndLogsBytes
    }
}

/// Metadata saved beside each user data backup.
public struct BackupDescriptor: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let createdAt: Date
    public let systemVersion: String
    public let diskLogicalBytes: Int64
    public let backupFileBytes: Int64
    public let sha256: String
    public let fileName: String
}

public enum LomiriumStorageError: Error, LocalizedError, Equatable {
    case wrongGuestImage
    case unsupportedImageFormat(String)
    case shrinkNotSupported(currentGiB: UInt32, requestedGiB: UInt32)
    case insufficientHostSpace(requiredBytes: Int64, availableBytes: Int64)
    case invalidConfirmationPhrase
    case missingUserDisk
    case backupIntegrityFailure(String)
    case unsafeFilename(String)

    public var errorDescription: String? {
        switch self {
        case .wrongGuestImage:
            return "Choose a ztOS image prepared for Zyrium. Ubuntu and full QEMU disks are incompatible."
        case .unsupportedImageFormat(let name):
            return "'\(name)' is not a valid EROFS, ext4, or Zstandard archive image."
        case .shrinkNotSupported(let current, let requested):
            return "Virtual disks can only grow safely (\(current) GiB -> \(requested) GiB is not permitted)."
        case .insufficientHostSpace(let req, let avail):
            return "Insufficient device storage: need \(req / (1024 * 1024)) MiB, only \(avail / (1024 * 1024)) MiB free."
        case .invalidConfirmationPhrase:
            return "Factory reset requires explicit confirmation."
        case .missingUserDisk:
            return "No persistent virtual disk is currently present."
        case .backupIntegrityFailure(let detail):
            return "Backup integrity check failed: \(detail)"
        case .unsafeFilename(let name):
            return "Filename contains characters unsupported on the kernel UBD command line: \(name)"
        }
    }
}

/// Manages all persistent files inside the Zyrium iOS sandbox:
/// rootfs image, persistent ext4 overlay disk, backups, resume data, install journal,
/// session preview PNG, session crash record, and exported diagnostics.
public struct LomiriumStorageManager: Sendable {
    public static let factoryResetConfirmationToken = "RESET ZYRIUM"
    public static let bytesPerGiB: Int64 = 1024 * 1024 * 1024

    public let rootDirectory: URL
    public let imagesDirectory: URL
    public let disksDirectory: URL
    public let backupsDirectory: URL
    public let downloadsDirectory: URL
    public let logsDirectory: URL

    public var installedRootFSURL: URL { imagesDirectory.appendingPathComponent("ztos-arm64.erofs") }
    public var userDataDiskURL: URL { disksDirectory.appendingPathComponent("userdata.ext4") }
    public var metadataURL: URL { rootDirectory.appendingPathComponent("installed-system.json") }
    public var configurationURL: URL { rootDirectory.appendingPathComponent("machine-config.json") }
    public var installJournalURL: URL { rootDirectory.appendingPathComponent("install-journal.json") }
    public var downloadResumeDataURL: URL { downloadsDirectory.appendingPathComponent("rootfs.resume") }
    public var stagedDownloadURL: URL { downloadsDirectory.appendingPathComponent("rootfs.part") }
    public var sessionPreviewURL: URL { rootDirectory.appendingPathComponent("last-session-preview.png") }
    public var sessionRecordURL: URL { rootDirectory.appendingPathComponent("session-record.txt") }

    /// A different Linux distribution must never see the old overlay, journal or partial downloads.
    public static func ztOS(in library: URL) -> LomiriumStorageManager {
        let folder = library.appendingPathComponent("Zyrium-ztOS", isDirectory: true)
        return LomiriumStorageManager(baseDirectory: folder)
    }

    public init(baseDirectory: URL) {
        self.rootDirectory = baseDirectory
        self.imagesDirectory = baseDirectory.appendingPathComponent("images", isDirectory: true)
        self.disksDirectory = baseDirectory.appendingPathComponent("disks", isDirectory: true)
        self.backupsDirectory = baseDirectory.appendingPathComponent("backups", isDirectory: true)
        self.downloadsDirectory = baseDirectory.appendingPathComponent("downloads", isDirectory: true)
        self.logsDirectory = baseDirectory.appendingPathComponent("logs", isDirectory: true)
    }

    public func ensureDirectories() throws {
        let fm = FileManager.default
        for dir in [rootDirectory, imagesDirectory, disksDirectory, backupsDirectory, downloadsDirectory, logsDirectory] {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        // Exclude multi-gigabyte guest images, disks, downloads, and backups from iCloud Backup.
        for var excludedDir in [imagesDirectory, disksDirectory, backupsDirectory, downloadsDirectory] {
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? excludedDir.setResourceValues(values)
        }
    }

    /// Detects EROFS (magic 0xE0F5E1E2 at offset 1024), ext4 (magic 0xEF53 at offset 1080),
    /// or Zstandard frame (magic 0xFD2FB528 at offset 0).
    public static func detectImageFormat(at url: URL) throws -> DetectedImageFormat {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let header = try handle.read(upToCount: 2048) ?? Data()
        if header.count >= 4 {
            // Zstandard little-endian magic: 28 B5 2F FD
            if header[0] == 0x28 && header[1] == 0xB5 && header[2] == 0x2F && header[3] == 0xFD {
                return .zstdArchive
            }
        }
        if header.count >= 1028 {
            // EROFS superblock magic at 1024: E2 E1 F5 E0 (little-endian 0xE0F5E1E2)
            if header[1024] == 0xE2 && header[1025] == 0xE1 && header[1026] == 0xF5 && header[1027] == 0xE0 {
                return .erofs
            }
        }
        if header.count >= 1082 {
            // ext2/3/4 superblock magic at 1024 + 0x38 = 1080: 53 EF (little-endian 0xEF53)
            if header[1080] == 0x53 && header[1081] == 0xEF {
                return .ext4
            }
        }
        return .unknown
    }

    /// Validates that a file path can be passed safely to Kernarium's UBD kernel argument parser
    /// (mirrors `uml::block::usable_ubd_path`: no whitespace, quotes, commas, or colons).
    public static func isUsableUBDPath(_ path: String) -> Bool {
        guard !path.isEmpty else { return false }
        for scalar in path.unicodeScalars {
            let v = scalar.value
            if v <= 0x20 || v >= 0x7F || scalar == "\"" || scalar == "," || scalar == ":" {
                return false
            }
        }
        return true
    }

    /// Creates a sparse persistent overlay disk if absent, or leaves an existing disk intact.
    public func ensureUserDataDisk(sizeGiB: UInt32) throws -> URL {
        try ensureDirectories()
        let fm = FileManager.default
        let target = userDataDiskURL
        if fm.fileExists(atPath: target.path) {
            return target
        }
        let targetBytes = Int64(max(LomiriumMachineConfiguration.minimumDiskGiB, sizeGiB)) * Self.bytesPerGiB
        let staging = disksDirectory.appendingPathComponent(UUID().uuidString)
        try Data("LOMIRIUM-NEW-DISK-1\n".utf8).write(to: staging, options: .withoutOverwriting)
        defer { try? fm.removeItem(at: staging) }
        let handle = try FileHandle(forWritingTo: staging)
        try handle.truncate(atOffset: UInt64(targetBytes))
        try handle.synchronize()
        try handle.close()
        try fm.moveItem(at: staging, to: target)
        return target
    }

    /// Safely grows an existing persistent virtual disk image while the VM is stopped.
    /// `boot-ramdisk/init` (`UML_BOOT_UPPER=ext4-persist` + `UML_BOOT_GROW=1`) runs
    /// `e2fsck -f -p` and `resize2fs` automatically on the next boot.
    public func growUserDataDisk(toGiB requestedGiB: UInt32, minimumFreeHeadroomBytes: Int64 = 512 * 1024 * 1024) throws {
        let fm = FileManager.default
        guard fm.fileExists(atPath: userDataDiskURL.path) else {
            throw LomiriumStorageError.missingUserDisk
        }
        let attrs = try fm.attributesOfItem(atPath: userDataDiskURL.path)
        let currentBytes = (attrs[.size] as? NSNumber)?.int64Value ?? 0
        let currentGiB = UInt32(max(0, currentBytes / Self.bytesPerGiB))
        let clampedRequested = min(LomiriumMachineConfiguration.maximumDiskGiB, requestedGiB)
        guard clampedRequested >= currentGiB else {
            throw LomiriumStorageError.shrinkNotSupported(currentGiB: currentGiB, requestedGiB: clampedRequested)
        }
        if clampedRequested == currentGiB { return }
        let avail = availableHostBytes()
        if avail > 0 && avail < minimumFreeHeadroomBytes {
            throw LomiriumStorageError.insufficientHostSpace(requiredBytes: minimumFreeHeadroomBytes, availableBytes: avail)
        }
        let newBytes = Int64(clampedRequested) * Self.bytesPerGiB
        let handle = try FileHandle(forWritingTo: userDataDiskURL)
        defer { try? handle.close() }
        try handle.truncate(atOffset: UInt64(newBytes))
    }

    /// Creates a verified backup copy of the persistent user data disk while the VM is stopped.
    public func createBackup(systemVersion: String) throws -> BackupDescriptor {
        try ensureDirectories()
        let fm = FileManager.default
        guard fm.fileExists(atPath: userDataDiskURL.path) else {
            throw LomiriumStorageError.missingUserDisk
        }
        let id = "backup-\(Int(Date().timeIntervalSince1970))-\(UUID().uuidString.prefix(6).lowercased())"
        let fileName = "\(id).ext4"
        let dest = backupsDirectory.appendingPathComponent(fileName)
        let tmp = backupsDirectory.appendingPathComponent(".\(fileName).tmp")
        try? fm.removeItem(at: tmp)
        try fm.copyItem(at: userDataDiskURL, to: tmp)
        let digest = try ChecksumVerifier.sha256Hex(ofFileAt: tmp)
        try fm.moveItem(at: tmp, to: dest)
        let attrs = try fm.attributesOfItem(atPath: dest.path)
        let fileSize = (attrs[.size] as? NSNumber)?.int64Value ?? 0
        let descriptor = BackupDescriptor(
            id: id,
            createdAt: Date(),
            systemVersion: systemVersion,
            diskLogicalBytes: fileSize,
            backupFileBytes: fileSize,
            sha256: digest,
            fileName: fileName
        )
        let metaURL = backupsDirectory.appendingPathComponent("\(id).json")
        let data = try JSONEncoder.toucharium.encode(descriptor)
        try data.write(to: metaURL, options: .atomic)
        return descriptor
    }

    /// Lists all backups sorted newest first.
    public func listBackups() -> [BackupDescriptor] {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(at: backupsDirectory, includingPropertiesForKeys: nil) else {
            return []
        }
        return urls
            .filter { $0.pathExtension == "json" }
            .compactMap { url -> BackupDescriptor? in
                guard let data = try? Data(contentsOf: url) else { return nil }
                return try? JSONDecoder.toucharium.decode(BackupDescriptor.self, from: data)
            }
            .sorted { $0.createdAt > $1.createdAt }
    }

    /// Verifies SHA-256 integrity of a backup and atomically restores it as `userdata.ext4`.
    public func restoreBackup(_ backup: BackupDescriptor) throws {
        let fm = FileManager.default
        let source = backupsDirectory.appendingPathComponent(backup.fileName)
        guard fm.fileExists(atPath: source.path) else {
            throw LomiriumStorageError.backupIntegrityFailure("Backup file missing: \(backup.fileName)")
        }
        _ = try ChecksumVerifier.verify(fileAt: source, expectedSHA256: backup.sha256)
        let staging = disksDirectory.appendingPathComponent(".restore-\(UUID().uuidString).ext4")
        try fm.copyItem(at: source, to: staging)
        if fm.fileExists(atPath: userDataDiskURL.path) {
            _ = try fm.replaceItemAt(userDataDiskURL, withItemAt: staging)
        } else {
            try fm.moveItem(at: staging, to: userDataDiskURL)
        }
    }

    /// Both images use a 16-byte label in their superblock. This is a
    /// compatibility check for local imports, not an authenticity check.
    public static func validateZTOSImage(at url: URL) throws -> DetectedImageFormat {
        let format = try detectImageFormat(at: url)
        guard format == .erofs || format == .ext4 else {
            throw LomiriumStorageError.unsupportedImageFormat(url.lastPathComponent)
        }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        try file.seek(toOffset: format == .erofs ? 1088 : 1144)
        let label = try file.read(upToCount: 16) ?? Data()
        guard String(decoding: label.prefix { $0 != 0 }, as: UTF8.self) == "ZYRIUM_ZTOS" else {
            throw LomiriumStorageError.wrongGuestImage
        }
        return format
    }

    /// Imports a local EROFS or ext4 rootfs image after magic-byte validation and SHA-256 digesting.
    public func importCompatibleRootFS(
        from sourceURL: URL,
        displayName: String = "ztOS (Imported)",
        version: String = "Local Image",
        classification: InstalledGuestClassification = .ztOS
    ) throws -> InstalledSystemMetadata {
        try ensureDirectories()
        let detected = try Self.validateZTOSImage(at: sourceURL)
        let targetName = detected == .ext4 ? "ztos-arm64.ext4" : "ztos-arm64.erofs"
        let destination = imagesDirectory.appendingPathComponent(targetName)
        let staging = imagesDirectory.appendingPathComponent(".\(targetName).staging")
        let fm = FileManager.default
        try? fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: staging.path)
        try? fm.removeItem(at: staging)
        try fm.copyItem(at: sourceURL, to: staging)
        let digest = try ChecksumVerifier.sha256Hex(ofFileAt: staging)
        let attrs = try fm.attributesOfItem(atPath: staging.path)
        let size = (attrs[.size] as? NSNumber)?.int64Value ?? 0
        if fm.fileExists(atPath: destination.path) {
            try? fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: destination.path)
            _ = try fm.replaceItemAt(destination, withItemAt: staging)
        } else {
            try fm.moveItem(at: staging, to: destination)
        }
        // KernariumRuntime requires ext4 rootfs images to be immutable (no write bits).
        if detected == .ext4 {
            try fm.setAttributes([.posixPermissions: 0o444], ofItemAtPath: destination.path)
        }
        let metadata = InstalledSystemMetadata(
            releaseID: "imported-\(digest.prefix(12))",
            displayName: displayName,
            version: version,
            channel: "local-import",
            systemBase: LomiriumIdentity.ztOSBase,
            classification: classification,
            rootfsFileName: targetName,
            rootfsSHA256: digest,
            rootfsSizeBytes: size
        )
        try saveInstalledMetadata(metadata)
        return metadata
    }

    /// Removes the installed rootfs image while optionally keeping `userdata.ext4` for reinstall.
    public func prepareReinstall(preserveUserData: Bool) throws {
        let fm = FileManager.default
        try? fm.removeItem(at: metadataURL)
        try? fm.removeItem(at: installJournalURL)
        if let files = try? fm.contentsOfDirectory(at: imagesDirectory, includingPropertiesForKeys: nil) {
            for file in files {
                try? fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path)
                try? fm.removeItem(at: file)
            }
        }
        if !preserveUserData {
            try? fm.removeItem(at: userDataDiskURL)
            try? fm.removeItem(at: sessionPreviewURL)
        }
    }

    /// Complete factory reset guarded by explicit confirmation phrase.
    public func factoryReset(confirmationPhrase: String) throws {
        guard confirmationPhrase.trimmingCharacters(in: .whitespacesAndNewlines) == Self.factoryResetConfirmationToken else {
            throw LomiriumStorageError.invalidConfirmationPhrase
        }
        let fm = FileManager.default
        if let files = try? fm.contentsOfDirectory(at: imagesDirectory, includingPropertiesForKeys: nil) {
            for file in files {
                try? fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path)
            }
        }
        for item in [imagesDirectory, disksDirectory, downloadsDirectory, logsDirectory, metadataURL, installJournalURL, sessionPreviewURL, sessionRecordURL, configurationURL] {
            try? fm.removeItem(at: item)
        }
        try ensureDirectories()
    }

    public func loadInstalledMetadata() -> InstalledSystemMetadata? {
        guard let data = try? Data(contentsOf: metadataURL) else { return nil }
        return try? JSONDecoder.toucharium.decode(InstalledSystemMetadata.self, from: data)
    }

    public func saveInstalledMetadata(_ metadata: InstalledSystemMetadata) throws {
        try ensureDirectories()
        let data = try JSONEncoder.toucharium.encode(metadata)
        try data.write(to: metadataURL, options: .atomic)
    }

    public func loadConfiguration() -> LomiriumMachineConfiguration {
        guard let data = try? Data(contentsOf: configurationURL),
              let config = try? JSONDecoder.toucharium.decode(LomiriumMachineConfiguration.self, from: data)
        else {
            return LomiriumMachineConfiguration()
        }
        return config
    }

    public func saveConfiguration(_ configuration: LomiriumMachineConfiguration) throws {
        try ensureDirectories()
        let data = try JSONEncoder.toucharium.encode(configuration)
        try data.write(to: configurationURL, options: .atomic)
    }

    public func loadInstallJournal() -> InstallationJournal? {
        guard let data = try? Data(contentsOf: installJournalURL) else { return nil }
        return try? JSONDecoder.toucharium.decode(InstallationJournal.self, from: data)
    }

    public func saveInstallJournal(_ journal: InstallationJournal) throws {
        try ensureDirectories()
        let data = try JSONEncoder.toucharium.encode(journal)
        try data.write(to: installJournalURL, options: .atomic)
    }

    public func clearInstallJournal() {
        let fm = FileManager.default
        try? fm.removeItem(at: installJournalURL)
        try? fm.removeItem(at: downloadResumeDataURL)
        try? fm.removeItem(at: stagedDownloadURL)
    }

    public func activeRootFSURL() -> URL? {
        if let meta = loadInstalledMetadata() {
            let url = imagesDirectory.appendingPathComponent(meta.rootfsFileName)
            if FileManager.default.fileExists(atPath: url.path) {
                return url
            }
        }
        if FileManager.default.fileExists(atPath: installedRootFSURL.path) {
            return installedRootFSURL
        }
        return nil
    }

    public func storageBreakdown() -> StorageBreakdown {
        let rootfs = directoryLogicalSize(imagesDirectory)
        let diskLogical = fileLogicalSize(userDataDiskURL)
        let diskAllocated = fileAllocatedSize(userDataDiskURL)
        let backups = directoryLogicalSize(backupsDirectory)
        let caches = directoryLogicalSize(downloadsDirectory) + directoryLogicalSize(logsDirectory)
        return StorageBreakdown(
            rootfsBytes: rootfs,
            userDiskAllocatedBytes: diskAllocated,
            userDiskLogicalBytes: diskLogical,
            backupsBytes: backups,
            cacheAndLogsBytes: caches,
            hostAvailableBytes: availableHostBytes()
        )
    }

    public func availableHostBytes() -> Int64 {
        let values = try? rootDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
        if let important = values?.volumeAvailableCapacityForImportantUsage, important > 0 {
            return important
        }
        return Int64(values?.volumeAvailableCapacity ?? 0)
    }

    private func fileLogicalSize(_ url: URL) -> Int64 {
        let values = try? url.resourceValues(forKeys: [.fileSizeKey])
        return Int64(values?.fileSize ?? 0)
    }

    private func fileAllocatedSize(_ url: URL) -> Int64 {
        let values = try? url.resourceValues(forKeys: [.fileAllocatedSizeKey, .fileSizeKey])
        if let allocated = values?.fileAllocatedSize {
            return Int64(allocated)
        }
        return Int64(values?.fileSize ?? 0)
    }

    private func directoryLogicalSize(_ url: URL) -> Int64 {
        guard let enumerator = FileManager.default.enumerator(
            at: url,
            includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey]
        ) else { return 0 }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            if values?.isRegularFile == true {
                total += Int64(values?.fileSize ?? 0)
            }
        }
        return total
    }
}

public extension JSONEncoder {
    static var toucharium: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }
}

public extension JSONDecoder {
    static var toucharium: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
