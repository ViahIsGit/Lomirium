// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation

/// Raw sample captured from `kernarium_runtime_statistics`, `kernarium_runtime_guest_memory`,
/// and `kernarium_runtime_graphics_memory`.
public struct RuntimeStatisticsSample: Sendable, Equatable {
    public let bootIndex: UInt32
    public let processorCount: UInt32
    public let timestampNS: UInt64
    public let processorTimeNS: UInt64
    public let presentedFrames: UInt64
    public let offeredFrames: UInt64
    public let displayActive: Bool

    public init(
        bootIndex: UInt32,
        processorCount: UInt32,
        timestampNS: UInt64,
        processorTimeNS: UInt64,
        presentedFrames: UInt64,
        offeredFrames: UInt64,
        displayActive: Bool
    ) {
        self.bootIndex = bootIndex
        self.processorCount = processorCount
        self.timestampNS = timestampNS
        self.processorTimeNS = processorTimeNS
        self.presentedFrames = presentedFrames
        self.offeredFrames = offeredFrames
        self.displayActive = displayActive
    }
}

/// Real-time performance telemetry displayed in the HUD and Developer Tools.
public struct TelemetrySnapshot: Sendable, Equatable {
    public let presentedFPS: Double
    public let offeredFPS: Double
    public let cpuUtilizationPercent: Double
    public let guestMemoryUsedBytes: UInt64
    public let guestMemoryTotalBytes: UInt64
    public let gpuBudgetBytes: UInt64
    public let gpuUsageBytes: UInt64
    public let gpuMemoryRefusals: UInt64
    public let thermalLevel: ThermalLevel
    public let recommendedScaleFactor: Double

    public init(
        presentedFPS: Double,
        offeredFPS: Double,
        cpuUtilizationPercent: Double,
        guestMemoryUsedBytes: UInt64,
        guestMemoryTotalBytes: UInt64,
        gpuBudgetBytes: UInt64,
        gpuUsageBytes: UInt64,
        gpuMemoryRefusals: UInt64,
        thermalLevel: ThermalLevel,
        recommendedScaleFactor: Double
    ) {
        self.presentedFPS = presentedFPS
        self.offeredFPS = offeredFPS
        self.cpuUtilizationPercent = cpuUtilizationPercent
        self.guestMemoryUsedBytes = guestMemoryUsedBytes
        self.guestMemoryTotalBytes = guestMemoryTotalBytes
        self.gpuBudgetBytes = gpuBudgetBytes
        self.gpuUsageBytes = gpuUsageBytes
        self.gpuMemoryRefusals = gpuMemoryRefusals
        self.thermalLevel = thermalLevel
        self.recommendedScaleFactor = recommendedScaleFactor
    }

    public static let idle = TelemetrySnapshot(
        presentedFPS: 0,
        offeredFPS: 0,
        cpuUtilizationPercent: 0,
        guestMemoryUsedBytes: 0,
        guestMemoryTotalBytes: 0,
        gpuBudgetBytes: 0,
        gpuUsageBytes: 0,
        gpuMemoryRefusals: 0,
        thermalLevel: .nominal,
        recommendedScaleFactor: 1.0
    )

    public var guestMemoryFraction: Double {
        guard guestMemoryTotalBytes > 0 else { return 0 }
        return min(1.0, Double(guestMemoryUsedBytes) / Double(guestMemoryTotalBytes))
    }
}

/// Computes FPS and CPU utilization deltas across consecutive runtime samples.
public struct TelemetryCalculator: Sendable {
    private var previousSample: RuntimeStatisticsSample?

    public init() {}

    public mutating func reset() {
        previousSample = nil
    }

