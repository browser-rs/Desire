import AVFoundation
import AppKit
import CoreGraphics
import SwiftUI
import UniformTypeIdentifiers

/// 多轨时间线编辑器（v0.8.27 剪辑批，剪映式 v1）：视频轨 + 多音频轨 + 文字轨，
/// 片段拖移/裁边/播放头分割/删除，合成实时预览，文字烧录导出，工程存开。
/// 编辑操作全走 TimelineCore（重叠校验失败即弹回原位）。
struct MultiTrackEditorView: View {
    @Environment(\.appAccent) private var appAccent: Color
    @ObservedObject var store: VideoEditorStore
    /// 代理状态徽标（v0.8.89）：观察 store 才会随生成状态刷新。
    @ObservedObject private var proxies = ProxyMediaStore.shared
    /// 导出编码预设库（菜单随增删刷新）。
    @ObservedObject private var exportPresets = VideoExportPresetStore.shared
    /// 字幕翻译任务（v0.8.96 件 4）：进度条与取消按钮跟着任务状态刷新。
    @ObservedObject private var subtitleJobs = SubtitleTranslationJobs.shared
    /// 端上转写状态（v0.8.96 件 5）：进度条与取消。
    @ObservedObject private var transcriber = VideoTranscriber.shared
    @State private var transcribeTask: Task<Void, Never>?
    /// 命令入口接线（VideoProCommands / 桥 / Agent 共用）。
    @State private var isActiveWired = false
    /// 源监视器正在查看的素材（nil = 关闭）。
    @State private var monitoring: VideoEditorStore.SourceMedia?
    @State private var showHistory = false
    @State private var poolQuery = ""
    @State private var showShortcuts = false
    /// 多机位面板（v0.9.11 ⑤-1）。
    @State private var showMulticam = false
    /// 轨道混音方案面板（v0.9.30 ⑤-1）。
    @State private var showMixSnapshots = false
    @State private var showParity = false
    @State private var showBulkRelink = false
    @State private var showChannelExport = false
    @State private var showExportQueue = false
    @ObservedObject private var exportQueue = VideoExportQueue.shared
    @State private var showProjectBackups = false
    @State private var showDraftLibrary = false
    /// 代理缓存清理策略 Sheet（v0.9.43 V-15）。
    @State private var showProxyCleanup = false
    /// 导出预设包导出/导入 Sheet（v0.9.44 V-16）。
    @State private var presetPackMode: VideoExportPresetPackSheet.Mode?
    /// 正在改名的标记（v0.8.89）。
    @State private var renamingMarker: TimelineCore.Marker?
    @State private var markerNameDraft = ""
    /// 转场时长滑杆的拖动草稿（v0.9.6 件 ⑤）：拖动中不写工程，松手一次 commit。
    @State private var transitionDurationDraft: Double?
    /// 正在编辑 ducking 参数的片段（v0.9.10 ⑤-1）。
    @State private var duckingEditor: UUID?
    /// 正在编辑音频处理链的片段（v0.9.19 ⑤-1）。
    @State private var audioFXEditor: UUID?
    /// 片段导出 GIF/APNG 弹层（v0.9.25 ⑤-1）。
    @State private var showAnimationSheet = false
    @State private var showFrameSequenceSheet = false
    /// 时间线范围操作提示（v0.9.46 V-18）。
    @State private var rangeNotice: String?
    /// 工具侧栏折叠（全屏编辑器；折叠后编辑区铺满标签内容区）。
    @AppStorage("videoPro.sidebarCollapsed", store: AppPrefs.defaults)
    private var sidebarCollapsed = false
    @State private var workspaceTab = 0
    @State private var inspectorVisible = true

    static let laneHeights: [TimelineCore.TrackKind: CGFloat] = [.text: 30, .video: 56, .audio: 40]
    static let laneGap: CGFloat = 6
    static let rulerHeight: CGFloat = 22

