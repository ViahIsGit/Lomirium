// SPDX-License-Identifier: GPL-2.0-or-later

import SwiftUI
import LomiriumCore

/// Developer Tools screen providing live kernel console & boot logs, interactive
/// Linux serial terminal (`ttyS0`), graphics & DRM diagnostics, system telemetry,
/// log bundle export, and Recovery Mode (`rescue.target`) boot.
struct DeveloperToolsView: View {
    @Bindable var controller: LomiriumRuntimeController
    @Environment(\.dismiss) private var dismiss

    @State private var selectedTab: DevTab = .console
    @State private var terminalInput = ""
    @State private var exportFileURL: URL?

    enum DevTab: String, CaseIterable, Identifiable {
        case console = "Console & Terminal"
        case graphics = "Graphics & System"
        case recovery = "Recovery"
        var id: String { rawValue }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                Picker("Developer Tool", selection: $selectedTab) {
                    ForEach(DevTab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)

                switch selectedTab {
                case .console:
                    consoleAndTerminalView
                case .graphics:
                    graphicsDiagnosticsView
                case .recovery:
                    recoveryView
                }
            }
            .background(LomiriumTheme.oledBlack.ignoresSafeArea())
            .navigationTitle("Developer Tools")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if let url = exportFileURL {
                        ShareLink(item: url) {
                            Label("Export Logs", systemImage: "square.and.arrow.up")
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .onAppear {
                exportFileURL = controller.exportDiagnosticsReportURL()
            }
        }
        .preferredColorScheme(.dark)
    }

