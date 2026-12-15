import Foundation

/// Per-site settings persisted by `SiteSettingsStore` (zoom level, dark-mode
/// override, blocked CSS selectors for a given host).
struct SiteSettings: Codable {
    var zoom: Double
    var darkMode: Bool = false
    var blockedSelectors: [String] = []
    /// 按站点的自动播放覆写（nil = 跟随全局 `autoPlayPolicy`；视频平台在
    /// "需要用户手势"档下另有默认豁免，见 `AutoPlayPolicy.isVideoHost`）。
    /// 全局默认档会拦住**新文档**的自动播放——YouTube 直开链接/外链新标签
    /// 不播（页面内点缩略图有激活所以能播，这就是"时好时坏"的来源）。
    /// 站点粒度可豁免（allow）或收紧（block）；WebView 在创建期按目标 host
    /// 解析生效档位（Safari/Chrome 的按站点"允许自动播放"同款语义）。
    enum AutoPlay: String, Codable {
        case allow
        case block
    }
    var autoPlay: AutoPlay?
    /// 站点自动双语（v0.8.62）：页面加载完成即自动开启 AI 双语对照——
    /// 常读外文站一次设置永久生效。nil/false = 不自动。
    var autoBilingual: Bool = false
    /// 站点级静音（v0.8.80）：进入本站的页面自动静音（TabAudioControl 劫持式）。
    var muted: Bool = false
    /// 站点级最小字号（px，0 = 本站关闭；nil = 跟随全局 `defaultMinFontSize`）。
    var minFontSize: Int?
    /// 站点级字体族（空串 = 本站不覆盖；nil = 跟随全局 `defaultFontFamily`）。
    var fontFamily: String?
    /// 站点级纯文本缩放百分比（75–200，100 = 关闭；nil = 跟随全局 `defaultTextScale`）。
    var textScale: Int?
    /// 站点级 JavaScript（v0.8.95 件 6）：nil = 跟随全局 `isJavaScriptEnabled`。
    var javaScript: Bool?
    /// 按站点暂停广告/追踪拦截（v0.9.19 ①-3）：nil = 不豁免（跟随全局）。
    var adBlockExempt: Bool?

    init(zoom: Double) {
        self.zoom = zoom
    }

    private enum CodingKeys: String, CodingKey {
        case zoom, darkMode, blockedSelectors, autoPlay, autoBilingual, muted
        case minFontSize, fontFamily, textScale, javaScript, adBlockExempt
    }

    /// 手写解码（v0.9.19 F4）：`autoBilingual`/`muted` 是后加的**非 Optional**
    /// 键，合成解码要求键必须存在——旧存档（缺这两个键）会让整份
    /// `[host: SiteSettings]` 解不开、该域全部站点设置丢失。这里对每个键
    /// `decodeIfPresent` 兜默认。
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        zoom = try container.decode(Double.self, forKey: .zoom)
        darkMode = try container.decodeIfPresent(Bool.self, forKey: .darkMode) ?? false
        blockedSelectors = try container.decodeIfPresent([String].self,
                                                         forKey: .blockedSelectors) ?? []
        autoPlay = try container.decodeIfPresent(AutoPlay.self, forKey: .autoPlay)
        autoBilingual = try container.decodeIfPresent(Bool.self, forKey: .autoBilingual) ?? false
        muted = try container.decodeIfPresent(Bool.self, forKey: .muted) ?? false
        minFontSize = try container.decodeIfPresent(Int.self, forKey: .minFontSize)
        fontFamily = try container.decodeIfPresent(String.self, forKey: .fontFamily)
        textScale = try container.decodeIfPresent(Int.self, forKey: .textScale)
        javaScript = try container.decodeIfPresent(Bool.self, forKey: .javaScript)
        adBlockExempt = try container.decodeIfPresent(Bool.self, forKey: .adBlockExempt)
    }
}

/// 站点 JavaScript 的生效判定（v0.8.95 件 6，纯逻辑进 harness）。
nonisolated enum SiteJavaScriptPolicy {
    static func allows(site: Bool?, global: Bool) -> Bool { site ?? global }
}
