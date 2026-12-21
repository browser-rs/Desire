import SwiftUI

/// v0.9.46 P-19 离屏夹具：固定 Runbook 步骤（含备注/自动满足）+ 编辑入口。
struct PromotionRunbookEditFixtureView: View {
    @Environment(\.appAccent) private var appAccent

    private struct Row: Identifiable {
        let id = UUID()
        let title: String
        let platform: String
        let date: String
        let kindIcon: String
        let complete: Bool
        let auto: Bool
        let note: String
    }

    private let rows: [Row] = [
        .init(title: "Preview on X", platform: "X", date: "Dec 20 10:00",
              kindIcon: "square.and.pencil", complete: true, auto: false,
              note: "Design signed off on the cover."),
        .init(title: "Publish on X", platform: "X", date: "Dec 21 10:00",
              kindIcon: "paperplane", complete: true, auto: true, note: ""),
        .init(title: "Confirm cover with design", platform: "", date: "Dec 20 18:00",
              kindIcon: "checklist", complete: false, auto: false,
              note: "Waiting for legal review before scheduling."),
        .init(title: "Week-one review on X", platform: "X", date: "Dec 28 10:00",
              kindIcon: "checkmark.seal", complete: false, auto: false, note: ""),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "checklist")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(appAccent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(String(localized: "Launch Runbook"))
                        .font(.system(size: 13, weight: .semibold))
                    Text(verbatim: "v0.9.46 Release")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(String(localized: "Add Step…"))
                    .font(.system(size: 10.5, weight: .medium))
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(RoundedRectangle(cornerRadius: 5).fill(appAccent.opacity(0.16)))
                    .foregroundStyle(appAccent)
                Text(String(localized: "Regenerate…"))
                    .font(.system(size: 10.5))
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(RoundedRectangle(cornerRadius: 5).fill(Color.secondary.opacity(0.10)))
            }
            HStack(spacing: 6) {
                Text(String(format: String(localized: "%lld of %lld done"), 2, 4))
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(verbatim: "Dec 21 10:00")
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
            VStack(alignment: .leading, spacing: 5) {
                ForEach(rows) { row in
                    HStack(alignment: .top, spacing: 7) {
                        Image(systemName: row.complete ? "checkmark.square.fill" : "square")
                            .font(.system(size: 11))
                            .foregroundStyle(row.complete ? appAccent : Color.secondary)
                            .padding(.top, 2)
                            .opacity(row.auto ? 0.55 : 1)
                        Image(systemName: row.kindIcon)
                            .font(.system(size: 10))
                            .foregroundStyle(appAccent)
                            .padding(.top, 2)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 5) {
                                Text(row.title)
                                    .font(.system(size: 11.5, weight: .medium))
                                    .strikethrough(row.complete, color: .secondary)
                                if row.auto {
                                    Text(String(localized: "auto"))
                                        .font(.system(size: 8.5, weight: .medium))
                                        .foregroundStyle(.green)
                                }
                            }
                            HStack(spacing: 6) {
                                if !row.platform.isEmpty {
                                    Text(row.platform)
                                        .font(.system(size: 9.5))
                                        .foregroundStyle(.tertiary)
                                }
                                Text(row.date)
                                    .font(.system(size: 9.5, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                            if !row.note.isEmpty {
                                Text(row.note)
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        Spacer(minLength: 0)
                        HStack(spacing: 4) {
                            Image(systemName: "pencil")
                            Image(systemName: "chevron.up")
                            Image(systemName: "chevron.down")
                            Image(systemName: "trash")
                        }
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                    }
                    .padding(6)
                    .background(RoundedRectangle(cornerRadius: 6)
                        .fill(Color(nsColor: .controlBackgroundColor).opacity(0.45)))
                }
            }
            Spacer(minLength: 0)
            Text(String(localized: "Edits are validated and saved once; publishing steps still derive completion from published posts."))
                .font(.system(size: 9.5))
                .foregroundStyle(.tertiary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}
