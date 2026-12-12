import Foundation

/// DPP 步骤/档案清单（v0.9.19 ⑩）：schema、校验器与执行器共用的唯一清单。
/// 执行器仍按字符串 switch（DSL 是开放集合），但新增步骤/档案时先改这里，
/// `tools/dpp_consistency.py` 会断言 `docs/dpp-schema.json` 与之一致。
nonisolated enum DPPStepCatalog {
    /// pageAction / pageUndo 前向执行器支持的步骤（大小写按 DSL）。
    static let forwardOps: [String] = [
        "fill", "click", "select", "mcp", "navigate",
        "waitForText", "waitFor", "hover", "pressKey", "upload",
    ]
    /// undo 步骤里禁止出现的操作（离开本页或使用宿主能力）。
    static let undoForbiddenOps: [String] = ["navigate", "open", "upload", "mcp"]
    /// 已约定的 profile（ops = 运营页契约，见 DPPOpsContract）。
    static let profiles: [String] = [
        "chat", "catalog", "forms", "checkout", "monitor", "workbench", "ops",
    ]
}
