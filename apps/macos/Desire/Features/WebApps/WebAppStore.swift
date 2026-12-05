import Combine
import Foundation
import WebKit

/// Web Apps 列表 + 每个应用的独立数据仓（v0.8.0）。
///
/// 存储走 DiskStore（500ms 防抖）；`dataStore(for:)` 对独立应用用
/// `WKWebsiteDataStore(forIdentifier:)`，卸载时清空其数据。共享登录的应用
/// 复用主浏览器默认 data store。
@MainActor
final class WebAppStore: ObservableObject {
    static let shared = WebAppStore()

    @Published private(set) var apps: [WebApp] = []
    private let storageKey = "desire.webapps"
    private var dataStores: [UUID: WKWebsiteDataStore] = [:]

    private init() {
        apps = DiskStore.load([WebApp].self, key: storageKey) ?? []
    }

    @discardableResult
    func add(url: URL, name: String?, shareSession: Bool) -> WebApp? {
        guard let app = WebApp.make(url: url, name: name, shareSession: shareSession) else {
            return nil
        }
        if let existing = apps.first(where: { $0.startURL == app.startURL }) {
            return existing
        }
        apps.append(app)
        save()
        return app
    }

    func remove(_ app: WebApp) {
        if let path = app.launcherPath {
            WebAppLauncherInstaller.remove(at: URL(fileURLWithPath: path))
        }
        apps.removeAll { $0.id == app.id }
        save()
        guard !app.shareSession else { return }
        let store = dataStore(for: app)
        store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(),
                         modifiedSince: .distantPast) { [weak self] in
            Task { @MainActor in self?.dataStores.removeValue(forKey: app.id) }
        }
    }

    func dataStore(for app: WebApp) -> WKWebsiteDataStore {
        if app.shareSession { return .default() }
        if let cached = dataStores[app.id] { return cached }
        let store = WKWebsiteDataStore(forIdentifier: app.id)
        ProxyWebStores.register(store)
        dataStores[app.id] = store
        return store
    }

    func app(id: UUID) -> WebApp? {
        apps.first { $0.id == id }
    }

    /// 记录上次停留页（v0.8.1）：同域才记，避免登录跳转把一次性地址留成
    /// 恢复点。didFinish 时调用。
    func recordVisit(id: UUID, url: String?) {
        guard let url, !url.isEmpty,
              let idx = apps.firstIndex(where: { $0.id == id }) else { return }
        guard let host = URL(string: url)?.host?.lowercased(), !host.isEmpty else { return }
        let scope = apps[idx].host.lowercased()
        guard host == scope || host.hasSuffix("." + scope) else { return }
        apps[idx].lastVisitedAt = Date()
        if apps[idx].lastURL != url { apps[idx].lastURL = url }
        save()
    }

    /// 清掉恢复点（管理器「Open Start Page」用）。
    func clearLastVisit(id: UUID) {
        guard let idx = apps.firstIndex(where: { $0.id == id }) else { return }
        apps[idx].lastURL = nil
        apps[idx].lastVisitedAt = nil
        save()
    }

    /// 窗口大小位置（v0.8.96 件 2）：移动 / 缩放结束与关闭时由应用窗写回。
    func setWindowFrame(id: UUID, x: Double, y: Double, width: Double, height: Double) {
        guard let idx = apps.firstIndex(where: { $0.id == id }) else { return }
        let frame = WebAppWindowFrame(x: x, y: y, width: width, height: height)
        guard apps[idx].windowFrame != frame else { return }
        apps[idx].windowFrame = frame
        save()
    }

    private func save() {
        DiskStore.save(apps, key: storageKey)
    }

    // MARK: - 启动台启动器（v0.8.95 件 2）

    /// 启动器目录：封闭实例落 `<dataDir>/Launchers`，正常安装落 `~/Applications/Desire`。
    var launcherRoot: URL {
        URL(fileURLWithPath: WebAppLauncher.launcherRoot(
            hermeticDataDir: StorageRoot.isOverridden ? StorageRoot.directory.path : nil,
            home: NSHomeDirectory()), isDirectory: true)
    }

    func launcherURL(for app: WebApp) -> URL? {
        guard let path = app.launcherPath,
              FileManager.default.fileExists(atPath: path) else { return nil }
        return URL(fileURLWithPath: path)
    }

    /// 装一个启动器（站点图标作 .icns；取不到就用 Desire 自己的图标）。
    @discardableResult
    func installLauncher(for appID: UUID, name: String? = nil) async -> URL? {
        guard let snapshot = apps.first(where: { $0.id == appID }) else { return nil }
        let root = launcherRoot
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let icon = await FaviconStore.shared.favicon(for: snapshot.startURL)
        guard let bundle = WebAppLauncherInstaller.install(
            app: snapshot, name: name ?? snapshot.name, root: root, icon: icon,
            replacing: snapshot.launcherPath.map { URL(fileURLWithPath: $0) }) else { return nil }
        if let idx = apps.firstIndex(where: { $0.id == appID }) {
            apps[idx].launcherPath = bundle.path
            save()
        }
        return bundle
    }

    func removeLauncher(for appID: UUID) {
        guard let idx = apps.firstIndex(where: { $0.id == appID }) else { return }
        if let path = apps[idx].launcherPath {
            WebAppLauncherInstaller.remove(at: URL(fileURLWithPath: path))
        }
        apps[idx].launcherPath = nil
        save()
    }

    /// 启动时刷新：只重写**已存在**的启动器（应用搬家 / 构建路径变化）；
    /// 用户自己删掉的启动器不重建（尊重"从启动台移除"）。
    func refreshLaunchers() async {
        for snapshot in apps {
            guard let path = snapshot.launcherPath else { continue }
            let old = URL(fileURLWithPath: path)
            guard FileManager.default.fileExists(atPath: path) else {
                if let idx = apps.firstIndex(where: { $0.id == snapshot.id }) {
                    apps[idx].launcherPath = nil
                    save()
                }
                continue
            }
            let icon = await FaviconStore.shared.favicon(for: snapshot.startURL)
            let name = old.deletingPathExtension().lastPathComponent
            if let bundle = WebAppLauncherInstaller.install(
                app: snapshot, name: name, root: launcherRoot, icon: icon, replacing: old) {
                if bundle.path != path, let idx = apps.firstIndex(where: { $0.id == snapshot.id }) {
                    apps[idx].launcherPath = bundle.path
                    save()
                }
            }
        }
    }
}
