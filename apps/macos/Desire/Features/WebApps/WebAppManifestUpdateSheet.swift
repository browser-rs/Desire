import AppKit
import SwiftUI

/// Web App manifest 更新检查/差异/应用/历史恢复 Sheet（v0.9.41 B-12）。
struct WebAppManifestUpdateSheet: View {
    let appID: UUID
    @ObservedObject private var store = WebAppStore.shared
    @State private var check: WebAppManifestUpdateService.CheckResult?
    @State private var history: [WebAppManifestUpdateCore.HistoryEntry] = []
    @State private var invalidHistoryCount = 0
    @State private var busy = false
    @State private var error: String?
    @State private var notice: String?
    @State private var confirmingApply = false
    @State private var pendingRestore: WebAppManifestUpdateCore.HistoryEntry?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let app = store.app(id: appID)
        WebAppManifestUpdatePreview(
            appName: app?.name ?? String(localized: "Web App"),
            icon: app.flatMap { store.icon(for: $0) },
            check: check,
            history: history,
            invalidHistoryCount: invalidHistoryCount,
            busy: busy,
            error: error,
            notice: notice,
            onCheck: { Task { await runCheck() } },
            onApply: {
                if check?.breaking == true { confirmingApply = true } else { Task { await runApply() } }
            },
            onRefreshHistory: reloadHistory,
            onRestore: { pendingRestore = $0 },
            onClose: { dismiss() })
        .task(id: appID) { await runCheck() }
        .confirmationDialog(String(localized: "Apply manifest update?"), isPresented: $confirmingApply) {
            Button(String(localized: "Apply Update")) { Task { await runApply() } }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text(String(localized: "This changes the app's start URL, scope or display mode. The previous manifest and icon are saved in history and can be restored."))
        }
        .confirmationDialog(String(localized: "Restore manifest snapshot?"),
                            isPresented: Binding(get: { pendingRestore != nil },
                                                set: { if !$0 { pendingRestore = nil } })) {
            Button(String(localized: "Restore Manifest")) {
                guard let entry = pendingRestore else { return }
                pendingRestore = nil
                Task { await runRestore(entry) }
            }
            Button(String(localized: "Cancel"), role: .cancel) { pendingRestore = nil }
        } message: {
            Text(String(localized: "The current manifest and icon are saved before restoring this snapshot. Sign-in data and app identity stay unchanged."))
        }
    }

    private func runCheck() async {
        guard !busy else { return }
        busy = true
        error = nil
        notice = nil
        do {
            check = try await WebAppManifestUpdateService.check(appID: appID)
            reloadHistory()
        } catch let failure as WebAppManifestUpdateService.UpdateError {
            check = nil
            error = failure.rawValue + " — " + WebAppManifestUpdateService.message(for: failure)
        } catch {
            check = nil
            self.error = error.localizedDescription
        }
        busy = false
    }

    private func reloadHistory() {
        do {
            let list = try WebAppManifestUpdateService.history(appID: appID)
            history = list.entries
            invalidHistoryCount = list.invalidCount
        } catch {
            history = []
            invalidHistoryCount = 0
        }
    }

    private func runApply() async {
        guard let planID = check?.planID, !busy else { return }
        busy = true
        error = nil
        notice = nil
        do {
            let result = try await WebAppManifestUpdateService.apply(
                appID: appID, planID: planID, confirm: true)
            notice = result.warnings.isEmpty
                ? String(localized: "Web app updated.")
                : String(localized: "Web app updated.") + " " + result.warnings.joined(separator: ", ")
            check = try? await WebAppManifestUpdateService.check(appID: appID)
            reloadHistory()
        } catch let failure as WebAppManifestUpdateService.UpdateError {
            error = failure.rawValue + " — " + WebAppManifestUpdateService.message(for: failure)
            if [.planExpired, .planStale, .planNotFound].contains(failure) { check = nil }
        } catch {
            self.error = error.localizedDescription
        }
        busy = false
    }

    private func runRestore(_ entry: WebAppManifestUpdateCore.HistoryEntry) async {
        guard !busy else { return }
        busy = true
        error = nil
        notice = nil
        do {
            let result = try await WebAppManifestUpdateService.restore(
                appID: appID, entryID: entry.id, confirm: true)
            notice = result.warnings.isEmpty
                ? String(localized: "Manifest snapshot restored.")
                : String(localized: "Manifest snapshot restored.") + " " + result.warnings.joined(separator: ", ")
            check = try? await WebAppManifestUpdateService.check(appID: appID)
            reloadHistory()
        } catch let failure as WebAppManifestUpdateService.UpdateError {
            error = failure.rawValue + " — " + WebAppManifestUpdateService.message(for: failure)
        } catch {
            self.error = error.localizedDescription
        }
        busy = false
    }
}

