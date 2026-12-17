import Foundation

/// `desire://` 内置 URL 的加载策略（Foundation-only，进 harness）。
/// 内置页面由 SwiftUI 渲染，绝不能把 desire:// 交给 WKWebView：在
/// navigationDelegate 尚未挂载时 WebKit 会按外部 scheme 调 LaunchServices，
/// 把 desire://tools/videoEditor 交给 /Applications 的正式版（2026-12-17 实测）。
nonisolated enum InternalURLPolicy {
    static let scheme = "desire"

    static func isInternal(_ raw: String?) -> Bool {
        guard let raw else { return false }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), let scheme = url.scheme?.lowercased() else {
            return false
        }
        return scheme == Self.scheme
    }

    /// true = 可以交给 WKWebView.load；desire:// 一律 false（由 InternalPages 路由）。
    static func shouldLoadInWebView(_ raw: String?) -> Bool {
        guard let raw, let url = URL(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = url.scheme?.lowercased(), !scheme.isEmpty else { return true }
        return scheme != Self.scheme
    }
}
