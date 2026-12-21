import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// 项目内轨道混音方案（v0.9.30 ⑤-1）：保存当前 audio/video 轨的
/// mute/solo/gain 为命名方案，列表显示有效/缺失轨，选中预览差异后一步应用
/// （一次 undo；无变化不新增 undo）。未知/损坏条目只读保留并显示忽略数量。
struct VideoMixSnapshotsSheet: View {
    @Environment(\.appAccent) private var appAccent: Color
    @ObservedObject var store: VideoEditorStore
    let previewSnapshots: [VideoMixSnapshot]?
    let previewIgnoredCount: Int?
    let previewProject: TimelineCore.Project?
    @Environment(\.dismiss) private var dismiss
    @State private var newName = ""
    @State private var selectedID: UUID?
    @State private var note: String?
    @State private var errorText: String?
    @State private var showRename = false
    @State private var renameDraft = ""
    @State private var pendingDelete: VideoMixSnapshot?
    @State private var showImportPack = false

    init(store: VideoEditorStore,
         previewSnapshots: [VideoMixSnapshot]? = nil,
         previewIgnoredCount: Int? = nil,
         previewProject: TimelineCore.Project? = nil) {
        self.store = store
        self.previewSnapshots = previewSnapshots
        self.previewIgnoredCount = previewIgnoredCount
        self.previewProject = previewProject
        _selectedID = State(initialValue: previewSnapshots?.first?.id)
    }

    private var snapshotList: [VideoMixSnapshot] {
        previewSnapshots ?? store.mixSnapshots
    }

    private var ignoredCount: Int {
        previewIgnoredCount ?? store.ignoredMixSnapshotCount
    }

    private var project: TimelineCore.Project {
        previewProject ?? store.project
    }

    private var selected: VideoMixSnapshot? {
        snapshotList.first { $0.id == selectedID }
    }

