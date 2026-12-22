import AppKit
import SwiftUI
import UniformTypeIdentifiers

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
    @State private var selectedRedirectIDs: Set<UUID> = []
    @State private var showRedirectConfirm = false
    @State private var redirectNotice: String?
    @State private var redirectError: String?
    @State private var showSchedule = false
    @State private var reportNotice: String?
    @State private var reportError: String?
    @State private var pendingOverwritePath: String?

    private var deadRows: [BookmarkLinkChecker.DeadLink] {
        checker.dead.filter { !removedURLs.contains($0.url) }
    }

    private var redirectPlan: BookmarkRedirectPlanCore.Plan? {
        let entries: [BookmarkRedirectPlanCore.Entry] = checker.redirected.compactMap { row in
            let id = row.bookmarkID ?? store.find(url: row.url)?.id
            guard let id else { return nil }
            return BookmarkRedirectPlanCore.Entry(id: id, title: row.title,
                                                  oldURL: row.url, destination: row.destination)
        }
        guard !entries.isEmpty else { return nil }
        if case .success(let plan) = store.makeRedirectPlan(entries: entries) { return plan }
        return nil
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "stethoscope",
            title: String(localized: "Bookmark Health"),
            subtitle: String(localized: "Probe bookmarks for dead links and cross-site redirects; nothing is deleted without confirmation."),
            width: 620,
            height: 620,
            actions: {
                HStack(spacing: 6) {
                    Button(String(localized: "Schedule…")) { showSchedule = true }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .accessibilityIdentifier("bookmark.health.schedule.open")
                    Button(String(localized: "Export Report…")) { exportReport() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(checker.isRunning || checker.lastReportAt == nil)
                        .accessibilityIdentifier("bookmark.health.report.export")
                    Button(String(localized: "Close")) { onClose() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .keyboardShortcut(.cancelAction)
                }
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
                    if let reportError { DesireSheetNotice(kind: .error, message: reportError) }
                    if let reportNotice { DesireSheetNotice(kind: .success, message: reportNotice) }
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
        .sheet(isPresented: $showSchedule) { BookmarkHealthScheduleSheet() }
        .onChange(of: checker.lastReportAt) { _, _ in
            didSeedSelection = false
            seedSelectionIfNeeded()
            if let plan = redirectPlan {
                selectedRedirectIDs = plan.defaultSelectedIDs
            }
            redirectNotice = nil
            redirectError = nil
        }
        .onAppear {
            seedSelectionIfNeeded()
            if let plan = redirectPlan { selectedRedirectIDs = plan.defaultSelectedIDs }
        }
        .alert(String(localized: "Update bookmark URLs?"), isPresented: $showRedirectConfirm) {
            Button(String(localized: "Cancel"), role: .cancel) {}
            Button(String(localized: "Update Bookmarks")) { applyRedirects() }
        } message: {
            Text(String(format: String(localized: "Update %lld bookmark URL(s)? Only the URL changes; sync will push the edit."), selectedRedirectIDs.count))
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
                HStack(spacing: 8) {
                    Text(String(localized: "Redirected — review before updating"))
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if store.canUndoRedirectUpdate {
                        Button(String(localized: "Undo Update")) { undoRedirects() }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .accessibilityIdentifier("bookmark.health.redirect.undo")
                    }
                }
                if let plan = redirectPlan {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(plan.items) { item in
                            HStack(alignment: .top, spacing: 8) {
                                if item.selectable {
                                    Toggle("", isOn: Binding(
                                        get: { selectedRedirectIDs.contains(item.id) },
                                        set: { on in
                                            if on { selectedRedirectIDs.insert(item.id) }
                                            else { selectedRedirectIDs.remove(item.id) }
                                        }))
                                    .labelsHidden()
                                    .toggleStyle(.checkbox)
                                    .accessibilityIdentifier("bookmark.health.redirect.select.\(item.id.uuidString)")
                                } else {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .font(.system(size: 10))
                                        .foregroundStyle(.orange)
                                        .frame(width: 14)
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title)
                                        .font(.system(size: 12, weight: .medium))
                                        .lineLimit(1)
                                    Text(item.oldURL + "  →  " + item.destination)
                                        .font(.system(size: 10))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                        .truncationMode(.middle)
                                    if !item.selectable {
                                        Text(redirectReason(item))
                                            .font(.system(size: 9.5))
                                            .foregroundStyle(.orange)
                                    }
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color.primary.opacity(0.035)))
                            .accessibilityIdentifier("bookmark.health.redirect.row.\(item.id.uuidString)")
                        }
                    }
                    HStack {
                        Spacer()
                        Button(String(format: String(localized: "Update Selected (%lld)"), selectedRedirectIDs.count)) {
                            showRedirectConfirm = true
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(selectedRedirectIDs.isEmpty)
                        .accessibilityIdentifier("bookmark.health.redirect.update")
                    }
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(checker.redirected, id: \.url) { row in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(row.title).font(.system(size: 12, weight: .medium)).lineLimit(1)
                                Text(row.url + "  →  " + row.destination)
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2).truncationMode(.middle)
                            }
                            .padding(.horizontal, 8).padding(.vertical, 6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color.primary.opacity(0.035)))
                        }
                    }
                }
                if let redirectNotice {
                    DesireSheetNotice(kind: .success, message: redirectNotice)
                }
                if let redirectError {
                    DesireSheetNotice(kind: .error, message: redirectError)
                }
            }
        }
    }

    private func redirectReason(_ item: BookmarkRedirectPlanCore.PlanItem) -> String {
        switch item.classification {
        case .alreadyUpdated: return String(localized: "Already points to the new URL")
        case .stale: return String(localized: "This bookmark changed since the check")
        case .invalidDestination: return String(localized: "Invalid destination URL")
        case .loop: return String(localized: "Redirect loop")
        case .duplicateDestination: return String(localized: "Conflict: destination already bookmarked")
        case .updatable: return ""
        }
    }

    private func applyRedirects() {
        guard let plan = redirectPlan else { return }
        switch store.applyRedirectPlan(plan, planID: plan.planID,
                                       selected: selectedRedirectIDs,
                                       confirm: true) {
        case .success(let count):
            redirectError = nil
            redirectNotice = String(format: String(localized: "Updated %lld bookmark URL(s)."), count)
            selectedRedirectIDs = []
        case .failure(let error):
            redirectError = error.code
        }
    }

    private func undoRedirects() {
        switch store.undoLastRedirectUpdate() {
        case .success(let count):
            redirectError = nil
            redirectNotice = String(format: String(localized: "Restored %lld bookmark URL(s)."), count)
        case .failure(let error):
            if case .conflict(let ids) = error {
                redirectError = String(format: String(localized: "%lld bookmark(s) changed since the update; nothing was undone."), ids.count)
            } else {
                redirectError = String(localized: "Nothing to undo.")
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

    // MARK: - Report export (v0.9.49 B-22)

    private func exportReport() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "desire-bookmark-health-" + Self.stamp() + ".json"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        writeReport(to: url.path, overwrite: false, confirm: false)
    }

    private func writeReport(to path: String, overwrite: Bool, confirm: Bool) {
        reportError = nil
        switch BookmarkHealthReportService.export(to: path, overwrite: overwrite, confirm: confirm) {
        case .success(let receipt):
            reportNotice = String(format: String(localized: "Saved report: %@ (%lld dead, %lld redirected, sha256 %@)"),
                                  URL(fileURLWithPath: receipt.path).lastPathComponent,
                                  Int64(receipt.dead), Int64(receipt.redirected),
                                  String(receipt.sha256.prefix(12)))
            pendingOverwritePath = nil
        case .failure(let failure):
            if failure.code == "output-exists" {
                let alert = NSAlert()
                alert.messageText = String(localized: "Replace existing report?")
                alert.informativeText = String(localized: "A report already exists at this path. Overwrite it and keep a .bak backup?")
                alert.addButton(withTitle: String(localized: "Replace"))
                alert.addButton(withTitle: String(localized: "Cancel"))
                if alert.runModal() == .alertFirstButtonReturn {
                    writeReport(to: path, overwrite: true, confirm: true)
                }
            } else {
                reportError = failure.message
            }
        }
    }

    private static func stamp() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmmss"
        return f.string(from: Date())
    }

}
