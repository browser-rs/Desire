import Foundation

struct Plugin: Identifiable, Codable {
    let id: UUID
    var name: String
    var description: String
    var version: String
    var author: String
    var urlPatterns: [String]
    var excludePatterns: [String]
    var runAt: RunAt
    var jsCode: String
    var cssCode: String
    var isEnabled: Bool
    var createdAt: Date
    /// 工具栏固定（0.2.17 Chrome 式扩展面板）。Optional = 旧持久化数据
    /// 解码安全（缺键为 nil）。
    var pinned: Bool?
    /// 工具栏/面板图标（SF Symbol 名）。
    var icon: String?
    /// manifest v3 装载的 popup 页 HTML（0.3.3）。nil = 无 popup（点击
    /// 固定图标 = 运行一次）。
    var popupHTML: String?
    /// 扩展包自带的真实图标（PNG 数据，取 manifest icons 最大尺寸）。
    /// nil = 用 SF Symbol（toolbarIcon）。Optional = 旧数据解码安全。
    var iconPNG: Data?
    /// background 脚本（service_worker/scripts 内联）。由
    /// PluginBackgroundRuntime 在应用启动/插件启用时以常驻 headless webview
    /// 运行（contextMenus/tabs 事件等）。nil = 无后台。Optional = 旧数据解码安全。
    var backgroundCode: String?
    /// popup 的文档 origin（取 manifest host_permissions 第一个 https/http 条目）。
    /// 作为 loadHTMLString 的 baseURL——Chrome 扩展页面凭 host_permissions 可
    /// 跨域 fetch，Desire 的 popup 是 about:blank 文档，跨域 fetch 会被 CORS
    /// 拦截（"登录失败: Load failed"）；把文档 origin 设成 API 同源即绕开。
    /// nil = baseURL nil（旧行为）。Optional = 旧数据解码安全。
    var popupBaseOrigin: String?
    /// 插件包资源目录名（PluginResources.baseDirectory 下的相对名 = 插件 uuid）。
    /// manifest 包装载时整包拷入；chrome.scripting files[] / insertCSS 从这里
    /// 读文件。手写 JSON 插件为 nil。Optional = 旧数据解码安全。
    var resourcesPath: String?
    // MARK: - 扩展配置/资源（v0.9.16 ①-1）

    /// manifest `options_page` / `options_ui.page`（包内相对路径）。
    var optionsPage: String?
    /// `options_ui.open_in_tab`；nil = 默认 true（独立标签页）。
    var optionsOpenInTab: Bool?
    /// `web_accessible_resources`（页面/内容脚本可访问的包内路径）。
    var webAccessibleResources: [ExtensionManifestCore.WAREntry]?
    /// 逐块 content_scripts（旧包为 nil，仍用合并字段）。
    var contentScripts: [ExtensionManifestCore.ContentScript]?
    // MARK: - 包声明与来源（v0.9.7 件 ①-2）

    /// manifest `permissions`（不含 host 条目）。
    var permissions: [String]?
    /// manifest `host_permissions` / MV2 permissions 里的 URL 条目。
    var hostPermissions: [String]?
    /// manifest `optional_permissions`（v0.9.37 B-08：显式授予后才会在运行时放行）。
    var optionalPermissions: [String]?
    /// 已显式授予的可选 API 权限（Optional + decodeIfPresent；旧数据缺键 = 未授予）。
    var grantedOptionalPermissions: [String]?
    /// manifest `commands`（v0.9.17 ①-2）；nil = 旧数据/未声明。
    var commands: [ExtensionCommandsCore.Command]?
    /// 安装时对**原始包**（zip 文件字节 / 目录确定性遍历）计算的 SHA-256。
    /// nil = 手写 JSON 插件或旧数据。
    var packageHash: String?
    /// 是否用目录公钥验证过包签名。false/nil = 未验证（本地包显示 Unsigned）。
    var signatureVerified: Bool?
    /// 来源：`local` / `bundled` / `catalog` / `manual`（手写）。
    var sourceKind: String?
    /// 来源位置（本地路径或下载 URL，审计用）。
    var sourceURL: String?