private struct WebAppManifestUpdatePreview: View {
    let appName: String
    let icon: NSImage?
    let check: WebAppManifestUpdateService.CheckResult?
    let history: [WebAppManifestUpdateCore.HistoryEntry]
    let invalidHistoryCount: Int
    let busy: Bool
    let error: String?
    let notice: String?
    let onCheck: () -> Void
    let onApply: () -> Void
    let onRefreshHistory: () -> Void
    let onRestore: (WebAppManifestUpdateCore.HistoryEntry) -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if let error {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .accessibilityIdentifier("webapp.manifest.error")
            }
            if let notice {
                Text(notice)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("webapp.manifest.notice")
            }
            changesSection
            historySection
            footer
        }
        .padding(16)
        .frame(width: 720, height: 600)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("webapp.manifest.sheet")
    }

    private var header: some View {
        HStack(spacing: 10) {
            Group {
                if let icon {
                    Image(nsImage: icon).resizable().aspectRatio(contentMode: .fit)
                } else {
                    Image(systemName: "square.grid.2x2")
                        .font(.system(size: 18))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 32, height: 32)
            VStack(alignment: .leading, spacing: 1) {
                Text(String(localized: "Manifest Update")).font(.headline)
                Text(appName).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            if busy { ProgressView().controlSize(.small) }
            Button(String(localized: "Check Again"), action: onCheck)
                .buttonStyle(.bordered).controlSize(.small).disabled(busy)
            Button(String(localized: "Close"), action: onClose)
                .buttonStyle(.bordered).controlSize(.small)
                .keyboardShortcut(.cancelAction)
        }
    }

    private var changesSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: (check?.updateAvailable == true) ? "arrow.triangle.2.circlepath.circle.fill" : "checkmark.circle.fill")
                    .foregroundStyle((check?.updateAvailable == true) ? Color.orange : Color.green)
                if let check {
                    Text(check.updateAvailable
                         ? String(localized: "Manifest changes detected")
                         : String(localized: "Manifest is up to date"))
                        .font(.system(size: 12, weight: .semibold))
                    if check.breaking {
                        Text(String(localized: "Breaking"))
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(Capsule().fill(Color.orange.opacity(0.15)))
                    }
                } else if busy {
                    Text(String(localized: "Checking manifest…")).font(.system(size: 12, weight: .semibold))
                } else {
                    Text(String(localized: "Manifest not checked")).font(.system(size: 12, weight: .semibold))
                }
                Spacer()
            }
            if let check {
                if check.changes.isEmpty {
                    Text(String(localized: "No manifest differences."))
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(Array(check.changes.enumerated()), id: \.offset) { _, change in
                                changeRow(change)
                            }
                        }.padding(2)
                    }
                    .frame(maxHeight: 185)
                    .accessibilityIdentifier("webapp.manifest.changes")
                }
                ForEach(Array(check.warnings.enumerated()), id: \.offset) { _, warning in
                    Text("• " + warning)
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .accessibilityIdentifier("webapp.manifest.warning.\(warning)")
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 7)
            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55)))
    }

    private func changeRow(_ change: WebAppManifestUpdateCore.Change) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(change.field)
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .frame(width: 96, alignment: .leading)
            VStack(alignment: .leading, spacing: 1) {
                Text(change.before.isEmpty ? "—" : change.before)
                    .font(.system(size: 10.5)).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle)
                Text(change.after.isEmpty ? "—" : change.after)
                    .font(.system(size: 10.5))
                    .lineLimit(2).truncationMode(.middle)
            }
            Spacer(minLength: 4)
            Text(change.risk == "breaking" ? String(localized: "Breaking") : String(localized: "Normal"))
                .font(.caption2.weight(.semibold))
                .foregroundStyle(change.risk == "breaking" ? .orange : .secondary)
        }
        .padding(6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 5).fill(Color.secondary.opacity(0.06)))
        .accessibilityIdentifier("webapp.manifest.change.\(change.field)")
    }

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(String(localized: "Manifest History")).font(.system(size: 12, weight: .semibold))
                Text(String(format: String(localized: "%lld saved"), Int64(history.count)))
                    .font(.caption).foregroundStyle(.secondary)
                if invalidHistoryCount > 0 {
                    Text(String(format: String(localized: "%lld invalid ignored"), Int64(invalidHistoryCount)))
                        .font(.caption).foregroundStyle(.orange)
                }
                Spacer()
                Button(String(localized: "Refresh"), action: onRefreshHistory)
                    .buttonStyle(.bordered).controlSize(.small).disabled(busy)
            }
            if history.isEmpty && invalidHistoryCount == 0 {
                Text(String(localized: "No manifest history yet. History is saved before updates and restores."))
                    .font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: 70, alignment: .center)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(history.enumerated()), id: \.element.id) { _, entry in
                            historyRow(entry)
                        }
                    }.padding(2)
                }
                .frame(maxHeight: 150)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 7)
            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55)))
        .accessibilityIdentifier("webapp.manifest.history")
    }

    private func historyRow(_ entry: WebAppManifestUpdateCore.HistoryEntry) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: 10)).foregroundStyle(.secondary).padding(.top, 1)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(reasonTitle(entry.reason))
                        .font(.system(size: 10.5, weight: .semibold))
                    Text(entry.savedAt, format: .dateTime.month().day().hour().minute())
                        .font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary)
                    if entry.iconPath != nil {
                        Text(String(localized: "icon saved"))
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
                Text(entry.snapshot.name).font(.caption)
                Text(entry.snapshot.startURL)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 4)
            Button(String(localized: "Restore…")) { onRestore(entry) }
                .buttonStyle(.bordered).controlSize(.small).disabled(busy)
                .accessibilityIdentifier("webapp.manifest.restore.\(entry.id.uuidString)")
        }
        .padding(6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 5).fill(Color.secondary.opacity(0.05)))
    }

    private func reasonTitle(_ reason: String) -> String {
        switch reason {
        case "update": return String(localized: "Before update")
        case "pre-restore": return String(localized: "Before restore")
        default: return String(localized: "Snapshot")
        }
    }

    private var footer: some View {
        HStack {
            Text(String(localized: "Checking uses a cookie-free ephemeral fetch. Updates keep sign-in data and app identity."))
                .font(.caption2).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button(String(localized: "Apply Update…"), action: onApply)
                .buttonStyle(.borderedProminent).controlSize(.small)
                .disabled(busy || check?.updateAvailable != true || check?.planID == nil)
                .accessibilityIdentifier("webapp.manifest.apply")
        }
    }
}

