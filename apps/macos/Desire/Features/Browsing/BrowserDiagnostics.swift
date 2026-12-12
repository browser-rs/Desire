import Combine
import Foundation

/// 内容进程崩溃的持久诊断（v0.7.28）：此前只在日志里留一行、崩溃/自动重载
/// 是否发生完全不可查。这里只记**计数与最近 20 次**（URL/时间/是否自动重载），
/// 不含页面内容——设置页与桥 `/diag/browser` 共用。
///
/// v0.9.19 ①-1：记录分两类——`restoreRace`（挂起恢复后 3 秒内退出，指向恢复
/// 方式的问题）与 `crash`（其余）；被主动挂起/空白页的进程退出只计数
///（`suppressedSuspendedExits`），不进崩溃列表。
@MainActor
final class BrowserDiagnostics: ObservableObject {
    static let shared = BrowserDiagnostics()

    struct CrashRecord: Codable, Identifiable, Equatable {
        enum Kind: String, Codable {
            case crash
            /// 挂起恢复后 3 秒内退出：恢复竞态（v0.9.19 ①-1）。
            case restoreRace
        }

        var id = UUID()
        var url: String
        var at: Date
        var autoReloaded: Bool
        /// 旧记录没有这个键（Optional 解码兜底）。
        var kind: Kind? = nil
        /// 距最近一次挂起恢复的毫秒数（仅 kind == .restoreRace 时有值）。
        var sinceRestoreMs: Int? = nil
    }

    @Published private(set) var recentCrashes: [CrashRecord] = []
    @Published private(set) var totalCrashes: Int = 0
    /// 其中归为恢复竞态的数量（全部历史，不只最近 20 条）。
    @Published private(set) var restoreKills: Int = 0
    /// 主动挂起/空白页的进程退出——预期路径，不进崩溃列表，只留计数。
    @Published private(set) var suppressedSuspendedExits: Int = 0

    private static let recentKey = "diag.contentCrashes.recent"
    private static let totalKey = "diag.contentCrashes.total"
    private static let restoreKillsKey = "diag.contentCrashes.restoreKills"
    private static let suppressedKey = "diag.contentCrashes.suppressed"
    private static let cap = 20

    private init() { load() }

    func recordContentProcessCrash(url: String, autoReloaded: Bool,
                                   kind: CrashRecord.Kind = .crash,
                                   sinceRestoreMs: Int? = nil) {
        totalCrashes += 1
        if kind == .restoreRace { restoreKills += 1 }
        recentCrashes.insert(CrashRecord(url: url, at: Date(), autoReloaded: autoReloaded,
                                         kind: kind, sinceRestoreMs: sinceRestoreMs),
                             at: 0)
        if recentCrashes.count > Self.cap { recentCrashes.removeLast(recentCrashes.count - Self.cap) }
        save()
    }

    /// 主动挂起/空白页的进程退出（预期路径）：只计数。
    func recordSuppressedExit() {
        suppressedSuspendedExits += 1
        save()
    }

    func reset() {
        totalCrashes = 0
        restoreKills = 0
        suppressedSuspendedExits = 0
        recentCrashes = []
        save()
    }

    /// 桥/设置页共用的可序列化摘要。
    func summary() -> [String: Any] {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        return [
            "ok": true,
            "appVersion": version,
            "totalCrashes": totalCrashes,
            "restoreKills": restoreKills,
            "suppressedSuspendedExits": suppressedSuspendedExits,
            "byKind": ["crash": recentCrashes.filter { ($0.kind ?? .crash) == .crash }.count,
                       "restoreRace": recentCrashes.filter { $0.kind == .restoreRace }.count],
            "recent": recentCrashes.map {
                ["url": $0.url,
                 "at": $0.at.timeIntervalSince1970,
                 "autoReloaded": $0.autoReloaded,
                 "kind": ($0.kind ?? .crash).rawValue,
                 "sinceRestoreMs": $0.sinceRestoreMs ?? -1] as [String: Any]
            },
        ]
    }

    private func load() {
        totalCrashes = AppPrefs.defaults.integer(forKey: Self.totalKey)
        restoreKills = AppPrefs.defaults.integer(forKey: Self.restoreKillsKey)
        suppressedSuspendedExits = AppPrefs.defaults.integer(forKey: Self.suppressedKey)
        if let data = AppPrefs.defaults.data(forKey: Self.recentKey),
           let decoded = try? JSONDecoder().decode([CrashRecord].self, from: data) {
            recentCrashes = Array(decoded.prefix(Self.cap))
        }
    }

    private func save() {
        AppPrefs.defaults.set(totalCrashes, forKey: Self.totalKey)
        AppPrefs.defaults.set(restoreKills, forKey: Self.restoreKillsKey)
        AppPrefs.defaults.set(suppressedSuspendedExits, forKey: Self.suppressedKey)
        AppPrefs.defaults.set(try? JSONEncoder().encode(recentCrashes), forKey: Self.recentKey)
    }
}
