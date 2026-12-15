// SPDX-License-Identifier: GPL-2.0-or-later

import AVFAudio
import CoreImage
import CoreVideo
import Foundation
import GuestHostCore
import MetalKit
import Observation
import SwiftUI
import LomiriumCore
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

/// Modal sheets managed cleanly one-at-a-time per presenter to avoid UIKit dismissal races.
enum LomiriumModalSheet: String, Identifiable {
    case setupWizard
    case settings
    case developerTools
    case guestFiles

    var id: String { rawValue }
}

/// Captures a throttled PNG thumbnail from `kernarium_runtime_set_frame_sink`
/// so HomeView displays a genuine preview of the last Ubuntu Touch session
/// without blocking the runtime display thread on PNG encoding or disk I/O.
nonisolated private final class SessionPreviewSinkBox: @unchecked Sendable {
    let previewURL: URL
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])
    private let encodeQueue = DispatchQueue(label: "space.dksocial.lomirium.preview", qos: .utility)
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
        let targetURL = previewURL
        let callback = onPreviewUpdated
        encodeQueue.async {
            let uiImage = UIImage(cgImage: cgImage)
            guard let png = uiImage.pngData() else { return }
            try? png.write(to: targetURL, options: .atomic)
            callback?()
        }
    }
}

nonisolated private struct RawTelemetryPoll: Sendable {
    let sample: RuntimeStatisticsSample
    let guestMemoryTotalBytes: UInt64
    let guestMemoryAvailableBytes: UInt64
    let gpuBudgetBytes: UInt64
    let gpuUsageBytes: UInt64
    let gpuMemoryRefusals: UInt64
}

/// Main runtime orchestrator bridging SwiftUI views to Kernarium's Linux runtime
/// (`KernariumRuntimeLoader`), `GuestHardwareInput`, `LomiriumGuestBridge`,
/// `LomiriumStorageManager`, and `RootFSDownloadManager`.
@Observable
@MainActor
final class LomiriumRuntimeController {
    let storage: LomiriumStorageManager
    let downloadManager: RootFSDownloadManager
    let guestBridge = LomiriumGuestBridge()
    let hardwareInput = GuestHardwareInput()

    var configuration: LomiriumMachineConfiguration
    var hostLimits: HostMachineLimits
    var installedSystem: InstalledSystemMetadata?
    var storageBreakdown: StorageBreakdown
    var backups: [BackupDescriptor] = []

    var sessionState: GuestSessionState = .stopped
    var jitStatus: LomiriumJITStatus = .interpreterOnly
    var isStikDebugInstalled = false
    var isRuntimeLoaded = false
    var isStorageOperationBusy = false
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
    var activeHomeSheet: LomiriumModalSheet?
    var activeSessionSheet: LomiriumModalSheet?
    var showPerformanceHUD = false
    var virtualKeyboardVisible = false

    var isAnySheetPresented: Bool {
        activeHomeSheet != nil || activeSessionSheet != nil
    }

    private var pendingSheetAfterDismiss: LomiriumModalSheet?
    private var pendingBootAfterDismiss: Bool?
    private var currentMetalView: GuestMetalView?
    private var currentDisplayGeometry: GuestDisplayGeometry?
    private var telemetryCalculator = TelemetryCalculator()
    private var telemetryTask: Task<Void, Never>?
    private var previewSinkBox: SessionPreviewSinkBox?
    private var retainedPreviewSinkPointer: UnsafeMutableRawPointer?
    private var isQuiesced = false
    private var restartPending = false
    nonisolated(unsafe) private var thermalObserver: NSObjectProtocol?
    private let hapticImpact = UIImpactFeedbackGenerator(style: .light)

