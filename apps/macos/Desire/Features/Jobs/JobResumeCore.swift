import Foundation

/// 中断作业恢复的纯逻辑（v0.9.8 件 ④-2，Foundation-only）。
/// 本版只有后台命令有持久化 CommandSpec，可安全重启；其它类型只提示不自动跑。
nonisolated enum JobResumeCore {
    static func resumable(kind: JobRecord.Kind, hasSpec: Bool) -> Bool {
        kind == .command && hasSpec
    }

    /// 启动补交付文案；无中断返回 nil。
    static func summary(interrupted: [JobRecord]) -> String? {
        guard !interrupted.isEmpty else { return nil }
        let resumable = interrupted.filter { $0.resumable == true }.count
        if resumable == 0 {
            return String(localized: "\(interrupted.count) task(s) were interrupted when Desire quit; none can be resumed automatically.")
        }
        return String(localized: "\(interrupted.count) task(s) were interrupted when Desire quit; \(resumable) can be resumed from the Jobs panel.")
    }
}
