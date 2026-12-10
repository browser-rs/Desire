import Foundation

/// Chrome native messaging 的线协议与 host 允许列表（v0.9.14 ①-1，
/// Foundation-only）：4 字节 little-endian 长度 + UTF-8 JSON。
nonisolated enum NativeMessagingCore {
    static let maxIncomingBytes = 1 * 1024 * 1024
    static let maxOutgoingBytes = 32 * 1024 * 1024

    enum FrameError: Error, Equatable {
        case tooLarge
        case truncated
    }

    static func encode(_ payload: Data) throws -> Data {
        guard payload.count <= maxOutgoingBytes else { throw FrameError.tooLarge }
        var length = UInt32(payload.count).littleEndian
        var out = Data(bytes: &length, count: 4)
        out.append(payload)
        return out
    }

    /// 从流缓冲里取出完整消息，返回 (messages, remaining)。不完整的尾部保留。
    static func decode(_ buffer: Data) throws -> (messages: [Data], remaining: Data) {
        var messages: [Data] = []
        var offset = 0
        while buffer.count - offset >= 4 {
            let start = buffer.startIndex + offset
            let length = Int(buffer[start])
                | (Int(buffer[start + 1]) << 8)
                | (Int(buffer[start + 2]) << 16)
                | (Int(buffer[start + 3]) << 24)
            guard length <= maxIncomingBytes else { throw FrameError.tooLarge }
            guard buffer.count - offset - 4 >= length else { break }
            let payloadStart = start + 4
            messages.append(buffer[payloadStart..<(payloadStart + length)])
            offset += 4 + length
        }
        return (messages, buffer[(buffer.startIndex + offset)...])
    }

    /// host 名会变成文件名：只允许字母/数字/点/下划线/连字符。
    static func validHostName(_ name: String) -> Bool {
        guard !name.isEmpty, name.count <= 128, !name.hasPrefix(".") else { return false }
        return name.allSatisfy { ch in
            ch.isLetter || ch.isNumber || ch == "." || ch == "_" || ch == "-"
        }
    }

    static func hostAllows(manifest: HostManifest, extensionID: UUID,
                          origin: String? = nil) -> Bool {
        let id = extensionID.uuidString.lowercased()
        let allowed = manifest.allowedOrigins.contains { raw in
            let lower = raw.lowercased()
            return lower == "chrome-extension://\(id)/"
                || lower == "chrome-extension://\(id)"
        }
        guard allowed else { return false }
        if let origin, !origin.isEmpty {
            let lower = origin.lowercased()
            return lower == "chrome-extension://\(id)/"
                || lower == "chrome-extension://\(id)"
        }
        return true
    }

    struct HostManifest: Codable, Equatable, Sendable {
        var name: String
        var description: String?
        var path: String
        var type: String
        var allowedOrigins: [String]

        enum CodingKeys: String, CodingKey {
            case name, description, path, type
            case allowedOrigins = "allowed_origins"
        }
    }

    static func parseHostManifest(_ data: Data) -> HostManifest? {
        try? JSONDecoder().decode(HostManifest.self, from: data)
    }

    /// host 可执行文件校验：存在、常规文件、可执行。
    static func executableIsUsable(path: String,
                                   fileManager: FileManager = .default) -> Bool {
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: path, isDirectory: &isDirectory),
              !isDirectory.boolValue,
              fileManager.isExecutableFile(atPath: path) else { return false }
        return true
    }
}
