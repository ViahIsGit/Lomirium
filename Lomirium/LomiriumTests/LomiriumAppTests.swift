// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation
import LomiriumCore
import XCTest
@testable import Lomirium

@MainActor
final class LomiriumAppTests: XCTestCase {
    func testIdentityAndBundleMetadata() {
        XCTAssertEqual(LomiriumIdentity.appName, "Lomirium")
        XCTAssertEqual(LomiriumIdentity.developer, "DKLabs")
        XCTAssertEqual(LomiriumIdentity.bundleIdentifier, "space.dksocial.lomirium")
        XCTAssertEqual(LomiriumIdentity.version, "0.1.2-alpha")
        XCTAssertEqual(LomiriumIdentity.codename, "Horizon")
        XCTAssertEqual(LomiriumIdentity.guestAgentVsockPort, 5600)
    }

    func testRuntimeControllerInitializesWithinHostMemoryBounds() {
        let controller = LomiriumRuntimeController()
        XCTAssertGreaterThanOrEqual(controller.configuration.guestMemoryMiB, controller.hostLimits.minimumMemoryMiB)
        XCTAssertLessThanOrEqual(controller.configuration.guestMemoryMiB, controller.hostLimits.maximumMemoryMiB)
        XCTAssertGreaterThanOrEqual(controller.configuration.vcpuCount, 1)
        XCTAssertLessThanOrEqual(controller.configuration.vcpuCount, controller.hostLimits.maximumVCPUCount)
    }

    func testRuntimeControllerBootFlagsHonorRecoveryAndSoftwareRender() {
        let controller = LomiriumRuntimeController()
        controller.configuration.persistentStorageEnabled = true
        controller.configuration.graphicsBackend = .softwareLLVMpipe
        controller.configuration.nextBootRecoveryMode = true
        let flags = controller.configuration.linuxBootFlags
        XCTAssertTrue(flags.contains(.persistOverlay))
        XCTAssertTrue(flags.contains(.recoveryMode))
        XCTAssertTrue(flags.contains(.softwareRender))
    }

    func testExportDiagnosticsReportWritesValidFile() throws {
        let controller = LomiriumRuntimeController()
        controller.consoleBuffer.append("Linux version 6.18.60-kernarium\n")
        let reportURL = try XCTUnwrap(controller.exportDiagnosticsReportURL())
        let contents = try String(contentsOf: reportURL, encoding: .utf8)
        XCTAssertTrue(contents.contains("Lomirium Diagnostics Report"))
        XCTAssertTrue(contents.contains(LomiriumIdentity.version))
        XCTAssertTrue(contents.contains("Linux version 6.18.60-kernarium"))
    }
}
