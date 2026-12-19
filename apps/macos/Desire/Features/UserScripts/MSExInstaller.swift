import Foundation
import os

/// .msex 安装器（0.3.3）：Chrome manifest v3 的忠实子集。包结构 =
/// zip（扩展名 .msex），根目录 manifest.json + 资源文件。
///
/// 解析的字段：name / version / description / content_scripts[]
/// {matches, js[], css[], run_at} / action.default_popup。
/// js/css 文件内容**内联进 Plugin**（jsCode/cssCode）——Desire 的插件
/// 模型没有"包目录"概念，内联让单个 Plugin 即自足。popup 同理存 HTML
/// 字符串。
@MainActor
enum MSExInstaller {
    struct InstallResult {
        let plugin: Plugin
        /// 更新前捕获的旧版本历史条目（新装为 nil）。
        let historyEntryID: String?

        init(plugin: Plugin, historyEntryID: String? = nil) {
            self.plugin = plugin
            self.historyEntryID = historyEntryID
        }
    }

    /// 安装来源与完整性上下文（v0.9.7 件 ①-2）。`trustConfirmed` = 用户已在
    /// 权限确认页勾选「我信任此包」；目录/内置安装传 true。哈希变化且既无有效
    /// 签名、又未确认的更新会被拒绝。
    struct InstallSource {
        var kind: String = "local"
        var url: String?
        var expectedHash: String?
        var signatureVerified: Bool = false
        var trustConfirmed: Bool = true

        nonisolated init(kind: String = "local", url: String? = nil,
                         expectedHash: String? = nil,
                         signatureVerified: Bool = false,
                         trustConfirmed: Bool = true) {
            self.kind = kind
            self.url = url
            self.expectedHash = expectedHash
            self.signatureVerified = signatureVerified
            self.trustConfirmed = trustConfirmed
        }
    }

    /// 安装前预检结果（权限确认页用；不写库）。
    struct Inspection {
        let name: String
        let version: String
        let author: String
        let description: String
        let permissions: [String]
        let hostPermissions: [String]
        let optionalPermissions: [String]
        let summary: PluginPackageCore.Summary
        /// v0.9.36 B-06：安装前能力契约（支持/运行时强制/不支持/legacy）。
        let capability: ExtensionCapabilityCore.Assessment
        let packageHash: String
        let existingPlugin: Plugin?
        let addedPermissions: [String]
        let addedHostPermissions: [String]
        let isDirectory: Bool

        var isUpdate: Bool { existingPlugin != nil }
        var permissionsExpanded: Bool {
            !addedPermissions.isEmpty || !addedHostPermissions.isEmpty
        }
    }