    var body: some View {
        VStack(spacing: 0) {
            if store.pendingDraftNotice {
                HStack(spacing: 8) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 11))
                        .foregroundStyle(appAccent)
                    Text(String(localized: "Found unsaved changes from a previous session."))
                        .font(.system(size: 12))
                    Spacer()
                    Button(String(localized: "Restore")) { store.restoreDraft() }
                        .buttonStyle(.borderless)
                    Button(String(localized: "Discard")) { store.discardDraft() }
                        .buttonStyle(.borderless)
                        .foregroundStyle(.red)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 6).fill(.quaternary))
                .padding(.horizontal, 10)
                .padding(.top, 8)
            }
            mainHeader.padding(.horizontal, 10).padding(.vertical, 6)
            Divider()
            workspaceArea
            Divider()
            exportRow.padding(.horizontal, 10).padding(.vertical, 6)

        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .sheet(item: $monitoring) { _ in
            sourceMonitor
        }
        .sheet(isPresented: $showMulticam) {
            MulticamSheet(store: store)
        }
        .sheet(isPresented: $showExportQueue) {
            VideoExportQueueSheet()
        }
        .sheet(isPresented: $showChannelExport) {
            VideoChannelExportSheet(store: store)
        }
        .sheet(isPresented: $showParity) {
            VideoParitySheet(store: store)
        }
        .sheet(isPresented: $showBulkRelink) {
            VideoBulkRelinkSheet(store: store)
        }
        .sheet(isPresented: $showMixSnapshots) {
            VideoMixSnapshotsSheet(store: store)
        }
        .sheet(isPresented: $showAnimationSheet) {
            VideoAnimationSheet(store: store)
        }
        .sheet(isPresented: $showFrameSequenceSheet) {
            FrameSequenceSheet(store: store)
        }
        .sheet(isPresented: $showProjectBackups) {
            if let url = store.projectFileURL {
                VideoProjectBackupsSheet(targetPath: url.path)
            }
        }
        .sheet(isPresented: $showDraftLibrary) {
            VideoDraftLibrarySheet(store: store)
        }
        .sheet(isPresented: $showProxyCleanup) {
            ProxyCleanupSheet()
        }
        .sheet(item: $presetPackMode) { mode in
            VideoExportPresetPackSheet(mode: mode)
        }
        .sheet(item: $renamingMarker) { marker in
            VStack(alignment: .leading, spacing: 12) {
                Text(String(localized: "Rename Marker"))
                    .font(.system(size: 13, weight: .semibold))
                TextField(String(localized: "Marker Name"), text: $markerNameDraft)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 260)
                HStack {
                    Spacer()
                    Button(String(localized: "Cancel")) { renamingMarker = nil }
                    Button(String(localized: "Save")) {
                        store.renameMarker(marker.id, name: markerNameDraft)
                        renamingMarker = nil
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(16)
        }
    }

    private var workspaceArea: some View {
        VSplitView {
            HSplitView {
                if !sidebarCollapsed { libraryPane }
                viewerPane
                if inspectorVisible { inspectorPane }
            }.frame(minHeight: 220, idealHeight: 380)
            timelinePane
        }
    }

    private var libraryPane: some View {
        VStack(spacing: 8) {
            Picker("Workspace Library", selection: $workspaceTab) {
                Text("Media Library").tag(0)
                Text("Tools").tag(1)
            }.pickerStyle(.segmented).labelsHidden().padding(8)
            if workspaceTab == 0 {
                HStack { Button("Add Media…") { addMedia() }; Spacer() }.padding(.horizontal, 10)
                sourcePool
                if store.sources.isEmpty {
                    Text("Import media to build your timeline").font(.caption).foregroundStyle(.secondary).padding()
                }
                Spacer(minLength: 0)
            } else { toolSidebar }
        }.frame(minWidth: 220, idealWidth: 260, maxWidth: 360)
            .accessibilityIdentifier("video.workspace.library")
    }

    private var viewerPane: some View {
        EditorPreview(store: store, accent: appAccent)
            .frame(minWidth: 280, maxWidth: .infinity, minHeight: 180, maxHeight: .infinity)
            .onAppear {
                if !isActiveWired { isActiveWired = true; store.activate() }
            }.accessibilityIdentifier("video.workspace.viewer")
    }

    private var inspectorPane: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text("Clip Inspector").font(.headline).padding(.horizontal, 8)
                if store.selectedClip != nil { inspectorRow }
                else { Text("Select a clip to inspect its properties").font(.caption).foregroundStyle(.secondary).padding(8) }
            }.padding(.vertical, 10)
        }.frame(minWidth: 290, idealWidth: 330, maxWidth: 460)
            .accessibilityIdentifier("video.workspace.inspector")
    }

    private var timelinePane: some View {
        VStack(spacing: 0) {
            zoomRow.padding(.horizontal, 10).padding(.vertical, 6)
            rangeBar.padding(.horizontal, 10).padding(.bottom, 5)
            Divider()
            ScrollView(.vertical) {
                EditorTimeline(store: store, accent: appAccent,
                    onRenameMarker: { marker in renamingMarker = marker; markerNameDraft = marker.name })
                    .frame(height: timelineHeight)
            }
        }.frame(minHeight: 180, idealHeight: 280)
            .accessibilityIdentifier("video.workspace.timeline")
    }

    /// 时间线 In/Out 导出范围工具条（v0.9.46 V-18）。
    private var rangeBar: some View {
        let duration = store.projectDuration
        let range = store.effectiveRange
        return HStack(spacing: 7) {
            Button(String(localized: "In")) {
                switch store.markInAtPlayhead() {
                case .success(let edit):
                    if edit.clearedOut {
                        showRangeNotice(String(localized: "Out point cleared (must be after In)"))
                    } else { rangeNotice = nil }
                case .failure:
                    showRangeNotice(String(localized: "Cannot set an In point on this timeline"))
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
            .disabled(duration <= 0)
            .help(String(localized: "Set In point at playhead (I)"))
            .accessibilityIdentifier("video.range.in")

            Button(String(localized: "Out")) {
                switch store.markOutAtPlayhead() {
                case .success(let edit):
                    if edit.clearedIn {
                        showRangeNotice(String(localized: "In point cleared (must be before Out)"))
                    } else { rangeNotice = nil }
                case .failure:
                    showRangeNotice(String(localized: "Cannot set an Out point on this timeline"))
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
            .disabled(duration <= 0)
            .help(String(localized: "Set Out point at playhead (O)"))
            .accessibilityIdentifier("video.range.out")

            Button(String(localized: "Clear")) {
                store.clearRange()
                rangeNotice = nil
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
            .disabled(store.project.rangeStart == nil && store.project.rangeEnd == nil)
            .help(String(localized: "Clear timeline In/Out range"))
            .accessibilityIdentifier("video.range.clear")

            Text(rangeLabel(duration: duration, range: range))
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundStyle(range == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(appAccent))
                .lineLimit(1)
                .truncationMode(.middle)
                .accessibilityIdentifier("video.range.label")

            if let message = rangeNotice {
                Text(message)
                    .font(.system(size: 10))
                    .foregroundStyle(.orange)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
    }

    private func rangeLabel(duration: Double, range: (start: Double, end: Double)?) -> String {
        if let range {
            return String(format: String(localized: "Range %@ – %@ (%.2fs)"),
                          MediaEditCore.formatTime(range.start),
                          MediaEditCore.formatTime(range.end),
                          range.end - range.start)
        }
        if store.project.rangeStart != nil || store.project.rangeEnd != nil {
            if let start = store.project.rangeStart, store.project.rangeEnd == nil {
                return String(format: String(localized: "In %@ · Out not set"),
                              MediaEditCore.formatTime(start))
            }
            if let end = store.project.rangeEnd, store.project.rangeStart == nil {
                return String(format: String(localized: "Out %@ · In not set"),
                              MediaEditCore.formatTime(end))
            }
            return String(localized: "Saved range is invalid — exporting full timeline")
        }
        return String(localized: "Full timeline")
    }

    private func showRangeNotice(_ message: String) {
        rangeNotice = message
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            if rangeNotice == message { rangeNotice = nil }
        }
    }

    /// 主编辑区顶栏：侧栏开合 + 项目画布菜单（画布是全书签设置，不塞窄侧栏）。
    private var mainHeader: some View {
        HStack(spacing: 8) {
            Button { inspectorVisible.toggle() } label: {
                Image(systemName: "sidebar.right")
            }.buttonStyle(.borderless).help(String(localized: "Toggle Clip Inspector"))
                .accessibilityIdentifier("video.workspace.inspector.toggle")

            Button {
                withAnimation(.easeInOut(duration: 0.18)) {
                    sidebarCollapsed.toggle()
                }
            } label: {
                Image(systemName: sidebarCollapsed ? "sidebar.left" : "sidebar.leading")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(sidebarCollapsed
                  ? String(localized: "Show tools")
                  : String(localized: "Hide tools"))
            Text(String(localized: "VideoPro"))
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Button {
                showMixSnapshots = true
            } label: {
                Label(String(localized: "Mix Snapshots…"), systemImage: "slider.horizontal.3")
                    .font(.system(size: 10.5, weight: .medium))
            }
            .buttonStyle(.borderless)
            .help(String(localized: "Save and restore track mute, solo and gain mixes"))
            .accessibilityIdentifier("video.mixsnapshot.open")
            CanvasMenu(store: store)
        }
    }

    /// 转场类型名（v0.8.90）。
    static func transitionTitle(_ type: TimelineCore.TransitionType) -> String {
        switch type {
        case .dissolve: return String(localized: "Dissolve")
        case .dipToBlack: return String(localized: "Dip to Black")
        case .dipToWhite: return String(localized: "Dip to White")
        case .wipeLeft: return String(localized: "Wipe Left")
        case .wipeRight: return String(localized: "Wipe Right")
        case .pushUp: return String(localized: "Push Up")
        case .pushDown: return String(localized: "Push Down")
        case .zoom: return String(localized: "Zoom")
        }
    }

    private var presetSummary: String {
        let height = store.exportTargetHeight.map { "\(Int($0))p" }
            ?? String(localized: "Source Resolution")
        return store.exportAudioOnly ? String(localized: "Audio Only (m4a)") : height
    }

    private var timelineHeight: CGFloat {
        let lanes = store.project.tracks.reduce(CGFloat(0)) { $0 + (Self.laneHeights[$1.kind] ?? 40) }
        return Self.rulerHeight + CGFloat(store.project.tracks.count) * Self.laneGap + lanes + 8
    }

    // MARK: - 工具侧栏（可折叠）

    /// 全屏编辑器的动作侧栏：项目 / 素材 / 字幕 / 编辑四组，窄屏可整体收起。
    /// 原先是一整条横向按钮行，窗口一窄就挤成两行并压住预览。
    private var toolSidebar: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 6) {
                    Text(String(localized: "Tools"))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.tertiary)
                        .textCase(.uppercase)
                    Spacer()
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            sidebarCollapsed = true
                        }
                    } label: {
                        Image(systemName: "sidebar.leading")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help(String(localized: "Hide tools"))
                }
                .padding(.horizontal, 6)

                sideSection(String(localized: "Project")) {
                    sideButton(String(localized: "New Project"), icon: "doc.badge.plus") {
                        store.newProject()
                    }
                    sideButton(String(localized: "Open Project…"), icon: "folder") {
                        openProject()
                    }
                    sideButton(String(localized: "Save Project…"), icon: "square.and.arrow.down") {
                        saveProject()
                    }
                    sideButton(String(localized: "Drafts…"), icon: "tray.full") {
                        showDraftLibrary = true
                    }
                    sideButton(String(localized: "Project Backups…"), icon: "clock.arrow.circlepath") {
                        openProjectBackups()
                    }
                    sideButton(String(localized: "Export Project Pack…"), icon: "shippingbox") {
                        exportProjectPack()
                    }
                    sideButton(String(localized: "Open Project Pack…"), icon: "shippingbox.fill") {
                        openProjectPack()
                    }
                }

                sideSection(String(localized: "Media")) {
                    sideButton(String(localized: "Add Media…"), icon: "plus.rectangle.on.rectangle") {
                        addMedia()
                    }
                    sideButton(String(localized: "Import Image Sequence…"),
                               icon: "photo.on.rectangle.angled",
                               help: String(localized: "Append a folder of numbered PNG/JPG frames as equal-length still clips")) {
                        importImageSequence()
                    }
                    sideButton(String(localized: "Add Text"), icon: "textformat") {
                        store.addTextClip()
                    }
                    sideButton(String(localized: "Multicam…"), icon: "rectangle.stack.badge.person.crop",
                               help: String(localized: "Sync 2–4 angles and cut between them")) {
                        showMulticam = true
                    }
                }

                sideSection(String(localized: "Subtitles")) {
                    sideMenu(String(localized: "Import Subtitles…"), icon: "square.and.arrow.down",
                             help: String(localized: "Create text clips from an SRT/VTT/ASS file")) {
                        Button(String(localized: "Into the Current Track…")) {
                            importSubtitles(newTrack: false)
                        }
                        Button(String(localized: "As a New Track…")) {
                            importSubtitles(newTrack: true)
                        }
                    }
                    sideButton(String(localized: "Generate Subtitles…"),
                               icon: "waveform.badge.mic",
                               help: String(localized: "Transcribe the first video clip on-device and add subtitle clips")) {
                        generateSubtitles()
                    }
                    sideButton(String(localized: "Translate Subtitles…"),
                               icon: "character.bubble",
                               help: String(localized: "Translate the current subtitle track on-device into a new track")) {
                        translateSubtitles()
                    }
                    sideMenu(String(localized: "Export Subtitles…"),
                             icon: "square.and.arrow.up",
                             help: String(localized: "Write subtitles as an SRT file")) {
                        Button(String(localized: "Current Track (SRT)…")) {
                            exportSubtitles(scope: .currentTrack, format: .srt)
                        }
                        Button(String(localized: "Current Track (VTT)…")) {
                            exportSubtitles(scope: .currentTrack, format: .vtt)
                        }
                        Button(String(localized: "Current Track (ASS, styled)…")) {
                            exportSubtitles(scope: .currentTrack, format: .ass)
                        }
                        Divider()
                        Button(String(localized: "All Tracks (Merged, SRT)…")) {
                            exportSubtitles(scope: .all, format: .srt)
                        }
                        Button(String(localized: "Bilingual (First Two Tracks, SRT)…")) {
                            exportSubtitles(scope: .bilingual, format: .srt)
                        }
                    }
                    if let job = subtitleJobs.activeJob {
                        sideProgress(String(localized: "Translating subtitles"),
                                     value: Double(job.done) / Double(max(1, job.total))) {
                            subtitleJobs.cancel(id: job.id)
                        }
                    }
                    if transcribeTask != nil {
                        sideProgress(String(localized: "Transcribing"),
                                     value: transcriber.progress) {
                            transcribeTask?.cancel()
                            transcribeTask = nil
                        }
                    }
                }

                sideSection(String(localized: "Edit")) {
                    sideButton(String(localized: "Marker"), icon: "bookmark",
                               help: String(localized: "Add a chapter marker at the playhead (M)")) {
                        store.addMarkerAtPlayhead()
                    }
                    VideoPlaybackRegion(clock: store.playbackClock) {
                    sideButton(String(localized: "Split"), icon: "scissors",
                               disabled: store.selectedClip == nil && !store.playheadOverlapsClip) {
                        store.splitAtPlayhead()
                    }
                    sideButton(String(localized: "Split All Tracks"), icon: "square.split.2x1",
                               disabled: !store.playheadOverlapsClip,
                               help: String(localized: "Split All Tracks at Playhead")) {
                        store.splitAllTracks()
                    }
                    }
                    sideButton(String(localized: "Delete"), icon: "trash",
                               disabled: store.selectedClip == nil && store.multiSelection.isEmpty,
                               destructive: true) {
                        store.deleteSelected()
                    }
                    if store.multiSelection.count > 1 {
                        sideButton(String(localized: "Toggle Mute"),
                                   icon: "speaker.slash") {
                            store.toggleMuteSelection()
                        }
                        Text(String(localized: "\(store.multiSelection.count) selected"))
                            .font(.system(size: 9.5))
                            .foregroundStyle(.secondary)
                            .padding(.leading, 8)
                    }
                    sideButton(String(localized: "Mix Snapshots…"),
                               icon: "slider.horizontal.3",
                               help: String(localized: "Save and restore track mute, solo and gain mixes")) {
                        showMixSnapshots = true
                    }
                    sideMenu(String(localized: "Add Track"),
                             icon: "plus.square.on.square") {
                        Button(String(localized: "Video Track")) {
                            store.commit(TimelineCore.addTrack(store.project, kind: .video))
                        }
                        Button(String(localized: "Audio Track")) {
                            store.commit(TimelineCore.addTrack(store.project, kind: .audio))
                        }
                        Button(String(localized: "Text Track")) {
                            store.commit(TimelineCore.addTrack(store.project, kind: .text))
                        }
                    }
                    sideButton(String(localized: "Undo"), icon: "arrow.uturn.backward",
                               disabled: !store.canUndo) {
                        store.undo()
                    }
                    sideButton(String(localized: "History"), icon: "clock.arrow.circlepath",
                               disabled: store.historyEntries.count < 2) {
                        showHistory.toggle()
                    }
                    .popover(isPresented: $showHistory, arrowEdge: .trailing) {
                        historyPanel
                    }
                }
            }
            .padding(12)
        }
        .frame(maxWidth: .infinity)
        .background(Color(nsColor: .windowBackgroundColor).opacity(0.55))
    }

    @ViewBuilder
    private func sideSection<Content: View>(_ title: String,
                                           @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(.tertiary)
                .textCase(.uppercase)
                .padding(.horizontal, 8)
            content()
        }
    }

    private func sideLabel(_ title: String, icon: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 11))
                .frame(width: 15)
            Text(title)
                .font(.system(size: 11.5))
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private func sideButton(_ title: String, icon: String,
                            disabled: Bool = false, destructive: Bool = false,
                            help: String? = nil,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            sideLabel(title, icon: icon)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .foregroundStyle(destructive
                         ? AnyShapeStyle(disabled ? Color.red.opacity(0.4) : Color.red)
                         : AnyShapeStyle(disabled ? Color.secondary : Color.primary))
        .help(help ?? title)
    }

    private func sideMenu<Content: View>(_ title: String, icon: String,
                                         help: String? = nil,
                                         @ViewBuilder content: () -> Content) -> some View {
        Menu {
            content()
        } label: {
            sideLabel(title, icon: icon)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .frame(maxWidth: .infinity, alignment: .leading)
        .help(help ?? title)
    }

    private func sideProgress(_ title: String, value: Double,
                              cancel: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
                Button(action: cancel) {
                    Image(systemName: "xmark.circle")
                        .font(.system(size: 10))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }
            ProgressView(value: min(max(value, 0), 1))
                .controlSize(.mini)
        }
        .padding(.horizontal, 8)
    }

    /// 撤销历史面板（对齐图片编辑器）：栈底在前，点任意步跳回。
    private var historyPanel: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("History")
                .font(.system(size: 11, weight: .semibold))
            ScrollView {
                VStack(spacing: 2) {
                    let entries = store.historyEntries
                    ForEach(Array(entries.enumerated().reversed()), id: \.offset) { index, entry in
                        Button {
                            store.jumpToHistory(index)
                            showHistory = false
                        } label: {
                            HStack(spacing: 6) {
                                Text("\(index)")
                                    .font(.system(size: 9, design: .monospaced))
                                    .foregroundStyle(.tertiary)
                                    .frame(width: 18)
                                Text(entry.isCurrent
                                     ? String(localized: "Current")
                                     : String(localized: "Step \(index)"))
                                    .font(.system(size: 10.5))
                                Spacer()
                                if entry.isCurrent {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 8))
                                        .foregroundStyle(appAccent)
                                }
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 4)
                            .background(RoundedRectangle(cornerRadius: 5)
                                .fill(entry.isCurrent ? appAccent.opacity(0.14) : Color.clear))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.primary)
                    }
                }
            }
            .frame(width: 180, height: 180)
        }
        .padding(10)
    }

    /// 素材池的代理徽标（>1080p 素材自动生成；生成中橙色、就绪绿色、失败红三角）。
    @ViewBuilder
    private func proxyBadge(_ source: VideoEditorStore.SourceMedia) -> some View {
        switch ProxyMediaStore.shared.state(for: source.url) {
        case .generating:
            // 生成中：同一个 "代理" 文案 + 省略号（避免只差省略号的新键撞符号）
            Text(String(localized: "Proxy") + "…")
                .font(.system(size: 8, weight: .medium))
                .foregroundStyle(.orange)
        case .ready:
            Text(String(localized: "Proxy"))
                .font(.system(size: 8, weight: .medium))
                .foregroundStyle(.green)
        case .failed:
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 8))
                .foregroundStyle(.red)
        case .none:
            EmptyView()
        }
    }

    /// 素材池（v0.8.48 增强）：名称筛选、时长/分辨率徽标、双击插入。
    /// 点名字开源监视器，点 + 插入到对应轨道。
    @ViewBuilder
    private var sourcePool: some View {
        if !store.sources.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 10)).foregroundStyle(.secondary)
                    TextField(String(localized: "Filter media…"), text: $poolQuery)
                        .textFieldStyle(.plain).font(.system(size: 11))
                }.padding(8)
                    .background(RoundedRectangle(cornerRadius: 6).fill(.quaternary))
                    .padding(.horizontal, 8)
                if store.sources.contains(where: \.isMissing) {
                    let missingCount = store.sources.filter(\.isMissing).count
                    Button(String(format: String(localized: "Relink Missing (%lld)…"), missingCount)) {
                        showBulkRelink = true
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .accessibilityIdentifier("video.relink.open")
                    .help(String(localized: "Scan a folder for moved media files"))
                }
                Button(String(localized: "Proxy Storage")) { showProxyCleanup = true }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .accessibilityIdentifier("video.proxy.cleanup.open")
                    .help(String(localized: "Review cached proxy files and disk budget"))
                ScrollView(.vertical) {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(filteredSources) { source in
                            HStack(spacing: 5) {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 4) {
                                    Image(systemName: source.hasVideo ? "film" : "waveform")
                                        .font(.system(size: 9))
                                    Text(source.name)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                    }
                                    Text(MediaEditCore.formatClock(source.duration))
                                        .font(.system(size: 8.5, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                    if source.isMissing {
                                        Text(String(localized: "Missing"))
                                            .font(.system(size: 8.5, weight: .semibold))
                                            .foregroundStyle(.red)
                                    }
                                    if let resolution = source.resolution {
                                        Text("\(Int(resolution.width))×\(Int(resolution.height))")
                                            .font(.system(size: 8.5, design: .monospaced))
                                            .foregroundStyle(.tertiary)
                                    }
                                    proxyBadge(source)
                                }
                                .font(.system(size: 10))
                                .foregroundStyle(.primary)
                                .contentShape(Rectangle())
                                .onTapGesture(count: 2) { store.insertSource(source) }
                                .onTapGesture { monitoring = source }
                                .help(String(localized: "Double-click to insert at playhead"))
                                Button {
                                    store.insertSource(source)
                                } label: {
                                    Image(systemName: "plus.circle")
                                        .font(.system(size: 10))
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(appAccent)
                                .help(String(localized: "Insert at Playhead"))
                            }
                            .contextMenu {
                                if source.isMissing {
                                    Button(String(localized: "Relink…")) { relink(source) }
                                }
                                Button(String(localized: "Remove from Media Pool"), role: .destructive) {
                                    store.removeSource(source)
                                }
                                Divider()
                                Button(String(localized: "Generate Proxy")) {
                                    ProxyMediaStore.shared.ensureProxy(for: source.url)
                                }
                                Button(String(localized: "Remove Proxy"), role: .destructive) {
                                    ProxyMediaStore.shared.removeProxy(for: source.url)
                                }
                                Divider()
                                Button(String(localized: "Clear All Proxies"), role: .destructive) {
                                    ProxyMediaStore.shared.clearAll()
                                }
                                Divider()
                                Button(String(localized: "Proxy Storage")) {
                                    showProxyCleanup = true
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(RoundedRectangle(cornerRadius: 6)
                                .fill(Color(nsColor: .controlBackgroundColor)))
                        }
                    }
                    .padding(.horizontal, 2)
                }
            }
        }
    }

    private func relink(_ source: VideoEditorStore.SourceMedia) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.message = String(localized: "Choose the moved file")
        if panel.runModal() == .OK, let url = panel.url {
            store.relinkSource(source, to: url)
        }
    }

    private var filteredSources: [VideoEditorStore.SourceMedia] {
        let needle = poolQuery.trimmingCharacters(in: .whitespaces).lowercased()
        guard !needle.isEmpty else { return store.sources }
        return store.sources.filter { $0.name.lowercased().contains(needle) }
    }

    /// 空工程引导（可发现性）：没有任何素材与片段时给一张上手卡。
    @ViewBuilder
    private var emptyStateCard: some View {
        if store.sources.isEmpty
            && store.project.tracks.allSatisfy({ $0.clips.isEmpty }) {
            HStack(spacing: 12) {
                Image(systemName: "film.stack")
                    .font(.system(size: 26))
                    .foregroundStyle(appAccent)
                VStack(alignment: .leading, spacing: 3) {
                    Text(String(localized: "Add media to start editing"))
                        .font(.system(size: 12, weight: .semibold))
                    Text(String(localized: "Video and audio go onto their own tracks; double-click a source to insert it at the playhead."))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(String(localized: "Add Media…")) { addMedia() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                Button(String(localized: "Shortcuts")) { showShortcuts = true }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .popover(isPresented: $showShortcuts, arrowEdge: .bottom) {
                        shortcutCheatSheet
                    }
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 8)
                .fill(appAccent.opacity(0.08)))
            .overlay(RoundedRectangle(cornerRadius: 8)
                .strokeBorder(appAccent.opacity(0.25), lineWidth: 0.8))
        }
    }

    /// 快捷键速查（与 EditorTimeline.onKeyPress 一一对应）。
    private var shortcutCheatSheet: some View {
        let rows: [(String, String)] = [
            ("Space", String(localized: "Play / Pause")),
            ("J / L", String(localized: "Rewind / Fast-forward")),
            ("K", String(localized: "Pause")),
            ("S", String(localized: "Split at Playhead")),
            ("⌘Z", String(localized: "Undo")),
            ("⌘A", String(localized: "Select All")),
            ("← / →", String(localized: "Step Playhead")),
            ("Home / End", String(localized: "Start / End")),
            ("Delete", String(localized: "Delete Selected")),
            ("⌃K", String(localized: "Add or Remove Keyframe at Playhead")),
            ("M", String(localized: "Add a chapter marker at the playhead (M)")),
            ("I", String(localized: "Set In point at playhead (I)")),
            ("O", String(localized: "Set Out point at playhead (O)")),
            ("F", String(localized: "Freeze the current frame for 1 second")),
        ]
        return VStack(alignment: .leading, spacing: 5) {
            Text(String(localized: "Shortcuts"))
                .font(.system(size: 11, weight: .semibold))
            ForEach(rows, id: \.0) { key, label in
                HStack(spacing: 10) {
                    Text(key)
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .frame(width: 76, alignment: .leading)
                    Text(label)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(12)
        .frame(width: 240)
    }

    /// 源监视器（剪映式）：预览 + 入出点修剪 + 插入播放头。
    private var sourceMonitor: some View {
        SourceMonitorSheet(source: monitoring!, store: store, onClose: { monitoring = nil })
            .padding(24)
            .frame(minWidth: 640)
    }

    private var zoomRow: some View {
        HStack(spacing: 8) {
            Text(String(localized: "Duration: \(MediaEditCore.formatClock(store.projectDuration))"))
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(.secondary)
            Spacer()
            Image(systemName: "minus.magnifyingglass")
                .font(.system(size: 9))
                .foregroundStyle(.secondary)
            Slider(value: $store.pixelsPerSecond, in: 12...200)
                .frame(width: 160)
            Image(systemName: "plus.magnifyingglass")
                .font(.system(size: 9))
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - 检查器

    private var inspectorRow: some View {
        Group {
            if let (track, clip) = store.selectedClip {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 12) {
                        if let text = clip.text {
                            Text(String(localized: "Text Content"))
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                            TextField("", text: Binding(
                                get: { text },
                                set: { store.updateSelectedText($0) }))
                                .textFieldStyle(.roundedBorder)
                                .frame(maxWidth: 280)
                        } else {
                            Text(clip.label)
                                .font(.system(size: 11))
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Text(String(localized: "In: \(MediaEditCore.formatClock(clip.start)) · Length: \(MediaEditCore.formatClock(clip.duration))"))
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                            // 音频片段可在多条音频轨之间移动
                            if track.kind == .audio {
                                Menu {
                                    ForEach(store.project.tracks.filter { $0.kind == .audio }) { target in
                                        Button(target.name) {
                                            store.moveSelected(toTrack: target.id, start: clip.start)
                                        }
                                    }
                                } label: {
                                    Label(String(localized: "Move to Track"), systemImage: "arrow.up.arrow.down")
                                }
                                .menuStyle(.button)
                                .buttonStyle(.borderless)
                                .fixedSize()
                            }
                        }
                        Spacer()
                    }
                    // 片段效果检查器（音视频片段：速度/音量/淡入淡出）
                    if clip.sourceURL != nil {
                        effectsRow(clip, track: track)
                        envelopeRow(clip)
                    }
                    // 构图检查器（v0.8.90）：视频片段的适配/镜像/裁切
                    if clip.sourceURL != nil && track.kind == .video {
                        Divider()
                        FramingInspector(store: store, clip: clip)
                    }
                    // 字幕列表（v0.8.96 件 3）：选中文字片段时列出整条文字轨
                    if clip.text != nil {
                        Divider()
                        SubtitleListEditor(store: store, trackID: track.id, trackName: track.name)
                    }
                    // 标题设计器（v0.8.89）：文字片段
                    if clip.text != nil {
                        Divider()
                        TitleInspector(store: store, clip: clip, trackID: track.id)
                    }
                    // 关键帧检查器（v0.8.89）：视频/文字片段
                    if track.kind != .audio {
                        Divider()
                        KeyframeInspector(store: store, clip: clip, accent: appAccent)
                        Divider()
                        ColorInspector(store: store, clip: clip)
                    }
                }
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 8)
                    .fill(Color(nsColor: .controlBackgroundColor)))
            }
        }
    }

    /// 音量包络编辑器（v0.8.29）：以播放头落点加点、逐点音量滑杆、
    /// 清空回退简单淡变。
    private func envelopeRow(_ clip: TimelineCore.Clip) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            VideoPlaybackRegion(clock: store.playbackClock) {
            Button {
                store.addEnvelopePoint(on: clip.id)
            } label: {
                Label(String(localized: "Add Point at Playhead"), systemImage: "plus.circle")
                    .font(.system(size: 10))
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
            .disabled(!(store.playhead > clip.start && store.playhead < clip.end))
            }
            if !clip.volumeEnvelope.isEmpty {
                ForEach(Array(clip.volumeEnvelope.enumerated()), id: \.offset) { index, point in
                    HStack(spacing: 3) {
                        Text(String(format: "%.0f%%", point.offset * 100))
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(.secondary)
                        Slider(value: Binding(
                            get: { point.volume },
                            set: { store.updateEnvelopePoint(on: clip.id, index: index, volume: $0) }),
                            in: 0...2)
                            .frame(width: 56)
                        Button {
                            store.removeEnvelopePoint(on: clip.id, index: index)
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 8))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                    }
                }
                Button(String(localized: "Clear Envelope")) {
                    store.clearEnvelope(on: clip.id)
                }
                .font(.system(size: 10))
                .buttonStyle(.borderless)
            }
            Spacer()
        }
    }

    private func effectsRow(_ clip: TimelineCore.Clip, track: TimelineCore.Track) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            // 旋转（视频片段）
            if track.kind == .video {
                HStack(spacing: 3) {
                    Button {
                        store.rotateSelected(-1)
                    } label: {
                        Image(systemName: "rotate.left")
                            .font(.system(size: 10))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .help(String(localized: "Rotate Left"))
                    Button {
                        store.rotateSelected(1)
                    } label: {
                        Image(systemName: "rotate.right")
                            .font(.system(size: 10))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .help(String(localized: "Rotate Right"))
                    if clip.quarterTurns != 0 {
                        Text("\(clip.quarterTurns * 90)°")
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            // 速度曲线（v0.8.89，视频片段）：片头 speed → 片尾目标速度线性过渡
            if track.kind == .video, clip.sourceURL != nil {
                Menu {
                    Button(String(localized: "No Ramp")) { store.setSpeedRamp(nil, on: clip.id) }
                    ForEach([0.5, 1, 2, 4], id: \.self) { end in
                        Button(String(format: "→ %.2g×", end)) { store.setSpeedRamp(end, on: clip.id) }
                    }
                } label: {
                    Text(clip.speedRampTo.map { String(format: "%.2g→%.2g×", clip.speed, $0) }
                         ?? String(localized: "Speed Ramp"))
                        .font(.system(size: 10))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(Color.secondary.opacity(0.14)))
                }
                .menuStyle(.button)
                .buttonStyle(.borderless)
                .fixedSize()
                .help(String(localized: "Speed ramp: linearly change the playback speed to the end of the clip"))
            }
            // 音频：归一化 / 闪避（v0.8.89）
            if track.kind == .audio, clip.sourceURL != nil {
                Button {
                    store.setNormalize(clip.normalizeDBFS == nil ? -1 : nil, on: clip.id)
                } label: {
                    Label(String(localized: "Normalize"), systemImage: "waveform.badge.plus")
                        .font(.system(size: 10))
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .tint(clip.normalizeDBFS == nil ? nil : .accentColor)
                .help(String(localized: "Normalize the clip to −1 dBFS using its measured peak"))
                Button {
                    if clip.ducking == nil {
                        store.setDucking(.init(), on: clip.id)
                    }
                    duckingEditor = clip.id
                } label: {
                    Label(clip.ducking.map {
                        String(format: String(localized: "Duck %@ dB"),
                               String(format: "%.0f", $0.amountDB))
                    } ?? String(localized: "Duck"),
                          systemImage: "waveform.path.ecg")
                        .font(.system(size: 10))
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .tint(clip.ducking == nil ? nil : appAccent)
                .help(String(localized: "Duck this clip while other audio plays; adjust amount/attack/release"))
                .popover(isPresented: Binding(
                    get: { duckingEditor == clip.id },
                    set: { if !$0 && duckingEditor == clip.id { duckingEditor = nil } }
                ), arrowEdge: .bottom) {
                    DuckingEditor(store: store, clipID: clip.id)
                }
            }
            // 音频处理链（v0.9.19 ⑤-1）：EQ/压缩/限制，导出时渲染
            if clip.sourceURL != nil, track.kind == .audio || track.kind == .video {
                Button {
                    audioFXEditor = clip.id
                } label: {
                    Label(clip.audioFX?.isActive == true
                          ? String(localized: "Audio Processing")
                          : String(localized: "Audio FX"),
                          systemImage: "slider.horizontal.3")
                        .font(.system(size: 10))
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .tint(clip.audioFX?.isActive == true ? appAccent : nil)
                .help(String(localized: "Denoise, EQ, compressor and limiter applied when exporting"))
                .popover(isPresented: Binding(
                    get: { audioFXEditor == clip.id },
                    set: { if !$0 && audioFXEditor == clip.id { audioFXEditor = nil } }
                ), arrowEdge: .top) {
                    // 向上弹出：按钮贴着时间线底部，向下只剩窗口底边的几十 pt，
                    // 检查器会被裁掉一半（v0.9.23 ⑧-1 实拍）。
                    AudioFXEditor(store: store, clipID: clip.id)
                }
            }
            // 转场（与后邻片段之间的交叉溶解）
            if track.kind == .video, store.hasSuccessor(of: clip.id) {
                Button {
                    store.toggleCrossDissolve(after: clip.id)
                } label: {
                    Label(TimelineCore.crossDissolve(after: clip.id, in: store.project) > 0
                          ? String(localized: "Remove Transition")
                          : String(localized: "Cross Dissolve"),
                          systemImage: "rectangle.leftthird.inset.filled")
                        .font(.system(size: 10))
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                // 转场类型（v0.8.90）：有交叠时可选八种之一
                if let incoming = store.successor(of: clip.id),
                   TimelineCore.crossDissolve(after: clip.id, in: store.project) > 0 {
                    Menu {
                        ForEach(TimelineCore.TransitionType.allCases, id: \.rawValue) { type in
                            Button {
                                store.setTransitionType(of: incoming.id, type: type)
                            } label: {
                                if type == (incoming.incomingTransition ?? .dissolve) {
                                    Label(Self.transitionTitle(type), systemImage: "checkmark")
                                } else {
                                    Text(Self.transitionTitle(type))
                                }
                            }
                        }
                    } label: {
                        Text(Self.transitionTitle(incoming.incomingTransition ?? .dissolve))
                            .font(.system(size: 10, weight: .medium))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.secondary.opacity(0.14)))
                    }
                    .menuStyle(.button)
                    .buttonStyle(.borderless)
                    .fixedSize()
                    .help(String(localized: "Transition type into the next clip"))
                    // 转场时长（v0.9.6 件 ⑤）：0.1s…2s，拖动中只改草稿、松手提交一次。
                    HStack(spacing: 5) {
                        Text(String(localized: "Duration"))
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                        Slider(
                            value: Binding(
                                get: {
                                    transitionDurationDraft
                                        ?? TimelineCore.crossDissolve(after: clip.id,
                                                                      in: store.project)
                                },
                                set: { transitionDurationDraft = $0 }),
                            in: TimelineCore.minTransitionDuration...TimelineCore.maxTransitionDuration,
                            onEditingChanged: { editing in
                                guard !editing, let draft = transitionDurationDraft else { return }
                                store.setTransitionDuration(after: clip.id, duration: draft)
                                transitionDurationDraft = nil
                            })
                            .frame(width: 96)
                        Text(String(format: "%.2fs",
                                    transitionDurationDraft
                                        ?? TimelineCore.crossDissolve(after: clip.id,
                                                                      in: store.project)))
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    .help(String(localized: "Cross-dissolve length; audio fades out/in automatically when it has no manual envelope"))
                }
            }
            // 速度（0.25×–4×；改完提交重定时）
            HStack(spacing: 5) {
                Text(String(localized: "Speed"))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                Menu {
                    ForEach([0.5, 0.75, 1, 1.25, 1.5, 2], id: \.self) { speed in
                        Button(String(format: "%.2g×", speed)) {
                            store.setSpeed(of: clip.id, speed)
                        }
                    }
                } label: {
                    Text(String(format: "%.2g×", clip.speed))
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.secondary.opacity(0.14)))
                }
                .menuStyle(.button)
                .buttonStyle(.borderless)
                .fixedSize()
            }
            // 音量
            HStack(spacing: 5) {
                Image(systemName: "speaker.wave.1")
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
                Slider(value: Binding(
                    get: { clip.volume },
                    set: { store.setAudioEffects(of: clip.id, volume: $0) }), in: 0...2)
                    .frame(width: 80)
                Text("\(Int((clip.volume * 100).rounded()))%")
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(width: 34)
            }
            // 淡入 / 淡出
            HStack(spacing: 5) {
                Text(String(localized: "Fade In"))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                Slider(value: Binding(
                    get: { clip.fadeIn },
                    set: { store.setAudioEffects(of: clip.id, fadeIn: $0) }), in: 0...5)
                    .frame(width: 60)
                Text(String(localized: "Fade Out"))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                Slider(value: Binding(
                    get: { clip.fadeOut },
                    set: { store.setAudioEffects(of: clip.id, fadeOut: $0) }), in: 0...5)
                    .frame(width: 60)
            }
            Spacer()
        }
    }

    // MARK: - 导出行

    private func importExportPresets() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let added = try exportPresets.importPresets(from: url)
            if added == 0 {
                let alert = NSAlert()
                alert.messageText = String(localized: "No new export presets")
                alert.informativeText = String(localized: "Every preset in that file already exists by name.")
                alert.runModal()
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = String(localized: "Could not import export presets")
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }

    private func exportExportPresets() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "Desire Video Presets.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try exportPresets.exportPresets(to: url)
        } catch {
            let alert = NSAlert()
            alert.messageText = String(localized: "Could not export export presets")
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }

    @ViewBuilder
    private var exportRow: some View {
        HStack(spacing: 10) {
            switch store.exportState {
            case .idle:
                Menu {
                    Button(String(localized: "Source Resolution")) {
                        store.exportTargetHeight = nil
                    }
                    Button("1080p") { store.exportTargetHeight = 1080 }
                    Button("720p") { store.exportTargetHeight = 720 }
                    Divider()
                    Button(store.exportAudioOnly
                           ? String(localized: "Video + Audio")
                           : String(localized: "Audio Only (m4a)")) {
                        store.exportAudioOnly.toggle()
                    }
                    Divider()
                    Button(String(localized: "Export Animation…")) {
                        showAnimationSheet = true
                    }
                    .disabled(store.projectDuration <= 0)
                    .accessibilityIdentifier("video.export.animation")
                    Button(String(localized: "Export Frame Sequence…")) {
                        showFrameSequenceSheet = true
                    }
                    .disabled(store.projectDuration <= 0)
                    .accessibilityIdentifier("video.export.frames")
                    Button(String(localized: "Channel Export Pack…")) {
                        showChannelExport = true
                    }
                    .disabled(store.projectDuration <= 0)
                    .accessibilityIdentifier("video.export.channelPack")
                } label: {
                    Label(presetSummary, systemImage: "slider.horizontal.3")
                }
                .menuStyle(.button)
                .buttonStyle(.borderless)
                .fixedSize()
                .help(String(localized: "Resolution & Audio"))
                // 编码预设（v0.8.89）：默认 = AVFoundation 最高质量；选预设走自定义码率。
                Menu {
                    Button(String(localized: "Default Quality")) {
                        store.selectedExportPresetName = ""
                    }
                    Divider()
                    ForEach(exportPresets.presets) { preset in
                        Button(preset.name) {
                            store.selectedExportPresetName = preset.name
                        }
                    }
                    Divider()
                    Button(String(localized: "Import Presets…")) {
                        importExportPresets()
                    }
                    Button(String(localized: "Export Presets…")) {
                        exportExportPresets()
                    }
                    Divider()
                    Button(String(localized: "Export Preset Pack")) {
                        presetPackMode = .export
                    }
                    .accessibilityIdentifier("video.presets.pack.export.open")
                    Button(String(localized: "Import Preset Pack")) {
                        presetPackMode = .importPack
                    }
                    .accessibilityIdentifier("video.presets.pack.import.open")
                } label: {
                    Label(store.selectedExportPresetName.isEmpty
                          ? String(localized: "Default Quality")
                          : store.selectedExportPresetName,
                          systemImage: "film.stack")
                }
                .menuStyle(.button)
                .buttonStyle(.borderless)
                .fixedSize()
                .help(String(localized: "Encoding Preset (bitrate / codec / size)"))
                Button {
                    store.export()
                } label: {
                    Label(String(localized: "Export Timeline"), systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(store.projectDuration <= 0
                          || (store.exportAudioOnly
                              && !store.project.tracks.contains { $0.kind == .video && !$0.clips.isEmpty }
                              && false))
                .help(store.effectiveRange.map { range in
                    String(format: String(localized: "Exports %@ – %@ (%.2fs)"),
                           MediaEditCore.formatTime(range.start),
                           MediaEditCore.formatTime(range.end),
                           range.end - range.start)
                } ?? String(localized: "Export Timeline"))
                if let range = store.effectiveRange {
                    Text(String(format: String(localized: "Range %.2fs"), range.end - range.start))
                        .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(appAccent)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(appAccent.opacity(0.12)))
                        .accessibilityIdentifier("video.export.rangeChip")
                }
                // v0.9.53 V-25：导出队列入口（持久化状态/中断重排/清理）。
                Button {
                    showExportQueue = true
                } label: {
                    Label(exportQueue.entries.isEmpty
                          ? String(localized: "Queue")
                          : String(format: String(localized: "Queue (%lld)"), Int64(exportQueue.entries.count)),
                          systemImage: "list.bullet.rectangle")
                }
                .buttonStyle(.borderless)
                .controlSize(.small)
                .help(String(localized: "Export queue: interrupted/failed exports, requeue and clear finished"))
                .accessibilityIdentifier("video.exportQueue.open")
            case .running(let progress):
                ProgressView(value: progress)
                    .frame(maxWidth: 260)
                Text("\(Int((progress * 100).rounded()))%")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
                Button(String(localized: "Cancel")) { store.cancelExport() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            case .done(let url):
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Button(url.lastPathComponent) {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                }
                .buttonStyle(.plain)
                .foregroundStyle(appAccent)
                .help(String(localized: "Show in Finder"))
                Button {
                    NSWorkspace.shared.open(url)
                } label: {
                    Image(systemName: "play.circle")
                }
                .buttonStyle(.plain)
                .foregroundStyle(appAccent)
                .help(String(localized: "Play Export"))
                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                } label: {
                    Image(systemName: "folder")
                }
                .buttonStyle(.plain)
                .foregroundStyle(appAccent)
                .help(String(localized: "Show in Finder"))
                Button(String(localized: "Check Parity")) { showParity = true }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .accessibilityIdentifier("video.export.parity.open")
                    .help(String(localized: "Compare the export with export-equivalent frames and loudness"))
            case .failed:
                VideoExportStatusView(failure: store.lastExportFailure,
                                      destination: store.lastExportDestination,
                                      onRetry: { store.retryExport() })
            }
            Spacer()
        }
        .padding(.vertical, 2)
        .background {
            if !store.exportHistory.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Divider()
                    ForEach(Array(store.exportHistory.prefix(3).enumerated()),
                            id: \.offset) { _, url in
                        Button {
                            NSWorkspace.shared.activateFileViewerSelecting([url])
                        } label: {
                            Label(url.lastPathComponent, systemImage: "film")
                                .font(.system(size: 10))
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(appAccent.opacity(0.85))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 4)
            }
        }
    }

    // MARK: - 面板

    /// 图片序列导入（v0.9.23 ⑤-2）：选文件夹 + 帧率（默认 24）。
    private func importImageSequence() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        let alert = NSAlert()
        alert.messageText = String(localized: "Import Image Sequence")
        alert.informativeText = String(localized: "Frames are appended to the first video track at this frame rate (1–60 fps).")
        alert.addButton(withTitle: String(localized: "Import"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 80, height: 24))
        field.stringValue = "24"
        alert.accessoryView = field
        guard alert.runModal() == .alertFirstButtonReturn,
              let fps = Double(field.stringValue),
              ImageSequenceCore.isValidFPS(fps) else { return }
        _ = store.addImageSequence(folder: folder, fps: fps)
    }

    private func addMedia() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        store.addSourceFiles(panel.urls)
    }

    /// 字幕端上翻译（v0.8.96 件 4）：当前文字轨 → 新译轨（默认双语并排）。
    /// 语言包未装时不替你下载——任务失败并发通知说明。
    private func translateSubtitles() {
        guard let trackID = currentTextTrackID else { return }
        _ = SubtitleTranslationJobs.shared.start(store: store, trackID: trackID, target: nil)
    }

    /// 端上自动字幕（v0.8.95 件 4；v0.8.96 件 5 逐片段 + 时间线偏移）：按时间线
    /// 顺序转写每条带源的视频 / 音频片段，字幕按片段起点与源内入点换算后导入。
    /// 语言包缺失时先请求系统下载（点了按钮 = 用户动作），下载完再试一次。
    private func generateSubtitles() {
        let clips = store.project.tracks
            .filter { $0.kind == .video || $0.kind == .audio }
            .flatMap(\.clips)
            .filter { $0.sourceURL != nil }
            .sorted { $0.start < $1.start }
        guard !clips.isEmpty else { return }
        let locale = VideoTranscriber.preferredLocale(nil)
        transcribeTask = Task {
            defer { transcribeTask = nil }
            do {
                var cues: [SubtitleCore.Cue]
                do {
                    cues = try await transcribeTimeline(clips, locale: locale)
                } catch VideoTranscriber.TranscribeError.languagePackMissing {
                    try await VideoTranscriber.requestLanguagePack(for: locale)
                    cues = try await transcribeTimeline(clips, locale: locale)
                }
                guard !cues.isEmpty else { return }
                let srt = FileManager.default.temporaryDirectory
                    .appendingPathComponent("desire-subtitles-\(UUID().uuidString).srt")
                try SubtitleCore.encode(cues, as: .srt)
                    .write(to: srt, atomically: true, encoding: .utf8)
                _ = store.importSubtitles(from: srt)
                try? FileManager.default.removeItem(at: srt)
            } catch is CancellationError {
                // 用户取消：静默（任务终态由按钮控制）。
            } catch {
                ProactiveNotificationStore.shared.deliver(
                    title: String(localized: "Subtitles failed"),
                    body: error.localizedDescription,
                    tier: .routine)
            }
        }
    }

    /// 逐片段：取该片段的音频（带源内时间范围）→ 转写 → 按起点 / 入点 / 速度换算。
    private func transcribeTimeline(_ clips: [TimelineCore.Clip],
                                    locale: Locale) async throws -> [SubtitleCore.Cue] {
        var out: [SubtitleCore.Cue] = []
        for clip in clips {
            guard let url = clip.sourceURL else { continue }
            if Task.isCancelled { throw CancellationError() }
            let speed = clip.speed.isFinite && clip.speed > 0 ? clip.speed : 1
            let sourceStart = max(0, clip.sourceStart)
            let sourceDuration = clip.duration * speed
            let audio = try await MediaEditEngine.extractAudio(
                source: url,
                range: CMTimeRange(start: CMTime(seconds: sourceStart, preferredTimescale: 600),
                                   duration: CMTime(seconds: sourceDuration, preferredTimescale: 600)),
                progress: { _ in })
            defer { try? FileManager.default.removeItem(at: audio) }
            do {
                let cues = try await VideoTranscriber.shared.transcribe(
                    audioURL: audio, locale: locale, srtURL: nil)
                out.append(contentsOf: SubtitleTiming.offset(
                    cues, clipStart: clip.start, sourceStart: sourceStart,
                    duration: clip.duration, speed: speed))
            } catch VideoTranscriber.TranscribeError.noSpeech {
                continue
            }
        }
        return out.sorted { $0.start < $1.start }
    }

    /// 当前文字轨：选中片段所在轨（文字轨）优先，否则第一条文字轨。
    private var currentTextTrackID: UUID? {
        if let (track, _) = store.selectedClip, track.kind == .text {
            return track.id
        }
        return store.textTracks.first?.id
    }

    private enum SubtitleExportScope {
        case currentTrack
        case all
        case bilingual
    }

    private func importSubtitles(newTrack: Bool) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = ["srt", "vtt", "ass"].compactMap {
            UTType(filenameExtension: $0)
        }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let target: SubtitleImportTarget
        if newTrack {
            target = .newTrack(named: url.deletingPathExtension().lastPathComponent)
        } else if let id = currentTextTrackID {
            target = .track(id)
        } else {
            target = .firstTextTrack
        }
        _ = store.importSubtitles(from: url, target: target)
    }

    private func exportSubtitles(scope: SubtitleExportScope, format: SubtitleCore.Format) {
        let ext = format == .ass ? "ass" : (format == .vtt ? "vtt" : "srt")
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(store.project.title).\(ext)"
        if let type = UTType(filenameExtension: ext) { panel.allowedContentTypes = [type] }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        switch scope {
        case .currentTrack:
            _ = store.exportSubtitles(to: url, trackID: currentTextTrackID, format: format)
        case .all:
            _ = store.exportSubtitles(to: url, format: format)
        case .bilingual:
            _ = store.exportSubtitles(to: url, bilingual: true, format: format)
        }
    }

    private func saveProject() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(store.project.title).dtl"
        if let type = UTType(filenameExtension: "dtl") { panel.allowedContentTypes = [type] }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        presentSaveResult(store.saveProject(to: url), target: url, allowReplaceCorrupt: false)
    }

    private func presentSaveResult(_ result: Result<VideoProjectSaveCore.Receipt, VideoProjectSaveCore.SaveError>,
                                  target: URL, allowReplaceCorrupt: Bool) {
        switch result {
        case .success:
            return
        case .failure(.targetCorrupt) where !allowReplaceCorrupt:
            let alert = NSAlert()
            alert.messageText = String(localized: "Replace corrupted project?")
            alert.informativeText = String(localized: "The existing project file is corrupted. Replacing keeps the old bytes as a .bak backup first.")
            alert.addButton(withTitle: String(localized: "Replace Corrupted Project"))
            alert.addButton(withTitle: String(localized: "Cancel"))
            if alert.runModal() == .alertFirstButtonReturn {
                presentSaveResult(store.saveProject(to: target, allowReplaceCorrupt: true),
                                  target: target, allowReplaceCorrupt: true)
            }
        case .failure(let error):
            let alert = NSAlert()
            alert.messageText = String(localized: "Could not save project")
            alert.informativeText = "\(error.rawValue): \(VideoProjectSaveService.message(for: error))"
            alert.runModal()
        }
    }

    private func openProjectBackups() {
        guard store.projectFileURL != nil else {
            let alert = NSAlert()
            alert.messageText = String(localized: "Save the project first")
            alert.informativeText = String(localized: "Project backups are available after the project has been saved to a .dtl file.")
            alert.runModal()
            return
        }
        showProjectBackups = true
    }

    private func openProject() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        if let type = UTType(filenameExtension: "dtl") { panel.allowedContentTypes = [type] }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        store.loadProject(from: url)
    }

    /// 导出工程素材自包含包（v0.9.38 V-10）：在大文件 IO 前先在主线程取工程快照并编码。
    private func exportProjectPack() {
        store.syncProjectSources()
        guard let data = try? JSONEncoder().encode(store.project) else {
            let alert = NSAlert()
            alert.messageText = String(localized: "Could not export project pack")
            alert.informativeText = String(localized: "Project could not be encoded")
            alert.runModal()
            return
        }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(store.project.title).dtlpack"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { @MainActor in
            let result = await Task.detached(priority: .userInitiated) {
                VideoProjectPackService.collect(projectData: data, output: url.path)
            }.value
            let alert = NSAlert()
            if result["ok"] as? Bool == true {
                alert.messageText = String(localized: "Project pack exported")
                let count = result["fileCount"] as? Int ?? 0
                let total = result["totalBytes"] as? Int64 ?? 0
                alert.informativeText = String(
                    format: String(localized: "Packed %lld file(s) · %@"),
                    count, ByteCountFormatter.string(fromByteCount: total, countStyle: .file))
            } else {
                alert.messageText = String(localized: "Could not export project pack")
                alert.informativeText = (result["message"] as? String)
                    ?? (result["error"] as? String) ?? String(localized: "Export failed")
            }
            alert.runModal()
        }
    }

    /// 打开 `.dtlpack`：校验并把素材引用映射到包内文件后载入编辑器。
    private func openProjectPack() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { @MainActor in
            let loaded = await Task.detached(priority: .userInitiated) {
                VideoProjectPackService.loadProjectData(directory: url.path)
            }.value
            let alert = NSAlert()
            switch loaded {
            case .success(let data):
                if let project = try? JSONDecoder().decode(TimelineCore.Project.self, from: data) {
                    store.loadProjectPack(project)
                    alert.messageText = String(localized: "Opened project pack")
                    alert.informativeText = url.lastPathComponent
                } else {
                    alert.messageText = String(localized: "Could not open project pack")
                    alert.informativeText = String(localized: "Mapped project could not be decoded")
                }
            case .failure(let error):
                alert.messageText = String(localized: "Could not open project pack")
                alert.informativeText = "\(error.code): \(error.message)"
            }
            alert.runModal()
        }
    }
}

