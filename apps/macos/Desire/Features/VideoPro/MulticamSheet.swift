import AppKit
import SwiftUI

/// VideoPro 多机位面板（v0.9.11 ⑤-1）：选 2–4 个机位、手动偏移、播放头处
/// 切机位、拍平到第一条视频轨。缩略图只是同一播放头附近的帧，不是实时多画面。
struct MulticamSheet: View {
    @ObservedObject var store: VideoEditorStore
    @ObservedObject private var clock: VideoPlaybackClock

    init(store: VideoEditorStore) {
        self.store = store
        _clock = ObservedObject(wrappedValue: store.playbackClock)
    }
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccent) private var appAccent

    @State private var selection: Set<UUID> = []
    @State private var thumbs: [UUID: CGImage] = [:]
    @State private var offsetDrafts: [UUID: String] = [:]
    @State private var confirmBuild = false
    @State private var confirmReplaceOffsets = false
    @State private var autoSyncBusy = false
    @State private var autoSyncNote: String?
    @State private var driftReports: [MulticamAudioSync.DriftReport] = []
    @State private var message: String?

    private var group: MulticamCore.Group? { store.multicamGroup }
    private var videoSources: [VideoEditorStore.SourceMedia] {
        store.sources.filter { $0.hasVideo && !$0.isStill }
    }
    private var activeAngle: UUID? {
        group.flatMap { MulticamCore.activeAngleID(in: $0, at: store.playhead) }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if let group {
                groupView(group)
            } else {
                createView
            }
        }
        .frame(width: 760, height: 640)
        .onAppear {
            if let group {
                selection = Set(group.angles.compactMap { angle in
                    videoSources.first { $0.url.path == angle.sourcePath }?.id
                })
                offsetDrafts = Dictionary(uniqueKeysWithValues: group.angles.map {
                    ($0.id, String(format: "%.2f", $0.syncOffset))
                })
            }
            loadThumbs()
        }
        .alert(String(localized: "Multicam"), isPresented: Binding(
            get: { message != nil },
            set: { if !$0 { message = nil } })) {
            Button(String(localized: "OK"), role: .cancel) { message = nil }
        } message: {
            Text(message ?? "")
        }
        .confirmationDialog(String(localized: "Replace the current video track?"),
                            isPresented: $confirmBuild) {
            Button(String(localized: "Build Timeline"), role: .destructive) {
                if store.buildMulticamTimeline() {
                    dismiss()
                } else {
                    message = String(localized: "Could not build the multicam timeline.")
                }
            }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text("The first video track will be replaced by the angle cuts. This is one undo step.")
        }
        .confirmationDialog(String(localized: "Replace existing sync offsets?"),
                            isPresented: $confirmReplaceOffsets) {
            Button(String(localized: "Auto Sync and Replace"), role: .destructive) {
                let group = store.multicamGroup
                if let group { runAutoSync(group) }
            }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text("One or more angles already have manual offsets. Auto Sync can overwrite them.")
        }
    }

    private func startAutoSync(_ group: MulticamCore.Group) {
        if group.angles.contains(where: { abs($0.syncOffset) > 0.001 }) {
            confirmReplaceOffsets = true
        } else {
            runAutoSync(group)
        }
    }

    private func runAutoSync(_ group: MulticamCore.Group) {
        guard !autoSyncBusy else { return }
        autoSyncBusy = true
        autoSyncNote = String(localized: "Analyzing the first 60 seconds of each angle…")
        Task { @MainActor in
            let outcomes = await MulticamAudioSync.offsets(for: group.angles)
            defer { autoSyncBusy = false }
            var offsets: [UUID: Double] = [:]
            for outcome in outcomes {
                if let offset = outcome.offset { offsets[outcome.angleID] = offset }
            }
            if !offsets.isEmpty {
                _ = store.setMulticamOffsets(offsets)
            }
            let synced = outcomes.filter { $0.offset != nil }.count
            let failed = outcomes.count - synced
            let usedTimecode = outcomes.contains { $0.offset != nil && $0.method == "timecode" }
            if failed == 0 {
                autoSyncNote = usedTimecode
                    ? String(localized: "Auto synced \(synced) angle(s) by timecode.")
                    : String(localized: "Auto synced \(synced) angle(s).")
            } else {
                autoSyncNote = usedTimecode
                    ? String(localized: "Auto synced \(synced) angle(s) by timecode; \(failed) kept manual/unsynced.")
                    : String(localized: "Auto synced \(synced) angle(s); \(failed) kept manual/unsynced.")
            }
            if failed > 0 {
                let reasons = outcomes.filter { $0.offset == nil }
                    .compactMap(\.reason).prefix(2).joined(separator: " · ")
                autoSyncNote = (autoSyncNote ?? "") + " " + reasons
            }
            let reports = await MulticamAudioSync.driftReports(for: group.angles)
            driftReports = reports
            if !reports.isEmpty {
                autoSyncNote = (autoSyncNote ?? "") + " "
                    + String(localized: "Drift detected — apply manual offsets per section:")
                    + " " + reports.map(\.summary).joined(separator: " · ")
            }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "rectangle.stack.badge.person.crop")
                .foregroundStyle(appAccent)
            VStack(alignment: .leading, spacing: 2) {
                Text(String(localized: "Multicam"))
                    .font(.system(size: 13, weight: .semibold))
                Text(String(localized: "Manual sync offsets + angle cuts; thumbnails show the frame near the playhead."))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(String(localized: "Close")) { dismiss() }
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
        .padding(12)
    }

    private var createView: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(String(localized: "Select 2–4 video sources for this multicam group."))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            List(selection: $selection) {
                ForEach(videoSources) { source in
                    HStack(spacing: 8) {
                        Image(systemName: "film")
                            .foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(source.name)
                                .font(.system(size: 12))
                            Text(String(format: "%.1fs", source.duration))
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.tertiary)
                        }
                        Spacer()
                    }
                    .tag(source.id)
                }
            }
            .listStyle(.inset)
            HStack {
                Text(String(localized: "\(selection.count) selected"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Spacer()
                Button(String(localized: "Create Multicam")) {
                    let sources = videoSources.filter { selection.contains($0.id) }
                    if store.createMulticam(from: sources) {
                        offsetDrafts = [:]
                        loadThumbs()
                    } else {
                        message = String(localized: "Select 2–4 video sources (not still images).")
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(selection.count < 2 || selection.count > 4)
            }
            .padding(.bottom, 8)
        }
        .padding(12)
    }

    private func groupView(_ group: MulticamCore.Group) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(String(localized: "Angles"))
                    .font(.system(size: 12, weight: .semibold))
                Text(String(format: String(localized: "Playhead %.2fs"), store.playhead))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
                Spacer()
                Button(String(localized: "Auto Sync")) {
                    startAutoSync(group)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(autoSyncBusy || group.angles.count < 2)
                Button(String(localized: "Clear Multicam")) {
                    store.clearMulticam()
                    selection = []
                    thumbs = [:]
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                Button(String(localized: "Build Timeline")) {
                    confirmBuild = true
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
            if let autoSyncNote {
                Text(autoSyncNote)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            if !driftReports.isEmpty {
                HStack(spacing: 8) {
                    Text(String(localized: "Apply segmented drift:"))
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                    ForEach(driftReports, id: \.angleID) { report in
                        Button(String(localized: "Apply \(report.label)")) {
                            if store.applyMulticamSegments(angleID: report.angleID,
                                                           segments: report.segments) {
                                driftReports.removeAll { $0.angleID == report.angleID }
                                autoSyncNote = String(localized: "Applied segmented drift to \(report.label).")
                            }
                        }
                        .controlSize(.small)
                        .buttonStyle(.bordered)
                        .help(String(localized: "Use the detected per-section offsets; this is one undo step."))
                    }
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(group.angles) { angle in
                        angleCard(angle, group: group)
                    }
                }
            }
            Divider()
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(String(localized: "Cuts"))
                        .font(.system(size: 12, weight: .semibold))
                    if group.cuts.isEmpty {
                        Text(String(localized: "No cuts yet — the first angle plays to the end."))
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    } else {
                        ScrollView {
                            VStack(spacing: 4) {
                                ForEach(group.cuts) { cut in
                                    HStack(spacing: 6) {
                                        Text(String(format: "%.2fs", cut.start))
                                            .font(.system(size: 10, design: .monospaced))
                                            .frame(width: 54, alignment: .leading)
                                        Text(angleName(cut.angleID, in: group))
                                            .font(.system(size: 11))
                                        Spacer()
                                        Button {
                                            store.removeMulticamCut(id: cut.id)
                                        } label: {
                                            Image(systemName: "xmark")
                                                .font(.system(size: 9))
                                        }
                                        .buttonStyle(.plain)
                                        .help(String(localized: "Remove cut"))
                                    }
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 3)
                                    .background(RoundedRectangle(cornerRadius: 4)
                                        .fill(.quaternary.opacity(0.5)))
                                }
                            }
                        }
                        .frame(maxHeight: 180)
                    }
                }
                .frame(width: 260, alignment: .leading)
                VStack(alignment: .leading, spacing: 6) {
                    Text(String(localized: "Switch at Playhead"))
                        .font(.system(size: 12, weight: .semibold))
                    ForEach(Array(group.angles.enumerated()), id: \.element.id) { index, angle in
                        Button {
                            if !store.setMulticamCut(at: store.playhead, angleID: angle.id) {
                                message = String(localized: "Could not add the cut.")
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Text("\(index + 1)")
                                    .font(.system(size: 10, design: .monospaced))
                                Text(angle.label)
                                Spacer()
                                if activeAngle == angle.id {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 9, weight: .bold))
                                }
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    Text(String(localized: "Auto Sync estimates a constant offset from the first 60 seconds; it is not sample-accurate."))
                        .font(.system(size: 9.5))
                        .foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.bottom, 8)
        }
        .padding(12)
    }

    private func angleCard(_ angle: MulticamCore.Angle, group: MulticamCore.Group) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            ZStack {
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.black.opacity(0.75))
                if let image = thumbs[angle.id] {
                    Image(nsImage: NSImage(cgImage: image, size: .zero))
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                } else {
                    Image(systemName: "film")
                        .foregroundStyle(.secondary)
                }
                if activeAngle == angle.id {
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(appAccent, lineWidth: 2)
                }
            }
            .frame(width: 190, height: 110)
            .clipped()
            Text(angle.label)
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)
            HStack(spacing: 4) {
                Text(String(localized: "Offset"))
                    .font(.system(size: 9.5))
                    .foregroundStyle(.secondary)
                TextField("0.00", text: Binding(
                    get: { offsetDrafts[angle.id] ?? String(format: "%.2f", angle.syncOffset) },
                    set: { offsetDrafts[angle.id] = $0 }))
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 10, design: .monospaced))
                    .frame(width: 64)
                    .onSubmit {
                        let raw = offsetDrafts[angle.id] ?? ""
                        guard let value = Double(raw), value.isFinite else {
                            offsetDrafts[angle.id] = String(format: "%.2f", angle.syncOffset)
                            return
                        }
                        _ = store.setMulticamOffset(angleID: angle.id, offset: value)
                    }
            }
        }
    }

    private func angleName(_ id: UUID, in group: MulticamCore.Group) -> String {
        group.angles.first { $0.id == id }?.label ?? "?"
    }

    private func loadThumbs() {
        guard let group else { return }
        for angle in group.angles {
            let url = URL(fileURLWithPath: angle.sourcePath)
            Task { @MainActor in
                let images = await VideoThumbnailCache.shared.thumbnails(for: url)
                guard !images.isEmpty else { return }
                let duration = store.sources.first { $0.url.path == angle.sourcePath }?.duration ?? 1
                let local = max(0, store.playhead + angle.syncOffset)
                let ratio = max(0, min(0.999, local / max(0.1, duration)))
                thumbs[angle.id] = images[min(images.count - 1,
                                             Int(ratio * Double(images.count)))]
            }
        }
    }
}
