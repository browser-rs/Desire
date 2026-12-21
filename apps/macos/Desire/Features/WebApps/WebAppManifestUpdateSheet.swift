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
        .frame(width: 760, height: 680)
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

    @Environment(\.appAccent) private var appAccent: Color

    var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor).ignoresSafeArea()
            VStack(spacing: 0) {
                header
                Divider().opacity(0.5)
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        if let error {
                            banner(error, symbol: "exclamationmark.triangle.fill", tint: .red,
                                   identifier: "webapp.manifest.error", selectable: true)
                        }
                        if let notice {
                            banner(notice, symbol: "checkmark.circle.fill", tint: .green,
                                   identifier: "webapp.manifest.notice", selectable: false)
                        }
                        statusCard
                        changesSection
                        historySection
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                }
                Divider().opacity(0.5)
                footer
            }
        }
        .accessibilityIdentifier("webapp.manifest.sheet")
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 12) {
            appIconTile
            VStack(alignment: .leading, spacing: 2) {
                Text(String(localized: "Manifest Update"))
                    .font(.system(size: 16, weight: .semibold))
                Text(appName)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 12)
            if busy { ProgressView().controlSize(.small) }
            Button(String(localized: "Check Again"), action: onCheck)
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(busy)
            Button(String(localized: "Close"), action: onClose)
                .buttonStyle(.bordered)
                .controlSize(.small)
                .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    @ViewBuilder
    private var appIconTile: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        Group {
            if let icon {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
            } else {
                let monogram = WebAppLauncher.fallbackMonogram(name: appName, host: appName)
                let hue = WebAppLauncher.fallbackHue(name: appName, host: appName)
                ZStack {
                    LinearGradient(colors: [
                        Color(hue: hue, saturation: 0.68, brightness: 0.88),
                        Color(hue: min(1, hue + 0.06), saturation: 0.78, brightness: 0.58),
                    ], startPoint: .top, endPoint: .bottom)
                    Text(monogram)
                        .font(.system(size: monogram.count > 1 ? 15 : 19, weight: .bold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.97))
                }
            }
        }
        .frame(width: 40, height: 40)
        .background(shape.fill(Color.primary.opacity(0.06)))
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.5))
    }

    // MARK: - Status

    private var statusTint: Color {
        guard let check else { return .secondary }
        if check.updateAvailable { return check.breaking ? .orange : appAccent }
        return .green
    }

    private var statusSymbol: String {
        guard let check else { return busy ? "arrow.triangle.2.circlepath" : "questionmark.circle" }
        if check.updateAvailable { return check.breaking ? "exclamationmark.circle.fill" : "arrow.triangle.2.circlepath.circle.fill" }
        return "checkmark.circle.fill"
    }

    private var statusTitle: String {
        if let check {
            return check.updateAvailable
                ? String(localized: "Manifest changes detected")
                : String(localized: "Manifest is up to date")
        }
        return busy ? String(localized: "Checking manifest…") : String(localized: "Manifest not checked")
    }

    private var statusCard: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(statusTint.opacity(0.14))
                Image(systemName: statusSymbol)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(statusTint)
            }
            .frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(statusTitle)
                        .font(.system(size: 13.5, weight: .semibold))
                    if check?.breaking == true {
                        Text(String(localized: "Breaking"))
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(Color.orange.opacity(0.16)))
                    }
                }
                statusSubtitle
            }
            Spacer(minLength: 8)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(statusTint.opacity(0.07))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(statusTint.opacity(0.18), lineWidth: 0.5)
        )
    }

    @ViewBuilder
    private var statusSubtitle: some View {
        if let check {
            Text(check.updateAvailable
                 ? String(format: String(localized: "%lld changes"), Int64(check.changes.count))
                 : String(localized: "No manifest differences."))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        } else if busy {
            Text(String(localized: "Checking uses a cookie-free ephemeral fetch. Updates keep sign-in data and app identity."))
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        } else {
            EmptyView()
        }
    }

    // MARK: - Banners

    private func banner(_ text: String, symbol: String, tint: Color,
                        identifier: String, selectable: Bool) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(tint)
                .padding(.top, 1)
            Group {
                if selectable {
                    Text(text).textSelection(.enabled)
                } else {
                    Text(text)
                }
            }
            .font(.system(size: 11.5))
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(tint.opacity(0.09))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(tint.opacity(0.18), lineWidth: 0.5)
        )
        .accessibilityIdentifier(identifier)
    }

    // MARK: - Changes

    private var changesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "list.bullet.rectangle")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(appAccent)
                Text(String(localized: "Changes"))
                    .font(.system(size: 12.5, weight: .semibold))
                if let check, !check.changes.isEmpty {
                    Text("\(check.changes.count)")
                        .font(.system(size: 10, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(Capsule().fill(Color.primary.opacity(0.07)))
                }
                Spacer()
            }
            if let check {
                if check.changes.isEmpty {
                    Text(String(localized: "No manifest differences."))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 4)
                } else {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(Array(check.changes.enumerated()), id: \.offset) { _, change in
                            changeRow(change)
                        }
                    }
                    .accessibilityIdentifier("webapp.manifest.changes")
                }
                if !check.warnings.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(check.warnings.enumerated()), id: \.offset) { _, warning in
                            HStack(spacing: 6) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(.orange)
                                Text(warning)
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.orange)
                            }
                            .accessibilityIdentifier("webapp.manifest.warning.\(warning)")
                        }
                    }
                    .padding(.top, 2)
                }
            } else if busy {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(String(localized: "Checking manifest…"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            } else {
                Text(String(localized: "Manifest not checked"))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 4)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.45))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5)
        )
    }

    private func changeRow(_ change: WebAppManifestUpdateCore.Change) -> some View {
        let breaking = change.risk == "breaking"
        let riskTint: Color = breaking ? .orange : .secondary
        return HStack(alignment: .center, spacing: 10) {
            Text(change.field)
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(appAccent)
                .lineLimit(1)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(appAccent.opacity(0.1)))
                .frame(width: 92, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(change.before.isEmpty ? "—" : change.before)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                HStack(spacing: 5) {
                    Image(systemName: "arrow.right")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(.tertiary)
                    Text(change.after.isEmpty ? "—" : change.after)
                        .font(.system(size: 11, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            Spacer(minLength: 4)
            Text(breaking ? String(localized: "Breaking") : String(localized: "Normal"))
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(riskTint)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Capsule().fill(riskTint.opacity(0.12)))
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.04)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(Color.primary.opacity(0.055), lineWidth: 0.5))
        .accessibilityIdentifier("webapp.manifest.change.\(change.field)")
    }

    // MARK: - History

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(appAccent)
                Text(String(localized: "Manifest History"))
                    .font(.system(size: 12.5, weight: .semibold))
                Text(String(format: String(localized: "%lld saved"), Int64(history.count)))
                    .font(.system(size: 10.5).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1.5)
                    .background(Capsule().fill(Color.primary.opacity(0.07)))
                if invalidHistoryCount > 0 {
                    Text(String(format: String(localized: "%lld invalid ignored"), Int64(invalidHistoryCount)))
                        .font(.system(size: 10))
                        .foregroundStyle(.orange)
                }
                Spacer()
                Button(String(localized: "Refresh"), action: onRefreshHistory)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(busy)
            }
            if history.isEmpty && invalidHistoryCount == 0 {
                VStack(spacing: 6) {
                    Image(systemName: "clock")
                        .font(.system(size: 18, weight: .light))
                        .foregroundStyle(.tertiary)
                    Text(String(localized: "No manifest history yet. History is saved before updates and restores."))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
            } else {
                LazyVStack(alignment: .leading, spacing: 5) {
                    ForEach(Array(history.enumerated()), id: \.element.id) { _, entry in
                        historyRow(entry)
                    }
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.45))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5)
        )
        .accessibilityIdentifier("webapp.manifest.history")
    }

    private func historyRow(_ entry: WebAppManifestUpdateCore.HistoryEntry) -> some View {
        HStack(alignment: .center, spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(0.055))
                Image(systemName: reasonSymbol(entry.reason))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .frame(width: 30, height: 30)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(reasonTitle(entry.reason))
                        .font(.system(size: 11.5, weight: .semibold))
                    Text(entry.savedAt, format: .dateTime.month().day().hour().minute())
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                    if entry.iconPath != nil {
                        Text(String(localized: "icon saved"))
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Color.primary.opacity(0.06)))
                    }
                }
                Text(entry.snapshot.name)
                    .font(.system(size: 11))
                    .lineLimit(1)
                Text(entry.snapshot.startURL)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 8)
            Button(String(localized: "Restore…")) { onRestore(entry) }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(busy)
                .accessibilityIdentifier("webapp.manifest.restore.\(entry.id.uuidString)")
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.04)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(Color.primary.opacity(0.055), lineWidth: 0.5))
    }

    private func reasonTitle(_ reason: String) -> String {
        switch reason {
        case "update": return String(localized: "Before update")
        case "pre-restore": return String(localized: "Before restore")
        default: return String(localized: "Snapshot")
        }
    }

    private func reasonSymbol(_ reason: String) -> String {
        switch reason {
        case "update": return "arrow.triangle.2.circlepath"
        case "pre-restore": return "arrow.uturn.backward.circle"
        default: return "clock"
        }
    }

    // MARK: - Footer

    private var footer: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: "lock.shield")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            Text(String(localized: "Checking uses a cookie-free ephemeral fetch. Updates keep sign-in data and app identity."))
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 12)
            Button(String(localized: "Apply Update…"), action: onApply)
                .buttonStyle(.borderedProminent)
                .tint(appAccent)
                .controlSize(.regular)
                .disabled(busy || check?.updateAvailable != true || check?.planID == nil)
                .accessibilityIdentifier("webapp.manifest.apply")
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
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
