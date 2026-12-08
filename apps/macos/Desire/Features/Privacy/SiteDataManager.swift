import Foundation
import WebKit

/// 站点数据管理 2.0（v0.8.25）：按站点 × 类型查看与清除。
///
/// 为什么不用"按保留天数清理"：WebKit 的记录级删除不带修改时间，按天数只能整库清
/// （会误伤登录态）；按站点点名 + 按类型删是可行且可预期的形态。
nonisolated struct SiteDataRecord: Sendable, Equatable {
    var displayName: String
    /// 归一化短名（cookies / cache / localStorage / indexeddb / …）。
    var types: [String]
}

/// 站点数据的存储作用域（v0.9.4 件 1-1）：默认 / 档案 / 容器 / 网页应用。
/// 设置页与锁图标都按它取 store——此前一律 `.default()`，在档案/容器标签上
/// "清除本站数据"会清错库。
@MainActor
enum SiteDataScope: Hashable, Identifiable {
    case defaultStore
    case profile(UUID)
    case container(UUID)
    case webApp(UUID)

    var id: String {
        switch self {
        case .defaultStore: return "default"
        case .profile(let id): return "profile:\(id.uuidString)"
        case .container(let id): return "container:\(id.uuidString)"
        case .webApp(let id): return "webapp:\(id.uuidString)"
        }
    }

    /// 桥/偏好里的字符串形态；解析失败返回 nil。
    static func parse(_ raw: String) -> SiteDataScope? {
        let parts = raw.split(separator: ":", maxSplits: 1).map(String.init)
        guard !parts.isEmpty else { return nil }
        if parts[0] == "default" { return .defaultStore }
        guard parts.count == 2, let id = UUID(uuidString: parts[1]) else { return nil }
        switch parts[0] {
        case "profile": return .profile(id)
        case "container": return .container(id)
        case "webapp": return .webApp(id)
        default: return nil
        }
    }

    var dataStore: WKWebsiteDataStore {
        switch self {
        case .defaultStore:
            return .default()
        case .profile(let id):
            return ProfileStore.shared.dataStore(for: id)
        case .container(let id):
            return ContainerStore.shared.dataStore(for: id) ?? .default()
        case .webApp(let id):
            guard let app = WebAppStore.shared.apps.first(where: { $0.id == id }) else {
                return .default()
            }
            return WebAppStore.shared.dataStore(for: app)
        }
    }

    var title: String {
        switch self {
        case .defaultStore:
            return String(localized: "Default")
        case .profile(let id):
            return ProfileStore.shared.profiles.first(where: { $0.id == id })?.name
                ?? String(localized: "Profile deleted · Default")
        case .container(let id):
            return ContainerStore.shared.containers.first(where: { $0.id == id })?.name
                ?? String(localized: "Container deleted · Default")
        case .webApp(let id):
            return WebAppStore.shared.apps.first(where: { $0.id == id })?.name
                ?? String(localized: "Web app deleted · Default")
        }
    }

    /// 设置页的作用域列表：默认 + 所有档案/容器/网页应用。
    static func allScopes() -> [SiteDataScope] {
        var scopes: [SiteDataScope] = [.defaultStore]
        scopes += ProfileStore.shared.profiles.map { .profile($0.id) }
        scopes += ContainerStore.shared.containers.map { .container($0.id) }
        scopes += WebAppStore.shared.apps.map { .webApp($0.id) }
        return scopes
    }
}

@MainActor
enum SiteDataManager {
    static func records(in store: WKWebsiteDataStore? = nil) async -> [SiteDataRecord] {
        let store = store ?? .default()
        let all = WKWebsiteDataStore.allWebsiteDataTypes()
        let raw = await withCheckedContinuation { continuation in
            store.fetchDataRecords(ofTypes: all) { records in
                continuation.resume(returning: records)
            }
        }
        return raw.map {
            SiteDataRecord(displayName: $0.displayName,
                           types: $0.dataTypes.map(shortName).sorted())
        }
        .sorted { $0.displayName < $1.displayName }
    }

    /// 删除某站点的一类/全部数据；返回实际删除的数据类型数（0 = 没找到）。
    static func remove(_ displayName: String, types: [String]? = nil,
                       in store: WKWebsiteDataStore? = nil) async -> Int {
        let store = store ?? .default()
        let all = WKWebsiteDataStore.allWebsiteDataTypes()
        let raw = await withCheckedContinuation { continuation in
            store.fetchDataRecords(ofTypes: all) { records in
                continuation.resume(returning: records)
            }
        }
        guard let record = raw.first(where: { $0.displayName == displayName }) else { return 0 }
        let chosen: Set<String>
        if let types, !types.isEmpty {
            chosen = Set(types.compactMap(longName))
        } else {
            chosen = all
        }
        let toRemove = record.dataTypes.filter { chosen.contains($0) }
        guard !toRemove.isEmpty else { return 0 }
        await withCheckedContinuation { continuation in
            store.removeData(ofTypes: Set(toRemove), for: [record]) {
                continuation.resume()
            }
        }
        return toRemove.count
    }

    /// 清除某个 host（含子域与父域）的**全部**站点数据（v0.8.80 锁弹层的
    /// "Clear Site Data"）。返回清掉的站点记录数（0 = 没找到）。
    static func removeAll(forHost host: String,
                          in store: WKWebsiteDataStore? = nil) async -> Int {
        let store = store ?? .default()
        let all = WKWebsiteDataStore.allWebsiteDataTypes()
        let raw = await withCheckedContinuation { continuation in
            store.fetchDataRecords(ofTypes: all) { records in
                continuation.resume(returning: records)
            }
        }
        let target = host.lowercased()
        let matches = raw.filter { record in
            let name = record.displayName.lowercased()
            return name == target || name.hasSuffix("." + target) || target.hasSuffix("." + name)
        }
        guard !matches.isEmpty else { return 0 }
        await withCheckedContinuation { continuation in
            store.removeData(ofTypes: all, for: matches) {
                continuation.resume()
            }
        }
        return matches.count
    }

    // MARK: - 类型短名

    static func shortName(_ type: String) -> String {
        switch type {
        case WKWebsiteDataTypeCookies: return "cookies"
        case WKWebsiteDataTypeDiskCache: return "cache"
        case WKWebsiteDataTypeMemoryCache: return "memory-cache"
        case WKWebsiteDataTypeLocalStorage: return "localstorage"
        case WKWebsiteDataTypeSessionStorage: return "sessionstorage"
        case WKWebsiteDataTypeIndexedDBDatabases: return "indexeddb"
        case WKWebsiteDataTypeWebSQLDatabases: return "websql"
        default: return type
        }
    }

    static func longName(_ short: String) -> String? {
        switch short.lowercased() {
        case "cookies": return WKWebsiteDataTypeCookies
        case "cache": return WKWebsiteDataTypeDiskCache
        case "memory-cache": return WKWebsiteDataTypeMemoryCache
        case "localstorage": return WKWebsiteDataTypeLocalStorage
        case "sessionstorage": return WKWebsiteDataTypeSessionStorage
        case "indexeddb": return WKWebsiteDataTypeIndexedDBDatabases
        case "websql": return WKWebsiteDataTypeWebSQLDatabases
        default: return nil
        }
    }
}
