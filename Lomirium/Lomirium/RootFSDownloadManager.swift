// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation
import Observation
import LomiriumCore

/// Manages versioned ztOS rootfs manifest fetching, resumable HTTP downloads
/// (`URLSessionDownloadTask` with persisted resume data), streaming SHA-256 verification,
/// staging, persistent disk allocation, and recovery of interrupted installations.
@Observable
@MainActor
final class RootFSDownloadManager: NSObject {
    var availableReleases: [GuestRelease] = []
    var isLoadingManifest = false
    var manifestError: String?

    var currentStep: SetupWizardStep = .selectVersion
    var selectedRelease: GuestRelease?
    var isDownloading = false
    var isPaused = false
    var isVerifying = false
    var bytesWritten: Int64 = 0
    var totalBytesExpected: Int64 = 0
    var statusMessage = ""
    var errorMessage: String?

    var interruptedJournal: InstallationJournal?

    private let storage: LomiriumStorageManager
    private var downloadSession: URLSession!
    private var activeTask: URLSessionDownloadTask?
    private var onInstallCompleted: ((InstalledSystemMetadata) -> Void)?

    var progressFraction: Double {
        guard totalBytesExpected > 0 else { return 0 }
        return min(1.0, max(0.0, Double(bytesWritten) / Double(totalBytesExpected)))
    }

    init(storage: LomiriumStorageManager) {
        self.storage = storage
        super.init()
        let config = URLSessionConfiguration.default
        config.waitsForConnectivity = true
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        self.downloadSession = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        self.interruptedJournal = storage.loadInstallJournal().flatMap {
            $0.status == .inProgress || $0.status == .interrupted ? $0 : nil
        }
    }

    /// Loads available ztOS releases from the configured remote manifest URL,
    /// falling back to a bundled manifest if present when offline.
    func fetchManifest(from remoteURL: URL?) async {
        isLoadingManifest = true
        manifestError = nil
        defer { isLoadingManifest = false }

        if let remoteURL {
            do {
                let request = URLRequest(url: remoteURL, cachePolicy: .reloadIgnoringLocalCacheData,
                                         timeoutInterval: 15)
                let (data, response) = try await URLSession.shared.data(for: request)
                if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                    throw URLError(.badServerResponse)
                }
                // A stale CDN response can point a new app back to the old desktop.
                // Keep this build's bundled image available during a rollout.
                let releases = try RootFSManifest.ztOSReleases(from: data).filter {
                    $0.minimumLomiriumVersion.compare(LomiriumIdentity.version, options: .numeric) != .orderedAscending
                }
                guard !releases.isEmpty else { throw RootFSManifestError.emptyReleaseList }
                availableReleases = releases
                if selectedRelease == nil {
                    selectedRelease = releases.first
                }
                return
            } catch {
                manifestError = "Could not fetch online manifest (\(error.localizedDescription)). You can retry or import a local EROFS/ext4 image from Files."
            }
        }