    private var consoleAndTerminalView: some View {
        VStack(spacing: 10) {
            ScrollViewReader { proxy in
                ScrollView {
                    Text(controller.consoleBuffer.fullText.isEmpty
                         ? "No kernel or serial output yet. Boot Ubuntu Touch to stream live ttyS0 console logs."
                         : controller.consoleBuffer.fullText)
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(LomiriumTheme.textPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .textSelection(.enabled)
                        .id("consoleBottom")
                }
                .background(LomiriumTheme.surfacePrimary, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(LomiriumTheme.borderSubtle, lineWidth: 0.75)
                )
                .onChange(of: controller.consoleBuffer.lines.count) { _, _ in
                    proxy.scrollTo("consoleBottom", anchor: .bottom)
                }
            }

            HStack(spacing: 8) {
                TextField("Send command to Linux serial ttyS0...", text: $terminalInput)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.system(.footnote, design: .monospaced))
                    .padding(10)
                    .background(LomiriumTheme.surfaceSecondary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .onSubmit(sendInput)

                Button("Send") {
                    sendInput()
                }
                .buttonStyle(.borderedProminent)
                .tint(LomiriumTheme.accentPurple)
                .disabled(!controller.sessionState.isActive || terminalInput.isEmpty)
            }

            HStack {
                Button("Clear Console") {
                    controller.consoleBuffer.clear()
                }
                .font(.caption)
                .buttonStyle(.bordered)
                Spacer()
                Button("Refresh Export") {
                    Task {
                        if controller.sessionState.isActive { await controller.collectBootLogs() }
                        exportFileURL = controller.exportDiagnosticsReportURL()
                    }
                }
                .font(.caption)
                .buttonStyle(.bordered)
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
    }

    private var graphicsDiagnosticsView: some View {
        List {
            Section("Host Graphics & Runtime") {
                LabeledContent("Selected Backend", value: controller.configuration.graphicsBackend.title)
                LabeledContent("Presented FPS", value: String(format: "%.1f FPS", controller.telemetry.presentedFPS))
                LabeledContent("GPU Memory Used", value: ByteCountFormatter.string(fromByteCount: Int64(controller.telemetry.gpuUsageBytes), countStyle: .memory))
                LabeledContent("GPU Memory Budget", value: ByteCountFormatter.string(fromByteCount: Int64(controller.telemetry.gpuBudgetBytes), countStyle: .memory))
                LabeledContent("GPU Allocation Refusals", value: "\(controller.telemetry.gpuMemoryRefusals)")
                LabeledContent("Thermal State", value: LomiriumRuntimeController.currentThermalLevel().label)
            }

            Section("Guest Diagnostics (toucharium-agent)") {
                Button("Query Live Guest Diagnostics") {
                    Task { await controller.refreshGuestDiagnostics() }
                }
                .disabled(!controller.sessionState.isActive)

                if let diag = controller.guestDiagnostics {
                    LabeledContent("Virtual network", value: diag.ipv4?.joined(separator: ", ") ?? "Unknown")
                    LabeledContent("Kernel", value: "\(diag.kernel) (\(diag.arch))")
                    LabeledContent("Guest GBM Renderer", value: diag.renderer)
                    LabeledContent("DRM Nodes", value: diag.driNodes.isEmpty ? "None" : diag.driNodes.joined(separator: ", "))
                    LabeledContent("Input Devices", value: "\(diag.inputDevices.count) evdev nodes")
                    ForEach(diag.services.keys.sorted(), id: \.self) { service in
                        LabeledContent(service, value: diag.services[service] ?? "unknown")
                    }
                } else {
                    Text("Start Ubuntu Touch and tap Query Live Guest Diagnostics to inspect Mir, LightDM, D-Bus, NetworkManager, Mesa renderer, and DRM nodes via AF_VSOCK.")
                        .font(.caption)
                        .foregroundStyle(LomiriumTheme.textSecondary)
                }
            }

            Section("System Information") {
                LabeledContent("Lomirium", value: "\(LomiriumIdentity.version) (\(LomiriumIdentity.codename))")
                LabeledContent("iOS Version", value: UIDevice.current.systemVersion)
                LabeledContent("Memory Bounds", value: controller.memoryEntitlementsSummary)
                LabeledContent("JIT Engine", value: controller.jitStatus.shortLabel)
                LabeledContent("Upstream Kernarium", value: String(LomiriumIdentity.upstreamKernariumCommit.prefix(12)))
            }
        }
        .scrollContentBackground(.hidden)
    }

    private var recoveryView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if controller.sessionState.isActive {
                    ForEach(["display", "session", "software", "automatic"], id: \.self) { action in
                        Button(["display": "Restart LightDM", "session": "Restart Lomiri",
                                "software": "Use Mesa software rendering",
                                "automatic": "Restore automatic graphics"][action] ?? action) {
                            Task {
                                do { _ = try await controller.guestBridge.send(.recover(action)) }
                                catch { controller.bannerMessage = error.localizedDescription }
                            }
                        }
                    }
                    Text("Changing graphics restarts the display and ends open apps. Settings last until reboot.")
                }
                Label("Recovery Mode Boot", systemImage: "wrench.and.screwdriver.fill")
                    .font(.headline)
                    .foregroundStyle(LomiriumTheme.accentOrange)
                Text("Boots the ARM64 Ubuntu Touch guest into systemd rescue.target with serial shell access on ttyS0 while keeping your persistent ext4 overlay mounted for inspection or repair.")
                    .font(.footnote)
                    .foregroundStyle(LomiriumTheme.textSecondary)

                Button {
                    controller.dismissActiveSheetAndStart(recoveryMode: true)
                } label: {
                    Label("Boot into Recovery Mode", systemImage: "bolt.trianglebadge.exclamationmark")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.borderedProminent)
                .tint(LomiriumTheme.accentOrange)
                .disabled(controller.sessionState.isActive || controller.installedSystem == nil)

                if let record = controller.sessionRecordSummary {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Last Session Termination Record")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(LomiriumTheme.textPrimary)
                        Text(record)
                            .font(.system(.caption2, design: .monospaced))
                            .foregroundStyle(LomiriumTheme.textSecondary)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(LomiriumTheme.surfaceSecondary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
            .padding(16)
            .touchariumGlassCard(cornerRadius: 20)
            .padding(.horizontal, 16)
        }
    }

    private func sendInput() {
        guard !terminalInput.isEmpty else { return }
        controller.sendSerialCommand(terminalInput)
        terminalInput = ""
    }
}
