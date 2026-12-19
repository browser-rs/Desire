import Combine
import Foundation
import WebKit
import os

/// 清除浏览数据服务错误码（桥与 UI 共用，与 Core/计划一致）。
nonisolated enum BrowsingDataClearFailure: String, Error, Equatable, Sendable {
    case invalidScope = "invalid-scope"
    case scopeUnavailable = "scope-unavailable"
    case nothingSelected = "nothing-selected"
    case clearBusy = "clear-busy"

    var code: String { rawValue }

    var message: String {
        switch self {
        case .invalidScope: return "invalid browsing data clear scope"
        case .scopeUnavailable: return "the selected scope is no longer available"
        case .nothingSelected: return "nothing selected to clear"
        case .clearBusy: return "a clear operation is already in progress"
        }
    }
}

/// 浏览数据作用域清理服务（v0.9.45 B-16，@MainActor）。
///
/// 解析目标在任何删除动作之前完成：不存在的 profile/container/webApp 一律
/// `scope-unavailable`，绝不回落到 `.default()`；容器/WebApp 不触碰任何历史桶；
/// WebApp 共享会话返回 `shared-session` warning；WebKit 清理 15s 超时诚实返回
/// `webDataCompleted=false`，不伪造完成。
@MainActor
final class BrowsingDataClearService: ObservableObject {
    static let shared = BrowsingDataClearService()
    static let webDataTimeout: TimeInterval = 15

    typealias Failure = BrowsingDataClearFailure

    struct Target {
        var scope: BrowsingDataClearCore.Scope
        var scopeTitle: String
        var dataStore: WKWebsiteDataStore
        var sharedSession: Bool
        var historySkipped: String?
    }

    struct Receipt: Equatable, Sendable {
        var scope: BrowsingDataClearCore.Scope
        var scopeTitle: String
        var webDataCompleted: Bool
        var webKitTypesCleared: [String]
        var historyCleared: Bool
        var historySkipped: String?
        var warnings: [String]
        var historyRemoved: Int
    }

    @Published private(set) var isClearing = false

    private init() {}

    // MARK: - Scope helpers (UI / bridge)

    static func availableScopes() -> [BrowsingDataClearCore.Scope] {
        var scopes: [BrowsingDataClearCore.Scope] = [.defaultStore]
        scopes += ProfileStore.shared.profiles.map { .profile($0.id) }
        scopes += ContainerStore.shared.containers.map { .container($0.id) }
        scopes += WebAppStore.shared.apps.map { .webApp($0.id) }
        return scopes
    }

    /// 从 Store 解析展示名；不存在的实体不回落为 Default（仅给 Picker 通用标题）。
    static func scopeTitle(for scope: BrowsingDataClearCore.Scope) -> String {
        switch scope {
        case .defaultStore:
            return String(localized: "Default")
        case .profile(let id):
            return ProfileStore.shared.profile(for: id)?.name
                ?? String(localized: "Profile")
        case .container(let id):
            return ContainerStore.shared.container(for: id)?.name
                ?? String(localized: "Container")
        case .webApp(let id):
            return WebAppStore.shared.app(id: id)?.name
                ?? String(localized: "Web App")
        }
    }

    /// 默认作用域 = 当前活动档案（若存在）否则 Default。
    static func defaultScope() -> BrowsingDataClearCore.Scope {
        defaultScope(activeProfileID: ProfileStore.shared.activeProfileID)
    }

    static func defaultScope(activeProfileID: UUID?) -> BrowsingDataClearCore.Scope {
        if let id = activeProfileID, ProfileStore.shared.profile(for: id) != nil {
            return .profile(id)
        }
        return .defaultStore
    }

    // MARK: - Resolution (fail-closed, before any mutation)