// MARK: - 预览（合成播放 + 文字轨叠加 + 走带控制）

private struct EditorPreview: View {
    @ObservedObject var store: VideoEditorStore
    @ObservedObject private var clock: VideoPlaybackClock

    init(store: VideoEditorStore, accent: Color) {
        self.store = store; self.accent = accent
        _clock = ObservedObject(wrappedValue: store.playbackClock)
    }
    let accent: Color

    var body: some View {
        ZStack {
            Color.black
            PlayerSurfaceOnly(player: store.player)
            if let overlay = currentText {
                Text(overlay)
                    .multilineTextAlignment(.center)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.9), radius: 2)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .padding(.horizontal, 48)
                    .padding(.bottom, 18)
                    .allowsHitTesting(false)
            }
            VStack {
                Spacer()
                HStack(spacing: 10) {
                    Button {
                        store.togglePlay()
                    } label: {
                        Image(systemName: store.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .frame(width: 30, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.white)
                    Text("\(MediaEditCore.formatClock(store.playhead)) / \(MediaEditCore.formatClock(store.projectDuration))")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.85))
                    if store.isPreviewBuilding {
                        VideoPreviewStatusBadge(foreground: .white)
                    }
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
            }
        }
    }

    /// 文字轨当前台词（与导出烧录同一规则：片段区间内显示）。
    private var currentText: String? {
        for track in store.project.tracks where track.kind == .text {
            if let clip = track.clips.first(where: {
                store.playhead >= $0.start && store.playhead < $0.end
            }) {
                return clip.text
            }
        }
        return nil
    }
}

