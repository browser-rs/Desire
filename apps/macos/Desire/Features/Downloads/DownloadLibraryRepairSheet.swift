import AppKit
import SwiftUI

/// 下载库批量重链与缺失记录清理 Sheet（v0.9.40 B-11）。
struct DownloadLibraryRepairSheet: View {
    @ObservedObject var store: DownloadStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccent) private var appAccent

    private struct Row: Identifiable {
        var id: UUID
        var filename: String
        var oldPath: String?
        var state: DownloadLibraryCore.MatchState
        var reason: String?
        var candidate: DownloadLibraryCore.Candidate?
        var candidates: [DownloadLibraryCore.Candidate]
    }

    @State private var folderPath = ""
    @State private var rows: [Row] = []
    @State private var summary = DownloadLibraryCore.Summary()
    @State private var selected: Set<UUID> = []
    @State private var choices: [UUID: String] = [:]
    @State private var busy = false
    @State private var message: String?
    @State private var showClearConfirm = false

    private var mappingRows: [(id: UUID, path: String)] {
        rows.compactMap { row in
            guard selected.contains(row.id) else { return nil }
            if row.state == .matched, let path = row.candidate?.path {
                return (row.id, path)
            }
            if row.state == .ambiguous, let path = choices[row.id], !path.isEmpty {
                return (row.id, path)
            }
            return nil
        }
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "wrench.and.screwdriver",
            title: String(localized: "Repair Download Library"),
            subtitle: String(localized: "Only history references are updated; files on disk are never changed."),
            width: 700,
            height: 580,
            scrollsContent: false,
            actions: {
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(busy)
                    .keyboardShortcut(.cancelAction)
            },
            content: {
                VStack(alignment: .leading, spacing: 12) {
                    folderRow
                    summaryRow
                    if busy && rows.isEmpty {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text(String(localized: "Scanning folder…"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                    } else if rows.isEmpty {
                        emptyState
                    } else {
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 6) {
                                ForEach(rows) { row in
                                    rowView(row)
                                }
                            }
                            .padding(2)
                        }
                        .accessibilityIdentifier("downloads.library.list")
                    }
                    if let message {
                        Text(message)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("downloads.library.message")
                    }
                }
            },
            footer: { footerContent }
        )
        .accessibilityIdentifier("downloads.library.sheet")
        .alert(String(localized: "Remove missing download records?"), isPresented: $showClearConfirm) {
            Button(String(localized: "Remove Missing Records"), role: .destructive) {
                clearMissing()
            }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text(String(localized: "These download history rows refer to files that no longer exist. Only the history rows are removed; files on disk are not touched."))
        }
    }

    private var folderRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "folder")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Text(folderPath.isEmpty ? String(localized: "No folder selected") : folderPath)
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(folderPath.isEmpty ? Color.secondary : Color.primary)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer()
            Button(String(localized: "Choose Folder…")) {
                chooseFolder()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(busy)
            .accessibilityIdentifier("downloads.library.folder")
        }
    }

    private var summaryRow: some View {
        HStack(spacing: 8) {
            Text(String(format: String(localized: "Matched %lld · Ambiguous %lld · Missing %lld · Invalid %lld"),
                        Int64(summary.matched), Int64(summary.ambiguous),
                        Int64(summary.missing), Int64(summary.invalid)))
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("downloads.library.summary")
            if summary.targetTruncated || summary.truncatedScan {
                Text(String(localized: "truncated"))
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }
            Spacer()
            Text(String(format: String(localized: "%lld file(s) scanned"), Int64(summary.scannedFiles)))
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "folder.badge.gearshape")
                .font(.system(size: 22))
                .foregroundStyle(.secondary)
            Text(String(localized: "Choose a folder to match missing downloads."))
                .font(.system(size: 12, weight: .medium))
            Text(String(localized: "Matching uses file names and recorded size or SHA-256 baselines. Nothing is downloaded or changed automatically."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 440)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func rowView(_ row: Row) -> some View {
        let selectable = isSelectable(row)
        HStack(alignment: .top, spacing: 8) {
            if row.state == .matched || row.state == .ambiguous {
                Button {
                    guard selectable else { return }
                    if selected.contains(row.id) { selected.remove(row.id) } else { selected.insert(row.id) }
                } label: {
                    Image(systemName: selected.contains(row.id) ? "checkmark.square.fill" : "square")
                        .font(.system(size: 12))
                        .foregroundStyle(selected.contains(row.id) ? appAccent : .secondary)
                }
                .buttonStyle(.plain)
                .disabled(!selectable)
                .accessibilityIdentifier("downloads.library.select.\(row.id.uuidString)")
            } else {
                Image(systemName: row.state == .missing ? "questionmark.circle" : "exclamationmark.triangle")
                    .font(.system(size: 12))
                    .foregroundStyle(row.state == .missing ? Color.orange : Color.red)
                    .frame(width: 14)
            }
            Image(systemName: icon(for: row.state))
                .font(.system(size: 13))
                .foregroundStyle(color(for: row.state))
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(row.filename)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(stateLabel(row.state))
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(color(for: row.state))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(color(for: row.state).opacity(0.12)))
                    let reason = reasonText(row.reason)
                    if !reason.isEmpty {
                        Text(reason)
                            .font(.system(size: 9.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                if row.state == .matched, let candidate = row.candidate {
                    Text(candidateDetail(candidate))
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                } else if row.state == .ambiguous {
                    Picker("", selection: Binding(
                        get: { choices[row.id] ?? "" },
                        set: { value in
                            choices[row.id] = value
                            if value.isEmpty {
                                selected.remove(row.id)
                            } else {
                                selected.insert(row.id)
                            }
                        })) {
                        Text(String(localized: "Choose file…")).tag("")
                        ForEach(row.candidates, id: \.path) { candidate in
                            Text(candidateDetail(candidate)).tag(candidate.path)
                        }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                    .frame(maxWidth: 420)
                    .accessibilityIdentifier("downloads.library.choice.\(row.id.uuidString)")
                } else if let old = row.oldPath, !old.isEmpty {
                    Text(verbatim: old)
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55)))
        .accessibilityIdentifier("downloads.library.row.\(row.id.uuidString)")
    }

    private var footerContent: some View {
        HStack(spacing: 8) {
            Button(String(localized: "Clear Missing Records…")) {
                showClearConfirm = true
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(busy)
            .accessibilityIdentifier("downloads.library.clearMissing")
            Spacer()
            if !mappingRows.isEmpty {
                Text(String(format: String(localized: "%lld selected"), Int64(mappingRows.count)))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Button(String(localized: "Apply Relinks")) {
                applyMappings()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .disabled(busy || mappingRows.isEmpty)
            .accessibilityIdentifier("downloads.library.apply")
            Button(String(localized: "Close")) { dismiss() }
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
    }

    // MARK: - Actions

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.message = String(localized: "Choose a folder to scan for moved download files")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        folderPath = url.path
        loadPreview(folder: url.path)
    }

    private func loadPreview(folder: String) {
        busy = true
        message = nil
        Task { @MainActor in
            let result = await DownloadLibraryService.preview(folder: folder, store: store)
            busy = false
            switch result {
            case .failure(let error):
                rows = []
                message = error.message
            case .success(let outcome):
                folderPath = outcome.folder
                summary = outcome.summary
                choices = [:]
                rows = outcome.items.map { item in
                    Row(id: item.id, filename: item.filename, oldPath: item.oldPath,
                        state: item.state, reason: item.reason,
                        candidate: item.candidate, candidates: item.candidates)
                }
                selected = Set(outcome.items.compactMap {
                    $0.state == .matched ? $0.id : nil
                })
                if rows.isEmpty {
                    message = String(localized: "No missing downloads found.")
                }
            }
        }
    }

    private func applyMappings() {
        let mappings = mappingRows
        guard !mappings.isEmpty else { return }
        busy = true
        message = nil
        Task { @MainActor in
            let result = await DownloadLibraryService.apply(mappings: mappings, store: store)
            busy = false
            switch result {
            case .failure(let error):
                message = error.message
            case .success(let outcome):
                let success = String(format: String(localized: "Updated %lld download record(s)."),
                                     Int64(outcome.applied.count))
                if !folderPath.isEmpty {
                    let refreshed = await DownloadLibraryService.preview(
                        folder: folderPath, store: store)
                    switch refreshed {
                    case .success(let preview):
                        summary = preview.summary
                        choices = [:]
                        rows = preview.items.map { item in
                            Row(id: item.id, filename: item.filename, oldPath: item.oldPath,
                                state: item.state, reason: item.reason,
                                candidate: item.candidate, candidates: item.candidates)
                        }
                        selected = Set(preview.items.compactMap {
                            $0.state == .matched ? $0.id : nil
                        })
                    case .failure(let error):
                        rows = []
                        message = error.message
                    }
                }
                message = success
            }
        }
    }

    private func clearMissing() {
        busy = true
        message = nil
        Task { @MainActor in
            let result = DownloadLibraryService.clearMissing(
                ids: nil, confirm: true, store: store)
            busy = false
            switch result {
            case .failure(let error):
                message = error.message
            case .success(let outcome):
                let success = String(format: String(localized: "Removed %lld missing download record(s)."),
                                     Int64(outcome.removed.count))
                if !folderPath.isEmpty {
                    let refreshed = await DownloadLibraryService.preview(
                        folder: folderPath, store: store)
                    if case .success(let preview) = refreshed {
                        summary = preview.summary
                        choices = [:]
                        rows = preview.items.map { item in
                            Row(id: item.id, filename: item.filename, oldPath: item.oldPath,
                                state: item.state, reason: item.reason,
                                candidate: item.candidate, candidates: item.candidates)
                        }
                        selected = Set(preview.items.compactMap {
                            $0.state == .matched ? $0.id : nil
                        })
                    }
                }
                message = success
            }
        }
    }

    // MARK: - Presentation

    private func isSelectable(_ row: Row) -> Bool {
        switch row.state {
        case .matched: return true
        case .ambiguous: return !(choices[row.id] ?? "").isEmpty
        case .missing, .invalid: return false
        }
    }

    private func stateLabel(_ state: DownloadLibraryCore.MatchState) -> String {
        switch state {
        case .matched: return String(localized: "Matched")
        case .ambiguous: return String(localized: "Ambiguous")
        case .missing: return String(localized: "Missing")
        case .invalid: return String(localized: "Invalid")
        }
    }

    private func icon(for state: DownloadLibraryCore.MatchState) -> String {
        switch state {
        case .matched: return "checkmark.circle.fill"
        case .ambiguous: return "questionmark.circle.fill"
        case .missing: return "doc"
        case .invalid: return "exclamationmark.triangle.fill"
        }
    }

    private func color(for state: DownloadLibraryCore.MatchState) -> Color {
        switch state {
        case .matched: return .green
        case .ambiguous: return .orange
        case .missing: return .secondary
        case .invalid: return .red
        }
    }

    private func reasonText(_ reason: String?) -> String {
        guard let reason, !reason.isEmpty else { return "" }
        switch reason {
        case "verified": return String(localized: "baseline verified")
        case "size-only", "sizeOnly": return String(localized: "size-only baseline")
        case "no-baseline", "noBaseline": return String(localized: "no baseline")
        case "hash-pending": return ""
        default: return DownloadLibraryService.message(for: reason)
        }
    }

    private func candidateDetail(_ candidate: DownloadLibraryCore.Candidate) -> String {
        let size = candidate.bytes.map { bytesText($0) } ?? "—"
        return "\(candidate.path) · \(size)"
    }

    private func bytesText(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

/// 离屏快照夹具（`downloadlibrary`）：固定 4 类状态在 init 备好。
struct DownloadLibraryFixtureView: View {
    private struct DemoRow {
        var icon: String
        var color: Color
        var title: String
        var state: String
        var detail: String
        var ambiguous: Bool = false
    }

    private let rows: [DemoRow] = [
        DemoRow(icon: "checkmark.circle.fill", color: .green,
                title: "archive-2026.zip", state: String(localized: "Matched"),
                detail: "/Volumes/Backup/Downloads/archive-2026.zip · 65 MB"),
        DemoRow(icon: "questionmark.circle.fill", color: .orange,
                title: "plan.pdf", state: String(localized: "Ambiguous"),
                detail: "/Volumes/Backup/Downloads/day1/plan.pdf · 2 MB",
                ambiguous: true),
        DemoRow(icon: "doc", color: .secondary,
                title: "old.iso", state: String(localized: "Missing"),
                detail: "/Users/demo/Downloads/old.iso"),
        DemoRow(icon: "exclamationmark.triangle.fill", color: .red,
                title: "broken.dmg", state: String(localized: "Invalid"),
                detail: "digest-mismatch"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "wrench.and.screwdriver")
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "Repair Download Library"))
                        .font(.headline)
                    Text(String(localized: "Only history references are updated; files on disk are never changed."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(String(localized: "Close")) {}
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
            HStack(spacing: 8) {
                Image(systemName: "folder")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Text(verbatim: "/Volumes/Backup/Downloads")
                    .font(.system(size: 10.5, design: .monospaced))
                    .lineLimit(1)
                Spacer()
                Button(String(localized: "Choose Folder…")) {}
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
            Text(String(format: String(localized: "Matched %lld · Ambiguous %lld · Missing %lld · Invalid %lld"),
                        Int64(1), Int64(1), Int64(1), Int64(1)))
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: row.icon)
                            .font(.system(size: 13))
                            .foregroundStyle(row.color)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(row.title)
                                    .font(.system(size: 12, weight: .medium))
                                Text(row.state)
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(row.color)
                            }
                            Text(verbatim: row.detail)
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        Spacer()
                        if row.ambiguous {
                            Text(String(localized: "Choose file…"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 6)
                        .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55)))
                }
            }
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                Button(String(localized: "Clear Missing Records…")) {}
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                Spacer()
                Button(String(localized: "Apply Relinks")) {}
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                Button(String(localized: "Close")) {}
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("downloads.library.fixture")
    }
}
