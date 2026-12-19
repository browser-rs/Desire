import Foundation

/// 清除浏览数据的作用域化纯逻辑（v0.9.45 B-16，Foundation-only，进 harness）。
///
/// 作用域字符串：`default` / `profile:<uuid>` / `container:<uuid>` / `webapp:<uuid>`。
/// 只做解析、校验、计划与真值表，不访问 Store/WebKit；Store 的存在性解析与
/// fail-closed 拒绝由 `BrowsingDataClearService` 在任何删除动作之前完成。
nonisolated enum BrowsingDataClearCore {
    // MARK: - Scope

    enum Scope: Hashable, Codable, Sendable {
        case defaultStore
        case profile(UUID)
        case container(UUID)
        case webApp(UUID)

        /// 规范化字符串（UUID 转大写；解析接受大小写 UUID）。
        var rawValue: String {
            switch self {
            case .defaultStore: return "default"
            case .profile(let id): return "profile:\(id.uuidString)"
            case .container(let id): return "container:\(id.uuidString)"
            case .webApp(let id): return "webapp:\(id.uuidString)"
            }
        }

        var scopeString: String { rawValue }

        /// 桥/偏好里的字符串形态；格式不合法返回 nil。
        static func parse(_ raw: String) -> Scope? {
            guard !raw.isEmpty else { return nil }
            let parts = raw.split(separator: ":", maxSplits: 1,
                                  omittingEmptySubsequences: false).map(String.init)
            if parts[0] == "default" {
                return parts.count == 1 ? .defaultStore : nil
            }
            guard parts.count == 2, !parts[1].isEmpty,
                  let id = UUID(uuidString: parts[1]) else { return nil }
            switch parts[0] {
            case "profile": return .profile(id)
            case "container": return .container(id)
            case "webapp": return .webApp(id)
            default: return nil
            }
        }

        init?(rawValue: String) {
            guard let parsed = Scope.parse(rawValue) else { return nil }
            self = parsed
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            let raw = try container.decode(String.self)
            guard let parsed = Scope.parse(raw) else {
                throw DecodingError.dataCorruptedError(
                    in: container,
                    debugDescription: "invalid browsing data clear scope")
            }
            self = parsed
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.singleValueContainer()
            try container.encode(rawValue)
        }

        /// 仅 Default 与 Profile 有独立的历史桶；容器/WebApp 没有独立历史。
        var isHistoryCapable: Bool {
            switch self {
            case .defaultStore, .profile: return true
            case .container, .webApp: return false
            }
        }

        var requiresHistorySkip: Bool { !isHistoryCapable }

        /// 不读取 Store 的通用标题；带名称的 `scopeTitle` 由 Service 解析。
        var title: String {
            switch self {
            case .defaultStore: return String(localized: "Default")
            case .profile: return String(localized: "Profile")
            case .container: return String(localized: "Container")
            case .webApp: return String(localized: "Web App")
            }
        }
    }

    // MARK: - Range

    /// 时间范围。`today` 取当前日历日零点；`lastWeek` 保留原有“过去 7 天”语义。
    /// 解析同时接受命令行/旧桥参数 `pastHour` / `pastDay` / `pastWeek`。
    enum Range: String, Codable, CaseIterable, Equatable, Sendable {
        case lastHour
        case today
        case lastWeek
        case allTime

        static func parse(_ raw: String) -> Range? {
            switch raw {
            case "lastHour", "pastHour": return .lastHour
            case "today", "pastDay": return .today
            case "lastWeek", "pastWeek": return .lastWeek
            case "allTime": return .allTime
            default: return nil
            }
        }

        init?(rawValue: String) {
            guard let parsed = Range.parse(rawValue) else { return nil }
            self = parsed
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            let raw = try container.decode(String.self)
            guard let parsed = Range.parse(raw) else {
                throw DecodingError.dataCorruptedError(
                    in: container,
                    debugDescription: "invalid browsing data clear range")
            }
            self = parsed
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.singleValueContainer()
            try container.encode(rawValue)
        }

        /// `allTime` 返回 nil（调用方映射成 `.distantPast`）。
        func since(now: Date = Date(), calendar: Calendar = .current) -> Date? {
            switch self {
            case .lastHour:
                return now.addingTimeInterval(-3_600)
            case .today:
                return calendar.startOfDay(for: now)
            case .lastWeek:
                return now.addingTimeInterval(-7 * 86_400)
            case .allTime:
                return nil
            }
        }
    }

    // MARK: - WebKit type names

    static let cookiesType = "WKWebsiteDataTypeCookies"
    static let diskCacheType = "WKWebsiteDataTypeDiskCache"
    static let memoryCacheType = "WKWebsiteDataTypeMemoryCache"
    static let localStorageType = "WKWebsiteDataTypeLocalStorage"
    static let sessionStorageType = "WKWebsiteDataTypeSessionStorage"
    static let indexedDBType = "WKWebsiteDataTypeIndexedDBDatabases"
    static let webSQLType = "WKWebsiteDataTypeWebSQLDatabases"

    // MARK: - Request / Flags

    struct Flags: Equatable, Sendable {
        var cookies: Bool
        var cache: Bool
        var storage: Bool
        var history: Bool

        init(cookies: Bool = true, cache: Bool = true,
             storage: Bool = true, history: Bool = true) {
            self.cookies = cookies
            self.cache = cache
            self.storage = storage
            self.history = history
        }
    }

    struct Request: Equatable, Sendable {
        var scope: Scope
        var cookies: Bool
        var cache: Bool
        var storage: Bool
        var history: Bool
        var range: Range

        init(scope: Scope, cookies: Bool = true, cache: Bool = true,
             storage: Bool = true, history: Bool = true,
             range: Range = .allTime) {
            self.scope = scope
            self.cookies = cookies
            self.cache = cache
            self.storage = storage
            self.history = history
            self.range = range
        }

        init(scope: Scope, flags: Flags, range: Range = .allTime) {
            self.init(scope: scope, cookies: flags.cookies, cache: flags.cache,
                      storage: flags.storage, history: flags.history, range: range)
        }

        static func empty(scope: Scope = .defaultStore,
                          range: Range = .allTime) -> Request {
            Request(scope: scope, cookies: false, cache: false,
                    storage: false, history: false, range: range)
        }

        var flags: Flags {
            Flags(cookies: cookies, cache: cache, storage: storage, history: history)
        }

        var isEmpty: Bool { !cookies && !cache && !storage && !history }
    }

    // MARK: - Plan

    enum HistoryTarget: Equatable, Sendable {
        case defaultStore
        case profile(UUID)
        case none
    }

    struct Plan: Equatable, Sendable {
        var webKitTypes: [String]
        var historyTarget: HistoryTarget
        var warnings: [String]
        var clearsAnything: Bool
        var historySkipped: String?

        init(webKitTypes: [String], historyTarget: HistoryTarget,
             warnings: [String], clearsAnything: Bool,
             historySkipped: String? = nil) {
            self.webKitTypes = webKitTypes
            self.historyTarget = historyTarget
            self.warnings = warnings
            self.clearsAnything = clearsAnything
            self.historySkipped = historySkipped
        }
    }

    static let historySkippedNotApplicable = "not-applicable"
    static let sharedSessionWarning = "shared-session"
    static let webDataTimeoutWarning = "web-data-timeout"

    /// 纯真值表：scope + 四类开关 + 是否共享会话 → 目标类型/历史目标/警告。
    /// scope 是否仍存在于 Store 由 Service 在调用前解析。
    static func classify(scope: Scope, flags: Flags, range: Range = .allTime,
                         webAppShareSession: Bool = false) -> Plan {
        var types: [String] = []
        if flags.cookies { types.append(cookiesType) }
        if flags.cache {
            types.append(diskCacheType)
            types.append(memoryCacheType)
        }
        if flags.storage {
            types.append(localStorageType)
            types.append(sessionStorageType)
            types.append(indexedDBType)
            types.append(webSQLType)
        }
        types.sort()

        var warnings: [String] = []
        if isWebApp(scope), webAppShareSession {
            warnings.append(sharedSessionWarning)
        }

        var historyTarget: HistoryTarget = .none
        var historySkipped: String?
        if flags.history {
            switch scope {
            case .defaultStore:
                historyTarget = .defaultStore
            case .profile(let id):
                historyTarget = .profile(id)
            case .container, .webApp:
                historyTarget = .none
                historySkipped = historySkippedNotApplicable
            }
        }
        let clearsAnything = !types.isEmpty || historyTarget != .none
        return Plan(webKitTypes: types, historyTarget: historyTarget,
                    warnings: warnings, clearsAnything: clearsAnything,
                    historySkipped: historySkipped)
    }

    private static func isWebApp(_ scope: Scope) -> Bool {
        if case .webApp = scope { return true }
        return false
    }

    static func classify(scope: Scope, cookies: Bool, cache: Bool,
                         storage: Bool, history: Bool,
                         range: Range = .allTime,
                         webAppShareSession: Bool = false) -> Plan {
        classify(scope: scope,
                 flags: Flags(cookies: cookies, cache: cache,
                              storage: storage, history: history),
                 range: range,
                 webAppShareSession: webAppShareSession)
    }

    static func classify(_ request: Request,
                         webAppShareSession: Bool = false) -> Plan {
        classify(scope: request.scope, flags: request.flags,
                 range: request.range, webAppShareSession: webAppShareSession)
    }
}