/// 纯渲染命中层：AVPlayerLayer。
private struct PlayerSurfaceOnly: NSViewRepresentable {
    let player: AVPlayer

    final class SurfaceView: NSView {
        var player: AVPlayer? {
            didSet { (layer as? AVPlayerLayer)?.player = player }
        }
        /// 宿主窗口关闭 → 停播（视图卸载路径在关窗时不可靠）。
        var onWindowGone: (() -> Void)?

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            // **必须显式 layer-backed**：`makeBackingLayer` 只在视图真正变成
            // layer-backed 时才被调用——SwiftUI 宿主里不主动置位，self.layer
            // 一直是 nil，播放层永远挂不上，预览恒黑（最小宿主复现实证；
            // 媒体查看器的同款写法一直带着这一行，所以它没事）。
            wantsLayer = true
        }

        required init?(coder: NSCoder) {
            super.init(coder: coder)
            wantsLayer = true
        }

        override var acceptsFirstResponder: Bool { true }
        override func makeBackingLayer() -> CALayer {
            let layer = AVPlayerLayer()
            layer.videoGravity = .resizeAspect
            return layer
        }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window == nil {
                onWindowGone?()
            }
        }
    }

    func makeNSView(context: Context) -> SurfaceView {
        let view = SurfaceView()
        view.player = player
        view.onWindowGone = { player.pause() }
        return view
    }

    func updateNSView(_ view: SurfaceView, context: Context) {
        if view.player !== player { view.player = player }
    }
}

// MARK: - 时间线范围叠加（v0.9.46 V-18）

/// 时间线 In/Out 区域与可拖边界：只绘制可见范围与两个手柄；区域填充/线不拦截
/// 鼠标（allowHitTesting(false)），只有边界手柄可拖；松手才一次提交范围。
private struct TimelineRangeOverlay: View {
    @ObservedObject var store: VideoEditorStore
    let accent: Color
    let totalWidth: CGFloat
    let totalHeight: CGFloat

    @State private var dragRange: (start: Double, end: Double)?

    private enum Edge { case inPoint, outPoint }

    var body: some View {
        Group {
            if let range = dragRange ?? store.effectiveRange {
                let pps = max(1, store.pixelsPerSecond)
                let x = CGFloat(range.start * pps)
                let width = CGFloat(max(1, (range.end - range.start) * pps))
                let areaHeight = max(0, totalHeight - MultiTrackEditorView.rulerHeight)
                Rectangle()
                    .fill(accent.opacity(dragRange == nil ? 0.10 : 0.18))
                    .frame(width: width, height: areaHeight)
                    .offset(x: x, y: MultiTrackEditorView.rulerHeight)
                    .allowsHitTesting(false)
                Rectangle()
                    .fill(accent.opacity(0.75))
                    .frame(width: 1.5, height: areaHeight)
                    .offset(x: x, y: MultiTrackEditorView.rulerHeight)
                    .allowsHitTesting(false)
                Rectangle()
                    .fill(accent.opacity(0.75))
                    .frame(width: 1.5, height: areaHeight)
                    .offset(x: x + width, y: MultiTrackEditorView.rulerHeight)
                    .allowsHitTesting(false)
                handle(edge: .inPoint, range: range)
                    .offset(x: max(0, x - 6), y: 2)
                handle(edge: .outPoint, range: range)
                    .offset(x: min(max(0, totalWidth - 12), x + width - 6), y: 2)
            } else {
                pendingMarker(store.project.rangeStart)
                pendingMarker(store.project.rangeEnd)
            }
        }
        .frame(width: totalWidth, height: totalHeight, alignment: .topLeading)
    }

    @ViewBuilder
    private func pendingMarker(_ time: Double?) -> some View {
        if let time, time.isFinite, time >= 0 {
            let x = CGFloat(min(time, max(store.projectDuration, 0)) * max(1, store.pixelsPerSecond))
            Rectangle()
                .fill(accent.opacity(0.55))
                .frame(width: 1, height: max(0, totalHeight - MultiTrackEditorView.rulerHeight))
                .offset(x: x, y: MultiTrackEditorView.rulerHeight)
                .allowsHitTesting(false)
        }
    }

    private func handle(edge: Edge, range: (start: Double, end: Double)) -> some View {
        RoundedRectangle(cornerRadius: 2)
            .fill(accent)
            .frame(width: 12, height: 16)
            .overlay(
                Image(systemName: edge == .inPoint
                      ? "arrowtriangle.right.fill"
                      : "arrowtriangle.left.fill")
                    .font(.system(size: 5))
                    .foregroundStyle(Color.white)
            )
            .contentShape(Rectangle())
            .help(edge == .inPoint
                  ? String(localized: "Drag In point")
                  : String(localized: "Drag Out point"))
            .gesture(
                DragGesture(minimumDistance: 1)
                    .onChanged { value in
                        guard let current = store.effectiveRange else { return }
                        let pps = max(1, store.pixelsPerSecond)
                        let delta = Double(value.translation.width) / pps
                        let duration = store.projectDuration
                        if edge == .inPoint {
                            let start = min(max(0, current.start + delta),
                                            max(0, current.end - TimelineRangeCore.minRangeSeconds))
                            dragRange = (start, current.end)
                        } else {
                            let end = min(max(current.start + TimelineRangeCore.minRangeSeconds,
                                              current.end + delta),
                                          max(current.start + TimelineRangeCore.minRangeSeconds, duration))
                            dragRange = (current.start, end)
                        }
                    }
                    .onEnded { _ in
                        if let pending = dragRange {
                            _ = store.setRange(start: pending.start, end: pending.end)
                        }
                        dragRange = nil
                    }
            )
    }
}

// MARK: - 时间线

private struct EditorTimeline: View {
    @ObservedObject var store: VideoEditorStore
    let accent: Color
    var onRenameMarker: ((TimelineCore.Marker) -> Void)? = nil
    /// 轨道增益 popover 的目标轨（v0.9.29 ⑤-1）。
    @State private var gainPopoverTrack: UUID?
    @State private var renderWindow: ClosedRange<Double> = 0...2048
    @State private var interactingClips: Set<UUID> = []

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(spacing: MultiTrackEditorView.laneGap) {
                Color.clear.frame(height: MultiTrackEditorView.rulerHeight - MultiTrackEditorView.laneGap)
                ForEach(store.project.tracks) { track in trackHeader(for: track) }
            }.frame(width: 160)
                .background(Color(nsColor: .controlBackgroundColor))
            Divider()
            ScrollView([.horizontal]) {
            ZStack(alignment: .topLeading) {
                ruler
                VStack(alignment: .leading, spacing: MultiTrackEditorView.laneGap) {
                    ForEach(store.project.tracks) { track in
                        lane(for: track)
                    }
                }
                .padding(.top, MultiTrackEditorView.rulerHeight)
                TimelineRangeOverlay(store: store, accent: accent,
                                     totalWidth: totalWidth, totalHeight: totalHeight)
                // 标记/章节（v0.8.89）：标尺上三角 + 名字，点击跳转、右键改名/删除
                ForEach(store.project.markers) { marker in
                    Button {
                        store.setPlayhead(marker.time)
                    } label: {
                        VStack(spacing: 0) {
                            Image(systemName: "bookmark.fill")
                                .font(.system(size: 8))
                                .foregroundStyle(.orange)
                            if !marker.name.isEmpty {
                                Text(marker.name)
                                    .font(.system(size: 8))
                                    .lineLimit(1)
                                    .foregroundStyle(.orange)
                                    .fixedSize()
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .offset(x: marker.time * store.pixelsPerSecond + 2, y: 1)
                    .contextMenu {
                        Button(String(localized: "Rename…")) { onRenameMarker?(marker) }
                        Button(String(localized: "Delete"), role: .destructive) {
                            store.removeMarker(marker.id)
                        }
                    }
                }
                playhead
            }
            .frame(width: totalWidth, height: totalHeight, alignment: .topLeading)
            .background(Color(nsColor: .controlBackgroundColor))
        }
            .onScrollGeometryChange(for: ClosedRange<Double>.self) { geometry in
                TimelineViewportCore.window(offset: geometry.visibleRect.minX, width: geometry.visibleRect.width)
            } action: { _, window in
                renderWindow = window
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 8)
            .strokeBorder(Color(nsColor: .separatorColor).opacity(0.4), lineWidth: 0.5))
        .focusable()
        .onKeyPress(keys: [.delete]) { _ in
            if store.multiSelection.isEmpty && store.selectedClipID != nil {
                store.deleteSelected()
            } else {
                store.deleteSelectedClips()
            }
            return .handled
        }
        .onKeyPress("s") {
            store.splitAtPlayhead()
            return .handled
        }
        .onKeyPress("a") {
            if NSEvent.modifierFlags.contains(.command) {
                store.multiSelection = Set(store.project.tracks.flatMap { $0.clips.map { $0.id } })
                return .handled
            }
            return .ignored
        }
        .onKeyPress("z") {
            if NSEvent.modifierFlags.contains(.command) {
                store.undo()
                return .handled
            }
            return .ignored
        }
        .onKeyPress(keys: [.leftArrow]) { _ in
            store.setPlayhead(store.playhead - (store.pixelsPerSecond > 90 ? 1 : 5))
            return .handled
        }
        .onKeyPress(keys: [.rightArrow]) { _ in
            store.setPlayhead(store.playhead + (store.pixelsPerSecond > 90 ? 1 : 5))
            return .handled
        }
        .onKeyPress(keys: [.home]) { _ in
            store.setPlayhead(0)
            return .handled
        }
        .onKeyPress(keys: [.end]) { _ in
            store.setPlayhead(store.projectDuration)
            return .handled
        }
        .onKeyPress("=") {
            store.pixelsPerSecond = min(200, store.pixelsPerSecond * 1.25)
            return .handled
        }
        .onKeyPress("-") {
            store.pixelsPerSecond = max(12, store.pixelsPerSecond / 1.25)
            return .handled
        }
        .onKeyPress(" ") {
            store.togglePlay()
            return .handled
        }
        .onKeyPress("j") {
            // J/K/L 专业走带：J 连按倒退越快，L 连按前进越快，K 停。
            store.jogBackward()
            return .handled
        }
        .onKeyPress("k") {
            // ⌃K：播放头处打/删关键帧（检查器当前属性；修饰键读 NSEvent 类属性）。
            // J/K/L 专业走带：J 连按倒退越快，L 连按前进越快，K 停。
            if NSEvent.modifierFlags.contains(.control) {
                if let id = store.selectedClipID {
                    store.toggleKeyframeAtPlayhead(on: id, property: store.keyframeProperty)
                }
                return .handled
            }
            store.stopJog()
            return .handled
        }
        .onKeyPress("l") {
            store.jogForward()
            return .handled
        }
        .onKeyPress("m") {
            // M：播放头加章节标记（⌘M 留给系统最小化，不接）
            if !NSEvent.modifierFlags.contains(.command) {
                store.addMarkerAtPlayhead()
                return .handled
            }
            return .ignored
        }
        .onKeyPress("i") {
            // I：播放头设范围 In（v0.9.46 V-18）
            if !NSEvent.modifierFlags.contains(.command)
                && !NSEvent.modifierFlags.contains(.control) {
                _ = store.markInAtPlayhead()
                return .handled
            }
            return .ignored
        }
        .onKeyPress("o") {
            // O：播放头设范围 Out（v0.9.46 V-18）
            if !NSEvent.modifierFlags.contains(.command)
                && !NSEvent.modifierFlags.contains(.control) {
                _ = store.markOutAtPlayhead()
                return .handled
            }
            return .ignored
        }
        .onKeyPress("f") {
            // F：播放头定格 1 秒（v0.8.90；⌘F 留给系统查找，不接）
            if !NSEvent.modifierFlags.contains(.command) {
                Task { @MainActor in _ = await store.freezeFrame(duration: 1) }
                return .handled
            }
            return .ignored
        }
    }

    private var contentWidth: CGFloat {
        max(600, CGFloat(store.projectDuration + 8) * store.pixelsPerSecond)
    }

    private var totalWidth: CGFloat { contentWidth }
    private var totalHeight: CGFloat {
        let lanes = store.project.tracks.reduce(CGFloat(0)) { $0 + (MultiTrackEditorView.laneHeights[$1.kind] ?? 40) }
        return MultiTrackEditorView.rulerHeight + CGFloat(store.project.tracks.count) * MultiTrackEditorView.laneGap + lanes
    }

    // MARK: 标尺

    private var ruler: some View {
        Canvas { context, size in
            let pps = store.pixelsPerSecond
            let majorInterval: Double = pps > 90 ? 1 : (pps > 36 ? 5 : 10)
            var second = max(0, floor(renderWindow.lowerBound / pps))
            while second * pps <= min(size.width, renderWindow.upperBound) {
                let x = second * pps
                let isMajor = second.truncatingRemainder(dividingBy: majorInterval) == 0
                context.stroke(
                    Path { p in
                        p.move(to: CGPoint(x: x, y: isMajor ? 6 : 14))
                        p.addLine(to: CGPoint(x: x, y: MultiTrackEditorView.rulerHeight))
                    },
                    with: .color(.secondary.opacity(isMajor ? 0.5 : 0.25)), lineWidth: 0.5)
                if isMajor, second.truncatingRemainder(dividingBy: majorInterval * 2) == 0 {
                    context.draw(Text(MediaEditCore.formatClock(second))
                        .font(.system(size: 8.5, design: .monospaced))
                        .foregroundStyle(.secondary),
                        at: CGPoint(x: x + 3, y: 8))
                }
                second += 1
            }
        }
        .frame(width: contentWidth, height: MultiTrackEditorView.rulerHeight)
        .contentShape(Rectangle())
        .gesture(scrubGesture(height: MultiTrackEditorView.rulerHeight))
    }

    // MARK: 轨道

    private func trackHeader(for track: TimelineCore.Track) -> some View {
        let laneHeight = MultiTrackEditorView.laneHeights[track.kind] ?? 40
        let audioControlled = track.kind == .audio || track.kind == .video
        return VStack(alignment: .leading, spacing: 3) {
                Text(track.name)
                    .lineLimit(1).truncationMode(.middle)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(track.solo == true
                        ? AnyShapeStyle(accent)
                        : (track.muted ? AnyShapeStyle(.orange) : AnyShapeStyle(.tertiary)))
                HStack(spacing: 6) {
                    if audioControlled {
                        Button {
                            store.toggleTrackMute(track.id)
                        } label: {
                            Image(systemName: track.muted ? "speaker.slash" : "speaker.wave.1")
                                .font(.system(size: 10))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(track.muted ? .orange : .secondary)
                        .help(String(localized: "Mute Track"))
                        .accessibilityIdentifier("video.track.mute.\(track.id.uuidString)")
                        Button {
                            store.toggleTrackSolo(track.id)
                        } label: {
                            Text("S")
                                .font(.system(size: 10, weight: .bold))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(track.solo == true ? accent : Color.secondary)
                        .help(String(localized: "Solo Track"))
                        .accessibilityIdentifier("video.track.solo.\(track.id.uuidString)")
                        Button {
                            gainPopoverTrack = track.id
                        } label: {
                            Text(formatTrackGainDB(track.gainDB ?? 0))
                                .font(.system(size: 10, weight: .medium, design: .monospaced))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle((track.gainDB ?? 0) != 0 ? accent : Color.secondary)
                        .help(String(localized: "Track Gain"))
                        .accessibilityIdentifier("video.track.gain.\(track.id.uuidString)")
                        .popover(isPresented: Binding(
                            get: { gainPopoverTrack == track.id },
                            set: { if !$0 { gainPopoverTrack = nil } })) {
                            TrackGainPopover(trackID: track.id,
                                             initialGainDB: track.gainDB ?? 0) { newGain in
                                store.setTrackGain(track.id, gainDB: newGain)
                            }
                        }
                    }
                    if track.kind != .video {
                        Button {
                            store.moveTrack(track.id, up: true)
                        } label: {
                            Image(systemName: "arrow.up")
                                .font(.system(size: 9))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .help(String(localized: "Move Track Up"))
                        Button {
                            store.moveTrack(track.id, up: false)
                        } label: {
                            Image(systemName: "arrow.down")
                                .font(.system(size: 9))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .help(String(localized: "Move Track Down"))
                        Button {
                            store.commit(TimelineCore.removeTrack(store.project, trackID: track.id))
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 9))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .help(String(localized: "Delete"))
                    }
                }
            }
            .padding(.horizontal, 6)
            .padding(.top, 3)
            .frame(width: 160, height: laneHeight, alignment: .topLeading)
            .accessibilityIdentifier("video.timeline.trackHeader.\(track.id.uuidString)")
    }

    private func lane(for track: TimelineCore.Track) -> some View {
        let laneHeight = MultiTrackEditorView.laneHeights[track.kind] ?? 40
        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 5)
                .fill(track.kind == .video ? Color.secondary.opacity(0.07) : Color.secondary.opacity(0.045))
            ForEach(track.clips.filter { clip in
                store.selectedClipID == clip.id || interactingClips.contains(clip.id) ||
                TimelineViewportCore.intersects(start: clip.start, duration: clip.duration,
                    pixelsPerSecond: store.pixelsPerSecond, window: renderWindow)
            }) { clip in
                TimelineClipView(
                    store: store, track: track, clip: clip,
                    accent: accent, laneHeight: laneHeight - 6,
                    onInteraction: { id, active in
                        if active { interactingClips.insert(id) }
                        else { interactingClips.remove(id) }
                    })
                    .padding(.top, 3)
                    .padding(.leading, 3)
            }
        }
        .frame(width: contentWidth, height: laneHeight, alignment: .topLeading)
        .contentShape(Rectangle())
        .gesture(scrubGesture(height: laneHeight))
    }

    private func scrubGesture(height: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let time = value.location.x / store.pixelsPerSecond
                store.setPlayhead(time, seekPlayer: true)
            }
    }

    // MARK: 播放头

    private var playhead: some View {
        VideoPlaybackRegion(clock: store.playbackClock) {
            Rectangle().fill(accent).frame(width: 1.5, height: totalHeight)
                .offset(x: store.playhead * store.pixelsPerSecond).allowsHitTesting(false)
        }
    }
}

// MARK: - 片段视图（拖移 + 两缘裁边）

private func formatTrackGainDB(_ db: Double) -> String {
    let value = TimelineCore.clampTrackGainDB(db)
    return abs(value) < 0.05 ? "0 dB" : String(format: "%.0f dB", value)
}

/// 轨道增益弹层（v0.9.29 ⑤-1）：滑杆/数值框本地编辑，关闭时一次提交（一步 undo）。
private struct TrackGainPopover: View {
    let trackID: UUID
    let initialGainDB: Double
    let onCommit: (Double?) -> Void
    @State private var value: Double

    init(trackID: UUID, initialGainDB: Double, onCommit: @escaping (Double?) -> Void) {
        self.trackID = trackID
        let initial = TimelineCore.clampTrackGainDB(initialGainDB)
        self.initialGainDB = initial
        self.onCommit = onCommit
        _value = State(initialValue: initial)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(String(localized: "Track Gain"))
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Text(formatTrackGainDB(value))
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                TextField("0 dB", value: $value, format: .number)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11, design: .monospaced))
                    .frame(width: 66)
                    .onSubmit { value = TimelineCore.clampTrackGainDB(value) }
                Slider(value: Binding(
                    get: { TimelineCore.clampTrackGainDB(value) },
                    set: { value = TimelineCore.clampTrackGainDB($0) }),
                    in: TimelineCore.minTrackGainDB...TimelineCore.maxTrackGainDB,
                    step: 1)
                .accessibilityIdentifier("video.track.gainSlider.\(trackID.uuidString)")
            }
            HStack {
                Spacer()
                Button(String(localized: "Reset")) { value = 0 }
            }
            .controlSize(.small)
        }
        .padding(12)
        .frame(width: 230)
        .onDisappear {
            let clamped = TimelineCore.clampTrackGainDB(value)
            guard abs(clamped - initialGainDB) > 0.0001 else { return }
            onCommit(abs(clamped) < 0.0001 ? nil : clamped)
        }
    }
}

