import AppKit
import SwiftUI

private nonisolated struct VideoBulkRelinkCandidate: Identifiable, Equatable {
    let path: String
    let name: String
    let kind: String
    let fileSizeBytes: Int64?
    let duration: Double?
    let width: Double?
    let height: Double?
    let readable: Bool

    var id: String { path }

    var label: String {
        var parts: [String] = [name]
        if let fileSizeBytes {
            parts.append(ByteCountFormatter.string(fromByteCount: fileSizeBytes, countStyle: .file))
        }
        if let duration, duration > 0 {
            parts.append(String(format: "%.1fs", duration))
        }
        if let width, let height {
            parts.append("\(Int(width))×\(Int(height))")
        }
        parts.append(path)
        return parts.joined(separator: " · ")
    }

    init?(json: [String: Any]) {
        guard let path = json["path"] as? String else { return nil }
        self.path = path
        self.name = (json["name"] as? String) ?? (path as NSString).lastPathComponent
        self.kind = (json["kind"] as? String) ?? "unknown"
        if let value = json["fileSizeBytes"] as? Int64 {
            fileSizeBytes = value
        } else if let value = json["fileSizeBytes"] as? Int {
            fileSizeBytes = Int64(value)
        } else if let number = json["fileSizeBytes"] as? NSNumber {
            fileSizeBytes = number.int64Value
        } else {
            fileSizeBytes = nil
        }
        duration = (json["duration"] as? Double) ?? (json["duration"] as? NSNumber)?.doubleValue
        width = (json["width"] as? Double) ?? (json["width"] as? NSNumber)?.doubleValue
        height = (json["height"] as? Double) ?? (json["height"] as? NSNumber)?.doubleValue
        readable = (json["readable"] as? Bool) ?? true
    }
}

private nonisolated struct VideoBulkRelinkRow: Identifiable, Equatable {
    let id: String
    let displayName: String
    let originalPath: String
    let status: String
    let reason: String?
    let candidatePath: String?
    let candidates: [VideoBulkRelinkCandidate]

    init?(json: [String: Any]) {
        guard let id = json["id"] as? String, !id.isEmpty else { return nil }
        self.id = id
        self.originalPath = (json["originalPath"] as? String) ?? ""
        self.displayName = (json["displayName"] as? String)
            ?? (originalPath as NSString).lastPathComponent
        self.status = (json["status"] as? String) ?? "missing"
        self.reason = json["reason"] as? String
        self.candidatePath = json["candidatePath"] as? String
        let rawCandidates = (json["candidates"] as? [[String: Any]]) ?? []
        self.candidates = rawCandidates.compactMap(VideoBulkRelinkCandidate.init(json:))
    }
}

/// VideoPro 缺失素材批量重链 Sheet（v0.9.39 V-11）。
struct VideoBulkRelinkSheet: View {
    let store: VideoEditorStore?
    private let isInjected: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var folder: String
    @State private var scanning = false
    @State private var applying = false
    @State private var scanned: Bool
    @State private var scannedCount: Int
    @State private var truncated: Bool
    @State private var items: [VideoBulkRelinkRow]
    @State private var selectedMatched: Set<String>
    @State private var ambiguousChoice: [String: String]
    @State private var message: String?
    @State private var scanTask: Task<Void, Never>?

    init(store: VideoEditorStore?, injected: [String: Any]? = nil) {
        self.store = store
        self.isInjected = injected != nil
        let rows = ((injected?["items"] as? [[String: Any]]) ?? [])
            .compactMap(VideoBulkRelinkRow.init(json:))
        _folder = State(initialValue: (injected?["folder"] as? String) ?? "")
        _scanned = State(initialValue: injected != nil)
        _scannedCount = State(initialValue: (injected?["scannedCount"] as? Int) ?? 0)
        _truncated = State(initialValue: (injected?["truncated"] as? Bool) ?? false)
        _items = State(initialValue: rows)
        _selectedMatched = State(initialValue: Set(rows
            .filter { $0.status == "matched" && $0.candidatePath != nil }
            .map(\.id)))
        var choices: [String: String] = [:]
        if injected != nil {
            for row in rows where row.status == "ambiguous" {
                if let first = row.candidates.first?.path { choices[row.id] = first }
            }
        }
        _ambiguousChoice = State(initialValue: choices)
        _message = State(initialValue: nil)
    }

    private var missingCount: Int {
        store?.sources.filter(\.isMissing).count ?? items.count
    }

