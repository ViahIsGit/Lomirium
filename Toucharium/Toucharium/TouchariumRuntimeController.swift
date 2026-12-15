// SPDX-License-Identifier: GPL-2.0-or-later

import AVFAudio
import CoreImage
import CoreVideo
import Foundation
import GuestHostCore
import MetalKit
import Observation
import SwiftUI
import TouchariumCore
import UIKit

/// Lifecycle state of the live Ubuntu Touch guest session.
enum GuestSessionState: Equatable {
    case stopped
    case booting
    case running
    case stopping
    case failed(String)

    var isActive: Bool {
        switch self {
        case .booting, .running, .stopping: return true
        case .stopped, .failed: return false
        }
    }

    var badgeText: String {
        switch self {
        case .stopped: return "Stopped"
        case .booting: return "Booting Linux..."
        case .running: return "Running"
        case .stopping: return "Shutting Down..."
        case .failed: return "Error"
        }
    }
}

/// Captures a throttled PNG thumbnail from `kernarium_runtime_set_frame_sink`
/// so HomeView displays a genuine preview of the last Ubuntu Touch session.
private final class SessionPreviewSinkBox: @unchecked Sendable {
    let previewURL: URL
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])
    private let lock = NSLock()
    private var lastCaptureTime: TimeInterval = 0
    var onPreviewUpdated: (@Sendable () -> Void)?

    init(previewURL: URL) {
        self.previewURL = previewURL
    }

    func handlePixelBuffer(_ rawBuffer: UnsafeMutableRawPointer?) {
        guard let rawBuffer else { return }
        let now = Date().timeIntervalSinceReferenceDate
        lock.lock()
        let shouldCapture = (now - lastCaptureTime) >= 4.0
        if shouldCapture { lastCaptureTime = now }
        lock.unlock()
        guard shouldCapture else { return }

        let pixelBuffer = Unmanaged<CVPixelBuffer>.fromOpaque(rawBuffer).takeUnretainedValue()
        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        guard let cgImage = ciContext.createCGImage(ciImage, from: ciImage.extent) else { return }
        let uiImage = UIImage(cgImage: cgImage)
        guard let png = uiImage.pngData() else { return }
        try? png.write(to: previewURL, options: .atomic)
        onPreviewUpdated?()
    }
}

private func touchariumFrameSinkCallback(
    _ context: UnsafeMutableRawPointer?,
    _ pixelBuffer: UnsafeMutableRawPointer?
) {
    guard let context else { return }
    let box = Unmanaged<SessionPreviewSinkBox>.fromOpaque(context).takeUnretainedValue()
    box.handlePixelBuffer(pixelBuffer)
}

/// Main runtime orchestrator bridging SwiftUI views to Kernarium's Linux runtime
/// (`KernariumRuntimeLoader`), `GuestHardwareInput`, `TouchariumGuestBridge`,
/// `TouchariumStorageManager`, and `RootFSDownloadManager`.
@Observable
@MainActor
final class TouchariumRuntimeController {
    let storage: TouchariumStorageManager
    let downloadManager: RootFSDownloadManager
    let guestBridge = TouchariumGuestBridge()
    let hardwareInput = GuestHardwareInput()

    var configuration: TouchariumMachineConfiguration
    var hostLimits: HostMachineLimits
    var installedSystem: InstalledSystemMetadata?
    var storageBreakdown: StorageBreakdown
    var backups: [BackupDescriptor] = []

    var sessionState: GuestSessionState = .stopped
    var jitStatus: TouchariumJITStatus = .interpreterOnly
    var isStikDebugInstalled = false
    var isRuntimeLoaded = false
    var lastExitStatus: Int32?
    var sessionRecordSummary: String?
    var lastPreviewImage: UIImage?
    var telemetry: TelemetrySnapshot = .idle
    var guestDiagnostics: GuestDiagnosticsSnapshot?
    var consoleBuffer = ConsoleLogBuffer(maxLines: 4000)
    var microphoneAccessGranted = false
    var memoryEntitlementsSummary = "Checking host memory limits..."
    var bannerMessage: String?

    var showGuestSession = false
    var showSetupWizard = false
    var showSettings = false
    var showDeveloperTools = false
    var showGuestFiles = false
    var showPerformanceHUD = false
    var virtualKeyboardVisible = false