/// 离屏快照夹具（`webappmanifestupdate`）：固定检查结果/历史在 init 备好。
struct WebAppManifestUpdateFixtureView: View {
    private let check: WebAppManifestUpdateService.CheckResult
    private let history: [WebAppManifestUpdateCore.HistoryEntry]
    private let invalidCount: Int

    init() {
        let appID = UUID(uuidString: "11111111-1111-4111-8111-111111111111")!
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        let current = WebAppManifestUpdateCore.Snapshot(
            name: "YouTube Mock", manifestName: "YouTube Mock",
            startURL: "https://app.example/start", host: "app.example",
            manifestScope: "https://app.example/", manifestDisplay: "standalone",
            manifestSourceURL: "https://app.example/manifest.json",
            themeColor: "#0F0F0F", backgroundColor: "#FFFFFF",
            iconSHA256: "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa")
        let proposed = WebAppManifestUpdateCore.Snapshot(
            name: "YouTube Mock", manifestName: "YouTube Mock",
            startURL: "https://app.example/start", host: "app.example",
            manifestScope: "https://app.example/", manifestDisplay: "minimal-ui",
            manifestSourceURL: "https://app.example/manifest.json",
            themeColor: "#C00000", backgroundColor: "#FFFFFF",
            iconSHA256: "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb")
        let changes = [
            WebAppManifestUpdateCore.Change(field: "display", before: "standalone",
                                            after: "minimal-ui", risk: "breaking"),
            WebAppManifestUpdateCore.Change(field: "themeColor", before: "#0F0F0F",
                                            after: "#C00000", risk: "normal"),
            WebAppManifestUpdateCore.Change(field: "icon",
                                            before: WebAppManifestUpdateCore.iconLabel(current.iconSHA256),
                                            after: WebAppManifestUpdateCore.iconLabel(proposed.iconSHA256),
                                            risk: "normal"),
        ]
        check = WebAppManifestUpdateService.CheckResult(
            updateAvailable: true,
            planID: UUID(uuidString: "22222222-2222-4222-8222-222222222222")!,
            changes: changes, warnings: ["icon-fetch-failed"],
            current: current, proposed: proposed, breaking: true)
        history = [
            WebAppManifestUpdateCore.HistoryEntry(
                id: UUID(uuidString: "33333333-3333-4333-8333-333333333333")!,
                savedAt: base, reason: "update", snapshot: current,
                iconPath: "icon-33333333-3333-4333-8333-333333333333.png",
                iconSHA256: current.iconSHA256),
            WebAppManifestUpdateCore.HistoryEntry(
                id: UUID(uuidString: "44444444-4444-4444-8444-444444444444")!,
                savedAt: base.addingTimeInterval(-3600), reason: "pre-restore",
                snapshot: WebAppManifestUpdateCore.Snapshot(
                    name: "YouTube Mock", manifestName: "YouTube Mock",
                    startURL: "https://app.example/start", host: "app.example",
                    manifestScope: "https://app.example/", manifestDisplay: "standalone",
                    manifestSourceURL: "https://app.example/manifest.json",
                    themeColor: "#0F0F0F", backgroundColor: "#FFFFFF",
                    iconSHA256: current.iconSHA256),
                iconPath: nil, iconSHA256: nil),
        ]
        invalidCount = 1
        _ = appID
    }

    var body: some View {
        WebAppManifestUpdatePreview(
            appName: "YouTube Mock", icon: nil, check: check, history: history,
            invalidHistoryCount: invalidCount, busy: false, error: nil, notice: nil,
            onCheck: {}, onApply: {}, onRefreshHistory: {}, onRestore: { _ in }, onClose: {})
        .accessibilityIdentifier("webapp.manifest.fixture")
    }
}
