import Combine
import Foundation
import WebKit

/// 退出时自动清除浏览数据（v0.9.22 ①-2）：退出时写 pending 标记并真正 removeData；
/// 正常退出路径在 `applicationShouldTerminate` 里走 terminateLater（2 秒兜底），
/// 没清完的标记留到下次启动补清。
@MainActor
final class ClearOnQuitStore: ObservableObject {
    static let shared = ClearOnQuitStore()

    @Published private(set) var scopes: [ClearOnQuitCore.Scope]

    private init() {
        let raw = AppPrefs.defaults.stringArray(forKey: ClearOnQuitCore.prefsKey) ?? []
        scopes = ClearOnQuitCore.normalized(raw)
    }

    var isEnabled: Bool { !scopes.isEmpty }
    var markerURL: URL { ClearOnQuitCore.markerURL(root: StorageRoot.directory) }
    var hasPendingMarker: Bool { FileManager.default.fileExists(atPath: markerURL.path) }

    func setScopes(_ raw: [String]) {
        scopes = ClearOnQuitCore.normalized(raw)
        AppPrefs.defaults.set(scopes.map(\.rawValue), forKey: ClearOnQuitCore.prefsKey)
    }

    func set(_ scope: ClearOnQuitCore.Scope, enabled: Bool) {
        var next = Set(scopes)
        if enabled { next.insert(scope) } else { next.remove(scope) }
        setScopes(ClearOnQuitCore.Scope.allCases.filter { next.contains($0) }.map(\.rawValue))
    }

    /// 退出/断电前写下"下次启动要清哪些"。
    @discardableResult
    func writePendingMarker() -> Bool {
        guard isEnabled else { return false }
        let marker = ClearOnQuitCore.Marker(scopes: scopes.map(\.rawValue),
                                            requestedAt: Date())
        guard let data = ClearOnQuitCore.encodeMarker(marker) else { return false }
        let dir = markerURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return (try? data.write(to: markerURL, options: .atomic)) != nil
    }

    /// 执行清除（带 2 秒兜底；超时保留标记，下次启动再试）。
    @discardableResult
    func performPendingClear() async -> Bool {
        guard let data = try? Data(contentsOf: markerURL) else { return true }
        let marker = ClearOnQuitCore.decodeMarker(data)
        let scopes = ClearOnQuitCore.normalized(marker?.scopes ?? [])
        guard !scopes.isEmpty else {
            try? FileManager.default.removeItem(at: markerURL)
            return true
        }
        let types = Self.websiteDataTypes(scopes)
        let finished = await withTaskGroup(of: Bool.self) { group in
            group.addTask { await Self.removeData(types); return true }
            group.addTask {
                try? await Task.sleep(for: .seconds(2))
                return false
            }
            let first = await group.next() ?? false
            group.cancelAll()
            return first
        }
        if finished {
            try? FileManager.default.removeItem(at: markerURL)
            return true
        }
        return false
    }

    /// 启动兜底（正常退出路径已清完则空操作）。
    func performPendingClearIfNeeded() async {
        guard hasPendingMarker else { return }
        _ = await performPendingClear()
    }

    static func websiteDataTypes(_ scopes: [ClearOnQuitCore.Scope]) -> Set<String> {
        var types = Set<String>()
        for scope in scopes {
            switch scope {
            case .cookies: types.insert(WKWebsiteDataTypeCookies)
            case .cache:
                types.insert(WKWebsiteDataTypeDiskCache)
                types.insert(WKWebsiteDataTypeMemoryCache)
            case .localStorage: types.insert(WKWebsiteDataTypeLocalStorage)
            case .indexedDB: types.insert(WKWebsiteDataTypeIndexedDBDatabases)
            case .sessionStorage: types.insert(WKWebsiteDataTypeSessionStorage)
            }
        }
        return types
    }

    private static func removeData(_ types: Set<String>) async {
        // macOS 没有 allWebsiteDataStores；默认库是主库。档案/容器的独立库
        // 不在本版范围（规划稿风险段写明）。
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            WKWebsiteDataStore.default().removeData(ofTypes: types, modifiedSince: .distantPast) {
                continuation.resume()
            }
        }
    }
}