    private var currentMetalView: GuestMetalView?
    private var currentDisplayGeometry: GuestDisplayGeometry?
    private var telemetryCalculator = TelemetryCalculator()
    private var telemetryTask: Task<Void, Never>?
    private var previewSinkBox: SessionPreviewSinkBox?
    private var retainedPreviewSinkPointer: UnsafeMutableRawPointer?
    private var isQuiesced = false
    private var restartPending = false
    private var thermalObserver: NSObjectProtocol?
    private let hapticImpact = UIImpactFeedbackGenerator(style: .light)

    private final class HardwareSinkAdapter: GuestHardwareSink {
        weak var controller: TouchariumRuntimeController?

        func hardwareKey(usage: UInt32, pressed: Bool) {
            _ = kernarium_runtime_loader_send_keyboard_usage(usage, pressed)
        }

        func hardwarePointer(_ report: PointerReport) {
            _ = kernarium_runtime_loader_send_pointer(report.x, report.y, report.buttons, report.inRange)
        }

        func hardwareMouse(dx: Int32, dy: Int32, buttons: UInt32, wheel: Int32, horizontalWheel: Int32) {
            _ = kernarium_runtime_loader_send_mouse(dx, dy, buttons, wheel, horizontalWheel)
        }

        func hardwareKeyboardUsed() {
            _ = kernarium_runtime_loader_set_input_connected(Int32(KERNARIUM_RUNTIME_INPUT_KEYBOARD), true)
        }

        func hardwarePointerUsed() {
            _ = kernarium_runtime_loader_set_input_connected(Int32(KERNARIUM_RUNTIME_INPUT_MOUSE), true)
        }
    }

    private let hardwareSink = HardwareSinkAdapter()

    init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let baseDir = appSupport.appendingPathComponent("Toucharium", isDirectory: true)
        let storageManager = TouchariumStorageManager(baseDirectory: baseDir)
        try? storageManager.ensureDirectories()
        self.storage = storageManager
        self.downloadManager = RootFSDownloadManager(storage: storageManager)

        let limits = Self.queryHostLimits()
        self.hostLimits = limits
        self.configuration = storageManager.loadConfiguration().clamped(to: limits)
        self.installedSystem = storageManager.loadInstalledMetadata()
        self.storageBreakdown = storageManager.storageBreakdown()
        self.backups = storageManager.listBackups()
        self.lastPreviewImage = Self.loadPreviewImage(from: storageManager.sessionPreviewURL)
        self.sessionRecordSummary = Self.readSessionRecord(from: storageManager.sessionRecordURL)

        self.hardwareSink.controller = self
        self.hardwareInput.sink = hardwareSink

        configureRuntimeHandlers()
        refreshHostCapabilities()
        observeThermalState()