    private var pendingMappings: [[String: String]] {
        var result: [[String: String]] = []
        for row in items {
            if row.status == "matched", selectedMatched.contains(row.id),
               let path = row.candidatePath {
                result.append(["id": row.id, "newPath": path])
            } else if row.status == "ambiguous",
                      let chosen = ambiguousChoice[row.id], !chosen.isEmpty {
                result.append(["id": row.id, "newPath": chosen])
            }
        }
        return result
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "arrow.triangle.2.circlepath",
            title: String(localized: "Relink Missing Media"),
            subtitle: String(format: String(localized: "%lld missing source(s)"), missingCount),
            width: 680,
            height: 500,
            closeTitle: String(localized: "Close"),
            scrollsContent: false,
            actions: { EmptyView() },
            content: {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        TextField(String(localized: "Media folder path"), text: $folder)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11, design: .monospaced))
                            .disabled(isInjected)
                            .accessibilityIdentifier("video.relink.folder")
                        Button(String(localized: "Choose Folder…")) { chooseFolder() }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(isInjected || scanning)
                            .accessibilityIdentifier("video.relink.chooseFolder")
                        Button(String(localized: "Scan")) { startScan() }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .disabled(isInjected || scanning || folder.trimmingCharacters(in: .whitespaces).isEmpty)
                            .accessibilityIdentifier("video.relink.scan")
                    }
                    if scanning {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text(String(localized: "Scanning folder…"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    if scanned {
                        let matched = items.filter { $0.status == "matched" }.count
                        let ambiguous = items.filter { $0.status == "ambiguous" }.count
                        let missing = items.filter { $0.status == "missing" }.count
                        let unreadable = items.filter { $0.status == "unreadable" }.count
                        HStack(spacing: 8) {
                            Text(String(format: String(localized: "Scanned %lld files"), scannedCount))
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.secondary)
                            Text(String(format: String(localized: "%lld matched · %lld ambiguous · %lld missing · %lld unreadable"),
                                        matched, ambiguous, missing, unreadable))
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                            Spacer()
                            if truncated {
                                Text(String(localized: "Scan truncated at limit"))
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(.orange)
                            }
                        }
                    }
                    if items.isEmpty {
                        Text(scanned
                             ? String(localized: "No missing media to relink.")
                             : String(localized: "Choose a folder and scan to find moved media by filename, size and metadata."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                    } else {
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 6) {
                                ForEach(items) { row in
                                    rowView(row)
                                }
                            }
                            .padding(2)
                        }
                        .accessibilityIdentifier("video.relink.list")
                    }
                    if let message {
                        Text(message)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("video.relink.message")
                    }
                }
            },
            footer: {
                HStack(spacing: 10) {
                    Text(String(localized: "Only confirmed mappings are applied. Media files are never moved or modified, and the whole batch is one undo step."))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button(String(localized: "Cancel")) { dismiss() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Button(String(format: String(localized: "Apply (%lld)"), pendingMappings.count)) {
                        applyMappings()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(isInjected || applying || pendingMappings.isEmpty)
                    .accessibilityIdentifier("video.relink.apply")
                }
            }
        )
        .accessibilityIdentifier("video.relink.sheet")
        .onDisappear { scanTask?.cancel() }
    }

    @ViewBuilder
    private func rowView(_ row: VideoBulkRelinkRow) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: iconName(row.status))
                .font(.system(size: 12))
                .foregroundStyle(iconColor(row.status))
                .frame(width: 16)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(verbatim: row.displayName)
                        .font(.system(size: 11, weight: .semibold))
                    Text(statusLabel(row.status))
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(iconColor(row.status))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(iconColor(row.status).opacity(0.12)))
                    if let reason = row.reason {
                        Text(verbatim: reason)
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(.tertiary)
                    }
                    Spacer(minLength: 0)
                }
                Text(verbatim: row.originalPath)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                switch row.status {
                case "matched":
                    if let path = row.candidatePath {
                        Text(verbatim: path)
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                case "ambiguous":
                    HStack(spacing: 6) {
                        Picker("", selection: Binding(
                            get: { ambiguousChoice[row.id] ?? "" },
                            set: { value in
                                ambiguousChoice[row.id] = value.isEmpty ? nil : value
                            })) {
                            Text(String(localized: "Choose a candidate…")).tag("")
                            ForEach(row.candidates) { candidate in
                                Text(verbatim: candidate.label).tag(candidate.path)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .frame(maxWidth: 420, alignment: .leading)
                        .disabled(isInjected)
                        Text(String(format: String(localized: "%lld candidates"), row.candidates.count))
                            .font(.system(size: 9.5))
                            .foregroundStyle(.tertiary)
                    }
                case "unreadable":
                    Text(String(localized: "File exists but could not be read as media"))
                        .font(.system(size: 9.5))
                        .foregroundStyle(.orange)
                default:
                    Text(String(localized: "Not found in the selected folder"))
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                }
            }
            if row.status == "matched", row.candidatePath != nil {
                Toggle("", isOn: Binding(
                    get: { selectedMatched.contains(row.id) },
                    set: { on in
                        if on { selectedMatched.insert(row.id) }
                        else { selectedMatched.remove(row.id) }
                    }))
                .labelsHidden()
                .toggleStyle(.checkbox)
                .disabled(isInjected)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 6)
            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55)))
        .accessibilityIdentifier("video.relink.row.\(row.id)")
    }

    private func iconName(_ status: String) -> String {
        switch status {
        case "matched": return "checkmark.circle.fill"
        case "ambiguous": return "questionmark.circle.fill"
        case "unreadable": return "exclamationmark.triangle.fill"
        default: return "xmark.circle.fill"
        }
    }

    private func iconColor(_ status: String) -> Color {
        switch status {
        case "matched": return .green
        case "ambiguous", "unreadable": return .orange
        default: return .red
        }
    }

    private func statusLabel(_ status: String) -> String {
        switch status {
        case "matched": return String(localized: "Matched")
        case "ambiguous": return String(localized: "Ambiguous")
        case "unreadable": return String(localized: "Unreadable")
        default: return String(localized: "Missing")
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        panel.message = String(localized: "Choose a folder containing the moved media files")
        if panel.runModal() == .OK, let url = panel.url {
            folder = url.path
            message = nil
        }
    }

    private func startScan() {
        guard let store else { return }
        let trimmed = folder.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            message = String(localized: "Choose a folder to scan.")
            return
        }
        scanTask?.cancel()
        scanning = true
        scanned = false
        message = nil
        items = []
        selectedMatched = []
        ambiguousChoice = [:]
        let requests = store.sources.filter(\.isMissing).map {
            VideoMediaRelinkService.request(for: $0)
        }
        scanTask = Task {
            let result = await VideoMediaRelinkService.scan(folder: trimmed, requests: requests)
            guard !Task.isCancelled else { return }
            scanning = false
            if result["ok"] as? Bool == true {
                scanned = true
                scannedCount = result["scannedCount"] as? Int ?? 0
                truncated = result["truncated"] as? Bool ?? false
                let rawItems = (result["items"] as? [[String: Any]]) ?? []
                items = rawItems.compactMap(VideoBulkRelinkRow.init(json:))
                selectedMatched = Set(items
                    .filter { $0.status == "matched" && $0.candidatePath != nil }
                    .map(\.id))
                ambiguousChoice = [:]
                message = items.isEmpty ? String(localized: "No missing media to relink.") : nil
            } else {
                scanned = false
                let code = (result["code"] as? String) ?? "scan-failed"
                let detail = result["message"] as? String
                let summary = detail.map { "\(code) — \($0)" } ?? code
                message = String(format: String(localized: "Scan failed: %@"), summary)
            }
        }
    }

    private func applyMappings() {
        guard let store else { return }
        let mappings = pendingMappings
        guard !mappings.isEmpty else {
            message = String(localized: "Select at least one matched file to apply.")
            return
        }
        applying = true
        let result = VideoMediaRelinkService.apply(mappings: mappings, store: store)
        applying = false
        if result["ok"] as? Bool == true {
            let count = result["appliedCount"] as? Int ?? mappings.count
            message = String(format: String(localized: "Relinked %lld media file(s)."), count)
            dismiss()
        } else {
            let code = (result["code"] as? String) ?? "apply-failed"
            message = String(format: String(localized: "Relink failed: %@"), code)
        }
    }
}

