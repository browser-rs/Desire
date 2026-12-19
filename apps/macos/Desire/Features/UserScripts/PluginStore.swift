import Combine
import Foundation
import WebKit

@MainActor
class PluginStore: ObservableObject {
    @Published var plugins: [Plugin] = []
    /// 工具栏角标（chrome.action.setBadgeText）：会话态，不持久化
    ///（Chrome 语义 badge 随浏览器重启清空）。
    @Published var badges: [UUID: String] = [:]
    private let saveKey = "desire.plugins"

    /// 内置「广告拦截」插件 id（v0.8.32 架构分离）：广告拦截从浏览器核心
    /// 剥离为插件——引擎（视频站 CSS/JSON 剪裁/横幅清除）只在插件启用时
    /// 注入；关掉它浏览器就是纯粹浏览器（Safari 同款行为）。
    nonisolated static let builtInAdGuardID = UUID(uuidString: "AD60A2D0-0000-4000-8000-00000000AD60")!

    /// R2 归一：background 运行时经此感知增/改/删/启停并对账
    /// （AppState 接线到 PluginBackgroundRuntime.syncAll）。
    var onPluginsChanged: (() -> Void)?

    init() {
        load()
        seedBuiltInAdGuardIfNeeded()
    }

    /// 首次启动种入内置广告拦截插件（固定 id，幂等）。用户可整只关闭/
    /// 重新启用；默认开启保持现有用户预期。
    private func seedBuiltInAdGuardIfNeeded() {
        guard !plugins.contains(where: { $0.id == Self.builtInAdGuardID }) else { return }
        let legacyEnabled = AppPrefs.defaults.object(forKey: "videoAdBlockerEnabled") as? Bool ?? true
        plugins.append(Plugin(
            id: Self.builtInAdGuardID,
            name: String(localized: "Ad Blocker (built-in)"),
            description: String(localized: "Hides video-stream ads (element CSS + player-response ad data pruning). Turning it off restores a completely vanilla browser."),
            version: "1.0",
            author: "Desire",
            urlPatterns: ["*"],
            runAt: .documentStart,
            isEnabled: legacyEnabled,
            icon: "shield.lefthalf.filled",
            sourceKind: "builtin"
        ))
        save()
    }

    /// 内置广告拦截是否启用（注入门控统一读这里）。
    var isBuiltInAdGuardEnabled: Bool {
        plugins.first(where: { $0.id == Self.builtInAdGuardID })?.isEnabled ?? false
    }

    /// webview 创建期（无 AppState 上下文）的静态读：经 AppState 全局单例；
    /// 无实例时按插件缺失处理 = 不注入（浏览器纯净优先）。
    nonisolated static var liveBuiltInAdGuardEnabled: Bool {
        // 同步 getter，调用方是 webview 创建期（主线程）；这里不能跳 Task，
        // 保留 assumeIsolated（v0.9.19 F2 逐个判断）。
        MainActor.assumeIsolated { AppState.live?.pluginStore.isBuiltInAdGuardEnabled ?? false }
    }

    /// 设置页开关同步到插件（单一真相在插件）。
    func setBuiltInAdGuardEnabled(_ enabled: Bool) {
        guard let i = plugins.firstIndex(where: { $0.id == Self.builtInAdGuardID }) else { return }
        plugins[i].isEnabled = enabled
        save()
        onPluginsChanged?()
    }

    func add(_ plugin: Plugin) {
        plugins.append(plugin)
        save()
        refreshContentScriptsInLiveWebViews()
        onPluginsChanged?()
    }

