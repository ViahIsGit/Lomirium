// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation

/// Commands supported by `/usr/local/bin/toucharium-agent` inside the Ubuntu Touch guest
/// over `AF_VSOCK` port 5600 (line-delimited JSON).
public struct GuestAgentRequest: Codable, Sendable, Equatable {
    public let cmd: String
    public let text: String?
    public let path: String?
    public let contentBase64: String?

    enum CodingKeys: String, CodingKey {
        case cmd
        case text
        case path
        case contentBase64 = "content_base64"
    }

    public static func ping() -> GuestAgentRequest {
        GuestAgentRequest(cmd: "ping", text: nil, path: nil, contentBase64: nil)
    }

    public static func diagnostics() -> GuestAgentRequest {
        GuestAgentRequest(cmd: "diagnostics", text: nil, path: nil, contentBase64: nil)
    }

    public static func clipboardGet() -> GuestAgentRequest {
        GuestAgentRequest(cmd: "clipboard_get", text: nil, path: nil, contentBase64: nil)
    }

    public static func clipboardSet(_ text: String) -> GuestAgentRequest {
        GuestAgentRequest(cmd: "clipboard_set", text: text, path: nil, contentBase64: nil)
    }

    public static func listFiles(path: String = "/home/phablet") -> GuestAgentRequest {
        GuestAgentRequest(cmd: "list_files", text: nil, path: path, contentBase64: nil)
    }

    public static func readFile(path: String) -> GuestAgentRequest {
        GuestAgentRequest(cmd: "read_file", text: nil, path: path, contentBase64: nil)
    }

    public static func writeFile(path: String, data: Data) -> GuestAgentRequest {
        GuestAgentRequest(cmd: "write_file", text: nil, path: path, contentBase64: data.base64EncodedString())
    }

    public static func recover(_ action: String) -> GuestAgentRequest {
        GuestAgentRequest(cmd: "recover", text: action, path: nil, contentBase64: nil)
    }

    public static func bootLogs() -> GuestAgentRequest {
        GuestAgentRequest(cmd: "boot_logs", text: nil, path: nil, contentBase64: nil)
    }

    public static func poweroff() -> GuestAgentRequest {
        GuestAgentRequest(cmd: "poweroff", text: nil, path: nil, contentBase64: nil)
    }

    public static func reboot() -> GuestAgentRequest {
        GuestAgentRequest(cmd: "reboot", text: nil, path: nil, contentBase64: nil)
    }

    public func encodeLine() throws -> Data {
        var data = try JSONEncoder().encode(self)
        data.append(0x0A)
        return data
    }
}

public struct GuestFileEntry: Codable, Sendable, Equatable, Identifiable {
    public var id: String { path }
    public let name: String
    public let path: String
    public let isDir: Bool
    public let size: Int64

    enum CodingKeys: String, CodingKey {
        case name
        case path
        case isDir = "is_dir"
        case size
    }
}

public struct GuestDiagnosticsSnapshot: Codable, Sendable, Equatable {
    public let bootID: String?
    public let ipv4: [String]?
    public let kernel: String
    public let arch: String
    public let renderer: String
    public let driNodes: [String]
    public let inputDevices: [String]
    public let services: [String: String]
    public let memTotalKB: Int64?
    public let memAvailableKB: Int64?

    enum CodingKeys: String, CodingKey {
        case bootID, ipv4
        case kernel
        case arch
        case renderer
        case driNodes = "dri_nodes"
        case inputDevices = "input_devices"
        case services
        case memTotalKB = "mem_total_kb"
        case memAvailableKB = "mem_available_kb"
    }
}

public struct GuestAgentResponse: Codable, Sendable, Equatable {
    public let ok: Bool
    public let error: String?
    public let pong: Bool?
    public let agent: String?
    public let version: String?
    public let text: String?
    public let path: String?
    public let entries: [GuestFileEntry]?
    public let contentBase64: String?
    public let bytesWritten: Int64?
    public let diagnostics: GuestDiagnosticsSnapshot?

    enum CodingKeys: String, CodingKey {
        case ok
        case error
        case pong
        case agent
        case version
        case text
        case path
        case entries
        case contentBase64 = "content_base64"
        case bytesWritten = "bytes_written"
        case diagnostics
    }

    public static func decodeLine(_ data: Data) throws -> GuestAgentResponse {
        try JSONDecoder().decode(GuestAgentResponse.self, from: data)
    }
}
