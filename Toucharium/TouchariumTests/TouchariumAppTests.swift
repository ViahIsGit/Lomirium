// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation
import TouchariumCore
import XCTest
@testable import Toucharium

@MainActor
final class TouchariumAppTests: XCTestCase {
    func testIdentityAndBundleMetadata() {
        XCTAssertEqual(TouchariumIdentity.appName, "Toucharium")
        XCTAssertEqual(TouchariumIdentity.developer, "DKLabs")
        XCTAssertEqual(TouchariumIdentity.bundleIdentifier, "space.dksocial.toucharium")
        XCTAssertEqual(TouchariumIdentity.version, "0.1.0-alpha")
        XCTAssertEqual(TouchariumIdentity.codename, "Horizon")
        XCTAssertEqual(TouchariumIdentity.guestAgentVsockPort, 5600)
    }

    func testRuntimeControllerInitializesWithinHostMemoryBounds() {
        let controller = TouchariumRuntimeController()
        XCTAssertGreaterThanOrEqual(controller.configuration.guestMemoryMiB, controller.hostLimits.minimumMemoryMiB)
        XCTAssertLessThanOrEqual(controller.configuration.guestMemoryMiB, controller.hostLimits.maximumMemoryMiB)
        XCTAssertGreaterThanOrEqual(controller.configuration.vcpuCount, 1)
        XCTAssertLessThanOrEqual(controller.configuration.vcpuCount, controller.hostLimits.maximumVCPUCount)
    }

    func testRuntimeControllerBootFlagsHonorRecoveryAndSoftwareRender() {
        let controller = TouchariumRuntimeController()
        controller.configuration.persistentStorageEnabled = true
        controller.configuration.graphicsBackend = .softwareLLVMpipe
        controller.configuration.nextBootRecoveryMode = true
        let flags = controller.configuration.linuxBootFlags
        XCTAssertTrue(flags.contains(.persistOverlay))
        XCTAssertTrue(flags.contains(.recoveryMode))
        XCTAssertTrue(flags.contains(.softwareRender))
    }

    func testExportDiagnosticsReportWritesValidFile() throws {
        let controller = TouchariumRuntimeController()
        controller.consoleBuffer.append("Linux version 6.18.60-kernarium\n")
        let reportURL = try XCTUnwrap(controller.exportDiagnosticsReportURL())
        let contents = try String(contentsOf: reportURL, encoding: .utf8)
        XCTAssertTrue(contents.contains("Toucharium Diagnostics Report"))
        XCTAssertTrue(contents.contains("0.1.0-alpha"))
        XCTAssertTrue(contents.contains("Linux version 6.18.60-kernarium"))
    }
}
