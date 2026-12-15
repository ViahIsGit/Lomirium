// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation

/// Real JIT readiness state mapped 1:1 from `KERNARIUM_RUNTIME_JIT_*` constants
/// in `Kernarium/Runtime/KernariumRuntime.h`. Never simulated.
public enum TouchariumJITStatus: Equatable, Sendable {
    /// Runtime cannot allocate executable pages (e.g. iOS Simulator build).
    case unsupported
    /// Interpreter (threaded gadget engine) active; no debugger attached yet.
    case interpreterOnly
    /// A debugger (such as StikDebug) is attached and ready to prepare executable memory.
    case debuggerAttached
    /// Executable JIT memory is prepared and matches the current RAM & vCPU settings.
    case ready(memoryMiB: UInt32, vcpuCount: UInt32)
    /// JIT was prepared earlier for different RAM or vCPU settings; relaunch under debugger to re-bless.
    case settingsMismatch
    /// Debugger failed to bless executable pages; falling back safely to gadget interpreter.
    case failed
    /// User disabled JIT explicitly; debugger asked to detach.
    case disabled

    /// Maps raw `KERNARIUM_RUNTIME_JIT_*` C return codes cleanly.
    public static func fromRuntimeResult(
        _ code: Int32,
        memoryMiB: UInt32,
        vcpuCount: UInt32
    ) -> TouchariumJITStatus {
        switch code {
        case 0: // KERNARIUM_RUNTIME_JIT_READY
            return .ready(memoryMiB: memoryMiB, vcpuCount: vcpuCount)
        case 1: // KERNARIUM_RUNTIME_JIT_UNSUPPORTED
            return .unsupported
        case 2: // KERNARIUM_RUNTIME_JIT_NO_DEBUGGER
            return .interpreterOnly
        case 3: // KERNARIUM_RUNTIME_JIT_FAILED
            return .failed
        case 4: // KERNARIUM_RUNTIME_JIT_OTHER_SETTINGS
            return .settingsMismatch
        case 5: // KERNARIUM_RUNTIME_JIT_DISABLED
            return .disabled
        default:
            return .failed
        }
    }

    public var isJITActiveForNextBoot: Bool {
        if case .ready = self { return true }
        return false
    }

    public var shortLabel: String {
        switch self {
        case .unsupported: return "Interpreter (No JIT on Host)"
        case .interpreterOnly: return "Interpreter Mode"
        case .debuggerAttached: return "Debugger Attached"
        case .ready: return "JIT Active"
        case .settingsMismatch: return "JIT Re-attach Needed"
        case .failed: return "JIT Unavailable (Interpreter)"
        case .disabled: return "Interpreter (JIT Off)"
        }
    }

    public var explanation: String {
        switch self {
        case .unsupported:
            return "This build or host platform does not expose JIT executable memory. Toucharium runs reliably using Kernarium's threaded gadget interpreter."
        case .interpreterOnly:
            return "Running without JIT using Kernarium's gadget interpreter. No jailbreak required. Attach StikDebug optionally to accelerate ARM64 execution."
        case .debuggerAttached:
            return "External debugger detected. Toucharium can prepare JIT memory for your configured RAM and vCPU count."
        case .ready(let mem, let cpus):
            return "JIT executable memory is blessed for \(mem) MiB RAM and \(cpus) vCPUs. The next Ubuntu Touch boot will execute with JIT."
        case .settingsMismatch:
            return "JIT was prepared for different RAM or vCPU values. Re-enable JIT through StikDebug after changing VM size, or boot in interpreter mode."
        case .failed:
            return "JIT preparation did not complete. Toucharium automatically falls back to the gadget interpreter."
        case .disabled:
            return "JIT is turned off in settings. Running in Kernarium gadget interpreter mode."
        }
    }

    /// Maps to `KERNARIUM_RUNTIME_ENGINE_*` values passed in `kernarium_runtime_boot.use_jit`.
    public func runtimeEngineValue(preferJIT: Bool) -> UInt32 {
        if preferJIT && isJITActiveForNextBoot {
            return 1 // KERNARIUM_RUNTIME_ENGINE_JIT
        }
        return 2 // KERNARIUM_RUNTIME_ENGINE_GADGETS
    }
}

/// Builds StikDebug deep-link URLs following upstream Kernarium/Andarium's exact contract:
/// `stikdebug://enable-jit?bundle-id=<encoded>&pid=<pid>&script-name=universal.js`
public enum StikDebugURLBuilder: Sendable {
    public static let probeURL = URL(string: "stikdebug://")!
    public static let universalScriptName = "universal.js"

    public static func enableJITURL(bundleIdentifier: String, processIdentifier: Int32) -> URL? {
        guard !bundleIdentifier.isEmpty, processIdentifier > 0 else { return nil }
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&=+#")
        guard let encodedBundle = bundleIdentifier.addingPercentEncoding(withAllowedCharacters: allowed) else {
            return nil
        }
        let urlString = "stikdebug://enable-jit?bundle-id=\(encodedBundle)&pid=\(processIdentifier)&script-name=\(universalScriptName)"
        return URL(string: urlString)
    }
}