    func update(_ plugin: Plugin) {
        guard let i = plugins.firstIndex(where: { $0.id == plugin.id }) else { return }
        let wasEnabled = plugins[i].isEnabled
        var incoming = plugin
        let existingGrants = plugins[i].grantedOptionalPermissions ?? []
        let candidateGrants = plugin.grantedOptionalPermissions ?? existingGrants
        let kept = ExtensionCapabilityCore.sanitizeGranted(
            candidateGrants, optional: plugin.optionalPermissions ?? [],
            declared: plugin.permissions ?? [])
        incoming.grantedOptionalPermissions = kept.isEmpty ? nil : kept
        plugins[i] = incoming
        save()
        refreshContentScriptsInLiveWebViews()
        onPluginsChanged?()
        guard wasEnabled != incoming.isEnabled else { return }
        // DNR 规则随启停热插拔（停用=摘规则，启用=重编译挂回）——此前只有
        // 卸载才清，停用的拦截类插件继续拦请求（用户实测"勾选没作用"主诉）。
        PluginDNRStore.shared.setEnabled(pluginID: incoming.id, enabled: incoming.isEnabled)
        // 内置广告拦截：插件面板是同一状态的另一个入口（v0.8.32 单一真相
        // 在插件）——反向同步设置层（VideoAdBlocker.isEnabled/UserDefaults/
        // ContentBlocker 网络层规则此前不更新：面板勾掉后已开标签继续拦、
        // 设置页开关仍显示开）。setEnabled 内部的 setBuiltInAdGuardEnabled
        // 回写是幂等的（isEnabled 已同值 → 不再进本分支），无循环。
        if incoming.id == Self.builtInAdGuardID, let blocker = AppState.live?.videoAdBlocker {
            blocker.setEnabled(incoming.isEnabled)
        }
    }

    func grantOptionalPermissions(_ id: UUID, permissions: [String])
        -> Result<[String], ExtensionCapabilityCore.OptionalError> {
        guard let i = plugins.firstIndex(where: { $0.id == id }) else {
            return .failure(.pluginNotFound)
        }
        let result = ExtensionCapabilityCore.grant(
            optional: plugins[i].optionalPermissions ?? [],
            granted: plugins[i].grantedOptionalPermissions,
            declared: plugins[i].permissions ?? [],
            requested: permissions)
        guard case .success(let updated) = result else { return result }
        let previous = plugins[i].grantedOptionalPermissions ?? []
        plugins[i].grantedOptionalPermissions = updated.isEmpty ? nil : updated
        if previous != updated {
            save()
            onPluginsChanged?()
        }
        return .success(updated)
    }

    func revokeOptionalPermissions(_ id: UUID, permissions: [String])
        -> Result<[String], ExtensionCapabilityCore.OptionalError> {
        guard let i = plugins.firstIndex(where: { $0.id == id }) else {
            return .failure(.pluginNotFound)
        }
        let result = ExtensionCapabilityCore.revoke(
            optional: plugins[i].optionalPermissions ?? [],
            granted: plugins[i].grantedOptionalPermissions,
            declared: plugins[i].permissions ?? [],
            requested: permissions)
        guard case .success(let updated) = result else { return result }
        let previous = plugins[i].grantedOptionalPermissions ?? []
        plugins[i].grantedOptionalPermissions = updated.isEmpty ? nil : updated
        if previous != updated {
            save()
            onPluginsChanged?()
        }
        return .success(updated)
    }

    func remove(_ plugin: Plugin) {
        plugins.removeAll { $0.id == plugin.id }
        save()
        onPluginsChanged?()
        // Chrome 语义：卸载即清该插件的 storage.local 桶（0.3.3）。
        WebExtensionStore.clear(ext: plugin.id.uuidString)
        // 包资源目录一并清理（chrome.scripting files[] 的文件来源）。
        PluginResources.discard(plugin.resourcesPath)
        // DNR 规则集（动态/静态/会话）一并清理。
        PluginDNRStore.shared.removeAll(pluginID: plugin.id)
        // v0.9.43 B-14：历史随插件清理，避免不可达快照复活已卸载扩展；
        // 清理失败只记日志，不影响删除语义。
        PluginHistoryService.shared.removeAll(for: plugin.id)
    }

