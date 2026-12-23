import SwiftUI

/// Agent 窗口（原生 NavigationSplitView）里，目的地页统一由系统 toolbar 承担
/// 唯一的顶部 header，不再在页面内容顶部画第二套自定义 header。浏览器内嵌
/// 面板（AgentPanel 自带返回按钮的子页）保持原 header。
private struct AgentHidesPageHeaderKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var hidesAgentPageHeader: Bool {
        get { self[AgentHidesPageHeaderKey.self] }
        set { self[AgentHidesPageHeaderKey.self] = newValue }
    }
}