        if installedSystem == nil {
            showSetupWizard = true
        }
    }

    deinit {
        if let thermalObserver {
            NotificationCenter.default.removeObserver(thermalObserver)
        }
    }

    // MARK: - Host & Runtime Discovery

    private static func queryHostLimits() -> HostMachineLimits {
        let range = kernarium_runtime_loader_guest_memory_range()
        let launchSet = kernarium_runtime_loader_launch_memory_set()
        let maxSet = kernarium_runtime_loader_maximum_memory_set()
        let physicalCPUs = UInt32(max(1, ProcessInfo.processInfo.processorCount))
        let maxVCPUs = kernarium_runtime_loader_application_vcpu_limit(physicalCPUs)
        let defaultVCPUs = min(maxVCPUs, max(2, physicalCPUs >= 6 ? 4 : physicalCPUs))
        let defaultMem = kernarium_runtime_loader_default_guest_memory_mib(defaultVCPUs, launchSet)
        let conservativeMem = kernarium_runtime_loader_conservative_guest_memory_mib(defaultVCPUs, launchSet)
        let maxMem = kernarium_runtime_loader_maximum_guest_memory_mib(defaultVCPUs, maxSet)
        return HostMachineLimits(
            minimumMemoryMiB: max(512, range.minimum_mib),
            memoryStepMiB: max(64, range.step_mib),
            defaultMemoryMiB: defaultMem,
            conservativeMemoryMiB: conservativeMem,
            maximumMemoryMiB: maxMem,
            maximumVCPUCount: maxVCPUs,
            defaultVCPUCount: defaultVCPUs
        )
    }

    private func configureRuntimeHandlers() {
        kernarium_runtime_loader_set_console_output_handler { [weak self] data in
            Task { @MainActor [weak self] in
                self?.consoleBuffer.append(data)
            }
        }
        kernarium_runtime_loader_set_restart_handler { [weak self] event, count in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if event == UInt32(KERNARIUM_RUNTIME_RESTART_BEGAN) {
                    self.sessionState = .booting
                    self.consoleBuffer.append("\n[Toucharium] Guest restart #\(count) initiated...\n")
                } else if event == UInt32(KERNARIUM_RUNTIME_RESTART_BOOTED) {
                    self.sessionState = .running
                    self.consoleBuffer.append("\n[Toucharium] Guest restart #\(count) booted.\n")
                }
            }
        }
        kernarium_runtime_loader_set_memory_pressure_handler { [weak self] level, _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if level >= Int32(KERNARIUM_RUNTIME_MEMORY_PRESSURE_WARNING) {
                    self.consoleBuffer.append("[Toucharium] iOS memory pressure event (level=\(level))\n")
                }
            }
        }
        kernarium_runtime_loader_set_input_status_handler { [weak self] status, on in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if status == Int32(KERNARIUM_RUNTIME_INPUT_STATUS_POINTER_REGISTERED) {
                    self.hardwareInput.routesPointer = on
                } else if status == Int32(KERNARIUM_RUNTIME_INPUT_STATUS_POINTER_CAPTURE) {
                    self.hardwareInput.pointerCaptured = on
                } else if status == Int32(KERNARIUM_RUNTIME_INPUT_STATUS_CAPS_LOCK) {
                    self.hardwareInput.setGuestCapsLock(on)
                }
            }
        }
    }

    func ensureRuntimeSelected() -> Bool {
        if isRuntimeLoaded { return true }
        let rc = kernarium_runtime_loader_select(UInt32(KERNARIUM_RUNTIME_GUEST_LINUX))
        isRuntimeLoaded = (rc == 0)
        if !isRuntimeLoaded {
            consoleBuffer.append("[Toucharium] Failed to select Kernarium Linux runtime (rc=\(rc)).\n")
        }
        return isRuntimeLoaded
    }

    func refreshHostCapabilities() {
        hostLimits = Self.queryHostLimits()
        configuration = configuration.clamped(to: hostLimits)
        isStikDebugInstalled = UIApplication.shared.canOpenURL(StikDebugURLBuilder.probeURL)

        let entitlements = kernarium_runtime_loader_memory_entitlements()
        let physGB = Double(entitlements.physical_memory_bytes) / Double(1024 * 1024 * 1024)
        let limitGB = Double(entitlements.memory_limit_bytes) / Double(1024 * 1024 * 1024)
        if entitlements.memory_limit_bytes > 0 {
            memoryEntitlementsSummary = String(
                format: "%.1f GiB host RAM • %.1f GiB app memory limit",
                physGB,
                limitGB
            )
        } else {
            memoryEntitlementsSummary = String(format: "%.1f GiB host RAM", physGB)
        }

        microphoneAccessGranted = AVAudioApplication.shared.recordPermission == .granted
        refreshJITStatus()
        refreshStorageState()
    }

    func refreshJITStatus() {
        let loaded = ensureRuntimeSelected()
        #if targetEnvironment(simulator)
        jitStatus = .unsupported
        return
        #else
        guard loaded else {
            jitStatus = .unsupported
            return
        }
        if !configuration.preferJITWhenAvailable {
            jitStatus = .disabled
            return
        }
        let matches = kernarium_runtime_loader_jit_matches_prepared(
            configuration.guestMemoryMiB,
            configuration.vcpuCount
        )
        if matches != 0 {
            jitStatus = .ready(memoryMiB: configuration.guestMemoryMiB, vcpuCount: configuration.vcpuCount)
            return
        }
        if kernarium_runtime_loader_debugger_attached() != 0 {
            jitStatus = .debuggerAttached
        } else {
            jitStatus = .interpreterOnly
        }
        #endif
    }

    /// Invokes `kernarium_runtime_loader_prepare_jit` off the main thread when a debugger is attached.
    func prepareJITIfAttached() async {
        guard ensureRuntimeSelected() else {
            jitStatus = .unsupported
            return
        }
        let enable: Int32 = configuration.preferJITWhenAvailable ? 1 : 0
        let mem = configuration.guestMemoryMiB
        let cpus = configuration.vcpuCount
        let code = await Task.detached(priority: .userInitiated) {
            kernarium_runtime_loader_prepare_jit(enable, mem, cpus)
        }.value
        jitStatus = TouchariumJITStatus.fromRuntimeResult(code, memoryMiB: mem, vcpuCount: cpus)
    }

    func openStikDebugForJIT() {
        let bundleID = Bundle.main.bundleIdentifier ?? TouchariumIdentity.bundleIdentifier
        let pid = ProcessInfo.processInfo.processIdentifier
        guard let url = StikDebugURLBuilder.enableJITURL(bundleIdentifier: bundleID, processIdentifier: pid) else {
            return
        }
        triggerHaptic()
        UIApplication.shared.open(url)
    }

    // MARK: - Guest Lifecycle (Start / Stop / Restart / Background Quiesce)

    func attachMetalView(_ view: GuestMetalView, geometry: GuestDisplayGeometry) {
        currentMetalView = view
        currentDisplayGeometry = geometry
        if sessionState == .booting && !isVMThreadRunning {
            launchGuestThread(on: view, geometry: geometry)
        }
    }

    private var isVMThreadRunning = false

    func startUbuntuTouch(recoveryMode: Bool = false) {
        guard !sessionState.isActive else {
            showGuestSession = true
            return
        }
        guard installedSystem != nil, let rootfsURL = storage.activeRootFSURL() else {
            showSetupWizard = true
            return
        }
        guard TouchariumStorageManager.isUsableUBDPath(rootfsURL.path) else {
            sessionState = .failed("RootFS path contains characters unsupported by UBD: \(rootfsURL.path)")
            return
        }

        do {
            _ = try storage.ensureUserDataDisk(sizeGiB: configuration.virtualDiskGiB)
        } catch {
            sessionState = .failed("Failed to prepare virtual disk: \(error.localizedDescription)")
            return
        }

        configuration.nextBootRecoveryMode = recoveryMode
        saveConfiguration()
        triggerHaptic()

        sessionState = .booting
        showGuestSession = true
        consoleBuffer.append(
            "\n=== Toucharium \(TouchariumIdentity.version) (\(TouchariumIdentity.codename)) — Booting \(installedSystem?.displayName ?? "Ubuntu Touch") ===\n"
        )

        if let view = currentMetalView, let geom = currentDisplayGeometry {
            launchGuestThread(on: view, geometry: geom)
        }
    }

    private func launchGuestThread(on metalView: GuestMetalView, geometry: GuestDisplayGeometry) {
        guard !isVMThreadRunning else { return }
        guard ensureRuntimeSelected() else {
            sessionState = .failed("Kernarium Linux runtime framework (KRuntime_6_18_4K) is not embedded in this build.")
            return
        }
        guard let rootfsURL = storage.activeRootFSURL() else {
            sessionState = .failed("Installed Ubuntu Touch rootfs image not found.")
            return
        }

        let overlayURL = storage.userDataDiskURL
        let sessionRecordURL = storage.sessionRecordURL
        let launchMemSet = kernarium_runtime_loader_launch_memory_set()
        let configSnapshot = configuration.clamped(to: hostLimits)
        let engineValue = jitStatus.runtimeEngineValue(preferJIT: configSnapshot.preferJITWhenAvailable)
        let linuxFlags = configSnapshot.linuxBootFlags.rawValue

        // Reset one-shot recovery mode flag after capturing it for this boot
        if configuration.nextBootRecoveryMode {
            configuration.nextBootRecoveryMode = false
            saveConfiguration()
        }

        // Configure microphone state (never prompts implicitly)
        _ = kernarium_runtime_loader_set_microphone(
            (configSnapshot.microphoneEnabled && microphoneAccessGranted) ? 1 : 0
        )

        // Attach frame mirror sink for real last-session preview PNG
        installPreviewFrameSink()

        isVMThreadRunning = true
        hardwareInput.isActive = configSnapshot.hardwareKeyboardAndPointerEnabled
        if configSnapshot.hardwareKeyboardAndPointerEnabled {
            _ = kernarium_runtime_loader_set_input_connected(Int32(KERNARIUM_RUNTIME_INPUT_KEYBOARD), true)
            _ = kernarium_runtime_loader_set_input_connected(Int32(KERNARIUM_RUNTIME_INPUT_MOUSE), true)
        }

        if var meta = installedSystem {
            meta.lastBootedAt = Date()
            meta.bootCount += 1
            installedSystem = meta
            try? storage.saveInstalledMetadata(meta)
        }

        let width = max(360, UInt32(geometry.pixelSize.width))
        let height = max(640, UInt32(geometry.pixelSize.height))
        let dpi = max(160, geometry.dotsPerInch)

        startTelemetryPolling()

        DispatchQueue.global(qos: .userInteractive).async { [weak self] in
            let exitCode: Int32 = rootfsURL.path.withCString { rootfsC in
                overlayURL.path.withCString { overlayC in
                    sessionRecordURL.path.withCString { recordC in
                        var boot = kernarium_runtime_boot()
                        boot.struct_size = UInt32(MemoryLayout<kernarium_runtime_boot>.size)
                        boot.width = width
                        boot.height = height
                        boot.dots_per_inch = dpi
                        boot.guest_memory_mib = configSnapshot.guestMemoryMiB
                        boot.guest_processor_count = configSnapshot.vcpuCount
                        boot.auto_resize_guest = configSnapshot.autoResizeDisplay ? 1 : 0
                        boot.rootfs_path = rootfsC
                        boot.overlay_path = overlayC
                        boot.gpu_budget_application_mib = launchMemSet.application_mib
                        boot.gpu_budget_engine_mib = launchMemSet.engine_mib
                        boot.gpu_budget_headroom_mib = launchMemSet.headroom_mib
                        boot.session_record_path = recordC
                        boot.use_jit = engineValue
                        boot.linux_boot_flags = linuxFlags
                        return kernarium_runtime_loader_run(metalView, &boot)
                    }
                }
            }

            Task { @MainActor [weak self] in
                guard let self else { return }
                self.handleGuestExit(status: exitCode)
            }
        }

        // Transition booting -> running once runtime starts streaming frames / console
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2))
            if self?.sessionState == .booting && self?.isVMThreadRunning == true {
                self?.sessionState = .running
            }
        }
    }

    private func handleGuestExit(status: Int32) {
        isVMThreadRunning = false
        hardwareInput.isActive = false
        stopTelemetryPolling()
        removePreviewFrameSink()

        lastExitStatus = status
        sessionRecordSummary = Self.readSessionRecord(from: storage.sessionRecordURL)
        lastPreviewImage = Self.loadPreviewImage(from: storage.sessionPreviewURL)
        refreshStorageState()

        if restartPending {
            restartPending = false
            sessionState = .stopped
            startUbuntuTouch(recoveryMode: false)
            return
        }

        if status == 0 {
            sessionState = .stopped
            showGuestSession = false
        } else if status == Int32(KERNARIUM_RUNTIME_RESULT_MEMORY_REFUSED) {
            sessionState = .failed("iOS refused the requested \(configuration.guestMemoryMiB) MiB RAM allocation. Lower guest RAM in Performance settings and try again.")
        } else if status == Int32(KERNARIUM_RUNTIME_RESULT_RESTART_LOOP) {
            sessionState = .failed("Guest restarted repeatedly in a crash loop. Boot into Recovery Mode from Developer Tools to inspect logs.")
        } else {
            sessionState = .failed("Guest exited with status \(status). Check Kernel Console in Developer Tools for details.")
        }
    }

    func stopUbuntuTouch() {
        guard sessionState.isActive else { return }
        triggerHaptic()
        sessionState = .stopping
        consoleBuffer.append("\n[Toucharium] Syncing guest storage and shutting down cleanly...\n")
        Task.detached(priority: .userInitiated) { [guestBridge] in
            // First try graceful systemd poweroff via toucharium-agent
            try? await guestBridge.requestPoweroff()
            var settle = kernarium_runtime_settle()
            settle.struct_size = UInt32(MemoryLayout<kernarium_runtime_settle>.size)
            _ = kernarium_runtime_loader_sync(&settle)
            kernarium_runtime_loader_request_stop()
        }
    }

    func restartUbuntuTouch() {
        guard sessionState.isActive else {
            startUbuntuTouch()
            return
        }
        triggerHaptic()
        restartPending = true
        sessionState = .stopping
        consoleBuffer.append("\n[Toucharium] Restarting Ubuntu Touch...\n")
        Task.detached(priority: .userInitiated) { [guestBridge] in
            do {
                try await guestBridge.requestReboot()
            } catch {
                var settle = kernarium_runtime_settle()
                settle.struct_size = UInt32(MemoryLayout<kernarium_runtime_settle>.size)
                _ = kernarium_runtime_loader_sync(&settle)
                kernarium_runtime_loader_request_stop()
            }
        }
    }

    func handleScenePhaseChange(_ phase: ScenePhase) {
        guard isVMThreadRunning else { return }
        switch phase {
        case .background:
            guard !isQuiesced else { return }
            isQuiesced = true
            hardwareInput.isActive = false
            Task.detached(priority: .userInitiated) {
                _ = kernarium_runtime_loader_set_gpu_hold(1)
                _ = kernarium_runtime_loader_set_background_throttle(1)
                var settle = kernarium_runtime_settle()
                settle.struct_size = UInt32(MemoryLayout<kernarium_runtime_settle>.size)
                _ = kernarium_runtime_loader_quiesce(&settle)
            }
        case .active:
            if isQuiesced {
                isQuiesced = false
                Task.detached(priority: .userInitiated) {
                    kernarium_runtime_loader_resume()
                    _ = kernarium_runtime_loader_set_background_throttle(0)
                    _ = kernarium_runtime_loader_set_gpu_hold(0)
                }
            }
            hardwareInput.isActive = configuration.hardwareKeyboardAndPointerEnabled
            refreshJITStatus()
        case .inactive:
            break
        @unknown default:
            break
        }
    }

    // MARK: - Frame Preview Sink & Telemetry

    private func installPreviewFrameSink() {
        removePreviewFrameSink()
        let box = SessionPreviewSinkBox(previewURL: storage.sessionPreviewURL)
        box.onPreviewUpdated = { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.lastPreviewImage = Self.loadPreviewImage(from: self.storage.sessionPreviewURL)
            }
        }
        let ptr = Unmanaged.passRetained(box).toOpaque()
        previewSinkBox = box
        retainedPreviewSinkPointer = ptr
        _ = kernarium_runtime_loader_set_frame_sink(touchariumFrameSinkCallback, ptr, 480, 1)
    }

    private func removePreviewFrameSink() {
        _ = kernarium_runtime_loader_set_frame_sink(nil, nil, 0, 0)
        if let ptr = retainedPreviewSinkPointer {
            Unmanaged<SessionPreviewSinkBox>.fromOpaque(ptr).release()
            retainedPreviewSinkPointer = nil
        }
        previewSinkBox = nil
    }

    private func startTelemetryPolling() {
        telemetryTask?.cancel()
        telemetryCalculator.reset()
        telemetryTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, self.isVMThreadRunning else { break }
                let thermal = Self.currentThermalLevel()
                let resMode = self.configuration.resolutionMode
                let snapshot: TelemetrySnapshot? = await Task.detached(priority: .utility) {
                    var stats = kernarium_runtime_statistics()
                    stats.struct_size = UInt32(MemoryLayout<kernarium_runtime_statistics>.size)
                    guard kernarium_runtime_loader_read_statistics(&stats) == 0 else { return nil }

                    var gmem = kernarium_runtime_guest_memory()
                    gmem.struct_size = UInt32(MemoryLayout<kernarium_runtime_guest_memory>.size)
                    let gmemOK = kernarium_runtime_loader_read_guest_memory(&gmem) == 0

                    var gfx = kernarium_runtime_graphics_memory()
                    gfx.struct_size = UInt32(MemoryLayout<kernarium_runtime_graphics_memory>.size)
                    let gfxOK = kernarium_runtime_loader_read_graphics_memory(&gfx) == 0

                    let sample = RuntimeStatisticsSample(
                        bootIndex: stats.boot_index,
                        processorCount: stats.processor_count,
                        timestampNS: stats.timestamp_ns,
                        processorTimeNS: stats.processor_time_ns,
                        presentedFrames: stats.presented_frames,
                        offeredFrames: stats.offered_frames,
                        displayActive: stats.display_active == 1
                    )
                    return TelemetrySnapshot(
                        presentedFPS: Double(sample.presentedFrames),
                        offeredFPS: Double(sample.offeredFrames),
                        cpuUtilizationPercent: Double(sample.processorTimeNS),
                        guestMemoryUsedBytes: gmemOK ? (gmem.total_bytes - min(gmem.total_bytes, gmem.available_bytes)) : 0,
                        guestMemoryTotalBytes: gmemOK ? gmem.total_bytes : 0,
                        gpuBudgetBytes: gfxOK ? gfx.budget_bytes : 0,
                        gpuUsageBytes: gfxOK ? gfx.usage_bytes : 0,
                        gpuMemoryRefusals: gfxOK ? gfx.memory_refusals : 0,
                        thermalLevel: thermal,
                        recommendedScaleFactor: resMode.scaleFactor(thermalLevel: thermal)
                    )
                }.value

                if snapshot != nil {
                    // Recompute accurate per-second FPS and CPU deltas on main actor
                    var stats = kernarium_runtime_statistics()
                    stats.struct_size = UInt32(MemoryLayout<kernarium_runtime_statistics>.size)
                    if kernarium_runtime_loader_read_statistics(&stats) == 0, let snap = snapshot {
                        let sample = RuntimeStatisticsSample(
                            bootIndex: stats.boot_index,
                            processorCount: stats.processor_count,
                            timestampNS: stats.timestamp_ns,
                            processorTimeNS: stats.processor_time_ns,
                            presentedFrames: stats.presented_frames,
                            offeredFrames: stats.offered_frames,
                            displayActive: stats.display_active == 1
                        )
                        self.telemetry = self.telemetryCalculator.record(
                            sample: sample,
                            guestMemoryTotalBytes: snap.guestMemoryTotalBytes,
                            guestMemoryAvailableBytes: snap.guestMemoryTotalBytes >= snap.guestMemoryUsedBytes
                                ? snap.guestMemoryTotalBytes - snap.guestMemoryUsedBytes : 0,
                            gpuBudgetBytes: snap.gpuBudgetBytes,
                            gpuUsageBytes: snap.gpuUsageBytes,
                            gpuMemoryRefusals: snap.gpuMemoryRefusals,
                            thermalLevel: thermal,
                            resolutionMode: resMode
                        )
                    }
                }
            }
        }
    }

    private func stopTelemetryPolling() {
        telemetryTask?.cancel()
        telemetryTask = nil
        telemetry = .idle
    }

    // MARK: - Console, Clipboard, Microphone, Storage Actions

    func sendSerialCommand(_ line: String) {
        let payload = line.hasSuffix("\n") ? line : line + "\n"
        let bytes = Array(payload.utf8)
        bytes.withUnsafeBytes { raw in
            guard let ptr = raw.baseAddress else { return }
            _ = kernarium_runtime_loader_send_console_input(ptr, bytes.count)
        }
    }

    func refreshGuestDiagnostics() async {
        do {
            guestDiagnostics = try await guestBridge.fetchDiagnostics()
        } catch {
            bannerMessage = error.localizedDescription
        }
    }

    func syncClipboardToGuest() async {
        do {
            _ = try await guestBridge.pushHostClipboardToGuest()
            triggerHaptic()
            bannerMessage = "Copied iOS clipboard to Ubuntu Touch."
        } catch {
            bannerMessage = error.localizedDescription
        }
    }

    func syncClipboardFromGuest() async {
        do {
            let text = try await guestBridge.pullGuestClipboardToHost()
            triggerHaptic()
            bannerMessage = text.isEmpty ? "Guest clipboard is empty." : "Copied Ubuntu Touch clipboard to iOS."
        } catch {
            bannerMessage = error.localizedDescription
        }
    }

    func toggleMicrophone(_ enabled: Bool) async {
        if enabled {
            let granted = await AVAudioApplication.requestRecordPermission()
            microphoneAccessGranted = granted
            configuration.microphoneEnabled = granted
            _ = kernarium_runtime_loader_set_microphone(granted ? 1 : 0)
            if !granted {
                bannerMessage = "Microphone permission was denied in iOS Settings."
            }
        } else {
            configuration.microphoneEnabled = false
            _ = kernarium_runtime_loader_set_microphone(0)
        }
        saveConfiguration()
    }

    func saveConfiguration() {
        configuration = configuration.clamped(to: hostLimits)
        try? storage.saveConfiguration(configuration)
        refreshJITStatus()
    }

    func refreshStorageState() {
        installedSystem = storage.loadInstalledMetadata()
        storageBreakdown = storage.storageBreakdown()
        backups = storage.listBackups()
    }

    func markInstallCompleted(_ metadata: InstalledSystemMetadata) {
        installedSystem = metadata
        refreshStorageState()
    }

    func importLocalImage(from url: URL) throws {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        let meta = try storage.importCompatibleRootFS(from: url)
        _ = try storage.ensureUserDataDisk(sizeGiB: configuration.virtualDiskGiB)
        markInstallCompleted(meta)
    }

    func createBackup() throws {
        guard !sessionState.isActive else { return }
        _ = try storage.createBackup(systemVersion: installedSystem?.version ?? "unknown")
        refreshStorageState()
    }

    func restoreBackup(_ backup: BackupDescriptor) throws {
        guard !sessionState.isActive else { return }
        try storage.restoreBackup(backup)
        refreshStorageState()
    }

    func growVirtualDisk(toGiB newSizeGiB: UInt32) throws {
        guard !sessionState.isActive else { return }
        try storage.growUserDataDisk(toGiB: newSizeGiB)
        configuration.virtualDiskGiB = newSizeGiB
        saveConfiguration()
        refreshStorageState()
    }

    func reinstallSystem(preserveUserData: Bool) throws {
        guard !sessionState.isActive else { return }
        try storage.prepareReinstall(preserveUserData: preserveUserData)
        refreshStorageState()
        showSetupWizard = true
    }

    func performFactoryReset(confirmationPhrase: String) throws {
        guard !sessionState.isActive else { return }
        try storage.factoryReset(confirmationPhrase: confirmationPhrase)
        configuration = TouchariumMachineConfiguration().clamped(to: hostLimits)
        lastPreviewImage = nil
        sessionRecordSummary = nil
        consoleBuffer.clear()
        refreshStorageState()
        showSetupWizard = true
    }

    func exportDiagnosticsReportURL() -> URL? {
        let file = storage.logsDirectory.appendingPathComponent("toucharium-diagnostics-\(Int(Date().timeIntervalSince1970)).txt")
        var report = """
        Toucharium Diagnostics Report
        App: \(TouchariumIdentity.appName) \(TouchariumIdentity.version) (\(TouchariumIdentity.codename)) by \(TouchariumIdentity.developer)
        Bundle ID: \(Bundle.main.bundleIdentifier ?? TouchariumIdentity.bundleIdentifier)
        Upstream Kernarium: \(TouchariumIdentity.upstreamKernariumCommit)
        iOS Version: \(UIDevice.current.systemVersion) (\(UIDevice.current.model))
        Host Memory: \(memoryEntitlementsSummary)
        JIT Status: \(jitStatus.shortLabel)
        Thermal State: \(Self.currentThermalLevel().label)
        VM Config: \(configuration.guestMemoryMiB) MiB RAM, \(configuration.vcpuCount) vCPUs, \(configuration.virtualDiskGiB) GiB disk, backend=\(configuration.graphicsBackend.rawValue)
        Installed OS: \(installedSystem?.displayName ?? "None") (\(installedSystem?.version ?? "-"))
        Last Session Record: \(sessionRecordSummary ?? "None")

        --- Kernel & Serial Console Log ---
        \(consoleBuffer.fullText)
        """
        if let diag = guestDiagnostics {
            report += """

            --- Guest Agent Diagnostics ---
            Kernel: \(diag.kernel) (\(diag.arch))
            Renderer: \(diag.renderer)
            DRM Nodes: \(diag.driNodes.joined(separator: ", "))
            Input Devices: \(diag.inputDevices.joined(separator: ", "))
            Services: \(diag.services.map { "\($0.key)=\($0.value)" }.sorted().joined(separator: ", "))
            """
        }
        try? report.write(to: file, atomically: true, encoding: .utf8)
        return file
    }

    func resolvedDisplayScale() -> GuestDisplayScale {
        let factor = configuration.resolutionMode.scaleFactor(thermalLevel: Self.currentThermalLevel())
        if factor >= 0.99 {
            return .native
        }
        return .factor(max(1.0, UIScreen.main.scale * factor))
    }

    func triggerHaptic() {
        guard configuration.hapticsEnabled else { return }
        hapticImpact.impactOccurred()
    }

    // MARK: - Helpers

    private func observeThermalState() {
        thermalObserver = NotificationCenter.default.addObserver(
            forName: ProcessInfo.thermalStateDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let level = Self.currentThermalLevel()
                if level >= .serious {
                    self.consoleBuffer.append("[Toucharium] iOS thermal state elevated: \(level.label)\n")
                }
            }
        }
    }

    static func currentThermalLevel() -> ThermalLevel {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: return .nominal
        case .fair: return .fair
        case .serious: return .serious
        case .critical: return .critical
        @unknown default: return .nominal
        }
    }

    private static func loadPreviewImage(from url: URL) -> UIImage? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)
    }

    private static func readSessionRecord(from url: URL) -> String? {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