    private var currentMixTracks: [TimelineCore.Track] {
        project.tracks.filter { $0.kind == .audio || $0.kind == .video }
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "slider.horizontal.3",
            title: String(localized: "Mix Snapshots"),
            width: 600,
            height: 500,
            closeTitle: String(localized: "Done"),
            showsFooter: false,
            scrollsContent: false,
            actions: {
                Button(String(localized: "Import Mix Pack")) { showImportPack = true }
                    .controlSize(.small)
                    .accessibilityIdentifier("video.mixsnapshot.import")
                Button(String(localized: "Export All…")) { exportAll() }
                    .controlSize(.small)
                    .disabled(snapshotList.isEmpty)
                    .accessibilityIdentifier("video.mixsnapshot.export")
            },
            content: {
                VStack(alignment: .leading, spacing: 12) {
                    Text(String(localized: "Save the current track mute, solo and gain settings as a named project snapshot. Applying a snapshot is one undo step and never copies clips, effects or audio files."))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 6) {
                        TextField(String(localized: "Snapshot name"), text: $newName)
                            .textFieldStyle(.roundedBorder)
                            .controlSize(.small)
                            .onSubmit { saveCurrent() }
                            .accessibilityIdentifier("video.mixsnapshot.name")
                        Button(String(localized: "Save Current Mix…")) { saveCurrent() }
                            .controlSize(.small)
                            .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            .accessibilityIdentifier("video.mixsnapshot.save")
                    }
                    if ignoredCount > 0 {
                        Text(String(format: String(localized: "%lld unsupported snapshot item(s) are kept read-only and ignored."),
                                    ignoredCount))
                            .font(.system(size: 10.5))
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("video.mixsnapshot.ignored")
                    }
                    if snapshotList.isEmpty {
                        Text(String(localized: "No mix snapshots saved in this project."))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(snapshotList) { snapshot in
                                    row(snapshot)
                                }
                            }
                        }
                    }
                    if let selected {
                        selectedDetail(selected)
                    }
                    if let note {
                        Text(note)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("video.mixsnapshot.note")
                    }
                    if let errorText {
                        Text(errorText)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.red)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("video.mixsnapshot.error")
                    }
                }
            },
            footer: { EmptyView() }
        )
        .accessibilityIdentifier("video.mixsnapshot.sheet")
        .sheet(isPresented: $showImportPack) {
            VideoMixImportSheet(store: store)
        }
        .confirmationDialog(
            String(localized: "Delete mix snapshot?"),
            isPresented: Binding(get: { pendingDelete != nil },
                                 set: { if !$0 { pendingDelete = nil } }),
            titleVisibility: .visible
        ) {
            if let snapshot = pendingDelete {
                Button(String(localized: "Delete"), role: .destructive) {
                    delete(snapshot)
                }
            }
            Button(String(localized: "Cancel"), role: .cancel) { pendingDelete = nil }
        } message: {
            if let snapshot = pendingDelete {
                Text(String(format: String(localized: "Remove “%@” from this project? This is one undo step."), snapshot.name))
            }
        }
    }

    private func coverage(_ snapshot: VideoMixSnapshot) -> (valid: Int, missing: Int) {
        let current = Dictionary(uniqueKeysWithValues: currentMixTracks.map { ($0.id, $0) })
        var valid = 0
        var missing = 0
        for state in snapshot.tracks {
            if let track = current[state.trackID] {
                if track.kind == .audio || track.kind == .video { valid += 1 }
            } else {
                missing += 1
            }
        }
        return (valid, missing)
    }

    private func row(_ snapshot: VideoMixSnapshot) -> some View {
        let counts = coverage(snapshot)
        let isSelected = selectedID == snapshot.id
        return Button {
            selectedID = snapshot.id
            note = nil
            errorText = nil
            showRename = false
        } label: {
            HStack(spacing: 8) {
                Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                    .font(.system(size: 10))
                    .foregroundStyle(isSelected ? appAccent : Color.secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text(snapshot.name)
                        .font(.system(size: 12, weight: .medium))
                    Text(String(format: String(localized: "Saved %@ · %lld tracks, %lld missing"),
                                snapshot.createdAt.formatted(.relative(presentation: .named)),
                                counts.valid, counts.missing))
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(7)
            .background(RoundedRectangle(cornerRadius: 6)
                .fill(isSelected ? appAccent.opacity(0.10) : Color.primary.opacity(0.04)))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("video.mixsnapshot.row.\(snapshot.id.uuidString)")
    }

    @ViewBuilder
    private func selectedDetail(_ snapshot: VideoMixSnapshot) -> some View {
        let counts = coverage(snapshot)
        let diffs = diffLines(snapshot)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(snapshot.name)
                    .font(.system(size: 12, weight: .semibold))
                if counts.missing > 0 {
                    Text(String(format: String(localized: "%lld missing track(s) will be skipped"),
                                counts.missing))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.orange)
                }
                Spacer()
                Button(String(localized: "Apply")) { apply(snapshot) }
                    .controlSize(.small)
                    .accessibilityIdentifier("video.mixsnapshot.apply")
                Button(String(localized: "Update from Current Mix")) { updateSelected(snapshot) }
                    .controlSize(.small)
                    .accessibilityIdentifier("video.mixsnapshot.update")
                Button(String(localized: "Rename…")) {
                    renameDraft = snapshot.name
                    showRename.toggle()
                }
                .controlSize(.small)
                .accessibilityIdentifier("video.mixsnapshot.rename")
                Button(String(localized: "Delete")) { pendingDelete = snapshot }
                    .controlSize(.small)
                    .accessibilityIdentifier("video.mixsnapshot.delete")
            }
            if showRename {
                HStack(spacing: 6) {
                    TextField(String(localized: "Snapshot name"), text: $renameDraft)
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.small)
                        .accessibilityIdentifier("video.mixsnapshot.renameField")
                    Button(String(localized: "Apply")) { rename(snapshot) }
                        .controlSize(.small)
                        .accessibilityIdentifier("video.mixsnapshot.renameApply")
                    Button(String(localized: "Cancel")) { showRename = false }
                        .controlSize(.small)
                }
            }
            if diffs.isEmpty {
                Text(String(localized: "Current mix already matches this snapshot."))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(diffs.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
                .accessibilityIdentifier("video.mixsnapshot.diff")
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8)
            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55)))
    }

    private func gainText(_ value: Double?) -> String {
        let db = TimelineCore.clampTrackGainDB(value ?? 0)
        return db == 0 ? "0dB" : String(format: "%+.0fdB", db)
    }

    private func diffLines(_ snapshot: VideoMixSnapshot) -> [String] {
        let current = Dictionary(uniqueKeysWithValues: currentMixTracks.map { ($0.id, $0) })
        var lines: [String] = []
        for state in snapshot.tracks {
            guard let track = current[state.trackID] else {
                lines.append(String(format: String(localized: "Missing track · %@ · skipped"),
                                    String(state.trackID.uuidString.prefix(8))))
                continue
            }
            guard track.kind == .audio || track.kind == .video else { continue }
            var changes: [String] = []
            if track.muted != state.muted {
                changes.append(String(format: String(localized: "muted %@→%@"),
                                      track.muted ? String(localized: "on") : String(localized: "off"),
                                      state.muted ? String(localized: "on") : String(localized: "off")))
            }
            if (track.solo == true) != state.solo {
                changes.append(String(format: String(localized: "solo %@→%@"),
                                      track.solo == true ? String(localized: "on") : String(localized: "off"),
                                      state.solo ? String(localized: "on") : String(localized: "off")))
            }
            let currentGain = TimelineCore.clampTrackGainDB(track.gainDB ?? 0)
            if abs(currentGain - state.gainDB) >= 0.0001 {
                changes.append(String(format: String(localized: "gain %@→%@"),
                                      gainText(track.gainDB), gainText(state.gainDB)))
            }
            if !changes.isEmpty {
                let name = track.name.isEmpty ? String(track.id.uuidString.prefix(8)) : track.name
                lines.append("\(name): " + changes.joined(separator: ", "))
            }
        }
        return lines
    }

    private func saveCurrent() {
        let name = newName
        switch store.saveMixSnapshot(named: name) {
        case .failure(let failure):
            errorText = failure.message
        case .success(let snapshot):
            newName = ""
            selectedID = snapshot.id
            errorText = nil
            note = String(localized: "Saved current mix as a snapshot.")
        }
    }

    private func updateSelected(_ snapshot: VideoMixSnapshot) {
        switch store.saveMixSnapshot(named: snapshot.name, replacingID: snapshot.id) {
        case .failure(let failure):
            errorText = failure.message
        case .success:
            errorText = nil
            note = String(localized: "Updated snapshot from the current mix.")
        }
    }

    private func exportAll() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "MixPack.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        switch VideoMixTransferService.export(path: url.path, snapshotIDs: nil, store: store) {
        case .failure(let error):
            errorText = "Error: \(error.rawValue)"
            note = nil
        case .success(let receipt):
            errorText = nil
            note = String(format: String(localized: "Exported %lld snapshot(s) · %lld track(s) · %@"),
                          Int64(receipt.snapshotCount), Int64(receipt.trackCount), receipt.path)
        }
    }

    private func rename(_ snapshot: VideoMixSnapshot) {
        switch store.renameMixSnapshot(id: snapshot.id, name: renameDraft) {
        case .failure(let failure):
            errorText = failure.message
        case .success:
            errorText = nil
            showRename = false
            note = String(localized: "Snapshot renamed.")
        }
    }

    private func delete(_ snapshot: VideoMixSnapshot) {
        pendingDelete = nil
        switch store.removeMixSnapshot(id: snapshot.id) {
        case .failure(let failure):
            errorText = failure.message
        case .success:
            if selectedID == snapshot.id { selectedID = store.mixSnapshots.first?.id }
            errorText = nil
            note = String(localized: "Snapshot deleted.")
        }
    }

    private func apply(_ snapshot: VideoMixSnapshot) {
        switch store.applyMixSnapshot(id: snapshot.id) {
        case .failure(let failure):
            errorText = failure.message
        case .success(let result):
            errorText = nil
            if result.appliedTrackIDs.isEmpty {
                note = String(format: String(localized: "No changes — %lld track(s) already match, %lld missing."),
                              result.unchangedCount, result.missingTrackIDs.count)
            } else {
                note = String(format: String(localized: "Applied %lld track(s) — %lld unchanged, %lld missing."),
                              result.appliedTrackIDs.count, result.unchangedCount,
                              result.missingTrackIDs.count)
            }
        }
    }
}