private struct ClipReplaceTarget: Identifiable {
    let id = UUID()
    let clipID: UUID
    let trackKind: TimelineCore.TrackKind
    let path: String
}

private struct TimelineClipView: View {
    @ObservedObject var store: VideoEditorStore
    let track: TimelineCore.Track
    let clip: TimelineCore.Clip
    let accent: Color
    let laneHeight: CGFloat
    let onInteraction: (UUID, Bool) -> Void
    @GestureState private var interacting = false

    @State private var dragOffset: Double = 0
    @State private var trimDelta: Double = 0
    @State private var replaceTarget: ClipReplaceTarget?
    /// 正在拖的裁边（-1 左缘 / 1 右缘 / 0 无）——决定预览从哪端伸缩。
    @State private var trimmingSide: CGFloat = 0
    /// 音频波形（整源 400 桶 + 源时长；后台采样，绘图时按片段源区间切片）。
    @State private var fullWaveform: [WaveformCore.Column]?
    @State private var sourceDuration: Double = 0
    @State private var thumbnails: [CGImage] = []
    /// 转场手柄拖动中的增量（秒）。
    @State private var transitionDrag: Double = 0

    private var transitionOverlap: Double {
        TimelineCore.crossDissolve(after: clip.id, in: store.project)
    }

    private var nextClip: TimelineCore.Clip? {
        let sorted = track.clips.sorted { $0.start < $1.start }
        guard let index = sorted.firstIndex(where: { $0.id == clip.id }),
              sorted.indices.contains(index + 1) else { return nil }
        return sorted[index + 1]
    }

    private var isSelected: Bool {
        store.selectedClipID == clip.id || store.multiSelection.contains(clip.id)
    }

    private var fillColor: Color {
        switch track.kind {
        case .video: return accent.opacity(isSelected ? 0.5 : 0.32)
        case .audio: return .green.opacity(isSelected ? 0.45 : 0.28)
        case .text: return .yellow.opacity(isSelected ? 0.5 : 0.3)
        }
    }

    var body: some View {
        let pps = store.pixelsPerSecond
        let previewStart = trimmingSide < 0 ? clip.start + trimDelta : clip.start
        let previewDuration = trimmingSide < 0
            ? clip.duration - trimDelta
            : clip.duration + trimDelta
        let x = (previewStart + dragOffset) * pps
        let width = max(18, previewDuration * pps)
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 4)
                .fill(fillColor)
                .overlay(RoundedRectangle(cornerRadius: 4)
                    .strokeBorder(isSelected ? accent : Color.clear, lineWidth: 1.5))
                .overlay(alignment: .topTrailing) {
                    if clip.linkID != nil {
                        Image(systemName: "link")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(.white.opacity(0.85))
                            .padding(3)
                    }
                }
            // 视频缩略图条（v0.8.48）：按片段源区间切帧铺满 lane。
            if track.kind == .video, !thumbnails.isEmpty, sourceDuration > 0 {
                VideoThumbnailStrip(images: thumbnails,
                                    sourceStart: clip.sourceStart,
                                    sourceEnd: clip.sourceEnd,
                                    sourceDuration: sourceDuration,
                                    tileWidth: max(28, laneHeight * 1.6))
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                    .opacity(isSelected ? 0.9 : 0.82)
                    .allowsHitTesting(false)
            }
            HStack(spacing: 4) {
                Image(systemName: track.kind == .video ? "film"
                        : track.kind == .audio ? "waveform" : "textformat")
                    .font(.system(size: 8.5))
                Text(track.kind == .text ? (clip.text ?? "") : clip.label)
                    .font(.system(size: 9))
                    .lineLimit(1)
                    .truncationMode(.middle)
                if clip.speed != 1 {
                    Text(String(format: "%.2g×", clip.speed))
                        .font(.system(size: 8, weight: .semibold, design: .monospaced))
                        .padding(.horizontal, 3)
                        .background(Capsule().fill(Color.white.opacity(0.35)))
                }
                if clip.volume == 0 {
                    Image(systemName: "speaker.slash")
                        .font(.system(size: 8))
                }
                if clip.clampedFadeIn > 0 || clip.clampedFadeOut > 0 {
                    Image(systemName: "chart.line.downtrend.xyaxis")
                        .font(.system(size: 8))
                }
                if clip.keyframes?.isEmpty == false {
                    Image(systemName: "diamond.fill")
                        .font(.system(size: 7))
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(.primary.opacity(0.8))
            .padding(.horizontal, 16)
            .allowsHitTesting(false)
            // 左右裁边把手
            HStack {
                trimHandle(direction: -1)
                Spacer()
                trimHandle(direction: 1)
            }
            .allowsHitTesting(true)
            // 转场重叠区 + 拖动手柄（v0.9.14 ⑤-1）：拖动等价
            // setTransitionDuration（同样钳制 0.1…2s、两侧各半）。
            if track.kind == .video, isSelected, transitionOverlap > 0,
               let incoming = nextClip {
                transitionOverlay(width: width, incoming: incoming)
            }
            // 音频波形（v0.8.30）：镜像振幅条，切源区间
            if track.kind == .audio, clip.sourceURL != nil,
               let fullWaveform, sourceDuration > 0 {
                WaveformOverlay(
                    columns: WaveformCore.slice(
                        fullWaveform: fullWaveform, sourceDuration: sourceDuration,
                        sourceStart: clip.sourceStart,
                        sourceEnd: clip.sourceEnd, targetColumns: 160))
                    .frame(height: laneHeight - 14)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                    .padding(.horizontal, 14)
                    .allowsHitTesting(false)
            }
            // 包络折线（底部 1/3）：点间连线直读形状
            if !clip.volumeEnvelope.isEmpty {
                EnvelopeOverlay(points: clip.volumeEnvelope)
                    .frame(height: laneHeight / 3)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .allowsHitTesting(false)
            }
            // 关键帧轨（v0.8.89）：选中片段底部一行菱形标记（属性分色，检查器
            // 当前属性放大实心）——点击跳播放头、拖动改时间、右键删除。
            if isSelected, let frames = clip.keyframes, !frames.isEmpty {
                KeyframeLane(store: store, clip: clip, frames: frames, accent: accent)
                    .frame(height: 20)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.horizontal, 10)
            }
        }
        .frame(width: width, height: laneHeight)
        .offset(x: x)
        .contentShape(Rectangle().inset(by: 1))
        .task(id: clip.id) {
            guard let url = clip.sourceURL else { return }
            let duration = await MediaEditProbe.duration(url) ?? 0
            sourceDuration = duration
            if track.kind == .audio {
                fullWaveform = await WaveformCache.shared.waveform(for: url)
            } else if track.kind == .video {
                thumbnails = await VideoThumbnailCache.shared.thumbnails(for: url)
            }
        }
        .onChange(of: interacting) { _, active in onInteraction(clip.id, active) }
        .onDisappear { onInteraction(clip.id, false) }
        .onTapGesture { tapSelect(with: NSEvent.modifierFlags) }
        .contextMenu {
            Button(String(localized: "Split")) { store.splitAtPlayhead() }
            Button(String(localized: "Duplicate")) { store.duplicateClip(clip.id) }
            if store.effectiveSelection.count >= 2 {
                Button(String(localized: "Link Clips")) { store.linkSelection() }
                    .help(String(localized: "Move, trim, split and delete the linked clips together"))
            }
            if clip.linkID != nil {
                Button(String(localized: "Unlink")) { store.unlinkClip(clip.id) }
            }
            if clip.sourceURL != nil {
                Button(String(localized: "Replace Media…")) {
                    chooseReplacementMedia()
                }
                .accessibilityIdentifier("video.clip.replace")
            }
            if track.kind == .video, clip.sourceURL != nil {
                Button(String(localized: "Detach Audio")) { store.detachAudio(of: clip.id) }
            }
            if track.kind == .video {
                Button(String(localized: "Smart Cut (subtitles)")) { smartCut(clip) }
                    .help(String(localized: "Delete silence gaps around the subtitle cues and ripple every track (one undo step)"))
                if clip.sourceURL != nil {
                    Button(String(localized: "Auto-Reframe to 9:16")) { autoReframe(clip) }
                        .help(String(localized: "Track the subject with Vision and write position/scale keyframes for a vertical canvas (one undo step)"))
                }
            }
            Button(track.kind == .video
                   ? String(localized: "Cross Dissolve")
                   : String(localized: "Toggle Mute")) {
                if track.kind == .video {
                    store.toggleCrossDissolve(after: clip.id)
                } else {
                    store.setAudioEffects(of: clip.id, volume: clip.volume == 0 ? 1 : 0)
                }
            }
            Divider()
            Button(String(localized: "Ripple Delete")) { store.rippleDelete(clip.id) }
            Button(String(localized: "Slip Left 0.2s")) {
                store.slip(clip.id, delta: -0.2)
            }
            Button(String(localized: "Slip Right 0.2s")) {
                store.slip(clip.id, delta: 0.2)
            }
            Button(String(localized: "Roll Left 0.2s")) { store.rollEditPoint(leftID: clip.id, delta: -0.2) }
            Button(String(localized: "Roll Right 0.2s")) { store.rollEditPoint(leftID: clip.id, delta: 0.2) }
            Divider()
            Button(String(localized: "Delete"), role: .destructive) {
                store.deleteClips([clip.id])
            }
        }
        .gesture(moveGesture)
        .sheet(item: $replaceTarget) { target in
            VideoClipReplaceSheet(store: store, clipID: target.clipID,
                                  trackKind: target.trackKind, path: target.path)
        }
    }

    private func chooseReplacementMedia() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = VideoClipReplaceCopy.allowedContentTypes(for: track.kind)
        panel.message = String(localized: "Choose Media…")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        replaceTarget = ClipReplaceTarget(clipID: clip.id, trackKind: track.kind,
                                          path: url.path)
    }

    /// 转场重叠区可视化 + 左手柄（拖动改时长）。
    private func transitionOverlay(width: CGFloat,
                                   incoming: TimelineCore.Clip) -> some View {
        let pps = max(1, store.pixelsPerSecond)
        let current = transitionOverlap
        let preview = max(TimelineCore.minTransitionDuration, current + transitionDrag)
        let overlapPx = min(width, preview * pps)
        let type = incoming.incomingTransition ?? .dissolve
        return ZStack(alignment: .leading) {
            Rectangle()
                .fill(accent.opacity(0.18))
                .overlay(Rectangle().strokeBorder(accent.opacity(0.5), lineWidth: 0.8))
                .frame(width: overlapPx)
                .offset(x: max(0, width - overlapPx))
            transitionHandle(x: max(0, width - overlapPx),
                             sign: -1, pps: pps, current: current)
            transitionHandle(x: width - 2,
                             sign: 1, pps: pps, current: current)
        }
        .frame(width: width, height: laneHeight)
        .help("\(MultiTrackEditorView.transitionTitle(type)) · \(String(format: "%.1fs", current)) — drag to change")
    }

    private func transitionHandle(x: CGFloat, sign: CGFloat,
                                  pps: CGFloat, current: Double) -> some View {
        Circle()
            .fill(accent)
            .frame(width: 9, height: 9)
            .overlay(Circle().strokeBorder(.white.opacity(0.9), lineWidth: 1))
            .offset(x: x - 4.5)
            .contentShape(Circle().inset(by: -4))
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($interacting) { _, active, _ in active = true }
                    .onChanged { value in
                        transitionDrag = sign * value.translation.width / pps
                    }
                    .onEnded { _ in
                        store.setTransitionDuration(
                            after: clip.id, duration: current + transitionDrag)
                        transitionDrag = 0
                    })
    }

    /// 智能剪辑（v0.9.3 件 5-1）：字幕轨当说话区间 → 确认 → 删静音 + 全轨 ripple。
    private func smartCut(_ clip: TimelineCore.Clip) {
        let textTrack = store.project.tracks.first(where: { $0.kind == .text })
        let speech: [ClosedRange<Double>] = (textTrack?.clips ?? []).compactMap { cue in
            let start = max(cue.start, clip.start)
            let end = min(cue.end, clip.end)
            return end - start > 0.01 ? start...end : nil
        }
        guard !speech.isEmpty else {
            let alert = NSAlert()
            alert.messageText = String(localized: "Smart Cut needs subtitle cues")
            alert.informativeText = String(localized: "Transcribe the clip first (the subtitle cues on the text track define what to keep), or call the smartcut command with ranges.")
            alert.runModal()
            return
        }
        let plan = SmartCutCore.plan(speech: speech, clip: clip.start...clip.end)
        guard plan.hasSpeech, !plan.deletions.isEmpty else {
            let alert = NSAlert()
            alert.messageText = String(localized: "Nothing to cut")
            alert.informativeText = String(localized: "No silence gap reaches the threshold. Adjust minSilence/minKeep through the smartcut command if you need a more aggressive cut.")
            alert.runModal()
            return
        }
        let alert = NSAlert()
        alert.messageText = String(localized: "Smart Cut")
        alert.informativeText = String(format: String(localized: "Remove %lld silence gap(s) and save %.1f s? Subtitle and audio clips on other tracks shift with the cut."),
                                       plan.deletions.count, plan.savedDuration)
        alert.addButton(withTitle: String(localized: "Cut"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        guard let result = store.smartCut(clipID: clip.id, deletions: plan.deletions) else {
            let failure = NSAlert()
            failure.messageText = String(localized: "Smart Cut failed")
            failure.informativeText = String(localized: "The clip was too short or the timeline changed. Nothing was modified.")
            failure.runModal()
            return
        }
        _ = result
    }

    /// 自动重构（v0.9.3 件 5-2）：已有位置/缩放关键帧时先确认覆盖，再走同一条命令。
    private func autoReframe(_ clip: TimelineCore.Clip) {
        let tracked: Set<TimelineCore.Keyframe.Property> = [.positionX, .positionY, .scale]
        let existing = (clip.keyframes ?? []).filter { tracked.contains($0.property) }
        if !existing.isEmpty {
            let alert = NSAlert()
            alert.messageText = String(localized: "Replace existing position/scale keyframes?")
            alert.informativeText = String(localized: "Auto-Reframe writes its own position and scale keyframes. The clip already has some; continuing replaces them (one undo step restores both the keyframes and the canvas).")
            alert.addButton(withTitle: String(localized: "Replace"))
            alert.addButton(withTitle: String(localized: "Cancel"))
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        Task { @MainActor in
            let result = await VideoProCommands.apply([
                "action": "autoreframe", "clip": clip.id.uuidString,
                "canvas": "9:16", "confirmOverwrite": true,
            ], store: store)
            if let error = result["error"] as? String {
                let alert = NSAlert()
                alert.messageText = String(localized: "Auto-Reframe failed")
                alert.informativeText = error
                alert.runModal()
            }
        }
    }

    private func trimHandle(direction: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 2)
            .fill(Color.white.opacity(0.75))
            .frame(width: 6, height: laneHeight - 10)
            .padding(.horizontal, 2)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 1)
                    .updating($interacting) { _, active, _ in active = true }
                    .onChanged { value in
                        trimmingSide = direction
                        trimDelta = value.translation.width / store.pixelsPerSecond * direction
                    }
                    .onEnded { _ in
                        let delta = trimDelta
                        trimDelta = 0
                        trimmingSide = 0
                        commitTrim(direction: direction, delta: delta)
                    })
    }

    private var moveGesture: some Gesture {
        DragGesture(minimumDistance: 2)
            .updating($interacting) { _, active, _ in active = true }
            .onChanged { value in
                dragOffset = value.translation.width / store.pixelsPerSecond
            }
            .onEnded { value in
                let delta = dragOffset
                dragOffset = 0
                if delta != 0 {
                    let rawStart = max(0, clip.start + delta)
                    // 贴齐（⌘ 按住临时禁用；DragGesture.Value 无修饰键，
                    // 读 NSEvent 的当前修饰键——松手瞬间仍按着即生效）；不合法弹回原位。
                    let snappedStart = store.snappedTime(
                        rawStart, movingClipID: clip.id,
                        commandDown: NSEvent.modifierFlags.contains(.command))
                    store.commit(TimelineCore.moveClip(store.project, clipID: clip.id,
                                                       toTrack: track.id, start: snappedStart))
                }
                tapSelect(with: NSEvent.modifierFlags)
            }
    }

    /// 点击选择语义：plain=单选；⌘=翻转；⇧=区间扩展。
    private func tapSelect(with flags: NSEvent.ModifierFlags) {
        if flags.contains(.shift) {
            store.select(clipID: clip.id, range: true)
        } else if flags.contains(.command) {
            store.select(clipID: clip.id, additive: true)
        } else {
            store.select(clipID: clip.id)
        }
    }

    private func commitTrim(direction: CGFloat, delta: Double) {
        if direction < 0 {
            store.commit(TimelineCore.trimClip(store.project, clipID: clip.id,
                                               newStart: clip.start + delta))
        } else {
            store.commit(TimelineCore.trimClip(store.project, clipID: clip.id,
                                               newDuration: clip.duration + delta))
        }
    }
}

