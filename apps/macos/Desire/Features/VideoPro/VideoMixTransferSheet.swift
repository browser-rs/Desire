import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// 混音方案跨项目迁移导入预览 Sheet（v0.9.42 V-14）。
struct VideoMixImportSheet: View {
    @ObservedObject var store: VideoEditorStore
    @Environment(\.dismiss) private var dismiss

    @State private var outcome: VideoMixTransferService.PreviewOutcome?
    @State private var selected: Set<Int> = []
    @State private var mappingOverrides: [String: UUID] = [:]
    @State private var policy: VideoMixTransferCore.ConflictPolicy = .rename
    @State private var confirmReplace = false
    @State private var busy = false
    @State private var errorText: String?
    @State private var resultText: String?

    private func mapKey(_ snapshotIndex: Int, _ trackIndex: Int) -> String {
        "\(snapshotIndex)-\(trackIndex)"
    }

    private func chosenTarget(_ snapshot: VideoMixTransferCore.PreviewSnapshot,
                              _ track: VideoMixTransferCore.PreviewTrack) -> UUID? {
        let key = mapKey(snapshot.index, track.trackIndex)
        if let explicit = mappingOverrides[key] { return explicit }
        return track.proposedTrackID
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "shippingbox.and.arrow.backward",
            title: String(localized: "Import Mix Pack"),
            subtitle: String(localized: "Tracks are matched by name and kind. Snapshots only; media is never included."),
            width: 720,
            height: 600,
            scrollsContent: false,
            actions: {
                Button(String(localized: "Close")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("video.mixpack.import.close")
            },
            content: {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        Button(String(localized: "Choose Mix Pack…")) { chooseFile() }
                            .disabled(busy)
                            .accessibilityIdentifier("video.mixpack.import.pick")
                        if let outcome {
                            Text(String(format: String(localized: "%lld snapshot(s) · %lld existing in project"),
                                        Int64(outcome.plan.pack.snapshots.count),
                                        Int64(outcome.plan.existingCount)))
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }

                    if let outcome {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 8) {
                                ForEach(Array(outcome.plan.snapshots.enumerated()), id: \.offset) { _, snapshot in
                                    snapshotCard(snapshot, outcome: outcome)
                                }
                            }.padding(2)
                        }
                        .frame(maxHeight: 310)
                        .accessibilityIdentifier("video.mixpack.import.preview")

                        HStack(spacing: 8) {
                            Picker(String(localized: "Name conflict"), selection: $policy) {
                                Text(String(localized: "Rename")).tag(VideoMixTransferCore.ConflictPolicy.rename)
                                Text(String(localized: "Skip")).tag(VideoMixTransferCore.ConflictPolicy.skip)
                                Text(String(localized: "Replace")).tag(VideoMixTransferCore.ConflictPolicy.replace)
                            }
                            .frame(width: 250)
                            .controlSize(.small)
                            .accessibilityIdentifier("video.mixpack.import.policy")
                            if policy == .replace {
                                Toggle(String(localized: "Confirm replacing existing snapshots"), isOn: $confirmReplace)
                                    .toggleStyle(.checkbox)
                                    .font(.caption)
                                    .accessibilityIdentifier("video.mixpack.import.confirmReplace")
                            }
                            Spacer()
                            Text(String(format: String(localized: "%lld selected"), Int64(selected.count)))
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                    } else if resultText == nil {
                        VStack(spacing: 6) {
                            Image(systemName: "shippingbox").font(.system(size: 22)).foregroundStyle(.tertiary)
                            Text(String(localized: "Choose a mix pack JSON file to preview track mapping and name conflicts."))
                                .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }

                    if let errorText {
                        Text(errorText).font(.caption).foregroundStyle(.red)
                            .textSelection(.enabled)
                            .accessibilityIdentifier("video.mixpack.import.error")
                    }
                    if let resultText {
                        Text(resultText).font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary).textSelection(.enabled)
                            .accessibilityIdentifier("video.mixpack.import.result")
                    }
                }
            },
            footer: {
                HStack(spacing: 8) {
                    if busy { ProgressView().controlSize(.small) }
                    Spacer()
                    Button(String(localized: "Apply Mix Snapshots")) { applyPack() }
                        .disabled(busy || outcome == nil || selected.isEmpty)
                        .accessibilityIdentifier("video.mixpack.import.apply")
                }
            }
        )
        .accessibilityIdentifier("video.mixpack.import.sheet")
    }

    @ViewBuilder
    private func snapshotCard(_ snapshot: VideoMixTransferCore.PreviewSnapshot,
                              outcome: VideoMixTransferService.PreviewOutcome) -> some View {
        let isSelected = selected.contains(snapshot.index)
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Toggle("", isOn: Binding(
                    get: { selected.contains(snapshot.index) },
                    set: { if $0 { selected.insert(snapshot.index) } else { selected.remove(snapshot.index) } }
                ))
                .labelsHidden()
                .toggleStyle(.checkbox)
                .disabled(snapshot.status == "too-many")
                Text(snapshot.name).font(.system(size: 12, weight: .semibold))
                Text(snapshot.status)
                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(statusColor(snapshot.status))
                if let conflictID = snapshot.conflictExistingID {
                    Text(String(format: String(localized: "conflicts with %@"), String(conflictID.uuidString.prefix(8))))
                        .font(.system(size: 9, design: .monospaced)).foregroundStyle(.orange)
                }
                Spacer()
            }
            ForEach(Array(snapshot.tracks.enumerated()), id: \.offset) { _, track in
                let candidates = outcome.targetTracks.filter { $0.kind == track.kind }
                HStack(spacing: 6) {
                    Text("\(track.portableName.isEmpty ? String(localized: "(empty track name)") : track.portableName) [\(track.kind)]")
                        .font(.system(size: 10.5))
                        .frame(width: 220, alignment: .leading)
                        .lineLimit(1)
                    Image(systemName: track.state == "matched-name" || track.state == "matched-index"
                          ? "arrow.right.circle" : "questionmark.circle")
                        .font(.system(size: 10))
                        .foregroundStyle(track.state == "matched-name" || track.state == "matched-index" ? Color.secondary : Color.orange)
                    Picker("", selection: Binding(
                        get: { chosenTarget(snapshot, track) },
                        set: { mappingOverrides[mapKey(snapshot.index, track.trackIndex)] = $0 }
                    )) {
                        Text(String(localized: "Choose target track…")).tag(Optional<UUID>.none)
                        ForEach(candidates, id: \.id) { candidate in
                            Text("\(candidate.name.isEmpty ? String(localized: "Track") : candidate.name) [\(candidate.kind)] #\(candidate.order + 1)")
                                .tag(Optional(candidate.id))
                        }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                    .frame(width: 290)
                    .disabled(!isSelected)
                    .accessibilityIdentifier("video.mixpack.import.map.\(snapshot.index).\(track.trackIndex)")
                }
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 7)
            .fill(Color(nsColor: .controlBackgroundColor).opacity(isSelected ? 0.65 : 0.35)))
        .opacity(isSelected ? 1 : 0.75)
    }

    private func statusColor(_ status: String) -> Color {
        switch status {
        case "ready": return .green
        case "name-conflict": return .orange
        case "too-many": return .red
        default: return .orange
        }
    }

    private func chooseFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.json, .plainText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        busy = true
        errorText = nil
        resultText = nil
        Task { @MainActor in
            defer { busy = false }
            switch VideoMixTransferService.preview(path: url.path, store: store) {
            case .failure(let error):
                errorText = "Error: \(error.rawValue)"
            case .success(let outcome):
                self.outcome = outcome
                self.selected = Set(outcome.plan.snapshots.filter {
                    $0.status == "ready" || $0.status == "name-conflict"
                }.map(\.index))
                mappingOverrides = [:]
                policy = .rename
                confirmReplace = false
            }
        }
    }

    private func applyPack() {
        guard let outcome else { return }
        var mappings: [VideoMixTransferCore.Mapping] = []
        for snapshot in outcome.plan.snapshots where selected.contains(snapshot.index) {
            for track in snapshot.tracks {
                if let target = chosenTarget(snapshot, track) {
                    mappings.append(VideoMixTransferCore.Mapping(
                        snapshotIndex: snapshot.index, trackIndex: track.trackIndex,
                        targetTrackID: target))
                }
            }
        }
        busy = true
        errorText = nil
        resultText = nil
        Task { @MainActor in
            defer { busy = false }
            switch VideoMixTransferService.apply(
                planID: outcome.plan.id, mappings: mappings,
                selectedIndices: selected, policy: policy,
                confirmReplace: confirmReplace, store: store) {
            case .failure(let error):
                errorText = "Error: \(error.rawValue)"
            case .success(let receipt):
                let parts = "added \(receipt.addedNames.count) · renamed \(receipt.renamedNames.count) · replaced \(receipt.replacedNames.count) · skipped \(receipt.skippedNames.count) · undo \(receipt.undoSteps)"
                resultText = receipt.changed
                    ? String(format: String(localized: "Import applied: %@"), parts)
                    : String(format: String(localized: "No changes applied: %@"), parts)
            }
        }
    }
}

