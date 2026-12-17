import SwiftUI

/// 竞品变化历史时间线（v0.9.37 P-08）：只读展示本机历史，不提供编辑/重放。
struct CompetitorHistorySheet: View {
    @ObservedObject private var store = PromotionStore.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccent) private var appAccent
    let source: PromotionCompetitorSource
    @State private var changesOnly = true
    @State private var selectedID: UUID?

    var body: some View {
        let all = store.history(for: source.id)
        let entries = changesOnly ? all.filter { $0.kind == .changed } : all
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "binoculars.fill")
                    .foregroundStyle(appAccent)
                VStack(alignment: .leading, spacing: 1) {
                    Text(source.name)
                        .font(.headline)
                    Text(source.url)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Toggle(String(localized: "Changes only"), isOn: $changesOnly)
                    .toggleStyle(.checkbox)
                    .font(.caption)
                    .accessibilityIdentifier("promotion.competitor.history.changesOnly")
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
            Divider()
            if entries.isEmpty {
                Text(changesOnly
                     ? String(localized: "No changes recorded yet.")
                     : String(localized: "No history recorded yet."))
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(alignment: .top, spacing: 10) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 5) {
                            ForEach(entries) { entry in
                                Button {
                                    selectedID = entry.id
                                } label: {
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 5) {
                                            Text(Self.timestamp(entry.checkedAt))
                                                .font(.system(size: 10, design: .monospaced))
                                                .foregroundStyle(.secondary)
                                            Text(Self.kindLabel(entry))
                                                .font(.system(size: 9.5, weight: .semibold))
                                                .foregroundStyle(Self.kindColor(entry))
                                            if entry.kind == .changed {
                                                Text("+\(entry.addedCount) / -\(entry.removedCount)")
                                                    .font(.system(size: 9.5, design: .monospaced))
                                                    .foregroundStyle(.secondary)
                                            }
                                            Spacer(minLength: 0)
                                        }
                                        if !entry.summary.isEmpty {
                                            Text(entry.summary)
                                                .font(.system(size: 9.5))
                                                .foregroundStyle(.secondary)
                                                .lineLimit(2)
                                        }
                                    }
                                    .padding(6)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(RoundedRectangle(cornerRadius: 6)
                                        .fill(selectedID == entry.id
                                              ? appAccent.opacity(0.14)
                                              : Color(nsColor: .controlBackgroundColor).opacity(0.4)))
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("promotion.competitor.history.row.\(entry.id.uuidString)")
                            }
                        }
                    }
                    .frame(width: 310)
                    Divider()
                    detail(entries.first { $0.id == selectedID } ?? entries.first)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            }
        }
        .padding(16)
        .frame(width: 760, height: 480)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("promotion.competitor.history")
        .onAppear {
            if selectedID == nil { selectedID = entries.first?.id }
        }
    }

    @ViewBuilder
    private func detail(_ entry: CompetitorHistoryCore.ChangeRecord?) -> some View {
        if let entry {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(Self.kindLabel(entry))
                        .font(.system(size: 11, weight: .semibold))
                    if entry.legacy == true {
                        Text(String(localized: "legacy record (no excerpts)"))
                            .font(.system(size: 9.5))
                            .foregroundStyle(.orange)
                    }
                    if entry.truncated {
                        Text(String(localized: "excerpt truncated"))
                            .font(.system(size: 9.5))
                            .foregroundStyle(.orange)
                    }
                    Spacer()
                    Text(String(entry.contentHash.prefix(12)))
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(.tertiary)
                }
                Text(entry.url)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                if entry.kind == .changed {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 3) {
                            if !entry.added.isEmpty {
                                Text(String(localized: "Added"))
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(.green)
                                ForEach(Array(entry.added.enumerated()), id: \.offset) { _, line in
                                    Text("+ " + line)
                                        .font(.system(size: 10, design: .monospaced))
                                        .textSelection(.enabled)
                                }
                            }
                            if !entry.removed.isEmpty {
                                Text(String(localized: "Removed"))
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(.orange)
                                ForEach(Array(entry.removed.enumerated()), id: \.offset) { _, line in
                                    Text("- " + line)
                                        .font(.system(size: 10, design: .monospaced))
                                        .textSelection(.enabled)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                } else {
                    Text(entry.summary.isEmpty
                         ? String(localized: "No change recorded for this check.")
                         : entry.summary)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
        } else {
            EmptyView()
        }
    }

    private static func kindLabel(_ entry: CompetitorHistoryCore.ChangeRecord) -> String {
        switch entry.kind {
        case .changed: return String(localized: "changed")
        case .baseline: return String(localized: "baseline")
        case .unchanged: return String(localized: "unchanged")
        }
    }

    private static func kindColor(_ entry: CompetitorHistoryCore.ChangeRecord) -> Color {
        switch entry.kind {
        case .changed: return .orange
        case .baseline: return .secondary
        case .unchanged: return .secondary
        }
    }

    private static func timestamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale.current
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.string(from: date)
    }
}

