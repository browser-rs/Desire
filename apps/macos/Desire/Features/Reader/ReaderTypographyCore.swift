import Foundation

/// 阅读模式排版纯逻辑（v0.9.26 ①-1，Foundation-only，进 harness）：
/// 字体族 / 版心宽度 / 对齐枚举、默认 CSS 值、夹取与全局+站点合并。
nonisolated enum ReaderTypographyCore {
    enum FontFamily: String, CaseIterable, Identifiable, Sendable {
        case system, serif, sans, mono
        var id: String { rawValue }
        var css: String {
            switch self {
            case .system: return "-apple-system, Georgia, serif"
            case .serif: return "Georgia, \"Times New Roman\", serif"
            case .sans: return "-apple-system, \"Helvetica Neue\", sans-serif"
            case .mono: return "ui-monospace, Menlo, monospace"
            }
        }
    }

    enum PageWidth: String, CaseIterable, Identifiable, Sendable {
        case narrow, normal, wide
        var id: String { rawValue }
        var maxWidth: Int {
            switch self {
            case .narrow: return 560
            case .normal: return 680
            case .wide: return 820
            }
        }
    }

    enum TextAlign: String, CaseIterable, Identifiable, Sendable {
        case left, justify
        var id: String { rawValue }
        var css: String { rawValue }
    }

    struct Values: Equatable, Sendable {
        var fontSize: Int = 18
        var theme: String = "auto"
        var lineSpacing: Double = 1.7
        var fontFamily: FontFamily = .system
        var pageWidth: PageWidth = .normal
        var textAlign: TextAlign = .left
        var customPalette: ReaderThemeCore.Palette = ReaderThemeCore.defaultPalette
    }

    static let allowedThemes: Set<String> = ["auto", "light", "sepia", "dark", "custom"]

    static func sanitized(fontSize: Int, theme: String, lineSpacing: Double,
                          fontFamily: String?, pageWidth: String?,
                          textAlign: String?,
                          customBackground: String? = nil,
                          customText: String? = nil,
                          customAccent: String? = nil) -> Values {
        let size: Int
        if fontSize > 0 {
            size = min(36, max(12, fontSize))
        } else {
            size = 18
        }
        let themeValue = allowedThemes.contains(theme) ? theme : "auto"
        let spacing = lineSpacing.isFinite ? min(3.0, max(1.0, lineSpacing)) : 1.7
        let palette = ReaderThemeCore.sanitized(ReaderThemeCore.Palette(
            background: customBackground ?? ReaderThemeCore.defaultPalette.background,
            text: customText ?? ReaderThemeCore.defaultPalette.text,
            accent: customAccent ?? ReaderThemeCore.defaultPalette.accent))
        return Values(
            fontSize: size,
            theme: themeValue,
            lineSpacing: spacing,
            fontFamily: fontFamily.flatMap(FontFamily.init(rawValue:)) ?? .system,
            pageWidth: pageWidth.flatMap(PageWidth.init(rawValue:)) ?? .normal,
            textAlign: textAlign.flatMap(TextAlign.init(rawValue:)) ?? .left,
            customPalette: palette)
    }

    /// 全局值 + 站点覆盖字典（键：fontSize/theme/lineSpacing/fontFamily/pageWidth/textAlign）。
    static func effective(global: Values, overrides: [String: String]) -> Values {
        let size = overrides["fontSize"].flatMap(Int.init) ?? global.fontSize
        let theme = overrides["theme"] ?? global.theme
        let spacing = overrides["lineSpacing"].flatMap(Double.init) ?? global.lineSpacing
        let family = overrides["fontFamily"] ?? global.fontFamily.rawValue
        let width = overrides["pageWidth"] ?? global.pageWidth.rawValue
        let align = overrides["textAlign"] ?? global.textAlign.rawValue
        let palette = ReaderThemeCore.sanitized(ReaderThemeCore.Palette(
            background: overrides["customBackground"] ?? global.customPalette.background,
            text: overrides["customText"] ?? global.customPalette.text,
            accent: overrides["customAccent"] ?? global.customPalette.accent))
        return sanitized(fontSize: size, theme: theme, lineSpacing: spacing,
                         fontFamily: family, pageWidth: width, textAlign: align,
                         customBackground: palette.background,
                         customText: palette.text,
                         customAccent: palette.accent)
    }

    /// 只返回与全局不同的键（站点覆盖只写差异）。
    static func siteOverride(settings: Values, global: Values) -> [String: String] {
        var diff: [String: String] = [:]
        if settings.fontSize != global.fontSize {
            diff["fontSize"] = String(settings.fontSize)
        }
        if settings.theme != global.theme {
            diff["theme"] = settings.theme
        }
        if settings.lineSpacing != global.lineSpacing {
            diff["lineSpacing"] = String(settings.lineSpacing)
        }
        if settings.fontFamily != global.fontFamily {
            diff["fontFamily"] = settings.fontFamily.rawValue
        }
        if settings.pageWidth != global.pageWidth {
            diff["pageWidth"] = settings.pageWidth.rawValue
        }
        if settings.textAlign != global.textAlign {
            diff["textAlign"] = settings.textAlign.rawValue
        }
        if settings.customPalette.background != global.customPalette.background {
            diff["customBackground"] = settings.customPalette.background
        }
        if settings.customPalette.text != global.customPalette.text {
            diff["customText"] = settings.customPalette.text
        }
        if settings.customPalette.accent != global.customPalette.accent {
            diff["customAccent"] = settings.customPalette.accent
        }
        return diff
    }

    static func cssVariables(_ values: Values) -> String {
        """
        --reader-font-family: \(values.fontFamily.css);
        --reader-font-size: \(values.fontSize)px;
        --reader-line-height: \(values.lineSpacing);
        --reader-page-width: \(values.pageWidth.maxWidth)px;
        --reader-text-align: \(values.textAlign.css);
        """
    }

    static func updateKey(_ values: Values) -> String {
        "\(values.fontSize)-\(values.theme)-\(values.lineSpacing)-\(values.fontFamily.rawValue)-\(values.pageWidth.rawValue)-\(values.textAlign.rawValue)-\(values.customPalette.background)-\(values.customPalette.text)-\(values.customPalette.accent)"
    }
}