    private final class HardwareSinkAdapter: GuestHardwareSink {
        weak var controller: LomiriumRuntimeController?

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
        // Store guest images and disks under Library/Lomirium (never "Application Support"),
        // because Linux UML UBD kernel arguments cannot contain whitespace.
        let library = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let baseDir = library.appendingPathComponent("Lomirium", isDirectory: true)
        let storageManager = LomiriumStorageManager(baseDirectory: baseDir)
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
            activeHomeSheet = .setupWizard
        }
    }

    deinit {
        if let thermalObserver {
            NotificationCenter.default.removeObserver(thermalObserver)
        }
    }

    // MARK: - Sheet Routing (Prevents UIKit Presentation / Dismissal Collisions)

    func presentSheet(_ sheet: LomiriumModalSheet) {
        pendingBootAfterDismiss = nil
        if showGuestSession {
            if let current = activeSessionSheet, current != sheet {
                pendingSheetAfterDismiss = sheet
                activeSessionSheet = nil
            } else {
                activeSessionSheet = sheet
            }
        } else {
            if let current = activeHomeSheet, current != sheet {
                pendingSheetAfterDismiss = sheet
                activeHomeSheet = nil
            } else {
                activeHomeSheet = sheet
            }
        }
    }

    func dismissActiveSheetAndStart(recoveryMode: Bool) {
        pendingSheetAfterDismiss = nil
        if showGuestSession {
            if activeSessionSheet != nil {
                pendingBootAfterDismiss = recoveryMode
                activeSessionSheet = nil
            } else {
                startUbuntuTouch(recoveryMode: recoveryMode)
            }
        } else {
            if activeHomeSheet != nil {
                pendingBootAfterDismiss = recoveryMode
                activeHomeSheet = nil
            } else {
                startUbuntuTouch(recoveryMode: recoveryMode)
            }
        }
    }

    func handleHomeSheetDismissed() {
        if let recovery = pendingBootAfterDismiss {
            pendingBootAfterDismiss = nil
            startUbuntuTouch(recoveryMode: recovery)
            return
        }
        if let next = pendingSheetAfterDismiss {
            pendingSheetAfterDismiss = nil
            activeHomeSheet = next
        }
    }

    func handleSessionSheetDismissed() {
        if let recovery = pendingBootAfterDismiss {
            pendingBootAfterDismiss = nil
            startUbuntuTouch(recoveryMode: recovery)
            return
        }
        if let next = pendingSheetAfterDismiss {
            pendingSheetAfterDismiss = nil
            activeSessionSheet = next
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
                self.restartPending = false
                if event == UInt32(KERNARIUM_RUNTIME_RESTART_BEGAN) {
                    self.sessionState = .booting
                    self.consoleBuffer.append("\n[Lomirium] Guest restart #\(count) initiated...\n")
                } else if event == UInt32(KERNARIUM_RUNTIME_RESTART_BOOTED) {
                    self.sessionState = .running
                    self.consoleBuffer.append("\n[Lomirium] Guest restart #\(count) booted.\n")
                }
            }
        }
        kernarium_runtime_loader_set_memory_pressure_handler { [weak self] level, _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if level >= Int32(KERNARIUM_RUNTIME_MEMORY_PRESSURE_WARNING) {
                    self.consoleBuffer.append("[Lomirium] iOS memory pressure event (level=\(level))\n")
                }
            }
        }
        kernarium_runtime_loader_set_input_status_handler { [weak self] status, on in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if status == Int32(KERNARIUM_RUNTIME_INPUT_STATUS_POINTER_REGISTERED) {
                    self.hardwareInput.routesPointer = on
                } else if status == Int32(KERNARIUM_RUNTIME_INPUT_STATUS_POINTER_CAPTURE) {
                    self.hardwareInput.capturing = on
                } else if status == Int32(KERNARIUM_RUNTIME_INPUT_STATUS_CAPS_LOCK) {
                    self.hardwareInput.androidCapsLock(lit: on)
                }
            }
        }
    }

    func ensureRuntimeSelected() -> Bool {
        if isRuntimeLoaded { return true }
        let rc = kernarium_runtime_loader_select(UInt32(KERNARIUM_RUNTIME_GUEST_LINUX))
        isRuntimeLoaded = (rc == 0)
        if !isRuntimeLoaded {
            consoleBuffer.append("[Lomirium] Failed to select Kernarium Linux runtime (rc=\(rc)).\n")
        }
        return isRuntimeLoaded
    }

    func refreshHostCapabilities() {
        hostLimits = Self.queryHostLimits()
        configuration = configuration.clamped(to: hostLimits)
        isStikDebugInstalled = UIApplication.shared.canOpenURL(StikDebugURLBuilder.probeURL)

        let entitlements = kernarium_runtime_loader_memory_entitlements()
        let ceilingMiB = kernarium_runtime_loader_guest_memory_ceiling_mib()
        let physGB = Double(entitlements.physical_memory_bytes) / Double(1024 * 1024 * 1024)
        let limitGB = Double(entitlements.memory_limit_bytes) / Double(1024 * 1024 * 1024)
        var summary: String
        if entitlements.memory_limit_bytes > 0 {
            summary = String(format: "%.1f GiB host RAM • %.1f GiB app limit", physGB, limitGB)
        } else {
            summary = String(format: "%.1f GiB host RAM", physGB)
        }
        var missing: [String] = []
        if entitlements.increased_memory_limit == UInt8(KERNARIUM_ENTITLEMENT_STATUS_MISSING) {
            missing.append("Increased Memory Limit")
        }
        if entitlements.extended_virtual_addressing == UInt8(KERNARIUM_ENTITLEMENT_STATUS_MISSING) || ceilingMiB == 0 {
            missing.append("Extended Virtual Addressing")
        }
        if !missing.isEmpty {
            summary += " • Missing: \(missing.joined(separator: ", "))"
        }
        memoryEntitlementsSummary = summary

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
        jitStatus = LomiriumJITStatus.fromRuntimeResult(code, memoryMiB: mem, vcpuCount: cpus)
    }

    func openStikDebugForJIT() {
        let bundleID = Bundle.main.bundleIdentifier ?? LomiriumIdentity.bundleIdentifier
        let pid = ProcessInfo.processInfo.processIdentifier
        guard let url = StikDebugURLBuilder.enableJITURL(bundleIdentifier: bundleID, processIdentifier: pid) else {
            return
        }
        if !configuration.preferJITWhenAvailable {
            configuration.preferJITWhenAvailable = true
            saveConfiguration()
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

    func clearDetachedMetalViewIfIdle() {
        if !isVMThreadRunning && currentMetalView?.window == nil {
            currentMetalView = nil
            currentDisplayGeometry = nil
        }
    }

    private var isVMThreadRunning = false

    func startUbuntuTouch(recoveryMode: Bool = false) {
        guard !sessionState.isActive else {
            showGuestSession = true
            return
        }
        guard installedSystem != nil, let rootfsURL = storage.activeRootFSURL() else {
            presentSheet(.setupWizard)
            return
        }
        guard LomiriumStorageManager.isUsableUBDPath(rootfsURL.path) else {
            sessionState = .failed("RootFS path contains characters unsupported by UBD: \(rootfsURL.path)")
            return
        }
        guard LomiriumStorageManager.isUsableUBDPath(storage.userDataDiskURL.path) else {
            sessionState = .failed("Persistent disk path contains characters unsupported by UBD: \(storage.userDataDiskURL.path)")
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

        if currentMetalView?.window == nil {
            currentMetalView = nil
            currentDisplayGeometry = nil
        }

        sessionState = .booting
        showGuestSession = true
        consoleBuffer.append(
            "\n=== Lomirium \(LomiriumIdentity.version) (\(LomiriumIdentity.codename)) — Booting \(installedSystem?.displayName ?? "Ubuntu Touch") ===\n"
        )

        if let view = currentMetalView, view.window != nil, let geom = currentDisplayGeometry {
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

        let rawW = geometry.pixelSize.width.isFinite ? geometry.pixelSize.width : 360.0
        let rawH = geometry.pixelSize.height.isFinite ? geometry.pixelSize.height : 640.0
        let width = UInt32(max(360.0, min(4096.0, rawW)))
        let height = UInt32(max(640.0, min(4096.0, rawH)))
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
            activeSessionSheet = nil
            showGuestSession = false
            currentMetalView = nil
            currentDisplayGeometry = nil
        } else if status == Int32(KERNARIUM_RUNTIME_RESULT_MEMORY_REFUSED) {
            sessionState = .failed("iOS refused the requested \(configuration.guestMemoryMiB) MiB RAM allocation. Lower guest RAM in Performance settings and try again.")
        } else if status == Int32(KERNARIUM_RUNTIME_RESULT_RESTART_LOOP) {
            sessionState = .failed("Guest restarted repeatedly in a crash loop. Boot into Recovery Mode from Developer Tools to inspect logs.")
        } else {
            sessionState = .failed("Guest exited with status \(status). Open Kernel Console in Developer Tools for details.")
        }
    }

    func stopUbuntuTouch() {
        guard sessionState.isActive else { return }
        triggerHaptic()
        restartPending = false
        sessionState = .stopping
        consoleBuffer.append("\n[Lomirium] Syncing guest storage and shutting down cleanly...\n")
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
        consoleBuffer.append("\n[Lomirium] Restarting Ubuntu Touch...\n")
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
        if phase == .active {
            refreshJITStatus()
        }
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
        _ = kernarium_runtime_loader_set_frame_sink(
            { context, pixelBuffer in
                guard let context else { return }
                let sinkBox = Unmanaged<SessionPreviewSinkBox>.fromOpaque(context).takeUnretainedValue()
                sinkBox.handlePixelBuffer(pixelBuffer)
            },
            ptr,
            480,
            1
        )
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
                let polled: RawTelemetryPoll? = await Task.detached(priority: .utility) {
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
                    return RawTelemetryPoll(
                        sample: sample,
                        guestMemoryTotalBytes: gmemOK ? gmem.total_bytes : 0,
                        guestMemoryAvailableBytes: gmemOK ? min(gmem.total_bytes, gmem.available_bytes) : 0,
                        gpuBudgetBytes: gfxOK ? gfx.budget_bytes : 0,
                        gpuUsageBytes: gfxOK ? gfx.usage_bytes : 0,
                        gpuMemoryRefusals: gfxOK ? gfx.memory_refusals : 0
                    )
                }.value

                if let polled {
                    self.telemetry = self.telemetryCalculator.record(
                        sample: polled.sample,
                        guestMemoryTotalBytes: polled.guestMemoryTotalBytes,
                        guestMemoryAvailableBytes: polled.guestMemoryAvailableBytes,
                        gpuBudgetBytes: polled.gpuBudgetBytes,
                        gpuUsageBytes: polled.gpuUsageBytes,
                        gpuMemoryRefusals: polled.gpuMemoryRefusals,
                        thermalLevel: thermal,
                        resolutionMode: resMode
                    )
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

    /// Runs multi-gigabyte image copy and streaming SHA-256 verification off the main actor
    /// to keep iOS UI responsive and avoid Watchdog termination.
    func importLocalImageAsync(from url: URL) async throws {
        guard !isStorageOperationBusy else { return }
        isStorageOperationBusy = true
        defer { isStorageOperationBusy = false }

        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        let storageCopy = storage
        let diskGiB = configuration.virtualDiskGiB
        let meta = try await Task.detached(priority: .userInitiated) { () -> InstalledSystemMetadata in
            let imported = try storageCopy.importCompatibleRootFS(from: url)
            _ = try storageCopy.ensureUserDataDisk(sizeGiB: diskGiB)
            return imported
        }.value
        markInstallCompleted(meta)
    }

    func createBackup() throws {
        guard !sessionState.isActive else { return }
        _ = try storage.createBackup(systemVersion: installedSystem?.version ?? "unknown")
        refreshStorageState()
    }

    func createBackupAsync() async throws {
        guard !sessionState.isActive, !isStorageOperationBusy else { return }
        isStorageOperationBusy = true
        defer { isStorageOperationBusy = false }

        let storageCopy = storage
        let version = installedSystem?.version ?? "unknown"
        _ = try await Task.detached(priority: .userInitiated) {
            try storageCopy.createBackup(systemVersion: version)
        }.value
        refreshStorageState()
    }

    func restoreBackup(_ backup: BackupDescriptor) throws {
        guard !sessionState.isActive else { return }
        try storage.restoreBackup(backup)
        refreshStorageState()
    }

    func restoreBackupAsync(_ backup: BackupDescriptor) async throws {
        guard !sessionState.isActive, !isStorageOperationBusy else { return }
        isStorageOperationBusy = true
        defer { isStorageOperationBusy = false }

        let storageCopy = storage
        try await Task.detached(priority: .userInitiated) {
            try storageCopy.restoreBackup(backup)
        }.value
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
        presentSheet(.setupWizard)
    }

    func performFactoryReset(confirmationPhrase: String) throws {
        guard !sessionState.isActive else { return }
        try storage.factoryReset(confirmationPhrase: confirmationPhrase)
        configuration = LomiriumMachineConfiguration().clamped(to: hostLimits)
        lastPreviewImage = nil
        sessionRecordSummary = nil
        consoleBuffer.clear()
        refreshStorageState()
        presentSheet(.setupWizard)
    }

    func exportDiagnosticsReportURL() -> URL? {
        try? storage.ensureDirectories()
        let file = storage.logsDirectory.appendingPathComponent("lomirium-diagnostics-latest.txt")
        var report = """
        Lomirium Diagnostics Report
        App: \(LomiriumIdentity.appName) \(LomiriumIdentity.version) (\(LomiriumIdentity.codename)) by \(LomiriumIdentity.developer)
        Bundle ID: \(Bundle.main.bundleIdentifier ?? LomiriumIdentity.bundleIdentifier)
        Upstream Kernarium: \(LomiriumIdentity.upstreamKernariumCommit)
        iOS Version: \(UIDevice.current.systemVersion) (\(UIDevice.current.model))
        Host Memory: \(memoryEntitlementsSummary)
        JIT Status: \(jitStatus.shortLabel)
        Thermal State: \(Self.currentThermalLevel().label)
        VM Config: \(configuration.guestMemoryMiB) MiB RAM, \(configuration.vcpuCount) vCPUs, \(configuration.virtualDiskGiB) GiB disk, backend=\(configuration.graphicsBackend.rawValue)
        RootFS Path: \(storage.activeRootFSURL()?.path ?? "None")
        Overlay Path: \(storage.userDataDiskURL.path)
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
        let nativeScale = currentMetalView?.window?.windowScene?.screen.scale
            ?? UIApplication.shared.connectedScenes
                .compactMap { ($0 as? UIWindowScene)?.screen.scale }
                .first
            ?? 3.0
        return .factor(max(1.0, nativeScale * factor))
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
                    self.consoleBuffer.append("[Lomirium] iOS thermal state elevated: \(level.label)\n")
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
