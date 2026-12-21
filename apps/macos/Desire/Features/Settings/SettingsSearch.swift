import Foundation

/// 设置全文检索的静态目录（Foundation-only，进 harness）。
///
/// 设置页是手写 SwiftUI，无法像 SwiftUI Form 那样自动反射行标题；这里维护
/// 一份**分区 + 关键行**的目录（标题/副标题/中英文关键词），搜索命中后跳到
/// 对应分区。新增设置行时记得补一条——目录条数由 harness 断言下限，防止
/// 越加越少。
nonisolated struct SettingsSearchEntry: Identifiable, Equatable {
    let id: String
    /// `SettingsView.Section.rawValue`（general/ai/ball/pageWatch/sync/remote/
    /// privacy/autofill/keyboardShortcuts/batchDownloads）。
    let section: String
    let title: String
    var subtitle: String? = nil
    var keywords: [String] = []
}

nonisolated struct SettingsSearchHit: Equatable {
    let entry: SettingsSearchEntry
    let score: Int
}

nonisolated enum SettingsSearch {
    static let entries: [SettingsSearchEntry] = [
        // General
        .init(id: "general.language", section: "general", title: "Language",
              subtitle: "App language", keywords: ["语言", "中文", "English", "繁体", "language"]),
        .init(id: "general.appearance", section: "general", title: "Appearance",
              subtitle: "Theme and accent color", keywords: ["外观", "主题", "深色", "浅色", "dark", "light", "accent", "强调色", "颜色"]),
        .init(id: "general.startup", section: "general", title: "Startup Behavior",
              subtitle: "Restore session, homepage or page set", keywords: ["启动", "恢复会话", "主页", "页面集", "startup", "restore"]),
        .init(id: "general.homepage", section: "general", title: "Homepage",
              keywords: ["主页", "首页", "home"]),
        .init(id: "general.newtab", section: "general", title: "New Tab Position",
              keywords: ["新标签", "位置", "new tab"]),
        .init(id: "general.downloadFolder", section: "general", title: "Download Folder",
              keywords: ["下载目录", "文件夹", "downloads", "folder"]),
        .init(id: "general.conflict", section: "general", title: "Download Conflicts",
              subtitle: "Ask, rename or replace existing files", keywords: ["重名", "冲突", "覆盖", "重命名", "conflict", "replace"]),
        .init(id: "general.defaultBrowser", section: "general", title: "Default Browser",
              keywords: ["默认浏览器", "default browser", "http", "https"]),
        .init(id: "general.updates", section: "general", title: "Check for Updates",
              keywords: ["更新", "升级", "update", "release"]),
        .init(id: "general.updateChannel", section: "general", title: "Update Channel",
              subtitle: "Stable releases or prerelease beta builds",
              keywords: ["更新渠道", "测试版", "beta", "stable", "channel", "prerelease", "更新"]),
        .init(id: "general.secureDNS", section: "general", title: "Secure DNS (DoH)",
              subtitle: "DNS over HTTPS for traffic routed through the local proxy",
              keywords: ["DoH", "DNS", "安全 DNS", "加密", "代理", "secure dns", "proxy", "dns over https"]),
        .init(id: "general.webapps", section: "general", title: "Install Web App (PWA)",
              subtitle: "Add a site's manifest as its own app window",
              keywords: ["PWA", "Web App", "manifest", "安装应用", "网站应用", "install", "app window"]),
        .init(id: "general.guestWindow", section: "general", title: "Guest Window",
              subtitle: "Temporary browsing with no saved cookies or history",
              keywords: ["访客", "访客窗口", "临时", "隐私", "guest", "temporary", "incognito"]),
        .init(id: "general.wake", section: "general", title: "Wake for Scheduled Tasks",
              subtitle: "Launch Desire hidden when a scheduled task is due",
              keywords: ["唤醒", "定时任务", "关闭", "wake", "scheduled tasks", "launch agent", "closed"]),
        .init(id: "general.residentJobs", section: "general", title: "Continue After Quit",
              subtitle: "Resident agent jobs, checkpoints and pending approvals",
              keywords: ["退出后继续", "常驻", "检查点", "续跑", "待批准", "resident", "continue after quit", "checkpoint", "resume", "approval"]),
        .init(id: "general.background", section: "general", title: "Background",
              subtitle: "Login item, menu-bar start, missed-run summary",
              keywords: ["后台", "常驻", "登录项", "开机启动", "菜单栏", "唤醒", "定时任务", "background", "login item", "open at login", "menu bar", "missed runs", "wake", "scheduled tasks"]),
        .init(id: "general.updateRollback", section: "general", title: "Restore Previous Version",
              keywords: ["回滚", "上一版本", "恢复", "更新", "异常退出", "崩溃", "rollback", "previous", "restore", "update", "crash", "unclean"]),
        .init(id: "general.diagnostics", section: "general", title: "Diagnostics",
              subtitle: "Crash reports, logs and email draft",
              keywords: ["诊断", "日志", "崩溃", "邮件", "导出", "diagnostics", "log", "crash", "email", "mail", "export", "zip"]),
        .init(id: "general.diagnosticsUpload", section: "general", title: "Upload Diagnostics",
              subtitle: "Opt-in upload to your own HTTPS endpoint",
              keywords: ["诊断", "上传", "端点", "日志", "崩溃", "diagnostics", "upload", "endpoint", "https", "zip"]),
        .init(id: "general.backup", section: "general", title: "Backup & Restore",
              keywords: ["备份", "恢复", "导入", "导出", "backup", "restore"]),
        .init(id: "general.import", section: "general", title: "Import Browser Data",
              subtitle: "Chrome, Edge, Brave, Arc, Safari", keywords: ["导入", "书签", "历史", "浏览器", "chrome", "edge", "brave", "arc", "safari", "import"]),
        .init(id: "general.pageText", section: "general", title: "Search Page Text",
              subtitle: "Local history full-text index", keywords: ["正文检索", "历史", "索引", "全文", "page text", "history", "search"]),
        .init(id: "general.downloadPolicy", section: "general", title: "Downloads",
              subtitle: "Low Power pause and organize by type", keywords: ["下载", "低电量", "归档", "类型", "low power", "organize"]),
        .init(id: "general.notifications", section: "general", title: "Website Notifications",
              subtitle: "Per-site permission and the global switch",
              keywords: ["通知", "站点通知", "网页通知", "通知权限", "notifications", "website", "permission", "per-site"]),
        .init(id: "general.menuBar", section: "general", title: "Menu Bar Quick Entry",
              keywords: ["菜单栏", "状态栏", "menu bar", "status bar"]),
        .init(id: "general.zoom", section: "general", title: "Page Zoom",
              keywords: ["缩放", "zoom"]),
        .init(id: "general.autoPlay", section: "general", title: "Auto-Play",
              keywords: ["自动播放", "视频", "autoplay", "media"]),
        .init(id: "general.font", section: "general", title: "Page Font",
              keywords: ["字体", "字号", "font", "size"]),
        .init(id: "ai.answerLength", section: "ai", title: "Answer Length",
              keywords: ["回答长度", "简洁", "详尽", "length", "concise", "detailed"]),
        .init(id: "ai.approvalForwarding", section: "ai", title: "Approval Forwarding",
              keywords: ["透传", "审批", "手机", "remote", "approval", "iphone"]),
        .init(id: "general.vim", section: "general", title: "Vim Mode",
              keywords: ["Vim", "键盘", "滚动", "快捷键", "keyboard", "j/k"]),
        // Storage（v0.8.81 批 6：独立分区 + desire://settings/storage 深链）
        .init(id: "storage.overview", section: "storage", title: "Storage",
              subtitle: "Disk use by type, cache cleanup and retention",
              keywords: ["存储", "磁盘", "缓存", "会话保留", "归档", "转存", "storage", "disk", "cache", "retention"]),
        // Sites（v0.9.25 ①-1：全站覆盖总览）
        .init(id: "sites.overview", section: "sites", title: "Sites",
              subtitle: "Per-site overrides across browsing, Agent, permissions and memory",
              keywords: ["站点", "网站设置", "站点覆盖", "权限", "缩放", "静音", "广告豁免", "不记忆", "sites", "site settings", "overrides", "per-site", "zoom", "permissions"]),
        // Agent
        .init(id: "ai.profiles", section: "ai", title: "Service Profiles",
              subtitle: "Endpoint, model and API key per service", keywords: ["服务", "档案", "端点", "API", "profiles", "endpoint"]),
        .init(id: "ai.key", section: "ai", title: "API Key",
              keywords: ["密钥", "key", "keychain", "钥匙串"]),
        .init(id: "ai.model", section: "ai", title: "Model",
              keywords: ["模型", "model"]),
        .init(id: "ai.prompt", section: "ai", title: "System Prompt",
              keywords: ["系统提示词", "提示词", "prompt", "persona", "人设"]),
        .init(id: "ai.rules", section: "ai", title: "Output Rules",
              keywords: ["输出规则", "规则", "rules"]),
        .init(id: "ai.memory", section: "ai", title: "Agent Memory",
              keywords: ["记忆", "memory"]),
        .init(id: "ai.macContext", section: "ai", title: "Mac Context",
              subtitle: "Calendar, reminders, notes and inbox in each turn",
              keywords: ["日历", "提醒", "笔记", "邮件", "上下文", "mac context", "calendar", "reminders", "notes", "mail", "inbox"]),
        .init(id: "ai.budget", section: "ai", title: "Token Budget",
              keywords: ["预算", "token", "budget", "成本", "cost"]),
        .init(id: "ai.purchases", section: "ai", title: "Purchases",
              subtitle: "Checkout limits, merchant lists and the local ledger",
              keywords: ["购买", "消费", "授权", "下单", "限额", "商户", "账本", "purchase", "checkout", "spend", "limit", "merchant", "ledger"]),
        .init(id: "ai.outbound", section: "ai", title: "Outbound",
              subtitle: "Email/page-action sends, rate limits and the local ledger",
              keywords: ["出站", "发送", "邮件", "发信", "站内消息", "限额", "账本", "outbound", "send", "email", "limit", "ledger"]),
        .init(id: "ai.routing", section: "ai", title: "Model Routing",
              keywords: ["路由", "回退", "routing", "fallback"]),
        .init(id: "ai.fallback", section: "ai", title: "Fallback Profile",
              keywords: ["备用档案", "fallback", "failover"]),
        .init(id: "ai.personas", section: "ai", title: "Personas",
              keywords: ["人设", "persona"]),
        .init(id: "ai.mcp", section: "ai", title: "MCP Servers",
              keywords: ["MCP", "模型上下文协议", "server"]),
        // Floating ball
        .init(id: "ball.enable", section: "ball", title: "Floating Ball",
              keywords: ["悬浮球", "球", "floating ball"]),
        .init(id: "ball.size", section: "ball", title: "Ball Size and Behavior",
              keywords: ["悬浮球", "大小", "尺寸", "size"]),
        .init(id: "ball.openMode", section: "ball", title: "Open Mode",
              subtitle: "What tapping the floating ball opens: classic hub, Web Apps, built-in pages, tabs, quick search or commands",
              keywords: ["打开形式", "打开方式", "悬浮球", "单击", "webapp", "web apps", "内置页面", "built-in pages", "desire://", "标签页", "快捷搜索", "快捷命令", "quick search", "quick tabs", "commands", "open mode", "floating ball"]),
        .init(id: "ball.quickSearch", section: "ball", title: "Quick Search",
              subtitle: "Search the web or ask the Agent from the floating ball",
              keywords: ["快捷搜索", "搜索", "问智能体", "智能体", "搜索框", "quick search", "ask agent", "search", "ball"]),
        .init(id: "ball.quickTabs", section: "ball", title: "Quick Tabs",
              subtitle: "Switch tabs in this window from the floating ball",
              keywords: ["标签页", "快捷标签页", "切换标签", "tabs", "quick tabs", "switch"]),
        .init(id: "ball.webAppsLaunch", section: "ball", title: "Web Apps Launcher",
              subtitle: "Open installed Web Apps from the floating ball",
              keywords: ["webapps", "web apps", "应用", "网页应用", "启动", "launcher", "ball"]),
        .init(id: "ball.quickCommands", section: "ball", title: "Quick Commands",
              subtitle: "Run browser commands from the floating ball",
              keywords: ["快捷命令", "命令", "commands", "quick commands", "command", "ball"]),
        // Page Watch
        .init(id: "watch.center", section: "pageWatch", title: "Watch Center",
              subtitle: "Status and 24h digest", keywords: ["监视中心", "摘要", "watch center", "digest"]),
        .init(id: "watch.add", section: "pageWatch", title: "Add Page Watch",
              keywords: ["监视", "盯页面", "watch", "add"]),
        .init(id: "watch.ai", section: "pageWatch", title: "Page Watch AI Analysis",
              keywords: ["监视", "AI 分析", "analysis"]),
        .init(id: "watch.numeric", section: "pageWatch", title: "Numeric Alerts",
              keywords: ["价格", "阈值", "数值", "alert", "price"]),
        // Sync
        .init(id: "sync.account", section: "sync", title: "Sync Account",
              keywords: ["同步", "账号", "登录", "sync", "account"]),
        .init(id: "sync.server", section: "sync", title: "Sync Server",
              keywords: ["同步", "服务器", "server"]),
        .init(id: "sync.key", section: "sync", title: "Sync Key Fingerprint",
              keywords: ["同步", "密钥", "指纹", "keychain", "钥匙串", "E2E"]),
        .init(id: "sync.domains", section: "sync", title: "Sync Categories",
              keywords: ["同步", "类目", "书签", "历史", "设置", "domains"]),
        .init(id: "sync.migrate", section: "sync", title: "Re-authorize Sync",
              keywords: ["同步", "重新授权", "迁移", "钥匙串", "keychain", "migrate"]),
        // Remote
        .init(id: "remote.control", section: "remote", title: "Remote Control",
              keywords: ["远程", "手机", "remote", "iOS"]),
        .init(id: "remote.pair", section: "remote", title: "Pairing",
              keywords: ["配对", "二维码", "pair", "qr"]),
        // Privacy
        .init(id: "privacy.blocker", section: "privacy", title: "Content Blocker",
              keywords: ["广告拦截", "内容拦截", "blocker", "ads"]),
        .init(id: "privacy.filters", section: "privacy", title: "Filter Lists",
              keywords: ["过滤列表", "EasyList", "filter", "ads"]),
        .init(id: "privacy.safeBrowsing", section: "privacy", title: "Phishing Protection",
              keywords: ["钓鱼", "安全浏览", "恶意网站", "phishing", "safe browsing", "phishtank"]),
        .init(id: "privacy.cookies", section: "privacy", title: "Cookies",
              keywords: ["Cookie", "网站数据", "cookies"]),
        .init(id: "privacy.permissions", section: "privacy", title: "Site Permissions",
              keywords: ["权限", "摄像头", "麦克风", "定位", "permissions", "camera", "microphone"]),
        .init(id: "privacy.https", section: "privacy", title: "HTTPS Upgrade",
              keywords: ["HTTPS", "升级", "upgrade"]),
        // Autofill
        .init(id: "autofill.profile", section: "autofill", title: "Autofill Profile",
              keywords: ["自动填充", "表单", "autofill", "profile"]),
        .init(id: "autofill.passwords", section: "autofill", title: "Passwords",
              keywords: ["密码", "钥匙串", "password", "keychain"]),
        // Keyboard
        .init(id: "keys.shortcuts", section: "keyboardShortcuts", title: "Keyboard Shortcuts",
              keywords: ["快捷键", "键盘", "shortcuts", "keyboard"]),
        // Batch downloads
        .init(id: "batch.settings", section: "batchDownloads", title: "Batch Downloads",
              keywords: ["批量下载", "视频", "并发", "batch", "download"]),
        .init(id: "batch.folder", section: "batchDownloads", title: "Batch Download Folder",
              keywords: ["批量下载", "目录", "分卷", "folder"]),
        .init(id: "batch.reserve", section: "batchDownloads", title: "Disk Space Reserve",
              keywords: ["磁盘", "空间", "预留", "disk", "reserve"]),
        .init(id: "batch.history", section: "batchDownloads", title: "Download History",
              keywords: ["下载记录", "站点", "速度", "失败", "history", "per-site"]),
        // Usage mode (v0.8.23)
        .init(id: "mode.usage", section: "usageMode", title: "Usage Mode",
              subtitle: "Browser / Agent Workspace / Hybrid",
              keywords: ["模式", "使用模式", "工作台", "混合", "mode", "workspace", "hybrid", "focus"]),
        .init(id: "mode.agent", section: "usageMode", title: "Agent Workspace",
              subtitle: "Single window; browser stays in the background",
              keywords: ["专注", "单窗", "后台", "agent", "workspace", "background"]),
        .init(id: "mode.hybrid", section: "usageMode", title: "Hybrid Windows",
              subtitle: "Separate agent window with an isolated container",
              keywords: ["混合", "双窗", "隔离", "hybrid", "container", "isolation"]),
        // Semantic index (v0.8.22)
        .init(id: "search.semantic", section: "search", title: "Semantic Search",
              subtitle: "On-device meaning-based index over saved content",
              keywords: ["语义", "语义搜索", "索引", "向量", "semantic", "index", "embedding", "vector"]),
        .init(id: "search.sources", section: "search", title: "Index Sources",
              subtitle: "History pages, bookmarks, excerpts, highlights, conversations",
              keywords: ["来源", "书签", "摘录", "高亮", "会话", "sources", "bookmarks", "excerpts", "highlights", "conversations"]),
        .init(id: "search.status", section: "search", title: "Index Status",
              subtitle: "Indexed items, disk usage, rebuild",
              keywords: ["索引状态", "重建", "清除", "体积", "rebuild", "clear", "size"]),
    ]

    static func normalize(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive],
                     locale: .current)
    }

    static func search(_ query: String, entries: [SettingsSearchEntry] = SettingsSearch.entries) -> [SettingsSearchHit] {
        let q = normalize(query).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        let tokens = q.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        var hits: [SettingsSearchHit] = []
        for entry in entries {
            let title = normalize(entry.title)
            let subtitle = normalize(entry.subtitle ?? "")
            let section = normalize(entry.section)
            let keywords = normalize(entry.keywords.joined(separator: " "))
            // 拼音首字母（v0.8.81 批 6）：输入 "fwda" 能命中"服务档案"，
            // 不必切中文输入法。英文标题也会得到首字母（如 "Service Profiles" → sp），
            // 作为低权重附加信号。
            let initials = pinyinInitials("\(entry.title) \(entry.keywords.joined(separator: " "))")
            let haystack = "\(title) \(subtitle) \(section) \(keywords) \(initials)"
            guard tokens.allSatisfy({ haystack.contains($0) }) else { continue }
            var score = 1
            if title == q { score += 100 }
            else if title.hasPrefix(q) { score += 50 }
            else if title.contains(q) { score += 30 }
            if subtitle.contains(q) { score += 10 }
            if keywords.contains(q) { score += 5 }
            if initials == q { score += 20 }
            hits.append(SettingsSearchHit(entry: entry, score: score))
        }
        hits.sort {
            if $0.score != $1.score { return $0.score > $1.score }
            return $0.entry.title < $1.entry.title
        }
        return hits
    }

    /// 汉字 → 拼音首字母（"服务档案" → "fwda"）。CFStringTransform 只在
    /// macOS/Foundation 可用，纯字符串处理，不联网。
    static func pinyinInitials(_ text: String) -> String {
        let mutable = NSMutableString(string: text)
        CFStringTransform(mutable, nil, kCFStringTransformMandarinLatin, false)
        CFStringTransform(mutable, nil, kCFStringTransformStripDiacritics, false)
        return String(mutable)
            .split(whereSeparator: { !$0.isLetter })
            .compactMap { $0.first }
            .map(String.init)
            .joined()
            .lowercased()
    }
}
