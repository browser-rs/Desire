import Combine
import Foundation

@MainActor
class SiteSettingsStore: ObservableObject {
    @Published private var settings: [String: SiteSettings] = [:]

    /// DiskStore key. Also reused as the legacy UserDefaults key for the
    /// one-time migration.
    private let key = "desire.siteSettings"

    init() {
        if let decoded = DiskStore.load([String: SiteSettings].self, key: key) {
            settings = decoded
            return
        }
        // One-time migration from the legacy UserDefaults blob.
        if let data = AppPrefs.defaults.data(forKey: key),
           let decoded = try? JSONDecoder().decode([String: SiteSettings].self, from: data) {
            settings = decoded
            save()
            AppPrefs.defaults.removeObject(forKey: key)
        }
    }

    func zoom(for domain: String) -> Double {
        // P1-9：无站点记录时兜底"默认页面缩放"设置——此前字面量 1.0，
        // didCommit 每次导航都用它覆盖，设置里的默认缩放形同虚设。
        settings[domain]?.zoom
            ?? AppPrefs.defaults.object(forKey: "defaultPageZoom") as? Double
            ?? 1.0
    }

    func setZoom(_ zoom: Double, for domain: String) {
        if zoom == 1.0 {
            settings[domain]?.zoom = 1.0
            cleanEmpty(domain)
        } else {
            var s = settings[domain] ?? SiteSettings(zoom: 1.0)
            s.zoom = zoom
            settings[domain] = s
        }
        save()
    }

    func darkModeEnabled(for domain: String) -> Bool {
        settings[domain]?.darkMode ?? false
    }

    func setDarkMode(_ enabled: Bool, for domain: String) {
        if enabled {
            var s = settings[domain] ?? SiteSettings(zoom: 1.0)
            s.darkMode = true
            settings[domain] = s
        } else {
            settings[domain]?.darkMode = false
            cleanEmpty(domain)
        }
        save()
        objectWillChange.send()
    }

    func blockedSelectors(for domain: String) -> [String] {
        settings[domain]?.blockedSelectors ?? []
    }

    /// 该站点的自动播放覆写（nil = 跟随全局 / 视频平台默认）。
    /// 站点自动双语（v0.8.62）：读取 + 设置。页面加载完成时 WebView 据此
    /// 自动开启双语对照。
    func autoBilingual(for domain: String) -> Bool {
        settings[domain]?.autoBilingual ?? false
    }

    func setAutoBilingual(_ enabled: Bool, for domain: String) {
        var setting = settings[domain] ?? SiteSettings(zoom: 1.0)
        setting.autoBilingual = enabled
        settings[domain] = setting
        save()
    }

    /// 已开启自动双语的站点列表（设置页管理用）。
    var autoBilingualSites: [String] {
        settings.filter { $0.value.autoBilingual }.map(\.key).sorted()
    }

    func autoPlayOverride(for domain: String) -> SiteSettings.AutoPlay? {
        settings[domain]?.autoPlay
    }

    /// 该站点上**生效**的自动播放档位（覆写 > 视频平台默认 > 全局）。
    /// 菜单勾选态与重开标签都走这一处，避免"显示 Off 实际却允许"的错位。
    func effectiveAutoPlay(for domain: String, global: AutoPlayPolicy) -> AutoPlayPolicy {
        .resolved(global: global, host: domain,
                  siteOverrideRaw: autoPlayOverride(for: domain)?.rawValue,
                  engagement: MediaEngagementStore.shared.isHighEngagement(domain))
    }

    func isAutoPlayAllowed(for domain: String, global: AutoPlayPolicy) -> Bool {
        effectiveAutoPlay(for: domain, global: global) == .allowAll
    }

    // MARK: - 站点字体（最小字号 + 字体族）

    /// 该站点**生效**的字体设置：站点显式值优先，未设跟随全局默认
    /// （`defaultMinFontSize` / `defaultFontFamily` / `defaultTextScale`，设置页写入）。
    func effectiveFont(for domain: String) -> SiteFont {
        let global = defaultFont
        return SiteFont.resolve(
            siteMin: settings[domain]?.minFontSize,
            siteFamily: settings[domain]?.fontFamily,
            defaultMin: global.minFontSize,
            defaultFamily: global.fontFamily,
            siteScale: settings[domain]?.textScale,
            defaultScale: global.textScale
        )
    }

    /// 全局默认（设置页三键的直读）。
    var defaultFont: SiteFont {
        let defaults = AppPrefs.defaults
        return SiteFont.resolve(
            siteMin: nil,
            siteFamily: nil,
            defaultMin: defaults.object(forKey: "defaultMinFontSize") as? Int ?? 0,
            defaultFamily: defaults.string(forKey: "defaultFontFamily") ?? "",
            siteScale: nil,
            defaultScale: defaults.object(forKey: "defaultTextScale") as? Int
                ?? SiteFont.defaultTextScale
        )
    }

    /// 站点显式值（nil = 跟随默认）——站点弹层回显用。
    func fontOverride(for domain: String) -> (min: Int?, family: String?, scale: Int?) {
        (settings[domain]?.minFontSize, settings[domain]?.fontFamily,
         settings[domain]?.textScale)
    }

