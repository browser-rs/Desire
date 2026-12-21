import SwiftUI

/// v0.9.46 W-18 离屏夹具：固定脱敏触发决策样例（不读磁盘/不指向真实目标）。
struct TriggerDecisionFixtureView: View {
    @Environment(\.appAccent) private var appAccent

    private struct Row: Identifiable {
        let id = UUID()
        let time: String
        let target: String
        let surface: String
        let source: String
        let outcome: String
        let reason: String
        let detail: String
        let run: String
    }

    private let rows: [Row] = [
        .init(time: "12:30:05", target: "deploy hook", surface: "Task", source: "webhook",
              outcome: "fired", reason: "fired", detail: "", run: "3F2A9C11"),
        .init(time: "12:29:40", target: "daily feed", surface: "Task", source: "feed",
              outcome: "filtered", reason: "filtered", detail: "dropped 3", run: ""),
        .init(time: "12:29:12", target: "daily feed", surface: "Task", source: "folder",
              outcome: "throttled", reason: "throttled", detail: "", run: ""),
        .init(time: "12:28:11", target: "publish flow", surface: "Workflow", source: "webhook",
              outcome: "accepted", reason: "accepted", detail: "", run: "8C1B7E40"),
        .init(time: "12:27:03", target: "publish flow", surface: "Workflow", source: "webhook",
              outcome: "replay-detected", reason: "replay-detected", detail: "", run: ""),
        .init(time: "12:26:50", target: "publish flow", surface: "Workflow", source: "webhook",
              outcome: "conditions-unmet", reason: "conditions-unmet", detail: "", run: ""),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "list.bullet.clipboard")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(appAccent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(String(localized: "Trigger Decisions"))
                        .font(.system(size: 13, weight: .semibold))
                    Text(String(localized: "Local, redacted, newest first · up to 200 entries"))
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(verbatim: "6 / 200")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 6) {
                HStack(spacing: 0) {
                    Text(String(localized: "All"))
                        .font(.system(size: 10.5, weight: .medium))
                        .padding(.horizontal, 10).padding(.vertical, 3)
                        .background(RoundedRectangle(cornerRadius: 5).fill(appAccent.opacity(0.18)))
                    Text(String(localized: "Tasks"))
                        .font(.system(size: 10.5))
                        .padding(.horizontal, 10).padding(.vertical, 3)
                        .foregroundStyle(.secondary)
                    Text(String(localized: "Workflows"))
                        .font(.system(size: 10.5))
                        .padding(.horizontal, 10).padding(.vertical, 3)
                        .foregroundStyle(.secondary)
                }
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.08)))
                Spacer()
                Text(String(localized: "Clear…"))
                    .font(.system(size: 10.5))
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(RoundedRectangle(cornerRadius: 5).fill(Color.secondary.opacity(0.10)))
            }
            VStack(alignment: .leading, spacing: 5) {
                ForEach(rows) { row in
                    HStack(alignment: .top, spacing: 8) {
                        Text(row.time)
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(.tertiary)
                            .frame(width: 62, alignment: .leading)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 5) {
                                Text(verbatim: row.target)
                                    .font(.system(size: 11, weight: .medium))
                                Text(row.surface)
                                    .font(.system(size: 8.5, weight: .medium))
                                    .padding(.horizontal, 4).padding(.vertical, 1)
                                    .background(Capsule().fill(Color.secondary.opacity(0.12)))
                                    .foregroundStyle(.secondary)
                                Text(verbatim: row.source)
                                    .font(.system(size: 9, design: .monospaced))
                                    .foregroundStyle(.tertiary)
                            }
                            HStack(spacing: 5) {
                                Text(verbatim: row.outcome)
                                    .font(.system(size: 9, weight: .semibold))
                                    .padding(.horizontal, 5).padding(.vertical, 1)
                                    .background(Capsule().fill(badgeColor(row.outcome).opacity(0.14)))
                                    .foregroundStyle(badgeColor(row.outcome))
                                if row.reason != row.outcome {
                                    Text(verbatim: row.reason)
                                        .font(.system(size: 9.5, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                }
                                if !row.detail.isEmpty {
                                    Text(verbatim: row.detail)
                                        .font(.system(size: 9.5))
                                        .foregroundStyle(.secondary)
                                }
                                if !row.run.isEmpty {
                                    Text(String(format: String(localized: "run %@"), row.run))
                                        .font(.system(size: 9, design: .monospaced))
                                        .foregroundStyle(.tertiary)
                                }
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(6)
                    .background(RoundedRectangle(cornerRadius: 6)
                        .fill(Color(nsColor: .controlBackgroundColor).opacity(0.5)))
                }
            }
            Spacer(minLength: 0)
            HStack {
                Text(String(localized: "No request bodies, signatures or tokens are stored."))
                    .font(.system(size: 9.5))
                    .foregroundStyle(.tertiary)
                Spacer()
                Text(String(localized: "Done"))
                    .font(.system(size: 10.5))
                    .padding(.horizontal, 10).padding(.vertical, 3)
                    .background(RoundedRectangle(cornerRadius: 5).fill(Color.secondary.opacity(0.10)))
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func badgeColor(_ outcome: String) -> Color {
        switch outcome {
        case "fired", "accepted", "queued": return .green
        case "throttled", "conditions-unmet", "filtered": return .orange
        case "replay-detected", "signature-invalid", "invalid": return .red
        default: return .secondary
        }
    }
}
