// SPDX-License-Identifier: GPL-2.0-or-later

import SwiftUI
import TouchariumCore
import UniformTypeIdentifiers

/// Guided 7-step Ubuntu Touch installation wizard requiring zero manual shell commands:
/// 1. Select version -> 2. Resumable download -> 3. SHA-256 verification ->
/// 4. RootFS staging -> 5. Virtual disk setup -> 6. First boot -> 7. Live Lomiri display.
struct SetupWizardView: View {
    @Bindable var controller: TouchariumRuntimeController
    @Environment(\.dismiss) private var dismiss

    @State private var diskSizeGiB: Double = Double(TouchariumMachineConfiguration.defaultDiskGiB)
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
            .background(TouchariumTheme.oledBlack.ignoresSafeArea())
            .navigationTitle("Ubuntu Touch Setup")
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
                let manifestURLString = Bundle.main.object(forInfoDictionaryKey: "TouchariumManifestURL") as? String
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
                    .foregroundStyle(TouchariumTheme.accentOrange)
                Spacer()
                Text(downloader.currentStep.title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(TouchariumTheme.textPrimary)
            }

            HStack(spacing: 4) {
                ForEach(SetupWizardStep.allCases) { step in
                    Capsule()
                        .fill(
                            step <= downloader.currentStep
                                ? AnyShapeStyle(TouchariumTheme.horizonGradient)
                                : AnyShapeStyle(TouchariumTheme.surfaceSecondary)
                        )
                        .frame(height: 5)
                }
            }

            Text(downloader.currentStep.detail)
                .font(.footnote)
                .foregroundStyle(TouchariumTheme.textSecondary)
        }
        .padding(14)
        .touchariumGlassCard(cornerRadius: 20)
    }

    private var versionSelectionSection: some View {
        VStack(spacing: 14) {
            if downloader.isLoadingManifest {
                ProgressView("Loading Ubuntu Touch manifest...")
                    .padding(24)
            } else if downloader.availableReleases.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "wifi.exclamationmark")
                        .font(.title)
                        .foregroundStyle(TouchariumTheme.accentOrange)
                    Text(downloader.manifestError ?? "No online releases loaded.")
                        .font(.footnote)
                        .foregroundStyle(TouchariumTheme.textSecondary)
                        .multilineTextAlignment(.center)
                }
                .padding(16)
                .touchariumGlassCard(cornerRadius: 18)
            } else {
                ForEach(downloader.availableReleases) { release in
                    releaseRow(release)
                }
            }

            // Virtual disk allocation slider
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Persistent Virtual Disk")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Text("\(Int(diskSizeGiB)) GiB")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(TouchariumTheme.accentPurple)
                }
                Slider(
                    value: $diskSizeGiB,
                    in: Double(TouchariumMachineConfiguration.minimumDiskGiB)...64,
                    step: 2
                )
                .tint(TouchariumTheme.accentPurple)
                Text("Sparse ext4 storage for user data, settings, and Ubuntu Touch Click apps. Only consumes space actually written.")
                    .font(.caption)
                    .foregroundStyle(TouchariumTheme.textSecondary)
            }
            .padding(14)
            .touchariumGlassCard(cornerRadius: 18)

            if let localImportError {
                Label(localImportError, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(TouchariumTheme.statusRed)
            }

            if let release = downloader.selectedRelease {
                Button {
                    controller.configuration.virtualDiskGiB = UInt32(diskSizeGiB)
                    controller.saveConfiguration()
                    downloader.startOrResumeDownload(
                        release: release,
                        diskSizeGiB: UInt32(diskSizeGiB)
                    ) { metadata in
                        controller.markInstallCompleted(metadata)
                    }
                } label: {
                    Label("Download & Install \(release.version)", systemImage: "arrow.down.circle.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
                .tint(TouchariumTheme.accentPurple)
                .accessibilityIdentifier("toucharium.wizard.downloadButton")
            }

            Button {
                showLocalFileImporter = true
            } label: {
                Label("Import Local ARM64 RootFS (.erofs / .ext4)", systemImage: "folder.badge.plus")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
            }
            .buttonStyle(.bordered)
            .tint(TouchariumTheme.accentOrange)
            .accessibilityIdentifier("toucharium.wizard.importButton")
        }
    }

    private func releaseRow(_ release: UbuntuTouchRelease) -> some View {
        let isSelected = downloader.selectedRelease?.id == release.id
        return Button {
            downloader.selectedRelease = release
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? TouchariumTheme.accentPurple : TouchariumTheme.textTertiary)
                VStack(alignment: .leading, spacing: 4) {
                    Text(release.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(TouchariumTheme.textPrimary)
                    Text("\(release.version) • \(release.ubuntuBase) • \(ByteCountFormatter.string(fromByteCount: release.sizeBytes, countStyle: .file))")
                        .font(.caption)
                        .foregroundStyle(TouchariumTheme.textSecondary)
                    Text(release.classification.displayBadge)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(TouchariumTheme.accentOrange)
                    Text(release.releaseNotes)
                        .font(.caption2)
                        .foregroundStyle(TouchariumTheme.textTertiary)
                        .lineLimit(3)
                }
                Spacer()
            }
            .padding(14)
            .touchariumGlassCard(cornerRadius: 18)
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(
                        isSelected ? TouchariumTheme.accentPurple : Color.clear,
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
                    .tint(TouchariumTheme.accentPurple)
            } else {
                ProgressView()
                    .tint(TouchariumTheme.accentOrange)
            }

            Text(downloader.statusMessage)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(TouchariumTheme.textPrimary)
                .multilineTextAlignment(.center)

            if let error = downloader.errorMessage {
                Label(error, systemImage: "xmark.octagon.fill")
                    .font(.caption)
                    .foregroundStyle(TouchariumTheme.statusRed)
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
                    .tint(TouchariumTheme.accentPurple)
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
                .foregroundStyle(TouchariumTheme.statusGreen)
            Text("Ubuntu Touch Installed")
                .font(.title3.weight(.semibold))
                .foregroundStyle(TouchariumTheme.textPrimary)
            Text("Your ARM64 rootfs and persistent ext4 virtual disk are verified and stored offline inside the app sandbox.")
                .font(.footnote)
                .foregroundStyle(TouchariumTheme.textSecondary)
                .multilineTextAlignment(.center)

            Button {
                downloader.currentStep = .liveSession
                dismiss()
                controller.startUbuntuTouch()
            } label: {
                Label("Boot Ubuntu Touch Now", systemImage: "play.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
            .buttonStyle(.borderedProminent)
            .tint(TouchariumTheme.accentPurple)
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
            do {
                controller.configuration.virtualDiskGiB = UInt32(diskSizeGiB)
                controller.saveConfiguration()
                try controller.importLocalImage(from: url)
                downloader.currentStep = .initialBoot
            } catch {
                localImportError = error.localizedDescription
            }
        case .failure(let error):
            localImportError = error.localizedDescription
        }
    }
}