        if let bundledURL = Bundle.main.url(forResource: "ztos-manifest", withExtension: "json"),
           let data = try? Data(contentsOf: bundledURL),
           let releases = try? RootFSManifest.ztOSReleases(from: data) {
            availableReleases = releases
            if selectedRelease == nil {
                selectedRelease = releases.first
            }
        }
    }

    func startOrResumeDownload(
        release: GuestRelease,
        diskSizeGiB: UInt32,
        onComplete: @escaping (InstalledSystemMetadata) -> Void
    ) {
        self.selectedRelease = release
        self.onInstallCompleted = onComplete
        self.errorMessage = nil
        self.isPaused = false
        self.isDownloading = true
        self.currentStep = .download
        self.totalBytesExpected = release.sizeBytes
        self.statusMessage = "Connecting to download \(release.name)..."

        do {
            try storage.ensureDirectories()
            // A previous download can refer to a different release even when
            // the underlying ztOS version and filename are unchanged.
            let previous = storage.loadInstallJournal()?.release
            let sameImage = previous?.sha256 == release.sha256 && previous?.downloadURL == release.downloadURL
            if !sameImage {
                try? FileManager.default.removeItem(at: storage.downloadResumeDataURL)
                bytesWritten = 0
            }
            let resumeData = sameImage ? (try? Data(contentsOf: storage.downloadResumeDataURL)) : nil
            let journal = InstallationJournal(
                release: release,
                currentStep: .download,
                status: .inProgress,
                downloadedBytes: bytesWritten,
                totalBytes: release.sizeBytes,
                hasResumeData: resumeData != nil
            )
            try storage.saveInstallJournal(journal)
            self.interruptedJournal = journal

            let task: URLSessionDownloadTask
            if let resumeData, !resumeData.isEmpty {
                statusMessage = "Resuming download of \(release.name)..."
                task = downloadSession.downloadTask(withResumeData: resumeData)
            } else {
                task = downloadSession.downloadTask(with: release.downloadURL)
            }
            self.activeTask = task
            self.configuredDiskSizeGiB = diskSizeGiB
            task.resume()
        } catch {
            failInstall(error.localizedDescription)
        }
    }

    private var configuredDiskSizeGiB: UInt32 = LomiriumMachineConfiguration.defaultDiskGiB

    func pauseDownload() {
        guard let task = activeTask else { return }
        isPaused = true
        isDownloading = false
        statusMessage = "Download paused — resume data saved."
        task.cancel { [weak self] resumeData in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let resumeData {
                    try? resumeData.write(to: self.storage.downloadResumeDataURL, options: .atomic)
                }
                if var journal = self.interruptedJournal {
                    journal.status = .interrupted
                    journal.downloadedBytes = self.bytesWritten
                    journal.hasResumeData = resumeData != nil
                    journal.updatedAt = Date()
                    try? self.storage.saveInstallJournal(journal)
                    self.interruptedJournal = journal
                }
            }
        }
        activeTask = nil
    }

    func discardInterruptedInstall() {
        activeTask?.cancel()
        activeTask = nil
        isDownloading = false
        isPaused = false
        isVerifying = false
        bytesWritten = 0
        totalBytesExpected = 0
        storage.clearInstallJournal()
        interruptedJournal = nil
        currentStep = .selectVersion
        statusMessage = ""
        errorMessage = nil
    }

    /// Completes steps 3–5 offline once a downloaded file arrives on disk.
    private func finalizeDownloadedFile(at stagedURL: URL, for release: GuestRelease) async {
        isDownloading = false
        isVerifying = true
        currentStep = .verifyIntegrity
        statusMessage = "Verifying SHA-256 checksum..."
        updateJournal(step: .verifyIntegrity, status: .inProgress)

        let storageCopy = storage
        let diskGiB = configuredDiskSizeGiB

        do {
            // Step 3: Streaming SHA-256 verification off main actor
            let verifiedDigest = try await Task.detached(priority: .userInitiated) { () -> String in
                return try ChecksumVerifier.verify(fileAt: stagedURL, expectedSHA256: release.sha256)
            }.value

            // Step 4: Validate container magic and stage rootfs image atomically
            currentStep = .extractImage
            statusMessage = "Staging verified ARM64 root filesystem..."
            updateJournal(step: .extractImage, status: .inProgress)

            let metadata = try await Task.detached(priority: .userInitiated) { () -> InstalledSystemMetadata in
                let detected = try LomiriumStorageManager.validateZTOSImage(at: stagedURL)
                guard detected == .erofs, release.format == .erofs, release.classification == .ztOS else {
                    throw LomiriumStorageError.unsupportedImageFormat(
                        "\(release.downloadURL.lastPathComponent) (expected a Zyrium ztOS EROFS image)"
                    )
                }
                let targetName = storageCopy.installedRootFSURL.lastPathComponent
                let destination = storageCopy.imagesDirectory.appendingPathComponent(targetName)
                let fm = FileManager.default
                if fm.fileExists(atPath: destination.path) {
                    try? fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: destination.path)
                    _ = try fm.replaceItemAt(destination, withItemAt: stagedURL)
                } else {
                    try fm.moveItem(at: stagedURL, to: destination)
                }
                let attrs = try fm.attributesOfItem(atPath: destination.path)
                let size = (attrs[.size] as? NSNumber)?.int64Value ?? release.sizeBytes
                let meta = InstalledSystemMetadata(
                    releaseID: release.id,
                    displayName: release.name,
                    version: release.version,
                    channel: release.channel,
                    systemBase: release.systemBase,
                    classification: release.classification,
                    rootfsFileName: targetName,
                    rootfsSHA256: verifiedDigest,
                    rootfsSizeBytes: size
                )
                try storageCopy.saveInstalledMetadata(meta)
                return meta
            }.value

            // Step 5: Allocate persistent virtual disk (userdata.ext4)
            currentStep = .configureDisk
            statusMessage = "Configuring \(diskGiB) GiB persistent virtual disk..."
            updateJournal(step: .configureDisk, status: .inProgress)

            _ = try await Task.detached(priority: .userInitiated) {
                try storageCopy.ensureUserDataDisk(sizeGiB: diskGiB)
            }.value

            storage.clearInstallJournal()
            interruptedJournal = nil
            isVerifying = false
            currentStep = .initialBoot
            statusMessage = "System ready for first boot."
            onInstallCompleted?(metadata)
        } catch {
            isVerifying = false
            failInstall(error.localizedDescription)
        }
    }

    private func updateJournal(step: SetupWizardStep, status: InstallationJournal.Status) {
        guard var journal = interruptedJournal else { return }
        journal.currentStep = step
        journal.status = status
        journal.downloadedBytes = bytesWritten
        journal.updatedAt = Date()
        try? storage.saveInstallJournal(journal)
        interruptedJournal = journal
    }

    private func failInstall(_ message: String) {
        isDownloading = false
        isVerifying = false
        errorMessage = message
        statusMessage = "Installation interrupted."
        if var journal = interruptedJournal {
            journal.status = .interrupted
            journal.lastErrorMessage = message
            journal.updatedAt = Date()
            try? storage.saveInstallJournal(journal)
            interruptedJournal = journal
        }
    }
}

