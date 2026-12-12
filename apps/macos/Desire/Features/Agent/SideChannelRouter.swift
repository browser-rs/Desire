import Foundation

/// 后台旁路调用的档案选择（v0.9.19 ②-3，纯逻辑进 harness）。
///
/// 语义摘要 / 教训提炼 / 技能补丁三个旁路此前硬性要求"配置了备用档案"，
/// 没配就整段跳过——用户不配备用档时永远拿不到语义摘要。路由改为
/// 专用旁路档 → 备用档 → 当前档；前三者各自按"自带 Key 才可用"在调用方过滤，
/// active 永远兜底（与翻译/简报等既有旁路的 `bypassPreferences() ?? preference`
/// 同一语义）。
nonisolated enum SideChannelRouter {
    enum Lane: String, Equatable {
        case bypass
        case fallback
        case active
    }

    /// 候选顺序（去重；active 永远在最后）。
    static func lanes(hasBypass: Bool, hasFallback: Bool) -> [Lane] {
        var lanes: [Lane] = []
        if hasBypass { lanes.append(.bypass) }
        if hasFallback { lanes.append(.fallback) }
        lanes.append(.active)
        return lanes
    }
}
