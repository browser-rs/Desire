import Foundation

/// 网页应用（App Mode，v0.8.0）：把一个站点装成独立窗口。
///
/// 窗口无地址栏/标签栏，使用独立 `WKWebsiteDataStore`（或共享主浏览器登录），
/// 由 Web Apps 管理器打开/卸载。v0.8.95 起可另装一个**启动台启动器**（轻量 .app，
/// 只负责用 `desire://webapp/<id>` 唤起应用窗）——仍不是独立进程。
nonisolated struct WebApp: Identifiable, Codable, Equatable {
    let id: UUID
    var name: String
    var startURL: String
    var host: String
    /// true = 与主浏览器共享 cookies/登录；false = 独立 data store。
    var shareSession: Bool
    var createdAt: Date
    /// 上次停留的页面（v0.8.1）：再次打开时回到这里。Optional + 合成 Codable
    /// = 旧文件缺键解码为 nil，不丢数据。
    var lastURL: String? = nil
    var lastVisitedAt: Date? = nil
    /// 启动台启动器路径（v0.8.95 件 2）：nil = 没装；用户删掉启动器后下次启动清空。
    var launcherPath: String? = nil
    /// 窗口大小与位置（v0.8.96 件 2）：按应用记，重开恢复；旧文件缺键 = nil。
    var windowFrame: WebAppWindowFrame? = nil
    /// PWA manifest 快照（v0.9.9 ①-1）：安装时定格，旧文件缺键 = nil。
    var manifestName: String? = nil
    var manifestScope: String? = nil
    var manifestDisplay: String? = nil
    var manifestSourceURL: String? = nil
    var themeColor: String? = nil
    var backgroundColor: String? = nil
    /// manifest 图标缓存（PNG 路径）；失败回退 favicon。
    var iconPath: String? = nil
    /// 悬浮球任意拖动后的手动次序（Optional：旧文件缺键 nil，继续按最近访问排序）。
    var manualOrder: Int? = nil

    /// 恢复地址：有 manifest scope 时按 scope（同源 + 路径）校验；否则按
    /// 本应用域名（含子域）——登录跳到第三方 OAuth 页时不要把窗口恢复到
    /// 那个一次性地址。
    var resumeURL: String? {
        guard let raw = lastURL, let url = URL(string: raw) else { return nil }
        guard isInScope(url) else { return nil }
        return raw
    }

    /// 页面是否属于本 Web App（用于 lastURL/同站导航）。
    func isInScope(_ url: URL) -> Bool {
        if let rawScope = manifestScope,
           let scope = URL(string: rawScope) {
            return WebAppManifestCore.isSameOrigin(url, scope)
                && WebAppManifestCore.path(scope: scope, contains: url)
        }
        guard let lastHost = url.host?.lowercased(), !lastHost.isEmpty else { return false }
        let scope = host.lowercased()
        return lastHost == scope || lastHost.hasSuffix("." + scope)
    }

    static func make(url: URL, name: String?, shareSession: Bool) -> WebApp? {
        guard let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty else { return nil }
        let trimmed = (name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return WebApp(id: UUID(),
                      name: trimmed.isEmpty ? host : trimmed,
                      startURL: url.absoluteString,
                      host: host,
                      shareSession: shareSession,
                      createdAt: Date())
    }

    /// 从 manifest 快照安装：start_url/scope/display/颜色/图标都来自 manifest；
    /// name 仍允许用户覆盖。
    static func make(manifest: WebAppManifestCore.Manifest,
                     pageURL: URL,
                     name: String?,
                     shareSession: Bool) -> WebApp? {
        guard let host = manifest.startURL.host, !host.isEmpty else { return nil }
        let trimmed = (name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return WebApp(id: UUID(),
                      name: trimmed.isEmpty ? manifest.name : trimmed,
                      startURL: manifest.startURL.absoluteString,
                      host: host,
                      shareSession: shareSession,
                      createdAt: Date(),
                      manifestName: manifest.name,
                      manifestScope: manifest.scope.absoluteString,
                      manifestDisplay: manifest.display,
                      manifestSourceURL: manifest.sourceURL?.absoluteString,
                      themeColor: manifest.themeColor,
                      backgroundColor: manifest.backgroundColor,
                      iconPath: nil)
    }
}

extension Notification.Name {
    /// 桥/深链请求打开某个 Web App 窗口（ContentView 持有 openWindow 环境）。
    static let openWebApp = Notification.Name("desire.webApp.open")
    /// 卸载时关闭对应窗口（WebAppWindowView 持有 dismissWindow 环境）。
    static let closeWebApp = Notification.Name("desire.webApp.close")
}

/// 冷启动时由启动器带来的"要打开哪个应用窗"（v0.8.95 件 2）：`desire://webapp/<id>`
/// 到达时主窗可能还没建，先记在这里，ContentView 就绪后消费。
@MainActor
enum WebAppLaunchRequest {
    static var pending: UUID?
}