extension RootFSDownloadManager: URLSessionDownloadDelegate {
    nonisolated func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.bytesWritten = totalBytesWritten
            if totalBytesExpectedToWrite > 0 {
                self.totalBytesExpected = totalBytesExpectedToWrite
            }
            let mbDone = Double(totalBytesWritten) / 1_048_576.0
            let mbTotal = Double(self.totalBytesExpected) / 1_048_576.0
            self.statusMessage = String(format: "Downloading %.1f / %.1f MiB", mbDone, mbTotal)
        }
    }

    nonisolated func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        if let http = downloadTask.response as? HTTPURLResponse,
           !(200...299).contains(http.statusCode) {
            let statusCode = http.statusCode
            Task { @MainActor [weak self] in
                self?.failInstall(
                    "Download failed with HTTP \(statusCode). If the rootfs is not uploaded to this release yet, import Zyrium-ztOS-arm64.erofs locally from Files."
                )
            }
            return
        }
        // Move immediately out of URLSession's ephemeral temp location before returning.
        let staged = storage.stagedDownloadURL
        let fm = FileManager.default
        do {
            try storage.ensureDirectories()
            try? fm.removeItem(at: staged)
            try fm.moveItem(at: location, to: staged)
            Task { @MainActor [weak self] in
                guard let self, let release = self.selectedRelease else { return }
                await self.finalizeDownloadedFile(at: staged, for: release)
            }
        } catch {
            Task { @MainActor [weak self] in
                self?.failInstall("Failed to stage downloaded file: \(error.localizedDescription)")
            }
        }
    }

    nonisolated func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didCompleteWithError error: Error?
    ) {
        guard let error else { return }
        let nsError = error as NSError
        if nsError.code == NSURLErrorCancelled { return }
        let resumeData = nsError.userInfo[NSURLSessionDownloadTaskResumeData] as? Data
        Task { @MainActor [weak self] in
            guard let self else { return }
            if let resumeData {
                try? resumeData.write(to: self.storage.downloadResumeDataURL, options: .atomic)
            }
            self.failInstall(error.localizedDescription)
        }
    }
}
