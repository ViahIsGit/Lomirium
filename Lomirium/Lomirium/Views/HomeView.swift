// SPDX-License-Identifier: GPL-2.0-or-later

import SwiftUI
import LomiriumCore

/// Lomirium OLED Home Screen showcasing Horizon branding, installed Ubuntu Touch
/// status, real last-session preview, Start/Stop/Restart controls, JIT status,
/// machine summary, and storage utilization.
struct HomeView: View {
    @Bindable var controller: LomiriumRuntimeController

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    headerIdentityCard

                    if let interrupted = controller.downloadManager.interruptedJournal {
                        interruptedInstallBanner(interrupted)
                    }

                    if let system = controller.installedSystem {
                        sessionPreviewCard(system: system)
                        primaryControlsRow
                        machineStatusGrid
                    } else {
                        notInstalledCard
                    }

                    jitStatusCard
                    storageSummaryCard
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .background(
                ZStack {
                    LomiriumTheme.oledBlack.ignoresSafeArea()
                    LomiriumTheme.subtleHorizonGlow.ignoresSafeArea()
                }
            )
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Text(LomiriumIdentity.appName)
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(LomiriumTheme.textPrimary)
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        controller.presentSheet(.developerTools)
                    } label: {
                        Image(systemName: "terminal")
                            .foregroundStyle(LomiriumTheme.accentOrange)
                    }
                    .accessibilityLabel("Developer Tools")

                    Button {
                        controller.presentSheet(.settings)
                    } label: {
                        Image(systemName: "gearshape.fill")
                            .foregroundStyle(LomiriumTheme.textPrimary)
                    }
                    .accessibilityLabel("Settings")
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private var headerIdentityCard: some View {
        HStack(spacing: 14) {
            Image("LomiriumMark")
                .resizable()
                .scaledToFit()
                .frame(width: 56, height: 56)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(LomiriumTheme.borderSubtle, lineWidth: 0.75)
                )

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(controller.installedSystem?.displayName ?? "Ubuntu Touch")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(LomiriumTheme.textPrimary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    statusPill
                }

                Text(installedSubtitle)
                    .font(.footnote)
                    .foregroundStyle(LomiriumTheme.textSecondary)

                if let classification = controller.installedSystem?.classification {
                    Text(classification.displayBadge)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(LomiriumTheme.accentPurple)
                }
            }
        }
        .padding(14)
        .touchariumGlassCard(cornerRadius: 22)
    }

    private var installedSubtitle: String {
        if let sys = controller.installedSystem {
            return "Version \(sys.version) • Channel \(sys.channel) • ARM64"
        }
        return "\(LomiriumIdentity.appName) \(LomiriumIdentity.version) \"\(LomiriumIdentity.codename)\" by \(LomiriumIdentity.developer)"
    }

    private var statusPill: some View {
        let color: Color = {
            switch controller.sessionState {
            case .running: return LomiriumTheme.statusGreen
            case .booting, .stopping: return LomiriumTheme.accentOrange
            case .failed: return LomiriumTheme.statusRed
            case .stopped: return LomiriumTheme.textTertiary
            }
        }()

        return HStack(spacing: 5) {
            Circle()
                .fill(color)
                .frame(width: 7, height: 7)
            Text(controller.sessionState.badgeText)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(LomiriumTheme.textPrimary)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(LomiriumTheme.surfaceSecondary, in: Capsule())
    }

    private func interruptedInstallBanner(_ journal: InstallationJournal) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Interrupted Installation Detected", systemImage: "exclamationmark.triangle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(LomiriumTheme.accentOrange)
            Text("Setup paused during \"\(journal.currentStep.title)\" for \(journal.release.name).")
                .font(.footnote)
                .foregroundStyle(LomiriumTheme.textSecondary)
            HStack(spacing: 10) {
                Button("Resume Setup") {
                    controller.presentSheet(.setupWizard)
                }
                .buttonStyle(.borderedProminent)
                .tint(LomiriumTheme.accentPurple)

                Button("Discard", role: .destructive) {
                    controller.downloadManager.discardInterruptedInstall()
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .touchariumGlassCard(cornerRadius: 20)
    }

    private func sessionPreviewCard(system: InstalledSystemMetadata) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack {
                if let preview = controller.lastPreviewImage {
                    Image(uiImage: preview)
                        .resizable()
                        .scaledToFill()
                        .frame(maxWidth: .infinity, minHeight: 170, maxHeight: 210)
                        .clipped()
                } else {
                    VStack(spacing: 10) {
                        Image(systemName: "rectangle.on.rectangle.angled")
                            .font(.largeTitle)
                            .foregroundStyle(LomiriumTheme.horizonGradient)
                        Text("No Session Snapshot Yet")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(LomiriumTheme.textPrimary)
                        Text("Start Ubuntu Touch to render the live Mir / Lomiri session locally on this iPhone.")
                            .font(.caption)
                            .foregroundStyle(LomiriumTheme.textSecondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 18)
                    }
                    .frame(maxWidth: .infinity, minHeight: 164)
                    .background(LomiriumTheme.oledBlack.opacity(0.85))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(LomiriumTheme.borderSubtle, lineWidth: 0.75)
            )
            .onTapGesture {
                if controller.sessionState.isActive {
                    controller.showGuestSession = true
                }
            }

            if case .failed(let message) = controller.sessionState {
                Label(message, systemImage: "xmark.octagon.fill")
                    .font(.caption)
                    .foregroundStyle(LomiriumTheme.statusRed)
            } else if let lastBoot = system.lastBootedAt {
                Text("Last session: \(lastBoot.formatted(date: .abbreviated, time: .shortened)) • Boot #\(system.bootCount)")
                    .font(.caption)
                    .foregroundStyle(LomiriumTheme.textSecondary)
            } else {
                Text("Ready for offline local boot • SHA-256 verified")
                    .font(.caption)
                    .foregroundStyle(LomiriumTheme.textSecondary)
            }
        }
        .padding(14)
        .touchariumGlassCard(cornerRadius: 22)
    }

    private var primaryControlsRow: some View {
        HStack(spacing: 10) {
            Button {
                if controller.sessionState.isActive {
                    controller.showGuestSession = true
                } else {
                    controller.startUbuntuTouch()
                }
            } label: {
                Label(controller.sessionState.isActive ? "Resume" : "Start", systemImage: "play.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
            .buttonStyle(.borderedProminent)
            .tint(LomiriumTheme.accentPurple)
            .accessibilityIdentifier("toucharium.home.startButton")

            Button {
                controller.restartUbuntuTouch()
            } label: {
                Label("Restart", systemImage: "arrow.clockwise")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
            .buttonStyle(.bordered)
            .tint(LomiriumTheme.accentOrange)
            .disabled(!controller.sessionState.isActive)
            .accessibilityIdentifier("toucharium.home.restartButton")

            Button(role: .destructive) {
                controller.stopUbuntuTouch()
            } label: {
                Label("Stop", systemImage: "stop.fill")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
            .buttonStyle(.bordered)
            .disabled(!controller.sessionState.isActive)
            .accessibilityIdentifier("toucharium.home.stopButton")
        }
    }

    private var machineStatusGrid: some View {
        let cfg = controller.configuration
        return LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
            metricTile(
                icon: "memorychip",
                title: "Guest RAM",
                value: "\(cfg.guestMemoryMiB) MiB",
                accent: LomiriumTheme.accentPurple
            )
            metricTile(
                icon: "cpu",
                title: "Virtual CPUs",
                value: "\(cfg.vcpuCount) ARM64",
                accent: LomiriumTheme.accentOrange
            )
            metricTile(
                icon: "display",
                title: "Graphics",
                value: cfg.graphicsBackend.forcesSoftwareRender ? "LLVMpipe" : "Metal + Fallback",
                accent: LomiriumTheme.accentPurple
            )
            metricTile(
                icon: "thermometer.medium",
                title: "Thermal",
                value: LomiriumRuntimeController.currentThermalLevel().label,
                accent: LomiriumTheme.accentOrange
            )
        }
    }

    private func metricTile(icon: String, title: String, value: String, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: icon)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(accent)
            Text(value)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(LomiriumTheme.textPrimary)
                .lineLimit(1)
            Text(title)
                .font(.caption2)
                .foregroundStyle(LomiriumTheme.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .touchariumGlassCard(cornerRadius: 18)
    }

    private var notInstalledCard: some View {
        VStack(spacing: 14) {
            Image(systemName: "arrow.down.circle.dotted")
                .font(.system(size: 42))
                .foregroundStyle(LomiriumTheme.horizonGradient)
            Text("Install Ubuntu Touch")
                .font(.title3.weight(.semibold))
                .foregroundStyle(LomiriumTheme.textPrimary)
            Text("Download a verified ARM64 Ubuntu Touch 24.04-2.x mainline image or import a local EROFS image to run real Linux, Mir, and Lomiri offline on iOS.")
                .font(.footnote)
                .foregroundStyle(LomiriumTheme.textSecondary)
                .multilineTextAlignment(.center)
            Button {
                controller.presentSheet(.setupWizard)
            } label: {
                Label("Open Setup Wizard", systemImage: "wand.and.stars")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
            }
            .buttonStyle(.borderedProminent)
            .tint(LomiriumTheme.accentPurple)
            .accessibilityIdentifier("toucharium.home.setupWizardButton")
        }
        .padding(18)
        .touchariumGlassCard(cornerRadius: 22)
    }

    private var jitStatusCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Execution Engine & JIT", systemImage: "bolt.shield.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(LomiriumTheme.textPrimary)
                Spacer()
                Text(controller.jitStatus.shortLabel)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(
                        controller.jitStatus.isJITActiveForNextBoot
                            ? LomiriumTheme.statusGreen
                            : LomiriumTheme.accentOrange
                    )
            }
            Text(controller.jitStatus.explanation)
                .font(.caption)
                .foregroundStyle(LomiriumTheme.textSecondary)

            HStack(spacing: 10) {
                if controller.isStikDebugInstalled && !controller.jitStatus.isJITActiveForNextBoot {
                    Button("Enable JIT via StikDebug") {
                        controller.openStikDebugForJIT()
                    }
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.borderedProminent)
                    .tint(LomiriumTheme.accentOrange)
                }

                if controller.jitStatus == .debuggerAttached {
                    Button("Bless JIT Memory") {
                        Task { await controller.prepareJITIfAttached() }
                    }
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.borderedProminent)
                    .tint(LomiriumTheme.accentPurple)
                }

                Button("Check Status") {
                    controller.refreshJITStatus()
                }
                .font(.caption)
                .buttonStyle(.bordered)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .touchariumGlassCard(cornerRadius: 20)
    }

    private var storageSummaryCard: some View {
        let b = controller.storageBreakdown
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Sandbox Storage", systemImage: "internaldrive.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(LomiriumTheme.textPrimary)
                Spacer()
                Text(ByteCountFormatter.string(fromByteCount: b.totalUsedBytes, countStyle: .file))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(LomiriumTheme.accentPurple)
            }
            HStack {
                Text("RootFS: \(ByteCountFormatter.string(fromByteCount: b.rootfsBytes, countStyle: .file))")
                Spacer()
                Text("User Disk: \(ByteCountFormatter.string(fromByteCount: b.userDiskAllocatedBytes, countStyle: .file)) / \(ByteCountFormatter.string(fromByteCount: b.userDiskLogicalBytes, countStyle: .file))")
            }
            .font(.caption)
            .foregroundStyle(LomiriumTheme.textSecondary)

            Text("Free on iPhone: \(ByteCountFormatter.string(fromByteCount: b.hostAvailableBytes, countStyle: .file))")
                .font(.caption2)
                .foregroundStyle(LomiriumTheme.textTertiary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .touchariumGlassCard(cornerRadius: 20)
    }
}
