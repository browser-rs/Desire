import Foundation

/// 自定义过滤列表的纯逻辑（v0.9.29 ①-1，Foundation-only，进 harness）：
/// 名称/URL/本地文件校验、ID/默认名称与安全边界。真正的拉取/编译在
/// `FilterListStore`；这里不依赖 WebKit。
nonisolated enum FilterListCore {
    static let maxNameLength = 60
    static let maxURLLength = 2_048
    static let maxLocalBytes = 5 * 1024 * 1024

    enum SourceKind: String, Codable, Sendable {
        case url
        case local
    }

    enum Failure: Error, Equatable, Sendable {
        case nameRequired
        case nameTooLong
        case invalidURL
        case urlTooLong
        case credentialsForbidden
        case fileTooLarge
        case emptyFile
        case invalidEncoding
        case htmlNotAllowed
        case invalidID

        var message: String {
            switch self {
            case .nameRequired: return "name is required"
            case .nameTooLong: return "name is too long (max \(FilterListCore.maxNameLength))"
            case .invalidURL: return "URL must be an http(s) address"
            case .urlTooLong: return "URL is too long (max \(FilterListCore.maxURLLength))"
            case .credentialsForbidden: return "URL must not include a username or password"
            case .fileTooLarge: return "file is too large (max 5 MB)"
            case .emptyFile: return "file is empty"
            case .invalidEncoding: return "could not read text encoding (expected UTF-8 or UTF-16)"
            case .htmlNotAllowed: return "this looks like an HTML page, not a filter list"
            case .invalidID: return "invalid custom list id"
            }
        }
    }

    struct CustomDefinition: Codable, Equatable, Sendable {
        var id: String
        var name: String
        var kind: SourceKind
        var url: String? = nil
        var fileName: String? = nil
    }

    struct AddResult: Equatable, Sendable {
        var created: Bool
        var id: String
        var name: String
        var kind: SourceKind
        var compiled: Bool
        var ruleCount: Int? = nil
        var error: String? = nil
    }

    static func newID() -> String {
        "custom-" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
    }

    static func isValidID(_ raw: String) -> Bool {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.hasPrefix("custom-") else { return false }
        let suffix = String(text.dropFirst("custom-".count))
        return suffix.count == 32 && suffix.allSatisfy { ch in
            ("0"..."9").contains(ch) || ("a"..."f").contains(ch)
        }
    }

    static func validateName(_ raw: String) -> Result<String, Failure> {
        let cleaned = raw.unicodeScalars.map { scalar -> Character in
            scalar.value < 0x20 || scalar.value == 0x7F ? " " : Character(String(scalar))
        }
        let collapsed = String(cleaned).split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        guard !collapsed.isEmpty else { return .failure(.nameRequired) }
        guard collapsed.count <= maxNameLength else { return .failure(.nameTooLong) }
        return .success(collapsed)
    }

    static func validateURL(_ raw: String) -> Result<URL, Failure> {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.rangeOfCharacter(from: .whitespacesAndNewlines) == nil else {
            return .failure(.invalidURL)
        }
        guard text.count <= maxURLLength else { return .failure(.urlTooLong) }
        guard let components = URLComponents(string: text),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host, !host.isEmpty,
              let url = components.url else {
            return .failure(.invalidURL)
        }
        if components.user != nil || components.password != nil {
            return .failure(.credentialsForbidden)
        }
        return .success(url)
    }

    /// 本地 ABP 文本导入：≤5MB、UTF-8/带 BOM 的 UTF-16、非空、非 HTML。
    static func validateLocalText(_ data: Data) -> Result<String, Failure> {
        guard data.count <= maxLocalBytes else { return .failure(.fileTooLarge) }
        guard !data.isEmpty else { return .failure(.emptyFile) }
        var text: String?
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
            text = String(data: data, encoding: .utf16)
        } else if data.starts(with: [0xEF, 0xBB, 0xBF]) {
            text = String(data: data.dropFirst(3), encoding: .utf8)
        } else {
            text = String(data: data, encoding: .utf8)
        }
        guard var value = text else { return .failure(.invalidEncoding) }
        if value.hasPrefix("\u{FEFF}") { value.removeFirst() }
        guard !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .failure(.emptyFile)
        }
        let head = value.prefix(2048).lowercased()
        if head.contains("<!doctype html") || head.contains("<html") {
            return .failure(.htmlNotAllowed)
        }
        return .success(value)
    }

    static func defaultName(for url: URL?) -> String {
        let raw = url?.host ?? "Custom list"
        if case .success(let name) = validateName(raw) { return name }
        return "Custom list"
    }

    static func defaultName(forFileName raw: String) -> String {
        let base = (raw as NSString).deletingPathExtension
        if case .success(let name) = validateName(base) { return name }
        return "Custom list"
    }

    /// 编译失败也不丢定义：本地原始文本先写进 `filters/custom-<id>.txt`。
    static func sanitizedFileName(_ raw: String) -> String {
        let base = (raw as NSString).lastPathComponent
        let cleaned = base.unicodeScalars.filter { scalar in
            scalar.value >= 0x20 && scalar.value != 0x7F
                && scalar.value != 0x2F && scalar.value != 0x5C
        }
        let value = String(String.UnicodeScalarView(cleaned)).trimmingCharacters(in: .whitespacesAndNewlines)
        return String((value.isEmpty ? "Local list.txt" : value).prefix(120))
    }
}