/// 离屏快照夹具（`videorelink`）：固定 matched/ambiguous/missing 预览在 init 备好。
struct VideoRelinkFixtureView: View {
    var body: some View {
        VideoBulkRelinkSheet(store: nil, injected: [
            "folder": "/Volumes/Backup/ProjectMedia",
            "scannedCount": 128,
            "truncated": false,
            "items": [
                ["id": "clip-a", "displayName": "clip-a.mp4",
                 "originalPath": "/Volumes/Old/Project/clip-a.mp4",
                 "status": "matched", "reason": "same-name+size",
                 "candidatePath": "/Volumes/Backup/ProjectMedia/clip-a.mp4",
                 "candidates": []],
                ["id": "clip-b", "displayName": "clip-b.mov",
                 "originalPath": "/Volumes/Old/Project/clip-b.mov",
                 "status": "ambiguous", "candidates": [
                    ["path": "/Volumes/Backup/ProjectMedia/day1/clip-b.mov",
                     "name": "clip-b.mov", "kind": "video", "fileSizeBytes": 12_345_678,
                     "duration": 4.2, "width": 1920, "height": 1080, "readable": true],
                    ["path": "/Volumes/Backup/ProjectMedia/day2/clip-b.mov",
                     "name": "clip-b.mov", "kind": "video", "fileSizeBytes": 13_100_000,
                     "duration": 9.0, "width": 1920, "height": 1080, "readable": true],
                 ]],
                ["id": "clip-c", "displayName": "clip-c.wav",
                 "originalPath": "/Volumes/Old/Project/clip-c.wav",
                 "status": "missing", "candidates": []],
            ],
        ])
    }
}
