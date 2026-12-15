import Foundation

/// 阅读器自定义配色纯逻辑（v0.9.27 ①-1，Foundation-only，进 harness）：
/// HEX 归一化、WCAG 对比度、配色清洗、四档主题 CSS 与自定义主题 CSS。
nonisolated enum ReaderThemeCore {
    struct Palette: Equatable, Sendable {
        var background: String
        var text: String
        var accent: String
    }

    static let defaultPalette = Palette(background: "#FBF7EE", text: "#2B2620", accent: "#2F6FEB")
    static let lowContrastThreshold = 3.0

    /// `#RGB` → `#RRGGBB` 大写；`#RRGGBB` 大写；非法返回 nil。
    static func normalizeHex(_ raw: String?) -> String? {
        guard var value = raw?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(),
              value.hasPrefix("#") else { return nil }
        value.removeFirst()
        guard value.allSatisfy({ ch in
            ("0"..."9").contains(ch) || ("A"..."F").contains(ch)
        }) else { return nil }
        if value.count == 3 {
            value = value.map { "\($0)\($0)" }.joined()
        }
        guard value.count == 6 else { return nil }
        return "#" + value
    }

    /// 非法颜色回默认配色（逐分量）。
    static func sanitized(_ palette: Palette) -> Palette {
        Palette(background: normalizeHex(palette.background) ?? defaultPalette.background,
                text: normalizeHex(palette.text) ?? defaultPalette.text,
                accent: normalizeHex(palette.accent) ?? defaultPalette.accent)
    }

    /// WCAG 2.1 对比度（1...21）。任一颜色非法时退回默认配色对应分量。
    static func contrastRatio(text: String, background: String) -> Double {
        let fg = normalizeHex(text) ?? defaultPalette.text
        let bg = normalizeHex(background) ?? defaultPalette.background
        let l1 = relativeLuminance(fg)
        let l2 = relativeLuminance(bg)
        let lighter = max(l1, l2)
        let darker = min(l1, l2)
        return (lighter + 0.05) / (darker + 0.05)
    }

    /// 对比度 < 3:1 时给出提示文案；否则 nil。
    static func warning(palette: Palette) -> String? {
        let clean = sanitized(palette)
        let ratio = contrastRatio(text: clean.text, background: clean.background)
        guard ratio < lowContrastThreshold else { return nil }
        return String(format: String(localized: "Low contrast (%.1f:1) — text may be hard to read"), ratio)
    }

    /// 主题 CSS：auto/light/sepia/dark 与旧主题输出一致；custom 使用配色并派生
    /// pre/code 底色（background + 8% text）与 blockquote（background + 65% text）。
    static func css(theme: String, palette: Palette = defaultPalette) -> String {
        switch theme {
        case "light":
            return "body { color: #1a1a1a; background: #ffffff; } a { color: #007aff; } pre, code { background: #f5f5f5; } blockquote { color: #555; }"
        case "sepia":
            return "body { color: #4a4234; background: #f4ecd8; } a { color: #9a6b00; } pre, code { background: #e8dcc0; } blockquote { color: #7a6a52; }"
        case "dark":
            return "body { color: #e0e0e0; background: #1c1c1e; } a { color: #5ac8fa; } pre, code { background: #2c2c2e; } blockquote { color: #aaa; }"
        case "custom":
            let clean = sanitized(palette)
            let codeBackground = mix(clean.background, clean.text, ratio: 0.08)
            let quoteColor = mix(clean.background, clean.text, ratio: 0.65)
            return "body { color: \(clean.text); background: \(clean.background); } a { color: \(clean.accent); } pre, code { background: \(codeBackground); } blockquote { color: \(quoteColor); }"
        default:
            return [
                "body { color: #1a1a1a; background: transparent; }",
                "a { color: #007aff; }",
                "pre, code { background: #f5f5f5; }",
                "blockquote { color: #555; }",
                "@media (prefers-color-scheme: dark) {",
                "    body { color: #e0e0e0; background: #1c1c1e; }",
                "    a { color: #5ac8fa; }",
                "    pre, code { background: #2c2c2e; }",
                "    blockquote { color: #aaa; }",
                "}",
            ].joined(separator: "\n")
        }
    }

    /// 两个合法 HEX 按 ratio 线性混合（ratio 为第二个颜色的权重），返回大写 HEX。
    static func mix(_ first: String, _ second: String, ratio: Double) -> String {
        let a = rgb(normalizeHex(first) ?? defaultPalette.background)
        let b = rgb(normalizeHex(second) ?? defaultPalette.text)
        let t = min(1, max(0, ratio))
        func channel(_ x: Int, _ y: Int) -> Int {
            Int((Double(x) * (1 - t) + Double(y) * t).rounded())
        }
        return String(format: "#%02X%02X%02X", channel(a.0, b.0), channel(a.1, b.1), channel(a.2, b.2))
    }

    private static func rgb(_ hex: String) -> (Int, Int, Int) {
        let digits = Array(hex.dropFirst())
        func byte(_ index: Int) -> Int {
            Int(String(digits[index...index + 1]), radix: 16) ?? 0
        }
        return (byte(0), byte(2), byte(4))
    }

    private static func relativeLuminance(_ hex: String) -> Double {
        let (r, g, b) = rgb(hex)
        func linear(_ value: Int) -> Double {
            let s = Double(value) / 255.0
            return s <= 0.03928 ? s / 12.92 : pow((s + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
    }
}
