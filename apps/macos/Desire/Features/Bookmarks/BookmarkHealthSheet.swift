import SwiftUI

/// 书签死链清理向导（v0.7.21）：把 `BookmarkLinkChecker` 的巡检结果变成
/// **可勾选、可批量清理**的界面——死链默认全选，用户点头才删（走既有
/// `store.remove` 路径，删除显式推墓碑）；跨站重定向只列信息不动手。
/// 面板/工具/桥都不自动删，这里是唯一的清理出口。
struct BookmarkHealthSheet: View {
    @ObservedObject var store: BookmarkStore
    @ObservedObject var checker: BookmarkLinkChecker
    let onClose: () -> Void

    @State private var selectedURLs: Set<String> = []
    /// 本轮里已删除的 URL（结果快照不会自己缩，渲染时过滤掉）。
    @State private var removedURLs: Set<String> = []
    @State private var limit = 100
    @State private var didSeedSelection = false

    private var deadRows: [BookmarkLinkChecker.DeadLink] {
        checker.dead.filter { !removedURLs.contains($0.url) }
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "stethoscope",
            title: String(localized: "Bookmark Health"),
            subtitle: String(localized: "Probe bookmarks for dead links and cross-site redirects; nothing is deleted without confirmation."),
            width: 620,
            height: 620,
            actions: {
                Button(String(localized: "Close")) { onClose() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
            },
            content: {
                VStack(alignment: .leading, spacing: 12) {
                    if checker.isRunning {
                        DesireSectionCard {
                            VStack(alignment: .leading, spacing: 8) {
                                ProgressView(value: Double(checker.checked),
                                             total: Double(max(checker.total, 1)))
                                Text(String(format: String(localized: "Checked %lld / %lld"),
                                            Int64(checker.checked), Int64(checker.total)))
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    } else if checker.lastReportAt == nil {
                        DesireSectionCard {
                            VStack(alignment: .leading, spacing: 10) {
                                Text(String(localized: "Probe every bookmark (HEAD first, ranged GET fallback; 401/403 count as alive) and list dead links and cross-site redirects. Nothing is deleted until you confirm."))
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                                HStack(spacing: 8) {
                                    Text(String(localized: "Limit"))
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                    Picker("Limit", selection: $limit) {
                                        Text("50").tag(50)
                                        Text("100").tag(100)
                                        Text("200").tag(200)
                                    }
                                    .labelsHidden()
                                    .frame(width: 84)
                                    Spacer()
                                    Button(String(localized: "Start Check")) { startCheck() }
                                        .buttonStyle(.borderedProminent)
                                        .keyboardShortcut(.defaultAction)
                                }
                            }
                        }
                    } else {
                        summarySection
                        if !deadRows.isEmpty {
                            deadLinksSection
                        }
                        if !checker.redirected.isEmpty {
                            redirectedSection
                        }
                    }
                }
            },
            footer: {
                if checker.lastReportAt != nil && !checker.isRunning {
                    HStack(spacing: 8) {
                        Button(String(localized: "Check Again")) { startCheck() }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        Spacer()
                        Button(String(localized: "Remove Selected (\(selectedURLs.count))"),
                               role: .destructive) {
                            removeSelected()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.red)
                        .controlSize(.small)
                        .disabled(selectedURLs.isEmpty)
                    }
                } else {
                    HStack { Spacer() }
                }
            })
        .onAppear { seedSelectionIfNeeded() }
        .onChange(of: checker.lastReportAt) { _, _ in
            didSeedSelection = false
            seedSelectionIfNeeded()
        }
    }

    // MARK: - Sections

    private var summarySection: some View {
        let checked = checker.checked
        let deadCount = deadRows.count
        let redirectCount = checker.redirected.count
        return DesireSheetNotice(
            kind: deadCount > 0 ? .warning : .success,
            message: String(localized: "Checked \(checked): \(deadCount) dead link(s), \(redirectCount) cross-site redirect(s). Nothing has been deleted."))
    }

    private var deadLinksSection: some View {
        DesireSectionCard {
            VStack(alignment: .leading, spacing: 8) {
                Text(String(localized: "Dead Links"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                VStack(spacing: 6) {
                    ForEach(deadRows, id: \.url) { row in
                        HStack(spacing: 8) {
                            Toggle("", isOn: Binding(
                                get: { selectedURLs.contains(row.url) },
                                set: { on in
                                    if on { selectedURLs.insert(row.url) } else { selectedURLs.remove(row.url) }
                                }))
                                .labelsHidden()
                                .toggleStyle(.checkbox)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(row.title)
                                        .font(.system(size: 12, weight: .medium))
                                        .lineLimit(1)
                                    Text(row.reason)
                                        .font(.system(size: 9.5, weight: .semibold))
                                        .foregroundStyle(.red)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Capsule().fill(Color.red.opacity(0.10)))
                                }
                                Text(row.url)
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            Spacer(minLength: 6)
                            Button(String(localized: "Open")) {
                                if let url = URL(string: row.url) { NSWorkspace.shared.open(url) }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color.primary.opacity(0.035))
                        )
                    }
                }
            }
        }
    }

    private var redirectedSection: some View {
        DesireSectionCard {
            VStack(alignment: .leading, spacing: 8) {
                Text(String(localized: "Redirected (update manually — nothing is changed here)"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(checker.redirected, id: \.url) { row in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.title)
                                .font(.system(size: 12, weight: .medium))
                                .lineLimit(1)
                            Text(row.url + "  →  " + row.destination)
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                                .truncationMode(.middle)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color.primary.opacity(0.035))
                        )
                    }
                }
            }
        }
    }

    // MARK: - Actions

    private func startCheck() {
        removedURLs = []
        didSeedSelection = false
        BookmarkLinkChecker.shared.start(store: store, limit: limit, session: nil)
    }

    /// 结果一到就默认**全选死链**（用户取消勾选即可保留）；只播种一次，
    /// 用户取消过的条目不会被下次重算又勾上。
    private func seedSelectionIfNeeded() {
        guard !didSeedSelection, !checker.isRunning, checker.lastReportAt != nil else { return }
        didSeedSelection = true
        selectedURLs = Set(checker.dead.map(\.url)).subtracting(removedURLs)
    }

    private func removeSelected() {
        for url in selectedURLs {
            if let bookmark = store.find(url: url) {
                store.remove(bookmark)
            }
        }
        removedURLs.formUnion(selectedURLs)
        selectedURLs.removeAll()
    }
}
