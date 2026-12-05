import Foundation

/// 定时任务域的备份载荷（v0.8.96 件 6）：任务 + 作业模板（运行记录是历史，不备份）。
nonisolated struct ScheduleBackupPayload: Codable {
    var tasks: [AgentScheduler.ScheduledTask] = []
    var templates: [JobTemplate] = []
}

/// 技能域的备份载荷（v0.8.96 件 6）：每个技能的相对路径 → 文本内容。
/// 导入走 `SkillStore.importArchive`（元数据/哈希由 store 重算）。
nonisolated struct SkillBackupEntry: Codable, Equatable {
    var name: String
    var files: [String: String]
}
