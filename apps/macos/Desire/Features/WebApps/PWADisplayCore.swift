import Foundation

/// PWA display/theme 的纯逻辑（v0.9.15 ①-2，Foundation-only）。
///
/// manifest 的 display 只影响 Web App 窗口 chrome；不改变主浏览器标签。
nonisolated enum PWADisplayCore {
    enum ChromeMode: String, Equatable, Sendable {
        /// 完整：返回/前进/刷新/标题/外部打开/关闭。
        case full
        /// 精简：返回/标题/关闭。
        case minimal
        /// 隐藏：悬停/⌘⇧C 才临时显示。
        case hidden
    }

    static let allowedDisplays: Set<String> = [
        "browser", "minimal-ui", "standalone", "fullscreen",
    ]

    static func normalizedDisplay(_ raw: String?) -> String {
        let value = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return allowedDisplays.contains(value) ? value : "browser"
    }

    static func chromeMode(display: String?) -> ChromeMode {
        switch normalizedDisplay(display) {
        case "standalone", "fullscreen": return .hidden
        case "minimal-ui": return .minimal
        default: return .full
        }
    }

    /// 归一化 #RRGGBB；#RGB 展开；非法返回 nil。
    static func normalizedHex(_ raw: String?) -> String? {
        guard var text = raw?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(),
              text.hasPrefix("#") else { return nil }
        text.removeFirst()
        if text.count == 3 {
            text = text.map { "\($0)\($0)" }.joined()
        }
        guard text.count == 6, text.allSatisfy({ $0.isHexDigit }) else { return nil }
        return "#" + text
    }

    /// 按 WCAG 相对亮度选黑/白前景，保证标题栏可读。
    static func foregroundHex(forBackground raw: String?) -> String {
        guard let hex = normalizedHex(raw), let value = Int(hex.dropFirst(), radix: 16) else {
            return "#000000"
        }
        let red = Double((value >> 16) & 0xFF) / 255
        let green = Double((value >> 8) & 0xFF) / 255
        let blue = Double(value & 0xFF) / 255
        func linear(_ component: Double) -> Double {
            component <= 0.03928 ? component / 12.92
                : pow((component + 0.055) / 1.055, 2.4)
        }
        let luminance = 0.2126 * linear(red) + 0.7152 * linear(green)
            + 0.0722 * linear(blue)
        return luminance > 0.45 ? "#000000" : "#FFFFFF"
    }

    /// 窗口内容背景：themeColor 优先，其次 manifest backgroundColor，最后系统色。
    static func backgroundColor(themeColor: String?, backgroundColor: String?) -> String? {
        normalizedHex(themeColor) ?? normalizedHex(backgroundColor)
    }
}
