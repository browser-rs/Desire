import Foundation

/// Agent 副作用动作审计记录（v0.8.1）。
///
/// 文件写入/编辑保存**动作后**的 SHA-256 与（可选）动作前快照路径：
/// - 撤销前先比对当前文件哈希，用户/其他工具改过就拒绝覆盖（不猜）；
/// - `existedBefore=false` 的撤销 = 删除新文件，同样先比对哈希。
nonisolated struct AgentActionRecord: Identifiable, Codable, Equatable {
    let id: UUID
    var tool: String
    var kind: Kind
    var host: String?
    var summary: String
    var path: String?
    var backupPath: String?
    var existedBefore: Bool
    var undoable: Bool
    var afterSHA256: String?
    var createdAt: Date
    var undoneAt: Date?
    /// v0.9.22 ③-1：页面编辑挂在哪个标签页 / 哪一批 journal 批次。
    /// 撤销/重做按记录找回原页面，不再依赖"当前选中标签页"。旧文件缺键 = nil。
    var tabID: UUID? = nil
    var batchID: String? = nil

    enum Kind: String, Codable, CaseIterable {
        case fileWrite
        case fileEdit
        /// v0.9.5：editDocument（docx/xlsx/pptx）写回；整文件快照可撤销。
        case officeEdit
        case workflowRun
        case download
        case approval
        /// 页面编辑（v0.9.19 ③-1）：没有文件路径，撤销走网页 journal。
        case pageEdit
        case other
    }

    var isUndone: Bool { undoneAt != nil }
    var canUndo: Bool {
        guard undoable, !isUndone else { return false }
        return kind == .pageEdit || path != nil
    }
}
