// SPDX-License-Identifier: GPL-2.0-or-later

import SwiftUI
import LomiriumCore
import UniformTypeIdentifiers

/// Guided 7-step ztOS installation wizard requiring zero manual shell commands:
/// 1. Select version -> 2. Resumable download -> 3. SHA-256 verification ->
/// 4. RootFS staging -> 5. Virtual disk setup -> 6. First boot -> 7. Live ztMETRO display.
struct SetupWizardView: View {
    @Bindable var controller: LomiriumRuntimeController
    @Environment(\.dismiss) private var dismiss

    @State private var diskSizeGiB: Double = Double(LomiriumMachineConfiguration.defaultDiskGiB)
    @State private var showLocalFileImporter = false
    @State private var localImportError: String?

    private var downloader: RootFSDownloadManager { controller.downloadManager }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    stepProgressHeader

                    switch downloader.currentStep {
                    case .selectVersion:
                        versionSelectionSection
                    case .download, .verifyIntegrity, .extractImage, .configureDisk:
                        activeInstallProgressSection
                    case .initialBoot, .liveSession:
                        readyToBootSection
                    }
                }
                .padding(16)
            }
            .background(LomiriumTheme.oledBlack.ignoresSafeArea())
            .navigationTitle(controller.installedSystem == nil ? "ztOS Setup" : "Update ztOS")
            .interactiveDismissDisabled(downloader.isDownloading || downloader.isVerifying)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if controller.installedSystem != nil && !downloader.isDownloading && !downloader.isVerifying {
                        Button("Close") { dismiss() }
                    }
                }
            }
            .task {
                diskSizeGiB = Double(controller.configuration.virtualDiskGiB)
                let manifestURLString = Bundle.main.object(forInfoDictionaryKey: "ZyriumManifestURL") as? String
                let url = manifestURLString.flatMap(URL.init(string:))
                await downloader.fetchManifest(from: url)
            }
            .fileImporter(
                isPresented: $showLocalFileImporter,
                allowedContentTypes: [.data, .item],
                allowsMultipleSelection: false
            ) { result in
                handleLocalImport(result)
            }
        }
        .preferredColorScheme(.dark)
    }

    private var stepProgressHeader: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Step \(downloader.currentStep.rawValue) of \(SetupWizardStep.allCases.count)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(LomiriumTheme.accentOrange)
                Spacer()
                Text(downloader.currentStep.title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(LomiriumTheme.textPrimary)
            }

            HStack(spacing: 4) {
                ForEach(SetupWizardStep.allCases) { step in
                    Capsule()
                        .fill(
                            step <= downloader.currentStep
                                ? AnyShapeStyle(LomiriumTheme.horizonGradient)
                                : AnyShapeStyle(LomiriumTheme.surfaceSecondary)
                        )
                        .frame(height: 5)
                }
            }

            Text(downloader.currentStep.detail)
                .font(.footnote)
                .foregroundStyle(LomiriumTheme.textSecondary)
        }
        .padding(14)
        .touchariumGlassCard(cornerRadius: 20)
    }

    private var versionSelectionSection: some View {
        VStack(spacing: 14) {
            if downloader.isLoadingManifest {
                ProgressView("Loading ztOS manifest...")
                    .padding(24)
            } else if downloader.availableReleases.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "wifi.exclamationmark")
                        .font(.title)
                        .foregroundStyle(LomiriumTheme.accentOrange)
                    Text(downloader.manifestError ?? "No online releases loaded.")
                        .font(.footnote)
                        .foregroundStyle(LomiriumTheme.textSecondary)
                        .multilineTextAlignment(.center)
                }
                .padding(16)
                .touchariumGlassCard(cornerRadius: 18)
            } else {
                ForEach(downloader.availableReleases) { release in
                    releaseRow(release)
                }
            }

            if controller.hasLegacyInstallation && controller.installedSystem == nil {
                Label("Your Ubuntu Touch installation stays separate. Zyrium starts with a new ztOS disk. Personal files are not copied automatically.", systemImage: "externaldrive.badge.checkmark")
                    .font(.footnote)
                    .foregroundStyle(LomiriumTheme.textSecondary)
            }

            if controller.installedSystem != nil {
                Label("The verified image replaces the system only. Your existing data disk, apps and personal files stay in place. Back up before updating.", systemImage: "externaldrive.badge.checkmark")
                    .font(.footnote)
                    .foregroundStyle(LomiriumTheme.textSecondary)
            } else {
                // Virtual disk allocation slider
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Persistent Virtual Disk")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Text("\(Int(diskSizeGiB)) GiB")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(LomiriumTheme.accentPurple)
                    }
                    Slider(
                        value: $diskSizeGiB,
                        in: Double(LomiriumMachineConfiguration.minimumDiskGiB)...64,
                        step: 2
                    )
                    .tint(LomiriumTheme.accentPurple)
                    Text("Sparse ext4 storage for user data, settings, and ztOS applications. Only consumes space actually written.")
                        .font(.caption)
                        .foregroundStyle(LomiriumTheme.textSecondary)
                }
                .padding(14)
                .touchariumGlassCard(cornerRadius: 18)
            }

            if let localImportError {
                Label(localImportError, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(LomiriumTheme.statusRed)
            }

            if let release = downloader.selectedRelease {
                Button {
                    guard !controller.sessionState.isActive, !controller.isStorageOperationBusy else { return }
                    controller.configuration.virtualDiskGiB = UInt32(diskSizeGiB)
                    controller.saveConfiguration()
                    downloader.startOrResumeDownload(
                        release: release,
                        diskSizeGiB: UInt32(diskSizeGiB)
                    ) { metadata in
                        controller.markInstallCompleted(metadata)
                    }
                } label: {
                    Label(controller.installedSystem == nil ? "Download & Install \(release.version)" : "Update to Zyrium \(release.minimumLomiriumVersion)", systemImage: "arrow.down.circle.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
                .tint(LomiriumTheme.accentPurple)
                .disabled(controller.sessionState.isActive || controller.isStorageOperationBusy ||
                          controller.installedSystem?.rootfsSHA256 == release.sha256)
                .accessibilityIdentifier("toucharium.wizard.downloadButton")
            }

            Button {
                showLocalFileImporter = true
            } label: {
                if controller.isStorageOperationBusy {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("Importing & Verifying Image...")
                    }
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                } else {
                    Label("Import Zyrium ztOS image (.erofs / .ext4)", systemImage: "folder.badge.plus")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }
            }
            .buttonStyle(.bordered)
            .tint(LomiriumTheme.accentOrange)
            .disabled(controller.isStorageOperationBusy)
            .accessibilityIdentifier("toucharium.wizard.importButton")
        }
    }

    private func releaseRow(_ release: GuestRelease) -> some View {
        let isSelected = downloader.selectedRelease?.id == release.id
        return Button {
            downloader.selectedRelease = release
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? LomiriumTheme.accentPurple : LomiriumTheme.textTertiary)
                VStack(alignment: .leading, spacing: 4) {
                    Text(release.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(LomiriumTheme.textPrimary)
                    Text("\(release.version) • \(release.systemBase) • \(ByteCountFormatter.string(fromByteCount: release.sizeBytes, countStyle: .file))")
                        .font(.caption)
                        .foregroundStyle(LomiriumTheme.textSecondary)
                    Text("Zyrium \(release.minimumLomiriumVersion) · \(release.classification.displayBadge)")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(LomiriumTheme.accentOrange)
                    Text(release.releaseNotes)
                        .font(.caption2)
                        .foregroundStyle(LomiriumTheme.textTertiary)
                        .lineLimit(3)
                }
                Spacer()
            }
            .padding(14)
            .touchariumGlassCard(cornerRadius: 18)
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(
                        isSelected ? LomiriumTheme.accentPurple : Color.clear,
                        lineWidth: 1.5
                    )
            )
        }
        .buttonStyle(.plain)
    }

    private var activeInstallProgressSection: some View {
        VStack(spacing: 16) {
            if downloader.currentStep == .download {
                ProgressView(value: downloader.progressFraction)
                    .tint(LomiriumTheme.accentPurple)
            } else {
                ProgressView()
                    .tint(LomiriumTheme.accentOrange)
            }

            Text(downloader.statusMessage)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(LomiriumTheme.textPrimary)
                .multilineTextAlignment(.center)

            if let error = downloader.errorMessage {
                Label(error, systemImage: "xmark.octagon.fill")
                    .font(.caption)
                    .foregroundStyle(LomiriumTheme.statusRed)
            }

            HStack(spacing: 12) {
                if downloader.isDownloading {
                    Button("Pause") {
                        downloader.pauseDownload()
                    }
                    .buttonStyle(.bordered)
                } else if let release = downloader.selectedRelease, downloader.currentStep == .download {
                    Button("Resume Download") {
                        downloader.startOrResumeDownload(
                            release: release,
                            diskSizeGiB: UInt32(diskSizeGiB)
                        ) { metadata in
                            controller.markInstallCompleted(metadata)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(LomiriumTheme.accentPurple)
                }

                Button("Cancel", role: .destructive) {
                    downloader.discardInterruptedInstall()
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .touchariumGlassCard(cornerRadius: 20)
    }

    private var readyToBootSection: some View {
        VStack(spacing: 16) {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 48))
                .foregroundStyle(LomiriumTheme.statusGreen)
            Text("ztOS Installed")
                .font(.title3.weight(.semibold))
                .foregroundStyle(LomiriumTheme.textPrimary)
            Text("Your ARM64 rootfs and persistent ext4 virtual disk are verified and stored offline inside the app sandbox.")
                .font(.footnote)
                .foregroundStyle(LomiriumTheme.textSecondary)
                .multilineTextAlignment(.center)

            Button {
                downloader.currentStep = .liveSession
                controller.dismissActiveSheetAndStart(recoveryMode: false)
            } label: {
                Label("Boot ztOS Now", systemImage: "play.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
            .buttonStyle(.borderedProminent)
            .tint(LomiriumTheme.accentPurple)
            .accessibilityIdentifier("toucharium.wizard.bootNowButton")
        }
        .padding(18)
        .touchariumGlassCard(cornerRadius: 20)
    }

    private func handleLocalImport(_ result: Result<[URL], Error>) {
        localImportError = nil
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            controller.configuration.virtualDiskGiB = UInt32(diskSizeGiB)
            controller.saveConfiguration()
            Task {
                do {
                    try await controller.importLocalImageAsync(from: url)
                    downloader.currentStep = .initialBoot
                } catch {
                    localImportError = error.localizedDescription
                }
            }
        case .failure(let error):
            localImportError = error.localizedDescription
        }
    }
}
