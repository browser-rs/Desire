import AppKit
import SwiftUI

/// 工程 LUT 体检与缺失重链 Sheet（v0.9.40 V-12）。
struct VideoLUTHealthSheet: View {
    @ObservedObject var store: VideoEditorStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccent) private var appAccent

    @State private var entries: [VideoLUTHealthCore.HealthEntry] = []
    @State private var summary = VideoLUTHealthCore.Summary()
    @State private var previewItems: [VideoLUTHealthCore.RelinkItem] = []
    @State private var folderPath: String?
    @State private var clearKeys: Set<String> = []
    @State private var relinkSelected: Set<String> = []
    @State private var choices: [String: String] = [:]
    @State private var message: String?
    @State private var busy = false
    @State private var showClearConfirm = false

    private var unhealthyCount: Int {
        summary.missing + summary.invalid + summary.unreadable
    }

    private var relinkMappings: [(fromPath: String, newPath: String)] {
        previewItems.compactMap { item in
            guard relinkSelected.contains(item.pathKey) else { return nil }
            if item.state == .matched, let candidate = item.candidate {
                return (item.pathKey, candidate.path)
            }
            if item.state == .ambiguous, let path = choices[item.pathKey], !path.isEmpty {
                return (item.pathKey, path)
            }
            return nil
        }
    }

    var body: some View {
        DesireSheetScaffold(
            icon: unhealthyCount > 0 ? "exclamationmark.triangle.fill" : "checkmark.seal",
            title: String(localized: "LUT Health Report"),
            subtitle: String(localized: "Scans LUT files referenced by clips in this project. Media and LUT source files are never modified."),
            accent: unhealthyCount > 0 ? .orange : .green,
            width: 720,
            height: 600,
            scrollsContent: false,
            actions: {
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
            },
            content: {
                VStack(alignment: .leading, spacing: 12) {
                    summaryRow
                    if entries.isEmpty {
                        Text(String(localized: "No LUT references in this project."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in
                                    healthRow(entry)
                                }
                                if !previewItems.isEmpty {
                                    Divider().padding(.vertical, 2)
                                    Text(String(localized: "Suggested LUT Relinks"))
                                        .font(.system(size: 11, weight: .semibold))
                                    ForEach(Array(previewItems.enumerated()), id: \.offset) { _, item in
                                        previewRow(item)
                                    }
                                }
                            }
                            .padding(2)
                        }
                        .accessibilityIdentifier("video.lut.health.list")
                    }
                    if let message {
                        Text(message)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("video.lut.health.message")
                    }
                }
            },
            footer: { footerContent }
        )
        .accessibilityIdentifier("video.lut.health.sheet")
        .task { await reloadHealth() }
        .alert(String(localized: "Clear selected LUT references?"), isPresented: $showClearConfirm) {
            Button(String(localized: "Clear References"), role: .destructive) {
                clearSelected()
            }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text(String(localized: "Only removes the LUT reference from affected clips and resets its intensity; other color adjustments are kept. Files on disk are never deleted. One undo reverts the change."))
        }
    }

    private var summaryRow: some View {
        HStack(spacing: 8) {
            Text(String(format: String(localized: "%lld LUTs · OK %lld · Missing %lld · Invalid %lld · Unreadable %lld · Affected clips %lld"),
                        Int64(summary.total), Int64(summary.ok), Int64(summary.missing),
                        Int64(summary.invalid), Int64(summary.unreadable),
                        Int64(summary.affectedClips)))
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("video.lut.health.summary")
            if summary.truncated {
                Text(String(localized: "truncated"))
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }
            Spacer()
            if let folderPath {
                Text(folderPath)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: 240, alignment: .trailing)
            }
        }
    }

    private func healthRow(_ entry: VideoLUTHealthCore.HealthEntry) -> some View {
        let selectable = entry.status != .ok
        return HStack(alignment: .top, spacing: 7) {
            if selectable {
                Button {
                    if clearKeys.contains(entry.pathKey) {
                        clearKeys.remove(entry.pathKey)
                    } else {
                        clearKeys.insert(entry.pathKey)
                    }
                } label: {
                    Image(systemName: clearKeys.contains(entry.pathKey) ? "checkmark.square.fill" : "square")
                        .font(.system(size: 11))
                        .foregroundStyle(clearKeys.contains(entry.pathKey) ? appAccent : .secondary)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("video.lut.health.clearCheck.\(entry.pathKey)")
            } else {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(.green)
                    .frame(width: 13)
            }
            Image(systemName: icon(for: entry.status))
                .font(.system(size: 12))
                .foregroundStyle(color(for: entry.status))
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text((entry.rawPath as NSString).lastPathComponent)
                        .font(.system(size: 11.5, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(statusLabel(entry.status))
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(color(for: entry.status))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(color(for: entry.status).opacity(0.12)))
                    if let title = entry.title, let dimension = entry.dimension {
                        Text("\(title) · \(dimension)³")
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    if let code = entry.errorCode {
                        Text(code)
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Text(String(format: String(localized: "%lld clip(s)"), Int64(entry.clipIDs.count)))
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.tertiary)
                }
                Text(entry.rawPath)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .padding(7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55)))
    }

    private func previewRow(_ item: VideoLUTHealthCore.RelinkItem) -> some View {
        let selectable: Bool = {
            switch item.state {
            case .matched: return true
            case .ambiguous: return !(choices[item.pathKey] ?? "").isEmpty
            default: return false
            }
        }()
        return HStack(alignment: .top, spacing: 7) {
            if item.state == .matched || item.state == .ambiguous {
                Button {
                    guard selectable else { return }
                    if relinkSelected.contains(item.pathKey) {
                        relinkSelected.remove(item.pathKey)
                    } else {
                        relinkSelected.insert(item.pathKey)
                    }
                } label: {
                    Image(systemName: relinkSelected.contains(item.pathKey) ? "checkmark.square.fill" : "square")
                        .font(.system(size: 11))
                        .foregroundStyle(relinkSelected.contains(item.pathKey) ? appAccent : .secondary)
                }
                .buttonStyle(.plain)
                .disabled(!selectable)
            } else {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 11))
                    .foregroundStyle(.orange)
                    .frame(width: 13)
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text((item.rawPath as NSString).lastPathComponent)
                        .font(.system(size: 11, weight: .medium))
                    Text(previewStateLabel(item.state))
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(previewColor(item.state))
                    let count = item.clipIDs.count
                    Text(String(format: String(localized: "%lld clip(s)"), Int64(count)))
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.tertiary)
                    Spacer(minLength: 0)
                }
                if item.state == .matched, let candidate = item.candidate {
                    Text(candidateDetail(candidate))
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                } else if item.state == .ambiguous {
                    Picker("", selection: Binding(
                        get: { choices[item.pathKey] ?? "" },
                        set: { value in
                            choices[item.pathKey] = value
                            if value.isEmpty {
                                relinkSelected.remove(item.pathKey)
                            } else {
                                relinkSelected.insert(item.pathKey)
                            }
                        })) {
                        Text(String(localized: "Choose file…")).tag("")
                        ForEach(item.candidates, id: \.path) { candidate in
                            Text(candidateDetail(candidate)).tag(candidate.path)
                        }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                    .frame(maxWidth: 440)
                } else if item.state == .missing {
                    Text(String(localized: "No matching .cube file found in this folder."))
                        .font(.system(size: 9.5))
                        .foregroundStyle(.orange)
                } else if let reason = item.reason {
                    Text(VideoLUTHealthService.message(for: reason))
                        .font(.system(size: 9.5))
                        .foregroundStyle(.orange)
                }
            }
        }
        .padding(7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.35)))
    }

    private var footerContent: some View {
        HStack(spacing: 8) {
            Button(String(localized: "Scan Folder…")) { chooseFolder() }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(busy)
                .accessibilityIdentifier("video.lut.health.scan")
            Spacer()
            Button(String(format: String(localized: "Clear %lld Selected"), Int64(clearKeys.count))) {
                showClearConfirm = true
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(busy || clearKeys.isEmpty)
            .accessibilityIdentifier("video.lut.health.clear")
            Button(String(format: String(localized: "Apply %lld Relink(s)"), Int64(relinkMappings.count))) {
                applySelected()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .disabled(busy || relinkMappings.isEmpty)
            .accessibilityIdentifier("video.lut.health.apply")
            Button(String(localized: "Close")) { dismiss() }
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
    }

    // MARK: - Actions

    private func reloadHealth() async {
        let outcome = await VideoLUTHealthService.health(store: store)
        entries = outcome.entries
        summary = outcome.summary
        clearKeys = Set(outcome.entries.filter { $0.status != .ok }.map(\.pathKey))
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.message = String(localized: "Choose a folder containing .cube LUT files")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        scanFolder(url.path)
    }

    private func scanFolder(_ path: String) {
        busy = true
        message = nil
        Task { @MainActor in
            let preview = await VideoLUTHealthService.preview(folder: path, store: store)
            let health = await VideoLUTHealthService.health(store: store)
            entries = health.entries
            summary = health.summary
            clearKeys = Set(health.entries.filter { $0.status != .ok }.map(\.pathKey))
            busy = false
            switch preview {
            case .failure(let error):
                previewItems = []
                message = error.message
            case .success(let outcome):
                folderPath = outcome.folder
                previewItems = outcome.items
                relinkSelected = Set(outcome.items.compactMap {
                    $0.state == .matched ? $0.pathKey : nil
                })
                choices = [:]
                if outcome.items.isEmpty {
                    message = String(localized: "No unhealthy LUT references found.")
                }
            }
        }
    }

    private func applySelected() {
        let mappings = relinkMappings
        guard !mappings.isEmpty else { return }
        busy = true
        message = nil
        Task { @MainActor in
            let result = await VideoLUTHealthService.apply(mappings: mappings, store: store)
            busy = false
            switch result {
            case .failure(let error):
                message = error.message
            case .success(let payload):
                let updated = (payload["updatedClips"] as? Int) ?? 0
                message = String(format: String(localized: "Relinked %lld LUT reference(s); updated %lld clip(s)."),
                                 Int64(mappings.count), Int64(updated))
                previewItems = []
                relinkSelected = []
                choices = [:]
                await reloadHealth()
            }
        }
    }

    private func clearSelected() {
        let paths = Array(clearKeys).sorted()
        guard !paths.isEmpty else { return }
        busy = true
        message = nil
        Task { @MainActor in
            let result = await VideoLUTHealthService.clear(
                paths: paths, confirm: true, store: store)
            busy = false
            if result["ok"] as? Bool == true {
                let updated = (result["updatedClips"] as? Int) ?? 0
                message = String(format: String(localized: "Cleared %lld LUT reference(s); updated %lld clip(s)."),
                                 Int64(paths.count), Int64(updated))
                previewItems = []
                relinkSelected = []
                choices = [:]
                await reloadHealth()
            } else {
                let code = (result["code"] as? String) ?? "apply-failed"
                message = (result["message"] as? String)
                    ?? VideoLUTHealthService.message(for: code)
            }
        }
    }

    // MARK: - Presentation

    private func icon(for status: VideoLUTHealthCore.Status) -> String {
        switch status {
        case .ok: return "checkmark.circle.fill"
        case .missing: return "doc"
        case .unreadable: return "lock"
        case .invalid: return "exclamationmark.triangle.fill"
        }
    }

    private func color(for status: VideoLUTHealthCore.Status) -> Color {
        switch status {
        case .ok: return .green
        case .missing: return .orange
        case .unreadable: return .orange
        case .invalid: return .red
        }
    }

    private func statusLabel(_ status: VideoLUTHealthCore.Status) -> String {
        switch status {
        case .ok: return String(localized: "OK")
        case .missing: return String(localized: "Missing")
        case .unreadable: return String(localized: "Unreadable")
        case .invalid: return String(localized: "Invalid")
        }
    }

    private func previewStateLabel(_ state: VideoLUTHealthCore.MatchState) -> String {
        switch state {
        case .matched: return String(localized: "Matched")
        case .ambiguous: return String(localized: "Ambiguous")
        case .missing: return String(localized: "Missing")
        case .invalid: return String(localized: "Invalid")
        }
    }

    private func previewColor(_ state: VideoLUTHealthCore.MatchState) -> Color {
        switch state {
        case .matched: return .green
        case .ambiguous: return .orange
        case .missing: return .secondary
        case .invalid: return .red
        }
    }

    private func candidateDetail(_ candidate: VideoLUTHealthCore.Candidate) -> String {
        var parts = [candidate.path]
        if let title = candidate.title, let dimension = candidate.dimension {
            parts.append("\(title) · \(dimension)³")
        }
        return parts.joined(separator: " · ")
    }
}

/// 离屏快照夹具（`videoluthealth`）：固定健康/预览在 init 备好。
struct VideoLUTHealthFixtureView: View {
    private struct Row {
        var icon: String
        var color: Color
        var title: String
        var state: String
        var detail: String
        var clips: String
    }

    private let rows: [Row] = [
        Row(icon: "checkmark.circle.fill", color: .green, title: "cinematic.cube",
            state: "OK", detail: "cinematic · 33³ · /LUTs/cinematic.cube", clips: "2 clips"),
        Row(icon: "checkmark.circle.fill", color: .green, title: "look.cube",
            state: "OK", detail: "look · 17³ · /LUTs/look.cube", clips: "1 clip"),
        Row(icon: "doc", color: .orange, title: "old.cube",
            state: "Missing", detail: "/Missing/old.cube · missing-file", clips: "3 clips"),
        Row(icon: "exclamationmark.triangle.fill", color: .red, title: "bad.cube",
            state: "Invalid", detail: "/LUTs/bad.cube · invalid-cube", clips: "1 clip"),
    ]

    private let preview: [Row] = [
        Row(icon: "checkmark.circle.fill", color: .green, title: "old.cube",
            state: "Matched", detail: "/Backup/LUTs/old.cube · old · 33³", clips: "3 clips"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "LUT Health Report"))
                        .font(.headline)
                    Text(String(localized: "Scans LUT files referenced by clips in this project. Media and LUT source files are never modified."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer()
                Button(String(localized: "Close")) {}
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
            Text(String(format: String(localized: "%lld LUTs · OK %lld · Missing %lld · Invalid %lld · Unreadable %lld · Affected clips %lld"),
                        Int64(4), Int64(2), Int64(1), Int64(1), Int64(0), Int64(4)))
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    demoRow(row)
                }
                Divider().padding(.vertical, 2)
                Text(String(localized: "Suggested LUT Relinks"))
                    .font(.system(size: 11, weight: .semibold))
                ForEach(Array(preview.enumerated()), id: \.offset) { _, row in
                    demoRow(row)
                }
            }
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                Button(String(localized: "Scan Folder…")) {}
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                Spacer()
                Button(String(format: String(localized: "Clear %lld Selected"), Int64(2))) {}
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                Button(String(format: String(localized: "Apply %lld Relink(s)"), Int64(1))) {}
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
        .accessibilityIdentifier("video.lut.health.fixture")
    }

    private func demoRow(_ row: Row) -> some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: row.icon)
                .font(.system(size: 12))
                .foregroundStyle(row.color)
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(row.title)
                        .font(.system(size: 11.5, weight: .medium))
                    Text(row.state)
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(row.color)
                    Spacer(minLength: 0)
                    Text(row.clips)
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.tertiary)
                }
                Text(verbatim: row.detail)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 6)
            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55)))
    }
}
