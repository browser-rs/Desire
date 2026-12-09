import AppKit
import SwiftUI

/// 监视中心（v0.8.0）：所有 PageWatch 的状态 + 最近变化 + 一键检查/复制摘要。
struct PageWatchCenterSheet: View {
    @ObservedObject private var store = PageWatchStore.shared
    @Environment(\.dismiss) private var dismiss

    @State private var digest = PageWatchDigest.Summary(text: "", changed: 0, errors: 0, alerts: 0)
    @State private var copied = false
    /// 展开的 watch（v0.9.1 件 5：展开看最近变更的增删摘录）。
    @State private var expanded: Set<UUID> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Page Watch Center")
                        .font(.system(size: 17, weight: .semibold))
                    Text("\(store.watches.count) watched · \(digest.changed) changed · \(digest.alerts) alert(s) · \(digest.errors) error(s) in 24h")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Close") { dismiss() }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
            }

            if store.watches.isEmpty {
                Text("No page watches yet. Add one in Settings ▸ Page Watch.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(store.watches) { watch in
                            row(watch)
                            Divider().opacity(0.4)
                        }
                    }
                }
            }

            HStack {
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(digest.text, forType: .string)
                    copied = true
                    Task { @MainActor in
                        try? await Task.sleep(for: .seconds(1.2))
                        copied = false
                    }
                } label: {
                    Label(copied ? "Copied" : "Copy Digest",
                          systemImage: copied ? "checkmark" : "doc.on.doc")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)

                Spacer()

                Button {
                    Task { await checkAll() }
                } label: {
                    if store.isChecking {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("Check All")
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(store.isChecking || store.watches.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 640, height: 540)
        .task { refreshDigest() }
        .onChange(of: store.watches) { _, _ in refreshDigest() }
    }

    private func row(_ watch: PageWatch) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: stateIcon(watch))
                    .font(.system(size: 13))
                    .foregroundStyle(stateColor(watch))
                    .frame(width: 20, height: 20)
                VStack(alignment: .leading, spacing: 2) {
                    Text(watch.name)
                        .font(.system(size: 12.5, weight: .medium))
                    Text(watch.url)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if let action = watch.action {
                        Text("Action: \(action.mode.rawValue) \(action.kind.rawValue) — \(action.displayValue)")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        if let result = watch.lastActionResult, !result.isEmpty {
                            Text(result)
                                .font(.system(size: 10))
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                        }
                    }
                    if let error = watch.lastError, !error.isEmpty {
                        Text(error)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.orange)
                            .lineLimit(2)
                    } else if let alert = watch.lastAlert, !alert.isEmpty {
                        Text(alert)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.orange)
                            .lineLimit(2)
                    } else if let analysis = watch.lastAnalysis, !analysis.isEmpty {
                        Text(analysis)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 2) {
                    if let value = watch.latestValue {
                        Text(format(value))
                            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    }
                    if let changed = watch.lastChangedAt {
                        Text(changed, style: .relative)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    } else if let checked = watch.lastCheckedAt {
                        Text("checked")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                        Text(checked, style: .relative)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                }
                // 有历史才给展开箭头；悬停提示沿用既有 History 文案。
                if let history = watch.history, !history.isEmpty {
                    Button {
                        if expanded.contains(watch.id) { expanded.remove(watch.id) }
                        else { expanded.insert(watch.id) }
                    } label: {
                        Image(systemName: expanded.contains(watch.id)
                              ? "chevron.down" : "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 16, height: 16)
                    }
                    .buttonStyle(.plain)
                    .help(String(localized: "History"))
                }
            }
            if expanded.contains(watch.id), let history = watch.history, !history.isEmpty {
                historySection(watch: watch, rows: history)
                    .padding(.leading, 30)
                    .padding(.top, 4)
            }
        }
        .padding(.vertical, 7)
    }

    /// 最近 12 条变更（新→旧），每条可一键问 Agent。
    private func historySection(watch: PageWatch,
                                rows: [PageWatch.ChangeRecord]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(rows.reversed())) { entry in
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text(entry.at, style: .relative)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                        Text(verbatim: "+\(entry.addedLines) −\(entry.removedLines)")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.secondary)
                        if let value = entry.value {
                            Text(format(value))
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Ask Agent") { askAgent(watch: watch, record: entry) }
                            .buttonStyle(.plain)
                            .font(.system(size: 10))
                            .foregroundStyle(.tint)
                    }
                    Text(entry.excerpt)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(5)
                        .textSelection(.enabled)
                }
                .padding(6)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.secondary.opacity(0.06))
                )
            }
        }
    }

    private func askAgent(watch: PageWatch, record: PageWatch.ChangeRecord) {
        guard let session = AgentScheduler.shared.deliveryTarget else { return }
        let prompt = """
        A page I watch changed. Page: \(watch.name) — \(watch.url)
        Change: +\(record.addedLines)/−\(record.removedLines) lines.
        Excerpt:
        \(record.excerpt)

        Explain what changed and whether it matters to me.
        """
        session.sendMessage(prompt, recordHistory: true)
        dismiss()
        NotificationCenter.default.post(name: .desireShowAgentPanel, object: nil)
    }

    private func stateIcon(_ watch: PageWatch) -> String {
        if (watch.lastError ?? "").isEmpty == false { return "exclamationmark.triangle.fill" }
        if (watch.lastAlertAt ?? .distantPast) > Date().addingTimeInterval(-86_400) {
            return "bell.badge.fill"
        }
        if (watch.lastChangedAt ?? .distantPast) > Date().addingTimeInterval(-86_400) {
            return "arrow.triangle.2.circlepath"
        }
        return "eye"
    }

    private func stateColor(_ watch: PageWatch) -> Color {
        if (watch.lastError ?? "").isEmpty == false { return .orange }
        return .secondary
    }

    private func format(_ value: Double) -> String {
        value.rounded() == value ? String(Int(value)) : String(format: "%.2f", value)
    }

    private func refreshDigest() {
        digest = PageWatchDigest.make(watches: store.watches)
    }

    private func checkAll() async {
        for watch in store.watches {
            _ = await store.check(named: watch.name)
        }
        refreshDigest()
    }
}