/// 离屏快照夹具（`videomixpack`）。
struct VideoMixPackFixtureView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "shippingbox.and.arrow.backward").foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "Import Mix Pack")).font(.headline)
                    Text(String(localized: "Tracks are matched by name and kind. Snapshots only; media is never included."))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button(String(localized: "Close")) {}
                    .buttonStyle(.bordered).controlSize(.small)
            }
            HStack(spacing: 8) {
                Button(String(localized: "Choose Mix Pack…")) {}
                    .buttonStyle(.bordered).controlSize(.small)
                Text(String(format: String(localized: "%lld snapshot(s) · %lld existing in project"),
                            Int64(2), Int64(1)))
                    .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(.secondary)
                Spacer()
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Toggle("", isOn: .constant(true)).labelsHidden().toggleStyle(.checkbox)
                    Text("Voice Lead").font(.system(size: 12, weight: .semibold))
                    Text("ready").font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.green)
                    Spacer()
                }
                HStack(spacing: 6) {
                    Text("Voice [audio]").font(.system(size: 10.5)).frame(width: 220, alignment: .leading)
                    Image(systemName: "arrow.right.circle").foregroundStyle(.secondary)
                    Text("Voice [audio] #1").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                }
                HStack(spacing: 6) {
                    Text("Music [audio]").font(.system(size: 10.5)).frame(width: 220, alignment: .leading)
                    Image(systemName: "arrow.right.circle").foregroundStyle(.secondary)
                    Text("Music [audio] #2").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                }
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 7)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.65)))
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Toggle("", isOn: .constant(true)).labelsHidden().toggleStyle(.checkbox)
                    Text("Music Focus").font(.system(size: 12, weight: .semibold))
                    Text("name-conflict").font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.orange)
                    Text(String(format: String(localized: "conflicts with %@"), "0a9f21ce"))
                        .font(.system(size: 9, design: .monospaced)).foregroundStyle(.orange)
                    Spacer()
                }
                HStack(spacing: 6) {
                    Text("Voice [audio]").font(.system(size: 10.5)).frame(width: 220, alignment: .leading)
                    Image(systemName: "arrow.right.circle").foregroundStyle(.secondary)
                    Text("Voice [audio] #1").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                }
                HStack(spacing: 6) {
                    Text("Music [audio]").font(.system(size: 10.5)).frame(width: 220, alignment: .leading)
                    Image(systemName: "arrow.right.circle").foregroundStyle(.secondary)
                    Text("Music [audio] #2").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                }
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 7)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.65)))
            HStack(spacing: 8) {
                Text(String(localized: "Name conflict")).font(.caption)
                Text(String(localized: "Rename")).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Text(String(format: String(localized: "%lld selected"), Int64(2)))
                    .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(.secondary)
            }
            Text(String(format: String(localized: "Import applied: %@"),
                        "added 1 · renamed 1 · replaced 0 · skipped 0 · undo 1"))
                .font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .padding(18)
        .frame(width: 720, height: 560)
        .accessibilityIdentifier("video.mixpack.import.sheet")
    }
}