    /// 解包 + 解析 + 构造 Plugin。失败抛可读错误（桥/面板直接展示）。
    static func install(from packageURL: URL, store: PluginStore,
                        source: InstallSource = InstallSource()) throws -> InstallResult {
        let packageHash = try? PluginPackageCore.sha256File(packageURL)
        let fm = FileManager.default
        let extractDir = fm.temporaryDirectory
            .appendingPathComponent("msex-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: extractDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: extractDir) }

        // ditto 通吃 zip（macOS 自带，保留权限）。沙盒已移除，可跑。
        // 带 30s 超时（v0.9.1 件 7）：坏包/卡住的 ditto 不再无限挂起。
        let output: ProcessTimeout.Output
        do {
            output = try ProcessTimeout.run(
                executable: URL(fileURLWithPath: "/usr/bin/ditto"),
                arguments: ["-x", "-k", packageURL.path, extractDir.path],
                timeout: 30)
        } catch {
            throw MSExError.unpack(error.localizedDescription)
        }
        guard output.status == 0 else {
            throw MSExError.unpack(output.stderr.suffix(200).description)
        }

        return try installManifestedPackage(
            at: extractDir, store: store, source: source,
            packageHash: packageHash, sourceURL: packageURL.path)
    }

    /// **Safari 扩展包**装载（双系统归一，2026-09-28）：`.safariextension` 目录 /
    /// 任意含 manifest.json 的目录 / zip(crx/xpi) 均可——content_scripts 形状与
    /// Chrome MV3 相同，共享同一条解析管线。background 脚本无对应概念，忽略
    /// （在描述里注明）。
    static func installSafariPackage(from url: URL, store: PluginStore,
                                     source: InstallSource = InstallSource()) throws -> InstallResult {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else {
            throw MSExError.noManifest
        }

        if isDir.boolValue {
            let hash = try? PluginPackageCore.sha256Directory(url)
            return try installManifestedPackage(
                at: url, store: store, source: source,
                packageHash: hash, sourceURL: url.path)
        }
        // zip/crx/xpi 文件 → 解包后同管线
        return try install(from: url, store: store, source: source)
    }

    /// 安装前预检（权限确认页）：解包/读 manifest/算哈希，但**不写入**。
    static func inspect(from url: URL, store: PluginStore) throws -> Inspection {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else {
            throw MSExError.noManifest
        }
        let packageHash: String
        let dir: URL
        var temp: URL?
        if isDir.boolValue {
            packageHash = try PluginPackageCore.sha256Directory(url)
            dir = url
        } else {
            packageHash = try PluginPackageCore.sha256File(url)
            let extractDir = fm.temporaryDirectory
                .appendingPathComponent("msex-inspect-\(UUID().uuidString)", isDirectory: true)
            try fm.createDirectory(at: extractDir, withIntermediateDirectories: true)
            temp = extractDir
            do {
                let output = try ProcessTimeout.run(
                    executable: URL(fileURLWithPath: "/usr/bin/ditto"),
                    arguments: ["-x", "-k", url.path, extractDir.path],
                    timeout: 30)
                guard output.status == 0 else {
                    throw MSExError.unpack(output.stderr.suffix(200).description)
                }
            } catch let error as MSExError {
                throw error
            } catch {
                throw MSExError.unpack(error.localizedDescription)
            }
            dir = extractDir
        }
        defer { if let temp { try? fm.removeItem(at: temp) } }

        let manifestURL = dir.appendingPathComponent("manifest.json")
        guard let manifestData = try? Data(contentsOf: manifestURL),
              let manifest = try? JSONSerialization.jsonObject(with: manifestData) as? [String: Any] else {
            throw MSExError.noManifest
        }
        guard let rawName = manifest["name"] as? String, !rawName.isEmpty else {
            throw MSExError.noName
        }
        let i18nTable = Self.manifestMessages(
            extractDir: dir, defaultLocale: manifest["default_locale"] as? String)
        let name = Self.substituteManifest(rawName, table: i18nTable)
        let version = manifest["version"] as? String ?? "1.0"
        let author = manifest["author"] as? String ?? ""
        let description = Self.substituteManifest(
            manifest["description"] as? String ?? "", table: i18nTable)
        let permissions = PluginPackageCore.permissions(fromManifest: manifest)
        let existing = store.plugins.first { $0.name == name }
        let existingPermissions = Set(existing?.permissions ?? [])
        let existingHosts = Set(existing?.hostPermissions ?? [])
        return Inspection(
            name: name, version: version, author: author, description: description,
            permissions: permissions.declared, hostPermissions: permissions.hosts,
            optionalPermissions: permissions.optional,
            summary: PluginPackageCore.summarize(permissions),
            capability: ExtensionCapabilityCore.assess(
                declared: permissions.declared, hosts: permissions.hosts,
                optional: permissions.optional),
            packageHash: packageHash, existingPlugin: existing,
            addedPermissions: permissions.declared.filter { !existingPermissions.contains($0) },
            addedHostPermissions: permissions.hosts.filter { !existingHosts.contains($0) },
            isDirectory: isDir.boolValue)
    }

    /// 从**已就位的包目录**解析 manifest 并构造 Plugin（zip 与目录两路共用）。
    private static func installManifestedPackage(
        at dir: URL, store: PluginStore, source: InstallSource = InstallSource(),
        packageHash: String? = nil, sourceURL: String? = nil
    ) throws -> InstallResult {
        let extractDir = dir
        let manifestURL = extractDir.appendingPathComponent("manifest.json")
        if !FileManager.default.fileExists(atPath: manifestURL.path) {
            // Safari 旧包没有 manifest.json；有 Info.plist 时走旧包映射。
            let plistURL = extractDir.appendingPathComponent("Info.plist")
            if FileManager.default.fileExists(atPath: plistURL.path) {
                return try installSafariInfoPlist(
                    at: extractDir, store: store, source: source,
                    packageHash: packageHash, sourceURL: sourceURL)
            }
            throw MSExError.noManifest
        }
        guard let manifestData = try? Data(contentsOf: manifestURL),
              let manifest = try? JSONSerialization.jsonObject(with: manifestData) as? [String: Any] else {
            throw MSExError.noManifest
        }

        guard let name = manifest["name"] as? String, !name.isEmpty else {
            throw MSExError.noName
        }
        if let expected = source.expectedHash?.lowercased(),
           let actual = packageHash?.lowercased(), expected != actual {
            throw MSExError.hashMismatch(expected: expected, actual: actual)
        }
        // manifest `__MSG_key__` 占位替换（真实扩展 name/description 全是
        // 占位，不替换装出来就是字面 "__MSG_extName__"）。表取 default_locale
        // 优先（Chrome 装载语义），fallback UI 语言/en/首个目录。
        let i18nTable = Self.manifestMessages(
            extractDir: extractDir, defaultLocale: manifest["default_locale"] as? String)
        let resolvedName = Self.substituteManifest(name, table: i18nTable)
        let version = manifest["version"] as? String ?? "1.0"
        let author = manifest["author"] as? String ?? ""
        let description = manifest["description"] as? String ?? ""
        let resolvedDescription = Self.substituteManifest(description, table: i18nTable)
        // 权限声明（v0.9.7 件 ①-2）：只记录与展示，运行边界仍由插件 world +
        // URL 匹配决定；不支持的权限由面板标出，不假装实现。
        let declaredPermissions = PluginPackageCore.permissions(fromManifest: manifest)

        // content_scripts 合并（多脚本块少见但合法）。
        var matches: [String] = []
        var jsChunks: [String] = []
        var cssChunks: [String] = []
        var runAt = RunAt.documentEnd
        if let scripts = manifest["content_scripts"] as? [[String: Any]] {
            for script in scripts {
                if let m = script["matches"] as? [String] { matches += m }
                if let js = script["js"] as? [String] {
                    for file in js {
                        if let src = try? String(contentsOf: extractDir.appendingPathComponent(file), encoding: .utf8) {
                            jsChunks.append(src)
                        }
                    }
                }
                if let css = script["css"] as? [String] {
                    for file in css {
                        if let src = try? String(contentsOf: extractDir.appendingPathComponent(file), encoding: .utf8) {
                            cssChunks.append(src)
                        }
                    }
                }
                if let ra = script["run_at"] as? String, let parsed = RunAt(rawValue: ra) {
                    runAt = parsed
                }
            }
        }

        // action.default_popup（mv3 在 action，v2 在 browser_action——都认）。
        var popupHTML: String?
        var popupBaseDir: URL?
        if let action = manifest["action"] as? [String: Any],
           let popupPath = action["default_popup"] as? String {
            let popupURL = extractDir.appendingPathComponent(popupPath)
            popupHTML = try? String(contentsOf: popupURL, encoding: .utf8)
            popupBaseDir = popupURL.deletingLastPathComponent()
        } else if let action = manifest["browser_action"] as? [String: Any],
                  let popupPath = action["default_popup"] as? String {
            let popupURL = extractDir.appendingPathComponent(popupPath)
            popupHTML = try? String(contentsOf: popupURL, encoding: .utf8)
            popupBaseDir = popupURL.deletingLastPathComponent()
        }

        // background（service_worker/scripts）内联——由
        // PluginBackgroundRuntime 以常驻 headless webview 运行
        //（contextMenus/storage/notifications/事件都可用）。
        var backgroundCode: String?
        if let background = manifest["background"] as? [String: Any] {
            if let serviceWorker = background["service_worker"] as? String {
                backgroundCode = try? String(contentsOf: extractDir.appendingPathComponent(serviceWorker), encoding: .utf8)
            } else if let scripts = background["scripts"] as? [String] {
                backgroundCode = scripts.compactMap {
                    try? String(contentsOf: extractDir.appendingPathComponent($0), encoding: .utf8)
                }.joined(separator: "\n")
            }
        }
        // DNR-only 包（广告拦截扩展典型形态：popup+规则表，无 content
        // script）合法——守卫扩到 background/静态规则。
        var dnrStaticRules: [DNRRule] = []
        if let dnr = manifest["declarative_net_request"] as? [String: Any],
           let resources = dnr["rule_resources"] as? [[String: Any]] {
            for entry in resources {
                guard (entry["enabled"] as? Bool) == true,
                      let path = entry["path"] as? String else { continue }
                if let data = try? Data(contentsOf: extractDir.appendingPathComponent(path)) {
                    let wrapped = try? JSONDecoder().decode(DNRStaticRulesFile.self, from: data)
                    let bare = try? JSONDecoder().decode([DNRRule].self, from: data)
                    dnrStaticRules += wrapped?.rules ?? bare ?? []
                }
            }
        }
        let manifestExtras = ExtensionManifestCore.parse(manifest)
        guard !jsChunks.isEmpty || !cssChunks.isEmpty || popupHTML != nil
              || backgroundCode != nil || !dnrStaticRules.isEmpty
              || manifestExtras.optionsPage != nil
              || !manifestExtras.contentScripts.isEmpty else {
            throw MSExError.noContent
        }

        // R2 归一后续（Chrome 式从文件加载）：真实扩展的 popup 都引用外部
        // css/js（如 trove-bookmark 的 ../lib/qrcode.min.js）——相对引用内联
        // 进 HTML，否则 popup 弹出来是断链的白壳。基准目录 = **popup.html 所在
        // 目录**（引用相对它解析，`../` 跳包根），不是 manifest 根。
        popupHTML = popupBaseDir.flatMap { dir in
            popupHTML.map { Self.inlinePopupResources(html: $0, baseDir: dir) }
        }
        let effectiveDescription = resolvedDescription

        // 真实图标：manifest icons{} 里最大的尺寸 → PNG 数据（工具栏渲染用；
        // 插件模型无图片文件概念，数据随 Plugin 持久化）。
        let iconPNG = Self.largestIconPNG(manifest: manifest, extractDir: extractDir)

        // popup 文档 origin：host_permissions 第一个 https/http 条目去路径。
        // Chrome 扩展页面凭 host_permissions 跨域 fetch；Desire 的 popup 用它
        // 作 loadHTMLString 的 baseURL，让 API 调用变同源（否则被 CORS 拦截，
        // 实测 trove-bookmark"登录失败: Load failed"）。
        var popupBaseOrigin: String?
        if let perms = manifest["host_permissions"] as? [String] {
            let candidate = perms.first { $0.hasPrefix("https://") } ?? perms.first { $0.hasPrefix("http://") }
            if let candidate, let url = URL(string: candidate.replacingOccurrences(of: "/*", with: "/")),
               let host = url.host {
                popupBaseOrigin = "\(url.scheme ?? "https")://\(host)\(url.port.map { ":\($0)" } ?? "")"
            }
        }

        let plugin = Plugin(
            name: name,
            description: effectiveDescription,
            version: version,
            author: author,
            urlPatterns: matches.isEmpty ? ["*"] : matches,
            runAt: runAt,
            jsCode: jsChunks.joined(separator: "\n;\n"),
            cssCode: cssChunks.joined(separator: "\n"),
            icon: "puzzlepiece",
            popupHTML: popupHTML,
            iconPNG: iconPNG,
            popupBaseOrigin: popupBaseOrigin,
            backgroundCode: backgroundCode,
            optionsPage: manifestExtras.optionsPage,
            optionsOpenInTab: manifestExtras.optionsUI?.openInTab,
            webAccessibleResources: manifestExtras.webAccessibleResources.isEmpty
                ? nil : manifestExtras.webAccessibleResources,
            contentScripts: manifestExtras.contentScripts.isEmpty
                ? nil : manifestExtras.contentScripts,
            permissions: declaredPermissions.declared,
            hostPermissions: declaredPermissions.hosts,
            optionalPermissions: declaredPermissions.optional,
            commands: manifestExtras.commands.isEmpty ? nil : manifestExtras.commands,
            packageHash: packageHash,
            signatureVerified: source.signatureVerified,
            sourceKind: source.kind,
            sourceURL: sourceURL ?? source.url
        )
        // 同名重装 = 更新（替换旧条目；沿用旧 id —— storage 按 id
        // 命名空间，换 id 会孤儿化已存数据）。
        var resultPlugin = plugin
        var historyEntryID: String?
        if let existing = store.plugins.first(where: { $0.name == resolvedName }) {
            // 包内容变了、又没有有效签名、用户也没在确认页勾选信任 → 拒绝更新。
            // 旧条目没有哈希（本版之前装的）不在此列，避免升级即锁死。
            if let oldHash = existing.packageHash, let newHash = packageHash,
               oldHash.lowercased() != newHash.lowercased(),
               !source.signatureVerified, !source.trustConfirmed {
                throw MSExError.updateRequiresConfirmation
            }
            // v0.9.43 B-14：覆盖资源/插件前先捕获旧版本；失败中止覆盖，旧
            // 插件与旧资源目录保持原样。
            switch PluginHistoryService.shared.capture(plugin: existing, reason: .update) {
            case .success(let entryID):
                historyEntryID = entryID
            case .failure:
                throw MSExError.historyWriteFailed
            }
            // 包资源目录随 uuid 复用——importPackage 校验大小后临时目录原子替换。
            let resourcesPath = try? PluginResources.importPackage(
                from: extractDir, pluginID: existing.id)
            let mergedIconPNG: Data? = iconPNG ?? existing.iconPNG
            let mergedPopupOrigin: String? = popupBaseOrigin ?? existing.popupBaseOrigin
            let mergedBackground: String? = backgroundCode ?? existing.backgroundCode
            let mergedResources: String? = resourcesPath ?? existing.resourcesPath
            let mergedHash: String? = packageHash ?? existing.packageHash
            let mergedSourceURL: String? = sourceURL ?? source.url ?? existing.sourceURL
            let updated = Plugin(
                id: existing.id, name: resolvedName, description: plugin.description,
                version: plugin.version, author: plugin.author,
                urlPatterns: plugin.urlPatterns, excludePatterns: plugin.excludePatterns,
                runAt: plugin.runAt, jsCode: plugin.jsCode, cssCode: plugin.cssCode,
                isEnabled: existing.isEnabled, createdAt: existing.createdAt,
                pinned: existing.pinned, icon: plugin.icon, popupHTML: plugin.popupHTML,
                iconPNG: mergedIconPNG,
                popupBaseOrigin: mergedPopupOrigin,
                backgroundCode: mergedBackground,
                resourcesPath: mergedResources,
                optionsPage: plugin.optionsPage,
                optionsOpenInTab: plugin.optionsOpenInTab,
                webAccessibleResources: plugin.webAccessibleResources,
                contentScripts: plugin.contentScripts,
                permissions: plugin.permissions,
                hostPermissions: plugin.hostPermissions,
                optionalPermissions: plugin.optionalPermissions,
                grantedOptionalPermissions: existing.grantedOptionalPermissions,
                packageHash: mergedHash,
                signatureVerified: source.signatureVerified,
                sourceKind: source.kind,
                sourceURL: mergedSourceURL)
            store.update(updated)
            resultPlugin = updated
        } else {
            var newPlugin = plugin
            // 包目录整包拷入资源区：chrome.scripting files[] / runtime.getURL
            // 的文件来源（拷贝失败不拦安装——内联 jsCode 已可用，files[] 再报错）。
            newPlugin.resourcesPath = try? PluginResources.importPackage(
                from: extractDir, pluginID: plugin.id)
            newPlugin.name = resolvedName
            store.add(newPlugin)
            resultPlugin = newPlugin
        }
        Log.userScripts.info("msex installed: \(resolvedName, privacy: .public) v\(version, privacy: .public)")
        if !dnrStaticRules.isEmpty {
            PluginDNRStore.shared.setStaticRules(pluginID: resultPlugin.id, rules: dnrStaticRules)
        }
        // **返回实际入库的插件**（更新分支 id = 旧条目）——此前返回新构造
        // 对象，同名重装时桥/调用方拿到的是从未入库的 id（实测 E2E 探针
        // 全打空）。
        return InstallResult(plugin: resultPlugin, historyEntryID: historyEntryID)
    }

    // MARK: - manifest i18n（__MSG_key__）

    /// 读 default_locale（fallback UI 语言/en/首个目录）的 messages 表。
    private static func manifestMessages(extractDir: URL, defaultLocale: String?) -> [String: String] {
        let localesDir = extractDir.appendingPathComponent("_locales", isDirectory: true)
        var order: [String] = []
        if let dl = defaultLocale { order.append(dl.lowercased()) }
        if let first = Locale.preferredLanguages.first {
            order.append(String(first.split(separator: "-").first ?? "").lowercased())
        }
        order.append("en")
        let dirNames = ((try? FileManager.default.contentsOfDirectory(atPath: localesDir.path)) ?? [])
            .map { $0.lowercased() }
        for name in dirNames where !order.contains(name) { order.append(name) }
        for candidate in order {
            let file = localesDir
                .appendingPathComponent(candidate, isDirectory: true)
                .appendingPathComponent("messages.json")
            if let data = try? Data(contentsOf: file),
               let decoded = try? JSONDecoder().decode([String: PluginI18N.MessageEntry].self, from: data) {
                return decoded.mapValues(\.message)
            }
        }
        return [:]
    }

    /// `__MSG_key__` → 表内文案；非占位或缺键原样返回。
    static func substituteManifest(_ raw: String, table: [String: String]) -> String {
        guard raw.hasPrefix("__MSG_"), raw.hasSuffix("__"), raw.count > 8 else { return raw }
        let key = String(raw.dropFirst("__MSG_".count).dropLast("__".count))
        return table[key] ?? raw
    }

    // MARK: - 图标

    /// manifest icons{} 里最大的尺寸 → PNG 数据。解析失败静默返回 nil
    ///（工具栏回退 SF Symbol）。
    private static func largestIconPNG(manifest: [String: Any], extractDir: URL) -> Data? {
        guard let icons = manifest["icons"] as? [String: String], !icons.isEmpty else { return nil }
        let best = icons
            .compactMap { (size, path) -> (Int, String)? in
                guard let n = Int(size) else { return nil }
                return (n, path)
            }
            .max(by: { $0.0 < $1.0 })?
            .1
        guard let best else { return nil }
        return try? Data(contentsOf: extractDir.appendingPathComponent(best))
    }

    // MARK: - popup 资源内联

    /// 把 popup HTML 里的相对引用资源内联：`<link rel=stylesheet href>` →
    /// `<style>`、`<script src>` → `<script>`。路径相对 popup HTML 所在目录
    /// 解析（`../` 自然支持）；绝对 http(s)/data 引用保持原样（无法内联）。
    /// 最多 3 轮——内联内容自身再引用更深资源极少见，封顶防失控。
    ///
    /// regex 用**原始字符串**（`#"..."#`）——普通字符串里 `\\b`/`\\s` 的双重
    /// 转义是这段代码第一次落盘就坏掉的直接原因。
    static func inlinePopupResources(html: String, baseDir: URL) -> String {
        var out = html
        for _ in 0..<3 {
            var changed = false

            // <script src="X"></script>（属性顺序：src 可能不在最后，按 tag 抓）
            let scriptRegex = try? NSRegularExpression(
                pattern: #"<script\b[^>]*\bsrc\s*=\s*["']([^"']+)["'][^>]*>\s*</script>"#,
                options: [.caseInsensitive])
            if let scriptRegex {
                var result = ""
                var last = out.startIndex
                let ns = out as NSString
                scriptRegex.enumerateMatches(in: out, range: NSRange(location: 0, length: ns.length)) { match, _, _ in
                    guard let match, let range = Range(match.range, in: out),
                          let srcRange = Range(match.range(at: 1), in: out) else { return }
                    let src = String(out[srcRange])
                    if src.lowercased().hasPrefix("http://") || src.lowercased().hasPrefix("https://")
                        || src.lowercased().hasPrefix("data:") {
                        return // 保持原样
                    }
                    let fileURL = baseDir.appendingPathComponent(src)
                    guard let code = try? String(contentsOf: fileURL, encoding: .utf8) else { return }
                    // 内联的 JS 里若含 </script> 会截断 HTML——转义
                    let safe = code.replacingOccurrences(of: "</script", with: #"<\/script"#)
                    result += out[last..<range.lowerBound]
                    result += "<script>\(safe)</script>"
                    last = range.upperBound
                    changed = true
                }
                result += out[last...]
                out = result
            }

            // <link ... rel="stylesheet" ... href="X">（属性顺序不定，按 tag 解析）
            let linkRegex = try? NSRegularExpression(
                pattern: #"<link\b[^>]*>"#,
                options: [.caseInsensitive])
            if let linkRegex {
                var result = ""
                var last = out.startIndex
                let ns = out as NSString
                linkRegex.enumerateMatches(in: out, range: NSRange(location: 0, length: ns.length)) { match, _, _ in
                    guard let match, let range = Range(match.range, in: out) else { return }
                    let tag = String(out[range])
                    guard tag.lowercased().contains("stylesheet"),
                          let href = Self.attribute("href", from: tag),
                          !href.lowercased().hasPrefix("http://"),
                          !href.lowercased().hasPrefix("https://"),
                          !href.lowercased().hasPrefix("data:") else { return }
                    let fileURL = baseDir.appendingPathComponent(href)
                    guard let css = try? String(contentsOf: fileURL, encoding: .utf8) else { return }
                    result += out[last..<range.lowerBound]
                    result += "<style>\(css)</style>"
                    last = range.upperBound
                    changed = true
                }
                result += out[last...]
                out = result
            }

            if !changed { break }
        }
        return out
    }

    /// 从 HTML 标签文本里取属性值（双/单引号皆可）。
    private static func attribute(_ name: String, from tag: String) -> String? {
        guard let regex = try? NSRegularExpression(
            pattern: #"\#(name)\s*=\s*["']?([^"' >]+)"#,
            options: [.caseInsensitive]) else { return nil }
        let ns = tag as NSString
        // 捕获组只有 1 个（\#(name) 是字面插值不是组）——读 range(at: 2) 会
        // NSException（harness 对真实扩展首跑即崩，已实证）。
        guard let match = regex.firstMatch(in: tag, range: NSRange(location: 0, length: ns.length)),
              match.range(at: 1).location != NSNotFound,
              let range = Range(match.range(at: 1), in: tag) else { return nil }
        return String(tag[range])
    }

    /// Safari `.safariextension`（只有 Info.plist）→ Plugin（v0.9.16 ①-1）。
    private static func installSafariInfoPlist(
        at dir: URL, store: PluginStore, source: InstallSource,
        packageHash: String?, sourceURL: String?
    ) throws -> InstallResult {
        let plistURL = dir.appendingPathComponent("Info.plist")
        guard let data = try? Data(contentsOf: plistURL),
              let pkg = SafariExtensionCore.parse(infoPlist: data) else {
            throw MSExError.noManifest
        }
        var blocks: [ExtensionManifestCore.ContentScript] = []
        var allJS: [String] = []
        var allCSS: [String] = []
        for script in pkg.scripts {
            let sourceText = (try? String(
                contentsOf: dir.appendingPathComponent(script.path),
                encoding: .utf8)) ?? ""
            if !sourceText.isEmpty { allJS.append(sourceText) }
            let matches = script.matches.filter { !$0.isEmpty }
            blocks.append(ExtensionManifestCore.ContentScript(
                matches: matches.isEmpty ? ["*"] : matches,
                excludeMatches: script.excludeMatches,
                runAt: script.runAt == .documentStart ? .documentStart : .documentEnd,
                allFrames: false,
                js: [script.path], css: []))
        }
        for style in pkg.styles {
            if let text = try? String(contentsOf: dir.appendingPathComponent(style),
                                      encoding: .utf8) {
                allCSS.append(text)
                blocks.append(ExtensionManifestCore.ContentScript(
                    matches: ["*"], excludeMatches: [], runAt: .documentEnd,
                    allFrames: false, js: [], css: [style]))
            }
        }
        guard !blocks.isEmpty || pkg.popupPath != nil else {
            throw MSExError.noContent
        }
        var popupHTML: String?
        if let popup = pkg.popupPath {
            let url = dir.appendingPathComponent(popup)
            popupHTML = (try? String(contentsOf: url, encoding: .utf8)).map {
                Self.inlinePopupResources(html: $0,
                                          baseDir: url.deletingLastPathComponent())
            }
        }
        var iconPNG: Data?
        if let icon = pkg.iconPath,
           icon.lowercased().hasSuffix(".png") {
            iconPNG = try? Data(contentsOf: dir.appendingPathComponent(icon))
        }
        let firstMatches = blocks.first?.matches ?? ["*"]
        let firstRunAt: RunAt = blocks.first?.runAt == .documentStart
            ? .documentStart : .documentEnd
        let base = Plugin(
            name: pkg.name,
            description: pkg.description,
            version: pkg.version,
            author: pkg.author,
            urlPatterns: firstMatches,
            runAt: firstRunAt,
            jsCode: allJS.joined(separator: "\n;\n"),
            cssCode: allCSS.joined(separator: "\n"),
            popupHTML: popupHTML,
            iconPNG: iconPNG,
            contentScripts: blocks,
            packageHash: packageHash,
            signatureVerified: source.signatureVerified,
            sourceKind: source.kind,
            sourceURL: sourceURL ?? source.url)
        var result = base
        var historyEntryID: String?
        if let existing = store.plugins.first(where: { $0.name == pkg.name }) {
            // v0.9.43 B-14：Safari 扩展包更新同一捕获点；失败抛
            // history-write-failed，旧插件/资源不变。
            switch PluginHistoryService.shared.capture(plugin: existing, reason: .update) {
            case .success(let entryID):
                historyEntryID = entryID
            case .failure:
                throw MSExError.historyWriteFailed
            }
            let resourcesPath = try? PluginResources.importPackage(
                from: dir, pluginID: existing.id)
            let mergedIconPNG: Data? = iconPNG ?? existing.iconPNG
            let mergedResources: String? = resourcesPath ?? existing.resourcesPath
            let mergedHash: String? = packageHash ?? existing.packageHash
            let mergedSourceURL: String? = sourceURL ?? source.url ?? existing.sourceURL
            let updated = Plugin(
                id: existing.id, name: base.name, description: base.description,
                version: base.version, author: base.author,
                urlPatterns: base.urlPatterns, excludePatterns: base.excludePatterns,
                runAt: base.runAt, jsCode: base.jsCode, cssCode: base.cssCode,
                isEnabled: existing.isEnabled, createdAt: existing.createdAt,
                pinned: existing.pinned, icon: base.icon,
                popupHTML: base.popupHTML, iconPNG: mergedIconPNG,
                popupBaseOrigin: existing.popupBaseOrigin,
                backgroundCode: existing.backgroundCode,
                resourcesPath: mergedResources,
                optionsPage: nil, optionsOpenInTab: nil,
                webAccessibleResources: nil,
                contentScripts: base.contentScripts,
                permissions: existing.permissions,
                hostPermissions: existing.hostPermissions,
                optionalPermissions: existing.optionalPermissions,
                grantedOptionalPermissions: existing.grantedOptionalPermissions,
                packageHash: mergedHash,
                signatureVerified: source.signatureVerified,
                sourceKind: source.kind,
                sourceURL: mergedSourceURL)
            store.update(updated)
            result = updated
        } else {
            var fresh = base
            fresh.resourcesPath = try? PluginResources.importPackage(
                from: dir, pluginID: fresh.id)
            store.add(fresh)
            result = fresh
        }
        Log.userScripts.info("safari package installed: \(pkg.name, privacy: .public)")
        return InstallResult(plugin: result, historyEntryID: historyEntryID)
    }

    enum MSExError: LocalizedError {
        case unpack(String)
        case noManifest
        case noName
        case noContent
        case hashMismatch(expected: String, actual: String)
        case updateRequiresConfirmation
        case unsignedCatalogEntry
        case badCatalogSignature
        case historyWriteFailed

        var errorDescription: String? {
            switch self {
            case .unpack(let detail): "Couldn't unpack .msex: \(detail)"
            case .noManifest: "manifest.json missing at package root"
            case .noName: "manifest.name missing"
            case .noContent: "No content scripts, css, or popup in the package"
            case .hashMismatch(let expected, let actual):
                "Package checksum mismatch (catalog \(expected.prefix(12))…, file \(actual.prefix(12))…)"
            case .updateRequiresConfirmation:
                "This update changes the package contents without a valid signature — install it again and confirm you trust it."
            case .unsignedCatalogEntry:
                "Catalog downloads must be signed (sha256 + signature + public key)."
            case .badCatalogSignature:
                "Package signature is invalid — the download may have been tampered with."
            case .historyWriteFailed:
                "\(String(localized: "Couldn't save the previous extension version before updating. The installed extension and its resources are unchanged.")) (history-write-failed)"
            }
        }
    }
}
