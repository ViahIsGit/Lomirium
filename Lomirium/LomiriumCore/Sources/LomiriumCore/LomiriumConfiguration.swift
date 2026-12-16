// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation

/// Performance profiles that adjust CPU allocation, memory, and display scaling
/// within real iOS memory and thermal boundaries.
public enum PerformancePreset: String, CaseIterable, Codable, Sendable, Identifiable {
    case efficiency
    case balanced
    case performance
    case custom

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .efficiency: return "Efficiency"
        case .balanced: return "Balanced"
        case .performance: return "Performance"
        case .custom: return "Custom"
        }
    }

    public var subtitle: String {
        switch self {
        case .efficiency: return "Lower power draw and heat, adaptive 0.75x scale"
        case .balanced: return "Balanced CPU, memory, and adaptive display scaling"
        case .performance: return "Maximum vCPUs and RAM within iOS headroom"
        case .custom: return "Manually configured CPU, RAM, and display"
        }
    }
}

/// Virtual display resolution and DPI scaling modes.
public enum DisplayResolutionMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case adaptive
    case native
    case hd720
    case fhd1080

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .adaptive: return "Adaptive (Thermal-Aware)"
        case .native: return "Native Screen"
        case .hd720: return "720p Compact"
        case .fhd1080: return "1080p Sharp"
        }
    }

    /// Suggested pixels-per-point divisor relative to native display scale.
    public func scaleFactor(thermalLevel: ThermalLevel, constrained: Bool = false) -> Double {
        switch self {
        case .native:
            return 1.0
        case .hd720:
            return 0.65
        case .fhd1080:
            return 0.85
        case .adaptive:
            let thermalScale: Double
            switch thermalLevel {
            case .nominal: thermalScale = 1.0
            case .fair: thermalScale = 0.90
            case .serious: thermalScale = 0.75
            case .critical: thermalScale = 0.60
            }
            return constrained ? min(thermalScale, 0.65) : thermalScale
        }
    }
}

/// Graphics rendering backend selection.
public enum GraphicsBackendPreference: String, CaseIterable, Codable, Sendable, Identifiable {
    case automatic
    case metalKosmicKrisp
    case softwareLLVMpipe

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .automatic, .metalKosmicKrisp: return "Automatic (VirGL + fallback)"
        case .softwareLLVMpipe: return "Software (Mesa LLVMpipe)"
        }
    }

    public var forcesSoftwareRender: Bool {
        self == .softwareLLVMpipe
    }

    /// Older settings exposed two choices for the same guest GPU policy.
    public static var selectable: [Self] { [.automatic, .softwareLLVMpipe] }
}

/// Platform-independent thermal state mirroring `ProcessInfo.ThermalState`.
public enum ThermalLevel: Int, Codable, Sendable, Comparable, CaseIterable {
    case nominal = 0
    case fair = 1
    case serious = 2
    case critical = 3

    public static func < (lhs: ThermalLevel, rhs: ThermalLevel) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    public var label: String {
        switch self {
        case .nominal: return "Nominal"
        case .fair: return "Warm"
        case .serious: return "High"
        case .critical: return "Critical"
        }
    }
}

/// Bit flags matching `KERNARIUM_RUNTIME_LINUX_*` in `KernariumRuntime.h` (API 58).
public struct LinuxBootFlagBits: OptionSet, Sendable, Equatable {
    public let rawValue: UInt32
    public init(rawValue: UInt32) { self.rawValue = rawValue }

    public static let persistOverlay = LinuxBootFlagBits(rawValue: 1 << 0)
    public static let recoveryMode = LinuxBootFlagBits(rawValue: 1 << 1)
    public static let softwareRender = LinuxBootFlagBits(rawValue: 1 << 2)
}

/// Real host capability bounds reported by `KernariumRuntimeLoader`.
public struct HostMachineLimits: Sendable, Equatable {
    public let minimumMemoryMiB: UInt32
    public let memoryStepMiB: UInt32
    public let defaultMemoryMiB: UInt32
    public let conservativeMemoryMiB: UInt32
    public let maximumMemoryMiB: UInt32
    public let maximumVCPUCount: UInt32
    public let defaultVCPUCount: UInt32

    public init(
        minimumMemoryMiB: UInt32 = 512,
        memoryStepMiB: UInt32 = 64,
        defaultMemoryMiB: UInt32 = 2048,
        conservativeMemoryMiB: UInt32 = 3072,
        maximumMemoryMiB: UInt32 = 4096,
        maximumVCPUCount: UInt32 = 6,
        defaultVCPUCount: UInt32 = 4
    ) {
        self.minimumMemoryMiB = max(512, minimumMemoryMiB)
        self.memoryStepMiB = max(64, memoryStepMiB)
        self.maximumMemoryMiB = max(self.minimumMemoryMiB, maximumMemoryMiB)
        self.conservativeMemoryMiB = min(self.maximumMemoryMiB, max(self.minimumMemoryMiB, conservativeMemoryMiB))
        self.defaultMemoryMiB = min(self.maximumMemoryMiB, max(self.minimumMemoryMiB, defaultMemoryMiB))
        self.maximumVCPUCount = max(1, maximumVCPUCount)
        self.defaultVCPUCount = min(self.maximumVCPUCount, max(1, defaultVCPUCount))
    }

