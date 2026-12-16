// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation

/// Real JIT readiness state mapped 1:1 from `KERNARIUM_RUNTIME_JIT_*` constants
/// in `Kernarium/Runtime/KernariumRuntime.h`. Never simulated.
public enum LomiriumJITStatus: Equatable, Sendable {
    /// Runtime cannot allocate executable pages (e.g. iOS Simulator build).
    case unsupported
    /// No compatible JIT preparation has completed.
    case interpreterOnly
    /// The OS reports an attachment. Protocol support must be confirmed separately.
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
    ) -> LomiriumJITStatus {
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
        case .ready: return "JIT Ready"
        case .settingsMismatch: return "JIT Re-attach Needed"
        case .failed: return "JIT Unavailable (Interpreter)"
        case .disabled: return "Interpreter (JIT Off)"
        }
    }

    public var explanation: String {
        switch self {
        case .unsupported:
            return "This build or host platform does not expose JIT executable memory. Lomirium runs reliably using Kernarium's threaded gadget interpreter."
        case .interpreterOnly:
            return "The next boot can use the interpreter. A provider that supports Kernarium’s executable-memory protocol can prepare JIT for this process."
        case .debuggerAttached:
            return "An external debugger is connected. Request JIT preparation with a provider that handles the Kernarium protocol."
        case .ready(let mem, let cpus):
            return "JIT executable memory is blessed for \(mem) MiB RAM and \(cpus) vCPUs. The next Ubuntu Touch boot will execute with JIT."
        case .settingsMismatch:
            return "This process prepared JIT for a different VM size. Reopen Lomirium with your JIT provider after changing RAM or vCPUs."
        case .failed:
            return "JIT preparation did not complete. Lomirium automatically falls back to the gadget interpreter."
        case .disabled:
            return "JIT is turned off in settings. Running in Kernarium gadget interpreter mode."
        }
    }

    /// Maps to `KERNARIUM_RUNTIME_ENGINE_*` values passed in `kernarium_runtime_boot.use_jit`.
    public func runtimeEngineValue(
        preferJIT: Bool,
        prepareWithConnectedProvider: Bool = false
    ) -> UInt32 {
        if preferJIT && (isJITActiveForNextBoot ||
                        (self == .debuggerAttached && prepareWithConnectedProvider)) {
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