    func resolveTarget(_ scope: BrowsingDataClearCore.Scope) -> Result<Target, Failure> {
        switch scope {
        case .defaultStore:
            return .success(Target(
                scope: .defaultStore,
                scopeTitle: String(localized: "Default"),
                dataStore: WKWebsiteDataStore.default(),
                sharedSession: false,
                historySkipped: nil))
        case .profile(let id):
            guard let profile = ProfileStore.shared.profile(for: id) else {
                return .failure(.scopeUnavailable)
            }
            // 已确认 profile 存在：dataStore(for:) 不会走未知 ID 的 default 回退分支。
            let store = ProfileStore.shared.dataStore(for: id)
            return .success(Target(
                scope: scope,
                scopeTitle: profile.name,
                dataStore: store,
                sharedSession: false,
                historySkipped: nil))
        case .container(let id):
            guard ContainerStore.shared.containers.contains(where: { $0.id == id }),
                  let store = ContainerStore.shared.dataStore(for: id) else {
                return .failure(.scopeUnavailable)
            }
            return .success(Target(
                scope: scope,
                scopeTitle: ContainerStore.shared.container(for: id)?.name
                    ?? String(localized: "Container"),
                dataStore: store,
                sharedSession: false,
                historySkipped: BrowsingDataClearCore.historySkippedNotApplicable))
        case .webApp(let id):
            guard let app = WebAppStore.shared.app(id: id) else {
                return .failure(.scopeUnavailable)
            }
            // 共享会话会解析成 .default()，但先解析实体并附 warning；绝不靠 fallback。
            let store = WebAppStore.shared.dataStore(for: app)
            return .success(Target(
                scope: scope,
                scopeTitle: app.name,
                dataStore: store,
                sharedSession: app.shareSession,
                historySkipped: BrowsingDataClearCore.historySkippedNotApplicable))
        }
    }

    // MARK: - Clear

    func clear(_ request: BrowsingDataClearCore.Request,
               activeProfileID: UUID? = nil) async -> Result<Receipt, Failure> {
        guard !isClearing else { return .failure(.clearBusy) }

        let target: Target
        switch resolveTarget(request.scope) {
        case .failure(let error):
            return .failure(error)
        case .success(let value):
            target = value
        }

        let plan = BrowsingDataClearCore.classify(
            request, webAppShareSession: target.sharedSession)
        guard plan.clearsAnything else { return .failure(.nothingSelected) }

        isClearing = true
        defer { isClearing = false }

        var warnings = plan.warnings
        var webDataCompleted = true
        var webKitTypesCleared: [String] = []
        if !plan.webKitTypes.isEmpty {
            let since = request.range.since() ?? .distantPast
            let finished = await removeWebData(
                in: target.dataStore, types: Set(plan.webKitTypes),
                since: since, timeout: Self.webDataTimeout)
            webDataCompleted = finished
            if finished {
                webKitTypesCleared = plan.webKitTypes
            } else if !warnings.contains(BrowsingDataClearCore.webDataTimeoutWarning) {
                warnings.append(BrowsingDataClearCore.webDataTimeoutWarning)
                Log.app.error("privacy clear: WebKit removeData timed out after \(Int(Self.webDataTimeout), privacy: .public)s")
            }
        }

        var historyCleared = false
        var historySkipped: String?
        var historyRemoved = 0
        if request.history {
            switch plan.historyTarget {
            case .none:
                historySkipped = plan.historySkipped
                    ?? BrowsingDataClearCore.historySkippedNotApplicable
            case .defaultStore, .profile:
                let activeID = activeProfileID ?? ProfileStore.shared.activeProfileID
                let matchesActive: Bool
                switch plan.historyTarget {
                case .defaultStore:
                    matchesActive = activeID == nil
                case .profile(let id):
                    matchesActive = activeID == id
                case .none:
                    matchesActive = false
                }

                let history: HistoryStore
                if matchesActive, let live = AppState.live?.historyStore {
                    history = live
                } else {
                    history = HistoryStore()
                    if case .profile(let id) = plan.historyTarget {
                        history.applyScope(profileID: id)
                    }
                }
                let before = history.entries.count
                if let since = request.range.since() {
                    history.removeAll(after: since)
                } else {
                    history.clearAll()
                }
                historyRemoved = before - history.entries.count
                historyCleared = true
            }
        } else {
            historySkipped = nil
        }

        return .success(Receipt(
            scope: target.scope,
            scopeTitle: target.scopeTitle,
            webDataCompleted: webDataCompleted,
            webKitTypesCleared: webKitTypesCleared,
            historyCleared: historyCleared,
            historySkipped: historySkipped,
            warnings: warnings,
            historyRemoved: historyRemoved))
    }

    /// WebKit `removeData` 异步桥接 + 15s 超时：回调晚到也不会二次 resume。
    private func removeWebData(in store: WKWebsiteDataStore,
                               types: Set<String>,
                               since: Date,
                               timeout: TimeInterval) async -> Bool {
        final class Gate: @unchecked Sendable {
            private let lock = NSLock()
            private var claimed = false
            func claim() -> Bool {
                lock.lock()
                defer { lock.unlock() }
                if claimed { return false }
                claimed = true
                return true
            }
        }
        let gate = Gate()
        return await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            store.removeData(ofTypes: types, modifiedSince: since) {
                if gate.claim() {
                    continuation.resume(returning: true)
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + timeout) {
                if gate.claim() {
                    continuation.resume(returning: false)
                }
            }
        }
    }
}
