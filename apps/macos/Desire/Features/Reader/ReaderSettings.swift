import Foundation

/// 阅读器设置（0.3.7；v0.9.26 ①-1 加字体/版心/对齐）：UserDefaults 持久化。
/// 持久化不进 View 文件（ARCH-3）；纯逻辑默认值/夹取在 ReaderTypographyCore。
struct ReaderSettings {
    var fontSize: Int = 18
    var theme: Theme = .auto
    var lineSpacing: Double = 1.7
    var fontFamily: ReaderTypographyCore.FontFamily = .system
    var pageWidth: ReaderTypographyCore.PageWidth = .normal
    var textAlign: ReaderTypographyCore.TextAlign = .left
    /// 自定义配色（v0.9.27 ①-1）：Optional 存储，读取缺键回默认。
    var customBackground: String? = nil
    var customText: String? = nil
    var customAccent: String? = nil

    enum Theme: String, CaseIterable, Identifiable {
        case auto, light, sepia, dark, custom
        var id: String { rawValue }
    }

    static let siteKeys = ["fontSize", "theme", "lineSpacing",
                           "fontFamily", "pageWidth", "textAlign",
                           "customBackground", "customText", "customAccent"]

    var customPalette: ReaderThemeCore.Palette {
        ReaderThemeCore.sanitized(ReaderThemeCore.Palette(
            background: customBackground ?? ReaderThemeCore.defaultPalette.background,
            text: customText ?? ReaderThemeCore.defaultPalette.text,
            accent: customAccent ?? ReaderThemeCore.defaultPalette.accent))
    }

    var values: ReaderTypographyCore.Values {
        ReaderTypographyCore.Values(fontSize: fontSize, theme: theme.rawValue,
                                    lineSpacing: lineSpacing, fontFamily: fontFamily,
                                    pageWidth: pageWidth, textAlign: textAlign,
                                    customPalette: customPalette)
    }

    static func from(_ values: ReaderTypographyCore.Values) -> ReaderSettings {
        ReaderSettings(fontSize: values.fontSize,
                       theme: Theme(rawValue: values.theme) ?? .auto,
                       lineSpacing: values.lineSpacing,
                       fontFamily: values.fontFamily,
                       pageWidth: values.pageWidth,
                       textAlign: values.textAlign,
                       customBackground: values.customPalette.background,
                       customText: values.customPalette.text,
                       customAccent: values.customPalette.accent)
    }

    static func load() -> ReaderSettings {
        let d = AppPrefs.defaults
        let values = ReaderTypographyCore.sanitized(
            fontSize: d.object(forKey: "reader.fontSize") as? Int ?? 18,
            theme: d.string(forKey: "reader.theme") ?? "auto",
            lineSpacing: d.object(forKey: "reader.lineSpacing") as? Double ?? 1.7,
            fontFamily: d.string(forKey: "reader.fontFamily"),
            pageWidth: d.string(forKey: "reader.pageWidth"),
            textAlign: d.string(forKey: "reader.textAlign"),
            customBackground: d.string(forKey: "reader.custom.background"),
            customText: d.string(forKey: "reader.custom.text"),
            customAccent: d.string(forKey: "reader.custom.accent"))
        return from(values)
    }

    /// 站点级覆盖（v0.7.29；v0.9.26 接新字段）：没有覆盖时跟随全局。
    static func load(host: String?) -> ReaderSettings {
        let global = load()
        guard let host, !host.isEmpty else { return global }
        return from(effectiveValues(global: global.values, host: host))
    }

    static func siteOverrides(host: String) -> [String: String] {
        let prefix = "reader.site.\(host.lowercased())."
        let d = AppPrefs.defaults
        var overrides: [String: String] = [:]
        for key in siteKeys {
            if let text = d.string(forKey: prefix + key) {
                overrides[key] = text
            }
        }
        if let size = d.object(forKey: prefix + "fontSize") as? Int {
            overrides["fontSize"] = String(size)
        }
        if let spacing = d.object(forKey: prefix + "lineSpacing") as? Double {
            overrides["lineSpacing"] = String(spacing)
        }
        return overrides
    }

    static func effectiveValues(global: ReaderTypographyCore.Values,
                                host: String) -> ReaderTypographyCore.Values {
        ReaderTypographyCore.effective(global: global, overrides: siteOverrides(host: host))
    }

    func save() {
        let d = AppPrefs.defaults
        d.set(fontSize, forKey: "reader.fontSize")
        d.set(theme.rawValue, forKey: "reader.theme")
        d.set(lineSpacing, forKey: "reader.lineSpacing")
        d.set(fontFamily.rawValue, forKey: "reader.fontFamily")
        d.set(pageWidth.rawValue, forKey: "reader.pageWidth")
        d.set(textAlign.rawValue, forKey: "reader.textAlign")
        let palette = customPalette
        d.set(palette.background, forKey: "reader.custom.background")
        d.set(palette.text, forKey: "reader.custom.text")
        d.set(palette.accent, forKey: "reader.custom.accent")
    }

    /// 把当前设置钉在该站点（只写与全局不同的键；相同项移除覆盖）。
    func saveForSite(_ host: String?) {
        guard let host, !host.isEmpty else { return }
        let prefix = "reader.site.\(host.lowercased())."
        let d = AppPrefs.defaults
        let diff = ReaderTypographyCore.siteOverride(settings: values,
                                                      global: ReaderSettings.load().values)
        for key in Self.siteKeys {
            d.removeObject(forKey: prefix + key)
        }
        for (key, value) in diff {
            d.set(value, forKey: prefix + key)
        }
    }

    static func clearSiteOverride(_ host: String?) {
        guard let host, !host.isEmpty else { return }
        let prefix = "reader.site.\(host.lowercased())."
        let d = AppPrefs.defaults
        for key in siteKeys {
            d.removeObject(forKey: prefix + key)
        }
    }
}
