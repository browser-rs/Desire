import Foundation

/// 悬浮球「打开形式」：普通单击悬浮球时展开哪一块面板。
///
/// 只决定单击入口；长按始终兜底经典全能力触盘，拖动 / 拖入链接 / 双击语音不变。
/// 持久化缺省或无法识别的值一律回退 `.hub`，旧偏好与旧数据保持原行为。
nonisolated enum BallOpenMode: String, CaseIterable, Identifiable, Equatable, Sendable {
    case hub
    case webApps
    case internalPages
    case tabs
    case quickSearch
    case commands

    var id: String { rawValue }

    static let defaultMode: BallOpenMode = .hub

    /// 解码原始值：nil / 未知值回退经典触盘。
    static func decode(_ raw: String?) -> BallOpenMode {
        guard let raw, let mode = BallOpenMode(rawValue: raw) else { return defaultMode }
        return mode
    }

    var displayName: String {
        switch self {
        case .hub: String(localized: "Classic Hub")
        case .webApps: String(localized: "Web Apps")
        case .internalPages: String(localized: "Built-in Pages")
        case .tabs: String(localized: "Quick Tabs")
        case .quickSearch: String(localized: "Quick Search")
        case .commands: String(localized: "Quick Commands")
        }
    }

    var subtitle: String {
        switch self {
        case .hub:
            String(localized: "The 2×2 radial hub; long-press opens all actions.")
        case .webApps:
            String(localized: "Installed Web Apps, most recently used first.")
        case .internalPages:
            String(localized: "Built-in desire:// pages — tools, debugger, VideoPro, settings and more.")
        case .tabs:
            String(localized: "Tabs in this window — filter, switch or open a new one.")
        case .quickSearch:
            String(localized: "A focused input to search the web or ask the Agent.")
        case .commands:
            String(localized: "Searchable browser commands, recent ones first.")
        }
    }

    var icon: String {
        switch self {
        case .hub: "circle.circle"
        case .webApps: "square.grid.2x2"
        case .internalPages: "square.stack.3d.up"
        case .tabs: "rectangle.stack"
        case .quickSearch: "magnifyingglass"
        case .commands: "command"
        }
    }
}