// MARK: - 源监视器（v0.8.28 批次二）

/// 素材预览 + 入出点修剪：插入的片段带 sourceStart（源内入点），
/// 时间线时长 = 出 - 入。与时间线插入口径一致（播放头，被占顺延）。
private struct SourceMonitorSheet: View {
    @Environment(\.appAccent) private var appAccent: Color
    let source: VideoEditorStore.SourceMedia
    @ObservedObject var store: VideoEditorStore
    let onClose: () -> Void

    @State private var player: AVPlayer?
    @State private var inText = "0:00"
    @State private var outText = ""

    var body: some View {
        DesireSheetScaffold(
            icon: "film",
            title: source.name,
            subtitle: MediaEditCore.formatClock(source.duration),
            width: 760,
            height: 430,
            showsFooter: false,
            scrollsContent: false,
            actions: {
                Button(String(localized: "Close")) { onClose() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    MediaPlayerPreview(url: source.url, player: $player)
                        .frame(height: 220)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    SourceWaveformStrip(url: source.url, accent: appAccent)
                        .frame(height: 34)
                    HStack(spacing: 14) {
                        MediaTimeField(label: String(localized: "In Point"), text: $inText)
                        MediaTimeField(label: String(localized: "Out Point"), text: $outText)
                        Button(String(localized: "Mark In")) {
                            inText = MediaEditCore.formatTime(player?.currentTime().seconds ?? 0)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        Button(String(localized: "Mark Out")) {
                            outText = MediaEditCore.formatTime(player?.currentTime().seconds ?? 0)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        Spacer()
                        Button(String(localized: "Insert at Playhead")) { insert() }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .disabled(trimmedDuration <= 0)
                    }
                }
            },
            footer: { EmptyView() }
        )
        .onAppear {
            outText = MediaEditCore.formatTime(source.duration)
        }
    }

    private var trimmedDuration: Double {
        guard let plan = MediaEditCore.trimPlan(startRaw: inText, endRaw: outText,
                                                duration: source.duration) else { return 0 }
        return plan.duration
    }

    private func insert() {
        guard let plan = MediaEditCore.trimPlan(startRaw: inText, endRaw: outText,
                                                duration: source.duration) else { return }
        store.insertTrimmed(source: source, sourceStart: plan.start, duration: plan.duration)
        onClose()
    }
}


// MARK: - 关键帧（v0.8.89）

/// 关键帧属性/缓动的界面元数据：名称、滑杆量程、值格式、时间线分色。
enum KeyframePropertyUI {
    static func title(_ property: TimelineCore.Keyframe.Property) -> String {
        switch property {
        case .positionX: return String(localized: "Position X")
        case .positionY: return String(localized: "Position Y")
        case .scale: return String(localized: "Scale")
        case .rotation: return String(localized: "Rotation")
        case .opacity: return String(localized: "Opacity")
        }
    }

    static func title(_ easing: TimelineCore.Keyframe.Easing) -> String {
        switch easing {
        case .linear: return String(localized: "Linear")
        case .easeIn: return String(localized: "Ease In")
        case .easeOut: return String(localized: "Ease Out")
        case .easeInOut: return String(localized: "Ease In-Out")
        case .hold: return String(localized: "Hold")
        case .back: return String(localized: "Back")
        case .bounce: return String(localized: "Bounce")
        case .elastic: return String(localized: "Elastic")
        }
    }

    /// 滑杆量程（位置按渲染像素；命令可写到 ±10000）。
    static func range(_ property: TimelineCore.Keyframe.Property) -> ClosedRange<Double> {
        switch property {
        case .positionX, .positionY: return -960...960
        case .scale: return 0.1...4
        case .rotation: return -180...180
        case .opacity: return 0...1
        }
    }

    static func text(_ value: Double, _ property: TimelineCore.Keyframe.Property) -> String {
        switch property {
        case .positionX, .positionY: return String(format: "%.0f px", value)
        case .scale: return String(format: "%.2g×", value)
        case .rotation: return String(format: "%.0f°", value)
        case .opacity: return String(format: "%.0f%%", value * 100)
        }
    }

    static func color(_ property: TimelineCore.Keyframe.Property) -> Color {
        switch property {
        case .positionX: return .blue
        case .positionY: return .purple
        case .scale: return .green
        case .rotation: return .orange
        case .opacity: return .pink
        }
    }
}

/// 菱形标记（时间线关键帧轨/检查器共用）。
private struct DiamondShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.midY))
        path.closeSubpath()
        return path
    }
}

/// 关键帧检查器：属性菜单 + 前后帧跳转 + 值滑杆（拖动即在播放头处落/改帧）
/// + 菱形"播放头处打帧/删帧"+ 缓动 + 清除；第二行是该属性的帧位胶囊
/// （点击跳转、✕ 删除）。
private struct KeyframeInspector: View {
    @ObservedObject var store: VideoEditorStore
    @ObservedObject private var clock: VideoPlaybackClock

    init(store: VideoEditorStore, clip: TimelineCore.Clip, accent: Color) {
        self.store = store; self.clip = clip; self.accent = accent
        _clock = ObservedObject(wrappedValue: store.playbackClock)
    }
    let clip: TimelineCore.Clip
    let accent: Color
    /// 拖值期间的本地值（松手才落帧，避免每 tick 重建合成）。
    @State private var dragValue: Double?
    @State private var showCurveSheet = false

    private var property: TimelineCore.Keyframe.Property { store.keyframeProperty }
    private var playheadInside: Bool { store.playhead >= clip.start && store.playhead <= clip.end }
    private var frames: [TimelineCore.Keyframe] {
        (clip.keyframes ?? []).filter { $0.property == property }.sorted { $0.time < $1.time }
    }

    var body: some View {
        let atPlayhead = store.keyframeAtPlayhead(on: clip.id, property: property)
        let shown = dragValue ?? clip.keyedValue(property, at: store.playhead - clip.start)
        let range = KeyframePropertyUI.range(property)
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Image(systemName: "diamond.fill")
                    .font(.system(size: 8))
                    .foregroundStyle(.secondary)
                Menu {
                    ForEach(TimelineCore.Keyframe.Property.allCases, id: \.rawValue) { candidate in
                        Button(KeyframePropertyUI.title(candidate)) {
                            store.keyframeProperty = candidate
                            dragValue = nil
                        }
                    }
                } label: {
                    Text(KeyframePropertyUI.title(property))
                        .font(.system(size: 10, weight: .medium))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.secondary.opacity(0.14)))
                }
                .menuStyle(.button)
                .buttonStyle(.borderless)
                .fixedSize()
                Button {
                    showCurveSheet = true
                } label: {
                    Image(systemName: "point.topleft.down.to.point.bottomright.curvepath")
                        .font(.system(size: 10))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help(String(localized: "Keyframe Curve…"))
                // 上一个 / 下一个关键帧
                Button {
                    if let time = store.adjacentKeyframeTime(on: clip.id, property: property, forward: false) {
                        store.setPlayhead(time)
                    }
                } label: {
                    Image(systemName: "chevron.backward")
                        .font(.system(size: 9))
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .disabled(store.adjacentKeyframeTime(on: clip.id, property: property, forward: false) == nil)
                .help(String(localized: "Previous Keyframe"))
                Button {
                    if let time = store.adjacentKeyframeTime(on: clip.id, property: property, forward: true) {
                        store.setPlayhead(time)
                    }
                } label: {
                    Image(systemName: "chevron.forward")
                        .font(.system(size: 9))
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .disabled(store.adjacentKeyframeTime(on: clip.id, property: property, forward: true) == nil)
                .help(String(localized: "Next Keyframe"))
                Button {
                    store.toggleKeyframeAtPlayhead(on: clip.id, property: property)
                } label: {
                    Image(systemName: atPlayhead == nil ? "diamond" : "diamond.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(atPlayhead == nil ? AnyShapeStyle(.primary) : AnyShapeStyle(accent))
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .disabled(!playheadInside)
                .help(String(localized: "Add or Remove Keyframe at Playhead"))
                Slider(value: Binding(
                    get: { min(max(shown, range.lowerBound), range.upperBound) },
                    set: { dragValue = $0 }),
                       in: range,
                       onEditingChanged: { editing in
                           guard !editing else { return }
                           if let value = dragValue {
                               dragValue = nil
                               store.setKeyframe(on: clip.id, property: property, value: value)
                           }
                       })
                    .frame(width: 110)
                    .disabled(!playheadInside)
                Text(KeyframePropertyUI.text(shown, property))
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(width: 46, alignment: .trailing)
                if let atPlayhead {
                    Menu {
                        ForEach(TimelineCore.Keyframe.Easing.allCases, id: \.rawValue) { easing in
                            Button(KeyframePropertyUI.title(easing)) {
                                store.setKeyframeEasing(on: clip.id, keyframeID: atPlayhead.id,
                                                        easing: easing)
                            }
                        }
                    } label: {
                        Text(KeyframePropertyUI.title(atPlayhead.easing))
                            .font(.system(size: 10))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.secondary.opacity(0.14)))
                    }
                    .menuStyle(.button)
                    .buttonStyle(.borderless)
                    .fixedSize()
                    .help(String(localized: "Easing into the keyframe at the playhead"))
                }
                Spacer()
                if !frames.isEmpty {
                    Text("\(frames.count) \(String(localized: "Keyframes"))")
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                    Button(String(localized: "Clear")) {
                        store.removeKeyframes(on: clip.id, property: property)
                    }
                    .buttonStyle(.borderless)
                    .font(.system(size: 10))
                }
            }
            if !frames.isEmpty {
                // 帧位胶囊：横向可滚（固定高度——横向 ScrollView 在 VStack 里会贪高）
                ScrollView(.horizontal) {
                    HStack(spacing: 4) {
                        ForEach(frames) { frame in
                            HStack(spacing: 3) {
                                Image(systemName: "diamond.fill")
                                    .font(.system(size: 6))
                                    .foregroundStyle(KeyframePropertyUI.color(property))
                                Text(String(format: "%.2fs", frame.time))
                                    .font(.system(size: 9, design: .monospaced))
                                Button {
                                    store.removeKeyframe(on: clip.id, keyframeID: frame.id)
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 6.5))
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(frame.id == atPlayhead?.id
                                                       ? accent.opacity(0.3)
                                                       : Color.secondary.opacity(0.12)))
                            .contentShape(Capsule())
                            .onTapGesture { store.setPlayhead(clip.start + frame.time) }
                            .help(String(localized: "Jump to Keyframe"))
                        }
                    }
                }
                .frame(height: 20)
                .scrollIndicators(.hidden)
            }
        }
        .sheet(isPresented: $showCurveSheet) {
            KeyframeCurveSheet(store: store, clip: clip)
        }
    }
}

/// 时间线关键帧轨：选中片段底部菱形（属性分色，检查器当前属性放大实心）
/// ——点击跳播放头、拖动改时间（6px 内吸附播放头）、右键删除。同一时刻的
/// 多属性帧错行 + 横向错开，不再互相盖住。
private struct KeyframeLane: View {
    @ObservedObject var store: VideoEditorStore
    let clip: TimelineCore.Clip
    let frames: [TimelineCore.Keyframe]
    let accent: Color
    /// 拖动中的帧 id 与累计位移（秒）。
    @State private var draggingID: UUID?
    @State private var dragDelta: Double = 0

    /// 同一时刻（10px 内）的第 n 个帧 → (行 n%2, 列 n/2)。
    private func slots(_ ordered: [TimelineCore.Keyframe],
                       pps: CGFloat) -> [UUID: (row: Int, column: Int)] {
        var result: [UUID: (row: Int, column: Int)] = [:]
        var groupStart = 0
        for (index, frame) in ordered.enumerated() {
            if index > 0, (frame.time - ordered[index - 1].time) * pps >= 10 {
                groupStart = index
            }
            let n = index - groupStart
            result[frame.id] = (n % 2, n / 2)
        }
        return result
    }

    var body: some View {
        let pps = store.pixelsPerSecond
        let ordered = frames.sorted { $0.time < $1.time }
        let slots = slots(ordered, pps: pps)
        ZStack(alignment: .leading) {
            Rectangle()
                .fill(Color.black.opacity(0.18))
            ForEach(ordered) { frame in
                let isCurrent = frame.property == store.keyframeProperty
                let size: CGFloat = isCurrent ? 11 : 9
                let slot = slots[frame.id] ?? (0, 0)
                let x = frame.time * pps
                    + (draggingID == frame.id ? dragDelta * pps : 0)
                    + CGFloat(slot.column) * 9
                ZStack {
                    DiamondShape()
                        .fill(isCurrent
                              ? KeyframePropertyUI.color(frame.property)
                              : Color(nsColor: .controlBackgroundColor))
                    DiamondShape()
                        .stroke(KeyframePropertyUI.color(frame.property), lineWidth: 1.4)
                }
                .frame(width: size, height: size)
                .frame(width: 14, height: 14)
                .contentShape(Rectangle())
                .offset(x: x - 7, y: slot.row == 1 ? 5 : -5)
                .onTapGesture { store.setPlayhead(clip.start + frame.time) }
                .contextMenu {
                    Button(String(localized: "Delete"), role: .destructive) {
                        store.removeKeyframe(on: clip.id, keyframeID: frame.id)
                    }
                }
                .gesture(
                    DragGesture(minimumDistance: 1)
                        .onChanged { value in
                            draggingID = frame.id
                            dragDelta = value.translation.width / pps
                        }
                        .onEnded { _ in
                            let delta = dragDelta
                            draggingID = nil
                            dragDelta = 0
                            var target = max(0, min(clip.duration, frame.time + delta))
                            if abs((clip.start + target) - store.playhead) * pps < 6 {
                                target = store.playhead - clip.start
                            }
                            store.moveKeyframe(on: clip.id, keyframeID: frame.id, to: target)
                        })
                .help(KeyframePropertyUI.title(frame.property) + " "
                      + String(format: "%.2fs", frame.time))
            }
        }
    }
}


/// 标题设计器（v0.8.89）：预设/字体/字重/字号/颜色/描边/阴影/背景/对齐/文本框宽/
/// 位置拖拽盘/安全区。位置盘拖动实时预览（不发撤销栈），松手落一步撤销。
private struct TitleInspector: View {
    @ObservedObject var store: VideoEditorStore
    let clip: TimelineCore.Clip
    let trackID: UUID
    @State private var baseline: TimelineCore.Project?
    @State private var confirmingApplyAll = false

    private var style: TimelineCore.TitleStyle { (clip.titleStyle ?? .legacy).clamped() }

    /// 整轨可覆盖的字幕条数（只对 text 轨生效）。
    private var applyAllCount: Int {
        VideoSubtitleStyleCore.targetCount(in: store.project, trackID: trackID)
    }

    private static let fonts = ["PingFang SC", "Helvetica Neue", "Avenir Next", "Georgia",
                                "Futura", "Impact", "Menlo", "Songti SC", "STKaiti"]
    private static let weights = ["Regular", "Medium", "Semibold", "Bold"]

    static func animationTitle(_ animation: TimelineCore.TitleAnimation) -> String {
        switch animation {
        case .none: return String(localized: "None")
        case .typewriter: return String(localized: "Typewriter")
        case .slideUp: return String(localized: "Slide Up")
        case .pop: return String(localized: "Pop")
        }
    }

