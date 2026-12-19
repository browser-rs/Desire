import AppKit
import SwiftUI

/// VideoPro 工程备份历史 Sheet（v0.9.41 V-13）：列出 `.bak` + 3 代历史并可确认恢复。
struct VideoProjectBackupsSheet: View {
    let targetPath: String
    @State private var entries: [VideoProjectSaveService.ListedBackup] = []
    @State private var busy = false
    @State private var error: String?
    @State private var message: String?
    @State private var pendingRestore: VideoProjectSaveService.ListedBackup?
    @Environment(\.dismiss) private var dismiss

    init(targetPath: String) {
        self.targetPath = targetPath
    }

    var body: some View {
        VideoProjectBackupsContent(
            targetName: URL(fileURLWithPath: targetPath).lastPathComponent,
            entries: entries,
            busy: busy,
            error: error,
            message: message,
            onRefresh: reload,
            onRestore: { pendingRestore = $0 },
            onClose: { dismiss() })
        .task { reload() }
        .confirmationDialog(String(localized: "Restore project backup?"),
                            isPresented: Binding(
                                get: { pendingRestore != nil },
                                set: { if !$0 { pendingRestore = nil } })) {
            Button(String(localized: "Restore Backup")) {
                guard let entry = pendingRestore else { return }
                pendingRestore = nil
                restore(entry)
            }
            Button(String(localized: "Cancel"), role: .cancel) { pendingRestore = nil }
        } message: {
            Text(String(localized: "This replaces the current project file. The current version is saved as a pre-restore history entry first. Media files are never modified."))
        }
    }

    private func reload() {
        error = nil
        switch VideoProjectSaveService.listBackups(target: targetPath) {
        case .success(let list):
            entries = list
            if list.isEmpty { message = String(localized: "No project backups yet.") }
        case .failure(let failure):
            entries = []
            error = VideoProjectSaveService.message(for: failure)
        }
    }

    private func restore(_ entry: VideoProjectSaveService.ListedBackup) {
        guard !busy else { return }
        busy = true
        error = nil
        message = nil
        let result = VideoProjectSaveService.restore(
            target: targetPath, entryID: entry.id, confirm: true)
        switch result {
        case .success(let restored):
            let targetURL = URL(fileURLWithPath: targetPath).standardizedFileURL
            if let session = VideoEditorStore.liveSessions.first(where: {
                $0.projectFileURL?.standardizedFileURL.path == targetURL.path
            }) {
                let previousKey = session.draftSourceKey
                session.loadProjectSnapshot(restored.project)
                session.noteProjectFile(targetURL)
                VideoEditorDraft.remove(for: session.draftSourceKey)
                if previousKey != session.draftSourceKey {
                    VideoEditorDraft.remove(for: previousKey)
                }
                session.pendingDraftNotice = false
            }
            message = String(localized: "Backup restored.")
            busy = false
            reload()
        case .failure(let failure):
            error = VideoProjectSaveService.message(for: failure)
            busy = false
        }
    }
}

private struct VideoProjectBackupsContent: View {
    let targetName: String
    let entries: [VideoProjectSaveService.ListedBackup]
    let busy: Bool
    let error: String?
    let message: String?
    let onRefresh: () -> Void
    let onRestore: (VideoProjectSaveService.ListedBackup) -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "clock.arrow.circlepath").foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "Project Backups")).font(.headline)
                    Text(targetName).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                if busy { ProgressView().controlSize(.small) }
                Button(String(localized: "Refresh"), action: onRefresh)
                    .buttonStyle(.bordered).controlSize(.small).disabled(busy)
                Button(String(localized: "Close"), action: onClose)
                    .buttonStyle(.bordered).controlSize(.small)
                    .keyboardShortcut(.cancelAction)
            }
            Text(String(localized: "Backups are local copies of the .dtl project file. Media files are never modified."))
                .font(.caption).foregroundStyle(.secondary)
            if let error {
                Text(error).font(.caption).foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("video.backups.error")
            } else if let message {
                Text(message).font(.caption).foregroundStyle(.secondary)
                    .accessibilityIdentifier("video.backups.message")
            }
            if entries.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "archivebox").font(.system(size: 20)).foregroundStyle(.secondary)
                    Text(String(localized: "No project backups yet.")).font(.caption).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(entries) { entry in
                            row(entry)
                        }
                    }.padding(2)
                }
            }
            Text(String(localized: "History keeps the previous .bak and the latest 3 generations."))
                .font(.caption2).foregroundStyle(.tertiary)
        }
        .padding(16)
        .frame(width: 640, height: 480)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("video.backups.sheet")
    }

    private func row(_ entry: VideoProjectSaveService.ListedBackup) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: entry.valid ? "doc.on.doc" : "exclamationmark.triangle")
                .font(.system(size: 11))
                .foregroundStyle(entry.valid ? Color.secondary : Color.orange)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title(for: entry))
                        .font(.system(size: 11.5, weight: .semibold))
                    Text(entry.valid ? String(localized: "valid") : String(localized: "invalid"))
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(entry.valid ? Color.secondary : Color.orange)
                    Spacer(minLength: 0)
                }
                Text(entry.savedAt, format: .dateTime.month().day().hour().minute().second())
                    .font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    Text(ByteCountFormatter.string(fromByteCount: Int64(entry.bytes), countStyle: .file))
                    if !entry.sha256.isEmpty { Text(String(entry.sha256.prefix(12))) }
                    if let code = entry.errorCode { Text(code).foregroundStyle(.orange) }
                }.font(.system(size: 9.5, design: .monospaced)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            Button(String(localized: "Restore…")) { onRestore(entry) }
                .buttonStyle(.bordered).controlSize(.small)
                .disabled(busy || !entry.valid)
                .accessibilityIdentifier("video.backups.restore.\(entry.id)")
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 6)
            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55)))
    }

    private func title(for entry: VideoProjectSaveService.ListedBackup) -> String {
        if entry.kind == "bak" { return String(localized: "Previous Save (.bak)") }
        return entry.reason == "restore" ? String(localized: "Before Restore") : String(localized: "Saved Generation")
    }
}

/// 离屏快照夹具（`videoprojectbackups`）：固定 .bak + 3 历史（1 invalid）。
struct VideoProjectBackupsFixtureView: View {
    private let entries: [VideoProjectSaveService.ListedBackup]

    init() {
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        entries = [
            .init(id: "bak", savedAt: base, bytes: 1_100_000,
                  sha256: "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
                  reason: "backup", kind: "bak", valid: true, errorCode: nil),
            .init(id: "backup-20261219-020400-abcd", savedAt: base.addingTimeInterval(-360),
                  bytes: 1_050_000,
                  sha256: "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",
                  reason: "save", kind: "history", valid: true, errorCode: nil),
            .init(id: "backup-20261219-015500-ef01", savedAt: base.addingTimeInterval(-900),
                  bytes: 0,
                  sha256: "",
                  reason: "save", kind: "history", valid: false, errorCode: "decode-failed"),
            .init(id: "pre-restore-20261219-010000-1234", savedAt: base.addingTimeInterval(-3600),
                  bytes: 1_000_000,
                  sha256: "cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc",
                  reason: "restore", kind: "history", valid: true, errorCode: nil),
        ]
    }

    var body: some View {
        VideoProjectBackupsContent(
            targetName: "myvideo.dtl", entries: entries, busy: false,
            error: nil, message: nil, onRefresh: {}, onRestore: { _ in }, onClose: {})
        .accessibilityIdentifier("video.backups.fixture")
    }
}