    /// 工具栏固定切换（0.2.17 Chrome 式扩展面板）。
    func togglePin(_ id: UUID) {
        guard let i = plugins.firstIndex(where: { $0.id == id }) else { return }
        plugins[i].pinned = !(plugins[i].isPinned)
        save()
    }

    /// 显式设定固定状态（桥用）。
    func setPinned(_ id: UUID, _ pinned: Bool) {
        guard let i = plugins.firstIndex(where: { $0.id == id }) else { return }
        plugins[i].pinned = pinned
        save()
    }

    /// 启用/停用（面板与桥共用；停用后不再自动注入，固定图标同步隐藏）。
    func setEnabled(_ id: UUID, _ enabled: Bool) {
        // 语义同 update()（桥/程序化入口）；内置广告拦截的反向同步一致。
        guard let i = plugins.firstIndex(where: { $0.id == id }) else { return }
        let wasEnabled = plugins[i].isEnabled
        plugins[i].isEnabled = enabled
        save()
        refreshContentScriptsInLiveWebViews()
        onPluginsChanged?()
        guard wasEnabled != enabled else { return }
        PluginDNRStore.shared.setEnabled(pluginID: id, enabled: enabled)
        if id == Self.builtInAdGuardID, let blocker = AppState.live?.videoAdBlocker {
            blocker.setEnabled(enabled)
        }
    }

    /// 手动运行一次（工具栏固定图标点击）：绕过 URL 匹配直接在当前页
    /// 注入（隔离世界）。返回是否确有代码执行。
    @discardableResult
    func runOnce(_ plugin: Plugin, in webView: WKWebView) -> Bool {
        guard plugin.isEnabled, !plugin.jsCode.isEmpty else { return false }
        webView.evaluateJavaScript(
            "window.__desireExtID = '\(plugin.id.uuidString)';\n" + plugin.jsCode,
            in: nil, in: WebView.pluginWorld(plugin.id), completionHandler: nil)
        return true
    }

    func matchingPlugins(for url: URL) -> [Plugin] {
        plugins.filter { p in
            guard p.isEnabled else { return false }
            let included = p.urlPatterns.isEmpty || matches(url: url, patterns: p.urlPatterns)
            let excluded = !p.excludePatterns.isEmpty && matches(url: url, patterns: p.excludePatterns)
            return included && !excluded
        }
    }

    func canAccessCookies(pluginID: UUID?, at url: URL) -> Bool {
        guard let pluginID,
              let plugin = plugins.first(where: { $0.id == pluginID && $0.isEnabled }),
              url.scheme == "http" || url.scheme == "https" else { return false }
        return matchingPlugins(for: url).contains { $0.id == plugin.id }
    }

    func injectionCode(for url: URL) -> (js: [(plugin: Plugin, code: String, runAt: RunAt)], css: [(plugin: Plugin, code: String)]) {
        // 新包（有逐块 contentScripts）走 WKUserScript 的 documentStart/End；
        // 旧包（contentScripts nil）仍走 finish 后的合并注入。
        let matched = matchingPlugins(for: url)
            .filter { ($0.contentScripts ?? []).isEmpty }
        let js = matched.filter { !$0.jsCode.isEmpty }.map { ($0, $0.jsCode, $0.runAt) }
        let css = matched.filter { !$0.cssCode.isEmpty }.map { ($0, $0.cssCode) }
        return (js, css)
    }

    private static let contentScriptKey = "desirePluginContentScriptIDs"

