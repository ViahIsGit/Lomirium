// SPDX-License-Identifier: GPL-2.0-or-later

import Darwin
import Foundation
import LomiriumCore
import UIKit

enum GuestBridgeError: Error, LocalizedError {
    case guestNotRunning
    case connectFailed(Int32)
    case ioFailed(String)
    case remoteError(String)

    var errorDescription: String? {
        switch self {
        case .guestNotRunning:
            return "Ubuntu Touch guest is not currently running."
        case .connectFailed(let code):
            return "Could not connect to toucharium-agent on vsock port \(LomiriumIdentity.guestAgentVsockPort) (errno \(-code))."
        case .ioFailed(let detail):
            return "Host-guest communication error: \(detail)"
        case .remoteError(let detail):
            return "Guest agent returned error: \(detail)"
        }
    }
}

/// Real AF_VSOCK client communicating over `kernarium_runtime_loader_connect_vsock`
/// with `/usr/local/bin/toucharium-agent` running inside the Ubuntu Touch guest.
actor LomiriumGuestBridge {
    private let port: UInt32
    private let connectTimeoutMs: UInt32

    init(
        port: UInt32 = LomiriumIdentity.guestAgentVsockPort,
        connectTimeoutMs: UInt32 = 2500
    ) {
        self.port = port
        self.connectTimeoutMs = connectTimeoutMs
    }

    func send(_ request: GuestAgentRequest) throws -> GuestAgentResponse {
        let fd = kernarium_runtime_loader_connect_vsock(port, connectTimeoutMs)
        if fd == -ENODEV {
            throw GuestBridgeError.guestNotRunning
        }
        guard fd >= 0 else {
            throw GuestBridgeError.connectFailed(fd)
        }
        defer { _ = Darwin.close(fd) }

        var timeout = timeval(tv_sec: request.cmd == "boot_logs" ? 90 : 30, tv_usec: 0)
        _ = setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        _ = setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))

        let wire = try request.encodeLine()
        try wire.withUnsafeBytes { rawBuffer in
            guard let base = rawBuffer.baseAddress else { return }
            var totalSent = 0
            while totalSent < wire.count {
                let written = Darwin.write(fd, base.advanced(by: totalSent), wire.count - totalSent)
                if written <= 0 {
                    throw GuestBridgeError.ioFailed("write failed (errno \(errno))")
                }
                totalSent += written
            }
        }

        var responseData = Data()
        var chunk = [UInt8](repeating: 0, count: 4096)
        let maxResponseBytes = 8 * 1024 * 1024
        while responseData.count < maxResponseBytes {
            let count = Darwin.read(fd, &chunk, chunk.count)
            if count == 0 {
                break
            }
            if count < 0 {
                if errno == EINTR { continue }
                throw GuestBridgeError.ioFailed("read failed (errno \(errno))")
            }
            responseData.append(chunk, count: count)
            if chunk.prefix(count).contains(0x0A) {
                break
            }
        }

        if let newlineIndex = responseData.firstIndex(of: 0x0A) {
            responseData = responseData.prefix(upTo: newlineIndex)
        }
        guard !responseData.isEmpty else {
            throw GuestBridgeError.ioFailed("empty response from toucharium-agent")
        }
        let decoded = try GuestAgentResponse.decodeLine(responseData)
        if !decoded.ok {
            throw GuestBridgeError.remoteError(decoded.error ?? "unknown guest error")
        }
        return decoded
    }

    func ping() throws -> Bool {
        let resp = try send(.ping())
        return resp.pong == true
    }

    func fetchDiagnostics() throws -> GuestDiagnosticsSnapshot {
        let resp = try send(.diagnostics())
        guard let diag = resp.diagnostics else {
            throw GuestBridgeError.ioFailed("diagnostics payload missing")
        }
        return diag
    }

    func pullGuestClipboardToHost() async throws -> String {
        let resp = try send(.clipboardGet())
        let text = resp.text ?? ""
        await MainActor.run {
            UIPasteboard.general.string = text
        }
        return text
    }

    func pushHostClipboardToGuest() async throws -> String {
        let text = await MainActor.run {
            UIPasteboard.general.string ?? ""
        }
        _ = try send(.clipboardSet(text))
        return text
    }

    func listFiles(path: String = "/home/phablet") throws -> [GuestFileEntry] {
        let resp = try send(.listFiles(path: path))
        return resp.entries ?? []
    }

    func readFile(path: String) throws -> Data {
        let resp = try send(.readFile(path: path))
        guard let b64 = resp.contentBase64, let data = Data(base64Encoded: b64) else {
            throw GuestBridgeError.ioFailed("invalid base64 payload from guest")
        }
        return data
    }

    func writeFile(path: String, data: Data) throws -> Int64 {
        let resp = try send(.writeFile(path: path, data: data))
        return resp.bytesWritten ?? Int64(data.count)
    }

    func requestPoweroff() throws {
        _ = try send(.poweroff())
    }

    func requestReboot() throws {
        _ = try send(.reboot())
    }
}
