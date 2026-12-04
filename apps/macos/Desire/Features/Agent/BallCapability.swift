import Foundation

// MARK: - 触盘能力目录（v7：十四项，特色快捷操作入盘；v0.8.91 件 11：二十项 + 分簇）

/// 触盘 2×2 槽位可放的能力（可定制；长按球展开全部）。默认四枚 = V3 定稿布局。
/// 名称走字符串目录（en / zh-Hans / zh-Hant）——v0.8.91 之前是写死的中文。
enum BallCapability: String, CaseIterable, Identifiable {
    case conversation   // Agent 对话（V3）
    case voice          // 语音输入（V3）
    case summarize      // 总结本页（V3）
    case whiteboard     // 白板（V3）
    case screenshot     // 系统截图
    case translate      // 翻译本页
    case plan           // 任务计划（面板内计划卡）
    case customPrompt   // 自定义提示词（设置页可编辑文本）
    // v7 特色快捷操作（用户点名：AI 去广告 / 下载页面视频 / 下载全部视频；
    // 高频快捷操作随后补——阅读模式、页内查找、收藏本页）。
    case adClean            // AI 去广告：手动扫描当前页并拦截高置信度广告
    case downloadPageVideo  // 下载页面视频：嗅探到的主视频（正在看的那个）
    case downloadAllVideos  // 下载全部视频：页面媒体全部入队（批量引擎）
    case readerMode         // 阅读模式切换
    case findInPage         // 页内查找
    case bookmarkPage       // 收藏本页
    // v0.8.27：打开内置工具集合（desire://tools）
    case toolbox
    // v0.8.30：下载页面视频并进时间线剪辑
    case downloadAndEditVideo
    // v0.8.91 件 11：本版新能力入盘（整页截图 / 贴图 / 录 GIF / 讲解视频）。
    case fullPageScreenshot
    case pinClipboard
    case recordGIF
    case makeExplainer

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .conversation: String(localized: "Agent Chat")
        case .voice: String(localized: "Voice Input")
        case .summarize: String(localized: "Summarize")
        case .whiteboard: String(localized: "Whiteboard")
        case .screenshot: String(localized: "Screenshot")
        case .translate: String(localized: "Translate")
        case .plan: String(localized: "Task Plan")
        case .customPrompt: String(localized: "Custom Prompt")
        case .adClean: String(localized: "Remove Ads")
        case .downloadPageVideo: String(localized: "Page Video")
        case .downloadAllVideos: String(localized: "All Videos")
        case .readerMode: String(localized: "Reader Mode")
        case .findInPage: String(localized: "Find in Page")
        case .bookmarkPage: String(localized: "Bookmark Page")
        case .toolbox: String(localized: "Toolbox")
        case .downloadAndEditVideo: String(localized: "Save & Edit")
        case .fullPageScreenshot: String(localized: "Full-Page Shot")
        case .pinClipboard: String(localized: "Pin Image")
        case .recordGIF: String(localized: "Record GIF")
        case .makeExplainer: String(localized: "Explainer")
        }
    }

    var icon: String {
        switch self {
        case .conversation: "bubble.left.and.text.bubble.right"
        case .voice: "mic.fill"
        case .summarize: "doc.text.magnifyingglass"
        case .whiteboard: "rectangle.dashed"
        case .screenshot: "camera.viewfinder"
        case .translate: "character.book.closed"
        case .plan: "checklist"
        case .customPrompt: "wand.and.stars"
        case .adClean: "sparkles.rectangle.stack"
        case .downloadPageVideo: "arrow.down.circle"
        case .downloadAllVideos: "arrow.down.to.line.compact"
        case .readerMode: "text.page"
        case .findInPage: "text.magnifyingglass"
        case .bookmarkPage: "bookmark"
        case .toolbox: "wrench.and.screwdriver"
        case .downloadAndEditVideo: "scissors.circle"
        case .fullPageScreenshot: "doc.viewfinder"
        case .pinClipboard: "pin"
        case .recordGIF: "record.circle"
        case .makeExplainer: "film"
        }
    }

    // MARK: - 分簇（v0.8.91 件 11：长按全量盘按簇排）

    /// 全量盘的分组。簇的顺序固定；簇内顺序跟随个人排序表。
    enum Cluster: String, CaseIterable, Identifiable {
        case capture, create, read, download, tools
        var id: String { rawValue }

        var name: String {
            switch self {
            case .capture: String(localized: "Capture")
            case .create: String(localized: "Create")
            case .read: String(localized: "Read")
            case .download: String(localized: "Downloads")
            case .tools: String(localized: "Tools")
            }
        }
    }

    var cluster: Cluster {
        switch self {
        case .screenshot, .fullPageScreenshot, .pinClipboard, .recordGIF:
            .capture
        case .whiteboard, .makeExplainer, .downloadAndEditVideo:
            .create
        case .summarize, .translate, .readerMode, .findInPage, .adClean, .bookmarkPage:
            .read
        case .downloadPageVideo, .downloadAllVideos:
            .download
        case .conversation, .voice, .plan, .customPrompt, .toolbox:
            .tools
        }
    }

    struct ClusterGroup: Equatable, Identifiable {
        var cluster: Cluster
        var items: [BallCapability]
        var id: String { cluster.rawValue }
    }

    /// 个人排序表 → 按簇分组：簇按 `Cluster.allCases` 顺序，空簇不出现，簇内保持个人顺序；
    /// 表里没有的能力（不该发生）不补——全量盘画的就是用户自己的表。
    static func grouped(_ order: [BallCapability]) -> [ClusterGroup] {
        Cluster.allCases.compactMap { cluster in
            let items = order.filter { $0.cluster == cluster }
            return items.isEmpty ? nil : ClusterGroup(cluster: cluster, items: items)
        }
    }

    /// V3 定稿布局（nonisolated：持久化解码在非隔离上下文也要能引用）。
    nonisolated static let defaultSlots: [BallCapability] = [.conversation, .voice, .summarize, .whiteboard]

    /// 默认全能力顺序：V3 四枚在前，其余按目录顺序随后。
    nonisolated static var defaultOrder: [BallCapability] {
        defaultSlots + allCases.filter { !defaultSlots.contains($0) }
    }

    /// 持久化解码：v4 档只存主盘 4 值——按 allCases 顺序**补齐全表**（v7
    /// 顺序表模型，前 4 语义不变）；非法值丢弃、重复去重，缺失项补尾。
    nonisolated static func decodeSlots(_ raw: [String]) -> [BallCapability] {
        let decoded = raw.compactMap { BallCapability(rawValue: $0) }
        var seen = Set<BallCapability>()
        let unique = decoded.filter { seen.insert($0).inserted }
        let rest = allCases.filter { !seen.contains($0) }
        return unique + rest
    }
}