    /// 新包 content_scripts 的 documentStart/End 注入（v0.9.16 ①-2）。
    /// 每个块一个 WKUserScript，dispatcher 自己按 location/frame 判断；
    /// 旧包（contentScripts nil）不在这里，继续走 `inject(into:for:)`。
    func contentScriptUserScripts(for plugin: Plugin) -> [WKUserScript] {
        guard plugin.isEnabled, let blocks = plugin.contentScripts, !blocks.isEmpty,
              let resourcesPath = plugin.resourcesPath else { return [] }
        let runtime = UserScriptLoader.load("webext-api")
        let prologue = PluginI18N.prologue(resourcesPath: resourcesPath)
            + (runtime.isEmpty ? "" : runtime + "\n")
            + "window.__desireExtID = '\(plugin.id.uuidString)';\n"
            + "window.__desireURLScheme = 'desire-war';\n"
        var out: [WKUserScript] = []
        for block in blocks {
            let jsSources = block.js.compactMap {
                try? PluginResources.readTextFile(resourcesPath: resourcesPath,
                                                 relativePath: $0)
            }
            if !jsSources.isEmpty {
                let source = prologue + jsSources.map {
                    PluginContentScriptCore.dispatcherJS(script: block, source: $0)
                }.joined(separator: "\n")
                out.append(WKUserScript(
                    source: source,
                    injectionTime: block.runAt == .documentStart
                        ? .atDocumentStart : .atDocumentEnd,
                    forMainFrameOnly: false,
                    in: WebView.pluginWorld(plugin.id)))
            }
            let cssSources = block.css.compactMap {
                try? PluginResources.readTextFile(resourcesPath: resourcesPath,
                                                 relativePath: $0)
            }
            if !cssSources.isEmpty {
                let source = prologue + cssSources.map {
                    PluginContentScriptCore.styleDispatcherJS(
                        script: block, css: $0,
                        pluginID: plugin.id.uuidString)
                }.joined(separator: "\n")
                out.append(WKUserScript(
                    source: source,
                    injectionTime: block.runAt == .documentStart
                        ? .atDocumentStart : .atDocumentEnd,
                    forMainFrameOnly: false,
                    in: WebView.pluginWorld(plugin.id)))
            }
        }
        return out
    }

    func contentScriptUserScripts() -> [WKUserScript] {
        plugins.flatMap { contentScriptUserScripts(for: $0) }
    }