    /// `value`：nil = 跟随全局；0 = 本站关闭；9–24 = 生效值（越界夹取）。
    func setMinFontSize(_ value: Int?, for domain: String) {
        guard var s = settings[domain] ?? (value == nil ? nil : SiteSettings(zoom: 1.0)) else { return }
        s.minFontSize = value.map { SiteFont.clampMin($0) }
        settings[domain] = s
        cleanEmpty(domain)
        save()
        objectWillChange.send()
    }

    /// `value`：nil = 跟随全局；75–200 = 本站纯文本缩放百分比（100 = 本站关闭）。
    func setTextScale(_ value: Int?, for domain: String) {
        guard var s = settings[domain] ?? (value == nil ? nil : SiteSettings(zoom: 1.0)) else { return }
        s.textScale = value.map { SiteFont.clampTextScale($0) }
        settings[domain] = s
        cleanEmpty(domain)
        save()
        objectWillChange.send()
    }

    /// `value`：nil = 跟随全局；空串 = 本站不覆盖；其余为字体族名。
    func setFontFamily(_ value: String?, for domain: String) {
        guard var s = settings[domain] ?? (value == nil ? nil : SiteSettings(zoom: 1.0)) else { return }
        s.fontFamily = value.map { SiteFont.clampFamily($0) }
        settings[domain] = s
        cleanEmpty(domain)
        save()
        objectWillChange.send()
    }

    /// 站点级静音（v0.8.80）。
    func isMuted(for domain: String) -> Bool {
        settings[domain]?.muted ?? false
    }

    func setMuted(_ muted: Bool, for domain: String) {
        guard var s = settings[domain] ?? (muted ? SiteSettings(zoom: 1.0) : nil) else { return }
        s.muted = muted
        settings[domain] = s
        cleanEmpty(domain)
        save()
        objectWillChange.send()
    }

    /// 站点级 JavaScript（v0.8.95 件 6）：nil = 跟随全局。
    func javaScript(for domain: String) -> Bool? {
        settings[domain]?.javaScript
    }

    /// 站点广告拦截豁免（v0.9.19 ①-3）。
    func adBlockExempt(for domain: String) -> Bool {
        settings[domain]?.adBlockExempt == true
    }

    func setAdBlockExempt(_ exempt: Bool, for domain: String) {
        guard var s = settings[domain] ?? (exempt ? SiteSettings(zoom: 1.0) : nil) else { return }
        s.adBlockExempt = exempt ? true : nil
        settings[domain] = s
        cleanEmpty(domain)
        save()
        objectWillChange.send()
    }

    func setJavaScript(_ enabled: Bool?, for domain: String) {
        guard var s = settings[domain] ?? (enabled == nil ? nil : SiteSettings(zoom: 1.0)) else { return }
        s.javaScript = enabled
        settings[domain] = s
        cleanEmpty(domain)
        save()
        objectWillChange.send()
    }

    func setAutoPlay(_ mode: SiteSettings.AutoPlay?, for domain: String) {
        // mode == nil 且站点本来就没记录 → 无事可做（别凭空造一条空记录）。
        guard var s = settings[domain] ?? (mode == nil ? nil : SiteSettings(zoom: 1.0)) else { return }
        s.autoPlay = mode
        settings[domain] = s
        cleanEmpty(domain)
        save()
        objectWillChange.send()
    }

    func addBlockedSelector(_ selector: String, for domain: String) {
        var s = settings[domain] ?? SiteSettings(zoom: 1.0)
        if !s.blockedSelectors.contains(selector) {
            s.blockedSelectors.append(selector)
            settings[domain] = s
            save()
            objectWillChange.send()
        }
    }

    func removeBlockedSelector(_ selector: String, for domain: String) {
        settings[domain]?.blockedSelectors.removeAll { $0 == selector }
        cleanEmpty(domain)
        save()
        objectWillChange.send()
    }

    /// 清除本站全部 UI 覆盖（缩放之外：暗色/自动播放/字体；**拦截规则
    /// 不动**——那是内容级决定，走拦截面板单独管理）。缩放由调用方走
    /// setZoom(1.0) 保持"记站点"同一条路径。UI（站点控制中心）与桥
    /// `/site-settings/clear` 共用。
    func clearOverrides(for domain: String) {
        guard settings[domain] != nil else { return }
        settings[domain]?.darkMode = false
        settings[domain]?.autoPlay = nil
        settings[domain]?.minFontSize = nil
        settings[domain]?.fontFamily = nil
        settings[domain]?.textScale = nil
        settings[domain]?.javaScript = nil
        cleanEmpty(domain)
        save()
        objectWillChange.send()
    }

    func resetAll() {
        settings.removeAll()
        save()
    }

    private func cleanEmpty(_ domain: String) {
        if let s = settings[domain], s.zoom == 1.0, !s.darkMode, s.blockedSelectors.isEmpty,
           s.autoPlay == nil, s.minFontSize == nil, s.fontFamily == nil,
           s.textScale == nil, s.javaScript == nil,
           !s.muted, !s.autoBilingual, s.adBlockExempt != true {
            settings.removeValue(forKey: domain)
        }
    }

    /// 备份用（v0.8.96 件 6）：整表读 / 整表替换。
    var allSettings: [String: SiteSettings] { settings }

    func replaceAll(_ new: [String: SiteSettings]) {
        settings = new
        save()
    }

    private func save() {
        DiskStore.save(settings, key: key)
    }
}