/// 离屏快照夹具（`competitorhistory`）：固定四态历史，不读用户来源。
struct CompetitorHistoryFixtureView: View {
    let entries: [CompetitorHistoryCore.ChangeRecord]

    init() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        entries = [
            .init(id: UUID(uuidString: "88888888-8888-4888-8888-888888888881")!,
                  checkedAt: now, url: "https://example.com/pricing", contentHash: String(repeating: "a", count: 64),
                  kind: .changed, addedCount: 2, removedCount: 1, totalLines: 42,
                  summary: "+ pricing: Pro $19 → $21 · - legacy plan $9",
                  added: ["pricing: Pro $21", "features: team SSO"],
                  removed: ["legacy plan $9"], truncated: false, usedView: true),
            .init(id: UUID(uuidString: "88888888-8888-4888-8888-888888888882")!,
                  checkedAt: now.addingTimeInterval(-86_400), url: "https://example.com/pricing",
                  contentHash: String(repeating: "b", count: 64),
                  kind: .unchanged, addedCount: 0, removedCount: 0, totalLines: 42,
                  summary: "", added: [], removed: [], truncated: false, usedView: true),
            .init(id: UUID(uuidString: "88888888-8888-4888-8888-888888888883")!,
                  checkedAt: now.addingTimeInterval(-2 * 86_400), url: "https://example.com/pricing",
                  contentHash: String(repeating: "c", count: 64),
                  kind: .baseline, addedCount: 0, removedCount: 0, totalLines: 42,
                  summary: "First snapshot (42 lines)", added: [], removed: [],
                  truncated: false, usedView: true),
            .init(id: UUID(uuidString: "88888888-8888-4888-8888-888888888884")!,
                  checkedAt: now.addingTimeInterval(-3 * 86_400), url: "https://example.com/pricing",
                  contentHash: "", kind: .changed, addedCount: 0, removedCount: 0, totalLines: 0,
                  summary: "legacy change summary", added: [], removed: [],
                  truncated: false, usedView: false, legacy: true),
        ]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "binoculars.fill")
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Market Watch · Pricing page")
                        .font(.headline)
                    Text("https://example.com/pricing")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(String(localized: "Changes only"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            ForEach(entries) { entry in
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text("2026-12-18 09:20")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.secondary)
                            Text(entry.kind.rawValue)
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(entry.kind == .changed ? Color.orange : Color.secondary)
                            if entry.kind == .changed {
                                Text("+\(entry.addedCount) / -\(entry.removedCount)")
                                    .font(.system(size: 9.5, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                            if entry.legacy == true {
                                Text(String(localized: "legacy record (no excerpts)"))
                                    .font(.system(size: 9))
                                    .foregroundStyle(.orange)
                            }
                        }
                        Text(entry.summary.isEmpty ? "—" : entry.summary)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .padding(6)
                .background(RoundedRectangle(cornerRadius: 6)
                    .fill(Color(nsColor: .controlBackgroundColor).opacity(0.5)))
            }
            Text(String(localized: "Excerpts are stored only on this Mac and are never synced."))
                .font(.system(size: 9.5))
                .foregroundStyle(.tertiary)
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("promotion.competitor.history.fixture")
    }
}