    init(id: UUID = UUID(), name: String, description: String = "", version: String = "1.0", author: String = "", urlPatterns: [String] = ["*"], excludePatterns: [String] = [], runAt: RunAt = .documentEnd, jsCode: String = "", cssCode: String = "", isEnabled: Bool = true, createdAt: Date = Date(), pinned: Bool? = nil, icon: String? = nil, popupHTML: String? = nil, iconPNG: Data? = nil, popupBaseOrigin: String? = nil, backgroundCode: String? = nil, resourcesPath: String? = nil, optionsPage: String? = nil, optionsOpenInTab: Bool? = nil, webAccessibleResources: [ExtensionManifestCore.WAREntry]? = nil, contentScripts: [ExtensionManifestCore.ContentScript]? = nil, permissions: [String]? = nil, hostPermissions: [String]? = nil, optionalPermissions: [String]? = nil, grantedOptionalPermissions: [String]? = nil, commands: [ExtensionCommandsCore.Command]? = nil, packageHash: String? = nil, signatureVerified: Bool? = nil, sourceKind: String? = nil, sourceURL: String? = nil) {
        self.id = id
        self.name = name
        self.description = description
        self.version = version
        self.author = author
        self.urlPatterns = urlPatterns
        self.excludePatterns = excludePatterns
        self.runAt = runAt
        self.jsCode = jsCode
        self.cssCode = cssCode
        self.isEnabled = isEnabled
        self.createdAt = createdAt
        self.pinned = pinned
        self.icon = icon
        self.popupHTML = popupHTML
        self.iconPNG = iconPNG
        self.popupBaseOrigin = popupBaseOrigin
        self.backgroundCode = backgroundCode
        self.resourcesPath = resourcesPath
        self.optionsPage = optionsPage
        self.optionsOpenInTab = optionsOpenInTab
        self.webAccessibleResources = webAccessibleResources
        self.contentScripts = contentScripts
        self.permissions = permissions
        self.hostPermissions = hostPermissions
        self.optionalPermissions = optionalPermissions
        self.grantedOptionalPermissions = grantedOptionalPermissions
        self.commands = commands
        self.packageHash = packageHash
        self.signatureVerified = signatureVerified
        self.sourceKind = sourceKind
        self.sourceURL = sourceURL
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, description, version, author, urlPatterns, excludePatterns,
             runAt, jsCode, cssCode, isEnabled, createdAt, pinned, icon, popupHTML,
             iconPNG, popupBaseOrigin, backgroundCode, resourcesPath, optionsPage,
             optionsOpenInTab, webAccessibleResources, contentScripts, permissions,
             hostPermissions, optionalPermissions, grantedOptionalPermissions,
             commands, packageHash, signatureVerified, sourceKind, sourceURL
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(UUID.self, forKey: .id)) ?? nil ?? UUID()
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? nil ?? ""
        description = (try? c.decodeIfPresent(String.self, forKey: .description)) ?? nil ?? ""
        version = (try? c.decodeIfPresent(String.self, forKey: .version)) ?? nil ?? "1.0"
        author = (try? c.decodeIfPresent(String.self, forKey: .author)) ?? nil ?? ""
        urlPatterns = (try? c.decodeIfPresent([String].self, forKey: .urlPatterns)) ?? nil ?? ["*"]
        excludePatterns = (try? c.decodeIfPresent([String].self, forKey: .excludePatterns)) ?? nil ?? []
        let runRaw = (try? c.decodeIfPresent(String.self, forKey: .runAt)) ?? nil ?? RunAt.documentEnd.rawValue
        runAt = RunAt(rawValue: runRaw) ?? .documentEnd
        jsCode = (try? c.decodeIfPresent(String.self, forKey: .jsCode)) ?? nil ?? ""
        cssCode = (try? c.decodeIfPresent(String.self, forKey: .cssCode)) ?? nil ?? ""
        isEnabled = (try? c.decodeIfPresent(Bool.self, forKey: .isEnabled)) ?? nil ?? true
        createdAt = (try? c.decodeIfPresent(Date.self, forKey: .createdAt)) ?? nil ?? Date()
        pinned = (try? c.decodeIfPresent(Bool.self, forKey: .pinned)) ?? nil
        icon = (try? c.decodeIfPresent(String.self, forKey: .icon)) ?? nil
        popupHTML = (try? c.decodeIfPresent(String.self, forKey: .popupHTML)) ?? nil
        iconPNG = (try? c.decodeIfPresent(Data.self, forKey: .iconPNG)) ?? nil
        popupBaseOrigin = (try? c.decodeIfPresent(String.self, forKey: .popupBaseOrigin)) ?? nil
        backgroundCode = (try? c.decodeIfPresent(String.self, forKey: .backgroundCode)) ?? nil
        resourcesPath = (try? c.decodeIfPresent(String.self, forKey: .resourcesPath)) ?? nil
        optionsPage = (try? c.decodeIfPresent(String.self, forKey: .optionsPage)) ?? nil
        optionsOpenInTab = (try? c.decodeIfPresent(Bool.self, forKey: .optionsOpenInTab)) ?? nil
        webAccessibleResources = (try? c.decodeIfPresent(
            [ExtensionManifestCore.WAREntry].self, forKey: .webAccessibleResources)) ?? nil
        contentScripts = (try? c.decodeIfPresent(
            [ExtensionManifestCore.ContentScript].self, forKey: .contentScripts)) ?? nil
        permissions = (try? c.decodeIfPresent([String].self, forKey: .permissions)) ?? nil
        hostPermissions = (try? c.decodeIfPresent([String].self, forKey: .hostPermissions)) ?? nil
        optionalPermissions = (try? c.decodeIfPresent([String].self, forKey: .optionalPermissions)) ?? nil
        grantedOptionalPermissions = (try? c.decodeIfPresent(
            [String].self, forKey: .grantedOptionalPermissions)) ?? nil
        commands = (try? c.decodeIfPresent(
            [ExtensionCommandsCore.Command].self, forKey: .commands)) ?? nil
        packageHash = (try? c.decodeIfPresent(String.self, forKey: .packageHash)) ?? nil
        signatureVerified = (try? c.decodeIfPresent(Bool.self, forKey: .signatureVerified)) ?? nil
        sourceKind = (try? c.decodeIfPresent(String.self, forKey: .sourceKind)) ?? nil
        sourceURL = (try? c.decodeIfPresent(String.self, forKey: .sourceURL)) ?? nil
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(description, forKey: .description)
        try c.encode(version, forKey: .version)
        try c.encode(author, forKey: .author)
        try c.encode(urlPatterns, forKey: .urlPatterns)
        try c.encode(excludePatterns, forKey: .excludePatterns)
        try c.encode(runAt.rawValue, forKey: .runAt)
        try c.encode(jsCode, forKey: .jsCode)
        try c.encode(cssCode, forKey: .cssCode)
        try c.encode(isEnabled, forKey: .isEnabled)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encodeIfPresent(pinned, forKey: .pinned)
        try c.encodeIfPresent(icon, forKey: .icon)
        try c.encodeIfPresent(popupHTML, forKey: .popupHTML)
        try c.encodeIfPresent(iconPNG, forKey: .iconPNG)
        try c.encodeIfPresent(popupBaseOrigin, forKey: .popupBaseOrigin)
        try c.encodeIfPresent(backgroundCode, forKey: .backgroundCode)
        try c.encodeIfPresent(resourcesPath, forKey: .resourcesPath)
        try c.encodeIfPresent(optionsPage, forKey: .optionsPage)
        try c.encodeIfPresent(optionsOpenInTab, forKey: .optionsOpenInTab)
        try c.encodeIfPresent(webAccessibleResources, forKey: .webAccessibleResources)
        try c.encodeIfPresent(contentScripts, forKey: .contentScripts)
        try c.encodeIfPresent(permissions, forKey: .permissions)
        try c.encodeIfPresent(hostPermissions, forKey: .hostPermissions)
        try c.encodeIfPresent(optionalPermissions, forKey: .optionalPermissions)
        try c.encodeIfPresent(grantedOptionalPermissions, forKey: .grantedOptionalPermissions)
        try c.encodeIfPresent(commands, forKey: .commands)
        try c.encodeIfPresent(packageHash, forKey: .packageHash)
        try c.encodeIfPresent(signatureVerified, forKey: .signatureVerified)
        try c.encodeIfPresent(sourceKind, forKey: .sourceKind)
        try c.encodeIfPresent(sourceURL, forKey: .sourceURL)
    }

    var isPinned: Bool { pinned ?? false }
    var toolbarIcon: String { icon ?? "puzzlepiece" }
}

enum RunAt: String, Codable, CaseIterable {
    case documentStart = "document_start"
    case documentEnd = "document_end"
    case documentIdle = "document_idle"
}