    private func presetTitle(_ preset: TimelineCore.TitlePreset) -> String {
        switch preset {
        case .none: return String(localized: "Default")
        case .lowerThird: return String(localized: "Lower Third")
        case .subtitle: return String(localized: "Subtitle")
        case .title: return String(localized: "Title")
        case .verticalCover: return String(localized: "Vertical Cover")
        case .custom: return String(localized: "Custom")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Image(systemName: "textformat.size")
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
                Text(String(localized: "Title Style"))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                Menu {
                    ForEach([TimelineCore.TitlePreset.none, .lowerThird, .subtitle, .title, .verticalCover],
                            id: \.rawValue) { preset in
                        Button(presetTitle(preset)) {
                            if preset == .none { store.setTitleStyle(nil, on: clip.id) }
                            else { store.applyTitlePreset(preset, on: clip.id) }
                        }
                    }
                } label: {
                    Text(presetTitle(style.preset))
                        .font(.system(size: 10, weight: .medium))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(Color.secondary.opacity(0.14)))
                }
                .menuStyle(.button)
                .buttonStyle(.borderless)
                .fixedSize()
                Menu {
                    ForEach(Self.fonts, id: \.self) { font in
                        Button(font) { set(\.font, font) }
                    }
                } label: {
                    Text(style.font.isEmpty ? "PingFang SC" : style.font)
                        .font(.system(size: 10))
                }
                .menuStyle(.button)
                .buttonStyle(.borderless)
                .fixedSize()
                Menu {
                    ForEach(0..<4, id: \.self) { index in
                        Button(Self.weights[index]) { set(\.weight, index) }
                    }
                } label: {
                    Text(Self.weights[min(3, max(0, style.weight))]).font(.system(size: 10))
                }
                .menuStyle(.button)
                .buttonStyle(.borderless)
                .fixedSize()
                HStack(spacing: 5) {
                    Text(String(localized: "Size")).font(.system(size: 9.5)).foregroundStyle(.secondary)
                    Slider(value: Binding(
                        get: { style.size },
                        set: { preview(\.size, $0) }), in: 0.02...0.25, onEditingChanged: { editing in
                            if editing { baseline = store.project } else { store.finishContinuousEdit(baseline: baseline); baseline = nil }
                        })
                        .controlSize(.mini)
                        .frame(width: 90)
                    Text(String(format: "%.3f", style.size))
                        .font(.system(size: 9, design: .monospaced)).foregroundStyle(.secondary)
                }
                ColorPicker(String(localized: "Text Color"),
                            selection: Binding(
                                get: { Color(nsColor: TitleRenderer.color(style.color)) },
                                set: { set(\.color, TitleRenderer.hex(NSColor($0))) }),
                            supportsOpacity: false)
                    .labelsHidden()
                    .frame(width: 34)
                Spacer()
                if applyAllCount > 1 {
                    Button(String(localized: "Apply to All Cues")) {
                        confirmingApplyAll = true
                    }
                    .buttonStyle(.borderless)
                    .font(.system(size: 10))
                    .help(String(localized: "Copy this subtitle style to every cue on this track"))
                }
                Button(String(localized: "Reset")) { store.setTitleStyle(nil, on: clip.id) }
                    .buttonStyle(.borderless)
                    .font(.system(size: 10))
            }
            HStack(alignment: .top, spacing: 14) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 12)],
                          alignment: .leading, spacing: 4) {
                    // 描边：宽度 + 颜色
                    HStack(spacing: 6) {
                        Text(String(localized: "Stroke")).font(.system(size: 9.5))
                            .foregroundStyle(.secondary).frame(width: 62, alignment: .leading)
                        Slider(value: Binding(
                            get: { style.strokeWidth },
                            set: { preview(\.strokeWidth, $0) }), in: -12...12, onEditingChanged: { editing in
                                if editing { baseline = store.project } else { store.finishContinuousEdit(baseline: baseline); baseline = nil }
                            })
                            .controlSize(.mini)
                        ColorPicker(String(localized: "Stroke Color"),
                                    selection: Binding(
                                        get: { Color(nsColor: TitleRenderer.color(style.strokeColor)) },
                                        set: { set(\.strokeColor, TitleRenderer.hex(NSColor($0))) }),
                                    supportsOpacity: false)
                            .labelsHidden()
                            .frame(width: 28)
                        Text(String(format: "%.1f", style.strokeWidth))
                            .font(.system(size: 9, design: .monospaced)).foregroundStyle(.secondary)
                            .frame(width: 30, alignment: .trailing)
                    }
                    // 阴影 / 背景 / 内边距
                    sliderRow(String(localized: "Shadow"), \.shadow, 0...1, "%.2f")
                    sliderRow(String(localized: "Background"), \.background, 0...1, "%.2f",
                              trailing: AnyView(ColorPicker(String(localized: "Background Color"),
                                                            selection: Binding(
                                                                get: { Color(nsColor: TitleRenderer.color(style.backgroundColor)) },
                                                                set: { set(\.backgroundColor, TitleRenderer.hex(NSColor($0))) }),
                                                            supportsOpacity: false)
                                .labelsHidden().frame(width: 28)))
                    sliderRow(String(localized: "Padding"), \.backgroundPadding, 0...1.2, "%.2f")
                    // 对齐 / 文本框宽 / 安全区
                    HStack(spacing: 6) {
                        Text(String(localized: "Alignment")).font(.system(size: 9.5))
                            .foregroundStyle(.secondary).frame(width: 62, alignment: .leading)
                        Picker("", selection: Binding(
                            get: { style.alignment },
                            set: { set(\.alignment, $0) })) {
                            Image(systemName: "text.alignleft").tag(TimelineCore.TitleStyle.Alignment.leading)
                            Image(systemName: "text.aligncenter").tag(TimelineCore.TitleStyle.Alignment.center)
                            Image(systemName: "text.alignright").tag(TimelineCore.TitleStyle.Alignment.trailing)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 110)
                    }
                    // 入场动画（v0.8.90）
                    HStack(spacing: 6) {
                        Text(String(localized: "Animation")).font(.system(size: 9.5))
                            .foregroundStyle(.secondary).frame(width: 62, alignment: .leading)
                        Picker("", selection: Binding(
                            get: { style.animation ?? TimelineCore.TitleAnimation.none },
                            set: { set(\.animation, $0 == TimelineCore.TitleAnimation.none ? nil : $0) })) {
                            ForEach(TimelineCore.TitleAnimation.allCases, id: \.rawValue) { animation in
                                Text(TitleInspector.animationTitle(animation)).tag(animation)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 110)
                    }
                    sliderRow(String(localized: "Max Width"), \.maxWidth, 0.2...1, "%.2f")
                    HStack(spacing: 6) {
                        Toggle(String(localized: "Safe Area"), isOn: Binding(
                            get: { style.safeArea },
                            set: { set(\.safeArea, $0) }))
                            .toggleStyle(.checkbox)
                            .font(.system(size: 9.5))
                    }
                    sliderRow(String(localized: "Position X"), \.positionX, 0...1, "%.2f")
                    sliderRow(String(localized: "Position Y"), \.positionY, 0...1, "%.2f")
                }
                TitlePositionPad(style: style,
                                 onPreview: { x, y in
                                     if baseline == nil { baseline = store.project }
                                     var t = style
                                     t.positionX = x
                                     t.positionY = y
                                     t.preset = .custom
                                     store.previewTitleStyle(t, on: clip.id)
                                 },
                                 onCommit: {
                                     store.finishContinuousEdit(baseline: baseline)
                                     baseline = nil
                                 })
                    .frame(width: 120)
            }
        }
        .alert(String(localized: "Apply Style to All Cues?"), isPresented: $confirmingApplyAll) {
            Button(String(localized: "Cancel"), role: .cancel) {}
            Button(String(localized: "Apply")) {
                store.applySubtitleStyleToTrack(from: clip.id, trackID: trackID)
            }
        } message: {
            Text(String(format: String(localized: "This will overwrite the style of %lld cues on this track. Text and timing stay unchanged; entrance animations are removed."),
                        Int64(applyAllCount)))
        }
    }

    private func sliderRow(_ title: String, _ keyPath: WritableKeyPath<TimelineCore.TitleStyle, Double>,
                           _ range: ClosedRange<Double>, _ format: String,
                           trailing: AnyView? = nil) -> some View {
        HStack(spacing: 6) {
            Text(title).font(.system(size: 9.5))
                .foregroundStyle(.secondary).frame(width: 62, alignment: .leading)
            Slider(value: Binding(
                get: { style[keyPath: keyPath] },
                set: { preview(keyPath, $0) }), in: range, onEditingChanged: { editing in
                    if editing { baseline = store.project } else { store.finishContinuousEdit(baseline: baseline); baseline = nil }
                })
                .controlSize(.mini)
            if let trailing { trailing }
            Text(String(format: format, style[keyPath: keyPath]))
                .font(.system(size: 9, design: .monospaced)).foregroundStyle(.secondary)
                .frame(width: 30, alignment: .trailing)
        }
    }

    private func preview(_ keyPath: WritableKeyPath<TimelineCore.TitleStyle, Double>, _ value: Double) {
        var t = style
        t[keyPath: keyPath] = value
        t.preset = .custom
        store.previewTitleStyle(t, on: clip.id)
    }

    private func set(_ keyPath: WritableKeyPath<TimelineCore.TitleStyle, String>, _ value: String) {
        var t = style
        t[keyPath: keyPath] = value
        t.preset = .custom
        store.setTitleStyle(t, on: clip.id)
    }

    /// 数字/字重/枚举字段（走一次 commit）。
    private func set<T>(_ keyPath: WritableKeyPath<TimelineCore.TitleStyle, T>, _ value: T) {
        var t = style
        t[keyPath: keyPath] = value
        t.preset = .custom
        store.setTitleStyle(t, on: clip.id)
    }
}

/// 位置拖拽盘：16:9 小画布上拖动圆点设置 (positionX, positionY)（原点左下）。
private struct TitlePositionPad: View {
    let style: TimelineCore.TitleStyle
    let onPreview: (Double, Double) -> Void
    let onCommit: () -> Void

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 5)
                    .fill(Color.black.opacity(0.35))
                    .overlay(RoundedRectangle(cornerRadius: 5)
                        .strokeBorder(Color.secondary.opacity(0.4), lineWidth: 0.5))
                // 安全区参考线（90%）
                RoundedRectangle(cornerRadius: 3)
                    .strokeBorder(Color.white.opacity(0.18), style: StrokeStyle(lineWidth: 0.5, dash: [3, 2]))
                    .padding(min(size.width, size.height) * 0.05)
                Circle()
                    .fill(Color.white)
                    .frame(width: 8, height: 8)
                    .position(x: CGFloat(style.positionX) * size.width,
                              y: (1 - CGFloat(style.positionY)) * size.height)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let x = min(1, max(0, value.location.x / size.width))
                        let y = 1 - min(1, max(0, value.location.y / size.height))
                        onPreview(Double(x), Double(y))
                    }
                    .onEnded { _ in onCommit() })
        }
        .aspectRatio(16.0 / 9.0, contentMode: .fit)
    }
}

/// 调色检查器（v0.8.89）：预设菜单 + LUT + 9 个滑杆（自适应多列）。拖动中
/// 实时预览（不发撤销栈），松手落一步撤销（回到拖拽前）。
private struct ColorInspector: View {
    @State private var colorLookNotice: String?
    @ObservedObject var store: VideoEditorStore
    let clip: TimelineCore.Clip
    @State private var baseline: TimelineCore.Project?
    @State private var lutError = ""
    @State private var lutNotice = ""
    @State private var showScopes = false
    @State private var scopeResult: VideoScopeCore.Result?
    @State private var showLUTHealth = false
    @State private var showColorLooks = false
    @State private var lutHealthIssue: String?

    private var grade: TimelineCore.ColorGrade { clip.colorGrade ?? TimelineCore.ColorGrade() }

    private struct SliderSpec {
        let title: String
        let keyPath: WritableKeyPath<TimelineCore.ColorGrade, Double>
        let range: ClosedRange<Double>
        let format: (Double) -> String
    }

    private var specs: [SliderSpec] {
        [
            .init(title: String(localized: "Exposure"), keyPath: \TimelineCore.ColorGrade.exposure,
                  range: -3...3, format: { String(format: "%+.2g EV", $0) }),
            .init(title: String(localized: "Contrast"), keyPath: \TimelineCore.ColorGrade.contrast,
                  range: -1...1, format: { String(format: "%+.2f", $0) }),
            .init(title: String(localized: "Saturation"), keyPath: \TimelineCore.ColorGrade.saturation,
                  range: -1...1, format: { String(format: "%+.2f", $0) }),
            .init(title: String(localized: "Color Temperature"), keyPath: \TimelineCore.ColorGrade.warmth,
                  range: -1...1, format: { String(format: "%+.2f", $0) }),
            .init(title: String(localized: "Tint"), keyPath: \TimelineCore.ColorGrade.tint,
                  range: -1...1, format: { String(format: "%+.2f", $0) }),
            .init(title: String(localized: "Highlight"), keyPath: \TimelineCore.ColorGrade.highlights,
                  range: -1...1, format: { String(format: "%+.2f", $0) }),
            .init(title: String(localized: "Shadow"), keyPath: \TimelineCore.ColorGrade.shadows,
                  range: -1...1, format: { String(format: "%+.2f", $0) }),
            .init(title: String(localized: "Sharpen"), keyPath: \TimelineCore.ColorGrade.sharpen,
                  range: 0...1, format: { String(format: "%.2f", $0) }),
            .init(title: String(localized: "Vignette"), keyPath: \TimelineCore.ColorGrade.vignette,
                  range: 0...1, format: { String(format: "%.2f", $0) }),
        ]
    }

    private func presetTitle(_ preset: TimelineCore.ColorPreset) -> String {
        switch preset {
        case .none: return String(localized: "No Filter")
        case .mono: return String(localized: "Mono")
        case .warm: return String(localized: "Warm")
        case .cool: return String(localized: "Cool")
        case .film: return String(localized: "Film")
        case .clarity: return String(localized: "Clarity")
        case .custom: return String(localized: "Custom")
        }
    }

    private func chromaSlider(_ title: String, value: Double,
                              key: TimelineCore.ChromaKey,
                              keyPath: WritableKeyPath<TimelineCore.ChromaKey, Double>) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.system(size: 9.5))
                .foregroundStyle(.secondary)
                .frame(width: 62, alignment: .leading)
            Slider(value: Binding(
                get: { (clip.chromaKey ?? key)[keyPath: keyPath] },
                set: { newValue in
                    var updated = clip.chromaKey ?? key
                    updated[keyPath: keyPath] = newValue
                    store.previewChromaKey(updated, on: clip.id)
                }), in: 0...1, onEditingChanged: { editing in
                    if editing { baseline = store.project } else { store.finishColorDrag(baseline: baseline); baseline = nil }
                })
            .controlSize(.mini)
            Text(String(format: "%.2f", value))
                .font(.system(size: 9, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 52, alignment: .trailing)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Image(systemName: "camera.filters")
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
                Text(String(localized: "Color Grading"))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                Menu {
                    ForEach([TimelineCore.ColorPreset.none, .mono, .warm, .cool, .film, .clarity],
                            id: \.rawValue) { preset in
                        Button(presetTitle(preset)) { store.applyColorPreset(preset, on: clip.id) }
                    }
                    let looks = store.project.colorLooks ?? []
                    if !looks.isEmpty {
                        Divider()
                        ForEach(looks) { look in
                            let targetCount = store.effectiveSelection.count
                            Button(targetCount > 1
                                   ? String(format: String(localized: "Apply “%@” to %lld Clips"), look.name, Int64(targetCount))
                                   : look.name) {
                                switch store.applyColorLookBatch(look.id) {
                                case .success(let outcome):
                                    colorLookNotice = outcome.changed > 0
                                        ? String(format: String(localized: "Applied to %lld clip(s) · %lld unchanged · %lld skipped"),
                                                 Int64(outcome.changed), Int64(outcome.unchangedIDs.count),
                                                 Int64(outcome.skippedNonVisualIDs.count))
                                        : String(localized: "Selected clips already use this Look.")
                                case .failure(let failure):
                                    colorLookNotice = failure.code
                                }
                            }
                            .accessibilityIdentifier("video.colorLook.batch.\(look.id.uuidString)")
                        }
                    }
                    Divider()
                    Button(String(localized: "Save Current as Look…")) { showColorLooks = true }
                    Button(String(localized: "Manage Looks…")) { showColorLooks = true }
                } label: {
                    Text(presetTitle(grade.preset))
                        .font(.system(size: 10, weight: .medium))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.secondary.opacity(0.14)))
                }
                .menuStyle(.button)
                .buttonStyle(.borderless)
                .fixedSize()
                if let colorLookNotice {
                    Text(colorLookNotice)
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Button(String(localized: "Choose LUT…")) { chooseLUT() }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                if !grade.lutPath.isEmpty {
                    Text((grade.lutPath as NSString).lastPathComponent)
                        .font(.system(size: 9.5, design: .monospaced))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: 130)
                    Slider(value: Binding(
                        get: { grade.lutIntensity },
                        set: { value in
                            var g = grade
                            g.lutIntensity = value
                            store.previewColorGrade(g, on: clip.id)
                        }), in: 0...1, onEditingChanged: { editing in
                            if editing { baseline = store.project } else { store.finishColorDrag(baseline: baseline); baseline = nil }
                        })
                        .frame(width: 60)
                    Button {
                        store.removeColorLUT(on: clip.id)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 8))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help(String(localized: "Remove LUT"))
                }
                Spacer()
                if clip.colorGrade != nil {
                    Button(String(localized: "Reset")) { store.setColorGrade(nil, on: clip.id) }
                        .buttonStyle(.borderless)
                        .font(.system(size: 10))
                }
            }
            if let issue = lutHealthIssue {
                HStack(spacing: 4) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 9))
                    Text(issue == "missing" ? String(localized: "LUT file is missing.")
                         : (issue == "invalid" ? String(localized: "LUT file is invalid.")
                            : String(localized: "LUT file is unreadable.")))
                        .font(.system(size: 9.5, weight: .medium))
                    Spacer()
                }
                .foregroundStyle(.orange)
                .accessibilityIdentifier("video.lut.health.warning")
            }
            HStack(spacing: 6) {
                Button(String(localized: "Export LUT…")) { exportLUT() }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .accessibilityIdentifier("video.lut.export")
                Button(String(localized: "Apply LUT to All Clips")) { applyLUTToAllClips() }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .accessibilityIdentifier("video.lut.applyAll")
                Button(String(localized: "Project LUT Health…")) { showLUTHealth = true }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .accessibilityIdentifier("video.lut.health")
                if !lutNotice.isEmpty {
                    Text(lutNotice)
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 12)],
                      alignment: .leading, spacing: 4) {
                ForEach(specs, id: \.title) { spec in
                    HStack(spacing: 6) {
                        Text(spec.title)
                            .font(.system(size: 9.5))
                            .foregroundStyle(.secondary)
                            .frame(width: 62, alignment: .leading)
                        Slider(value: Binding(
                            get: { grade[keyPath: spec.keyPath] },
                            set: { value in
                                var g = grade
                                g.slide(spec.keyPath, to: value)
                                store.previewColorGrade(g, on: clip.id)
                            }), in: spec.range, onEditingChanged: { editing in
                                if editing { baseline = store.project } else { store.finishColorDrag(baseline: baseline); baseline = nil }
                            })
                        .controlSize(.mini)
                        Text(spec.format(grade[keyPath: spec.keyPath]))
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .frame(width: 52, alignment: .trailing)
                    }
                }
            }
            if !lutError.isEmpty {
                Text(lutError)
                    .font(.system(size: 9.5))
                    .foregroundStyle(.red)
            }
            // 绿幕抠像（v0.9.5 件 5-1）：key 色 + 相似度/柔边/溢色抑制。
            Divider().padding(.vertical, 2)
            HStack(spacing: 8) {
                Toggle(String(localized: "Chroma Key"), isOn: Binding(
                    get: { clip.chromaKey != nil },
                    set: { on in
                        if on {
                            var key = clip.chromaKey ?? TimelineCore.ChromaKey()
                            key.enabled = true
                            store.setChromaKey(key, on: clip.id)
                        } else {
                            store.setChromaKey(nil, on: clip.id)
                        }
                    }))
                .toggleStyle(.checkbox)
                .controlSize(.small)
                if let key = clip.chromaKey {
                    ColorPicker("", selection: Binding(
                        get: { Color(nsColor: TitleRenderer.color(key.colorHex)) },
                        set: { newColor in
                            var updated = key
                            updated.colorHex = TitleRenderer.hex(NSColor(newColor))
                            store.previewChromaKey(updated, on: clip.id)
                        }), supportsOpacity: false)
                    .labelsHidden()
                    .frame(width: 30)
                    .help(String(localized: "Key color"))
                    Text(key.colorHex)
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Button(String(localized: "Reset")) {
                        store.setChromaKey(TimelineCore.ChromaKey(), on: clip.id)
                    }
                    .buttonStyle(.borderless)
                    .font(.system(size: 10))
                }
                Spacer()
            }
            if let key = clip.chromaKey {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 12)],
                          alignment: .leading, spacing: 4) {
                    chromaSlider(String(localized: "Similarity"),
                                 value: key.similarity, key: key,
                                 keyPath: \TimelineCore.ChromaKey.similarity)
                    chromaSlider(String(localized: "Softness"),
                                 value: key.smoothness, key: key,
                                 keyPath: \TimelineCore.ChromaKey.smoothness)
                    chromaSlider(String(localized: "Spill"),
                                 value: key.spill, key: key,
                                 keyPath: \TimelineCore.ChromaKey.spill)
                }
            }
            // 调色示波器（v0.9.4 件 5-1）：读当前帧的 luma/RGB 直方图与 clipping。
            if store.project.tracks.contains(where: { $0.clips.contains { $0.id == clip.id } }) {
                Divider().padding(.vertical, 2)
                HStack(spacing: 8) {
                    Toggle(String(localized: "Scopes"), isOn: $showScopes)
                        .toggleStyle(.checkbox)
                        .controlSize(.small)
                    Spacer()
                    if showScopes {
                        Button(String(localized: "Refresh")) { refreshScopes() }
                            .buttonStyle(.borderless)
                            .font(.system(size: 10))
                    }
                }
                if showScopes, let result = scopeResult {
                    HStack(alignment: .top, spacing: 10) {
                        ScopeBars(luma: result.luma, red: result.red,
                                  green: result.green, blue: result.blue)
                            .frame(height: 58)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(String(localized: "Clipped luma: \(result.clippedLuma)"))
                            Text(String(localized: "Clipped channels: \(result.clippedChannels)"))
                        }
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .onChange(of: showScopes) { _, enabled in
            if enabled { refreshScopes() }
        }
        .sheet(isPresented: $showLUTHealth) {
            VideoLUTHealthSheet(store: store)
        }
        .sheet(isPresented: $showColorLooks) {
            ColorLookSheet(store: store, clipID: clip.id)
        }
        .task(id: grade.lutPath) {
            await refreshLUTHealthFlag()
        }
    }

    private func refreshLUTHealthFlag() async {
        let path = grade.lutPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty else {
            lutHealthIssue = nil
            return
        }
        let outcome = await VideoLUTHealthService.health(store: store)
        let key = VideoLUTHealthCore.normalizePath(path) ?? path
        if let entry = outcome.entries.first(where: { $0.pathKey == key }) {
            lutHealthIssue = entry.status == .ok ? nil : entry.status.rawValue
        } else {
            lutHealthIssue = nil
        }
    }

    private func refreshScopes() {
        let project = store.project
        let at = store.playhead
        Task { @MainActor in
            guard let rendered = try? await VideoEditorStore.frameImage(project: project, at: at),
                  let result = VideoScopeSampler.analyze(png: rendered.data) else { return }
            scopeResult = result
        }
    }

    private func chooseLUT() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        if let type = UTType(filenameExtension: "cube") { panel.allowedContentTypes = [type] }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try store.importColorLUT(from: url, on: clip.id)
            lutError = ""
            lutNotice = ""
        } catch {
            lutError = error.localizedDescription
            lutNotice = ""
        }
    }

    /// 把当前片段完整调色烘焙为 .cube（v0.9.28 ⑤-1）。
    private func exportLUT() {
        let panel = NSSavePanel()
        panel.directoryURL = StorageRoot.requiredDownloadsDirectory
        panel.nameFieldStringValue = "DesireGrade.cube"
        if let type = UTType(filenameExtension: "cube") { panel.allowedContentTypes = [type] }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            _ = try store.exportLUT(clipID: clip.id, to: url, dimension: 17)
            lutError = ""
            lutNotice = String(format: String(localized: "Exported LUT to %@"),
                               url.lastPathComponent)
        } catch {
            lutError = error.localizedDescription
            lutNotice = ""
        }
    }

    /// 选一个 .cube 一次性套到所有视频/图片片段（确认后一步 undo）。
    private func applyLUTToAllClips() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        if let type = UTType(filenameExtension: "cube") { panel.allowedContentTypes = [type] }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let alert = NSAlert()
        alert.messageText = String(localized: "Apply LUT to All Clips")
        alert.informativeText = String(localized: "Apply this LUT to every video clip? One undo reverts all of them.")
        alert.addButton(withTitle: String(localized: "Apply"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        do {
            let count = try store.applyLUTToClips(ids: store.allVideoClipIDs, path: url.path)
            lutError = ""
            lutNotice = String(format: String(localized: "Applied LUT to %lld clips"), count)
        } catch {
            lutError = error.localizedDescription
            lutNotice = ""
        }
    }
}


