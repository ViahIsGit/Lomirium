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

/// Lifecycle state of the live ztOS guest session.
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

/// Thread-safe accumulator that absorbs high-frequency ttyS0 chunks off the main thread
/// so kernel boot bursts never flood `@MainActor` or freeze SwiftUI.
nonisolated private final class ConsoleChunkAccumulator: @unchecked Sendable {
    private let lock = NSLock()
    private var pendingChunks: [Data] = []
    private var pendingBytes = 0
    private let maxPendingBytes = 256 * 1024

    func enqueue(_ data: Data) {
        guard !data.isEmpty else { return }
        lock.lock()
        defer { lock.unlock() }
        if pendingBytes + data.count > maxPendingBytes {
            pendingChunks.removeAll(keepingCapacity: true)
            pendingBytes = 0
        }
        pendingChunks.append(data)
        pendingBytes += data.count
    }

    func drain() -> Data? {
        lock.lock()
        defer { lock.unlock() }
        guard !pendingChunks.isEmpty else { return nil }
        var combined = Data(capacity: pendingBytes)
        for chunk in pendingChunks {
            combined.append(chunk)
        }
        pendingChunks.removeAll(keepingCapacity: true)
        pendingBytes = 0
        return combined
    }

    func clear() {
        lock.lock()
        pendingChunks.removeAll(keepingCapacity: true)
        pendingBytes = 0
        lock.unlock()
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
    private(set) var isWaitingForJITProvider = false
    private(set) var isPreparingJIT = false
    private var displayThermalLevel = LomiriumRuntimeController.currentThermalLevel()
    @ObservationIgnored private var jitProviderTask: Task<Void, Never>?
    // A launch setting for tools that implement Kernarium’s JIT preparation protocol.
    private let prepareJITFromLaunch = ProcessInfo.processInfo.environment["LOMIRIUM_JIT_DEBUGGER"] == "1"
    var isRuntimeLoaded = false
    var isStorageOperationBusy = false
    var lastExitStatus: Int32?
    var sessionRecordSummary: String?
    var lastPreviewImage: UIImage?
    var telemetry: TelemetrySnapshot = .idle
    private var bootToken = UUID()
    private var bootLogs: String?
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

    var recentConsoleTail: String {
        consoleBuffer.lines.suffix(6).joined(separator: "\n")
    }

    // Internal non-UI state MUST be @ObservationIgnored so UIKit layout callbacks
    // (attachMetalView / reportLayout) never trigger recursive SwiftUI re-render loops.
    @ObservationIgnored private var pendingSheetAfterDismiss: LomiriumModalSheet?
    @ObservationIgnored private var pendingBootAfterDismiss: Bool?
    @ObservationIgnored private weak var currentMetalView: GuestMetalView?
    @ObservationIgnored private var currentDisplayGeometry: GuestDisplayGeometry?
    @ObservationIgnored private var isVMThreadRunning = false
    @ObservationIgnored private var launchScheduled = false
    @ObservationIgnored private var runtimeThread: Thread?
    @ObservationIgnored private var telemetryCalculator = TelemetryCalculator()
    @ObservationIgnored private var telemetryTask: Task<Void, Never>?
    @ObservationIgnored private var consoleFlushTask: Task<Void, Never>?
    @ObservationIgnored private let consoleAccumulator = ConsoleChunkAccumulator()
    @ObservationIgnored private var isQuiesced = false
    @ObservationIgnored private var restartPending = false
    @ObservationIgnored nonisolated(unsafe) private var thermalObserver: NSObjectProtocol?
    @ObservationIgnored private let hapticImpact = UIImpactFeedbackGenerator(style: .light)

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

    @ObservationIgnored private let hardwareSink = HardwareSinkAdapter()

    let hasLegacyInstallation: Bool

    init() {
        // Store guest images and disks under Library/Zyrium-ztOS (never "Application Support"),
        // because Linux UML UBD kernel arguments cannot contain whitespace.
        let library = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let legacy = library.appendingPathComponent("Lomirium/disks/userdata.ext4")
        self.hasLegacyInstallation = FileManager.default.fileExists(atPath: legacy.path)
        let storageManager = LomiriumStorageManager.ztOS(in: library)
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
                startGuest(recoveryMode: recoveryMode)
            }
        } else {
            if activeHomeSheet != nil {
                pendingBootAfterDismiss = recoveryMode
                activeHomeSheet = nil
            } else {
                startGuest(recoveryMode: recoveryMode)
            }
        }
    }

    func handleHomeSheetDismissed() {
        if let recovery = pendingBootAfterDismiss {
            pendingBootAfterDismiss = nil
            startGuest(recoveryMode: recovery)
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
            startGuest(recoveryMode: recovery)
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
        let accumulator = consoleAccumulator
        kernarium_runtime_loader_set_console_output_handler { data in
            accumulator.enqueue(data)
        }
        kernarium_runtime_loader_set_restart_handler { [weak self] event, count in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.restartPending = false
                if event == UInt32(KERNARIUM_RUNTIME_RESTART_BEGAN) {
                    self.sessionState = .booting
                    self.consoleBuffer.append("\n[Zyrium] Guest restart #\(count) initiated...\n")
                } else if event == UInt32(KERNARIUM_RUNTIME_RESTART_BOOTED) {
                    self.sessionState = .running
                    self.consoleBuffer.append("\n[Zyrium] Guest restart #\(count) booted.\n")
                }
            }
        }
        kernarium_runtime_loader_set_memory_pressure_handler { [weak self] level, _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if level >= Int32(KERNARIUM_RUNTIME_MEMORY_PRESSURE_WARNING) {
                    self.consoleBuffer.append("[Zyrium] iOS memory pressure event (level=\(level))\n")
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

    private func startConsoleFlushLoop() {
        consoleFlushTask?.cancel()
        consoleFlushTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                guard let self else { break }
                if let chunk = self.consoleAccumulator.drain() {
                    self.consoleBuffer.append(chunk)
                }
                if !self.isVMThreadRunning && !self.launchScheduled {
                    break
                }
            }
        }
    }

    private func flushPendingConsoleNow() {
        if let chunk = consoleAccumulator.drain() {
            consoleBuffer.append(chunk)
        }
    }

    func ensureRuntimeSelected() -> Bool {
        if isRuntimeLoaded { return true }
        let rc = kernarium_runtime_loader_select(UInt32(KERNARIUM_RUNTIME_GUEST_LINUX))
        isRuntimeLoaded = (rc == 0)
        if !isRuntimeLoaded {
            consoleBuffer.append("[Zyrium] Failed to select Kernarium Linux runtime (rc=\(rc)).\n")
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
        guard !isPreparingJIT else { return }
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
        } else if jitStatus.isJITActiveForNextBoot {
            jitStatus = .settingsMismatch
        } else if jitStatus != .failed && jitStatus != .settingsMismatch {
            jitStatus = .interpreterOnly
        }
        #endif
    }

    /// Offers the existing Kernarium handshake to any compatible attached provider.
    /// Only a user's request or an explicit provider launch setting may use it.
    private func prepareJITWithProvider() async {
        guard !sessionState.isActive, !isPreparingJIT,
              configuration.preferJITWhenAvailable, ensureRuntimeSelected(),
              kernarium_runtime_loader_debugger_attached() != 0 else { return }
        let mem = configuration.guestMemoryMiB
        let cpus = configuration.vcpuCount
        isPreparingJIT = true
        let code = await Task.detached(priority: .userInitiated) {
            kernarium_runtime_loader_prepare_jit(1, mem, cpus)
        }.value
        isPreparingJIT = false
        jitStatus = LomiriumJITStatus.fromRuntimeResult(code, memoryMiB: mem, vcpuCount: cpus)
        refreshJITStatus()
    }

    func waitForJITProvider(open url: URL? = nil) {
        guard !sessionState.isActive, !isWaitingForJITProvider, !isPreparingJIT,
              ensureRuntimeSelected() else { return }
        configuration.preferJITWhenAvailable = true
        saveConfiguration()
        if jitStatus.isJITActiveForNextBoot { return }
        isWaitingForJITProvider = true
        jitProviderTask = Task { [weak self] in
            defer {
                if !Task.isCancelled {
                    self?.isWaitingForJITProvider = false
                    self?.jitProviderTask = nil
                }
            }
            if let url, !(await UIApplication.shared.open(url)) {
                self?.bannerMessage = "The JIT provider could not be opened."
                return
            }
            let deadline = ContinuousClock.now + .seconds(90)
            while !Task.isCancelled, ContinuousClock.now < deadline {
                guard let self, !self.sessionState.isActive,
                      self.configuration.preferJITWhenAvailable else { return }
                if UIApplication.shared.applicationState == .active,
                   kernarium_runtime_loader_debugger_attached() != 0 {
                    self.isWaitingForJITProvider = false
                    await self.prepareJITWithProvider()
                    return
                }
                try? await Task.sleep(for: .milliseconds(500))
            }
            if !Task.isCancelled {
                self?.bannerMessage = "No compatible JIT provider responded in time."
            }
        }
    }

    func cancelJITProviderWait() {
        jitProviderTask?.cancel()
        jitProviderTask = nil
        isWaitingForJITProvider = false
    }

    func openStikDebugForJIT() {
        let bundleID = Bundle.main.bundleIdentifier ?? LomiriumIdentity.bundleIdentifier
        let pid = ProcessInfo.processInfo.processIdentifier
        guard let url = StikDebugURLBuilder.enableJITURL(bundleIdentifier: bundleID, processIdentifier: pid) else {
            return
        }
        triggerHaptic()
        waitForJITProvider(open: url)
    }

    // MARK: - Guest Lifecycle (Start / Stop / Restart / Background Quiesce)

    func attachMetalView(_ view: GuestMetalView, geometry: GuestDisplayGeometry) {
        currentMetalView = view
        currentDisplayGeometry = geometry
        guard sessionState == .booting, !isVMThreadRunning, !launchScheduled else { return }
        launchScheduled = true
        // Defer out of UIKit's layoutSubviews/updateUIViewController pass so SwiftUI never
        // re-enters layout while state transitions occur.
        DispatchQueue.main.async { [weak self, weak view] in
            guard let self else { return }
            guard self.sessionState == .booting, !self.isVMThreadRunning, let liveView = view else {
                self.launchScheduled = false
                return
            }
            let liveGeom = self.currentDisplayGeometry ?? geometry
            self.launchGuestThread(on: liveView, geometry: liveGeom)
        }
    }

    func clearDetachedMetalViewIfIdle() {
        if !isVMThreadRunning && !launchScheduled && currentMetalView?.window == nil {
            currentMetalView = nil
            currentDisplayGeometry = nil
        }
    }

    func startGuest(recoveryMode: Bool = false) {
        guard !isStorageOperationBusy, !isPreparingJIT,
              !downloadManager.isDownloading, !downloadManager.isVerifying else { return }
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
            showGuestSession = true
            return
        }
        guard LomiriumStorageManager.isUsableUBDPath(storage.userDataDiskURL.path) else {
            sessionState = .failed("Persistent disk path contains characters unsupported by UBD: \(storage.userDataDiskURL.path)")
            showGuestSession = true
            return
        }

        let clampedConfig = configuration.clamped(to: hostLimits)
        let ceilingMiB = kernarium_runtime_loader_guest_memory_ceiling_mib()
        guard kernarium_runtime_loader_guest_memory_admitted(clampedConfig.guestMemoryMiB) != 0 else {
            let msg: String
            if ceilingMiB == 0 {
                msg = "This sideloaded build lacks iOS Extended Virtual Addressing / Increased Memory Limit entitlements (memory ceiling = 0 MiB). Re-sign with a provisioning profile that includes Extended Virtual Addressing or test with a paid developer profile."
            } else {
                msg = "Host iOS memory ceiling (\(ceilingMiB) MiB) refused requested \(clampedConfig.guestMemoryMiB) MiB RAM. Lower Guest RAM in Settings -> Performance and try again."
            }
            consoleBuffer.append("\n[Zyrium] Refused before boot: \(msg)\n")
            sessionState = .failed(msg)
            showGuestSession = true
            return
        }

        do {
            _ = try storage.ensureUserDataDisk(sizeGiB: configuration.virtualDiskGiB)
        } catch {
            sessionState = .failed("Failed to prepare virtual disk: \(error.localizedDescription)")
            showGuestSession = true
            return
        }

        cancelJITProviderWait()
        configuration.nextBootRecoveryMode = recoveryMode
        saveConfiguration()
        triggerHaptic()

        if currentMetalView?.window == nil {
            currentMetalView = nil
            currentDisplayGeometry = nil
        }

        launchScheduled = false
        bootToken = UUID()
        guestDiagnostics = nil
        bootLogs = nil
        consoleBuffer.clear()
        sessionState = .booting
        showGuestSession = true
        consoleBuffer.append(
            "\n=== Zyrium \(LomiriumIdentity.version) (\(LomiriumIdentity.codename)) — Booting \(installedSystem?.displayName ?? "ztOS") ===\n"
        )
        consoleBuffer.append("[Zyrium] Host: \(memoryEntitlementsSummary) (ceiling=\(ceilingMiB) MiB)\n")
        consoleBuffer.append("[Zyrium] RootFS: \(rootfsURL.lastPathComponent) | Disk: \(configuration.virtualDiskGiB) GiB\n")

        if let view = currentMetalView, view.window != nil, let geom = currentDisplayGeometry {
            launchScheduled = true
            DispatchQueue.main.async { [weak self, weak view] in
                guard let self, let liveView = view, self.sessionState == .booting, !self.isVMThreadRunning else {
                    self?.launchScheduled = false
                    return
                }
                self.launchGuestThread(on: liveView, geometry: geom)
            }
        }
    }

    private func launchGuestThread(on metalView: GuestMetalView, geometry: GuestDisplayGeometry) {
        guard !isVMThreadRunning else {
            launchScheduled = false
            return
        }
        guard ensureRuntimeSelected() else {
            launchScheduled = false
            sessionState = .failed("Kernarium Linux runtime framework (KRuntime_6_18_4K) is not embedded or failed to load.")
            return
        }
        guard let rootfsURL = storage.activeRootFSURL() else {
            launchScheduled = false
            sessionState = .failed("Installed ztOS rootfs image not found.")
            return
        }

        let overlayURL: URL
        if configuration.persistentStorageEnabled {
            overlayURL = storage.userDataDiskURL
        } else {
            // Kernarium formats the ephemeral upper at each launch.
            overlayURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            do {
                try Data().write(to: overlayURL, options: .withoutOverwriting)
                let file = try FileHandle(forWritingTo: overlayURL)
                defer { try? file.close() }
                try file.truncate(atOffset: UInt64(configuration.virtualDiskGiB) << 30)
            } catch {
                launchScheduled = false
                sessionState = .failed(error.localizedDescription)
                return
            }
        }
        let sessionRecordURL = storage.sessionRecordURL
        let launchMemSet = kernarium_runtime_loader_launch_memory_set()
        let configSnapshot = configuration.clamped(to: hostLimits)
        refreshJITStatus()
        let engineValue = jitStatus.runtimeEngineValue(
            preferJIT: configSnapshot.preferJITWhenAvailable && !configSnapshot.nextBootRecoveryMode,
            prepareWithConnectedProvider: prepareJITFromLaunch
        )
        let linuxFlags = configSnapshot.linuxBootFlags.rawValue

        // Reset one-shot recovery mode flag after capturing it for this boot
        if configuration.nextBootRecoveryMode {
            configuration.nextBootRecoveryMode = false
            try? storage.saveConfiguration(configuration)
        }

        // Configure microphone state (never prompts implicitly)
        _ = kernarium_runtime_loader_set_microphone(
            (configSnapshot.microphoneEnabled && microphoneAccessGranted) ? 1 : 0
        )

        isVMThreadRunning = true
        launchScheduled = false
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

        let bounded = GuestInputCoordinateSpace.boundedDisplaySize(geometry.pixelSize)
        let width = max(360, UInt32(bounded.width.rounded(.down)))
        let height = max(640, UInt32(bounded.height.rounded(.down)))
        let dpi = max(160, geometry.dotsPerInch)
        metalView.setGuestDisplay(width: width, height: height)
        UIApplication.shared.isIdleTimerDisabled = true

        consoleBuffer.append(
            "[Zyrium] Launching KRuntime_6_18_4K (\(width)x\(height) @ \(dpi) DPI, \(configSnapshot.guestMemoryMiB) MiB RAM, \(configSnapshot.vcpuCount) vCPUs, engine=\(engineValue), flags=0x\(String(linuxFlags, radix: 16)))...\n"
        )

        startConsoleFlushLoop()
        startTelemetryPolling()

        // Match upstream Kernarium: run the UML runtime on its own dedicated Thread
        // (off GCD's cooperative/userInteractive pools so UIKit's main thread stays 100% responsive).
        nonisolated(unsafe) let targetView = metalView
        let rootfsPath = rootfsURL.path
        let overlayPath = overlayURL.path
        let recordPath = sessionRecordURL.path

        let worker = Thread { [weak self] in
            let exitCode: Int32 = rootfsPath.withCString { rootfsC in
                overlayPath.withCString { overlayC in
                    recordPath.withCString { recordC in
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
                        return kernarium_runtime_loader_run(targetView, &boot)
                    }
                }
            }

            if !configSnapshot.persistentStorageEnabled {
                try? FileManager.default.removeItem(at: overlayURL)
            }
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.handleGuestExit(status: exitCode)
            }
        }
        worker.name = "lomirium-uml-launcher"
        worker.qualityOfService = .userInitiated
        worker.stackSize = 4 * 1024 * 1024
        runtimeThread = worker
        worker.start()

        // Transition booting -> running once runtime has initialized
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(3))
            if self?.sessionState == .booting && self?.isVMThreadRunning == true {
                self?.sessionState = .running
                self?.refreshJITStatus()
            }
        }
    }

    private func handleGuestExit(status: Int32) {
        isVMThreadRunning = false
        launchScheduled = false
        runtimeThread = nil
        hardwareInput.isActive = false
        UIApplication.shared.isIdleTimerDisabled = false
        stopTelemetryPolling()
        consoleFlushTask?.cancel()
        consoleFlushTask = nil
        flushPendingConsoleNow()

        lastExitStatus = status
        sessionRecordSummary = Self.readSessionRecord(from: storage.sessionRecordURL)
        consoleBuffer.append("\n[Zyrium] Runtime exited with status \(status)\(sessionRecordSummary.map { " (\($0))" } ?? "").\n")
        lastPreviewImage = Self.loadPreviewImage(from: storage.sessionPreviewURL)
        refreshStorageState()

        if restartPending {
            restartPending = false
            sessionState = .stopped
            startGuest(recoveryMode: false)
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
            let recordNote = sessionRecordSummary.map { " (\($0))" } ?? ""
            sessionState = .failed("Guest exited with status \(status)\(recordNote). Open Kernel Console in Developer Tools for details.")
        }
    }

    func stopGuest() {
        shutdown(restart: false)
    }

    func restartGuest() {
        if sessionState.isActive { shutdown(restart: true) }
        else { startGuest() }
    }

    private func shutdown(restart: Bool) {
        guard sessionState.isActive, sessionState != .stopping else { return }
        triggerHaptic()
        if !isVMThreadRunning {
            sessionState = .stopped
            launchScheduled = false
            showGuestSession = false
            if restart { startGuest() }
            return
        }
        restartPending = restart
        sessionState = .stopping
        let token = bootToken
        consoleBuffer.append("\n[Zyrium] Waiting for guest poweroff...\n")
        Task { [weak self, guestBridge] in
            do {
                // The exit callback starts the next boot only after this one exits.
                try await guestBridge.requestPoweroff()
                try await Task.sleep(for: .seconds(90))
            } catch {
                guard let self, self.bootToken == token, self.sessionState == .stopping else { return }
                self.consoleBuffer.append("[Zyrium] Agent unavailable: \(error.localizedDescription)\n")
            }
            guard let self, self.bootToken == token, self.sessionState == .stopping,
                  self.isVMThreadRunning else { return }
            self.consoleBuffer.append("[Zyrium] Guest did not exit. Requesting runtime sync and stop.\n")
            await Task.detached(priority: .userInitiated) {
                var settle = kernarium_runtime_settle()
                settle.struct_size = UInt32(MemoryLayout<kernarium_runtime_settle>.size)
                _ = kernarium_runtime_loader_sync(&settle)
            }.value
            if self.bootToken == token && self.isVMThreadRunning && self.sessionState == .stopping {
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

    // MARK: - Telemetry

    private func startTelemetryPolling() {
        telemetryTask?.cancel()
        telemetryCalculator.reset()
        telemetryTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, self.isVMThreadRunning else { break }
                // Only query runtime telemetry mutexes when HUD or Developer Tools are actually visible.
                let needsPoll = self.showPerformanceHUD
                    || self.activeSessionSheet == .developerTools
                    || self.activeHomeSheet == .developerTools
                guard needsPoll else { continue }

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
            let token = bootToken
            let snapshot = try await guestBridge.fetchDiagnostics()
            guard token == bootToken else { return }
            guestDiagnostics = snapshot
        } catch {
            bannerMessage = error.localizedDescription
        }
    }

    func syncClipboardToGuest() async {
        do {
            _ = try await guestBridge.pushHostClipboardToGuest()
            triggerHaptic()
            bannerMessage = "Copied iOS clipboard to ztOS."
        } catch {
            bannerMessage = error.localizedDescription
        }
    }

    func syncClipboardFromGuest() async {
        do {
            let text = try await guestBridge.pullGuestClipboardToHost()
            triggerHaptic()
            bannerMessage = text.isEmpty ? "Guest clipboard is empty." : "Copied ztOS clipboard to iOS."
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
        if !configuration.preferJITWhenAvailable { cancelJITProviderWait() }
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
        guard !sessionState.isActive else { return }
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        let meta = try storage.importCompatibleRootFS(from: url)
        _ = try storage.ensureUserDataDisk(sizeGiB: configuration.virtualDiskGiB)
        markInstallCompleted(meta)
    }

    /// Runs multi-gigabyte image copy and streaming SHA-256 verification off the main actor
    /// to keep iOS UI responsive and avoid Watchdog termination.
    func importLocalImageAsync(from url: URL) async throws {
        guard !sessionState.isActive, !isStorageOperationBusy else { return }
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

    func collectBootLogs() async {
        let token = bootToken
        do {
            let response = try await guestBridge.send(.bootLogs())
            if token == bootToken { bootLogs = response.text }
        } catch {
            if token == bootToken { bootLogs = error.localizedDescription }
        }
    }

    func exportDiagnosticsReportURL() -> URL? {
        try? storage.ensureDirectories()
        let file = storage.logsDirectory.appendingPathComponent("lomirium-diagnostics-latest.txt")
        var report = """
        Zyrium Diagnostics Report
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
        Previous or completed session record: \(sessionRecordSummary ?? "None")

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
        report += "\nBoot logs (journal up to 2.5 MB, last 400 KB per file)\n" + (bootLogs ?? "Not collected")
        do { try report.write(to: file, atomically: true, encoding: .utf8) }
        catch { return nil }
        return file
    }

    func resolvedDisplayScale() -> GuestDisplayScale {
        let constrained = !jitStatus.isJITActiveForNextBoot
            || configuration.graphicsBackend.forcesSoftwareRender
            || guestDiagnostics?.renderer.hasPrefix("llvmpipe") == true
        let factor = configuration.resolutionMode.scaleFactor(
            thermalLevel: displayThermalLevel, constrained: constrained
        )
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
                self.displayThermalLevel = level
                if level >= .serious {
                    self.consoleBuffer.append("[Zyrium] iOS thermal state elevated: \(level.label)\n")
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
