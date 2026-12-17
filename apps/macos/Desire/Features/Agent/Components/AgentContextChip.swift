import SwiftUI

/// 输入栏的上下文占用 chip：摆在模型选择器左侧（思考等级在右侧）。
/// 数据与头部状态行**同源**（`AgentSessionStore.contextFraction`，口径 =
/// compactForContext 的字符数 / 预算），不另算一套。60% 橙、85% 红。
struct AgentContextChip: View {
    @ObservedObject var store: AgentSessionStore
    var onOpenArchive: (() -> Void)? = nil
    /// 点击弹出 /context 内容（v0.8.75 批 1）：占用构成、压缩状态、分层账
    /// 一眼可见——不再需要打字才能查。popover 而非 sheet：轻、Esc/点外即关。
    @State private var showOverview = false

    var body: some View {
        // **常显**：0% 也是有效信息（用户明确要求三件套常在——曾按"≥2% 才显示"
        // 做，新对话直接看不见这个 chip，用户截图追问"上下文容量也没有啊"）。
        HStack(spacing: 3) {
            Image(systemName: store.contextFraction >= 0.6 ? "exclamationmark.triangle.fill" : "gauge.medium")
                .font(.system(size: 9))
            Text(verbatim: "\(Int((store.contextFraction * 100).rounded()))%")
                .font(.system(size: 10, design: .monospaced))
        }
        .foregroundStyle(color)
        .padding(.horizontal, 9)
        .frame(height: 26)
        .background(
            Capsule().fill(Color(nsColor: .controlBackgroundColor).opacity(0.6))
        )
        .overlay(
            Capsule().stroke(Color(nsColor: .separatorColor).opacity(0.4), lineWidth: 0.5)
        )
        .help(helpText)
        .onTapGesture { showOverview = true }
        .popover(isPresented: $showOverview, arrowEdge: .bottom) {
            AgentContextOverviewPanel(
                text: store.contextOverviewText(),
                lastCompaction: store.lastCompaction,
                archiveCount: store.archiveStats().count,
                onOpenArchive: onOpenArchive.map { open in {
                    showOverview = false
                    open()
                } })
        }
    }

    private var color: Color {
        if store.contextFraction >= 0.85 { return .red }
        if store.contextFraction >= 0.6 { return .orange }
        return .secondary
    }

    private var helpText: String {
        var text = String(localized: "Context") + String(format: " %d%%", Int((store.contextFraction * 100).rounded()))
        if store.lastPromptTokens > 0 {
            text += String(format: " · ≈%.1fk tokens", Double(store.lastPromptTokens) / 1000)
        }
        if store.contextFraction >= 0.6 {
            text += " · " + String(localized: "Context is getting long — /new starts a fresh conversation")
        }
        return text
    }
}

/// /context 内容的 popover 面板（v0.8.75 批 1）：独立子视图——主 body 复杂度
/// 会让编译器 type-check 超时（既有坑）。
private struct AgentContextOverviewPanel: View {
    let text: String
    let lastCompaction: CompactionRecord?
    let archiveCount: Int
    let onOpenArchive: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Context overview")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
            Text(text)
                .font(.system(size: 11, design: .monospaced))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            Divider()
            if let record = lastCompaction {
                Text(String(localized: "Last compaction · \(record.trigger) · kept \(record.keptCount) · archived \(record.droppedCount)"))
                    .font(.system(size: 11, weight: .medium))
                    .accessibilityIdentifier("agent.context.compaction.summary")
                Text(String(localized: "\(record.beforeChars) → \(record.afterChars) chars · \(record.digestSource) summary · retention \(record.retentionCount)"))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            } else {
                Text("No compaction record yet (legacy conversation).")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("agent.context.compaction.summary")
            }
            HStack(spacing: 8) {
                Text(String(localized: "\(archiveCount) archived turn(s)"))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("agent.context.archive.count")
                Spacer()
                if let onOpenArchive {
                    Button(String(localized: "View Archive")) { onOpenArchive() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .accessibilityIdentifier("agent.context.archive.open")
                }
            }
        }
        .padding(14)
        .frame(width: 430)
    }
}

/// 离屏快照 fixture：固定压缩记录 + 归档计数（数据在 init 备好，不读 store）。
struct AgentContextCompactionFixtureView: View {
    private let record = CompactionRecord(
        at: Date(timeIntervalSince1970: 1_800_000_000), trigger: "auto",
        targetBudget: 76_800, beforeChars: 34_200, afterChars: 11_800,
        keptCount: 18, droppedCount: 42, digestSource: "semantic",
        retentionCount: 3)

    var body: some View {
        SettingsContainer {
            VStack(alignment: .leading, spacing: 10) {
                Text("Context · 72% of 128k · Compaction active")
                    .font(.system(size: 12, weight: .semibold))
                Text(String(localized: "Last compaction · \(record.trigger) · kept \(record.keptCount) · archived \(record.droppedCount)"))
                    .font(.system(size: 11, weight: .medium))
                    .accessibilityIdentifier("agent.context.compaction.summary")
                Text(String(localized: "\(record.beforeChars) → \(record.afterChars) chars · \(record.digestSource) summary · retention \(record.retentionCount)"))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                HStack {
                    Text(String(localized: "\(record.droppedCount) archived turn(s)"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(String(localized: "View Archive")) {}
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
            }
            .padding(16)
        }
        .frame(width: 430, height: 220)
    }
}
