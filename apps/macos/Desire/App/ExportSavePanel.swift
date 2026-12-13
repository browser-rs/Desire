import AppKit
import UniformTypeIdentifiers

/// 另存面板（v0.9.21 ⑦-1b）：新加的导出入口统一从这里取目标路径。
///
/// 封闭实例里由桥预设"下一次另存到哪"（`POST /diag/save-panel`，仅 DEBUG）——面板
/// 不弹出、直接返回该路径，导出流程因此可以全自动验证；其余情况照常弹 NSSavePanel。
/// 预设的目标取一次即清，不会串到下一次导出。
@MainActor
enum ExportSavePanel {
    private static var automationTarget: URL?

    /// 桥预设目标；`nil` = 清除。
    static func setAutomationTarget(_ url: URL?) {
        automationTarget = url
    }

    /// 返回目标路径；用户取消返回 nil。
    static func pick(defaultName: String, types: [UTType]) -> URL? {
        if let target = automationTarget {
            automationTarget = nil
            return target
        }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = defaultName
        panel.allowedContentTypes = types
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        return url
    }
}
