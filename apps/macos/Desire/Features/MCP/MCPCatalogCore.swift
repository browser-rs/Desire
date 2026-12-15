import Foundation

/// MCP 提示与资源工作台纯逻辑（v0.9.28 ②-1，Foundation-only，进 harness）：
/// 解析 prompts/list、resources/list 缓存、参数校验（必填/长度/未知忽略）、
/// prompt messages 渲染与预览截断、资源文件名清理与错误文案。
nonisolated enum MCPCatalogCore {
    static let maxArgumentCharacters = 4_000
    static let promptPreviewLimit = 20_000
    static let resourcePreviewLimit = 60_000
    static let emptyPromptText = "(empty prompt)"
    static let emptyResourceText = "(empty resource)"

    struct Argument: Equatable, Sendable {
        let name: String
        let description: String
        let required: Bool

        init(name: String, description: String = "", required: Bool = false) {
            self.name = name
            self.description = description
            self.required = required
        }
    }

    struct Prompt: Equatable, Sendable {
        let name: String
        let description: String
        let arguments: [Argument]

        init(name: String, description: String = "", arguments: [Argument] = []) {
            self.name = name
            self.description = description
            self.arguments = arguments
        }
    }

    struct Resource: Equatable, Sendable {
        let uri: String
        let name: String?
        let description: String?
        let mimeType: String?

        init(uri: String, name: String? = nil, description: String? = nil,
             mimeType: String? = nil) {
            self.uri = uri
            self.name = name
            self.description = description
            self.mimeType = mimeType
        }
    }

    struct Catalog: Equatable, Sendable {
        let prompts: [Prompt]
        let resources: [Resource]

        init(prompts: [Prompt] = [], resources: [Resource] = []) {
            self.prompts = prompts
            self.resources = resources
        }

        var isEmpty: Bool { prompts.isEmpty && resources.isEmpty }
    }

    struct PromptPreview: Equatable, Sendable {
        let text: String
        let truncated: Bool
    }

    struct ResourcePreview: Equatable, Sendable {
        let text: String
        let truncated: Bool
    }

    enum Failure: Error, Equatable, Sendable {
        case unknownServer(String)
        case unknownPrompt(String)
        case unknownResource(String)
        case missingRequiredArgument(String)
        case argumentTooLong(String)
        case transport(String)

        var message: String {
            switch self {
            case .unknownServer(let name):
                return "Error: unknown MCP server: \(name)"
            case .unknownPrompt(let name):
                return "Error: unknown MCP prompt: \(name)"
            case .unknownResource(let uri):
                return "Error: unknown MCP resource: \(uri)"
            case .missingRequiredArgument(let name):
                return "Error: missing required argument: \(name)"
            case .argumentTooLong(let name):
                return "Error: argument is too long: \(name)"
            case .transport(let detail):
                return detail.hasPrefix("Error: ") ? detail : "Error: \(detail)"
            }
        }

        var errorDescription: String? { message }
    }

    // MARK: - 校验 helper

    static func trimmedNonEmpty(_ raw: Any?) -> String? {
        guard let text = raw as? String else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// 服务名：非空且不含换行/控制字符（不要求字符集，兼容中文/连字符名）。
    static func isValidServerName(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        return !trimmed.unicodeScalars.contains { scalar in
            scalar.value < 0x20 || scalar.value == 0x7F
        }
    }

    /// URI：非空、无换行/控制字符（保留自定义 scheme 如 file:// / docs://）。
    static func isValidURI(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        return !trimmed.unicodeScalars.contains { scalar in
            scalar.value < 0x20 || scalar.value == 0x7F
        }
    }

    // MARK: - 解析与排序

    static func parsePrompt(_ raw: [String: Any]) -> Prompt? {
        guard let name = trimmedNonEmpty(raw["name"]) else { return nil }
        let description = (raw["description"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var arguments: [Argument] = []
        if let rawArguments = raw["arguments"] as? [Any] {
            for item in rawArguments {
                guard let dict = item as? [String: Any],
                      let argName = trimmedNonEmpty(dict["name"]) else { continue }
                let argDescription = (dict["description"] as? String)?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let required = (dict["required"] as? Bool) ?? false
                arguments.append(Argument(name: argName, description: argDescription,
                                          required: required))
            }
        }
        return Prompt(name: name, description: description, arguments: arguments)
    }

    static func parseResource(_ raw: [String: Any]) -> Resource? {
        guard let uri = trimmedNonEmpty(raw["uri"]) else { return nil }
        return Resource(
            uri: uri,
            name: trimmedNonEmpty(raw["name"]),
            description: trimmedNonEmpty(raw["description"]),
            mimeType: trimmedNonEmpty(raw["mimeType"])
        )
    }

    /// 解析 + 确定性排序（prompt 按 name、resource 按 uri）。
    static func parseCatalog(prompts rawPrompts: [[String: Any]],
                             resources rawResources: [[String: Any]]) -> Catalog {
        catalog(prompts: rawPrompts, resources: rawResources)
    }

    static func catalog(prompts rawPrompts: [[String: Any]],
                        resources rawResources: [[String: Any]]) -> Catalog {
        let prompts = rawPrompts.compactMap(parsePrompt).sorted { $0.name < $1.name }
        let resources = rawResources.compactMap(parseResource).sorted { $0.uri < $1.uri }
        return Catalog(prompts: prompts, resources: resources)
    }

    // MARK: - 参数校验

    /// required 缺失/空拒绝；未知参数忽略（避免服务器新增可选参数导致表单过期）；
    /// 值 trim 后最长 4,000 字符；只返回声明过的参数。
    static func validate(arguments: [String: String],
                         against declared: [Argument]) -> Result<[String: String], Failure> {
        var out: [String: String] = [:]
        for argument in declared {
            if let raw = arguments[argument.name] {
                let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                guard value.count <= maxArgumentCharacters else {
                    return .failure(.argumentTooLong(argument.name))
                }
                if argument.required && value.isEmpty {
                    return .failure(.missingRequiredArgument(argument.name))
                }
                out[argument.name] = value
            } else if argument.required {
                return .failure(.missingRequiredArgument(argument.name))
            }
        }
        return .success(out)
    }

    // MARK: - Prompt 渲染与预览

    private static func messageContentText(_ content: Any?) -> String {
        if let text = content as? String { return text }
        if let dict = content as? [String: Any] {
            if let text = dict["text"] as? String { return text }
            if let type = dict["type"] as? String, type == "image" { return "[image]" }
            if let resource = dict["resource"] as? [String: Any] {
                if let text = resource["text"] as? String { return text }
                if let blob = resource["blob"] as? String {
                    return "[binary resource, \(blob.count) base64 chars]"
                }
            }
            return ""
        }
        if let list = content as? [Any] {
            return list.map { messageContentText($0) }
                .filter { !$0.isEmpty }
                .joined(separator: "\n")
        }
        return ""
    }

    /// messages → `[role] content` 行；空 messages 显示 `(empty prompt)`。
    static func renderPromptMessages(_ messages: [[String: Any]]) -> String {
        guard !messages.isEmpty else { return emptyPromptText }
        let lines = messages.map { message -> String in
            let role = trimmedNonEmpty(message["role"]) ?? "user"
            let content = messageContentText(message["content"])
            return "[\(role)] \(content)"
        }
        let joined = lines.joined(separator: "\n")
        return joined.isEmpty ? emptyPromptText : joined
    }

    static func truncate(_ text: String, limit: Int) -> (text: String, truncated: Bool) {
        guard limit >= 0, text.count > limit else { return (text, false) }
        return (String(text.prefix(limit)), true)
    }

    static func promptPreview(messages: [[String: Any]]) -> PromptPreview {
        let (text, truncated) = truncate(renderPromptMessages(messages),
                                         limit: promptPreviewLimit)
        return PromptPreview(text: text, truncated: truncated)
    }

    static func resourcePreview(text: String) -> ResourcePreview {
        let base = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? emptyResourceText : text
        let (cut, truncated) = truncate(base, limit: resourcePreviewLimit)
        return ResourcePreview(text: cut, truncated: truncated)
    }

    // MARK: - 文件名清理

    /// 仅用于保存为用户文件：不含路径分隔/控制字符，去首尾空白与点；空/`.`/`..`
    /// 回退 `fallback`；超长截到 120 字符。
    static func sanitizedFileName(_ raw: String, fallback: String = "resource") -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return fallback }
        var out = ""
        for ch in trimmed {
            if ch == "/" || ch == "\\" || ch == ":" || ch.isNewline || ch == "\0" {
                out.append("-")
            } else {
                out.append(ch)
            }
        }
        out = out.trimmingCharacters(in: CharacterSet(charactersIn: " .\t"))
        if out.isEmpty || out == "." || out == ".." { return fallback }
        if out.count > 120 {
            out = String(out.prefix(120))
                .trimmingCharacters(in: CharacterSet(charactersIn: " .\t"))
        }
        return out.isEmpty ? fallback : out
    }

    /// 资源保存建议文件名：优先 name，其次 URI 的末段，最后回退 resource。
    static func suggestedFileName(name: String?, uri: String) -> String {
        if let name, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return sanitizedFileName(name)
        }
        if let url = URL(string: uri) {
            let last = url.lastPathComponent.trimmingCharacters(in: .whitespacesAndNewlines)
            if !last.isEmpty, last != "/" {
                return sanitizedFileName(last)
            }
        }
        return "resource"
    }
}
