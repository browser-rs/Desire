import AppKit
import Combine
import Foundation
import WebKit
import os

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

    private func assignNextManualOrderIfNeeded(to app: inout WebApp) {
        guard apps.contains(where: { $0.manualOrder != nil }) else { return }
        app.manualOrder = (apps.compactMap(\.manualOrder).max() ?? -1) + 1
    }

    @discardableResult
    func add(url: URL, name: String?, shareSession: Bool) -> WebApp? {
        guard var app = WebApp.make(url: url, name: name, shareSession: shareSession) else {
            return nil
        }
        if let existing = apps.first(where: { $0.startURL == app.startURL }) {
            return existing
        }
        assignNextManualOrderIfNeeded(to: &app)
        apps.append(app)
        save()
        return app
    }

    /// PWA manifest 安装：start_url/scope/display/颜色先入表，图标异步下载
    /// （失败回退 favicon，不影响安装）。同 startURL 的旧应用更新 manifest 快照。
    @discardableResult
    func add(manifest: WebAppManifestCore.Manifest, pageURL: URL,
             name: String?, shareSession: Bool) -> WebApp? {
        guard var app = WebApp.make(manifest: manifest, pageURL: pageURL,
                                    name: name, shareSession: shareSession) else {
            return nil
        }
        if let index = apps.firstIndex(where: { $0.startURL == app.startURL }) {
            let previousShare = apps[index].shareSession
            apps[index].name = app.name
            apps[index].host = app.host
            apps[index].shareSession = shareSession
            apps[index].manifestName = app.manifestName
            apps[index].manifestScope = app.manifestScope
            apps[index].manifestDisplay = app.manifestDisplay
            apps[index].manifestSourceURL = app.manifestSourceURL
            apps[index].themeColor = app.themeColor
            apps[index].backgroundColor = app.backgroundColor
            if previousShare != shareSession {
                apps[index].iconPath = nil
                dataStores.removeValue(forKey: app.id)
            }
            save()
            Task { await self.installManifestIcon(for: apps[index].id,
                                                  manifest: manifest) }
            return apps[index]
        }
        assignNextManualOrderIfNeeded(to: &app)
        apps.append(app)
        save()
        Task { await self.installManifestIcon(for: app.id, manifest: manifest) }
        return app
    }

    /// 下载 manifest 最佳图标并转 PNG；坏图/超时静默回退 favicon。
    func installManifestIcon(for appID: UUID, manifest: WebAppManifestCore.Manifest) async {
        guard let iconURL = WebAppManifestCore.bestIcon(manifest.icons) else {
            Log.app.info("webapp manifest icon: no usable icon")
            return
        }
        guard let data = await WebAppManifestService.fetchIcon(iconURL) else {
            Log.app.error("webapp manifest icon fetch failed: \(iconURL.absoluteString, privacy: .public)")
            return
        }
        // 已经是 PNG 就原样落盘（避免 1x1/特殊色彩类型的重编码失败）；
        // 其它格式再转 PNG。
        let png: Data
        if data.starts(with: [0x89, 0x50, 0x4E, 0x47]) {
            png = data
        } else {
            let bitmap: NSBitmapImageRep?
            if let direct = NSBitmapImageRep(data: data) {
                bitmap = direct
            } else if let image = WebAppManifestService.image(from: data),
                      let tiff = image.tiffRepresentation {
                bitmap = NSBitmapImageRep(data: tiff)
            } else {
                bitmap = nil
            }
            guard let bitmap,
                  let encoded = bitmap.representation(using: .png, properties: [:]) else {
                Log.app.error("webapp manifest icon decode failed: \(iconURL.absoluteString, privacy: .public)")
                return
            }
            png = encoded
        }
        let folder = StorageRoot.directory.appendingPathComponent("WebApps/icons", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let path = folder.appendingPathComponent("\(appID.uuidString).png")
        do {
            try png.write(to: path, options: .atomic)
        } catch {
            Log.app.error("webapp manifest icon write failed: \(error.localizedDescription, privacy: .public)")
            return
        }
        guard let index = apps.firstIndex(where: { $0.id == appID }) else { return }
        apps[index].iconPath = path.path
        save()
    }

    func icon(for app: WebApp) -> NSImage? {
        guard let path = app.iconPath,
              let image = NSImage(contentsOfFile: path) else { return nil }
        return image
    }

    func remove(_ app: WebApp) {
        WebAppManifestUpdateService.forget(appID: app.id)
        WebAppManifestHistoryStore.shared.removeAll(appID: app.id)
        if let path = app.launcherPath {
            WebAppLauncherInstaller.remove(at: URL(fileURLWithPath: path))
        }
        if let iconPath = app.iconPath {
            try? FileManager.default.removeItem(atPath: iconPath)
        }
        apps.removeAll { $0.id == app.id }
        if apps.contains(where: { $0.manualOrder != nil }) {
            for index in apps.indices { apps[index].manualOrder = index }
        }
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

    /// Display order: manual drag order once any Web App has been reordered,
    /// otherwise the previous recent-visit ordering.
    func orderedApps() -> [WebApp] {
        let items = apps.map { app in
            BallOpenModeCore.WebAppItem(
                id: app.id, name: app.name, host: app.host,
                isSharedSession: app.shareSession, createdAt: app.createdAt,
                lastVisitedAt: app.lastVisitedAt, manualOrder: app.manualOrder)
        }
        return BallOpenModeCore.sortedWebApps(items).compactMap { app(id: $0.id) }
    }

    /// Drag-and-drop reorder relative to a target tile; persists manual order.
    func moveWebApp(_ movingID: UUID, relativeTo targetID: UUID) {
        let ids = orderedApps().map(\.id)
        guard let reordered = BallOpenModeCore.movingWebAppIDs(ids, moving: movingID, to: targetID) else {
            return
        }
        applyWebAppOrder(reordered)
    }

    /// Apply a full explicit order; unknown ids are ignored and missing apps appended.
    func applyWebAppOrder(_ orderedIDs: [UUID]) {
        var seen = Set<UUID>()
        var ordered: [WebApp] = []
        for id in orderedIDs where seen.insert(id).inserted {
            if let found = apps.first(where: { $0.id == id }) {
                ordered.append(found)
            }
        }
        for app in apps where seen.insert(app.id).inserted {
            ordered.append(app)
        }
        guard !ordered.isEmpty else { return }
        for index in ordered.indices { ordered[index].manualOrder = index }
        guard ordered != apps else { return }
        apps = ordered
        save()
    }

    /// Edit display name and start URL of an existing Web App. Changing origin
    /// (or moving outside the manifest scope) clears manifest-derived metadata,
    /// cached icon and history; old isolated sign-in data is kept under the id.
    func editApp(id: UUID, name: String?, startURL: String) -> Result<WebApp, WebAppEditFailure> {
        guard let index = apps.firstIndex(where: { $0.id == id }) else {
            return .failure(.notFound)
        }
        let draft: WebAppEditCore.Draft
        switch WebAppEditCore.normalized(name: name ?? apps[index].name, urlString: startURL) {
        case .success(let normalized): draft = normalized
        case .failure(let failure): return .failure(failure)
        }
        guard !apps.contains(where: { $0.id != id && $0.startURL == draft.startURL }) else {
            return .failure(.duplicateURL)
        }
        let previous = apps[index]
        var updated = previous
        let resetManifest = WebAppEditCore.manifestMustReset(
            previousHost: previous.host, previousStartURL: previous.startURL,
            previousScope: previous.manifestScope, newStartURL: draft.startURL)
        updated.name = draft.name
        updated.startURL = draft.startURL
        updated.host = draft.host
        if resetManifest {
            updated.manifestName = nil
            updated.manifestScope = nil
            updated.manifestDisplay = nil
            updated.manifestSourceURL = nil
            updated.themeColor = nil
            updated.backgroundColor = nil
            updated.iconPath = nil
            WebAppManifestHistoryStore.shared.removeAll(appID: id)
        }
        if let last = updated.lastURL, let lastURL = URL(string: last),
           !updated.isInScope(lastURL) {
            updated.lastURL = nil
            updated.lastVisitedAt = nil
        }
        guard updated != previous else { return .success(previous) }
        apps[index] = updated
        save()
        if resetManifest, let oldIcon = previous.iconPath {
            try? FileManager.default.removeItem(atPath: oldIcon)
        }
        if previous.launcherPath != nil {
            Task { @MainActor [weak self] in
                _ = await self?.installLauncher(for: id)
            }
        }
        return .success(updated)
    }

    /// 记录上次停留页（v0.8.1）：同域才记，避免登录跳转把一次性地址留成
    /// 恢复点。didFinish 时调用。
    func recordVisit(id: UUID, url: String?) {
        guard let url, !url.isEmpty,
              let idx = apps.firstIndex(where: { $0.id == id }) else { return }
        guard let page = URL(string: url), apps[idx].isInScope(page) else { return }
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

    /// manifest 更新/恢复的原子字段替换（v0.9.41 B-12）：只改 manifest 派生
    /// 字段与可选图标路径，保留 id/shareSession/data store/窗口/启动器配置；
    /// 旧恢复点若已不在新 scope 内则清空。
    @discardableResult
    func applyManifestSnapshot(appID: UUID,
                               snapshot: WebAppManifestUpdateCore.Snapshot,
                               iconPath: String?) -> WebApp? {
        guard let idx = apps.firstIndex(where: { $0.id == appID }) else { return nil }
        apps[idx].name = snapshot.name
        apps[idx].startURL = snapshot.startURL
        apps[idx].host = snapshot.host
        apps[idx].manifestName = snapshot.manifestName
        apps[idx].manifestScope = snapshot.manifestScope
        apps[idx].manifestDisplay = snapshot.manifestDisplay
        apps[idx].manifestSourceURL = snapshot.manifestSourceURL
        apps[idx].themeColor = snapshot.themeColor
        apps[idx].backgroundColor = snapshot.backgroundColor
        if let iconPath { apps[idx].iconPath = iconPath }
        if let last = apps[idx].lastURL, let url = URL(string: last),
           !apps[idx].isInScope(url) {
            apps[idx].lastURL = nil
            apps[idx].lastVisitedAt = nil
        }
        DiskStore.saveWithBackup(apps, key: storageKey)
        return apps[idx]
    }

    private func save() {
        DiskStore.save(apps, key: storageKey)
    }

    /// 配置迁移包应用/撤销（v0.9.51 B-24）：一次替换全集并只保存一次，
    /// 不调用 remove()、不触碰 WebKit 数据仓/启动器文件/图标文件。
    func replaceAllForPackApply(_ next: [WebApp]) {
        apps = next
        save()
    }

    /// 测试/诊断用：仅清理迁移包服务内存态。
    func reloadFromDiskForTesting() {
        apps = DiskStore.load([WebApp].self, key: storageKey) ?? []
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
        let icon = await resolvedLauncherIcon(for: snapshot)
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

    /// 启动器图标：优先已缓存的 manifest 图标；否则尝试 favicon；若等待期间 manifest 图标
    /// 已落盘则优先用它。都拿不到时由 Installer 生成按应用区分的字母兜底图。
    private func resolvedLauncherIcon(for snapshot: WebApp) async -> NSImage? {
        if let manifestIcon = self.icon(for: snapshot) { return manifestIcon }
        let fetched = await FaviconStore.shared.favicon(for: snapshot.startURL)
        if let latest = app(id: snapshot.id), let latestIcon = self.icon(for: latest) {
            return latestIcon
        }
        return fetched
    }

    /// 启动时刷新：只重写**已存在**的启动器（应用搬家 / 构建路径变化）；
    /// 用户自己删掉的启动器不重建（尊重"从启动台移除"）。
    func refreshLaunchers() async {
        for snapshot in apps {
            // 图标缓存修复也覆盖没有安装启动器的 Web App（管理器列表同样用它）。
            await repairLowResolutionManifestIconIfNeeded(for: snapshot)
            guard let path = snapshot.launcherPath else { continue }
            let old = URL(fileURLWithPath: path)
            guard FileManager.default.fileExists(atPath: path) else {
                if let idx = apps.firstIndex(where: { $0.id == snapshot.id }) {
                    apps[idx].launcherPath = nil
                    save()
                }
                continue
            }
            let latest = apps.first(where: { $0.id == snapshot.id }) ?? snapshot
            let icon = await resolvedLauncherIcon(for: latest)
            let name = old.deletingPathExtension().lastPathComponent
            if let bundle = WebAppLauncherInstaller.install(
                app: latest, name: name, root: launcherRoot, icon: icon, replacing: old) {
                if bundle.path != path, let idx = apps.firstIndex(where: { $0.id == snapshot.id }) {
                    apps[idx].launcherPath = bundle.path
                    save()
                }
            }
        }
    }

    /// 一次性的旧图标修复：旧版 `bestIcon` 会把 manifest 里 `sizes:"any"` 的 SVG
    /// favicon 排在显式 512 PNG 前面，栅格化成 48×46 后当启动器图标放大成糊图。
    /// 启动刷新时若已缓存图标过小/缺失，重新抓 manifest 并按新规则换图标。
    private func repairLowResolutionManifestIconIfNeeded(for snapshot: WebApp) async {
        guard let pageURL = URL(string: snapshot.startURL) else { return }
        let sourceURL: URL?
        if let rawSource = snapshot.manifestSourceURL, !rawSource.isEmpty {
            guard let resolved = URL(string: rawSource, relativeTo: pageURL)?.absoluteURL,
                  WebAppManifestCore.isSameOrigin(resolved, pageURL) else { return }
            sourceURL = resolved
        } else {
            sourceURL = nil
        }
        let repairKey = "webapp.iconRepair.v2.\(snapshot.id.uuidString)"
        guard !AppPrefs.defaults.bool(forKey: repairKey) else { return }
        let needsRepair: Bool
        if let image = self.icon(for: snapshot) {
            needsRepair = Self.iconPixelSide(image) < 128
        } else {
            needsRepair = snapshot.iconPath == nil
        }
        guard needsRepair else {
            AppPrefs.defaults.set(true, forKey: repairKey)
            return
        }
        let manifest: WebAppManifestCore.Manifest?
        if let sourceURL {
            manifest = await WebAppManifestService.fetchManifest(
                at: sourceURL, pageURL: pageURL)
        } else {
            manifest = await WebAppManifestService.fetch(pageURL: pageURL, webView: nil)
        }
        guard let manifest else { return }
        AppPrefs.defaults.set(true, forKey: repairKey)
        guard let best = WebAppManifestCore.bestIcon(manifest.icons),
              best.pathExtension.lowercased() != "svg" else { return }
        await installManifestIcon(for: snapshot.id, manifest: manifest)
    }

    private static func iconPixelSide(_ image: NSImage) -> Int {
        let sides = image.representations.compactMap { rep -> Int? in
            guard rep.pixelsWide > 0, rep.pixelsHigh > 0 else { return nil }
            return max(rep.pixelsWide, rep.pixelsHigh)
        }
        if let best = sides.max() { return best }
        return Int(max(image.size.width, image.size.height))
    }
}
