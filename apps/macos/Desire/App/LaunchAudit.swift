import Foundation
import os

/// 启动路径审计（v0.8.6）：把散在三处的 "launch phase" lap 汇进同一个内存
/// 记录器，首窗出现时打印 **top 5 耗时步骤** + 预算判定（700ms，ROADMAP
/// 口径）。只做日志，不做 UI。Debug/Release 都打（Release 现场排查启动慢
/// 同样需要；仅两行，噪音可忽略）。
@MainActor
enum LaunchAudit {
    static let budgetMs: Double = 700

    private struct Mark {
        let name: String
        let at: Date
    }

    private nonisolated(unsafe) static var marks: [Mark] = []
    private nonisolated(unsafe) static var summarized = false

    /// 记一个阶段（与既有 lap 日志同点调用）。时间用真钟。
    static func mark(_ name: String) {
        marks.append(Mark(name: name, at: Date()))
    }

    /// 诊断包快照（v0.8.8 基础件 7）：启动审计的可序列化视图——
    /// 总耗时、逐阶段耗时、预算判定。summarize 前调用返回空。
    static func snapshot() -> [String: Any] {
        guard !marks.isEmpty else { return [:] }
        var steps: [[String: Any]] = []
        // 首窗之后还会有 mark（第二次 ContentView.init、窗口自愈的 heal.*）：总时长
        // 只算到"first window"，首窗之后另列。v0.8.94 件 9——此前算到最后一个 mark，
        // perf-probe 在启动 4 秒后读数会把自愈/二次建窗算进"启动耗时"（冷样本
        // 457 / 816ms 的 816 就是它，真正的首窗审计没超预算）。
        let windowIndex = marks.firstIndex { $0.name == "first window" }
        let head = windowIndex.map { Array(marks[...$0]) } ?? marks
        var previous = DesireApp.launchStart
        for m in head {
            steps.append(["name": m.name,
                          "ms": Int(m.at.timeIntervalSince(previous) * 1000)])
            previous = m.at
        }
        let total = previous.timeIntervalSince(DesireApp.launchStart) * 1000
        var postWindow: [[String: Any]] = []
        if let windowIndex {
            var last = marks[windowIndex].at
            for m in marks[(windowIndex + 1)...] {
                postWindow.append(["name": m.name,
                                   "ms": Int(m.at.timeIntervalSince(last) * 1000)])
                last = m.at
            }
        }
        return ["totalMs": Int(total),
                "budgetMs": Int(budgetMs),
                "overBudget": total > budgetMs,
                "steps": steps,
                "postWindow": postWindow]
    }

    /// 首窗出现时调用一次：打印总耗时、top 5 步骤（相邻 mark 的差分）、
    /// 超预算标红（fault 级）。幂等。
    static func summarize() {
        guard !summarized else { return }
        summarized = true
        guard !marks.isEmpty else { return }

        let start = DesireApp.launchStart
        var steps: [(String, Double)] = []
        var previous = start
        for m in marks {
            steps.append((m.name, m.at.timeIntervalSince(previous) * 1000))
            previous = m.at
        }
        let total = previous.timeIntervalSince(start) * 1000
        let lastWindowGap = Date().timeIntervalSince(previous) * 1000
        let top = steps.sorted { $0.1 > $1.1 }.prefix(5)

        var lines = ["launch audit: total \(Int(total))ms (budget \(Int(budgetMs))ms)"]
        for (name, ms) in top {
            lines.append("  \(name): \(Int(ms))ms")
        }
        if lastWindowGap > 5 {
            lines.append("  (first window): \(Int(lastWindowGap))ms")
        }
        let text = lines.joined(separator: "\n")
        if total > budgetMs {
            Log.app.fault("launch audit OVER BUDGET ⚠️\n\(text, privacy: .public)")
        } else {
            Log.app.info("\(text, privacy: .public)")
        }
    }
}