    public mutating func record(
        sample: RuntimeStatisticsSample,
        guestMemoryTotalBytes: UInt64,
        guestMemoryAvailableBytes: UInt64,
        gpuBudgetBytes: UInt64,
        gpuUsageBytes: UInt64,
        gpuMemoryRefusals: UInt64,
        thermalLevel: ThermalLevel,
        resolutionMode: DisplayResolutionMode
    ) -> TelemetrySnapshot {
        defer { previousSample = sample }
        let guestUsed = guestMemoryTotalBytes >= guestMemoryAvailableBytes
            ? guestMemoryTotalBytes - guestMemoryAvailableBytes
            : 0
        let scale = resolutionMode.scaleFactor(thermalLevel: thermalLevel)

        guard let prev = previousSample,
              sample.timestampNS > prev.timestampNS else {
            return TelemetrySnapshot(
                presentedFPS: 0,
                offeredFPS: 0,
                cpuUtilizationPercent: 0,
                guestMemoryUsedBytes: guestUsed,
                guestMemoryTotalBytes: guestMemoryTotalBytes,
                gpuBudgetBytes: gpuBudgetBytes,
                gpuUsageBytes: gpuUsageBytes,
                gpuMemoryRefusals: gpuMemoryRefusals,
                thermalLevel: thermalLevel,
                recommendedScaleFactor: scale
            )
        }

        let elapsedSec = Double(sample.timestampNS - prev.timestampNS) / 1_000_000_000.0
        guard elapsedSec > 0 else { return .idle }

        let presentedDelta = sample.presentedFrames >= prev.presentedFrames
            ? sample.presentedFrames - prev.presentedFrames : 0
        let offeredDelta = sample.offeredFrames >= prev.offeredFrames
            ? sample.offeredFrames - prev.offeredFrames : 0

        let cpuPercent: Double
        if sample.bootIndex == prev.bootIndex,
           sample.processorTimeNS >= prev.processorTimeNS,
           sample.processorCount > 0 {
            let cpuDelta = Double(sample.processorTimeNS - prev.processorTimeNS)
            let capacity = Double(sample.timestampNS - prev.timestampNS) * Double(sample.processorCount)
            cpuPercent = min(100.0, max(0.0, (cpuDelta / capacity) * 100.0))
        } else {
            cpuPercent = 0
        }

        return TelemetrySnapshot(
            presentedFPS: Double(presentedDelta) / elapsedSec,
            offeredFPS: Double(offeredDelta) / elapsedSec,
            cpuUtilizationPercent: cpuPercent,
            guestMemoryUsedBytes: guestUsed,
            guestMemoryTotalBytes: guestMemoryTotalBytes,
            gpuBudgetBytes: gpuBudgetBytes,
            gpuUsageBytes: gpuUsageBytes,
            gpuMemoryRefusals: gpuMemoryRefusals,
            thermalLevel: thermalLevel,
            recommendedScaleFactor: scale
        )
    }
}

/// Bounded ring buffer capturing real kernel console and boot logs for Developer Tools
/// and log bundle export.
public struct ConsoleLogBuffer: Sendable {
    public private(set) var lines: [String] = []
    private var trailingFragment = ""
    public let maxLines: Int

    public init(maxLines: Int = 4000) {
        self.maxLines = max(100, maxLines)
    }

    public mutating func append(_ chunk: Data) {
        let text = String(decoding: chunk, as: UTF8.self)
        append(text)
    }

    public mutating func append(_ text: String) {
        let combined = trailingFragment + text
        var parts = combined.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        if let last = parts.popLast() {
            trailingFragment = last
        } else {
            trailingFragment = ""
        }
        if !parts.isEmpty {
            lines.append(contentsOf: parts.map(Self.plainText))
            if lines.count > maxLines {
                lines.removeFirst(lines.count - maxLines)
            }
        }
    }

    public mutating func clear() {
        lines.removeAll(keepingCapacity: true)
        trailingFragment = ""
    }

    // Strip CSI style controls and OSC titles/hyperlinks, including split reads.
    private static func plainText(_ text: String) -> String {
        guard text.contains("\u{1B}") else { return text }
        return text.replacingOccurrences(
            of: #"\x1B(?:\[[0-?]*[ -/]*[@-~]|\][^\x07\x1B]*(?:\x07|\x1B\\)|[@-Z\\-_])"#,
            with: "", options: .regularExpression)
    }

    public var fullText: String {
        if trailingFragment.isEmpty {
            return lines.joined(separator: "\n")
        }
        return (lines + [Self.plainText(trailingFragment)]).joined(separator: "\n")
    }
}