    public func clampMemoryMiB(_ requested: UInt32) -> UInt32 {
        let bounded = min(maximumMemoryMiB, max(minimumMemoryMiB, requested))
        let steps = (bounded - minimumMemoryMiB) / memoryStepMiB
        return minimumMemoryMiB + steps * memoryStepMiB
    }

    public func clampVCPUCount(_ requested: UInt32) -> UInt32 {
        min(maximumVCPUCount, max(1, requested))
    }
}

/// Complete persisted VM & iOS integration settings for Lomirium.
public struct LomiriumMachineConfiguration: Codable, Sendable, Equatable {
    public var preset: PerformancePreset
    public var guestMemoryMiB: UInt32
    public var vcpuCount: UInt32
    public var virtualDiskGiB: UInt32
    public var resolutionMode: DisplayResolutionMode
    public var autoResizeDisplay: Bool
    public var fullscreenPreferred: Bool
    public var graphicsBackend: GraphicsBackendPreference
    public var preferJITWhenAvailable: Bool
    public var persistentStorageEnabled: Bool
    public var audioEnabled: Bool
    public var microphoneEnabled: Bool
    public var networkEnabled: Bool
    public var hapticsEnabled: Bool
    public var hardwareKeyboardAndPointerEnabled: Bool
    public var sharedClipboardEnabled: Bool
    public var developerModeEnabled: Bool
    public var nextBootRecoveryMode: Bool

    public static let minimumDiskGiB: UInt32 = 6
    public static let defaultDiskGiB: UInt32 = 16
    public static let maximumDiskGiB: UInt32 = 128

    public init(
        preset: PerformancePreset = .balanced,
        guestMemoryMiB: UInt32 = 3072,
        vcpuCount: UInt32 = 2,
        virtualDiskGiB: UInt32 = defaultDiskGiB,
        resolutionMode: DisplayResolutionMode = .adaptive,
        autoResizeDisplay: Bool = true,
        fullscreenPreferred: Bool = true,
        graphicsBackend: GraphicsBackendPreference = .automatic,
        preferJITWhenAvailable: Bool = false,
        persistentStorageEnabled: Bool = true,
        audioEnabled: Bool = true,
        microphoneEnabled: Bool = false,
        networkEnabled: Bool = true,
        hapticsEnabled: Bool = true,
        hardwareKeyboardAndPointerEnabled: Bool = true,
        sharedClipboardEnabled: Bool = true,
        developerModeEnabled: Bool = false,
        nextBootRecoveryMode: Bool = false
    ) {
        self.preset = preset
        self.guestMemoryMiB = guestMemoryMiB
        self.vcpuCount = vcpuCount
        self.virtualDiskGiB = min(Self.maximumDiskGiB, max(Self.minimumDiskGiB, virtualDiskGiB))
        self.resolutionMode = resolutionMode
        self.autoResizeDisplay = autoResizeDisplay
        self.fullscreenPreferred = fullscreenPreferred
        self.graphicsBackend = graphicsBackend
        self.preferJITWhenAvailable = preferJITWhenAvailable
        self.persistentStorageEnabled = persistentStorageEnabled
        self.audioEnabled = audioEnabled
        self.microphoneEnabled = microphoneEnabled
        self.networkEnabled = networkEnabled
        self.hapticsEnabled = hapticsEnabled
        self.hardwareKeyboardAndPointerEnabled = hardwareKeyboardAndPointerEnabled
        self.sharedClipboardEnabled = sharedClipboardEnabled
        self.developerModeEnabled = developerModeEnabled
        self.nextBootRecoveryMode = nextBootRecoveryMode
    }

    public mutating func apply(preset: PerformancePreset, limits: HostMachineLimits) {
        self.preset = preset
        switch preset {
        case .efficiency:
            guestMemoryMiB = limits.clampMemoryMiB(min(limits.defaultMemoryMiB, 1536))
            vcpuCount = limits.clampVCPUCount(max(2, limits.defaultVCPUCount / 2))
            resolutionMode = .adaptive
        case .balanced:
            guestMemoryMiB = limits.clampMemoryMiB(3072)
            vcpuCount = limits.clampVCPUCount(2)
            resolutionMode = .adaptive
        case .performance:
            guestMemoryMiB = limits.clampMemoryMiB(limits.conservativeMemoryMiB)
            vcpuCount = limits.clampVCPUCount(limits.maximumVCPUCount)
            resolutionMode = .native
        case .custom:
            guestMemoryMiB = limits.clampMemoryMiB(guestMemoryMiB)
            vcpuCount = limits.clampVCPUCount(vcpuCount)
        }
    }

    public func clamped(to limits: HostMachineLimits) -> LomiriumMachineConfiguration {
        var copy = self
        copy.guestMemoryMiB = limits.clampMemoryMiB(guestMemoryMiB)
        copy.vcpuCount = limits.clampVCPUCount(vcpuCount)
        copy.virtualDiskGiB = min(Self.maximumDiskGiB, max(Self.minimumDiskGiB, virtualDiskGiB))
        if copy.graphicsBackend == .metalKosmicKrisp { copy.graphicsBackend = .automatic }
        return copy
    }

    public var linuxBootFlags: LinuxBootFlagBits {
        var flags: LinuxBootFlagBits = []
        if persistentStorageEnabled { flags.insert(.persistOverlay) }
        if nextBootRecoveryMode { flags.insert(.recoveryMode) }
        if graphicsBackend.forcesSoftwareRender { flags.insert(.softwareRender) }
        return flags
    }
}