    /// 把尚未注册的已启用插件 content script 挂到 webview 的配置上（创建期或
    /// 新装/启用后）。同插件重复调用幂等——已注册的 id 记在 userContentController 上，
    /// 避免每轮导航重复执行内容脚本。
    func installContentScriptUserScripts(on controller: WKUserContentController) {
        var installed = (objc_getAssociatedObject(controller, Self.contentScriptKey) as? [String])
            ?? []
        for plugin in plugins where plugin.isEnabled && !(plugin.contentScripts ?? []).isEmpty {
            let key = plugin.id.uuidString
            guard !installed.contains(key) else { continue }
            let scripts = contentScriptUserScripts(for: plugin)
            guard !scripts.isEmpty else { continue }
            for script in scripts { controller.addUserScript(script) }
            installed.append(key)
        }
        objc_setAssociatedObject(controller, Self.contentScriptKey, installed,
                                 .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }

    /// 新装/启用插件后让已打开的标签在下一次导航也能执行其 content script。
    private func refreshContentScriptsInLiveWebViews() {
        for manager in TabSessionCoordinator.shared.liveManagers() {
            for tab in manager.tabs where tab.browser.hasLiveWebView {
                installContentScriptUserScripts(
                    on: tab.browser.webView.configuration.userContentController)
            }
        }
    }

    func inject(into webView: WKWebView, for url: URL, tabID: UUID? = nil) {
        let (js, css) = injectionCode(for: url)

        for (_, code) in css {
            webView.evaluateJavaScript("""
            (function() {
                var s = document.createElement('style');
                s.textContent = \(JSString.literal(code));
                document.head.appendChild(s);
            })();
            """, completionHandler: nil)
        }

        for (plugin, code, runAt) in js {
            // **WebKit 会吞掉导航收尾头 ~50ms 里新文档发出的脚本消息**
            //（2026-10-02 实测：didFinish 拍 evaluate 注入的代码，立即
            // postMessage 丢失、setTimeout(0) 也丢、50ms 起存活）——
            // document_end 包一层 60ms 延时再跑插件体，否则 runtime.sendMessage/
            // connect 的首发消息必丢。document_idle 原有 200ms 天然安全。
            let delay = runAt == .documentIdle ? 200 : (runAt == .documentEnd ? 60 : 0)
            // 前置：插件身份 + **webext-api 运行时** + **i18n 表**（_locales
            // 内联，getMessage 同步查表）。user script 是 webview 定格的——
            // 插件装在 webview 创建之后就只有这条路能保证该 world 里有
            // chrome.*（脚本自带 __desireExt 防重入，幂等）。
            let runtime = UserScriptLoader.load("webext-api")
            let prologue = PluginI18N.prologue(resourcesPath: plugin.resourcesPath)
                + (runtime.isEmpty ? "" : runtime + "\n")
                + "window.__desireExtID = '\(plugin.id.uuidString)';\n"
                + "window.__desireURLScheme = 'desire-war';\n"
            if delay > 0 {
                // ⚠️ 这里是**函数体**位置，不是字符串字面量——做过一段时间的
                // `\'` 转义会把任何含单引号的插件代码变成 SyntaxError（函数体里
                // `\'` 是非法 token，实测 BUG-2）。与 document_end 分支一样裸注入。
                // 插件跑在**每插件独立 world**：可访问 browser.* 与页面 DOM，
                // 但页面 JS 看不到插件的全局；插件之间也互相隔离。
                webView.evaluateJavaScript(
                    prologue + "setTimeout(function() { \(code) }, \(delay))",
                    in: nil, in: WebView.pluginWorld(plugin.id), completionHandler: nil)
            } else {
                webView.evaluateJavaScript(
                    prologue + code, in: nil, in: WebView.pluginWorld(plugin.id), completionHandler: nil)
            }
        }
    }

    // MARK: - URL matching (Greasemonkey-style)

    private func matches(url: URL, patterns: [String]) -> Bool {
        for pattern in patterns {
            if pattern == "*" { return true }
            if pattern == "*://*/*" { return true }
            let str = url.absoluteString
            if globMatch(str, pattern: pattern) { return true }
            // Chrome match-pattern 语法不允许带端口——带端口的 URL 也必须命中
            // 无端口 pattern（*://127.0.0.1/* 要能匹配 127.0.0.1:8877/*）。
            if let host = url.host, let port = url.port {
                let needle = "\(host):\(port)"
                if let range = str.range(of: needle) {
                    let portless = str.replacingCharacters(in: range, with: host)
                    if globMatch(portless, pattern: pattern) { return true }
                }
            }
        }
        return false
    }

    private func globMatch(_ str: String, pattern: String) -> Bool {
        let escaped = NSRegularExpression.escapedPattern(for: pattern)
        let regex = "^" + escaped
            .replacingOccurrences(of: "\\*", with: ".*")
            .replacingOccurrences(of: "\\?", with: ".")
        + "$"
        return str.range(of: regex, options: .regularExpression) != nil
    }

    // MARK: - Import / Export

    private static let pluginUTI = "me.siwi.Desire.plugin"

    func exportPlugin(_ plugin: Plugin) -> URL? {
        guard let data = try? JSONEncoder().encode(plugin) else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(plugin.name).desireplugin")
        try? data.write(to: url)
        return url
    }

    func importPlugin(from url: URL) -> Plugin? {
        guard let data = try? Data(contentsOf: url),
              let plugin = try? JSONDecoder().decode(Plugin.self, from: data) else { return nil }
        return plugin
    }

    // MARK: - Persistence

    private func load() {
        if let decoded = DiskStore.load([Plugin].self, key: saveKey) {
            plugins = decoded
            return
        }
        // One-time migration from the legacy UserDefaults blob.
        if let data = AppPrefs.defaults.data(forKey: saveKey),
           let decoded = try? JSONDecoder().decode([Plugin].self, from: data) {
            plugins = decoded
            save()
            AppPrefs.defaults.removeObject(forKey: saveKey)
        }
    }

    private func save() {
        DiskStore.save(plugins, key: saveKey)
    }
}
