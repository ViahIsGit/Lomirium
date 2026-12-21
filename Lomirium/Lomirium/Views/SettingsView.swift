// SPDX-License-Identifier: GPL-2.0-or-later

import SwiftUI
import Network
import LomiriumCore
import UniformTypeIdentifiers

/// Complete Zyrium settings organized into all 10 required sections:
/// Performance, Display, Storage, Input, Audio, Network, JIT, Advanced,
/// Developer Tools, and About.
struct SettingsView: View {
    @Bindable var controller: LomiriumRuntimeController
    @Environment(\.dismiss) private var dismiss

    @AppStorage("LomiriumPresentationFPS") private var presentationFPS = 0
    @State private var showImportPicker = false
    @State private var showFactoryResetAlert = false
    @State private var resetPhraseInput = ""
    @State private var showReinstallConfirm = false
    @State private var diskResizeGiB: Double = Double(LomiriumMachineConfiguration.defaultDiskGiB)
    @State private var hostConnection = "Checking…"
    @State private var feedbackMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                if let feedbackMessage {
                    Section {
                        Text(feedbackMessage)
                            .font(.footnote)
                            .foregroundStyle(LomiriumTheme.accentOrange)
                    }
                }

                performanceSection
                displaySection
                storageSection
                inputSection
                audioSection
                networkSection
                jitSection
                advancedSection
                developerToolsSection
                aboutSection
            }
            .scrollContentBackground(.hidden)
            .background(LomiriumTheme.oledBlack.ignoresSafeArea())
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") {
                        controller.saveConfiguration()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear {
                diskResizeGiB = Double(controller.configuration.virtualDiskGiB)
                controller.refreshHostCapabilities()
            }
            .fileImporter(
                isPresented: $showImportPicker,
                allowedContentTypes: [.data, .item],
                allowsMultipleSelection: false
            ) { result in
                if case .success(let urls) = result, let url = urls.first {
                    Task {
                        do {
                            feedbackMessage = "Importing & verifying \(url.lastPathComponent)..."
                            try await controller.importLocalImageAsync(from: url)
                            feedbackMessage = "Imported \(url.lastPathComponent) successfully."
                        } catch {
                            feedbackMessage = error.localizedDescription
                        }
                    }
                }
            }
            .confirmationDialog(
                "Reinstall ztOS",
                isPresented: $showReinstallConfirm,
                titleVisibility: .visible
            ) {
                Button("Reinstall (Keep User Data)") {
                    do {
                        try controller.reinstallSystem(preserveUserData: true)
                    } catch {
                        feedbackMessage = error.localizedDescription
                    }
                }
                Button("Clean Reinstall (Erase User Data)", role: .destructive) {
                    do {
                        try controller.reinstallSystem(preserveUserData: false)
                    } catch {
                        feedbackMessage = error.localizedDescription
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Reinstalling replaces the ztOS rootfs image. Stop the guest first.")
            }
            .alert("Factory Reset Zyrium", isPresented: $showFactoryResetAlert) {
                TextField("Type \(LomiriumStorageManager.factoryResetConfirmationToken)", text: $resetPhraseInput)
                Button("Erase Everything", role: .destructive) {
                    do {
                        try controller.performFactoryReset(confirmationPhrase: resetPhraseInput)
                        resetPhraseInput = ""
                    } catch {
                        feedbackMessage = error.localizedDescription
                    }
                }
                Button("Cancel", role: .cancel) {
                    resetPhraseInput = ""
                }
            } message: {
                Text("This permanently removes the ztOS image, persistent user disk, logs, and settings inside the app sandbox. Type \"\(LomiriumStorageManager.factoryResetConfirmationToken)\" to confirm.")
            }
        }
        .preferredColorScheme(.dark)
    }

    // MARK: - 1. Performance
    private var performanceSection: some View {
        Section {
            Picker("Preset", selection: Binding(
                get: { controller.configuration.preset },
                set: { newPreset in
                    controller.configuration.apply(preset: newPreset, limits: controller.hostLimits)
                    controller.saveConfiguration()
                }
            )) {
                ForEach(PerformancePreset.allCases) { preset in
                    Text(preset.title).tag(preset)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Guest Memory (RAM)")
                    Spacer()
                    Text("\(controller.configuration.guestMemoryMiB) MiB")
                        .foregroundStyle(LomiriumTheme.accentPurple)
                        .monospacedDigit()
                }
                if controller.hostLimits.maximumMemoryMiB > controller.hostLimits.minimumMemoryMiB {
                    Slider(
                        value: Binding(
                            get: { Double(controller.configuration.guestMemoryMiB) },
                            set: { value in
                                controller.configuration.preset = .custom
                                controller.configuration.guestMemoryMiB = controller.hostLimits.clampMemoryMiB(UInt32(value))
                                controller.saveConfiguration()
                            }
                        ),
                        in: Double(controller.hostLimits.minimumMemoryMiB)...Double(controller.hostLimits.maximumMemoryMiB),
                        step: Double(controller.hostLimits.memoryStepMiB)
                    )
                    .tint(LomiriumTheme.accentPurple)
                    .disabled(controller.sessionState.isActive)
                }
                Text(controller.memoryEntitlementsSummary)
                    .font(.caption2)
                    .foregroundStyle(LomiriumTheme.textSecondary)
            }

            Stepper(
                value: Binding(
                    get: { Int(controller.configuration.vcpuCount) },
                    set: { value in
                        controller.configuration.preset = .custom
                        controller.configuration.vcpuCount = controller.hostLimits.clampVCPUCount(UInt32(value))
                        controller.saveConfiguration()
                    }
                ),
                in: 1...Int(controller.hostLimits.maximumVCPUCount)
            ) {
                HStack {
                    Text("Virtual CPUs")
                    Spacer()
                    Text("\(controller.configuration.vcpuCount) / \(controller.hostLimits.maximumVCPUCount)")
                        .foregroundStyle(LomiriumTheme.accentOrange)
                }
            }
            .disabled(controller.sessionState.isActive)

            LabeledContent("iOS Thermal State", value: LomiriumRuntimeController.currentThermalLevel().label)
        } header: {
            Label("Performance", systemImage: "gauge.with.needle")
        }
    }

    // MARK: - 2. Display
    private var displaySection: some View {
        Section {
            Picker("Resolution Scaling", selection: Binding(
                get: { controller.configuration.resolutionMode },
                set: {
                    controller.configuration.resolutionMode = $0
                    controller.saveConfiguration()
                }
            )) {
                ForEach(DisplayResolutionMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }

            Picker("Graphics Backend", selection: Binding(
                get: { controller.configuration.graphicsBackend },
                set: {
                    controller.configuration.graphicsBackend = $0
                    controller.saveConfiguration()
                }
            )) {
                ForEach(GraphicsBackendPreference.selectable) { backend in
                    Text(backend.title).tag(backend)
                }
            }
            .disabled(controller.sessionState.isActive)

            Toggle("Auto-Resize on Orientation Change", isOn: Binding(
                get: { controller.configuration.autoResizeDisplay },
                set: {
                    controller.configuration.autoResizeDisplay = $0
                    controller.saveConfiguration()
                }
            ))

            Toggle("Fullscreen Mode", isOn: Binding(
                get: { controller.configuration.fullscreenPreferred },
                set: {
                    controller.configuration.fullscreenPreferred = $0
                    controller.saveConfiguration()
                }
            ))

            Picker("Presentation limit", selection: $presentationFPS) {
                Text("Automatic").tag(0)
                ForEach([24, 30, 60], id: \.self) { fps in
                    Text("\(fps) FPS").tag(fps)
                }
            }

            Toggle("Show Live FPS & Memory HUD", isOn: $controller.showPerformanceHUD)
        } header: {
            Label("Display", systemImage: "display")
        } footer: {
            Text("Metal / KosmicKrisp (Virtio-GPU Virgl -> Zink) is used on physical iOS devices with automatic fallback to Mesa LLVMpipe when software rendering is required.")
        }
    }

    // MARK: - 3. Storage
    private var storageSection: some View {
        let b = controller.storageBreakdown
        let minDiskGiB = max(controller.configuration.virtualDiskGiB, LomiriumMachineConfiguration.minimumDiskGiB)
        return Section {
            LabeledContent("RootFS Image", value: ByteCountFormatter.string(fromByteCount: b.rootfsBytes, countStyle: .file))
            LabeledContent("Persistent Disk (Used / Max)", value: "\(ByteCountFormatter.string(fromByteCount: b.userDiskAllocatedBytes, countStyle: .file)) / \(ByteCountFormatter.string(fromByteCount: b.userDiskLogicalBytes, countStyle: .file))")
            LabeledContent("Backups", value: ByteCountFormatter.string(fromByteCount: b.backupsBytes, countStyle: .file))

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Grow Virtual Disk (Safe)")
                    Spacer()
                    Text("\(Int(diskResizeGiB)) GiB")
                        .foregroundStyle(LomiriumTheme.accentPurple)
                }
                if LomiriumMachineConfiguration.maximumDiskGiB > minDiskGiB {
                    Slider(
                        value: $diskResizeGiB,
                        in: Double(minDiskGiB)...Double(LomiriumMachineConfiguration.maximumDiskGiB),
                        step: 2
                    )
                    .tint(LomiriumTheme.accentPurple)
                    .disabled(controller.sessionState.isActive || controller.isStorageOperationBusy)
                } else {
                    Text("Virtual disk is already at the maximum size (\(LomiriumMachineConfiguration.maximumDiskGiB) GiB).")
                        .font(.caption2)
                        .foregroundStyle(LomiriumTheme.textSecondary)
                }

                if UInt32(diskResizeGiB) > controller.configuration.virtualDiskGiB {
                    Button("Apply Resize to \(Int(diskResizeGiB)) GiB") {
                        do {
                            try controller.growVirtualDisk(toGiB: UInt32(diskResizeGiB))
                            feedbackMessage = "Virtual disk grown to \(Int(diskResizeGiB)) GiB. ext4 expands automatically on next boot."
                        } catch {
                            feedbackMessage = error.localizedDescription
                        }
                    }
                    .disabled(controller.sessionState.isActive || controller.isStorageOperationBusy)
                }
            }

            Button {
                Task {
                    do {
                        feedbackMessage = "Creating SHA-256 verified backup of userdata.ext4..."
                        try await controller.createBackupAsync()
                        feedbackMessage = "Created SHA-256 verified backup of userdata.ext4."
                    } catch {
                        feedbackMessage = error.localizedDescription
                    }
                }
            } label: {
                if controller.isStorageOperationBusy {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("Working on Storage...")
                    }
                } else {
                    Text("Create Verified Backup")
                }
            }
            .disabled(controller.sessionState.isActive || controller.isStorageOperationBusy)

            if !controller.backups.isEmpty {
                ForEach(controller.backups) { backup in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(backup.createdAt.formatted(date: .abbreviated, time: .shortened))
                                .font(.subheadline)
                            Text("UT \(backup.systemVersion) • \(ByteCountFormatter.string(fromByteCount: backup.backupFileBytes, countStyle: .file))")
                                .font(.caption2)
                                .foregroundStyle(LomiriumTheme.textSecondary)
                        }
                        Spacer()
                        Button("Restore") {
                            Task {
                                do {
                                    feedbackMessage = "Verifying and restoring backup..."
                                    try await controller.restoreBackupAsync(backup)
                                    feedbackMessage = "Backup verified and restored."
                                } catch {
                                    feedbackMessage = error.localizedDescription
                                }
                            }
                        }
                        .buttonStyle(.bordered)
                        .disabled(controller.sessionState.isActive || controller.isStorageOperationBusy)
                    }
                }
            }

            Button("Import Compatible Image (.erofs / .ext4)") {
                showImportPicker = true
            }
            .disabled(controller.sessionState.isActive || controller.isStorageOperationBusy)

            Button("Reinstall ztOS") {
                showReinstallConfirm = true
            }
            .disabled(controller.sessionState.isActive || controller.isStorageOperationBusy)

            Button("Factory Reset...", role: .destructive) {
                showFactoryResetAlert = true
            }
            .disabled(controller.sessionState.isActive || controller.isStorageOperationBusy)
        } header: {
            Label("Storage", systemImage: "internaldrive")
        }
    }

    // MARK: - 4. Input
    private var inputSection: some View {
        Section {
            LabeledContent("Touchscreen", value: "10-point Multitouch (Virtio-Input)")
            Toggle("Bluetooth Keyboard, Mouse & Trackpad", isOn: Binding(
                get: { controller.configuration.hardwareKeyboardAndPointerEnabled },
                set: {
                    controller.configuration.hardwareKeyboardAndPointerEnabled = $0
                    controller.saveConfiguration()
                }
            ))
            Toggle("Shared Clipboard (vsock Bridge)", isOn: Binding(
                get: { controller.configuration.sharedClipboardEnabled },
                set: {
                    controller.configuration.sharedClipboardEnabled = $0
                    controller.saveConfiguration()
                }
            ))
            Toggle("Haptic Feedback", isOn: Binding(
                get: { controller.configuration.hapticsEnabled },
                set: {
                    controller.configuration.hapticsEnabled = $0
                    controller.saveConfiguration()
                }
            ))
        } header: {
            Label("Input", systemImage: "hand.tap")
        }
    }

    // MARK: - 5. Audio
    private var audioSection: some View {
        Section {
            Toggle("Virtio Audio Output", isOn: Binding(
                get: { controller.configuration.audioEnabled },
                set: {
                    controller.configuration.audioEnabled = $0
                    controller.saveConfiguration()
                }
            ))

            Toggle("Microphone Input (On Permission)", isOn: Binding(
                get: { controller.configuration.microphoneEnabled },
                set: { newValue in
                    Task { await controller.toggleMicrophone(newValue) }
                }
            ))

            LabeledContent("iOS Microphone Permission", value: controller.microphoneAccessGranted ? "Granted" : "Not Granted")
        } header: {
            Label("Audio", systemImage: "speaker.wave.2")
        }
    }

    // MARK: - 6. Network
    private var networkSection: some View {
        Section {
            LabeledContent("iPhone connection", value: hostConnection)
                .task {
                    let updates = AsyncStream<String> { stream in
                        let monitor = NWPathMonitor()
                        monitor.pathUpdateHandler = { path in
                            if path.status != .satisfied {
                                stream.yield("No active connection")
                            } else if path.usesInterfaceType(.wifi) {
                                stream.yield("Wi-Fi")
                            } else if path.usesInterfaceType(.cellular) {
                                stream.yield("Mobile data")
                            } else if path.usesInterfaceType(.wiredEthernet) {
                                stream.yield("Ethernet")
                            } else {
                                stream.yield("Other network")
                            }
                        }
                        stream.onTermination = { _ in monitor.cancel() }
                        monitor.start(queue: DispatchQueue(label: "zyrium.host-connection"))
                    }
                    for await connection in updates { hostConnection = connection }
                }
            LabeledContent("ztOS adapter", value: "Virtual Ethernet · DHCP")
            LabeledContent("Offline Boot", value: "Supported after install")
            LabeledContent("Host-Guest Bridge", value: "AF_VSOCK port \(LomiriumIdentity.guestAgentVsockPort)")
        } header: {
            Label("Network", systemImage: "network")
        } footer: {
            Text("Choose Wi-Fi in iPhone Settings. ztOS follows the active iOS connection and may use mobile data. In ztOS, open Settings → Ethernet to inspect or renew the link.")
        }
    }

    // MARK: - 7. JIT
    private var jitSection: some View {
        Section {
            LabeledContent("Next Boot", value: controller.jitStatus.shortLabel)
            Toggle("Use JIT When Available", isOn: Binding(
                get: { controller.configuration.preferJITWhenAvailable },
                set: {
                    controller.configuration.preferJITWhenAvailable = $0
                    controller.saveConfiguration()
                }
            ))
            .disabled(controller.sessionState.isActive || controller.isPreparingJIT)

            if !controller.sessionState.isActive {
                if controller.isPreparingJIT {
                    ProgressView("Preparing JIT memory…")
                } else if controller.isWaitingForJITProvider {
                    ProgressView("Waiting for a compatible JIT provider…")
                    Button("Cancel", role: .cancel) { controller.cancelJITProviderWait() }
                } else if !controller.jitStatus.isJITActiveForNextBoot,
                          controller.jitStatus != .unsupported {
                    Button("Connect External JIT Provider") {
                        controller.waitForJITProvider()
                    }
                    if controller.isStikDebugInstalled {
                        Button("Open StikDebug") { controller.openStikDebugForJIT() }
                    }
                    LabeledContent("Process ID", value: String(ProcessInfo.processInfo.processIdentifier))
                }
            }
        } header: {
            Label("JIT & Execution Engine", systemImage: "bolt.shield")
        } footer: {
            Text(controller.jitStatus.explanation)
            Text("External providers must handle Kernarium’s JIT memory requests. Attach your provider to this process and return to Zyrium.")
        }
    }

    // MARK: - 8. Advanced
    private var advancedSection: some View {
        Section {
            Toggle("Persistent Overlay Storage (ext4-persist)", isOn: Binding(
                get: { controller.configuration.persistentStorageEnabled },
                set: {
                    controller.configuration.persistentStorageEnabled = $0
                    controller.saveConfiguration()
                }
            ))
            .disabled(controller.sessionState.isActive)

            if let record = controller.sessionRecordSummary {
                LabeledContent("Last Session Record", value: record)
            }
        } header: {
            Label("Advanced", systemImage: "slider.horizontal.3")
        }
    }

    // MARK: - 9. Developer Tools
    private var developerToolsSection: some View {
        Section {
            Button("Open Developer Tools & Console") {
                controller.presentSheet(.developerTools)
            }
            Button("Boot into Recovery Mode (rescue.target)") {
                controller.dismissActiveSheetAndStart(recoveryMode: true)
            }
            .disabled(controller.sessionState.isActive || controller.installedSystem == nil)
        } header: {
            Label("Developer Tools", systemImage: "terminal")
        }
    }

    // MARK: - 10. About
    private var aboutSection: some View {
        Section {
            LabeledContent("Application", value: "\(LomiriumIdentity.appName) \(LomiriumIdentity.version)")
            LabeledContent("Codename", value: LomiriumIdentity.codename)
            LabeledContent("Developer", value: LomiriumIdentity.developer)
            LabeledContent("Bundle ID", value: LomiriumIdentity.bundleIdentifier)
            LabeledContent("License", value: LomiriumIdentity.licenseIdentifier)
            LabeledContent("Upstream Kernarium", value: String(LomiriumIdentity.upstreamKernariumCommit.prefix(12)))
            Link("ztOS · Zerone Laboratories", destination: URL(string: LomiriumIdentity.ztOSRepository)!)
            LabeledContent("ztOS version", value: LomiriumIdentity.ztOSVersion)
        } header: {
            Label("About Zyrium", systemImage: "info.circle")
        } footer: {
            Text("Built on Kernarium & Andarium (GPL-2.0-or-later) and ztOS by Zerone Laboratories (Arch Linux ARM, ztMETRO). Preserves upstream licenses and copyrights.")
        }
    }
}
