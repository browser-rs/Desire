import Foundation

/// MCP 工具结果的内容解析（v0.8.100）：text / image / audio / resource_link /
/// resource / structuredContent。Foundation-only，进 tests/run.sh。
///
/// 图片与文本同时存在时用 `MCPRESULT:{json}` 信封返回（裸 data URI 只能承载
/// 一张图、会丢掉文字）。消息层 `decodeEnvelope` 拆成 content + imageDataURIs，
/// 模型按视觉通道收图（与截图工具同口径）。
nonisolated enum MCPContentCore {
    static let envelopePrefix = "MCPRESULT:"
    static let maxImages = 4
    /// base64 字符数上限（≈3MB 原始字节/张）。
    static let maxImageCharacters = 4 * 1024 * 1024
    static let maxStructuredCharacters = 16_384

    struct Parsed: Equatable {
        var text: String
        var images: [String] = []
    }

    static func parse(content: Any?, structured: Any? = nil) -> Parsed {
        var lines: [String] = []
        var images: [String] = []
        if let items = content as? [[String: Any]] {
            for item in items {
                switch item["type"] as? String ?? "" {
                case "text":
                    if let text = item["text"] as? String, !text.isEmpty {
                        lines.append(text)
                    }
                case "image":
                    let mime = (item["mimeType"] as? String) ?? "image/png"
                    guard let data = item["data"] as? String, !data.isEmpty else { continue }
                    if images.count >= maxImages {
                        lines.append("[image omitted: at most \(maxImages) images per result]")
                    } else if data.count > maxImageCharacters {
                        lines.append("[image omitted: too large (\(data.count) base64 chars)]")
                    } else {
                        images.append("data:\(mime);base64,\(data)")
                    }
                case "audio":
                    let mime = (item["mimeType"] as? String) ?? "audio"
                    let size = (item["data"] as? String)?.count ?? 0
                    lines.append("[audio \(mime), \(size) base64 chars — not sent to the model]")
                case "resource_link":
                    let uri = (item["uri"] as? String) ?? ""
                    let name = (item["name"] as? String) ?? ""
                    lines.append("[resource: \(name.isEmpty ? uri : name) \(uri)]")
                case "resource":
                    guard let resource = item["resource"] as? [String: Any] else { continue }
                    if let text = resource["text"] as? String {
                        lines.append(text)
                    } else if let blob = resource["blob"] as? String {
                        lines.append("[binary resource \((resource["uri"] as? String) ?? ""), \(blob.count) base64 chars]")
                    }
                default:
                    if let text = item["text"] as? String, !text.isEmpty {
                        lines.append(text)
                    }
                }
            }
        }
        if let structured, JSONSerialization.isValidJSONObject(structured),
           let data = try? JSONSerialization.data(withJSONObject: structured,
                                                  options: [.sortedKeys]),
           let json = String(data: data, encoding: .utf8) {
            lines.append("structured:\n" + String(json.prefix(maxStructuredCharacters)))
        }
        return Parsed(text: lines.joined(separator: "\n"), images: images)
    }

    static func isEnvelope(_ result: String) -> Bool {
        result.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix(envelopePrefix)
    }

    /// 无图片 → 纯文本（保持旧行为）；有图片 → 前缀 + JSON 信封。
    static func encode(_ parsed: Parsed) -> String {
        if parsed.images.isEmpty {
            let trimmed = parsed.text.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "(empty result)" : trimmed
        }
        let object: [String: Any] = ["text": parsed.text, "images": parsed.images]
        guard let data = try? JSONSerialization.data(withJSONObject: object,
                                                     options: [.sortedKeys]),
              let json = String(data: data, encoding: .utf8) else {
            return parsed.text
        }
        return envelopePrefix + json
    }

    static func decodeEnvelope(_ result: String) -> Parsed? {
        let trimmed = result.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix(envelopePrefix) else { return nil }
        let json = String(trimmed.dropFirst(envelopePrefix.count))
        guard let data = json.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let text = object["text"] as? String,
              let images = object["images"] as? [String],
              !images.isEmpty else { return nil }
        return Parsed(text: text, images: images)
    }
}
