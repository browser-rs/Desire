import Foundation

/// 页面快照作用域/ref 契约纯逻辑（v0.9.50 F-22，Foundation-only）。
nonisolated enum PageSnapshotContractCore {
    enum Scope: String, Equatable, Sendable {
        case document
        case viewport
        case fullPage = "full_page"
        case subtree
    }

    enum Failure: Error, Equatable, Sendable {
        case invalidScope(String)
        case invalidLimit(String)
        case staleRef(String)

        var message: String {
            switch self {
            case .invalidScope(let detail):
                return "invalid-scope (\(detail)) — use document|viewport|full_page|subtree"
            case .invalidLimit(let detail):
                return "invalid-limit (\(detail)) — maxChars 500…40000, maxElements 1…120"
            case .staleRef(let reason):
                return "stale-ref (\(reason)) — call getPageSnapshot again"
            }
        }
    }

    struct Plan: Equatable, Sendable {
        var scope: Scope
        var rootRef: String?
        var maxChars: Int
        var maxElements: Int
    }

    static let defaultMaxChars = 12000
    static let minMaxChars = 500
    static let maxMaxChars = 40000
    static let defaultMaxElements = 60
    static let minMaxElements = 1
    static let maxMaxElements = 120

    static func parseScope(_ raw: String?) -> Scope? {
        guard let raw else { return .document }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if trimmed.isEmpty { return .document }
        switch trimmed {
        case "document": return .document
        case "viewport": return .viewport
        case "full_page", "fullpage": return .fullPage
        case "subtree": return .subtree
        default: return nil
        }
    }

    static func refParts(_ token: String) -> (prefix: String, number: Int, generation: String)? {
        let parts = token.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }
        let base = String(parts[0])
        let gen = String(parts[1])
        guard let first = base.first, first == "e" || first == "f",
              let number = Int(base.dropFirst()), number > 0 else { return nil }
        guard gen.count >= 2, gen.first == "g", gen.dropFirst().allSatisfy({ $0.isNumber }) else { return nil }
        return (String(first), number, gen)
    }

    static func intArg(_ raw: Any?, defaultValue: Int, min: Int, max: Int,
                       name: String) -> Result<Int, Failure> {
        guard let raw else { return .success(defaultValue) }
        let value: Int
        if let n = raw as? Int { value = n }
        else if let d = raw as? Double, d.isFinite, d.rounded() == d { value = Int(d) }
        else if let n = raw as? NSNumber { value = n.intValue }
        else { return .failure(.invalidLimit(name)) }
        guard value >= min, value <= max else { return .failure(.invalidLimit(name)) }
        return .success(value)
    }

    static func plan(args: [String: Any]) -> Result<Plan, Failure> {
        guard let scope = parseScope(args["scope"] as? String) else {
            return .failure(.invalidScope("unknown scope"))
        }
        var rootRef: String?
        if let rawRoot = args["rootRef"] as? String, !rawRoot.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let trimmed = rawRoot.trimmingCharacters(in: .whitespacesAndNewlines)
            guard refParts(trimmed) != nil else {
                return .failure(.staleRef("legacy-ref"))
            }
            rootRef = trimmed
        }
        if scope == .subtree {
            guard let rootRef else { return .failure(.invalidScope("subtree requires rootRef")) }
            _ = rootRef
        } else if rootRef != nil {
            return .failure(.invalidScope("rootRef is only valid with scope=subtree"))
        }
        let chars: Int
        switch intArg(args["maxChars"], defaultValue: defaultMaxChars,
                      min: minMaxChars, max: maxMaxChars, name: "maxChars") {
        case .success(let value): chars = value
        case .failure(let failure): return .failure(failure)
        }
        let elements: Int
        switch intArg(args["maxElements"], defaultValue: defaultMaxElements,
                      min: minMaxElements, max: maxMaxElements, name: "maxElements") {
        case .success(let value): elements = value
        case .failure(let failure): return .failure(failure)
        }
        return .success(Plan(scope: scope, rootRef: rootRef, maxChars: chars, maxElements: elements))
    }
}