/// 三条直方图（luma / R / G / B 叠画）——Canvas 轻量绘制，不引图表库。
private struct ScopeBars: View {
    let luma: [Int]
    let red: [Int]
    let green: [Int]
    let blue: [Int]

    var body: some View {
        Canvas { context, size in
            let maxValue = max(1, (luma + red + green + blue).max() ?? 1)
            func draw(_ bins: [Int], color: Color, lineWidth: CGFloat) {
                var path = Path()
                for (index, value) in bins.enumerated() {
                    let x = size.width * CGFloat(index) / CGFloat(max(1, bins.count - 1))
                    let y = size.height * (1 - CGFloat(value) / CGFloat(maxValue))
                    if index == 0 { path.move(to: CGPoint(x: x, y: y)) }
                    else { path.addLine(to: CGPoint(x: x, y: y)) }
                }
                context.stroke(path, with: .color(color), lineWidth: lineWidth)
            }
            draw(luma, color: .white.opacity(0.85), lineWidth: 1.2)
            draw(red, color: .red.opacity(0.7), lineWidth: 0.8)
            draw(green, color: .green.opacity(0.7), lineWidth: 0.8)
            draw(blue, color: .blue.opacity(0.8), lineWidth: 0.8)
        }
        .background(RoundedRectangle(cornerRadius: 4).fill(Color.black.opacity(0.65)))
    }
}

/// 音量包络折线（片段块底部 1/3）：独立子视图——内联在 TimelineClipView
/// body 里会触发 type-check 超时（本轮实测）。
private struct EnvelopeOverlay: View {
    let points: [TimelineCore.VolumePoint]

    var body: some View {
        Canvas { context, size in
            let height: CGFloat = size.height * 0.32
            var path = Path()
            for (index, point) in points.enumerated() {
                let x: CGFloat = CGFloat(point.offset) * size.width
                let y: CGFloat = height * (1.0 - min(CGFloat(1.0), CGFloat(point.volume) / 2.0))
                let location = CGPoint(x: x, y: y)
                if index == 0 {
                    path.move(to: location)
                } else {
                    path.addLine(to: location)
                }
            }
            context.stroke(path, with: .color(.white.opacity(0.85)), lineWidth: 1.2)
            for point in points {
                let x: CGFloat = CGFloat(point.offset) * size.width
                let y: CGFloat = height * (1.0 - min(CGFloat(1.0), CGFloat(point.volume) / 2.0))
                let rect = CGRect(x: x - 2, y: y - 2, width: 4, height: 4)
                context.fill(Path(rect), with: .color(.white))
            }
        }
    }
}


/// 音频波形（v0.8.30 批次一）：镜像振幅条（白 60% 叠在音轨绿色上）。
/// 独立子视图——Canvas 内联进复杂 body 会 type-check 超时（同 EnvelopeOverlay）。
private struct WaveformOverlay: View {
    let columns: [WaveformCore.Column]

    var body: some View {
        Canvas { context, size in
            guard !columns.isEmpty, size.width > 0 else { return }
            let mid = size.height / 2
            let columnWidth = size.width / CGFloat(columns.count)
            let style = StrokeStyle(lineWidth: max(0.8, columnWidth * 0.7), lineCap: .round)
            var path = Path()
            for (index, column) in columns.enumerated() {
                let x = (CGFloat(index) + 0.5) * columnWidth
                let top = mid - CGFloat(column.max) * (size.height / 2 - 1)
                let bottom = mid - CGFloat(column.min) * (size.height / 2 - 1)
                path.move(to: CGPoint(x: x, y: top))
                path.addLine(to: CGPoint(x: x, y: bottom))
            }
            context.stroke(path, with: .color(.white.opacity(0.65)), style: style)
        }
    }
}


/// 源监视器波形带（v0.8.30 追加批）：整源 400 桶直画，裁剪时对齐入出点。
private struct SourceWaveformStrip: View {
    let url: URL
    let accent: Color
    @State private var waveform: [WaveformCore.Column]?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 5)
                .fill(Color.secondary.opacity(0.08))
            if let waveform {
                GeometryReader { geo in
                    Canvas { context, size in
                        let mid = size.height / 2
                        let columnWidth = size.width / CGFloat(waveform.count)
                        var path = Path()
                        for (index, column) in waveform.enumerated() {
                            let x = (CGFloat(index) + 0.5) * columnWidth
                            let top = mid - CGFloat(column.max) * (size.height / 2 - 2)
                            let bottom = mid - CGFloat(column.min) * (size.height / 2 - 2)
                            path.move(to: CGPoint(x: x, y: top))
                            path.addLine(to: CGPoint(x: x, y: max(top + 0.5, bottom)))
                        }
                        context.stroke(path, with: .color(accent.opacity(0.75)),
                                       lineWidth: max(0.7, columnWidth * 0.6))
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                }
            } else {
                ProgressView().controlSize(.mini)
            }
        }
        .task { waveform = await WaveformCache.shared.waveform(for: url) }
    }
}


/// 视频轨缩略图条：从缓存的等距帧里按片段的源区间取帧，按可用宽度平铺。
/// 只画可见宽度（tiles = width / tileWidth），拖动/裁边时跟着宽度重排。
private struct VideoThumbnailStrip: View {
    let images: [CGImage]
    let sourceStart: Double
    let sourceEnd: Double
    let sourceDuration: Double
    let tileWidth: CGFloat

    var body: some View {
        GeometryReader { geo in
            let tiles = max(1, Int(ceil(geo.size.width / tileWidth)))
            HStack(spacing: 0) {
                ForEach(0..<tiles, id: \.self) { index in
                    if let image = image(atTile: index, of: tiles) {
                        Image(decorative: image, scale: 1)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: tileWidth, height: geo.size.height)
                            .clipped()
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .leading)
            .clipped()
        }
    }

    private func image(atTile index: Int, of tiles: Int) -> CGImage? {
        guard !images.isEmpty else { return nil }
        let span = max(0.05, sourceEnd - sourceStart)
        let fraction = (sourceStart + span * (Double(index) + 0.5) / Double(tiles))
            / max(0.05, sourceDuration)
        let slot = min(images.count - 1, max(0, Int(fraction * Double(images.count))))
        return images[slot]
    }
}

/// Ducking 参数弹层（v0.9.10 ⑤-1）：拖动中只改本地草稿，松手一次 commit。
/// 音频处理链检查器（v0.9.19 ⑤-1）：预设 / 旁路 / EQ 频段 / 压缩 / 限制。
private struct AudioFXEditor: View {
    @ObservedObject var store: VideoEditorStore
    let clipID: UUID

    private var clip: TimelineCore.Clip? {
        TimelineCore.clip(store.project, withID: clipID)?.1
    }

    private var fx: AudioFXSettings? { clip?.audioFX }

    var body: some View {
        let current = fx
        // 弹出层贴着时间线底部，检查器比窗口剩余高度长——外层必须可滚，
        // 否则噪声门/压缩器段被窗口裁掉点不到（v0.9.23 ⑧-1 目检实拍）。
        ScrollView {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Text(verbatim: String(localized: "Preset"))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                Spacer()
                Menu {
                    ForEach(AudioFXSettings.Preset.allCases, id: \.self) { preset in
                        Button(Self.title(preset)) {
                            store.setAudioFX(.preset(preset), on: clipID)
                        }
                    }
                    if current != nil {
                        Divider()
                        Button(String(localized: "Clear")) {
                            store.setAudioFX(nil, on: clipID)
                        }
                    }
                } label: {
                    Text(verbatim: current.map { _ in String(localized: "Custom") }
                         ?? String(localized: "None"))
                        .font(.system(size: 10.5))
                }
                .menuStyle(.button)
                .buttonStyle(.borderless)
                .fixedSize()
            }
            Toggle(String(localized: "Enabled"), isOn: Binding(
                get: { current != nil && current?.bypassed == false },
                set: { on in
                    guard var next = current else { return }
                    next.bypassed = !on
                    store.setAudioFX(next, on: clipID)
                }))
                .toggleStyle(.switch)
                .controlSize(.small)
                .disabled(current == nil)

            if let current {
                Divider()
                // 降噪（v0.9.21 ⑤-1）：谱减法，接在 EQ 之前，导出时才渲染。
                Toggle(String(localized: "Denoise"), isOn: Binding(
                    get: { fx?.denoise != nil },
                    set: { on in apply { $0.denoise = on ? .init() : nil } }))
                    .toggleStyle(.switch)
                    .controlSize(.small)
                if let denoise = current.denoise {
                    AudioFXSlider(title: String(localized: "Strength"),
                                  value: denoise.amount, range: 0...1,
                                  suffix: String(format: "%.0f%%", denoise.amount * 100)) { value in
                        apply { $0.denoise?.amount = value }
                    }
                }
                Divider()
                // 噪声门（v0.9.22 ⑤-2）：阈值以下压到 Range，hold 防抖；导出时才渲染。
                Toggle(String(localized: "Noise Gate"), isOn: Binding(
                    get: { fx?.gate != nil },
                    set: { on in apply { $0.gate = on ? .init() : nil } }))
                    .toggleStyle(.switch)
                    .controlSize(.small)
                if let gate = current.gate {
                    AudioFXSlider(title: String(localized: "Threshold"),
                                  value: gate.thresholdDB, range: -80 ... -20,
                                  suffix: String(format: "%.0f dB", gate.thresholdDB)) { value in
                        apply { $0.gate?.thresholdDB = value }
                    }
                    AudioFXSlider(title: String(localized: "Range"),
                                  value: gate.rangeDB, range: -80 ... 0,
                                  suffix: String(format: "%.0f dB", gate.rangeDB)) { value in
                        apply { $0.gate?.rangeDB = value }
                    }
                }
                Divider()
                if !current.eq.isEmpty {
                    ForEach(Array(current.eq.enumerated()), id: \.offset) { index, band in
                        HStack(spacing: 6) {
                            Text(verbatim: Self.bandTitle(band.kind))
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                                .frame(width: 52, alignment: .leading)
                            Text(verbatim: Self.frequency(band.frequency))
                                .font(.system(size: 9.5, design: .monospaced))
                                .frame(width: 56, alignment: .trailing)
                            Button {
                                adjustGain(at: index, by: -1)
                            } label: { Image(systemName: "minus") }
                                .buttonStyle(.borderless)
                                .controlSize(.mini)
                            Text(verbatim: String(format: "%+.0f dB", band.gainDB))
                                .font(.system(size: 9.5, design: .monospaced))
                                .frame(width: 48, alignment: .trailing)
                            Button {
                                adjustGain(at: index, by: 1)
                            } label: { Image(systemName: "plus") }
                                .buttonStyle(.borderless)
                                .controlSize(.mini)
                            Button {
                                apply { $0.eq.remove(at: index) }
                            } label: { Image(systemName: "xmark.circle") }
                                .buttonStyle(.borderless)
                                .controlSize(.mini)
                                .help(String(localized: "Remove"))
                        }
                    }
                }
                Menu {
                    Button(String(localized: "Low Shelf")) {
                        apply { $0.eq.append(.init(kind: .lowShelf, frequency: 100, gainDB: -3)) }
                    }
                    ForEach([1_000.0, 2_500.0, 4_000.0], id: \.self) { hz in
                        Button(String(format: String(localized: "Peak %@ Hz"), String(format: "%.0f", hz))) {
                            apply { $0.eq.append(.init(kind: .peak, frequency: hz, gainDB: 2)) }
                        }
                    }
                    Button(String(localized: "High Shelf")) {
                        apply { $0.eq.append(.init(kind: .highShelf, frequency: 10_000, gainDB: 2)) }
                    }
                } label: {
                    Label(String(localized: "Add Band"), systemImage: "plus.circle")
                        .font(.system(size: 10))
                }
                .menuStyle(.button)
                .buttonStyle(.borderless)
                .fixedSize()
                .disabled(current.eq.count >= AudioFXSettings.maxBands)

                Toggle(String(localized: "Compressor"), isOn: Binding(
                    get: { fx?.compressor != nil },
                    set: { on in apply { $0.compressor = on ? .init() : nil } }))
                    .toggleStyle(.switch)
                    .controlSize(.small)
                if let comp = current.compressor {
                    AudioFXSlider(title: String(localized: "Threshold"),
                                  value: comp.thresholdDB, range: -60...0,
                                  suffix: String(format: "%.0f dB", comp.thresholdDB)) { value in
                        apply { $0.compressor?.thresholdDB = value }
                    }
                    AudioFXSlider(title: String(localized: "Ratio"),
                                  value: comp.ratio, range: 1...20,
                                  suffix: String(format: "%.1f:1", comp.ratio)) { value in
                        apply { $0.compressor?.ratio = value }
                    }
                }

                Toggle(String(localized: "Limiter"), isOn: Binding(
                    get: { fx?.limiterCeilingDB != nil },
                    set: { on in apply { $0.limiterCeilingDB = on ? -1 : nil } }))
                    .toggleStyle(.switch)
                    .controlSize(.small)
                if let ceiling = current.limiterCeilingDB {
                    AudioFXSlider(title: String(localized: "Ceiling"),
                                  value: ceiling, range: -24...0,
                                  suffix: String(format: "%.0f dBFS", ceiling)) { value in
                        apply { $0.limiterCeilingDB = value }
                    }
                }
            } else {
                Text(String(localized: "Choose a preset or add a band to process this clip's audio on export."))
                    .font(.system(size: 9.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        }
        .frame(width: 320)
        .frame(maxHeight: 560)
    }

    private func apply(_ transform: (inout AudioFXSettings) -> Void) {
        guard var next = fx else { return }
        transform(&next)
        store.setAudioFX(next, on: clipID)
    }

    private func adjustGain(at index: Int, by delta: Double) {
        apply { settings in
            guard settings.eq.indices.contains(index) else { return }
            settings.eq[index].gainDB = min(max(settings.eq[index].gainDB + delta, -24), 24)
        }
    }

    private static func title(_ preset: AudioFXSettings.Preset) -> String {
        switch preset {
        case .vocal: return String(localized: "Vocal")
        case .podcast: return String(localized: "Podcast")
        case .music: return String(localized: "Music")
        }
    }

    private static func bandTitle(_ kind: AudioFXSettings.EQBand.Kind) -> String {
        switch kind {
        case .lowShelf: return String(localized: "Low Shelf")
        case .peak: return String(localized: "Peak")
        case .highShelf: return String(localized: "High Shelf")
        }
    }

    private static func frequency(_ hz: Double) -> String {
        hz >= 1_000 ? String(format: "%.1f kHz", hz / 1_000) : String(format: "%.0f Hz", hz)
    }
}

/// 一行“标题 + 滑杆 + 读数”，松手才提交（避免拖动时写满撤销栈）。
private struct AudioFXSlider: View {
    let title: String
    let initial: Double
    let range: ClosedRange<Double>
    let suffix: String
    let onCommit: (Double) -> Void
    @State private var value: Double

    init(title: String, value: Double, range: ClosedRange<Double>,
         suffix: String, onCommit: @escaping (Double) -> Void) {
        self.title = title
        self.initial = value
        self.range = range
        self.suffix = suffix
        self.onCommit = onCommit
        _value = State(initialValue: value)
    }

    var body: some View {
        HStack(spacing: 8) {
            Text(verbatim: title)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .frame(width: 64, alignment: .leading)
            Slider(value: $value, in: range,
                   onEditingChanged: { editing in if !editing { onCommit(value) } })
                .controlSize(.mini)
            Text(verbatim: suffix)
                .font(.system(size: 9.5, design: .monospaced))
                .foregroundStyle(.tertiary)
                .frame(width: 58, alignment: .trailing)
        }
        .onChange(of: initial) { _, new in value = new }
    }
}

private struct DuckingEditor: View {
    @ObservedObject var store: VideoEditorStore
    let clipID: UUID
    @State private var amount: Double
    @State private var attack: Double
    @State private var release: Double

    init(store: VideoEditorStore, clipID: UUID) {
        self.store = store
        self.clipID = clipID
        let duck = TimelineCore.clip(store.project, withID: clipID)?.1.ducking
        _amount = State(initialValue: duck?.amountDB ?? -12)
        _attack = State(initialValue: duck?.attack ?? 0.25)
        _release = State(initialValue: duck?.release ?? 0.4)
    }

    private var clip: TimelineCore.Clip? {
        TimelineCore.clip(store.project, withID: clipID)?.1
    }

    var body: some View {
        let enabled = clip?.ducking != nil
        VStack(alignment: .leading, spacing: 8) {
            Toggle(String(localized: "Enabled"), isOn: Binding(
                get: { clip?.ducking != nil },
                set: { on in
                    if on {
                        store.setDucking(.init(amountDB: amount, attack: attack,
                                               release: release), on: clipID)
                    } else {
                        store.setDucking(nil, on: clipID)
                    }
                }))
                .toggleStyle(.switch)
                .controlSize(.small)
            if enabled {
                row(String(localized: "Amount"), value: $amount, range: -30...0,
                    suffix: String(format: "%.0f dB", amount)) { apply() }
                row(String(localized: "Attack"), value: $attack, range: 0...2,
                    suffix: String(format: "%.2f s", attack)) { apply() }
                row(String(localized: "Release"), value: $release, range: 0...2,
                    suffix: String(format: "%.2f s", release)) { apply() }
                Text(String(localized: "Ducking lowers this clip while other audio plays."))
                    .font(.system(size: 9.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .frame(width: 280)
    }

    private func row(_ title: String, value: Binding<Double>,
                     range: ClosedRange<Double>, suffix: String,
                     onCommit: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .frame(width: 52, alignment: .leading)
            Slider(value: value, in: range,
                   onEditingChanged: { editing in if !editing { onCommit() } })
                .controlSize(.mini)
            Text(verbatim: suffix)
                .font(.system(size: 9.5, design: .monospaced))
                .foregroundStyle(.tertiary)
                .frame(width: 54, alignment: .trailing)
        }
    }

    private func apply() {
        store.setDucking(.init(amountDB: amount, attack: attack, release: release),
                         on: clipID)
    }
}
