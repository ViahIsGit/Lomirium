// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation
import XCTest
@testable import LomiriumCore

final class LomiriumCoreTests: XCTestCase {
    private var tempDir: URL!
    private var storage: LomiriumStorageManager!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("LomiriumCoreTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        storage = LomiriumStorageManager(baseDirectory: tempDir)
        try storage.ensureDirectories()
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    func testConfigurationClampsToHostMemoryAndVCPUBounds() {
        let limits = HostMachineLimits(
            minimumMemoryMiB: 512,
            memoryStepMiB: 64,
            defaultMemoryMiB: 2048,
            conservativeMemoryMiB: 3072,
            maximumMemoryMiB: 3584,
            maximumVCPUCount: 6,
            defaultVCPUCount: 4
        )
        var config = LomiriumMachineConfiguration(guestMemoryMiB: 8192, vcpuCount: 16, virtualDiskGiB: 2)
        config = config.clamped(to: limits)
        XCTAssertEqual(config.guestMemoryMiB, 3584)
        XCTAssertEqual(config.vcpuCount, 6)
        XCTAssertEqual(config.virtualDiskGiB, LomiriumMachineConfiguration.minimumDiskGiB)

        // Step alignment check (64 MiB steps)
        XCTAssertEqual(limits.clampMemoryMiB(1050), 1024)
    }

    func testLinuxBootFlagBitmaskMatchesRuntimeAPI58() {
        var config = LomiriumMachineConfiguration()
        config.persistentStorageEnabled = true
        config.nextBootRecoveryMode = false
        config.graphicsBackend = .automatic
        XCTAssertEqual(config.linuxBootFlags.rawValue, 1 << 0)

        config.nextBootRecoveryMode = true
        config.graphicsBackend = .softwareLLVMpipe
        XCTAssertEqual(config.linuxBootFlags.rawValue, (1 << 0) | (1 << 1) | (1 << 2))
    }

    func testAdaptiveDisplayScalingRespondsToThermalState() {
        XCTAssertEqual(DisplayResolutionMode.adaptive.scaleFactor(thermalLevel: .nominal), 1.0)
        XCTAssertEqual(DisplayResolutionMode.adaptive.scaleFactor(thermalLevel: .fair), 0.90)
        XCTAssertEqual(DisplayResolutionMode.adaptive.scaleFactor(thermalLevel: .serious), 0.75)
        XCTAssertEqual(DisplayResolutionMode.adaptive.scaleFactor(thermalLevel: .critical), 0.60)
        XCTAssertEqual(DisplayResolutionMode.native.scaleFactor(thermalLevel: .critical), 1.0)
    }

    func testAdaptiveDisplayForInterpreterOrSoftwareRendering() {
        XCTAssertEqual(DisplayResolutionMode.adaptive.scaleFactor(thermalLevel: .nominal, constrained: true), 0.65)
        XCTAssertEqual(DisplayResolutionMode.adaptive.scaleFactor(thermalLevel: .critical, constrained: true), 0.60)
        XCTAssertEqual(DisplayResolutionMode.native.scaleFactor(thermalLevel: .critical, constrained: true), 1.0)
        let previous = LomiriumMachineConfiguration(graphicsBackend: .metalKosmicKrisp)
        XCTAssertEqual(previous.clamped(to: HostMachineLimits()).graphicsBackend, .automatic)
    }

    func testJITPreparationRequiresAConnectedProviderAndPermission() {
        let attached = LomiriumJITStatus.debuggerAttached
        XCTAssertEqual(attached.runtimeEngineValue(preferJIT: true), 2)
        XCTAssertEqual(attached.runtimeEngineValue(preferJIT: false, prepareWithConnectedProvider: true), 2)
        XCTAssertEqual(attached.runtimeEngineValue(preferJIT: true, prepareWithConnectedProvider: true), 1)
        let waiting = LomiriumJITStatus.interpreterOnly
        XCTAssertEqual(waiting.runtimeEngineValue(preferJIT: true, prepareWithConnectedProvider: true), 2)
    }

    func testStikDebugURLBuilderFollowsUpstreamFormat() {
        let url = StikDebugURLBuilder.enableJITURL(
            bundleIdentifier: "space.dksocial.lomirium",
            processIdentifier: 4242
        )
        XCTAssertEqual(
            url?.absoluteString,
            "stikdebug://enable-jit?bundle-id=space.dksocial.lomirium&pid=4242&script-name=universal.js"
        )
        let sideloaded = StikDebugURLBuilder.enableJITURL(
            bundleIdentifier: "space.dksocial.lomirium.ABCDE12345",
            processIdentifier: 91
        )
        XCTAssertEqual(
            sideloaded?.absoluteString,
            "stikdebug://enable-jit?bundle-id=space.dksocial.lomirium.ABCDE12345&pid=91&script-name=universal.js"
        )
        XCTAssertNil(StikDebugURLBuilder.enableJITURL(bundleIdentifier: "", processIdentifier: 10))
        XCTAssertNil(StikDebugURLBuilder.enableJITURL(bundleIdentifier: "space.dksocial.lomirium", processIdentifier: 0))
    }

    func testJITStatusMappingMatchesRuntimeConstants() {
        let ready = LomiriumJITStatus.fromRuntimeResult(0, memoryMiB: 2048, vcpuCount: 4)
        XCTAssertTrue(ready.isJITActiveForNextBoot)
        XCTAssertEqual(ready.runtimeEngineValue(preferJIT: true), 1)
        XCTAssertEqual(ready.runtimeEngineValue(preferJIT: false), 2)

        let noDebugger = LomiriumJITStatus.fromRuntimeResult(2, memoryMiB: 2048, vcpuCount: 4)
        XCTAssertEqual(noDebugger, .interpreterOnly)
        XCTAssertFalse(noDebugger.isJITActiveForNextBoot)
        XCTAssertEqual(noDebugger.runtimeEngineValue(preferJIT: true), 2)
    }

    func testChecksumVerifierAndManifestDecoding() throws {
        let file = tempDir.appendingPathComponent("payload.bin")
        let content = Data("Zyrium Horizon ARM64".utf8)
        try content.write(to: file)
        let digest = try ChecksumVerifier.sha256Hex(ofFileAt: file)
        XCTAssertEqual(digest.count, 64)
        XCTAssertEqual(try ChecksumVerifier.verify(fileAt: file, expectedSHA256: digest.uppercased()), digest)
        XCTAssertThrowsError(
            try ChecksumVerifier.verify(fileAt: file, expectedSHA256: String(repeating: "0", count: 64))
        )

        let json = """
        {
          "schemaVersion": 1,
          "generatedAt": "2026-12-14T23:00:00Z",
          "releases": [
            {
              "id": "ut-24.04-2.x-arm64",
              "name": "Ubuntu Touch 24.04-2.x (Mainline)",
              "version": "24.04-2.2",
              "channel": "24.04-2.x",
              "ubuntuBase": "24.04.5 LTS",
              "architecture": "arm64",
              "format": "erofs",
              "downloadURL": "https://example.invalid/Zyrium-RootFS-arm64.erofs",
              "sizeBytes": 1048576,
              "sha256": "\(digest)",
              "classification": "ubuntu-touch-mainline",
              "minimumLomiriumVersion": "0.1.0-alpha",
              "releaseNotes": "Mainline Ubuntu Touch 24.04-2.x ARM64 rootfs."
            }
          ]
        }
        """
        let manifest = try RootFSManifest.decode(from: Data(json.utf8))
        XCTAssertEqual(manifest.releases.count, 1)
        XCTAssertTrue(manifest.releases[0].isChecksumConfigured)
        XCTAssertThrowsError(try RootFSManifest.ztOSReleases(from: Data(json.utf8)))
    }

    func testZTOSCatalogAndLegacyDiskIsolation() throws {
        let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let catalog = try Data(contentsOf: repo.appendingPathComponent("manifests/ztos-manifest.json"))
        let release = try XCTUnwrap(RootFSManifest.ztOSReleases(from: catalog).first)
        XCTAssertEqual(release.systemBase, LomiriumIdentity.ztOSBase)
        XCTAssertEqual(release.version, LomiriumIdentity.ztOSVersion)
        let encoded = try JSONEncoder().encode(release)
        XCTAssertEqual(try JSONDecoder().decode(GuestRelease.self, from: encoded), release)
        let old = LomiriumStorageManager(baseDirectory: tempDir.appendingPathComponent("Lomirium"))
        try old.ensureDirectories()
        let marker = Data("legacy".utf8)
        try marker.write(to: old.userDataDiskURL)
        let fresh = LomiriumStorageManager.ztOS(in: tempDir)
        try fresh.ensureDirectories()
        XCTAssertFalse(FileManager.default.fileExists(atPath: fresh.userDataDiskURL.path))
        try fresh.factoryReset(confirmationPhrase: LomiriumStorageManager.factoryResetConfirmationToken)
        XCTAssertEqual(try Data(contentsOf: old.userDataDiskURL), marker)
    }

    func testStorageFormatDetectionBackupRestoreAndFactoryReset() throws {
        // Synthetic EROFS header (magic 0xE0F5E1E2 at offset 1024)
        var erofsHeader = Data(count: 2048)
        erofsHeader[1024] = 0xE2
        erofsHeader[1025] = 0xE1
        erofsHeader[1026] = 0xF5
        erofsHeader[1027] = 0xE0
        let sampleImage = tempDir.appendingPathComponent("sample.erofs")
        try erofsHeader.write(to: sampleImage)
        XCTAssertEqual(try LomiriumStorageManager.detectImageFormat(at: sampleImage), .erofs)

        // The magic alone must not allow another OS into the ztOS overlay.
        XCTAssertThrowsError(try storage.importCompatibleRootFS(from: sampleImage))
        erofsHeader.replaceSubrange(1088..<1099, with: "ZYRIUM_ZTOS".utf8)
        try erofsHeader.write(to: sampleImage)
        let meta = try storage.importCompatibleRootFS(from: sampleImage)
        XCTAssertEqual(meta.rootfsFileName, "ztos-arm64.erofs")
        XCTAssertNotNil(storage.activeRootFSURL())

        // Create small synthetic user disk, backup, modify, restore, verify original restored
        let payloadA = Data("original-user-data".utf8)
        try payloadA.write(to: storage.userDataDiskURL)
        let backup = try storage.createBackup(systemVersion: meta.version)
        XCTAssertEqual(storage.listBackups().count, 1)

        try Data("modified-user-data".utf8).write(to: storage.userDataDiskURL)
        try storage.restoreBackup(backup)
        XCTAssertEqual(try Data(contentsOf: storage.userDataDiskURL), payloadA)

        // Grow-only enforcement (cannot shrink below current size)
        try storage.growUserDataDisk(toGiB: 6)
        XCTAssertThrowsError(try storage.growUserDataDisk(toGiB: 4))

        // Factory reset requires exact phrase
        XCTAssertThrowsError(try storage.factoryReset(confirmationPhrase: "wrong"))
        try storage.factoryReset(confirmationPhrase: LomiriumStorageManager.factoryResetConfirmationToken)
        XCTAssertNil(storage.loadInstalledMetadata())
        XCTAssertNil(storage.activeRootFSURL())
    }

    func testUBDPathValidation() {
        XCTAssertTrue(LomiriumStorageManager.isUsableUBDPath("/var/mobile/Containers/Data/Application/ABC/Library/ApplicationSupport/Zyrium/images/ztos-arm64.erofs"))
        XCTAssertFalse(LomiriumStorageManager.isUsableUBDPath("/path with space/image.erofs"))
        XCTAssertFalse(LomiriumStorageManager.isUsableUBDPath("/path,comma/image.erofs"))
        XCTAssertFalse(LomiriumStorageManager.isUsableUBDPath("/path:colon/image.erofs"))
    }

    func testTelemetryCalculatorFPSAndCPU() {
        var calc = TelemetryCalculator()
        let first = RuntimeStatisticsSample(
            bootIndex: 0,
            processorCount: 4,
            timestampNS: 1_000_000_000,
            processorTimeNS: 2_000_000_000,
            presentedFrames: 100,
            offeredFrames: 100,
            displayActive: true
        )
        _ = calc.record(
            sample: first,
            guestMemoryTotalBytes: 2_048 * 1_048_576,
            guestMemoryAvailableBytes: 1_024 * 1_048_576,
            gpuBudgetBytes: 512 * 1_048_576,
            gpuUsageBytes: 128 * 1_048_576,
            gpuMemoryRefusals: 0,
            thermalLevel: .nominal,
            resolutionMode: .adaptive
        )

        let second = RuntimeStatisticsSample(
            bootIndex: 0,
            processorCount: 4,
            timestampNS: 2_000_000_000,
            processorTimeNS: 4_000_000_000, // 2s CPU across 4 vCPUs over 1s wall = 50%
            presentedFrames: 160,
            offeredFrames: 160,
            displayActive: true
        )
        let snap = calc.record(
            sample: second,
            guestMemoryTotalBytes: 2_048 * 1_048_576,
            guestMemoryAvailableBytes: 1_024 * 1_048_576,
            gpuBudgetBytes: 512 * 1_048_576,
            gpuUsageBytes: 128 * 1_048_576,
            gpuMemoryRefusals: 0,
            thermalLevel: .fair,
            resolutionMode: .adaptive
        )
        XCTAssertEqual(snap.presentedFPS, 60.0, accuracy: 0.01)
        XCTAssertEqual(snap.cpuUtilizationPercent, 50.0, accuracy: 0.01)
        XCTAssertEqual(snap.guestMemoryFraction, 0.5, accuracy: 0.01)
        XCTAssertEqual(snap.recommendedScaleFactor, 0.90, accuracy: 0.001)
    }

    func testHorizonDefaultsAndSerialEscapeSequences() {
        let config = LomiriumMachineConfiguration()
        XCTAssertEqual(config.vcpuCount, 2)
        XCTAssertEqual(config.guestMemoryMiB, 3072)
        XCTAssertFalse(config.preferJITWhenAvailable)
        XCTAssertEqual(config.graphicsBackend, .automatic)
        var console = ConsoleLogBuffer()
        console.append("\u{1b}[0;")
        console.append("31mFAILED\u{1b}[0m\n")
        XCTAssertEqual(console.fullText, "FAILED")
    }

    func testGuestAgentProtocolRoundTrip() throws {
        let req = GuestAgentRequest.clipboardSet("Hello Lomiri")
        let encoded = try req.encodeLine()
        XCTAssertEqual(encoded.last, 0x0A)

        let respJSON = """
        {"ok":true,"diagnostics":{"kernel":"6.18.60","arch":"aarch64","renderer":"llvmpipe","dri_nodes":["card0"],"input_devices":["event0"],"services":{"lightdm.service":"active","dbus.service":"active"},"mem_total_kb":2097152,"mem_available_kb":1500000}}
        """
        let resp = try GuestAgentResponse.decodeLine(Data(respJSON.utf8))
        XCTAssertTrue(resp.ok)
        XCTAssertEqual(resp.diagnostics?.arch, "aarch64")
        XCTAssertEqual(resp.diagnostics?.services["lightdm.service"], "active")
    }

    func testConsoleLogBufferRingTruncation() {
        var buffer = ConsoleLogBuffer(maxLines: 100)
        for i in 1...150 {
            buffer.append("line \(i)\n")
        }
        XCTAssertEqual(buffer.lines.count, 100)
        XCTAssertEqual(buffer.lines.first, "line 51")
        XCTAssertEqual(buffer.lines.last, "line 150")
    }
}
