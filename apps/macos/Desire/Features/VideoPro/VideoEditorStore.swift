import AVFoundation
import ImageIO
import UniformTypeIdentifiers
import os
import AppKit
import Combine
import Foundation
import QuartzCore

/// 多轨视频剪辑执行引擎（v0.8.27 剪辑批）：素材池 / 播放头 / **合成重构预览**
/// （AVMutableComposition 按工程实时拼装）/ 导出（HighestQuality 重编码 +
/// 文字轨经 CoreAnimationTool 烧录；无视频片段则出 m4a）。
/// 纯编辑操作在 TimelineCore（harness 覆盖）；本文件只管 AVFoundation 侧。
/// LUT 烘焙导出/批量复用错误（v0.9.28 ⑤-1）。
nonisolated enum LUTExportError: Error, Equatable, LocalizedError {
    case clipNotFound
    case neutralGrade
    case invalidDimension
    case lutLoadFailed(String)
    case lutFileNotFound(String)
    case badLUT(String)
    case noClips
    case unknownClip(String)
    case writeFailed(String)

    var errorDescription: String? {
        switch self {
        case .clipNotFound: return "clip not found"
        case .neutralGrade: return "grade has no effect"
        case .invalidDimension: return "LUT dimension must be 2-64"
        case .lutLoadFailed(let detail): return "LUT load failed: \(detail)"
        case .lutFileNotFound(let name):
            return name.isEmpty ? "LUT path is required" : "lut file not found: \(name)"
        case .badLUT(let detail): return "LUT parse failed: \(detail)"
        case .noClips: return "no video clips to update"
        case .unknownClip(let id): return "unknown video clip: \(id)"
        case .writeFailed(let detail): return "write LUT failed: \(detail)"
        }
    }
}

@MainActor
final class VideoEditorStore: ObservableObject {

    /// 当前活动编辑器（桥/Agent 命令入口）。弱引用，视图销毁自动失效。
    static weak var active: VideoEditorStore?

    /// 全部活着的编辑器会话（弱持有，对象释放自动摘除）。多标签/多窗口各开
    /// 一个工程时，命令 API 靠 `session`（UUID）/`file`（工程路径）定向。
    private static let registry = NSHashTable<VideoEditorStore>.weakObjects()
    static var liveSessions: [VideoEditorStore] {
        registry.objectEnumerator().allObjects.compactMap { $0 as? VideoEditorStore }
    }

    /// 会话稳定标识（命令定向路由 + `/video/state` 的 sessions 清单）。
    let sessionID = UUID()
    /// 最近一次 save/load 的工程文件（`file=` 定向按它匹配）。
    private(set) var projectFileURL: URL?

    /// 打开编辑器时发现了崩溃/强杀留下的草稿（UI 提示恢复/丢弃）。
    @Published var pendingDraftNotice = false
    private var draftTask: Task<Void, Never>?
    /// 草稿键：工程文件路径；未保存工程 = 本会话唯一键 `untitled-<sessionID>`
    /// （v0.9.52 V-24：多个未保存会话不再共用 "untitled" 互相覆盖；旧 "untitled"
    /// 由 init 一次性迁移到首个无己键会话，对齐 ImagePro I-16）。
    var draftSourceKey: String {
        projectFileURL?.path ?? VideoDraftIndexCore.sessionKey(sessionID: sessionID)
    }

    func activate() {
        Self.registry.add(self)
        Self.active = self
    }

    func noteProjectFile(_ url: URL?) {
        projectFileURL = url
        // 切到某个工程文件后，若那工程有未保存草稿，提示恢复。
        if let url {
            pendingDraftNotice = VideoEditorDraft.exists(for: url.path)
        }
        // 新键盘对应的工程路径变化时，草稿清单索引的 current 标记随之更新；
        // 索引写入是 best-effort，不阻塞 UI。
        if url == nil { pendingDraftNotice = false }
    }

    /// 命令路由：`session`/`file` 优先，都没给才回落 active。**显式给了却没
    /// 匹配到 → nil**（调用方报错）——多标签时宁可失败也不改错工程。
    static func resolve(_ body: [String: Any]) -> VideoEditorStore? {
        let rawSession = (body["session"] as? String) ?? (body["session"] as? NSNumber)?.stringValue
        let rawFile = body["file"] as? String
        if let raw = rawSession, !raw.isEmpty, let uuid = UUID(uuidString: raw),
           let hit = liveSessions.first(where: { $0.sessionID == uuid }) {
            return hit
        }
        if let file = rawFile, !file.isEmpty {
            let wanted = (file as NSString).expandingTildeInPath
            if let hit = liveSessions.first(where: {
                $0.projectFileURL?.path == (wanted as NSString).standardizingPath
            }) {
                return hit
            }
        }
        if (rawSession?.isEmpty == false) || (rawFile?.isEmpty == false) { return nil }
        return active
    }

    /// 显式给了 session/file 但没匹配到（用于错误文案区分）。
    static func hasExplicitTarget(_ body: [String: Any]) -> Bool {
        let session = (body["session"] as? String)?.isEmpty == false
        let file = (body["file"] as? String)?.isEmpty == false
        return session || file
    }

    /// 所有打开/活动编辑器会话引用的源媒体路径集合（v0.9.43 V-15；只读、零文件访问）。
    /// 代理缓存清理据此保护在用素材的代理：包含素材池、工程 sources 与时间线片段。
    static func openedSourcePaths() -> Set<String> {
        var stores = liveSessions
        if let active, !stores.contains(where: { $0 === active }) {
            stores.append(active)
        }
        var paths = Set<String>()
        for store in stores {
            for source in store.sources {
                paths.insert(source.url.path)
            }
            for ref in store.project.sources ?? [] {
                paths.insert(ref.path)
            }
            for track in store.project.tracks {
                for clip in track.clips {
                    if let url = clip.sourceURL {
                        paths.insert(url.path)
                    }
                }
            }
        }
        return paths
    }

    struct SourceMedia: Identifiable, Equatable {
        let id: UUID
        var url: URL
        let duration: Double
        let hasVideo: Bool
        /// 视频素材分辨率（素材池徽标；音频为 nil）。
        var resolution: CGSize?
        /// 显示尺寸（应用 preferredTransform 后；竖拍素材宽高互换）与名义帧率
        /// （v0.8.90 画布采纳用）。
        var displayResolution: CGSize? = nil
        var frameRate: Double = 0
        /// 静态图素材（v0.8.90）：duration 是默认片段时长，不参与代理。
        var isStill: Bool = false
        /// 文件已被移动/删除（v0.9.9 ⑤-1）：不删引用，UI 提示 Relink。
        var isMissing: Bool = false
        /// 素材文件大小（v0.9.39 V-11）：批量重链同名消歧与校验用；旧工程可 nil。
        var fileSizeBytes: Int64? = nil
        var name: String { url.lastPathComponent }

        init(id: UUID = UUID(), url: URL, duration: Double, hasVideo: Bool,
             resolution: CGSize? = nil, displayResolution: CGSize? = nil,
             frameRate: Double = 0, isStill: Bool = false, isMissing: Bool = false,
             fileSizeBytes: Int64? = nil) {
            self.id = id
            self.url = url
            self.duration = duration
            self.hasVideo = hasVideo
            self.resolution = resolution
            self.displayResolution = displayResolution
            self.frameRate = frameRate
            self.isStill = isStill
            self.isMissing = isMissing
            self.fileSizeBytes = fileSizeBytes
        }
    }

    /// 文件大小（不存在/读不到 → nil）。
    nonisolated static func fileSize(at url: URL) -> Int64? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let number = attrs[.size] as? NSNumber else { return nil }
        return number.int64Value
    }

    /// 静态图文件判定（PNG/JPEG/HEIC/TIFF/GIF…；按 UTType）。
    nonisolated static func isImageURL(_ url: URL) -> Bool {
        guard let type = UTType(filenameExtension: url.pathExtension) else { return false }
        return type.conforms(to: .image)
    }

    /// 图片的像素尺寸（宽高，已按 EXIF 方向；读不出 → nil）。
    nonisolated static func imageSize(at url: URL) -> CGSize? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int, width > 0, height > 0 else {
            return nil
        }
        // EXIF 方向 5–8 = 旋转 90°/270°：显示尺寸宽高互换。
        let orientation = (properties[kCGImagePropertyOrientation] as? UInt32) ?? 1
        let rotated = (5...8).contains(orientation)
        return CGSize(width: rotated ? height : width, height: rotated ? width : height)
    }

    enum ExportState: Equatable {
        case idle
        case running(Double)
        case done(URL)
        case failed(String)
    }

    enum AnimationExportState: Equatable {
        case idle
        case running(Double)
        case done(URL)
        case failed(String)
    }

    @Published var project = TimelineCore.Project() {
        didSet { cachedProjectDuration = TimelineCore.projectDuration(project) }
    }
    private var cachedProjectDuration: Double = 0
    private var lastTransportMetadataUpdate: CFTimeInterval = 0
    let playbackClock = VideoPlaybackClock()
    var playhead: Double {
        get { playbackClock.time }
        set { playbackClock.update(newValue) }
    }
    private lazy var seekCoordinator = VideoSeekCoordinator(player: player) { [weak self] active in
        self?.isScrubbingProgrammatically = active
    }
    /// 关键帧复制板（v0.9.13 ⑤-1）：只在本进程内，不落盘。
    var keyframeClipboard: KeyframeCurveCore.Clipboard?
    @Published var selectedClipID: UUID?
    /// 多选（⌘ 点选累积；⇧ 区间；批量操作作用于全集）。
    @Published var multiSelection: Set<UUID> = []
    /// 贴齐开关（⌘ 按住临时反转；默认开）。
    @Published var snappingEnabled = true
    /// 导出预设：目标高度（nil=源分辨率）与仅音频。
    /// 导出预设跨会话记忆（v0.8.49 批 3）：高度/仅音频用户选过就记住。
    @Published var exportTargetHeight: Double? {
        didSet {
            let defaults = AppPrefs.defaults
            if let exportTargetHeight {
                defaults.set(exportTargetHeight, forKey: "videopro.exportHeight")
            } else {
                defaults.removeObject(forKey: "videopro.exportHeight")
            }
        }
    }
    @Published var exportAudioOnly = false {
        didSet { AppPrefs.defaults.set(exportAudioOnly, forKey: "videopro.exportAudioOnly") }
    }
    @Published var pixelsPerSecond: Double = 60
    @Published private(set) var isPlaying = false
    @Published private(set) var sources: [SourceMedia] = []
    /// 选中的导出预设名（空 = AVFoundation 默认质量；v0.8.89）。
    @Published var selectedExportPresetName: String = AppPrefs.defaults.string(
        forKey: "videopro.exportPresetName") ?? "" {
        didSet {
            AppPrefs.defaults.set(selectedExportPresetName, forKey: "videopro.exportPresetName")
        }
    }
    /// 最近一次预览合成实际使用的素材路径（代理生效时是代理路径；诊断/E2E 用）。
    @Published private(set) var lastPreviewSources: [String] = []
    /// 最近一次预览合成构建耗时（毫秒）与渲染尺寸（播放基线探针用；v0.8.89）。
    @Published private(set) var lastPreviewBuildMs: Double = 0
    @Published private(set) var lastPreviewRenderSize: CGSize = .zero
    /// 最新一次预览请求尚未应用（v0.9.32 V-02；驱动小徽标与诊断）。
    @Published private(set) var isPreviewBuilding = false
    @Published private(set) var exportState: ExportState = .idle
    /// 最近一次直接导出的诊断与校验回读（v0.9.33 V-04）。
    @Published private(set) var lastExportFailure: VideoExportDiagnosisCore.Failure?
    @Published private(set) var lastExportDestination: URL?
    @Published private(set) var lastExportVerified = false
    @Published private(set) var lastParity: VideoParityCore.Report?
    private(set) var lastExportObservation: VideoExportDiagnosisCore.Verification.Observation?
    /// 最近一次成功导出的不可变上下文（仅内存；重启后无上下文）。
    private var lastExportFingerprint: Data?
    private var lastExportPresetName: String?
    private var lastExportTargetHeight: Double?
    private var lastExportAudioOnly = false
    private var lastParityRunning = false
    /// 最近一次成功导出所用的时间线范围（nil = 全片；v0.9.46 V-18）。
    private var lastExportRange: (start: Double, end: Double)?

    private struct ExportRetryContext {
        let project: TimelineCore.Project
        let targetHeight: Double?
        let audioOnly: Bool
        let presetName: String?
        let destination: URL
        let range: (start: Double, end: Double)?
    }
    private var lastExportRetry: ExportRetryContext?
    /// 片段导出 GIF/APNG（v0.9.25 ⑤-1）的独立进度状态。
    @Published private(set) var animationExportState: AnimationExportState = .idle
    /// 片段导出 PNG/JPEG 帧序列（v0.9.26 ⑤-1）的独立进度状态。
    @Published private(set) var frameSequenceExportState: AnimationExportState = .idle
    @Published private(set) var canUndo = false
    /// 会话内导出历史（新→旧，cap 8）——对齐下载中心的产物直达体感。
    @Published private(set) var exportHistory: [URL] = []

    let player = AVPlayer()

    private var timeObserver: Any?
    private var cancellables = Set<AnyCancellable>()
    private var rebuildTask: Task<Void, Never>?
    /// 预览票据/代次（v0.9.32 V-02）：每个 await 后校验，旧结果绝不覆盖最新预览。
    private var previewState = VideoPreviewLifecycleCore.State()
    private var previewRevision: UInt64 = 0
    private var previewHoldStage: String?
    private var previewHoldContinuation: CheckedContinuation<Void, Never>?
    private var previewHoldTimeout: Task<Void, Never>?
    private var exportTask: Task<Void, Never>?
    private var animationExportTask: Task<Void, Never>?
    private var frameSequenceExportTask: Task<Void, Never>?
    /// 播放头由观察者推进时不再回写 seek（防回环）。
    private var isScrubbingProgrammatically = false
    /// 是否已把本会话交给系统「正在播放」（媒体键/控制中心）。
    private var nowPlayingActive = false
    /// 撤销快照栈（cap 50；redo 不做——剪辑场景撤销到头重做价值有限）。
    private var undoStack: [TimelineCore.Project] = []
    /// 与 undoStack 同步的素材池快照（v0.9.39 V-11：批量重链一次 undo 恢复旧引用）。
    private var sourceUndoStack: [[SourceMedia]] = []

    /// ObjC 异常现场记录器（一次）：AVFCore 拒绝参数时抛 NSException 后
    /// abort——崩溃报告只有 __cxa_throw 栈没有 reason；装全局 handler 把
    /// reason 写进 unified log（VideoPro 排障用，2026-11-10 文字烧录批次）。
    init() {
        // 后台标签里的编辑器也要能被 session/file 定向到（注册在 init，
        // 不等 onAppear——切到后台后 active 会指向别人）。
        Self.registry.add(self)
        let defaults = AppPrefs.defaults
        exportTargetHeight = defaults.object(forKey: "videopro.exportHeight") as? Double
        exportAudioOnly = defaults.bool(forKey: "videopro.exportAudioOnly")
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 1.0 / 30, preferredTimescale: 600),
            queue: .main) { [weak self] time in
                MainActor.assumeIsolated {
                    guard let self, !self.isScrubbingProgrammatically else { return }
                    self.playhead = max(0, time.seconds)
                    let now = CACurrentMediaTime()
                    if self.nowPlayingActive && now - self.lastTransportMetadataUpdate >= 0.5 {
                        self.lastTransportMetadataUpdate = now
                        NowPlayingController.shared.update(
                            owner: self.sessionID, elapsed: self.playhead,
                            duration: self.projectDuration,
                            rate: self.isPlaying ? Double(self.player.rate) : nil)
                    }
                }
            }
        player.publisher(for: \.timeControlStatus)
            .removeDuplicates()
            .sink { [weak self] status in
                self?.isPlaying = status != .paused
                self?.syncNowPlaying(playing: status != .paused)
            }
            .store(in: &cancellables)
        // 崩溃/强杀留下的未保存工程：不自动套用（可能不是用户想要的那个），
        // 由视图上的提示条让用户选恢复/丢弃。
        // v0.9.52 V-24：每会话独立键；旧版本遗留的全局 "untitled" 只在首个无己键
        // 会话里一次性迁移接管（读旧 → 写新键 → 删旧键）。
        if VideoEditorDraft.exists(for: draftSourceKey) {
            pendingDraftNotice = true
        } else if VideoEditorDraft.migrateLegacyUntitled(to: draftSourceKey) {
            pendingDraftNotice = true
        }
        // 代理集合变化（就绪/移除/清空）→ 重建预览（切代理或回退原片；导出始终用原片）。
        proxyObserver = NotificationCenter.default.addObserver(
            forName: .videoProProxyChanged, object: nil, queue: .main
        ) { [weak self] _ in
            // v0.9.19 F2：通知回调走 Task 跳主 actor。
            guard let strong = self else { return }
            Task { @MainActor in strong.rebuildPreview() }
        }
    }

    private var proxyObserver: NSObjectProtocol?

    deinit {
        rebuildTask?.cancel()
        previewHoldTimeout?.cancel()
        previewHoldContinuation?.resume()
        previewHoldContinuation = nil
        previewState.releaseAll()
        if let timeObserver {
            player.removeTimeObserver(timeObserver)
        }
        if let proxyObserver {
            NotificationCenter.default.removeObserver(proxyObserver)
        }
        let owner = sessionID
        Task { @MainActor in NowPlayingController.shared.end(owner: owner) }
    }

    var projectDuration: Double { cachedProjectDuration }

    /// 当前生效的选择集（多选非空用多选，否则单选）。
    var effectiveSelection: [UUID] {
        multiSelection.isEmpty
            ? (selectedClipID.map { [$0] } ?? [])
            : Array(multiSelection)
    }

    /// 时间线点击选择：plain=单选清多选；⌘=翻转该项；⇧=区间扩展。
    func select(clipID: UUID, additive: Bool = false, range: Bool = false) {
        if additive {
            if multiSelection.contains(clipID) {
                multiSelection.remove(clipID)
            } else {
                multiSelection.insert(clipID)
            }
            selectedClipID = clipID
        } else if range, let anchor = selectedClipID {
            multiSelection = Set(TimelineCore.clipIDs(in: project,
                                                      between: anchor, and: clipID))
        } else {
            multiSelection = []
            selectedClipID = clipID
        }
    }

    func clearSelection() {
        selectedClipID = nil
        multiSelection = []
    }

    /// 拖移落点的贴齐换算（⌘ 按住 = 临时关闭；视图传 modifierFlags）。
    func snappedTime(_ time: Double, movingClipID: UUID?, commandDown: Bool) -> Double {
        let enabled = commandDown ? !snappingEnabled : snappingEnabled
        guard enabled else { return max(0, time) }
        return TimelineCore.snapped(time: max(0, time), movingClipID: movingClipID,
                                    project: project, playhead: playhead,
                                    tolerance: 8 / pixelsPerSecond)
    }

    /// 播放头是否压在某个片段上（决定"分割"是否可用）。
    var playheadOverlapsClip: Bool {
        project.tracks.contains { track in
            track.clips.contains { playhead > $0.start + 0.1 && playhead < $0.end - 0.1 }
        }
    }

    /// 视频轨上某片段是否存在后邻（转场按钮的可用性）。
    func hasSuccessor(of clipID: UUID) -> Bool {
        guard let (track, clip) = TimelineCore.clip(project, withID: clipID),
              track.kind == .video else { return false }
        return track.clips.contains { $0.start > clip.start + 1e-6 }
    }

    /// 同轨后邻片段（转场的右片段）。
    func successor(of clipID: UUID) -> TimelineCore.Clip? {
        guard let (track, clip) = TimelineCore.clip(project, withID: clipID),
              track.kind == .video else { return nil }
        return track.clips.filter { $0.start > clip.start + 1e-6 }.min { $0.start < $1.start }
    }

    /// 转场类型（v0.8.90）：`clipID` = **进入**它的片段；dissolve = 清除类型。
    func setTransitionType(of clipID: UUID, type: TimelineCore.TransitionType) {
        guard let next = TimelineCore.setIncomingTransition(project, clipID: clipID,
                                                            type: type == .dissolve ? nil : type) else { return }
        commit(next)
    }

    /// 智能剪辑（v0.9.3 件 5-1）：对 clipID 依次删除多个区间（内部按
    /// 右→左处理），整次操作只占**一个 undo 步**。返回 (删除段数, 节省秒数)；
    /// 没有可删区间返回 nil（调用方报错，不静默）。
    @discardableResult
    func smartCut(clipID: UUID, deletions: [ClosedRange<Double>]) -> (cuts: Int, saved: Double)? {
        guard TimelineCore.clip(project, withID: clipID) != nil else { return nil }
        let ranges = deletions
            .filter { $0.upperBound - $0.lowerBound > 0 }
            .sorted { $0.lowerBound > $1.lowerBound }
        var updated = project
        var cuts = 0
        var saved = 0.0
        for range in ranges {
            guard let next = TimelineCore.smartCutDelete(updated, clipID: clipID, range: range) else {
                continue
            }
            updated = next
            cuts += 1
            saved += range.upperBound - range.lowerBound
        }
        guard cuts > 0 else { return nil }
        commit(updated)
        return (cuts, saved)
    }

    var selectedClip: (TimelineCore.Track, TimelineCore.Clip)? {
        guard let selectedClipID else { return nil }
        return TimelineCore.clip(project, withID: selectedClipID)
    }

    // MARK: - 编辑提交（失败 = 保持原状 + 合成不重构）

    func commit(_ newProject: TimelineCore.Project?) {
        guard let newProject else { return }
        pushUndo()
        project = newProject
        selectedClipID = selectedClipID.flatMap { id in
            TimelineCore.clip(project, withID: id) != nil ? id : nil
        }
        rebuildPreview()
        scheduleDraftSave()
    }

    /// 只改工程元数据（当前用于时间线导出范围）：入 undo、落草稿，但**不重建预览合成**
    /// ——范围不改变合成输入，避免一次标记触发整段预览重算/闪动。
    private func commitMetadata(_ newProject: TimelineCore.Project) {
        guard newProject != project else { return }
        pushUndo()
        project = newProject
        scheduleDraftSave()
    }

    // MARK: - 时间线导出范围（v0.9.46 V-18）

    /// 当前工程有效范围（两端齐备且合法）；nil = 全片。
    var effectiveRange: (start: Double, end: Double)? {
        TimelineCore.projectRange(project)
    }

    @discardableResult
    func markInAtPlayhead(at explicitAt: Double? = nil)
        -> Result<TimelineRangeCore.RangeEdit, TimelineRangeCore.RangeError> {
        let result = TimelineRangeCore.markIn(currentStart: project.rangeStart,
                                              currentEnd: project.rangeEnd,
                                              at: explicitAt ?? playhead,
                                              duration: projectDuration)
        guard case .success(let edit) = result else { return result }
        var updated = project
        updated.rangeStart = edit.start
        updated.rangeEnd = edit.end
        commitMetadata(updated)
        return .success(edit)
    }

    @discardableResult
    func markOutAtPlayhead(at explicitAt: Double? = nil)
        -> Result<TimelineRangeCore.RangeEdit, TimelineRangeCore.RangeError> {
        let result = TimelineRangeCore.markOut(currentStart: project.rangeStart,
                                               currentEnd: project.rangeEnd,
                                               at: explicitAt ?? playhead,
                                               duration: projectDuration)
        guard case .success(let edit) = result else { return result }
        var updated = project
        updated.rangeStart = edit.start
        updated.rangeEnd = edit.end
        commitMetadata(updated)
        return .success(edit)
    }

    @discardableResult
    func setRange(start: Double, end: Double)
        -> Result<(start: Double, end: Double), TimelineRangeCore.RangeError> {
        let result = TimelineRangeCore.validate(start: start, end: end, duration: projectDuration)
        guard case .success(let range) = result else { return result }
        commitMetadata(TimelineCore.withRange(project, start: range.start, end: range.end))
        return .success(range)
    }

    func clearRange() {
        commitMetadata(TimelineCore.clearingRange(project))
    }

    /// 状态/诊断用范围摘要（含待配对端点与上次导出/重试范围）。
    func rangeSummary() -> [String: Any] {
        var out: [String: Any] = [
            "in": project.rangeStart ?? NSNull(),
            "out": project.rangeEnd ?? NSNull(),
            "effective": NSNull(),
            "duration": projectDuration,
            "exportDuration": projectDuration,
            "lastRange": NSNull(),
            "retryRange": NSNull(),
        ]
        if let range = effectiveRange {
            out["effective"] = ["start": range.start, "end": range.end]
            out["exportDuration"] = range.end - range.start
        }
        if let last = lastExportRange {
            out["lastRange"] = ["start": last.start, "end": last.end]
        }
        if let retry = lastExportRetry?.range {
            out["retryRange"] = ["start": retry.start, "end": retry.end]
        }
        if project.rangeStart != nil || project.rangeEnd != nil, effectiveRange == nil {
            out["invalid"] = true
        }
        return out
    }

    // MARK: - 草稿（崩溃恢复）

    /// 编辑后 3s 防抖写草稿（崩溃/强杀后可恢复）。
    func scheduleDraftSave() {
        draftTask?.cancel()
        // 有待决策的草稿时不要写——否则打开工程后第一次 commit 就把
        // 崩溃前的草稿覆盖成刚载入的内容，恢复入口等于失效。
        guard !pendingDraftNotice else { return }
        draftTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard let self, !Task.isCancelled else { return }
            let key = self.draftSourceKey
            guard VideoEditorDraft.save(self.project, for: key) else { return }
            VideoDraftLibrary.note(sourceKey: key, title: self.project.title,
                                   projectPath: self.projectFileURL?.path)
        }
    }

    /// 恢复草稿（恢复后草稿即被消费——后续编辑会重新生成）。
    @discardableResult
    func restoreDraft() -> Bool {
        guard let saved = VideoEditorDraft.load(for: draftSourceKey) else { return false }
        player.pause()
        project = saved
        selectedClipID = nil
        multiSelection = []
        undoStack = []
        sourceUndoStack = []
        canUndo = false
        setPlayhead(0)
        rebuildPreview()
        VideoEditorDraft.remove(for: draftSourceKey)
        VideoDraftLibrary.forget(sourceKey: draftSourceKey)
        pendingDraftNotice = false
        return true
    }

    /// 丢弃草稿。
    func discardDraft() {
        VideoEditorDraft.remove(for: draftSourceKey)
        VideoDraftLibrary.forget(sourceKey: draftSourceKey)
        pendingDraftNotice = false
    }

    /// 从草稿清单载入一条草稿（v0.9.52 V-24）：只设内存工程，不写工程文件；
    /// 默认以未命名载入（`projectFileURL = nil`），后续保存需用户显式选路径，
    /// 避免误覆盖别的工程。返回 false = 文件缺失/损坏（当前工程不变）。
    @discardableResult
    func loadDraftFromLibrary(keyHash: String) -> Bool {
        guard let loaded = VideoDraftLibrary.loadProject(keyHash: keyHash) else { return false }
        player.pause()
        loadProjectSnapshot(loaded)
        noteProjectFile(nil)
        VideoEditorDraft.remove(for: draftSourceKey)
        VideoDraftLibrary.forget(sourceKey: draftSourceKey)
        pendingDraftNotice = false
        VideoDraftLibrary.note(sourceKey: draftSourceKey, title: loaded.title, projectPath: nil)
        return true
    }

    private func pushUndo() {
        guard TimelineCore.shouldPushUndo(undoStack, project) else { return }
        undoStack.append(project)
        sourceUndoStack.append(sources)
        if undoStack.count > 50 {
            undoStack.removeFirst()
            if sourceUndoStack.count > 50 { sourceUndoStack.removeFirst() }
        }
        canUndo = true
    }

    func undo() {
        guard let previous = undoStack.popLast() else { return }
        project = previous
        if let previousSources = sourceUndoStack.popLast() { sources = previousSources }
        selectedClipID = selectedClipID.flatMap { id in
            TimelineCore.clip(project, withID: id) != nil ? id : nil
        }
        canUndo = !undoStack.isEmpty
        rebuildPreview()
    }

    // MARK: - 片段效果

    func setSpeed(of clipID: UUID, _ speed: Double) {
        commit(TimelineCore.setSpeed(project, clipID: clipID, speed: speed))
    }

    // MARK: - 定格 · 倒放（v0.8.90）

    /// 定格：把 `time`（缺省播放头）处的画布原分辨率帧存成 PNG，切开所在片段插入
    /// 静帧片段，同轨后续片段后移。返回定格片段 id；时刻不在可切位置 → nil。
    func freezeFrame(at time: Double? = nil, duration: Double = 1) async -> UUID? {
        let at = max(0, time ?? playhead)
        guard let (data, _) = try? await Self.frameImage(project: project, at: at, fullResolution: true),
              duration >= TimelineCore.minClipDuration else { return nil }
        let directory = StorageRoot.directory.appendingPathComponent("VideoProStills", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("freeze-\(UUID().uuidString).png")
        guard (try? data.write(to: url, options: .atomic)) != nil,
              let (next, clipID) = TimelineCore.freezeFrame(in: project, at: at, duration: duration,
                                                            imageURL: url) else { return nil }
        commit(next)
        return clipID
    }

    /// 倒放：产物替换片段源（ProRes、无音轨 → 音量归零），时长/位置/关键帧不变。
    func reverseClip(_ id: UUID) async throws {
        guard let (track, clip) = TimelineCore.clip(project, withID: id),
              let source = clip.sourceURL, !clip.still else {
            throw VideoReverse.Failure.setup("only video clips with a source can be reversed")
        }
        let reversed = try await VideoReverse.reverse(url: source)
        var updated = clip
        updated.sourceURL = reversed
        updated.sourceStart = 0
        updated.speed = 1
        updated.speedRampTo = nil
        updated.volume = 0
        updated.label = clip.label + " (reversed)"
        updated.reversed = true
        guard let next = TimelineCore.upsertClip(project, trackID: track.id, clip: updated) else {
            throw VideoReverse.Failure.setup("reversed clip rejected")
        }
        commit(next)
    }

    // MARK: - 构图（v0.8.90）

    func setFit(of clipID: UUID, fit: TimelineCore.FitMode) {
        guard let next = TimelineCore.updateClip(in: project, clipID: clipID, { $0.fit = fit }) else { return }
        commit(next)
    }

    func setFlip(of clipID: UUID, horizontal: Bool?, vertical: Bool?) {
        guard horizontal != nil || vertical != nil else { return }
        guard let next = TimelineCore.updateClip(in: project, clipID: clipID, { clip in
            if let horizontal { clip.flipH = horizontal }
            if let vertical { clip.flipV = vertical }
        }) else { return }
        commit(next)
    }

    func setBlend(of clipID: UUID, blend: TimelineCore.BlendMode) {
        guard let next = TimelineCore.updateClip(in: project, clipID: clipID, {
            $0.blend = blend == .normal ? nil : blend
        }) else { return }
        commit(next)
    }

    func setCrop(of clipID: UUID, crop: TimelineCore.CropEdges?) {
        // 对边之和 ≥ 0.5 会把画面裁没：拒绝而不是算出一个负宽度的区域。
        guard crop == nil || crop!.isValid else { return }
        guard let next = TimelineCore.updateClip(in: project, clipID: clipID, { $0.crop = crop }) else { return }
        commit(next)
    }

    /// 工程画布（v0.8.90）：nil = 自动（按首段素材）。改画布**不缩放片段**——
    /// 片段按 fit 等比适配进新画幅（留边区域铺画布背景色）。
    func setCanvas(_ canvas: TimelineCore.Canvas?) {
        var updated = project
        updated.canvas = canvas
        commit(updated)
    }

    /// 自动画布的"当前生效值"（UI 用）：首个视频片段素材的显示画幅；取不到 →
    /// 1080p30。改帧率/背景色时先以它为底，再把画布钉住。
    var effectiveCanvas: TimelineCore.Canvas {
        if let canvas = project.canvas { return canvas }
        let firstVideo = project.tracks.first(where: { $0.kind == .video })?
            .clips.min { $0.start < $1.start }
        let source = firstVideo.flatMap { clip in sources.first { $0.url == clip.sourceURL } }
        if let size = source?.displayResolution ?? source?.resolution,
           size.width > 0, size.height > 0,
           let canvas = TimelineCore.Canvas.adopted(width: Int(size.width.rounded()),
                                                    height: Int(size.height.rounded()),
                                                    frameRate: source?.frameRate ?? 0) {
            return canvas
        }
        return .hd1080
    }

    func setFrameRate(_ rate: Int) {
        var canvas = effectiveCanvas
        canvas.frameRate = rate
        setCanvas(canvas.clamped())
    }

    func setCanvasBackground(_ hex: String?) {
        var canvas = effectiveCanvas
        canvas.background = hex
        setCanvas(canvas.clamped())
    }

    /// 换画幅预设：保留当前帧率与背景色（只改尺寸）。
    func setCanvasPreset(_ preset: TimelineCore.Canvas) {
        var canvas = preset
        canvas.frameRate = effectiveCanvas.frameRate
        canvas.background = effectiveCanvas.background
        setCanvas(canvas.clamped())
    }

    func setAudioEffects(of clipID: UUID, volume: Double? = nil,
                         fadeIn: Double? = nil, fadeOut: Double? = nil) {
        commit(TimelineCore.setAudioEffects(project, clipID: clipID,
                                            volume: volume, fadeIn: fadeIn, fadeOut: fadeOut))
    }

    /// 转场：选中片段与它的后邻之间设置/移除交叉溶解。
    func toggleCrossDissolve(after clipID: UUID) {
        let existing = TimelineCore.crossDissolve(after: clipID, in: project)
        let right = project.tracks
            .first { $0.kind == .video }?.clips
            .filter { $0.start > (TimelineCore.clip(project, withID: clipID)?.1.start ?? 0) + 1e-6 }
            .min { $0.start < $1.start }?.id
        guard let right else { return }
        commit(TimelineCore.setCrossDissolve(project, leftID: clipID, rightID: right,
                                             overlap: existing > 0 ? 0 : 0.8))
    }

    /// 改转场时长（v0.9.6 件 ⑤）：保留右侧片段类型，一次 commit/undo。
    /// 0.1s…2s，且不超过两侧片段各自一半；没有转场时忽略。
    func setTransitionDuration(after clipID: UUID, duration: Double) {
        guard let (track, left) = TimelineCore.clip(project, withID: clipID),
              let right = track.clips
                  .filter({ $0.start > left.start + 1e-6 })
                  .min(by: { $0.start < $1.start }) else { return }
        guard left.end > right.start + 1e-6 else { return }
        let clamped = TimelineCore.clampedTransitionDuration(duration, left: left, right: right)
        commit(TimelineCore.setCrossDissolve(project, leftID: left.id, rightID: right.id,
                                             overlap: clamped))
    }

    /// 音量包络：以播放头在片段内的进度落点新增/更新；删点按 offset 最近。
    func addEnvelopePoint(on clipID: UUID) {
        guard let (_, clip) = TimelineCore.clip(project, withID: clipID),
              playhead > clip.start, playhead < clip.end else { return }
        let offset = (playhead - clip.start) / clip.duration
        var points = TimelineCore.clip(project, withID: clipID)?.1.volumeEnvelope ?? []
        points.append(TimelineCore.VolumePoint(offset: offset, volume: 1))
        commit(TimelineCore.setVolumeEnvelope(project, clipID: clipID, points: points))
    }

    func updateEnvelopePoint(on clipID: UUID, index: Int, volume: Double) {
        guard let (_, clip) = TimelineCore.clip(project, withID: clipID),
              clip.volumeEnvelope.indices.contains(index) else { return }
        var points = clip.volumeEnvelope
        points[index].volume = volume
        commit(TimelineCore.setVolumeEnvelope(project, clipID: clipID, points: points))
    }

    func removeEnvelopePoint(on clipID: UUID, index: Int) {
        guard let (_, clip) = TimelineCore.clip(project, withID: clipID),
              clip.volumeEnvelope.indices.contains(index) else { return }
        var points = clip.volumeEnvelope
        points.remove(at: index)
        commit(TimelineCore.setVolumeEnvelope(project, clipID: clipID, points: points))
    }

    func clearEnvelope(on clipID: UUID) {
        commit(TimelineCore.setVolumeEnvelope(project, clipID: clipID, points: []))
    }

    // MARK: - 关键帧（v0.8.89）

    /// 检查器当前编辑的属性（时间线关键帧轨高亮同一属性；跨片段保留）。
    @Published var keyframeProperty: TimelineCore.Keyframe.Property = .opacity

    /// 在 time（缺省 = 播放头）处新增/更新关键帧：同属性同时间覆盖，未显式
    /// 给 easing 时沿用既有帧的缓动。
    func setKeyframe(on clipID: UUID, property: TimelineCore.Keyframe.Property,
                     value: Double, easing: TimelineCore.Keyframe.Easing? = nil,
                     at time: Double? = nil) {
        guard let (_, clip) = TimelineCore.clip(project, withID: clipID) else { return }
        let offset = max(0, min(clip.duration, (time ?? playhead) - clip.start))
        let existing = clip.keyframes?.first {
            $0.property == property && abs($0.time - offset) < 1e-4
        }
        commit(TimelineCore.setKeyframe(project, clipID: clipID, keyframe: .init(
            id: existing?.id ?? UUID(), time: offset, property: property,
            value: property.clamped(value),
            easing: easing ?? existing?.easing ?? .linear)))
    }

    /// 播放头处有该属性的关键帧 = 删除；没有 = 以当前求值新增。
    func toggleKeyframeAtPlayhead(on clipID: UUID,
                                  property: TimelineCore.Keyframe.Property) {
        guard let (_, clip) = TimelineCore.clip(project, withID: clipID),
              playhead >= clip.start, playhead <= clip.end else { return }
        let offset = playhead - clip.start
        if let existing = clip.keyframes?.first(where: {
            $0.property == property && abs($0.time - offset) < 1e-4
        }) {
            removeKeyframe(on: clipID, keyframeID: existing.id)
        } else {
            setKeyframe(on: clipID, property: property,
                        value: clip.keyedValue(property, at: offset))
        }
    }

    /// 播放头处该属性的关键帧（检查器菱形亮/灭）。
    func keyframeAtPlayhead(on clipID: UUID,
                            property: TimelineCore.Keyframe.Property) -> TimelineCore.Keyframe? {
        guard let (_, clip) = TimelineCore.clip(project, withID: clipID),
              playhead >= clip.start, playhead <= clip.end else { return nil }
        let offset = playhead - clip.start
        return clip.keyframes?.first {
            $0.property == property && abs($0.time - offset) < 1e-4
        }
    }

    /// 改某帧的缓动（检查器菜单）。
    func setKeyframeEasing(on clipID: UUID, keyframeID: UUID,
                           easing: TimelineCore.Keyframe.Easing) {
        guard let (_, clip) = TimelineCore.clip(project, withID: clipID),
              var frame = clip.keyframes?.first(where: { $0.id == keyframeID }) else { return }
        frame.easing = easing
        commit(TimelineCore.setKeyframe(project, clipID: clipID, keyframe: frame))
    }

    /// 移动关键帧（拖拽）：钳到片段内；落到同属性另一帧上 = 合并覆盖。
    func moveKeyframe(on clipID: UUID, keyframeID: UUID, to time: Double) {
        guard let (_, clip) = TimelineCore.clip(project, withID: clipID),
              var frame = clip.keyframes?.first(where: { $0.id == keyframeID }) else { return }
        frame.time = max(0, min(clip.duration, time))
        commit(TimelineCore.setKeyframe(project, clipID: clipID, keyframe: frame))
    }

    func removeKeyframe(on clipID: UUID, keyframeID: UUID) {
        commit(TimelineCore.removeKeyframe(project, clipID: clipID, keyframeID: keyframeID))
    }

    /// 删该属性的全部关键帧。
    func removeKeyframes(on clipID: UUID, property: TimelineCore.Keyframe.Property) {
        guard let (track, clip) = TimelineCore.clip(project, withID: clipID),
              clip.keyframes?.contains(where: { $0.property == property }) == true else { return }
        var updated = clip
        let kept = (clip.keyframes ?? []).filter { $0.property != property }
        updated.keyframes = kept.isEmpty ? nil : kept
        commit(TimelineCore.upsertClip(project, trackID: track.id, clip: updated))
    }

    func clearKeyframes(on clipID: UUID) {
        guard let (track, clip) = TimelineCore.clip(project, withID: clipID),
              let frames = clip.keyframes, !frames.isEmpty else { return }
        var updated = clip
        updated.keyframes = nil
        commit(TimelineCore.upsertClip(project, trackID: track.id, clip: updated))
    }

    /// 复制/粘贴一条属性曲线（v0.9.13 ⑤-1）；整次粘贴一个 undo。
    @discardableResult
    func copyKeyframeCurve(on clipID: UUID,
                           property: TimelineCore.Keyframe.Property) -> Int {
        guard let (_, clip) = TimelineCore.clip(project, withID: clipID),
              let clipboard = KeyframeCurveCore.clipboard(
                from: clip.keyframes ?? [], property: property) else { return 0 }
        keyframeClipboard = clipboard
        return clipboard.points.count
    }

    @discardableResult
    func pasteKeyframeCurve(on clipID: UUID, at time: Double) -> Int {
        guard let clipboard = keyframeClipboard,
              let (track, clip) = TimelineCore.clip(project, withID: clipID) else { return 0 }
        let start = max(0, min(clip.duration, time))
        let pasted = KeyframeCurveCore.pasted(
            clipboard, at: start,
            into: (clip.keyframes ?? []).filter { $0.property != clipboard.property })
        var updated = clip
        updated.keyframes = pasted.isEmpty ? nil : pasted
        guard let next = TimelineCore.upsertClip(project, trackID: track.id, clip: updated) else {
            return 0
        }
        commit(next)
        return clipboard.points.count
    }

    // MARK: - 调色（v0.8.89）

    /// 整组写入调色（nil/中性 = 清除）。所有滑杆/预设/LUT 都收口到这里。
    func setColorGrade(_ grade: TimelineCore.ColorGrade?, on clipID: UUID) {
        commit(TimelineCore.setColorGrade(project, clipID: clipID, grade: grade))
    }

    // MARK: - 自定义调色 Look（v0.9.47 V-19）

    @discardableResult
    func saveColorLook(name: String, from clipID: UUID) -> Result<TimelineCore.ColorLook, TimelineCore.ColorLookCore.Failure> {
        guard let (_, clip) = TimelineCore.clip(project, withID: clipID) else {
            return .failure(.clipNotFound)
        }
        let grade = clip.colorGrade ?? TimelineCore.ColorGrade()
        switch TimelineCore.ColorLookCore.save(project: project, name: name, grade: grade) {
        case .failure(let failure):
            return .failure(failure)
        case .success(let (updated, look)):
            commit(updated)
            return .success(look)
        }
    }

    /// 批量套用 Look（v0.9.49 V-21）：一次 commit = 一步 undo；无变化不提交。
    @discardableResult
    func applyColorLookBatch(_ id: UUID, clipIDs: [UUID]? = nil) -> Result<ColorLookBatchCore.Outcome, ColorLookBatchCore.Failure> {
        let targets = clipIDs ?? effectiveSelection
        switch ColorLookBatchCore.apply(project: project, lookID: id, targetIDs: targets) {
        case .failure(let failure):
            return .failure(failure)
        case .success(let outcome):
            if outcome.changed > 0 {
                commit(outcome.project)
            }
            return .success(outcome)
        }
    }

    @discardableResult
    func applyColorLook(_ id: UUID, on clipID: UUID) -> TimelineCore.ColorLookCore.Failure? {
        switch TimelineCore.ColorLookCore.apply(project: project, lookID: id, clipID: clipID) {
        case .failure(let failure): return failure
        case .success(let updated):
            commit(updated)
            return nil
        }
    }

    @discardableResult
    func renameColorLook(_ id: UUID, newName: String) -> TimelineCore.ColorLookCore.Failure? {
        switch TimelineCore.ColorLookCore.rename(project: project, id: id, newName: newName) {
        case .failure(let failure): return failure
        case .success(let updated):
            commit(updated)
            return nil
        }
    }

    @discardableResult
    func removeColorLook(_ id: UUID) -> TimelineCore.ColorLookCore.Failure? {
        switch TimelineCore.ColorLookCore.remove(project: project, id: id) {
        case .failure(let failure): return failure
        case .success(let updated):
            commit(updated)
            return nil
        }
    }

    /// 全局 Look 库直接套用 grade（v0.9.50 V-22）：与工程内批量 Look 同语义，一步 undo。
    @discardableResult
    func applyGlobalColorLookGrade(_ grade: TimelineCore.ColorGrade, clipIDs: [UUID]? = nil)
        -> Result<ColorLookBatchCore.Outcome, VideoLookLibraryCore.Failure> {
        let targets = clipIDs ?? effectiveSelection
        switch ColorLookBatchCore.apply(project: project, grade: grade, targetIDs: targets) {
        case .failure(let failure):
            switch failure {
            case .lookNotFound: return .failure(.lookNotFound)
            case .clipNotFound: return .failure(.invalidInput)
            case .noTargets, .noEligibleTargets: return .failure(.invalidInput)
            }
        case .success(let outcome):
            if outcome.changed > 0 { commit(outcome.project) }
            return .success(outcome)
        }
    }

    /// 把全局 Look 复制为当前工程 Look（v0.9.50 V-22）：新 ID、唯一名、遵守 50 条上限。
    @discardableResult
    func copyGlobalColorLookToProject(_ look: TimelineCore.ColorLook) -> Result<TimelineCore.ColorLook, VideoLookLibraryCore.Failure> {
        switch VideoLookLibraryCore.copyToProject(look, project: project) {
        case .failure(let failure): return .failure(failure)
        case .success(let pair):
            commit(pair.project)
            return .success(pair.look)
        }
    }

    // MARK: - 绿幕（v0.9.5 件 5-1）

    /// 整组写入绿幕参数（nil / enabled=false = 关闭）。
    func setChromaKey(_ key: TimelineCore.ChromaKey?, on clipID: UUID) {
        commit(TimelineCore.setChromaKey(project, clipID: clipID, key: key))
    }

    /// 滑杆拖动中的实时预览（不进撤销栈；松手用 finishColorDrag）。
    func previewChromaKey(_ key: TimelineCore.ChromaKey?, on clipID: UUID) {
        guard let next = TimelineCore.setChromaKey(project, clipID: clipID, key: key) else { return }
        project = next
        selectedClipID = selectedClipID.flatMap { id in
            TimelineCore.clip(project, withID: id) != nil ? id : nil
        }
        scheduleInteractionPreview()
    }

    /// 写单个分量（滑杆）；自动标成"自定义"预设。
    func slideColorGrade(_ keyPath: WritableKeyPath<TimelineCore.ColorGrade, Double>,
                         to value: Double, on clipID: UUID) {
        guard let (_, clip) = TimelineCore.clip(project, withID: clipID) else { return }
        var grade = clip.colorGrade ?? TimelineCore.ColorGrade()
        grade.slide(keyPath, to: value)
        setColorGrade(grade, on: clipID)
    }

    /// 套内置滤镜（预设值写进滑杆并记名；LUT 不动）。`.none` = 清回中性。
    func applyColorPreset(_ preset: TimelineCore.ColorPreset, on clipID: UUID) {
        guard let (_, clip) = TimelineCore.clip(project, withID: clipID) else { return }
        if preset == .none {
            var grade = clip.colorGrade ?? TimelineCore.ColorGrade()
            let p = TimelineCore.ColorPreset.none.parameters()
            grade.exposure = p.exposure; grade.contrast = p.contrast; grade.saturation = p.saturation
            grade.warmth = p.warmth; grade.tint = p.tint; grade.highlights = p.highlights
            grade.shadows = p.shadows; grade.sharpen = p.sharpen; grade.vignette = p.vignette
            grade.preset = .none
            setColorGrade(grade, on: clipID)
            return
        }
        setColorGrade(TimelineCore.ColorGrade.applying(preset: preset, to: clip.colorGrade), on: clipID)
    }

    /// 调色滑杆拖动中的**实时预览**：不进撤销栈（松手由 finishColorDrag 落一步）。
    func previewColorGrade(_ grade: TimelineCore.ColorGrade?, on clipID: UUID) {
        guard let next = TimelineCore.setColorGrade(project, clipID: clipID, grade: grade) else { return }
        project = next
        selectedClipID = selectedClipID.flatMap { id in
            TimelineCore.clip(project, withID: id) != nil ? id : nil
        }
        scheduleInteractionPreview()
    }

    /// 调色滑杆松手：把拖拽前的快照压栈（一次撤销回到拖拽前），并落草稿。
    func finishColorDrag(baseline: TimelineCore.Project?) {
        finishContinuousEdit(baseline: baseline)
    }

    /// 连续拖动（调色滑杆/标题位置）松手：一步撤销回到拖拽前。
    func finishContinuousEdit(baseline: TimelineCore.Project?) {
        if interactionPreviewTask != nil { rebuildPreview() }
        guard let baseline, baseline != project else { return }
        undoStack.append(baseline)
        sourceUndoStack.append(sources)
        if undoStack.count > 50 {
            undoStack.removeFirst()
            if sourceUndoStack.count > 50 { sourceUndoStack.removeFirst() }
        }
        canUndo = true
        scheduleDraftSave()
    }

    // MARK: - 标记/章节与精剪（v0.8.89）

    /// 在播放头加标记（名字缺省自动编号）。
    @discardableResult
    func addMarkerAtPlayhead(name: String? = nil) -> TimelineCore.Marker? {
        let before = Set(project.markers.map(\.id))
        commit(TimelineCore.addMarker(project, at: playhead, name: name))
        return project.markers.first { !before.contains($0.id) }
    }

    func removeMarker(_ id: UUID) {
        commit(TimelineCore.removeMarker(project, id: id))
    }

    func renameMarker(_ id: UUID, name: String) {
        commit(TimelineCore.renameMarker(project, id: id, name: name))
    }

    /// 导出章节（YouTube 风格 "MM:SS 名称"）。返回条数（0 = 没有标记）。
    @discardableResult
    func exportChapters(to url: URL) -> Int {
        guard !project.markers.isEmpty else { return 0 }
        let text = TimelineCore.chaptersText(project)
        try? text.write(to: url, atomically: true, encoding: .utf8)
        return project.markers.count
    }

    /// 删除片段并让同轨后续片段前移（不留空档）。
    func rippleDelete(_ clipID: UUID) {
        commit(TimelineCore.rippleDelete(project, clipID: clipID))
    }

    /// 尾部裁切 + 后续同轨片段跟随。
    func rippleTrim(_ clipID: UUID, newDuration: Double) {
        commit(TimelineCore.rippleTrim(project, clipID: clipID, newDuration: newDuration))
    }

    /// 两段之间移动剪辑点（roll）。
    func rollEditPoint(leftID: UUID, delta: Double) {
        commit(TimelineCore.rollEditPoint(project, leftID: leftID, delta: delta))
    }

    /// 只改源内入点（slip）；上界按素材时长现算。
    func slip(_ clipID: UUID, delta: Double, maxSourceStart: Double? = nil) {
        commit(TimelineCore.slip(project, clipID: clipID, delta: delta,
                                 maxSourceStart: maxSourceStart))
    }

    // MARK: - 音频归一化 / 闪避 / 速度曲线（v0.8.89）

    func setNormalize(_ targetDBFS: Double?, on clipID: UUID) {
        commit(TimelineCore.setNormalize(project, clipID: clipID, targetDBFS: targetDBFS))
    }

    func setDucking(_ ducking: TimelineCore.Clip.Ducking?, on clipID: UUID) {
        commit(TimelineCore.setDucking(project, clipID: clipID, ducking: ducking))
    }

    /// 音频处理链（v0.9.19 ⑤-1）：EQ/压缩/限制（只影响导出）。
    func setAudioFX(_ fx: AudioFXSettings?, on clipID: UUID) {
        guard let next = TimelineCore.updateClip(in: project, clipID: clipID, { clip in
            clip.audioFX = fx?.normalized()
        }) else { return }
        commit(next)
    }

    func setSpeedRamp(_ to: Double?, on clipID: UUID) {
        commit(TimelineCore.setSpeedRamp(project, clipID: clipID, to: to))
    }

    // MARK: - 标题样式（v0.8.89）

    /// 写入标题样式（nil = 恢复默认 legacy 观感）。
    func setTitleStyle(_ style: TimelineCore.TitleStyle?, on clipID: UUID) {
        guard let (track, clip) = TimelineCore.clip(project, withID: clipID) else { return }
        var updated = clip
        updated.titleStyle = style?.clamped()
        commit(TimelineCore.upsertClip(project, trackID: track.id, clip: updated))
    }

    /// 拖动位置时的实时预览（不进撤销栈；松手用 finishContinuousEdit 落一步）。
    func previewTitleStyle(_ style: TimelineCore.TitleStyle?, on clipID: UUID) {
        guard let (track, clip) = TimelineCore.clip(project, withID: clipID) else { return }
        var updated = clip
        updated.titleStyle = style?.clamped()
        guard let next = TimelineCore.upsertClip(project, trackID: track.id, clip: updated) else { return }
        project = next
        scheduleInteractionPreview()
    }

    /// 把一条字幕的样式应用到整轨（v0.9.8 件 ⑤-1）：一次 commit = 一步 undo。
    /// 返回被覆盖的条数；源/目标不合法时为 nil。
    @discardableResult
    func applySubtitleStyleToTrack(from clipID: UUID, trackID: UUID) -> Int? {
        guard let result = VideoSubtitleStyleCore.apply(from: clipID,
                                                        trackID: trackID,
                                                        in: project) else { return nil }
        commit(result.project)
        return result.count
    }

    /// 套标题预设（下三分之一/字幕/标题/竖屏封面）。
    func applyTitlePreset(_ preset: TimelineCore.TitlePreset, on clipID: UUID) {
        guard let (_, clip) = TimelineCore.clip(project, withID: clipID) else { return }
        setTitleStyle(TimelineCore.TitleStyle.applying(preset: preset, to: clip.titleStyle),
                      on: clipID)
    }

    /// 当前可套 LUT 的片段（视频轨上带源文件的视频/图片，不含文字片段）。
    var allVideoClipIDs: [UUID] {
        project.tracks.filter { $0.kind == .video }
            .flatMap(\.clips)
            .filter { $0.sourceURL != nil }
            .map(\.id)
    }

    /// 把片段当前完整调色（滑杆/预设/已有 LUT 混合）烘焙导出为 .cube
    /// （v0.9.28 ⑤-1）。全中性拒绝；不改片段原调色；目标已存在先写 .bak。
    @discardableResult
    func exportLUT(clipID: UUID, to url: URL, dimension: Int = 17,
                   title: String? = nil) throws -> [String: Any] {
        guard let (_, clip) = TimelineCore.clip(project, withID: clipID) else {
            throw LUTExportError.clipNotFound
        }
        guard let grade = clip.colorGrade,
              TimelineCore.ColorGrade.normalize(grade) != nil else {
            throw LUTExportError.neutralGrade
        }
        var existing: TimelineCore.ColorLUT?
        if !grade.lutPath.isEmpty {
            do {
                existing = try ColorGrading.loadLUT(path: grade.lutPath)
            } catch {
                throw LUTExportError.lutLoadFailed(error.localizedDescription)
            }
        }
        let baked: TimelineCore.ColorLUT
        switch ColorGrading.bakedLUT(grade: grade, existingLUT: existing,
                                     dimension: dimension) {
        case .success(let lut):
            baked = lut
        case .failure(let error):
            switch error {
            case .neutralGrade: throw LUTExportError.neutralGrade
            case .invalidDimension: throw LUTExportError.invalidDimension
            case .renderFailed: throw LUTExportError.writeFailed("render failed")
            }
        }
        let target = url.standardizedFileURL
        let titleText = title ?? target.deletingPathExtension().lastPathComponent
        let cube = TimelineCore.ColorLUT.cubeText(
            title: titleText, dimension: baked.dimension, rgba: baked.rgba)
        guard !cube.isEmpty else {
            throw LUTExportError.writeFailed("empty cube output")
        }
        let data = Data(cube.utf8)
        let partial = URL(fileURLWithPath: target.path + ".partial")
        do {
            try FileManager.default.createDirectory(
                at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: partial, options: .atomic)
            if FileManager.default.fileExists(atPath: target.path) {
                let bak = URL(fileURLWithPath: target.path + ".bak")
                if FileManager.default.fileExists(atPath: bak.path) {
                    try? FileManager.default.removeItem(at: bak)
                }
                try? FileManager.default.copyItem(at: target, to: bak)
                _ = try FileManager.default.replaceItemAt(target, withItemAt: partial)
            } else {
                try FileManager.default.moveItem(at: partial, to: target)
            }
        } catch {
            try? FileManager.default.removeItem(at: partial)
            throw LUTExportError.writeFailed(error.localizedDescription)
        }
        return ["path": target.path, "dimension": baked.dimension,
                "bytes": data.count, "title": TimelineCore.ColorLUT.sanitizedCubeTitle(titleText)]
    }

    /// 把指定 .cube 一次性套到多条视频/图片片段（保留各自已有滑杆/预设），
    /// 只 commit 一次（一步 undo）。ids 为空/含未知或非视频片段 → 整体拒绝不部分写。
    @discardableResult
    func applyLUTToClips(ids: [UUID], path: String) throws -> Int {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw LUTExportError.lutFileNotFound("") }
        guard !ids.isEmpty else { throw LUTExportError.noClips }
        let source = URL(fileURLWithPath: (trimmed as NSString).expandingTildeInPath)
        guard FileManager.default.fileExists(atPath: source.path) else {
            throw LUTExportError.lutFileNotFound(source.lastPathComponent)
        }
        do {
            _ = try ColorGrading.loadLUT(path: source.path)
        } catch {
            throw LUTExportError.badLUT(error.localizedDescription)
        }
        let managed: URL
        do {
            managed = try ColorGrading.importLUT(from: source)
            _ = try ColorGrading.loadLUT(path: managed.path)
        } catch {
            throw LUTExportError.badLUT(error.localizedDescription)
        }
        var seen = Set<UUID>()
        let unique = ids.filter { seen.insert($0).inserted }
        for id in unique {
            guard let (track, clip) = TimelineCore.clip(project, withID: id),
                  track.kind == .video, clip.sourceURL != nil else {
                throw LUTExportError.unknownClip(id.uuidString)
            }
        }
        var updated = project
        var count = 0
        for id in unique {
            guard let (track, clip) = TimelineCore.clip(updated, withID: id),
                  let trackIndex = updated.tracks.firstIndex(where: { $0.id == track.id }),
                  let clipIndex = updated.tracks[trackIndex].clips.firstIndex(where: { $0.id == id })
            else { continue }
            var grade = clip.colorGrade ?? TimelineCore.ColorGrade()
            grade.lutPath = managed.path
            grade.lutIntensity = 1
            updated.tracks[trackIndex].clips[clipIndex].colorGrade =
                TimelineCore.ColorGrade.normalize(grade)
            count += 1
        }
        guard count > 0 else { throw LUTExportError.noClips }
        commit(updated)
        return count
    }

    /// 导入 .cube（复制进受管目录后写入片段）。返回受管路径；失败抛错。
    @discardableResult
    func importColorLUT(from url: URL, on clipID: UUID) throws -> URL {
        let managed = try ColorGrading.importLUT(from: url)
        _ = try ColorGrading.loadLUT(path: managed.path)   // 先解析，坏的当场报错
        var grade = TimelineCore.clip(project, withID: clipID)?.1.colorGrade ?? TimelineCore.ColorGrade()
        grade.lutPath = managed.path
        grade.lutIntensity = 1
        grade.preset = .custom
        setColorGrade(grade, on: clipID)
        return managed
    }

    func removeColorLUT(on clipID: UUID) {
        guard var grade = TimelineCore.clip(project, withID: clipID)?.1.colorGrade else { return }
        grade.lutPath = ""
        setColorGrade(grade, on: clipID)
    }

    /// 批量重链 LUT 引用（v0.9.40 V-12）：按旧标准化路径替换受管路径，保留
    /// lutIntensity 与其余调色字段；整批一次 commit/undo。返回更新片段数。
    @discardableResult
    func applyLUTRelinks(mappingByOldPath: [String: String]) -> Int {
        guard !mappingByOldPath.isEmpty else { return 0 }
        var updated = project
        var count = 0
        for trackIndex in updated.tracks.indices {
            for clipIndex in updated.tracks[trackIndex].clips.indices {
                var clip = updated.tracks[trackIndex].clips[clipIndex]
                guard var grade = clip.colorGrade, !grade.lutPath.isEmpty else { continue }
                let trimmed = grade.lutPath.trimmingCharacters(in: .whitespacesAndNewlines)
                let key = VideoLUTHealthCore.normalizePath(trimmed) ?? trimmed
                guard let replacement = mappingByOldPath[key] else { continue }
                grade.lutPath = replacement
                clip.colorGrade = TimelineCore.ColorGrade.normalize(grade)
                updated.tracks[trackIndex].clips[clipIndex] = clip
                count += 1
            }
        }
        guard count > 0 else { return 0 }
        commit(updated)
        return count
    }

    /// 清除指定非健康 LUT 引用（v0.9.40 V-12）：只清 lutPath 并复位强度，
    /// 保留其余调色；整批一次 commit/undo。返回更新片段数。
    @discardableResult
    func clearLUTPaths(_ pathKeys: Set<String>) -> Int {
        guard !pathKeys.isEmpty else { return 0 }
        var updated = project
        var count = 0
        for trackIndex in updated.tracks.indices {
            for clipIndex in updated.tracks[trackIndex].clips.indices {
                var clip = updated.tracks[trackIndex].clips[clipIndex]
                guard var grade = clip.colorGrade, !grade.lutPath.isEmpty else { continue }
                let trimmed = grade.lutPath.trimmingCharacters(in: .whitespacesAndNewlines)
                let key = VideoLUTHealthCore.normalizePath(trimmed) ?? trimmed
                guard pathKeys.contains(key) else { continue }
                grade.lutPath = ""
                grade.lutIntensity = 1
                clip.colorGrade = TimelineCore.ColorGrade.normalize(grade)
                updated.tracks[trackIndex].clips[clipIndex] = clip
                count += 1
            }
        }
        guard count > 0 else { return 0 }
        commit(updated)
        return count
    }

    /// 播放头之后（forward）/之前（!forward）最近的关键帧 → 时间线位置。
    func adjacentKeyframeTime(on clipID: UUID,
                              property: TimelineCore.Keyframe.Property,
                              forward: Bool) -> Double? {
        guard let (_, clip) = TimelineCore.clip(project, withID: clipID) else { return nil }
        let offset = playhead - clip.start
        let times = (clip.keyframes ?? []).filter { $0.property == property }.map(\.time).sorted()
        return (forward ? times.first { $0 > offset + 1e-4 }
                       : times.last { $0 < offset - 1e-4 })
            .map { clip.start + $0 }
    }

    /// 轨道相邻交换。
    func moveTrack(_ trackID: UUID, up: Bool) {
        commit(TimelineCore.moveTrack(project, trackID: trackID, up: up))
    }

    /// 历史面板：撤销栈快照（栈底在前，含当前工程）。
    var historyEntries: [(project: TimelineCore.Project, isCurrent: Bool)] {
        var entries = undoStack.map { (project: $0, isCurrent: false) }
        entries.append((project: project, isCurrent: true))
        return entries
    }

    /// 跳回历史第 index 步（0=栈底）：其后快照丢弃。
    func jumpToHistory(_ index: Int) {
        let entries = historyEntries
        guard entries.indices.contains(index), !entries[index].isCurrent else { return }
        project = entries[index].project
        if sourceUndoStack.indices.contains(index) {
            sources = sourceUndoStack[index]
        }
        undoStack.removeSubrange(index...)
        if sourceUndoStack.count > undoStack.count {
            sourceUndoStack.removeSubrange(undoStack.count...)
        }
        canUndo = !undoStack.isEmpty
        selectedClipID = nil
        multiSelection = []
        rebuildPreview()
    }

    /// 切换轨道静音。
    func toggleTrackMute(_ trackID: UUID) {
        commit(TimelineCore.toggleTrackMute(project, trackID: trackID))
    }

    /// 切换轨道独奏（v0.9.29 ⑤-1）：一步 undo。
    func toggleTrackSolo(_ trackID: UUID) {
        commit(TimelineCore.toggleTrackSolo(project, trackID: trackID))
    }

    /// 设置轨道增益（dB；nil = 0）；一步 undo。
    func setTrackGain(_ trackID: UUID, gainDB: Double?) {
        commit(TimelineCore.setTrackGainDB(project, trackID: trackID, gainDB: gainDB))
    }

    // MARK: - 轨道混音方案（v0.9.30 ⑤-1）

    var mixSnapshots: [VideoMixSnapshot] {
        project.mixSnapshots?.snapshots ?? []
    }

    var ignoredMixSnapshotCount: Int {
        project.mixSnapshots?.opaqueCount ?? 0
    }

    /// 保存当前 audio/video 轨混音为命名方案；无 replacingID 重名拒绝，
    /// 显式 replacingID 更新已有方案。一次 commit/undo，随工程保存。
    @discardableResult
    func saveMixSnapshot(named name: String, replacingID: UUID? = nil,
                         now: Date = Date()) -> Result<VideoMixSnapshot, VideoMixSnapshotCore.Failure> {
        switch VideoMixSnapshotCore.saveSnapshot(project: project, name: name,
                                                 replacingID: replacingID, now: now) {
        case .failure(let failure):
            return .failure(failure)
        case .success(let result):
            if result.project != project { commit(result.project) }
            return .success(result.snapshot)
        }
    }

    @discardableResult
    func renameMixSnapshot(id: UUID, name: String) -> Result<Void, VideoMixSnapshotCore.Failure> {
        switch VideoMixSnapshotCore.renameSnapshot(project: project, snapshotID: id, name: name) {
        case .failure(let failure): return .failure(failure)
        case .success(let updated):
            if updated != project { commit(updated) }
            return .success(())
        }
    }

    @discardableResult
    func removeMixSnapshot(id: UUID) -> Result<Void, VideoMixSnapshotCore.Failure> {
        switch VideoMixSnapshotCore.removeSnapshot(project: project, snapshotID: id) {
        case .failure(let failure): return .failure(failure)
        case .success(let updated):
            if updated != project { commit(updated) }
            return .success(())
        }
    }

    /// 应用方案：先整表校验，再一次 commit/undo；无变化不新增 undo。
    @discardableResult
    func applyMixSnapshot(id: UUID) -> Result<VideoMixSnapshotCore.ApplyResult, VideoMixSnapshotCore.Failure> {
        switch VideoMixSnapshotCore.applySnapshot(project: project, snapshotID: id) {
        case .failure(let failure):
            return .failure(failure)
        case .success(let result):
            if result.project != project { commit(result.project) }
            return .success(result)
        }
    }

    /// 旋转选中片段（turns 步进）。
    func rotateSelected(_ turns: Int) {
        guard let selectedClipID else { return }
        commit(TimelineCore.rotate(project, clipID: selectedClipID, turns: turns))
    }

    /// 音频分离（剪映式）：视频片段的音轨复制到音频轨、原段静音，选中新段。
    func detachAudio(of clipID: UUID) {
        guard let (project, detachedID) = TimelineCore.detachAudio(project, clipID: clipID) else { return }
        pushUndo()
        self.project = project
        selectedClipID = detachedID
        rebuildPreview()
    }

    /// 复制片段：贴到原片段尾部之后（同轨找空位），内容同参。
    func duplicateClip(_ clipID: UUID) {
        guard let (track, clip) = TimelineCore.clip(project, withID: clipID) else { return }
        var copy = clip
        copy.id = UUID()
        copy.linkID = nil
        copy.start = TimelineCore.makeInsertStart(project: project, trackID: track.id,
                                                  at: clip.end, duration: clip.duration)
        commit(TimelineCore.upsertClip(project, trackID: track.id, clip: copy))
    }

    /// 联动（v0.9.23 ⑤-1）：把当前多选片段设为一组。
    func linkSelection() {
        let ids = effectiveSelection
        guard let next = TimelineCore.linkClips(project, ids: ids) else { return }
        commit(next)
    }

    /// 取消链接：解散 clip 所在的整组。
    func unlinkClip(_ clipID: UUID) {
        let next = TimelineCore.unlinkClips(project, clipID: clipID)
        guard next != project else { return }
        commit(next)
    }

    /// 图片序列导入（v0.9.23 ⑤-2）：按帧率逐帧追加为 still 片段；返回 (数量, 缺号,
    /// 是否截断)。一次 commit = 一步撤销。
    @discardableResult
    func addImageSequence(folder: URL, fps: Double) -> (count: Int, missing: [Int], truncated: Bool)? {
        let analysis = ImageSequenceCore.analyze(urls: ImageSequenceCore.imageURLs(in: folder),
                                                 fps: fps)
        let usable = analysis.frames.filter { Self.imageSize(at: $0) != nil }
        guard !usable.isEmpty,
              let track = project.tracks.first(where: { $0.kind == .video }),
              let next = TimelineCore.appendImageSequence(project, trackID: track.id,
                                                          frames: usable,
                                                          fps: analysis.fps) else { return nil }
        addSourceFiles(usable)
        commit(next)
        return (usable.count, analysis.missing, analysis.truncated)
    }

    /// 分割全部轨道（播放头处）。
    func splitAllTracks() {
        pushUndo()
        project = TimelineCore.splitAllAtPlayhead(project, at: playhead)
        rebuildPreview()
    }

    /// 删除指定片段集合（右键单删与批量共用）。
    func deleteClips(_ ids: [UUID]) {
        commit(TimelineCore.deleteClips(project, ids: ids))
    }

    /// 批量删除选中（多选 id 集合）。
    func deleteSelectedClips() {
        let ids = effectiveSelection
        guard !ids.isEmpty else { return }
        commit(TimelineCore.deleteClips(project, ids: ids))
        clearSelection()
    }

    /// 批量静音/取消静音选中片段。
    func toggleMuteSelection() {
        let ids = effectiveSelection
        guard !ids.isEmpty else { return }
        pushUndo()
        var updated = project
        let idSet = Set(ids)
        // 取多数派的反义：多数有声则全部静音，反之恢复。
        let clips = project.tracks.flatMap { $0.clips }.filter { idSet.contains($0.id) }
        let mostlyMuted = clips.filter { $0.volume == 0 }.count * 2 >= clips.count
        for index in updated.tracks.indices {
            for clipIndex in updated.tracks[index].clips.indices
            where idSet.contains(updated.tracks[index].clips[clipIndex].id) {
                updated.tracks[index].clips[clipIndex].volume = mostlyMuted ? 1 : 0
            }
        }
        project = updated
        rebuildPreview()
    }

    func setPlayhead(_ seconds: Double, seekPlayer: Bool = true) {
        guard seconds.isFinite else { return }
        playhead = max(0, min(seconds, max(projectDuration, 0)))
        if seekPlayer {
            seekCoordinator.request(playhead)
        }
    }

    // MARK: - J/K/L 走带

    private var jogRate: Double = 0  // 0=停；>0 前进倍数；<0 倒放倍数
    private var jogTask: Task<Void, Never>?

    /// J：连按加速倒退（-1×、-2×、-4× 封顶）。
    func jogBackward() {
        let next = jogRate < 0 ? min(-8, jogRate * 2) : -1
        setJog(next)
    }

    /// L：连按加速前进（1×、2×、4× 封顶）。
    func jogForward() {
        let next = jogRate > 0 ? max(8, jogRate * 2) : 1
        setJog(next)
    }

    /// K：停走带（回到正常播放态）。
    func stopJog() {
        setJog(0)
    }

    private func setJog(_ rate: Double) {
        jogRate = rate
        jogTask?.cancel()
        if rate == 0 {
            if isPlaying == false {
                playhead += 0  // no-op；保持播放头
            }
            return
        }
        player.pause()
        jogTask = Task { [weak self] in
            while let self, !Task.isCancelled, self.jogRate != 0 {
                let next = self.playhead + self.jogRate * 0.25
                self.setPlayhead(max(0, min(self.projectDuration, next)))
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }

    func togglePlay() {
        if isPlaying {
            player.pause()
        } else {
            if playhead >= projectDuration - 0.05 { setPlayhead(0) }
            player.play()
        }
    }

    // MARK: - Now Playing（v0.9.7 件 ⑤-1）

    /// 播放态变化 → 接管/更新/保留系统「正在播放」。暂停不清元数据
    /// （媒体键仍可继续播放）；清理发生在切片段/关闭编辑器（deinit）。
    private func syncNowPlaying(playing: Bool) {
        if playing {
            if !nowPlayingActive {
                nowPlayingActive = true
                NowPlayingController.shared.begin(
                    owner: sessionID,
                    metadata: NowPlayingCore.Metadata(
                        title: projectFileURL?.deletingPathExtension().lastPathComponent ?? "",
                        artist: "Desire",
                        duration: projectDuration,
                        elapsed: playhead,
                        rate: Double(player.rate),
                        isVideo: !exportAudioOnly),
                    callbacks: .init(
                        play: { [weak self] in
                            guard let self, !self.isPlaying else { return }
                            self.togglePlay()
                        },
                        pause: { [weak self] in self?.player.pause() },
                        toggle: { [weak self] in self?.togglePlay() },
                        seek: { [weak self] position in self?.setPlayhead(position) }))
            } else {
                NowPlayingController.shared.setPlayback(
                    owner: sessionID, playing: true,
                    elapsed: playhead, rate: Double(player.rate))
            }
        } else if nowPlayingActive {
            NowPlayingController.shared.setPlayback(
                owner: sessionID, playing: false, elapsed: playhead, rate: 0)
        }
    }

    private func endNowPlaying() {
        guard nowPlayingActive else { return }
        nowPlayingActive = false
        NowPlayingController.shared.end(owner: sessionID)
    }

    // MARK: - 素材池

    /// 静态图的默认片段时长（秒）。
    static let defaultStillDuration: Double = 3

    /// 把媒体池快照写进工程（草稿与 .dtl 都带 sources）。
    func syncProjectSources() {
        project.sources = sources.map { Self.sourceRef(for: $0) }
    }

    private static func sourceRef(for source: SourceMedia) -> TimelineCore.SourceRef {
        TimelineCore.SourceRef(
            path: source.url.path,
            displayName: source.name,
            duration: source.duration,
            hasVideo: source.hasVideo,
            width: source.resolution.map { Double($0.width) },
            height: source.resolution.map { Double($0.height) },
            displayWidth: source.displayResolution.map { Double($0.width) },
            displayHeight: source.displayResolution.map { Double($0.height) },
            frameRate: source.frameRate,
            isStill: source.isStill,
            addedAt: Date(),
            fileSizeBytes: source.fileSizeBytes)
    }

    /// 重建媒体池（旧工程/加载）：保留工程里的顺序；缺失文件不丢。
    func rebuildSources(from refs: [TimelineCore.SourceRef]) {
        sources = refs.map { ref in
            let url = URL(fileURLWithPath: ref.path)
            let missing = !FileManager.default.fileExists(atPath: ref.path)
            let size = ref.fileSizeBytes ?? (missing ? nil : Self.fileSize(at: url))
            return SourceMedia(
                url: url, duration: ref.duration, hasVideo: ref.hasVideo,
                resolution: ref.width.flatMap { w in ref.height.map { CGSize(width: w, height: $0) } },
                displayResolution: ref.displayWidth.flatMap { w in ref.displayHeight.map { CGSize(width: w, height: $0) } },
                frameRate: ref.frameRate, isStill: ref.isStill, isMissing: missing,
                fileSizeBytes: size)
        }
    }

    /// 旧工程没有 sources：从时间线片段去重重建，再异步探测元数据。
    private func rebuildSourcesFromClips() {
        var seen = Set<String>()
        var urls: [URL] = []
        for track in project.tracks {
            for clip in track.clips {
                guard let url = clip.sourceURL else { continue }
                if seen.insert(url.path).inserted { urls.append(url) }
            }
        }
        guard !urls.isEmpty else { sources = []; return }
        sources = []
        var videoURLs: [URL] = []
        for url in urls {
            if Self.isImageURL(url), let size = Self.imageSize(at: url) {
                let missing = !FileManager.default.fileExists(atPath: url.path)
                sources.append(SourceMedia(
                    url: url, duration: Self.defaultStillDuration, hasVideo: true,
                    resolution: size, displayResolution: size,
                    frameRate: 0, isStill: true,
                    isMissing: missing,
                    fileSizeBytes: missing ? nil : Self.fileSize(at: url)))
            } else {
                videoURLs.append(url)
            }
        }
        if !videoURLs.isEmpty { addSourceFiles(videoURLs) }
        syncProjectSources()
    }

    /// Relink 缺失素材：替换池项与所有引用该旧路径的片段 sourceURL。
    func removeSource(_ source: SourceMedia) {
        sources.removeAll { $0.id == source.id }
        syncProjectSources()
        scheduleDraftSave()
    }

    /// 批量重链（v0.9.39 V-11）：保留 source id/顺序与 clip 时间/特效，一次 undo。
    /// 调用方（Service）已做全量校验；这里只更新工程引用与素材池状态。
    @discardableResult
    func applyBatchRelink(_ mappings: [UUID: URL]) -> Int {
        guard !mappings.isEmpty else { return 0 }
        var updatedProject = project
        var updatedSources = sources
        var applied = 0
        for (sourceID, newURL) in mappings {
            guard let index = updatedSources.firstIndex(where: { $0.id == sourceID }) else { continue }
            let oldPath = updatedSources[index].url.path
            updatedSources[index].url = newURL
            updatedSources[index].isMissing = false
            updatedSources[index].fileSizeBytes = Self.fileSize(at: newURL)
            for ti in updatedProject.tracks.indices {
                for ci in updatedProject.tracks[ti].clips.indices
                where updatedProject.tracks[ti].clips[ci].sourceURL?.path == oldPath {
                    updatedProject.tracks[ti].clips[ci].sourceURL = newURL
                }
            }
            applied += 1
        }
        guard applied > 0 else { return 0 }
        updatedProject.sources = updatedSources.map { Self.sourceRef(for: $0) }
        pushUndo()
        sources = updatedSources
        project = updatedProject
        selectedClipID = selectedClipID.flatMap { id in
            TimelineCore.clip(project, withID: id) != nil ? id : nil
        }
        rebuildPreview()
        scheduleDraftSave()
        return applied
    }

    func relinkSource(_ source: SourceMedia, to newURL: URL) {
        _ = applyBatchRelink([source.id: newURL])
    }

    enum ReplaceSourceOutcome: Equatable {
        case replaced(sourceAdded: Bool)
        case clipNotFound
        case rejected
    }

    /// 单片段替换素材（v0.9.45 V-17）：只改该 clip 的源相关字段，按需把新源
    /// **追加**进素材池（不删旧源/不改源文件），片段与素材池同一次 commit/一步 undo。
    @discardableResult
    func replaceSource(of clipID: UUID, newClip: TimelineCore.Clip,
                       addingSource newSource: SourceMedia?) -> ReplaceSourceOutcome {
        guard let (track, existing) = TimelineCore.clip(project, withID: clipID),
              existing.id == newClip.id else { return .clipNotFound }
        guard let next = TimelineCore.upsertClip(project, trackID: track.id,
                                                 clip: newClip) else {
            return .rejected
        }
        var updatedSources = sources
        var sourceAdded = false
        if let newSource {
            let newPath = newSource.url.standardizedFileURL.path
            if let index = updatedSources.firstIndex(where: {
                $0.url.standardizedFileURL.path == newPath
            }) {
                if updatedSources[index].isMissing {
                    updatedSources[index].isMissing = false
                    updatedSources[index].fileSizeBytes = newSource.fileSizeBytes
                }
            } else {
                updatedSources.append(newSource)
                sourceAdded = true
            }
        }
        var updatedProject = next
        updatedProject.sources = updatedSources.map { Self.sourceRef(for: $0) }
        pushUndo()
        sources = updatedSources
        project = updatedProject
        selectedClipID = selectedClipID.flatMap { id in
            TimelineCore.clip(project, withID: id) != nil ? id : nil
        }
        rebuildPreview()
        scheduleDraftSave()
        return .replaced(sourceAdded: sourceAdded)
    }

    func addSourceFiles(_ urls: [URL]) {
        for url in urls where !sources.contains(where: { $0.url == url }) {
            if Self.isImageURL(url) {
                // 静态图（v0.8.90）：没有时长/帧率，duration = 默认片段时长；不走代理。
                guard let size = Self.imageSize(at: url) else { continue }
                sources.append(SourceMedia(url: url, duration: Self.defaultStillDuration,
                                           hasVideo: true, resolution: size,
                                           displayResolution: size, frameRate: 0, isStill: true,
                                           fileSizeBytes: Self.fileSize(at: url)))
                syncProjectSources()
                scheduleDraftSave()
                continue
            }
            Task { [weak self] in
                let duration = await MediaEditProbe.duration(url) ?? 0
                let asset = AVURLAsset(url: url)
                let videoTrack = try? await asset.loadTracks(withMediaType: .video).first
                var resolution: CGSize?
                if let videoTrack, let size = try? await videoTrack.load(.naturalSize),
                   size.width > 0, size.height > 0 {
                    resolution = size
                }
                let geometry = await Self.probeGeometry(url)
                await MainActor.run { [weak self] in
                    guard let self, duration > 0 else { return }
                    self.sources.append(SourceMedia(url: url,
                                                    duration: duration,
                                                    hasVideo: videoTrack != nil,
                                                    resolution: resolution,
                                                    displayResolution: geometry?.size,
                                                    frameRate: geometry?.frameRate ?? 0,
                                                    fileSizeBytes: Self.fileSize(at: url)))
                    self.syncProjectSources()
                    self.scheduleDraftSave()
                    // 代理（v0.8.89）：>1080p 视频自动后台生成（可关；导出仍用原片）。
                    if videoTrack != nil, ProxyMediaStore.autoEnabled,
                       ProxyMediaStore.needsProxy(resolution: resolution) {
                        ProxyMediaStore.shared.ensureProxy(for: url)
                    }
                }
            }
        }
    }

    /// 素材的显示几何（v0.8.90 画布采纳）：应用 preferredTransform 后的宽高 +
    /// 名义帧率（0 = 未知）。非视频 → nil。
    nonisolated static func probeGeometry(_ url: URL) async -> (size: CGSize, frameRate: Double)? {
        if isImageURL(url) {
            return imageSize(at: url).map { ($0, 0) }
        }
        let asset = AVURLAsset(url: url)
        guard let track = try? await asset.loadTracks(withMediaType: .video).first,
              let natural = try? await track.load(.naturalSize),
              natural.width > 0, natural.height > 0 else { return nil }
        let transform = (try? await track.load(.preferredTransform)) ?? .identity
        // 90°/270° 时对角分量为 0（a≈0 且 d≈0）→ 宽高互换。
        let rotated = abs(transform.a) < 0.01 && abs(transform.d) < 0.01
        let size = rotated ? CGSize(width: natural.height, height: natural.width) : natural
        let rate = Double((try? await track.load(.nominalFrameRate)) ?? 0)
        return (size, rate)
    }

    /// 把画布采纳并入待提交的工程（调用方随后 `commit`）：画布自动且插入前时间线
    /// 还没有视频片段 → 钉成素材画幅。采纳与插入落在**同一个撤销步**里。
    private func withAdoptedCanvas(_ next: TimelineCore.Project,
                                   size: CGSize, frameRate: Double) -> TimelineCore.Project {
        var updated = next
        if updated.canvas == nil,
           let canvas = TimelineCore.canvasToAdopt(in: project,
                                                   width: Int(size.width.rounded()),
                                                   height: Int(size.height.rounded()),
                                                   frameRate: frameRate) {
            updated.canvas = canvas
        }
        return updated
    }

    // MARK: - 字幕（SRT/VTT ↔ 文字片段）

    /// 导入字幕文件：每个 cue 建一个文字片段（可逐条再编辑）。返回 (added, skipped)。
    /// 默认进第一条文字轨；指定目标（另一条轨 / 新轨）用 `importSubtitles(from:target:)`。
    @discardableResult
    func importSubtitles(from url: URL) -> (added: Int, skipped: Int)? {
        guard let result = importSubtitles(from: url, target: .firstTextTrack) else { return nil }
        return (result.added, result.skipped)
    }

    /// 导入字幕到指定目标（v0.8.96 件 3）：第一条文字轨 / 某条轨 / 新建一条轨。
    /// 返回 (added, skipped, trackID)。
    @discardableResult
    func importSubtitles(from url: URL, target: SubtitleImportTarget)
        -> (added: Int, skipped: Int, trackID: UUID)? {
        guard let data = try? Data(contentsOf: url),
              let cues = SubtitleCore.parse(data), !cues.isEmpty else { return nil }
        var next = project
        let trackID: UUID
        switch target {
        case .firstTextTrack:
            guard let id = next.tracks.first(where: { $0.kind == .text })?.id
                    ?? next.tracks.first?.id else { return nil }
            trackID = id
        case .track(let id):
            guard next.tracks.contains(where: { $0.id == id }) else { return nil }
            trackID = id
        case .newTrack(let name):
            let track = TimelineCore.Track(kind: .text,
                                           name: name ?? String(localized: "Subtitles"))
            next.tracks.append(track)
            trackID = track.id
        }
        var added = 0
        var skipped = 0
        for cue in cues {
            let duration = max(0.2, cue.end - cue.start)
            let preview = String(cue.text.prefix(12)).replacingOccurrences(of: "\n", with: " ")
            let clip = TimelineCore.Clip(start: cue.start, duration: duration,
                                         sourceURL: nil, label: preview, text: cue.text)
            if let updated = TimelineCore.upsertClip(next, trackID: trackID, clip: clip) {
                next = updated
                added += 1
            } else {
                skipped += 1
            }
        }
        guard added > 0 else { return (0, skipped, trackID) }
        commit(next)
        return (added, skipped, trackID)
    }

    /// 导出文字轨为 SRT（空文本片段跳过）。返回写入的 cue 数。
    /// - `trackID`：只导出这一条文字轨。
    /// - `bilingual`：把前两条有内容的文字轨按时间重叠合成双语（原文在上、译文在下）。
    /// - 都不给：所有文字轨按起点合并（既有行为）。
    @discardableResult
    func exportSubtitles(to url: URL, trackID: UUID? = nil, bilingual: Bool = false,
                         format: SubtitleCore.Format = .srt) -> Int? {
        let textTracks = project.tracks.filter { $0.kind == .text }
        var cues: [SubtitleCore.Cue] = []
        var styleTrack: TimelineCore.Track?
        if let trackID {
            guard let track = textTracks.first(where: { $0.id == trackID }) else { return nil }
            cues = subtitleCues(in: track)
            styleTrack = track
        } else if bilingual {
            let withContent = textTracks.filter { !subtitleCues(in: $0).isEmpty }
            guard withContent.count >= 2 else { return nil }
            cues = SubtitleCore.mergeBilingual(primary: subtitleCues(in: withContent[0]),
                                               secondary: subtitleCues(in: withContent[1]))
            styleTrack = withContent[0]
        } else {
            cues = textTracks.flatMap { subtitleCues(in: $0) }.sorted { $0.start < $1.start }
            styleTrack = textTracks.first
        }
        guard !cues.isEmpty else { return nil }
        let assStyle = format == .ass ? assStyle(for: styleTrack) : nil
        let text = SubtitleCore.encode(cues, as: format, assStyle: assStyle)
        guard (try? text.write(to: url, atomically: true, encoding: .utf8)) != nil else { return nil }
        return cues.count
    }

    /// 文字轨的 TitleStyle → ASS 样式（v0.9.4 件 5-2）。字号按画布高度换算；
    /// 描边 CT 百分比 → ASS 像素；颜色转 &HAABBGGRR。
    private func assStyle(for track: TimelineCore.Track?) -> SubtitleCore.ASSStyle {
        let style = track?.clips.compactMap(\.titleStyle).first ?? TimelineCore.TitleStyle()
        let canvas = project.canvas
        let width = canvas?.width ?? 1920
        let height = canvas?.height ?? 1080
        let fontSize = max(8, style.size * Double(height))
        return SubtitleCore.ASSStyle(
            fontName: style.font.isEmpty ? "PingFang SC" : style.font,
            fontSize: fontSize,
            primaryColor: style.color,
            outlineColor: style.strokeColor,
            outlineWidth: abs(style.strokeWidth) / 100 * fontSize,
            shadowDepth: style.shadow > 0.02 ? 1 : 0,
            bold: style.weight >= 2,
            alignment: style.alignment == .leading ? 1
                : (style.alignment == .trailing ? 3 : 2),
            playResX: width,
            playResY: height)
    }

    private func subtitleCues(in track: TimelineCore.Track) -> [SubtitleCore.Cue] {
        track.clips
            .filter { !($0.text ?? "").isEmpty }
            .sorted { $0.start < $1.start }
            .map { SubtitleCore.Cue(start: $0.start, end: $0.end, text: $0.text ?? "") }
    }

    // MARK: - 字幕列表（v0.8.96 件 3）

    var textTracks: [TimelineCore.Track] {
        project.tracks.filter { $0.kind == .text }
    }

    /// 一条文字轨上的字幕行（按起点排序）。
    func subtitleRows(trackID: UUID) -> [SubtitleRow] {
        guard let track = project.tracks.first(where: { $0.id == trackID }) else { return [] }
        return track.clips
            .filter { !($0.text ?? "").isEmpty }
            .sorted { $0.start < $1.start }
            .map { SubtitleRow(id: $0.id, start: $0.start, end: $0.end, text: $0.text ?? "") }
    }

    /// 改一行（时间 / 文字）。返回是否落轨。
    @discardableResult
    func updateSubtitleRow(trackID: UUID, rowID: UUID,
                           start: TimeInterval? = nil, end: TimeInterval? = nil,
                           text: String? = nil) -> Bool {
        guard let updated = TimelineCore.updateClip(in: project, clipID: rowID, { clip in
            if let start { clip.start = max(0, start) }
            if let end { clip.duration = max(0.2, end - clip.start) }
            if let text {
                clip.text = text
                clip.label = String(text.prefix(12)).replacingOccurrences(of: "\n", with: " ")
            }
        }) else { return false }
        commit(updated)
        return true
    }

    /// 合并第 `index` 与下一条。
    @discardableResult
    func mergeSubtitleRows(trackID: UUID, at index: Int) -> Bool {
        let rows = subtitleRows(trackID: trackID)
        guard let merged = SubtitleEditingCore.merge(rows, at: index) else { return false }
        let first = merged[index]
        let removedID = rows[index + 1].id
        // 先摘掉后一条再拉长前一条：upsertClip 拒绝重叠，顺序反了会被自己挡下。
        var next = project
        next.tracks = next.tracks.map { track in
            var copy = track
            copy.clips.removeAll { $0.id == removedID }
            return copy
        }
        guard let updated = TimelineCore.updateClip(in: next, clipID: first.id, { clip in
            clip.start = first.start
            clip.duration = max(0.2, first.end - first.start)
            clip.text = first.text
            clip.label = String(first.text.prefix(12)).replacingOccurrences(of: "\n", with: " ")
        }) else { return false }
        commit(updated)
        return true
    }

    /// 拆分第 `index` 条（文字与时间按字符比例；新片段沿用原样式）。
    @discardableResult
    func splitSubtitleRow(trackID: UUID, at index: Int) -> Bool {
        let rows = subtitleRows(trackID: trackID)
        guard rows.indices.contains(index),
              let split = SubtitleEditingCore.split(rows, at: index) else { return false }
        let left = split[index]
        let right = split[index + 1]
        guard let updated = TimelineCore.updateClip(in: project, clipID: left.id, { clip in
            clip.duration = max(0.2, left.end - clip.start)
            clip.text = left.text
            clip.label = String(left.text.prefix(12)).replacingOccurrences(of: "\n", with: " ")
        }) else { return false }
        var next = updated
        guard let trackIndex = next.tracks.firstIndex(where: { $0.id == trackID }) else { return false }
        let sourceStyle = next.tracks[trackIndex].clips.first { $0.id == left.id }?.titleStyle
        // 右侧不越过下一条（避免制造重叠）；越不过就不拆。
        var rightEnd = right.end
        if index + 1 < rows.count {
            rightEnd = min(rightEnd, rows[index + 1].start - 0.05)
        }
        guard rightEnd > right.start + 0.2 else { return false }
        var newClip = TimelineCore.Clip(start: right.start,
                                        duration: rightEnd - right.start,
                                        sourceURL: nil,
                                        label: String(right.text.prefix(12))
                                            .replacingOccurrences(of: "\n", with: " "),
                                        text: right.text)
        newClip.titleStyle = sourceStyle
        next.tracks[trackIndex].clips.append(newClip)
        commit(next)
        return true
    }

    /// 删一行。
    @discardableResult
    func deleteSubtitleRow(trackID: UUID, rowID: UUID) -> Bool {
        guard let trackIndex = project.tracks.firstIndex(where: { $0.id == trackID }),
              project.tracks[trackIndex].clips.contains(where: { $0.id == rowID }) else {
            return false
        }
        var next = project
        next.tracks[trackIndex].clips.removeAll { $0.id == rowID }
        commit(next)
        return true
    }

    /// 给文字轨改名（主轨 / 译轨）。
    @discardableResult
    func renameTextTrack(_ trackID: UUID, to name: String) -> Bool {
        guard let index = project.tracks.firstIndex(where: { $0.id == trackID }) else { return false }
        var next = project
        next.tracks[index].name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        commit(next)
        return true
    }

    /// 文字轨上第一个片段的样式（译轨继承后上移，v0.8.96 件 4）。
    func textTrackStyle(trackID: UUID) -> TimelineCore.TitleStyle? {
        project.tracks.first { $0.id == trackID }?.clips.first?.titleStyle
    }

    /// 新建一条文字轨并写入条目（译文轨用：时间沿用源轨，不做重叠检查）。
    @discardableResult
    func addSubtitleTrack(named name: String, rows: [SubtitleRow],
                          style: TimelineCore.TitleStyle? = nil) -> UUID? {
        guard !rows.isEmpty else { return nil }
        var next = project
        let track = TimelineCore.Track(kind: .text, name: name)
        next.tracks.append(track)
        guard let index = next.tracks.firstIndex(where: { $0.id == track.id }) else { return nil }
        for row in rows {
            var clip = TimelineCore.Clip(start: row.start,
                                         duration: max(0.2, row.end - row.start),
                                         sourceURL: nil,
                                         label: String(row.text.prefix(12))
                                             .replacingOccurrences(of: "\n", with: " "),
                                         text: row.text)
            clip.titleStyle = style
            next.tracks[index].clips.append(clip)
        }
        commit(next)
        return track.id
    }

    /// 把素材插到对应轨道（视频→主视频轨，音频→第一条音频轨），起点=播放头
    /// （被占则顺延到空位）。
    func insertSource(_ source: SourceMedia) {
        let kind: TimelineCore.TrackKind = source.hasVideo ? .video : .audio
        guard let track = project.tracks.first(where: { $0.kind == kind }) else { return }
        let start = TimelineCore.makeInsertStart(project: project, trackID: track.id,
                                                 at: playhead, duration: source.duration)
        var clip = TimelineCore.Clip(start: start, duration: source.duration,
                                     sourceURL: source.url, label: source.name)
        clip.isStill = source.isStill ? true : nil
        guard let next = TimelineCore.upsertClip(project, trackID: track.id, clip: clip) else { return }
        let adopted = kind == .video
            ? withAdoptedCanvas(next, size: source.displayResolution ?? source.resolution ?? .zero,
                                frameRate: source.frameRate)
            : next
        commit(adopted)
    }

    /// 源监视器的修剪插入：片段带源内入点，落在播放头（被占顺延）。
    func insertTrimmed(source: SourceMedia, sourceStart: Double, duration: Double) {
        let kind: TimelineCore.TrackKind = source.hasVideo ? .video : .audio
        guard let track = project.tracks.first(where: { $0.kind == kind }) else { return }
        let start = TimelineCore.makeInsertStart(project: project, trackID: track.id,
                                                 at: playhead, duration: duration)
        let clip = TimelineCore.Clip(start: start, duration: duration,
                                     sourceStart: sourceStart, sourceURL: source.url,
                                     label: source.name)
        guard let next = TimelineCore.upsertClip(project, trackID: track.id, clip: clip) else { return }
        let adopted = kind == .video
            ? withAdoptedCanvas(next, size: source.displayResolution ?? source.resolution ?? .zero,
                                frameRate: source.frameRate)
            : next
        commit(adopted)
    }

    func addTextClip() {
        guard let track = project.tracks.first(where: { $0.kind == .text }) else { return }
        let start = TimelineCore.makeInsertStart(project: project, trackID: track.id,
                                                 at: playhead, duration: 3)
        let clip = TimelineCore.Clip(start: start, duration: 3, label: "文字",
                                     text: String(localized: "Enter text"))
        commit(TimelineCore.upsertClip(project, trackID: track.id, clip: clip))
        selectedClipID = clip.id
    }

    func splitAtPlayhead() {
        // 优先分割选中片段；没选中就找播放头压着的片段。
        let target = selectedClip.flatMap { track, clip in
            playhead > clip.start && playhead < clip.end ? clip.id : nil
        } ?? project.tracks.compactMap { track in
            track.clips.first { playhead > $0.start + 0.1 && playhead < $0.end - 0.1 }?.id
        }.first
        guard let target else { return }
        commit(TimelineCore.splitClip(project, clipID: target, at: playhead))
    }

    func deleteSelected() {
        guard let selectedClipID else { return }
        commit(TimelineCore.deleteClip(project, clipID: selectedClipID))
    }

    func moveSelected(toTrack trackID: UUID, start: Double) {
        guard let selectedClipID else { return }
        commit(TimelineCore.moveClip(project, clipID: selectedClipID,
                                     toTrack: trackID, start: start))
    }

    func trimSelected(newStart: Double? = nil, newDuration: Double? = nil) {
        guard let selectedClipID else { return }
        commit(TimelineCore.trimClip(project, clipID: selectedClipID,
                                     newStart: newStart, newDuration: newDuration))
    }

    func updateSelectedText(_ text: String) {
        guard let (track, clip) = selectedClip, clip.text != nil else { return }
        var updated = clip
        updated.text = text
        commit(TimelineCore.upsertClip(project, trackID: track.id, clip: updated))
    }

    // MARK: - 工程存开

    @discardableResult
    func saveProject(to url: URL, allowReplaceCorrupt: Bool = false)
        -> Result<VideoProjectSaveCore.Receipt, VideoProjectSaveCore.SaveError> {
        syncProjectSources()
        let target = url.standardizedFileURL
        let result = VideoProjectSaveService.save(
            target: target.path, project: project,
            allowReplaceCorrupt: allowReplaceCorrupt)
        if case .success = result {
            let previousKey = draftSourceKey
            noteProjectFile(target)
            VideoEditorDraft.remove(for: draftSourceKey)
            VideoDraftLibrary.forget(sourceKey: draftSourceKey)
            if previousKey != draftSourceKey {
                VideoEditorDraft.remove(for: previousKey)
                VideoDraftLibrary.forget(sourceKey: previousKey)
            }
            pendingDraftNotice = false
        }
        return result
    }

    @discardableResult
    func restoreProjectBackup(target: URL, entryID: String, confirm: Bool = true)
        -> Result<VideoProjectSaveService.RestoreResult, VideoProjectSaveCore.SaveError> {
        let targetURL = target.standardizedFileURL
        let result = VideoProjectSaveService.restore(
            target: targetURL.path, entryID: entryID, confirm: confirm)
        if case .success(let restored) = result {
            let previousKey = draftSourceKey
            loadProjectSnapshot(restored.project)
            noteProjectFile(targetURL)
            VideoEditorDraft.remove(for: draftSourceKey)
            VideoDraftLibrary.forget(sourceKey: draftSourceKey)
            if previousKey != draftSourceKey {
                VideoEditorDraft.remove(for: previousKey)
                VideoDraftLibrary.forget(sourceKey: previousKey)
            }
            pendingDraftNotice = false
        }
        return result
    }

    func loadProject(from url: URL) {
        guard let data = try? Data(contentsOf: url),
              let loaded = try? JSONDecoder().decode(TimelineCore.Project.self, from: data) else { return }
        loadProjectSnapshot(loaded)
        // v0.9.52 V-24：UI 与桥统一在 Store 内维护 projectFileURL/草稿提示。
        noteProjectFile(url)
    }

    /// 载入工程快照（.dtl 或已映射到包内素材的 .dtlpack；v0.9.38 V-10）。
    func loadProjectSnapshot(_ loaded: TimelineCore.Project) {
        player.pause()
        project = loaded
        if let refs = loaded.sources {
            rebuildSources(from: refs)
        } else {
            rebuildSourcesFromClips()
        }
        selectedClipID = nil
        multiSelection = []
        undoStack = []
        sourceUndoStack = []
        canUndo = false
        setPlayhead(0)
        rebuildPreview()
    }

    /// 打开自包含工程包：载入映射后的工程并清掉旧草稿归属（不写包内文件）。
    func loadProjectPack(_ loaded: TimelineCore.Project) {
        loadProjectSnapshot(loaded)
        noteProjectFile(nil)
        pendingDraftNotice = false
    }

    func newProject() {
        player.pause()
        project = TimelineCore.Project()
        sources = []
        selectedClipID = nil
        multiSelection = []
        undoStack = []
        sourceUndoStack = []
        canUndo = false
        setPlayhead(0)
        // v0.9.52 V-24：新建工程回到本会话的未命名草稿键并清恢复提示。
        noteProjectFile(nil)
        pendingDraftNotice = false
        rebuildPreview()
    }

    // MARK: - 合成预览

    private var interactionPreviewTask: Task<Void, Never>?
    private(set) var interactionPreviewRequests = 0
    private(set) var interactionPreviewBuilds = 0

    private func scheduleInteractionPreview() {
        interactionPreviewRequests += 1
        guard interactionPreviewTask == nil else { return }
        interactionPreviewTask = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
            guard let self else { return }
            self.interactionPreviewTask = nil
            self.interactionPreviewBuilds += 1
            self.rebuildPreview()
        }
    }

    func rebuildPreview() {
        interactionPreviewTask?.cancel(); interactionPreviewTask = nil
        // 合成要换 item：先摘掉系统「正在播放」，下次 play 再接管。
        endNowPlaying()
        rebuildTask?.cancel()
        previewRevision &+= 1
        let revision = previewRevision
        let ticket = previewState.issue()
        isPreviewBuilding = true
        let snapshot = project
        // 代理映射（预览用；导出不用）：只有就绪且有效的代理才进映射。
        var proxyMap: [String: URL] = [:]
        for clip in snapshot.tracks.filter({ $0.kind == .video }).flatMap(\.clips) {
            guard let url = clip.sourceURL,
                  let proxy = ProxyMediaStore.shared.proxyURL(for: url) else { continue }
            proxyMap[url.path] = proxy
        }
        rebuildTask = Task { [weak self] in
            let buildStarted = Date()
            let (composition, audioMix, videoConfig) = await Self.buildComposition(project: snapshot,
                                                                                   proxyMap: proxyMap)
            let buildMs = Date().timeIntervalSince(buildStarted) * 1000
            guard let self else { return }
            await self.previewHoldIfConfigured("build")
            guard self.previewCanContinue(ticket: ticket, revision: revision) else { return }
            let item = AVPlayerItem(asset: composition)
            item.audioMix = audioMix
            let renderSize: CGSize
            if let videoConfig {
                let natural = await Self.compositionNaturalSize(composition)
                await self.previewHoldIfConfigured("naturalSize")
                guard self.previewCanContinue(ticket: ticket, revision: revision) else { return }
                // 渲染基准 = 画布（自动画布 = 合成自然尺寸）；预览按短边封顶
                // 1080（调色工程经 CI 逐帧合成、代理预览都受控；导出仍全分辨率）。
                let base = Self.baseRenderSize(project: snapshot, natural: natural)
                renderSize = Self.previewRenderSize(
                    base, canvas: snapshot.canvas,
                    graded: TimelineCore.needsCustomCompositor(snapshot))
                item.videoComposition = AVVideoComposition(configuration: videoConfig(renderSize))
            } else {
                let natural = await Self.compositionNaturalSize(composition)
                await self.previewHoldIfConfigured("naturalSize")
                guard self.previewCanContinue(ticket: ticket, revision: revision) else { return }
                renderSize = Self.baseRenderSize(project: snapshot, natural: natural)
            }
            self.applyPreview(ticket: ticket, revision: revision, item: item,
                              renderSize: renderSize, buildMs: buildMs,
                              snapshot: snapshot, proxyMap: proxyMap)
        }
    }

    /// 预览任务在 await 后的提交闸门；非当前/取消/旧快照会记入丢弃计数。
    private func previewCanContinue(ticket: UInt64, revision: UInt64) -> Bool {
        let decision = previewState.evaluate(ticket: ticket, cancelled: Task.isCancelled,
                                             capturedRevision: revision,
                                             liveRevision: previewRevision)
        switch decision {
        case .commit:
            return true
        case .discard:
            isPreviewBuilding = previewState.currentReport.busy
            return false
        }
    }

    /// 最终同步提交（无 await）：票据校验通过才写入诊断字段、替换 item 并发起 seek。
    private func applyPreview(ticket: UInt64, revision: UInt64, item: AVPlayerItem,
                              renderSize: CGSize, buildMs: Double,
                              snapshot: TimelineCore.Project, proxyMap: [String: URL]) {
        guard previewCanContinue(ticket: ticket, revision: revision) else { return }
        guard previewState.markApplied(ticket) else {
            isPreviewBuilding = previewState.currentReport.busy
            return
        }
        lastPreviewSources = snapshot.tracks.filter { $0.kind == .video }.flatMap(\.clips)
            .compactMap { $0.sourceURL }.map { proxyMap[$0.path]?.path ?? $0.path }
        lastPreviewRenderSize = renderSize
        lastPreviewBuildMs = buildMs
        let transportTarget = max(0, min(playhead, projectDuration))
        seekCoordinator.cancel()
        player.replaceCurrentItem(with: item)
        // The user may have scrubbed while composition was building. Preserve
        // the live transport target, rather than restoring the build-start time.
        seekCoordinator.request(transportTarget)
        isPreviewBuilding = previewState.currentReport.busy
    }

    /// 预览票据诊断（桥/Agent 状态共用；仅内存派生，无持久字段）。
    func previewDiagnostics() -> [String: Any] {
        var info = previewState.currentReport.bridgeJSON
        info["holdPending"] = previewHoldStage ?? NSNull()
        info["held"] = previewHoldContinuation != nil
        return info
    }

    /// DEBUG/自动化门闩：挂起下一次预览任务到指定阶段，或释放挂起（普通用户路径不调用）。
    func configurePreviewHold(stage: String?, release: Bool) -> [String: Any] {
        if release {
            previewHoldStage = nil
            resumePreviewHold()
            return ["ok": true, "released": true]
        }
        guard let stage, ["build", "naturalSize"].contains(stage) else {
            return ["error": "stage must be build|naturalSize"]
        }
        previewHoldStage = stage
        return ["ok": true, "stage": stage, "held": true]
    }

    private func previewHoldIfConfigured(_ stage: String) async {
        guard previewHoldStage == stage else { return }
        previewHoldStage = nil
        await withTaskCancellationHandler(operation: {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                if Task.isCancelled {
                    continuation.resume()
                    return
                }
                previewHoldContinuation = continuation
                previewHoldTimeout?.cancel()
                previewHoldTimeout = Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .seconds(10))
                    guard !Task.isCancelled else { return }
                    self?.resumePreviewHold()
                }
            }
        }, onCancel: {
            Task { @MainActor [weak self] in self?.resumePreviewHold() }
        })
    }

    private func resumePreviewHold() {
        previewHoldTimeout?.cancel()
        previewHoldTimeout = nil
        if let continuation = previewHoldContinuation {
            previewHoldContinuation = nil
            continuation.resume()
        }
    }

    /// 工程的合成：视频轨/音频轨各建一条 composition track，片段按时间线落位
    /// （空隙天然留白）；速度 ≠1 的片段经 scaleTimeRange 重定时（源消耗 =
    /// 时长 × 速度）；音量/淡变经 AVMutableAudioMix 自动化（淡入淡出线性坡）。
    /// 返回 (合成, 音频混合, 视频配置构造器)，预览与导出共用同一份。
    /// 供自定义编码导出（VideoExportEngine）复用同一条合成。
    /// 导出侧的合成：整条混音设了响度目标时走两遍——先合成测混音响度，算出增益后
    /// 带 `masterGain` 重合成（预览不应用整轨响度）。
    nonisolated static func composed(for project: TimelineCore.Project)
        async -> (composition: AVMutableComposition, audioMix: AVMutableAudioMix?,
                  videoConfig: ((CGSize) -> AVVideoComposition.Configuration)?) {
        let (composition, audioMix, videoConfig) = await buildComposition(project: project)
        guard let target = TimelineCore.clampLoudnessTarget(project.loudnessTarget),
              !composition.tracks(withMediaType: .audio).isEmpty,
              let loud = await AudioLoudness.measureMix(composition: composition, audioMix: audioMix) else {
            return (composition, audioMix, videoConfig)
        }
        let decibels = LoudnessCore.normalizationGain(integrated: loud.integrated,
                                                      truePeak: loud.truePeak, target: target)
        guard abs(decibels) > 0.01 else { return (composition, audioMix, videoConfig) }
        return await buildComposition(project: project, masterGain: pow(10, decibels / 20))
    }

    /// 出片配方（v0.8.90）：只改设置、不重排时间线；一个撤销步； preset 存在才选中。
    @discardableResult
    func applyRecipe(_ recipe: TimelineCore.Recipe) -> String? {
        let (updated, preset) = TimelineCore.applying(recipe, to: project) {
            VideoExportPresetStore.shared.preset(named: $0) != nil
        }
        if updated != project { commit(updated) }
        if let preset { selectedExportPresetName = preset }
        return preset
    }

    /// Store 侧：设/清整条混音的响度目标。
    func setProjectLoudness(_ target: Double?) {
        var updated = project
        updated.loudnessTarget = TimelineCore.clampLoudnessTarget(target)
        commit(updated)
    }

    func setLoudnessTarget(of clipID: UUID, target: Double?) {
        guard let next = TimelineCore.updateClip(in: project, clipID: clipID, { clip in
            clip.loudnessTarget = TimelineCore.clampLoudnessTarget(target)
            if clip.loudnessTarget != nil { clip.normalizeDBFS = nil }
        }) else { return }
        commit(next)
    }

    /// `proxyMap`：源路径 → 代理文件（**只给预览**；导出/抽帧传空 = 原片）。
    private nonisolated static func buildComposition(project: TimelineCore.Project,
                                                     proxyMap: [String: URL] = [:],
                                                     masterGain: Double = 1) async -> (AVMutableComposition, AVMutableAudioMix?, ((CGSize) -> AVVideoComposition.Configuration)?) {
        let composition = AVMutableComposition()
        var mixParameters: [AVAudioMixInputParameters] = []
        // trackID = **工程轨 id**：转场只在同轨相邻片段之间成立；不同视频轨交叠 = 叠层
        //（logo 盖在视频上），不淡入。
        var videoClips: [(track: AVMutableCompositionTrack, clip: TimelineCore.Clip, trackID: UUID)] = []
        // 文字层（小视频段，ProRes 4444 带 alpha）——叠印进 videoComposition
        // 的 layerInstructions（z 顺序：追加在主视频层之后 = 在上）。
        var textLayers: [(track: AVMutableCompositionTrack, clip: TimelineCore.Clip)] = []
        func newTrack(_ mediaType: AVMediaType) -> AVMutableCompositionTrack? {
            composition.addMutableTrack(withMediaType: mediaType,
                                        preferredTrackID: kCMPersistentTrackID_Invalid)
        }
        func insert(_ source: AVAssetTrack, into track: AVMutableCompositionTrack,
                    clip: TimelineCore.Clip) {
            // **速度曲线**（v0.8.89）：一段线性变速用分段常速近似——每段按当前
            // 速度取源区间再缩放到同样的时间线长度（piecewise scaleTimeRange）。
            if let rampTo = clip.speedRampTo, clip.duration > 0.05 {
                let startSpeed = max(0.01, clip.speed)
                let endSpeed = max(0.01, rampTo)
                let steps = max(6, Int(clip.duration / 0.08))
                let dt = clip.duration / Double(steps)
                var sourceCursor = clip.sourceStart
                for step in 0..<steps {
                    let progress = (Double(step) + 0.5) / Double(steps)
                    let speed = startSpeed + (endSpeed - startSpeed) * progress
                    let sourceRange = CMTimeRange(
                        start: CMTime(seconds: sourceCursor, preferredTimescale: 600),
                        duration: CMTime(seconds: dt * speed, preferredTimescale: 600))
                    let at = CMTime(seconds: clip.start + Double(step) * dt,
                                    preferredTimescale: 600)
                    do {
                        try track.insertTimeRange(sourceRange, of: source, at: at)
                        // 插入后该段在轨道上是 dt×speed 长，缩到 dt（轨道时间）。
                        track.scaleTimeRange(
                            CMTimeRange(start: at, duration: sourceRange.duration),
                            toDuration: CMTime(seconds: dt, preferredTimescale: 600))
                    } catch {
                        Logger(subsystem: "me.siwi.Desire", category: "video").error(
                            "videopro build: ramp insert failed clip=\(clip.label, privacy: .public) step=\(step) \(error.localizedDescription, privacy: .public)")
                        return
                    }
                    sourceCursor += dt * speed
                }
                return
            }
            let range = CMTimeRange(
                start: CMTime(seconds: clip.sourceStart, preferredTimescale: 600),
                duration: CMTime(seconds: clip.duration * clip.speed, preferredTimescale: 600))
            let at = CMTime(seconds: clip.start, preferredTimescale: 600)
            do {
                try track.insertTimeRange(range, of: source, at: at)
            } catch {
                Logger(subsystem: "me.siwi.Desire", category: "video").error(
                    "videopro build: insert failed clip=\(clip.label, privacy: .public) \(error.localizedDescription, privacy: .public)")
                return
            }
            // 变速：要缩放的是**插进轨道后的那一段**（at 起、源消耗时长），
            // 不是源内 range——at>0 时旧写法缩错区间。
            if clip.speed != 1 {
                track.scaleTimeRange(CMTimeRange(start: at, duration: range.duration),
                                     toDuration: CMTime(seconds: clip.duration,
                                                        preferredTimescale: 600))
            }
        }
        // 音频处理链（v0.9.19 ⑤-1）：带 FX 的片段先把源区间渲染成临时 CAF，
        // 合成时按渲染产物插入（与源区间等价，只是过了 EQ/压缩/限制）。
        var fxAudioURLs: [UUID: URL] = [:]
        for projectTrack in project.tracks
        where projectTrack.kind == .audio || projectTrack.kind == .video {
            for clip in projectTrack.clips {
                guard clip.audioFX?.isActive == true, !clip.still,
                      let url = clip.sourceURL else { continue }
                let consumed = clip.duration * clip.effectiveAverageSpeed
                if let rendered = await AudioFXRenderService.renderedURL(
                    source: url, start: clip.sourceStart, duration: consumed,
                    settings: clip.audioFX!) {
                    fxAudioURLs[clip.id] = rendered
                }
            }
        }
        // 闪避的 sidechain 区间用**全工程所有有声片段**（音频轨 + 视频轨的伴音，静帧除外）。
        let allAudioClips = project.tracks
            .filter { $0.kind == .audio || $0.kind == .video }
            .flatMap(\.clips)
            .filter { !$0.still }
            .sorted { $0.start < $1.start }
        // 轨道 solo/mute/gain（v0.9.29 ⑤-1）：预览与导出共用此构建。
        let anySolo = AudioMixCore.anySolo(in: project)
        for projectTrack in project.tracks where !projectTrack.clips.isEmpty {
            switch projectTrack.kind {
            case .text:
                // 文字片段：预渲染小视频（缺失/内容变化时按需生成）按
                // clip.start 插进**各自的 track**——与视频段同一个 layer 模型。
                for clip in projectTrack.clips.sorted(by: { $0.start < $1.start }) {
                    guard let textVideo = await ensureTextClipVideo(for: clip,
                                                                    renderSize: CGSize(width: 1280, height: 720)),
                          let track = newTrack(.video) else { continue }
                    let asset = AVURLAsset(url: textVideo)
                    guard let source = try? await asset.loadTracks(withMediaType: .video).first else { continue }
                    // 文字小视频从 0 开始、无变速：sourceStart 归零。
                    var textClip = clip
                    textClip.sourceStart = 0
                    textClip.speed = 1
                    insert(source, into: track, clip: textClip)
                    textLayers.append((track, clip))
                }
            case .audio:
                // 不可闻轨（静音或被其他 solo 排除）整条不插入/不加入 audioMix，
                // 避免 AVFoundation 对未列入 mix 的参考轨按默认音量播放。
                let audible = AudioMixCore.isAudible(track: projectTrack, anySolo: anySolo)
                guard audible, let track = newTrack(.audio) else { continue }
                let clipMix = AVMutableAudioMixInputParameters(track: track)
                let trackGain = TimelineCore.trackGainLinear(projectTrack)
                // 闪避的 sidechain 区间用**全工程其他音频片段**（volume > 0，含其他音频轨）；
                // 但插入/音量坡只遍历**本轨片段**——曾把循环变量误换成全工程片段，
                // 结果每条轨都插了一遍别人的片段 → 同一 mix 收到重叠坡 →
                // NSInvalidArgumentException（穿 async 帧 = 主 actor 僵尸，lldb 实证
                // "timeRange of a ramp must not overlap …"）。
                for clip in projectTrack.clips.sorted(by: { $0.start < $1.start }) {
                    guard let url = clip.sourceURL else { continue }
                    // FX 片段：从渲染产物插入（源起点归零，区间与变速语义不变）。
                    let audioURL = fxAudioURLs[clip.id] ?? url
                    var insertClip = clip
                    if fxAudioURLs[clip.id] != nil { insertClip.sourceStart = 0 }
                    let asset = AVURLAsset(url: audioURL)
                    if let source = try? await asset.loadTracks(withMediaType: .audio).first {
                        insert(source, into: track, clip: insertClip)
                    }
                    // 音量自动化：包络/淡变 × 归一化增益 × 闪避，统一出自
                    // TimelineCore.audioRamps——预览与导出听到同一条曲线。
                    var gain = await Self.audioGain(for: clip, url: url)
                    // 整条混音的响度（两遍法的第二遍）+ 轨道增益。
                    gain *= masterGain * trackGain
                    let duckIntervals = allAudioClips
                        .filter { $0.id != clip.id && $0.volume > 0 }
                        .map { (start: $0.start, end: $0.end) }
                    // 坡钳到**该合成轨的实际时域**（素材比片段略短时，坡越界会抛
                    // "timeRange of a ramp must not overlap"），端点音量按比例插值。
                    for ramp in TimelineCore.audioRamps(for: clip, gain: gain,
                                                        duckIntervals: duckIntervals) {
                        Self.addVolumeRamp(ramp, to: clipMix, clampTo: track.timeRange)
                    }
                }
                mixParameters.append(clipMix)
            case .video:
                // **一片段一 track**：同一 track 上的 insertTimeRange 是"插入"
                // 语义（交叠段会把前段尾部推后）——转场交叠必须在不同 track 上
                // 才能叠印（2026-11-10 实测：单 track 方案导出比时间线长 0.5s
                // 且交叉溶解不成立）。
                for clip in projectTrack.clips.sorted(by: { $0.start < $1.start }) {
                    guard let url = clip.sourceURL, let track = newTrack(.video) else { continue }
                    if clip.still {
                        // 图片片段（v0.8.90）：烘焙成静帧小视频段（尺寸 = 降采样后的图片），
                        // 与视频段同一个 layer 模型；画布长边就是降采样上限。
                        let stillSize = project.canvas.map { CGSize(width: $0.width, height: $0.height) }
                            ?? CGSize(width: 1920, height: 1080)
                        guard let still = await ensureStillClipVideo(for: clip, imageURL: url,
                                                                     renderSize: stillSize) else { continue }
                        let asset = AVURLAsset(url: still)
                        guard let source = try? await asset.loadTracks(withMediaType: .video).first else { continue }
                        var stillClip = clip
                        stillClip.sourceStart = 0
                        stillClip.speed = 1
                        insert(source, into: track, clip: stillClip)
                        videoClips.append((track, clip, projectTrack.id))
                        continue
                    }
                    // 预览用代理（若就绪）；导出传空映射 = 原片。
                    let asset = AVURLAsset(url: proxyMap[url.path] ?? url)
                    guard let source = try? await asset.loadTracks(withMediaType: .video).first else { continue }
                    insert(source, into: track, clip: clip)
                    videoClips.append((track, clip, projectTrack.id))
                    // 伴音（v0.8.90 修复存量缺陷）：视频片段自带的音轨此前**从未**进过
                    // 合成——预览与导出里的视频片段都是静音的（只有音频轨片段有声）。
                    // 音轨从**原片**取（代理不保证时长/音轨一致），一片段一条混音轨。
                    // **同一文件必须复用同一个 AVAsset 实例**：同一 URL 开两个实例、各取
                    // 一条轨插进同一个合成会报 -12780（最小宿主实证）——无代理时视频也
                    // 用的这个实例，有代理时视频走代理文件、音频走原片（不同 URL 不冲突）。
                    let audioURL = fxAudioURLs[clip.id] ?? url
                    var audioClip = clip
                    if fxAudioURLs[clip.id] != nil { audioClip.sourceStart = 0 }
                    let audioAsset = audioURL == url
                        ? (proxyMap[url.path] == nil ? asset : AVURLAsset(url: url))
                        : AVURLAsset(url: audioURL)
                    let trackAudible = AudioMixCore.isAudible(track: projectTrack, anySolo: anySolo)
                    if trackAudible,
                       let audioSource = try? await audioAsset.loadTracks(withMediaType: .audio).first,
                       let mixTrack = newTrack(.audio) {
                        insert(audioSource, into: mixTrack, clip: audioClip)
                        let mix = AVMutableAudioMixInputParameters(track: mixTrack)
                        let clipGain = await Self.audioGain(for: clip, url: url)
                        let gain = clipGain * masterGain * TimelineCore.trackGainLinear(projectTrack)
                        let duckIntervals = allAudioClips
                            .filter { $0.id != clip.id && $0.volume > 0 }
                            .map { (start: $0.start, end: $0.end) }
                        let crossfade = TimelineCore.autoCrossfade(for: clip, in: project)
                        for ramp in TimelineCore.audioRamps(
                            for: clip, gain: gain, duckIntervals: duckIntervals,
                            crossfadeIn: crossfade.incoming,
                            crossfadeOut: crossfade.outgoing) {
                            Self.addVolumeRamp(ramp, to: mix, clampTo: mixTrack.timeRange)
                        }
                        mixParameters.append(mix)
                    }
                }
            }
        }
        var audioMix: AVMutableAudioMix?
        if !mixParameters.isEmpty {
            let mix = AVMutableAudioMix()
            mix.inputParameters = mixParameters
            audioMix = mix
        }
        let clipsForVideo = videoClips
        let layersForText = textLayers
        // 渲染基准（v0.8.90）：画布优先；自动画布 = 合成自然尺寸。关键帧的位移
        // 像素按"基准 → 实际渲染尺寸"等比换算，预览缩小后位移与导出一致。
        let naturalSize = await compositionNaturalSize(composition)
        let base = baseRenderSize(project: project, natural: naturalSize)
        let canvas = project.canvas
        // **有一条视频或文字层就要 videoComposition**：多轨叠印（转场交叠/
        // 文字层）全靠它；此前这个构造器被 `audioMix == nil` 连带置空，
        // 纯视频工程（无音轨）的转场/旋转/文字根本进不了导出。
        let configBuilder: ((CGSize) -> AVVideoComposition.Configuration)? =
            (clipsForVideo.isEmpty && layersForText.isEmpty) ? nil : { renderSize in
                Self.buildVideoConfiguration(clips: clipsForVideo, textLayers: layersForText,
                                             renderSize: renderSize, base: base, canvas: canvas)
            }
        return (composition, audioMix, configBuilder)
    }

    /// 片段的音频增益：LUFS 目标优先（按实际用到的源区间测、真峰值 ≤ −1 dBTP 约束），
    /// 其次峰值归一化，都没有 = 1。
    private nonisolated static func audioGain(for clip: TimelineCore.Clip, url: URL) async -> Double {
        if let target = TimelineCore.clampLoudnessTarget(clip.loudnessTarget) {
            let consumed = clip.duration * clip.effectiveAverageSpeed
            if let loud = await AudioLoudness.measure(url: url, start: clip.sourceStart, length: consumed) {
                let decibels = LoudnessCore.normalizationGain(
                    integrated: loud.integrated, truePeak: loud.truePeak, target: target)
                return pow(10, decibels / 20)
            }
            return 1
        }
        if let target = clip.normalizeDBFS {
            if let analysis = await AudioAnalysis.analyze(url: url) {
                return AudioAnalysis.gain(peakDBFS: analysis.peakDBFS, targetDBFS: target)
            }
        }
        return 1
    }

    /// 渲染基准尺寸：画布优先；自动画布（nil）= 合成自然尺寸（旧行为）。
    nonisolated static func baseRenderSize(project: TimelineCore.Project, natural: CGSize) -> CGSize {
        if let canvas = project.canvas {
            return CGSize(width: canvas.width, height: canvas.height)
        }
        return natural
    }

    /// 视频配置：旋转（transform）+ 相邻交叠段的交叉溶解（转场）。
    /// **按时间轴切段生成 instructions**：AVVideoComposition 要求 instructions
    /// 连续且不重叠，交叠区间必须拆成 [前段][交叠][后段]；每段内活动图层集合
    /// 不变，转场段给后段图层挂 opacity 0→1 坡。图层顺序 = 数组顺序，
    /// 后加的在上面（文字层追加在视频层之后）。
    private nonisolated static func buildVideoConfiguration(
        clips: [(track: AVMutableCompositionTrack, clip: TimelineCore.Clip, trackID: UUID)],
        textLayers: [(track: AVMutableCompositionTrack, clip: TimelineCore.Clip)] = [],
        renderSize: CGSize, base: CGSize, canvas: TimelineCore.Canvas?) -> AVVideoComposition.Configuration {
        var config = AVVideoComposition.Configuration()
        config.renderSize = renderSize
        // 帧率：画布优先（24/25/30/50/60）；自动画布沿用 30（旧行为）。
        config.frameDuration = CMTime(value: 1, timescale: CMTimeScale(canvas?.frameRate ?? 30))
        // 画布背景色（留边区域）：nil = 引擎默认黑。**`AVVideoComposition.Configuration`
        // 没有背景色**——它挂在每条指令的 Configuration 上（下方按区间设置：闪黑/闪白
        // 转场区间内换成转场底色）。

        // **显式声明合成色彩空间（709）**：内置合成器与调色合成器（CI）必须用同
        // 一个矩阵折算源帧，否则同一素材在两条路径下饱和色差 ~20/255（identity
        // LUT 对照实测）；源是 601 时由引擎按此转换。
        config.colorPrimaries = AVVideoColorPrimaries_ITU_R_709_2
        config.colorTransferFunction = AVVideoTransferFunction_ITU_R_709_2
        config.colorYCbCrMatrix = AVVideoYCbCrMatrix_ITU_R_709_2
        let videoSorted = clips.sorted { $0.clip.start < $1.clip.start }
        // 每个片段的"入场转场"时长（前段尾部与它交叠的部分）：该片段
        // 在交叠区间里从透明淡入。
        var incoming: [UUID: Double] = [:]
        var incomingTypes: [UUID: TimelineCore.TransitionType] = [:]
        // 出场转场（v0.8.90）：前片段 id → (后片段起点, 交叠时长, 类型)。
        var outgoing: [UUID: (start: Double, duration: Double, type: TimelineCore.TransitionType)] = [:]
        if videoSorted.count > 1 {
            for index in 1..<videoSorted.count {
                let prevEntry = videoSorted[index - 1]
                let cur = videoSorted[index].clip
                let prev = prevEntry.clip
                // 同一工程轨才算转场：另一条视频轨上交叠的片段是叠层（logo/贴纸），
                // 不该按交叠时长淡入（E61：logo 在 1s 处只有 60% 不透明度）。
                guard prevEntry.trackID == videoSorted[index].trackID else { continue }
                let overlap = max(0, prev.end - cur.start)
                if overlap > 0.05 {
                    incoming[cur.id] = overlap
                    let type = cur.incomingTransition ?? .dissolve
                    incomingTypes[cur.id] = type
                    outgoing[prev.id] = (cur.start, overlap, type)
                }
            }
        }
        var boundaries: Set<Int> = []
        func addBoundary(_ seconds: Double) {
            boundaries.insert(Int((max(0, seconds) * 600).rounded()))
        }
        // 指令必须从 0 起连续覆盖（工程开头有空格时也要有黑场指令）。
        addBoundary(0)
        for entry in videoSorted { addBoundary(entry.clip.start); addBoundary(entry.clip.end) }
        for (_, clip) in textLayers { addBoundary(clip.start); addBoundary(clip.end) }
        // 转场终点也要是指令边界：闪黑/闪白只在该区间换底色。
        for (id, overlap) in incoming {
            if let entry = videoSorted.first(where: { $0.clip.id == id }) {
                addBoundary(entry.clip.start + overlap)
            }
        }
        let ticks = boundaries.sorted()
        guard ticks.count >= 2 else { return config }
        // **z 顺序 = 数组顺序，索引 0 在最上层**（独立宿主实测：红在前
        // 输出纯红）。所以文字层排最前（盖住视频）；视频层按时间倒序
        // （转场时后段在上，淡入才看得见）。
        // 活跃判定的容差 = 一个刻度再加余量（v0.8.91 修）：区间边界是 1/600s 取整后的值，
        // 可能比片段的精确终点晚 ~0.8ms——容差 1e-6 时片段在自己的最后一个区间里被判成
        // "不活跃"，整段黑屏（讲解视频 E67 首跑：四个静帧只活了一个，恰好是两端都向内
        // 取整的那一个）。界面编辑的时间都在刻度上，所以此前没暴露。
        let activeTolerance = 1.0 / 600.0 + 1e-6
        func activeText(_ t0: Double, _ t1: Double) -> [(track: AVMutableCompositionTrack, clip: TimelineCore.Clip)] {
            textLayers.filter { $0.clip.start <= t0 + activeTolerance && $0.clip.end >= t1 - activeTolerance }
        }
        func activeVideo(_ t0: Double, _ t1: Double) -> [(track: AVMutableCompositionTrack, clip: TimelineCore.Clip)] {
            videoSorted.reversed()
                .filter { $0.clip.start <= t0 + activeTolerance && $0.clip.end >= t1 - activeTolerance }
                .map { (track: $0.track, clip: $0.clip) }
        }
        func range(_ t0: Double, _ t1: Double) -> CMTimeRange {
            CMTimeRange(start: CMTime(seconds: t0, preferredTimescale: 600),
                        end: CMTime(seconds: t1, preferredTimescale: 600))
        }
        // 该区间的底色：闪黑/闪白转场区间内用转场底色，否则画布底色。
        // v0.9.27 ⑤-1：透明画布返回 alpha 0（保留留边/底色的透明度）。
        func backgroundFor(_ t0: Double, _ t1: Double) -> (red: Double, green: Double, blue: Double, alpha: Double)? {
            for (_, transition) in outgoing {
                if let color = transition.type.backgroundColor,
                   t0 >= transition.start - 1e-6, t1 <= transition.start + transition.duration + 1e-6 {
                    return (color.red, color.green, color.blue, 1)
                }
            }
            if canvas?.backgroundIsTransparent == true {
                return (0, 0, 0, 0)
            }
            return canvas?.backgroundComponents.map { ($0.red, $0.green, $0.blue, 1) }
        }
        func gradedBackgroundFor(_ t0: Double, _ t1: Double) -> GradedBackground? {
            backgroundFor(t0, t1).map {
                GradedBackground(red: $0.red, green: $0.green, blue: $0.blue, alpha: $0.alpha)
            }
        }
        func cgBackgroundFor(_ t0: Double, _ t1: Double) -> CGColor? {
            backgroundFor(t0, t1).map {
                CGColor(red: $0.red, green: $0.green, blue: $0.blue, alpha: $0.alpha)
            }
        }
        // 有片段带调色 → 自定义合成器（CI 逐层调色后再合成）；否则内置路径不变。
        // 调色或混合模式任一存在 → 自定义合成器（内置合成器只有 source-over）。
        // v0.9.27 ⑤-1：透明画布强制走自定义合成器，逐层保留 alpha（内置路径会给不透明底）。
        let graded = videoSorted.contains {
            $0.clip.colorGrade != nil || ($0.clip.blend ?? .normal) != .normal
                || ($0.clip.chromaKey?.enabled ?? false)
                || ($0.clip.deflicker?.gains?.isEmpty == false)
        } || textLayers.contains {
            $0.clip.colorGrade != nil || ($0.clip.blend ?? .normal) != .normal
                || ($0.clip.chromaKey?.enabled ?? false)
                || ($0.clip.deflicker?.gains?.isEmpty == false)
        } || canvas?.backgroundIsTransparent == true
        if graded {
            config.customVideoCompositorClass = GradedVideoCompositor.self
            // 自定义合成器自己铺底色（不读 config.backgroundColor）。
            var instructions: [any AVVideoCompositionInstructionProtocol] = []
            for index in 0..<(ticks.count - 1) {
                let t0 = Double(ticks[index]) / 600
                let t1 = Double(ticks[index + 1]) / 600
                guard t1 > t0 else { continue }
                var layers: [GradedCompositionInstruction.Layer] = []
                for (track, clip) in activeText(t0, t1) {
                    layers.append(gradedLayer(track: track, clip: clip, incomingOverlap: 0,
                                              t0: t0, t1: t1, renderSize: renderSize, base: base))
                }
                for (track, clip) in activeVideo(t0, t1) {
                    layers.append(gradedLayer(track: track, clip: clip,
                                              incomingOverlap: incoming[clip.id] ?? 0,
                                              t0: t0, t1: t1, renderSize: renderSize, base: base,
                                              incomingType: incomingTypes[clip.id] ?? .dissolve,
                                              outgoing: outgoing[clip.id]))
                }
                instructions.append(GradedCompositionInstruction(timeRange: range(t0, t1),
                                                                  layers: layers,
                                                                  background: gradedBackgroundFor(t0, t1)))
            }
            if !instructions.isEmpty {
                config.instructions = instructions
            }
            return config
        }
        var instructions: [AVVideoCompositionInstruction] = []
        for index in 0..<(ticks.count - 1) {
            let startTick = ticks[index], endTick = ticks[index + 1]
            guard endTick > startTick else { continue }
            let t0 = Double(startTick) / 600
            let t1 = Double(endTick) / 600
            var layers: [AVVideoCompositionLayerInstruction] = []
            for (track, clip) in activeText(t0, t1) {
                layers.append(AVVideoCompositionLayerInstruction(configuration: layerConfiguration(
                    track: track, clip: clip, incomingOverlap: 0, t0: t0, t1: t1,
                    renderSize: renderSize, base: base)))
            }
            for (track, clip) in activeVideo(t0, t1) {
                layers.append(AVVideoCompositionLayerInstruction(configuration: layerConfiguration(
                    track: track, clip: clip, incomingOverlap: incoming[clip.id] ?? 0,
                    t0: t0, t1: t1, renderSize: renderSize, base: base,
                    incomingType: incomingTypes[clip.id] ?? .dissolve,
                    outgoing: outgoing[clip.id])))
            }
            var instructionConfig = AVVideoCompositionInstruction.Configuration(
                layerInstructions: layers, timeRange: range(t0, t1))
            instructionConfig.backgroundColor = cgBackgroundFor(t0, t1)
            instructions.append(AVVideoCompositionInstruction(configuration: instructionConfig))
        }
        if !instructions.isEmpty {
            config.instructions = instructions
        }
        return config
    }

    /// 调色合成器的图层：采样 + 调色 + LUT（读不出 LUT 时记日志、按无 LUT 处理）。
    private nonisolated static func gradedLayer(track: AVMutableCompositionTrack, clip: TimelineCore.Clip,
                                                incomingOverlap: Double, t0: Double, t1: Double,
                                                renderSize: CGSize, base: CGSize,
                                                incomingType: TimelineCore.TransitionType = .dissolve,
                                                outgoing: (start: Double, duration: Double,
                                                           type: TimelineCore.TransitionType)? = nil)
        -> GradedCompositionInstruction.Layer {
        var lut: TimelineCore.ColorLUT?
        if let grade = clip.colorGrade, !grade.lutPath.isEmpty {
            do {
                lut = try ColorGrading.loadLUT(path: grade.lutPath)
            } catch {
                Logger(subsystem: "me.siwi.Desire", category: "video").error(
                    "videopro lut: load failed \(grade.lutPath, privacy: .public): \(String(describing: error), privacy: .public)")
            }
        }
        let natural = track.naturalSize
        let cropRect = Self.cropRect(for: clip, natural: natural)
        let chromaCube: Data? = {
            guard let key = clip.chromaKey, key.enabled,
                  let settings = VideoChromaCore.Settings(hex: key.colorHex,
                                                          similarity: key.similarity,
                                                          smoothness: key.smoothness,
                                                          spill: key.spill) else { return nil }
            return VideoChromaCore.cube(settings).data
        }()
        return GradedCompositionInstruction.Layer(
            trackID: track.trackID,
            samples: layerSamples(natural: Self.effectiveSize(natural, cropRect: cropRect), clip: clip,
                                  incomingOverlap: incomingOverlap, t0: t0, t1: t1,
                                  renderSize: renderSize, base: base,
                                  incomingType: incomingType, outgoing: outgoing),
            grade: clip.colorGrade, lut: lut,
            cropRect: cropRect.map { GradedCropRect(x: $0.minX, y: $0.minY,
                                                     width: $0.width, height: $0.height) },
            chromaCube: chromaCube,
            blend: clip.blend ?? .normal,
            mask: clip.mask,
            deflickerGains: clip.deflicker?.clampedGains(),
            deflickerInterval: clip.deflicker?.sampleInterval ?? 0.25,
            deflickerSourceStart: clip.sourceStart,
            deflickerTimelineStart: clip.start,
            deflickerTimelineDuration: clip.duration,
            deflickerSpeed: clip.speed,
            deflickerFadeIn: clip.clampedFadeIn,
            deflickerFadeOut: clip.clampedFadeOut)
    }

    /// 裁切矩形（源像素、AVF 坐标：左上原点）；不裁 → nil。
    private nonisolated static func cropRect(for clip: TimelineCore.Clip, natural: CGSize) -> CGRect? {
        guard let crop = clip.crop, !crop.isEmpty, natural.width > 0, natural.height > 0 else { return nil }
        let rect = crop.rect(width: Double(natural.width), height: Double(natural.height))
        return CGRect(x: rect.x, y: rect.y, width: rect.width, height: rect.height)
    }

    /// 裁切后的有效源尺寸。
    private nonisolated static func effectiveSize(_ natural: CGSize, cropRect: CGRect?) -> CGSize {
        guard let cropRect else { return natural }
        return CGSize(width: cropRect.width, height: cropRect.height)
    }

    // MARK: - 文字片段小视频（ProRes 4444 alpha，叠加层）

    /// 文字小视频目录。**文件名 = 内容键**（clip id + 文本 + 时长 + 尺寸）：
    /// 改文案/裁剪时长后自动换新文件，同内容复用；不会出现"改了字还播旧片"。
    private nonisolated static func textClipVideoURL(for clip: TimelineCore.Clip,
                                                      renderSize: CGSize) -> URL {
        let dir = StorageRoot.directory
            .appendingPathComponent("VideoProTextClips", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let key = "\(clip.id.uuidString)|\(Int(renderSize.width))x\(Int(renderSize.height))|"
            + String(format: "%.3f", clip.duration) + "|" + (clip.text ?? "")
            + "|" + (clip.titleStyle ?? .legacy).clamped().cacheKey
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in key.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100_0000_01b3
        }
        return dir.appendingPathComponent(
            String(clip.id.uuidString.prefix(8)) + "-" + String(hash, radix: 16) + ".mov")
    }

    /// 已落盘的成品是否可用（0 字节/半截文件不复用——上一次崩溃的残件
    /// 拿进合成会让文字层静默消失）。
    private nonisolated static func textClipVideoReady(_ url: URL) -> Bool {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attrs[.size] as? Int64 else { return false }
        return size > 1024
    }

    /// 重媒体写入的串行门（文字小视频 ProRes 编码）：并发开多个编码会话会偶发
    /// 失败（见 AsyncGate 注释与导出诊断日志 `tracks=[]` 实证）。
    nonisolated private static let mediaWriteGate = AsyncGate()

    /// 同内容生成的单飞账本：预览重建与导出会**并发**走到同一个文字片段
    /// （addtext 提交触发 rebuildPreview，紧接 export 又跑一遍 buildComposition）。
    /// 没有这层时两个 AVAssetWriter 写同一个 URL：后者重开文件，session 起不来，
    /// appendPixelBuffer 抛 NSInternalInconsistencyException → 穿 async 帧杀进程
    /// （2026-11-10 实测崩溃栈实证）。共享同一个 Task 即可。
    private nonisolated static let textClipGate = NSLock()
    nonisolated(unsafe) private static var textClipTasks: [String: Task<URL?, Never>] = [:]

    /// 同步门：async 上下文里直接 lock/unlock 会吃 "unavailable from
    /// asynchronous contexts"（Swift 6 是错误），包一层同步函数即可。
    private nonisolated static func withTextClipGate<T>(_ body: () -> T) -> T {
        textClipGate.lock()
        defer { textClipGate.unlock() }
        return body()
    }

    private nonisolated static func ensureTextClipVideo(for clip: TimelineCore.Clip,
                                                        renderSize: CGSize) async -> URL? {
        let url = textClipVideoURL(for: clip, renderSize: renderSize)
        if textClipVideoReady(url) { return url }
        let key = url.lastPathComponent
        let task: Task<URL?, Never> = withTextClipGate {
            if let running = textClipTasks[key] { return running }
            let created = Task.detached(priority: .userInitiated) { () -> URL? in
                // **重试必须在单飞任务内部**：放在外面的话，预览与导出两个调用者
                // 会各自重试，两个 AVAssetWriter 同时写同一个 .partial 文件——
                // 第二个开始 append 就失败（实测 frame=44 挂住、frame=9 连续失败）。
                if let first = await generateTextClipVideo(for: clip, renderSize: renderSize, url: url) {
                    return first
                }
                return await generateTextClipVideo(for: clip, renderSize: renderSize, url: url)
            }
            textClipTasks[key] = created
            return created
        }
        let result = await task.value
        withTextClipGate { textClipTasks[key] = nil }
        if result == nil {
            Logger(subsystem: "me.siwi.Desire", category: "video").fault(
                "text clip render failed after retry: \(clip.id.uuidString, privacy: .public)")
        }
        return result
    }

    /// 生成文字小视频（ProRes 4444 带 alpha；淡入淡出画进帧）。
    private nonisolated static func generateTextClipVideo(for clip: TimelineCore.Clip,
                                                          renderSize: CGSize,
                                                          url: URL) async -> URL? {
        let duration = max(0.2, clip.duration)
        let fadeIn = min(0.2, duration / 4)
        let fadeOut = min(0.2, duration / 4)
        return await writeClipVideo(url: url, renderSize: renderSize,
                                    codec: .appleProRes4444XQ, fileType: .mov, fps: 24,
                                    duration: duration, label: "text") { context, size, seconds in
            var opacity = 1.0
            if seconds < fadeIn { opacity = seconds / fadeIn }
            if seconds > duration - fadeOut { opacity = max(0, (duration - seconds) / fadeOut) }
            // 标题样式（v0.8.89）：按 titleStyle 排版/描边/阴影/背景；
            // 旧工程（nil）走 legacy 样式 = 历史观感。
            TitleRenderer.draw(clip, in: context, renderSize: size, opacity: opacity,
                               time: seconds, duration: duration)
        }
    }

    /// 图片片段的小视频（v0.8.90）：静态图逐帧写进编码器——无 alpha 用 H.264
    /// （小、快），带 alpha（logo/贴纸）用 ProRes 4444 保透明。尺寸 = 降采样后的
    /// 图片尺寸（≤ 2× 画布），图层再按 fit/fill 适配进画布。
    private nonisolated static func generateStillClipVideo(for clip: TimelineCore.Clip,
                                                            imageURL: URL,
                                                            renderSize: CGSize,
                                                            url: URL) async -> URL? {
        // 长边上限 = 画布长边（图层最多按 fill 铺满画布，再大没有收益）。
        guard let image = downsampledImage(at: imageURL,
                                           maxPixel: max(renderSize.width, renderSize.height)) else {
            Logger(subsystem: "me.siwi.Desire", category: "video").error(
                "still clip: cannot decode \(imageURL.lastPathComponent, privacy: .public)")
            return nil
        }
        // 编码器要求偶数尺寸：把图居中画在偶数画布上（差 1px 时拉伸半像素，肉眼不可见）。
        let width = max(2, image.width + image.width % 2)
        let height = max(2, image.height + image.height % 2)
        guard let context = CGContext(data: nil, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return nil
        }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let frames = context.makeImage() else { return nil }
        let alpha = frames.alphaInfo
        let hasAlpha = alpha != .none && alpha != .noneSkipLast && alpha != .noneSkipFirst
        let imageRef = frames
        let size = CGSize(width: width, height: height)
        return await writeClipVideo(url: url, renderSize: size,
                                    codec: hasAlpha ? .appleProRes4444XQ : .h264,
                                    fileType: .mov, fps: 24,
                                    duration: max(0.2, clip.duration), label: "still") { ctx, sz, _ in
            ctx.draw(imageRef, in: CGRect(origin: .zero, size: sz))
        }
    }

    /// 读图并降采样（`maxPixel` = 长边上限；解码时就缩小，不把 96MP 原图读进内存）。
    nonisolated static func downsampledImage(at url: URL, maxPixel: CGFloat) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: Int(max(16, maxPixel)),
            kCGImageSourceShouldCacheImmediately: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// 图片小视频的缓存键：clip id + 图片修改时间/大小 + 时长 + 尺寸上限。
    private nonisolated static func stillClipVideoURL(for clip: TimelineCore.Clip, imageURL: URL,
                                                       renderSize: CGSize) -> URL {
        let dir = StorageRoot.directory
            .appendingPathComponent("VideoProStillClips", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let attrs = try? FileManager.default.attributesOfItem(atPath: imageURL.path)
        let modified = (attrs?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        let bytes = (attrs?[.size] as? Int64) ?? 0
        let key = "\(clip.id.uuidString)|\(Int(modified))|\(bytes)|"
            + String(format: "%.3f", clip.duration) + "|\(Int(max(renderSize.width, renderSize.height)))"
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in key.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100_0000_01b3
        }
        // 扩展名必须是 AVURLAsset 认识的容器（.mov）：写成自定义后缀时 AVF 读不出轨
        // （E2E 实测：泵 72 帧写完、合成却 tracks=[]）。H.264 与 ProRes 都能进 .mov。
        return dir.appendingPathComponent(
            String(clip.id.uuidString.prefix(8)) + "-" + String(hash, radix: 16) + ".mov")
    }

    /// 图片小视频的落盘位置（编码器按类型定扩展名：成品名只是键，内部再换后缀）。
    private nonisolated static func stillClipVideoReady(_ url: URL) -> Bool {
        textClipVideoReady(url)
    }

    private nonisolated static func ensureStillClipVideo(for clip: TimelineCore.Clip,
                                                         imageURL: URL,
                                                         renderSize: CGSize) async -> URL? {
        let url = stillClipVideoURL(for: clip, imageURL: imageURL, renderSize: renderSize)
        if stillClipVideoReady(url) { return url }
        let key = url.lastPathComponent
        let task: Task<URL?, Never> = withTextClipGate {
            if let running = textClipTasks[key] { return running }
            let created = Task.detached(priority: .userInitiated) { () -> URL? in
                if let first = await generateStillClipVideo(for: clip, imageURL: imageURL,
                                                            renderSize: renderSize, url: url) {
                    return first
                }
                return await generateStillClipVideo(for: clip, imageURL: imageURL,
                                                    renderSize: renderSize, url: url)
            }
            textClipTasks[key] = created
            return created
        }
        let result = await task.value
        withTextClipGate { textClipTasks[key] = nil }
        if result == nil {
            Logger(subsystem: "me.siwi.Desire", category: "video").fault(
                "still clip render failed after retry: \(clip.id.uuidString, privacy: .public)")
        }
        return result
    }

    /// 小视频写入管线（文字/图片共用）：AVAssetWriter + PixelBufferAdaptor + 逐帧
    /// 绘制。先写 .partial，完成后原子改名；编码会话经 `mediaWriteGate` 串行。
    /// **轮询泵，不用 requestMediaDataWhenReady**：回调模式下 ProRes 4444 XQ 到第
    /// 4 帧左右 append 就返回 false（AVFoundation -11800 / OSStatus -16364，最小
    /// 探针对照：同一写入参数下轮询循环 48 帧完好）。回调的调用时序由 AVF 掌控，
    /// 会在 encoder 尚未就绪时把"不可用"当成永久失败。
    private nonisolated static func writeClipVideo(url: URL, renderSize: CGSize,
                                                   codec: AVVideoCodecType, fileType: AVFileType,
                                                   fps: Int, duration: Double, label: String,
                                                   draw: @escaping @Sendable (CGContext, CGSize, Double) -> Void) async -> URL? {
        await mediaWriteGate.acquire()
        defer { mediaWriteGate.release() }
        let partial = url.deletingPathExtension().appendingPathExtension("partial")
        try? FileManager.default.removeItem(at: partial)
        let writer: AVAssetWriter
        do {
            writer = try AVAssetWriter(outputURL: partial, fileType: fileType)
        } catch {
            Logger(subsystem: "me.siwi.Desire", category: "video")
                .error("\(label, privacy: .public) clip writer init failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
        var settings: [String: Any] = [
            AVVideoCodecKey: codec,
            AVVideoWidthKey: renderSize.width,
            AVVideoHeightKey: renderSize.height,
        ]
        if codec == .h264 {
            settings[AVVideoCompressionPropertiesKey] = [
                AVVideoAverageBitRateKey: 12_000_000,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
            ]
        }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.expectsMediaDataInRealTime = false
        writer.add(input)
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: renderSize.width,
                kCVPixelBufferHeightKey as String: renderSize.height,
            ])
        // 顺序敏感：startWriting → 确认进入 .writing → startSession → 才能
        // appendPixelBuffer。少了 session 或 session 没起来时 AVFCore 抛
        // NSInternalInconsistencyException（穿 async 帧 = 进程 abort）。
        guard writer.startWriting(), writer.status == .writing else {
            Logger(subsystem: "me.siwi.Desire", category: "video")
                .error("\(label, privacy: .public) clip writer start failed: \(writer.error?.localizedDescription ?? "status", privacy: .public)")
            return nil
        }
        writer.startSession(atSourceTime: .zero)
        guard writer.status == .writing else {
            Logger(subsystem: "me.siwi.Desire", category: "video").fault(
                "\(label, privacy: .public) clip startSession failed: status=\(writer.status.rawValue) err=\(writer.error?.localizedDescription ?? "nil", privacy: .public)")
            return nil
        }
        let frames = Int(duration * Double(fps))
        nonisolated(unsafe) let inputRef = input
        nonisolated(unsafe) let adaptorRef = adaptor
        let renderSizeRef = renderSize
        await Task.detached(priority: .userInitiated) {
            var frame = 0
            var allocationFailures = 0
            var failed = false
            while frame < frames {
                if Task.isCancelled { break }
                guard inputRef.isReadyForMoreMediaData else {
                    usleep(1_000)
                    continue
                }
                let seconds = Double(frame) / Double(fps)
                var pixelBuffer: CVPixelBuffer?
                if let pool = adaptorRef.pixelBufferPool {
                    CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pixelBuffer)
                }
                if pixelBuffer == nil {
                    CVPixelBufferCreate(nil, Int(renderSizeRef.width), Int(renderSizeRef.height),
                                        kCVPixelFormatType_32BGRA,
                                        [kCVPixelBufferCGBitmapContextCompatibilityKey: true]
                                            as CFDictionary, &pixelBuffer)
                }
                guard let buffer = pixelBuffer else {
                    allocationFailures += 1
                    if allocationFailures > 30 { break }
                    usleep(1_000)
                    continue
                }
                allocationFailures = 0
                CVPixelBufferLockBaseAddress(buffer, [])
                if let context = CGContext(
                    data: CVPixelBufferGetBaseAddress(buffer),
                    width: Int(renderSizeRef.width), height: Int(renderSizeRef.height),
                    bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                    space: CGColorSpaceCreateDeviceRGB(),
                    // **位图信息必须匹配 32BGRA**：premultipliedLast 是 RGBA 布局，
                    // 画进 BGRA 缓冲会红蓝互换（白字看不出来，彩色标题立刻暴雷——
                    // E2E 抽帧逮到：红字导出成蓝字）。premultipliedFirst +
                    // byteOrder32Little = 内存里的 BGRA。
                    bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                        | CGBitmapInfo.byteOrder32Little.rawValue) {
                    context.clear(CGRect(origin: .zero, size: renderSizeRef))
                    draw(context, renderSizeRef, seconds)
                }
                CVPixelBufferUnlockBaseAddress(buffer, [])
                if !adaptorRef.append(buffer, withPresentationTime: CMTime(
                    value: CMTimeValue(frame), timescale: CMTimeScale(fps))) {
                    // append 失败 = 写入器已不可用：立刻收尾走失败路径。
                    failed = true
                    break
                }
                frame += 1
            }
            if frame >= frames || failed || allocationFailures > 30 || Task.isCancelled {
                inputRef.markAsFinished()
            }
            Logger(subsystem: "me.siwi.Desire", category: "video").info(
                "\(label, privacy: .public) clip pump: frames=\(frames) frame=\(frame) failed=\(failed) allocFails=\(allocationFailures)")
        }.value
        // 数据源已 markAsFinished，finishWriting 才只是等编码收尾与落盘。
        await writer.finishWriting()
        guard writer.status == .completed else {
            let ns = writer.error as NSError?
            Logger(subsystem: "me.siwi.Desire", category: "video").fault(
                "\(label, privacy: .public) clip finish failed: status=\(writer.status.rawValue) err=\(ns.map { "\($0.domain)/\($0.code) \($0.localizedDescription) userInfo=\(String(describing: $0.userInfo).prefix(300))" } ?? "nil", privacy: .public) url=\(url.lastPathComponent, privacy: .public)")
            try? FileManager.default.removeItem(at: partial)
            return nil
        }
        // 原子发布：先删旧成品（同内容重生成时很少见），再改名。
        try? FileManager.default.removeItem(at: url)
        do {
            try FileManager.default.moveItem(at: partial, to: url)
        } catch {
            Logger(subsystem: "me.siwi.Desire", category: "video")
                .error("\(label, privacy: .public) clip publish failed: \(error.localizedDescription, privacy: .public)")
            try? FileManager.default.removeItem(at: partial)
            return nil
        }
        return url
    }

    /// 内置合成器的图层指令：单个采样 = 静态 transform；多个采样 = 相邻采样点
    /// 各一段 transform/opacity 坡。**AVF 的 `setTransform(_:at:)` 是阶跃语义
    /// （到下一个设置点前保持；E2E 抽帧实证线性动画纹丝不动），相邻采样点之间
    /// 必须用 `addTransformRamp`**。
    private nonisolated static func layerConfiguration(
        track: AVMutableCompositionTrack, clip: TimelineCore.Clip,
        incomingOverlap: Double, t0: Double, t1: Double,
        renderSize: CGSize, base: CGSize,
        incomingType: TimelineCore.TransitionType = .dissolve,
        outgoing: (start: Double, duration: Double, type: TimelineCore.TransitionType)? = nil)
        -> AVVideoCompositionLayerInstruction.Configuration {
        var layer = AVVideoCompositionLayerInstruction.Configuration(assetTrack: track)
        let natural = track.naturalSize
        let cropRect = Self.cropRect(for: clip, natural: natural)
        let effective = Self.effectiveSize(natural, cropRect: cropRect)
        // 裁切（v0.8.90）：裁掉的区域不能靠位移藏——内置合成器用图层裁切矩形。
        if let cropRect {
            layer.setCropRectangle(cropRect, at: .zero)
        }
        let samples = layerSamples(natural: effective, clip: clip,
                                   incomingOverlap: incomingOverlap, t0: t0, t1: t1,
                                   renderSize: renderSize, base: base,
                                   sourceCenter: cropRect.map { CGPoint(x: $0.midX, y: $0.midY) },
                                   incomingType: incomingType, outgoing: outgoing)
        layer.setTransform(samples[0].transform, at: CMTime(value: Int64(samples[0].tick), timescale: 600))
        // 擦除转场：裁切矩形坡（有效坐标 → 源坐标：叠在静态裁切矩形上；nil = 全露）。
        let originX = cropRect?.minX ?? 0
        let originY = cropRect?.minY ?? 0
        func sourceRect(_ wipe: GradedCropRect?) -> CGRect {
            guard let wipe else {
                return CGRect(x: originX, y: originY, width: effective.width, height: effective.height)
            }
            return CGRect(x: wipe.x + originX, y: wipe.y + originY, width: wipe.width, height: wipe.height)
        }
        if samples.contains(where: { $0.wipe != nil }) {
            var previousWipe = sourceRect(samples[0].wipe)
            var previousTick = samples[0].tick
            layer.setCropRectangle(previousWipe, at: CMTime(value: Int64(previousTick), timescale: 600))
            for sample in samples.dropFirst() where sample.tick > previousTick {
                let rect = sourceRect(sample.wipe)
                if rect != previousWipe {
                    let range = CMTimeRange(start: CMTime(value: Int64(previousTick), timescale: 600),
                                            end: CMTime(value: Int64(sample.tick), timescale: 600))
                    layer.addCropRectangleRamp(.init(timeRange: range, start: previousWipe, end: rect))
                    previousWipe = rect
                }
                previousTick = sample.tick
            }
        }
        var previous = samples[0]
        for sample in samples.dropFirst() {
            guard sample.tick > previous.tick else { continue }
            let range = CMTimeRange(start: CMTime(value: Int64(previous.tick), timescale: 600),
                                    end: CMTime(value: Int64(sample.tick), timescale: 600))
            layer.addTransformRamp(.init(timeRange: range, start: previous.transform, end: sample.transform))
            layer.addOpacityRamp(.init(timeRange: range, start: previous.opacity, end: sample.opacity))
            previous = sample
        }
        return layer
    }

    /// 音量坡写入（钳到轨道时域、端点插值、跳过非有限值）。
    private nonisolated static func addVolumeRamp(
        _ ramp: (start: Double, end: Double, from: Double, to: Double),
        to mix: AVMutableAudioMixInputParameters, clampTo range: CMTimeRange) {
        guard ramp.from.isFinite, ramp.to.isFinite, range.duration.seconds > 0 else { return }
        let trackStart = range.start.seconds
        let trackEnd = range.end.seconds
        let start = max(ramp.start, trackStart)
        let end = min(ramp.end, trackEnd)
        guard end > start + 1e-4 else { return }
        let span = max(1e-9, ramp.end - ramp.start)
        func value(at time: Double) -> Float {
            let f = min(1, max(0, (time - ramp.start) / span))
            return Float(ramp.from + (ramp.to - ramp.from) * f)
        }
        mix.setVolumeRamp(fromStartVolume: value(at: start), toEndVolume: value(at: end),
                          timeRange: CMTimeRange(
                            start: CMTime(seconds: start, preferredTimescale: 600),
                            end: CMTime(seconds: end, preferredTimescale: 600)))
    }

    /// 图层采样（内置合成器与调色合成器共用）：时间线切段 [t0, t1] 内各时刻的
    /// transform/opacity。无关键帧且无入场转场 = 只采 t0 一个点；linear 段只在
    /// 关键帧处设值，非 linear 缓动按 30fps 采样近似（分段线性），hold 在跳变帧
    /// 前一 tick 补一个采样点保住"保持"。不透明度 = 关键帧值 × 入场转场因子
    /// （交叉溶解淡入与不透明度关键帧可叠加）。
    /// `sourceCenter`：有效画面中心在**源坐标系**里的位置——内置合成器的裁切矩形
    /// 不搬原点（裁完仍在源坐标里），要传裁切矩形中心；CI 路径裁完已归零，传 nil。
    /// 转场（v0.8.90）：`incoming` = 本片段入场转场区间与类型，`outgoing` = 本片段
    /// 出场（与后片段交叠）区间与类型；按 `TimelineCore.transitionFrame` 在渲染空间
    /// 叠加透明度/位移/缩放，擦除转场另给每个采样一个可见区（有效源坐标）。
    private nonisolated static func layerSamples(natural: CGSize, clip: TimelineCore.Clip,
                                                 incomingOverlap: Double, t0: Double, t1: Double,
                                                 renderSize: CGSize, base: CGSize,
                                                 sourceCenter: CGPoint? = nil,
                                                 incomingType: TimelineCore.TransitionType = .dissolve,
                                                 outgoing: (start: Double, duration: Double,
                                                            type: TimelineCore.TransitionType)? = nil)
        -> [GradedLayerSample] {
        let keyframes = clip.keyframes ?? []
        let startTick = Int((t0 * 600).rounded())
        let endTick = Int((t1 * 600).rounded())
        let hasIncoming = incomingOverlap > 0
        guard !keyframes.isEmpty || hasIncoming || outgoing != nil else {
            return [GradedLayerSample(tick: startTick,
                                      transform: layerTransform(natural: natural, clip: clip,
                                                                renderSize: renderSize,
                                                                sourceCenter: sourceCenter),
                                      opacity: 1)]
        }
        var samples: Set<Int> = [startTick, endTick]
        func add(_ seconds: Double) {
            let tick = Int((seconds * 600).rounded())
            if tick >= startTick, tick <= endTick { samples.insert(tick) }
        }
        // 转场区间：起点/中点/终点各一个采样（dip 的折线、push/zoom/wipe 的线性段）。
        if hasIncoming {
            add(clip.start)
            add(clip.start + incomingOverlap / 2)
            add(clip.start + incomingOverlap)
        }
        if let outgoing {
            add(outgoing.start)
            add(outgoing.start + outgoing.duration / 2)
            add(outgoing.start + outgoing.duration)
        }
        // 擦除转场：内置合成器的裁切矩形在采样点之间线性坡，30fps 采样足够平滑
        //（CI 路径按采样插值，同样受益）。
        if hasIncoming, incomingType.needsWipe {
            var cursor = clip.start + 1.0 / 30.0
            while cursor < clip.start + incomingOverlap - 1e-6 {
                add(cursor)
                cursor += 1.0 / 30.0
            }
        }
        for key in keyframes {
            if key.easing == .hold { add(clip.start + key.time - 1.0 / 600) }
            add(clip.start + key.time)
        }
        if keyframes.contains(where: { $0.easing != .linear }) {
            var cursor = t0 + 1.0 / 30.0
            while cursor < t1 - 1e-6 {
                add(cursor)
                cursor += 1.0 / 30.0
            }
        }
        let width = renderSize.width, height = renderSize.height
        /// 在渲染空间绕画布中心缩放、再按画布比例平移（接在图层变换之后）。
        func renderOps(_ transform: CGAffineTransform, offsetX: Double, offsetY: Double,
                       scale: Double) -> CGAffineTransform {
            var updated = transform
            if scale != 1 {
                updated = updated.concatenating(CGAffineTransform(translationX: -width / 2, y: -height / 2))
                updated = updated.concatenating(CGAffineTransform(scaleX: scale, y: scale))
                updated = updated.concatenating(CGAffineTransform(translationX: width / 2, y: height / 2))
            }
            if offsetX != 0 || offsetY != 0 {
                updated = updated.concatenating(CGAffineTransform(
                    translationX: CGFloat(offsetX) * width, y: CGFloat(offsetY) * height))
            }
            return updated
        }
        return samples.sorted().map { tick in
            let time = Double(tick) / 600
            let offset = max(0, min(clip.duration, time - clip.start))
            var transform = keyframes.isEmpty
                ? layerTransform(natural: natural, clip: clip, renderSize: renderSize,
                                 sourceCenter: sourceCenter)
                : keyframedTransform(clip: clip, at: offset, natural: natural,
                                     renderSize: renderSize, base: base,
                                     sourceCenter: sourceCenter)
            var opacity = clip.keyedValue(.opacity, at: offset)
            var wipe: GradedCropRect?
            if hasIncoming {
                let frame = TimelineCore.transitionFrame(incomingType,
                                                         progress: (time - clip.start) / incomingOverlap)
                opacity *= frame.incomingOpacity
                transform = renderOps(transform, offsetX: frame.incomingOffsetX,
                                      offsetY: frame.incomingOffsetY, scale: frame.incomingScale)
                if let rect = TimelineCore.wipeRect(fraction: frame.incomingWipe, type: incomingType,
                                                    width: Double(natural.width), height: Double(natural.height)) {
                    wipe = GradedCropRect(x: rect.x, y: rect.y, width: rect.width, height: rect.height)
                }
            }
            if let outgoing, time >= outgoing.start - 1e-9,
               time <= outgoing.start + outgoing.duration + 1e-9 {
                let frame = TimelineCore.transitionFrame(outgoing.type,
                                                         progress: (time - outgoing.start) / outgoing.duration)
                opacity *= frame.outgoingOpacity
                transform = renderOps(transform, offsetX: frame.outgoingOffsetX,
                                      offsetY: frame.outgoingOffsetY, scale: 1)
            }
            return GradedLayerSample(tick: tick, transform: transform,
                                     opacity: Float(max(0, min(1, opacity))), wipe: wipe)
        }
    }

    /// 关键帧变换（渲染空间）：fit 后绕渲染中心旋转/缩放，再平移 position 像素。
    /// **矩阵语义（本机探针实测，别靠推理）**：`t.translatedBy()` 等是"先做该
    /// 操作、再做 t"；`a.concatenating(b)` 是"先 a 后 b"。所以按执行顺序串起来
    /// 要写 `current.concatenating(op)`——写成 `op.concatenating(current)` 会让
    /// 缩放绕左上角偏出半个画面（E2E 抽帧实证）。
    /// `base` = 渲染基准（画布或自然尺寸）：关键帧 position 的像素值按基准定义，
    /// 实际渲染尺寸（预览缩小/导出缩放）不同时**等比换算**——否则 4K 画布的
    /// 预览（短边 1080）里位移只有导出的一半（v0.8.90）。
    private nonisolated static func keyframedTransform(clip: TimelineCore.Clip,
                                                       at time: Double,
                                                       natural: CGSize,
                                                       renderSize: CGSize,
                                                       base: CGSize,
                                                       sourceCenter: CGPoint? = nil) -> CGAffineTransform {
        let positionScale = base.width > 0 ? renderSize.width / base.width : 1
        var transform = layerTransform(natural: natural, clip: clip, renderSize: renderSize,
                                       sourceCenter: sourceCenter)
        let cx = renderSize.width / 2, cy = renderSize.height / 2
        transform = transform.concatenating(
            CGAffineTransform(translationX: -cx, y: -cy))
        transform = transform.concatenating(
            CGAffineTransform(rotationAngle: CGFloat(clip.keyedValue(.rotation, at: time)) * .pi / 180))
        let scale = CGFloat(max(0.05, clip.keyedValue(.scale, at: time)))
        transform = transform.concatenating(
            CGAffineTransform(scaleX: scale, y: scale))
        transform = transform.concatenating(
            CGAffineTransform(translationX: cx + CGFloat(clip.keyedValue(.positionX, at: time)) * positionScale,
                              y: cy + CGFloat(clip.keyedValue(.positionY, at: time)) * positionScale))
        return transform
    }

    /// 图层变换（v0.8.90 含构图）：先把源画面的**裁切区域中心**挪到原点，按
    /// fit/fill/stretch 缩放，再绕中心旋转 quarterTurns，再在**显示空间**镜像，最后
    /// 落到渲染中心。fill/stretch 超出画布的部分由合成器裁掉。
    /// **矩阵语义（本机探针实测，别靠推理）**：代码里后写的操作先作用于源点——
    /// 所以下面按"显示 → 源"的顺序书写。
    private nonisolated static func layerTransform(natural: CGSize, clip: TimelineCore.Clip,
                                                   renderSize: CGSize,
                                                   sourceCenter: CGPoint? = nil) -> CGAffineTransform {
        var transform = CGAffineTransform.identity
        transform = transform.translatedBy(x: renderSize.width / 2, y: renderSize.height / 2)
        if clip.isFlippedH || clip.isFlippedV {
            transform = transform.scaledBy(x: clip.isFlippedH ? -1 : 1, y: clip.isFlippedV ? -1 : 1)
        }
        let quarter = ((clip.quarterTurns % 4) + 4) % 4
        if quarter != 0 {
            transform = transform.rotated(by: -CGFloat(quarter) * .pi / 2)
        }
        if natural.width > 0, natural.height > 0 {
            // `natural` 是**裁切后的有效尺寸**（裁切本身由各合成器执行：内置 =
            // setCropRectangle，CI = cropped(to:)），这里只做缩放。
            // 旋转 90° 时用交换后的尺寸算构图，避免转完再裁掉两边。
            let rotated = quarter % 2 != 0
            let scales = TimelineCore.framingScales(
                region: (width: rotated ? Double(natural.height) : Double(natural.width),
                         height: rotated ? Double(natural.width) : Double(natural.height)),
                render: (width: Double(renderSize.width), height: Double(renderSize.height)),
                fit: clip.fit ?? .fit)
            if scales.x.isFinite, scales.y.isFinite, scales.x > 0, scales.y > 0 {
                transform = transform.scaledBy(x: CGFloat(scales.x), y: CGFloat(scales.y))
            }
            let center = sourceCenter ?? CGPoint(x: natural.width / 2, y: natural.height / 2)
            transform = transform.translatedBy(x: -center.x, y: -center.y)
            return transform
        }
        transform = transform.translatedBy(x: -natural.width / 2, y: -natural.height / 2)
        return transform
    }

    // MARK: - 导出

    func export() {
        guard !isExporting else { return }
        let snapshot = project
        let height = exportTargetHeight
        let audioOnly = exportAudioOnly
        let preset = VideoExportPresetStore.shared.preset(named: selectedExportPresetName)
        let destination = Self.directDestination(project: snapshot,
                                                 forceAudioOnly: audioOnly,
                                                 preset: preset)
        exportState = .running(0)
        startExportTask(project: snapshot, destination: destination,
                        targetHeight: height, audioOnly: audioOnly,
                        preset: preset, range: TimelineCore.projectRange(snapshot))
    }

    /// 手动重试上一次失败的直接导出（使用失败时的工程快照与目标；不自动重试）。
    func retryExport() {
        guard !isExporting, lastExportFailure?.retryable == true,
              let context = lastExportRetry else { return }
        let preset = context.presetName.flatMap {
            VideoExportPresetStore.shared.preset(named: $0)
        }
        exportState = .running(0)
        startExportTask(project: context.project, destination: context.destination,
                        targetHeight: context.targetHeight, audioOnly: context.audioOnly,
                        preset: preset, range: context.range)
    }

    private func startExportTask(project: TimelineCore.Project,
                                 destination: URL,
                                 targetHeight: Double?,
                                 audioOnly: Bool,
                                 preset: VideoExportPreset?,
                                 range: (start: Double, end: Double)?) {
        let exportJob = JobStore.shared.start(
            title: String(localized: "Timeline export"),
            kind: .media, detail: project.title, source: "videopro")
        let store = self
        lastExportDestination = destination
        lastExportVerified = false
        lastExportObservation = nil
        lastParity = nil
        lastExportFingerprint = nil
        lastExportRange = nil
        exportTask = Task { [weak self] in
            do {
                let result = try await VideoExportAttempt.run(
                    project: project, preset: preset, destination: destination,
                    targetHeight: targetHeight, forceAudioOnly: audioOnly,
                    range: range, jobID: exportJob,
                    progress: { fraction in
                        Task { @MainActor in
                            store.exportState = .running(min(0.99, fraction))
                        }
                    })
                await MainActor.run {
                    JobStore.shared.finish(exportJob, state: .done,
                                           detail: result.destination.lastPathComponent,
                                           artifactURL: result.destination.path)
                    self?.lastExportFailure = nil
                    self?.lastExportVerified = true
                    self?.lastExportObservation = result.observation
                    self?.lastExportDestination = result.destination
                    self?.lastExportRetry = nil
                    self?.lastParity = nil
                    self?.lastExportFingerprint = Self.projectFingerprint(project)
                    self?.lastExportRange = range
                    self?.lastExportPresetName = preset?.name
                    self?.lastExportTargetHeight = targetHeight
                    self?.lastExportAudioOnly = audioOnly
                    self?.exportState = .done(result.destination)
                    if let self, !self.exportHistory.contains(result.destination) {
                        self.exportHistory.insert(result.destination, at: 0)
                        if self.exportHistory.count > 8 {
                            self.exportHistory.removeLast(self.exportHistory.count - 8)
                        }
                    }
                }
            } catch is CancellationError {
                await MainActor.run {
                    let failure = VideoExportDiagnosis.classify(CancellationError())
                    JobStore.shared.finish(exportJob, state: .cancelled, detail: "Cancelled")
                    self?.lastExportFailure = failure
                    self?.lastExportDestination = destination
                    self?.lastExportVerified = false
                    self?.lastExportObservation = nil
                    self?.lastExportRetry = ExportRetryContext(
                        project: project, targetHeight: targetHeight,
                        audioOnly: audioOnly, presetName: preset?.name,
                        destination: destination, range: range)
                    self?.exportState = .idle
                }
            } catch {
                await MainActor.run {
                    let failure = VideoExportDiagnosis.classify(error)
                    JobStore.shared.finish(exportJob, state: .failed,
                                           error: error.localizedDescription)
                    self?.lastExportFailure = failure
                    self?.lastExportDestination = destination
                    self?.lastExportVerified = false
                    self?.lastExportObservation = nil
                    self?.lastExportRetry = ExportRetryContext(
                        project: project, targetHeight: targetHeight,
                        audioOnly: audioOnly, presetName: preset?.name,
                        destination: destination, range: range)
                    self?.exportState = .failed(error.localizedDescription)
                }
            }
        }
    }

    /// 桥/诊断用最近直接导出报告（只含状态与回读元数据，不含工程/视频内容）。
    func exportReport() -> [String: Any] {
        var report: [String: Any] = [
            "state": exportStateWord,
            "verified": lastExportVerified,
        ]
        if let failure = lastExportFailure {
            report.merge(failure.bridgeJSON) { _, new in new }
            if report["error"] == nil, let detail = failure.detail, !detail.isEmpty {
                report["error"] = detail
            }
        }
        if let destination = lastExportDestination {
            report["destination"] = destination.path
        }
        if let observation = lastExportObservation {
            report["fileSize"] = observation.fileSize
            if let duration = observation.durationSeconds {
                report["durationSeconds"] = duration
            }
            report["hasVideo"] = observation.hasVideo
            report["hasAudio"] = observation.hasAudio
            if let size = observation.videoSize {
                report["videoWidth"] = size.width
                report["videoHeight"] = size.height
            }
        }
        report["range"] = rangeSummary()
        report["lastParity"] = lastParity.map { VideoParityCore.bridgeJSON($0) } ?? NSNull()
        report["canParity"] = lastExportVerified && lastExportDestination != nil
            && lastExportFingerprint != nil
        return report
    }

    nonisolated static func projectFingerprint(_ project: TimelineCore.Project) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try? encoder.encode(project)
    }

    /// 运行导出对齐检查（v0.9.34 V-01，opt-in；不阻断/不修改导出）。
    /// destination 缺省用最近一次成功导出；若当前工程相对导出时已改动返回
    /// `stale-export`，不拿旧输出做误导性对比。
    func runParityCheck(destination explicitDestination: URL? = nil,
                        times: [Double]? = nil,
                        maxMeanAbsDiff: Double? = nil,
                        maxAudioDeltaDB: Double? = nil,
                        includeAudio: Bool = true) async throws -> VideoParityCore.Report {
        guard !lastParityRunning else {
            throw VideoParityCore.VideoParityError.invalidQuery
        }
        lastParityRunning = true
        defer { lastParityRunning = false }
        var thresholds = VideoParityCore.Thresholds()
        if let maxMeanAbsDiff { thresholds.maxMeanAbsDiff = maxMeanAbsDiff }
        if let maxAudioDeltaDB { thresholds.maxAudioDeltaDB = maxAudioDeltaDB }
        thresholds = try thresholds.validated()

        let destination: URL
        let context: String
        if let explicitDestination {
            destination = explicitDestination
            context = "explicit-destination"
            guard FileManager.default.fileExists(atPath: destination.path) else {
                throw VideoParityCore.VideoParityError.outputUnreadable
            }
        } else {
            guard lastExportVerified, let dest = lastExportDestination,
                  let fingerprint = lastExportFingerprint else {
                throw VideoParityCore.VideoParityError.noExport
            }
            guard let current = Self.projectFingerprint(project), current == fingerprint else {
                throw VideoParityCore.VideoParityError.staleExport
            }
            destination = dest
            context = "last-export"
        }
        let preset = (lastExportPresetName ?? selectedExportPresetName).isEmpty
            ? nil
            : VideoExportPresetStore.shared.preset(named: lastExportPresetName ?? selectedExportPresetName)
        let targetHeight = lastExportFingerprint != nil ? lastExportTargetHeight : exportTargetHeight
        let audioOnly = lastExportFingerprint != nil ? lastExportAudioOnly : exportAudioOnly
        let range = explicitDestination != nil
            ? effectiveRange
            : (lastExportRange ?? effectiveRange)
        let expectedDuration = VideoExportVerification.expected(
            project: project, preset: preset, targetHeight: targetHeight,
            forceAudioOnly: audioOnly, range: range).durationSeconds
        let sampleTimes = try VideoParityCore.validatedTimes(times, duration: expectedDuration)
        let sourcePaths = Set(project.tracks.flatMap(\.clips).compactMap { $0.sourceURL?.path })
        let usedProxy = lastPreviewSources.contains { !sourcePaths.contains($0) }
        let preview = VideoParityService.PreviewInfo(
            usedProxy: usedProxy,
            width: Int(lastPreviewRenderSize.width.rounded()),
            height: Int(lastPreviewRenderSize.height.rounded()),
            frameRate: Double(project.canvas?.frameRate ?? 30))
        let report = try await VideoParityService.run(
            project: project, destination: destination, preset: preset,
            targetHeight: targetHeight, forceAudioOnly: audioOnly,
            range: range,
            times: sampleTimes, thresholds: thresholds, includeAudio: includeAudio,
            preview: preview, context: context, stale: false)
        lastParity = report
        return report
    }

    private var exportStateWord: String {
        switch exportState {
        case .idle:
            if let failure = lastExportFailure {
                return failure.code == .cancelled ? "cancelled" : "failed"
            }
            return lastExportVerified ? "done" : "idle"
        case .running: return "running"
        case .done: return "done"
        case .failed: return "failed"
        }
    }

    /// 命令/桥直接导出成功后的报告更新（只存状态与回读元数据）。
    func noteExportSuccess(destination: URL,
                           observation: VideoExportDiagnosisCore.Verification.Observation?,
                           range: (start: Double, end: Double)? = nil) {
        lastExportFailure = nil
        lastExportDestination = destination
        lastExportVerified = true
        lastExportObservation = observation
        lastExportRetry = nil
        lastParity = nil
        lastExportRange = range
        lastExportFingerprint = Self.projectFingerprint(project)
        lastExportPresetName = selectedExportPresetName.isEmpty ? nil : selectedExportPresetName
        lastExportTargetHeight = exportTargetHeight
        lastExportAudioOnly = exportAudioOnly
    }

    /// 命令/桥直接导出失败/取消后的诊断记录。
    func noteExportFailure(destination: URL?,
                           failure: VideoExportDiagnosisCore.Failure) {
        lastExportFailure = failure
        if let destination { lastExportDestination = destination }
        lastExportVerified = false
        lastExportObservation = nil
        lastExportRetry = nil
    }

    func cancelExport() {
        exportTask?.cancel()
    }

    // MARK: - 片段导出 GIF / APNG（v0.9.25 ⑤-1）

    func exportAnimation(plan: VideoAnimationExportCore.Plan, to url: URL) {
        guard !isExportingAnimation else { return }
        animationExportState = .running(0)
        let store = self
        animationExportTask = Task { [weak self] in
            do {
                let result = try await store.runAnimationExport(plan: plan, to: url) { fraction in
                    Task { @MainActor in
                        store.animationExportState = .running(min(0.99, fraction))
                    }
                }
                await MainActor.run {
                    self?.animationExportState = .done(result.url)
                }
            } catch is CancellationError {
                await MainActor.run { self?.animationExportState = .idle }
            } catch {
                await MainActor.run { self?.animationExportState = .failed(error.localizedDescription) }
            }
        }
    }

    func cancelAnimationExport() {
        animationExportTask?.cancel()
    }

    func resetAnimationExportState() {
        if case .running = animationExportState { return }
        animationExportState = .idle
    }

    var isExportingAnimation: Bool {
        if case .running = animationExportState { return true }
        return false
    }

    /// 执行一次动画导出（命令/桥与 UI 共用）：进 Jobs 台账，成功后进 exportHistory。
    @discardableResult
    func runAnimationExport(plan: VideoAnimationExportCore.Plan, to url: URL,
                            progress: @escaping @Sendable (Double) -> Void) async throws -> VideoAnimationExporter.Result {
        let snapshot = project
        let job = JobStore.shared.start(
            title: String(localized: "Animation export"), kind: .media,
            detail: "\(plan.format.label) · \(plan.frameCount) frames · \(plan.maxWidth)px",
            source: "videopro")
        do {
            let result = try await VideoAnimationExporter.export(
                project: snapshot, plan: plan, destination: url, progress: progress)
            JobStore.shared.finish(job, state: .done,
                                   detail: "\(result.format.label) · \(result.width)×\(result.height) · \(result.frames) frames",
                                   artifactURL: result.url.path)
            recordExportHistory(result.url)
            return result
        } catch is CancellationError {
            JobStore.shared.finish(job, state: .cancelled, detail: "Cancelled")
            throw CancellationError()
        } catch {
            JobStore.shared.finish(job, state: .failed, error: error.localizedDescription)
            throw error
        }
    }

    // MARK: - 帧序列导出 PNG / JPEG（v0.9.26 ⑤-1）

    func exportFrameSequence(plan: FrameSequenceExportCore.Plan, directory: URL, prefix: String) {
        guard !isExportingFrameSequence else { return }
        frameSequenceExportState = .running(0)
        let store = self
        frameSequenceExportTask = Task { [weak self] in
            do {
                let result = try await store.runFrameSequenceExport(
                    plan: plan, directory: directory, prefix: prefix) { fraction in
                    Task { @MainActor in
                        store.frameSequenceExportState = .running(min(0.99, fraction))
                    }
                }
                await MainActor.run {
                    self?.frameSequenceExportState = .done(result.directory)
                }
            } catch is CancellationError {
                await MainActor.run { self?.frameSequenceExportState = .idle }
            } catch {
                await MainActor.run {
                    self?.frameSequenceExportState = .failed(error.localizedDescription)
                }
            }
        }
    }

    func cancelFrameSequenceExport() {
        frameSequenceExportTask?.cancel()
    }

    func resetFrameSequenceExportState() {
        if case .running = frameSequenceExportState { return }
        frameSequenceExportState = .idle
    }

    var isExportingFrameSequence: Bool {
        if case .running = frameSequenceExportState { return true }
        return false
    }

    /// 执行一次帧序列导出（命令/桥与 UI 共用）：进 Jobs 台账，成功后进 exportHistory。
    @discardableResult
    func runFrameSequenceExport(plan: FrameSequenceExportCore.Plan, directory: URL,
                                prefix: String,
                                progress: @escaping @Sendable (Double) -> Void) async throws -> FrameSequenceExporter.Result {
        let snapshot = project
        let job = JobStore.shared.start(
            title: String(localized: "Frame sequence export"), kind: .media,
            detail: "\(plan.format.label) · \(Int(plan.fps))fps · \(plan.maxWidth.pixelWidth.map(String.init) ?? "source")px · \(plan.frameCount) frames",
            source: "videopro")
        do {
            let result = try await FrameSequenceExporter.export(
                project: snapshot, plan: plan, directory: directory,
                prefix: prefix, progress: progress)
            JobStore.shared.finish(job, state: .done,
                                   detail: "\(result.format.label) · \(result.width)×\(result.height) · \(result.frames) frames · \(result.prefix)",
                                   artifactURL: result.directory.path)
            recordExportHistory(result.directory)
            return result
        } catch is CancellationError {
            JobStore.shared.finish(job, state: .cancelled, detail: "Cancelled")
            throw CancellationError()
        } catch {
            JobStore.shared.finish(job, state: .failed, error: error.localizedDescription)
            throw error
        }
    }

    private func recordExportHistory(_ url: URL) {
        if !exportHistory.contains(url) {
            exportHistory.insert(url, at: 0)
            if exportHistory.count > 8 {
                exportHistory.removeLast(exportHistory.count - 8)
            }
        }
    }

    var isExporting: Bool {
        if case .running = exportState { return true }
        return false
    }

    nonisolated static func export(project: TimelineCore.Project,
                                           progress: @escaping @Sendable (Double) -> Void,
                                           targetHeight: Double? = nil,
                                           forceAudioOnly: Bool = false,
                                           range: (start: Double, end: Double)? = nil) async throws -> URL {
        let destination = directDestination(project: project,
                                            forceAudioOnly: forceAudioOnly, preset: nil)
        let result = try await VideoExportAttempt.run(
            project: project, preset: nil, destination: destination,
            targetHeight: targetHeight, forceAudioOnly: forceAudioOnly,
            range: range, jobID: UUID(), hold: false, progress: progress)
        return result.destination
    }

    /// 直接导出到指定临时路径（统一尝试管线内部使用；落盘/校验由调用方负责）。
    /// v0.9.34 V-01 补：与预设/引擎路径一致走 `composed(for:)`——整轨响度目标
    /// 不再因走 raw 旁路而被静默跳过（对齐 parity 的导出等价参考）。
    nonisolated static func exportRaw(project: TimelineCore.Project,
                                      destination: URL,
                                      progress: @escaping @Sendable (Double) -> Void,
                                      targetHeight: Double? = nil,
                                      forceAudioOnly: Bool = false,
                                      range: (start: Double, end: Double)? = nil) async throws -> URL {
        let (composition, audioMix, videoConfig) = await composed(for: project)
        Logger(subsystem: "me.siwi.Desire", category: "video").info(
            "videopro export: composition duration=\(composition.duration.seconds, format: .fixed(precision: 3), privacy: .public) tracks=\(composition.tracks.map { "\($0.mediaType.rawValue):\($0.timeRange.start.seconds)-\($0.timeRange.end.seconds)" }.joined(separator: ","), privacy: .public)")
        // 空合成 = 素材层没进合成（文字小视频生成失败等）：直接报"渲染失败"，
        // 别把 -11838 这种"不支持对此媒体执行该操作"的复合错误丢给用户，更不许
        // 静默出一段黑片。
        guard !composition.tracks.isEmpty else {
            throw MediaEditError.compositionEmpty
        }
        // 有画面 = 视频轨或文字轨非空（文字片段在合成里就是视频轨）。此前只看
        // 视频轨：纯文字工程被当成"纯音频"走 m4a 预设，导出恒失败（v0.8.89
        // 关键帧 E2E 顺手逮到的存量缺陷）。
        let naturalHasVideo = project.tracks.contains {
            ($0.kind == .video || $0.kind == .text) && !$0.clips.isEmpty
        }
        let hasVideo = naturalHasVideo && !forceAudioOnly
        let session: AVAssetExportSession
        if hasVideo {
            guard let s = AVAssetExportSession(asset: composition,
                                               presetName: AVAssetExportPresetHighestQuality) else {
                throw MediaEditError.engineUnavailable
            }
            session = s
            // 渲染参数（macOS 26 起 AVMutableVideoComposition 已废弃，
            // 新 API = Configuration + 不可变 AVVideoComposition）——旋转/
            // 转场由 buildComposition 的构造器产出，这里只叠文字烧录。
            //
            // **只在真需要 composition 时才 set**（videoConfig 存在 = 有旋转/
            // 转场；或缩放目标；或文字烧录）。无转场直出时 set 一个默认
            // Configuration 会触发 AVFCore 的 ObjC 异常（setVideoComposition:
            // 抛错 → 穿 async 帧就是主 actor 僵尸/进程终止——2026-11-10
            // 崩溃报告 AVFCore __cxa_throw 实证；editTimeline 默认加转场，
            // 所以该路径从没被测过）。
            // 画布工程总是走 videoComposition（尺寸/帧率/背景色由它承载）。
            if videoConfig != nil || targetHeight != nil || project.canvas != nil {
                // 无文字：新 API（Configuration → 不可变 composition）。
                // 无 videoConfig（无旋转/转场）时 Configuration 是空壳——
                // renderSize=.zero / frameDuration=.zero（zero 的 isValid 为
                // true，必须判 positive）——不填全 setVideoComposition: 会抛
                // ObjC 异常。只在真需要（转场/缩放）时构造。
                let natural = await compositionNaturalSize(composition)
                let base = Self.baseRenderSize(project: project, natural: natural)
                var config = videoConfig?(base) ?? AVVideoComposition.Configuration()
                if config.renderSize.width <= 0 || config.renderSize.height <= 0 {
                    config.renderSize = base
                }
                if config.frameDuration.seconds <= 0 {
                    config.frameDuration = CMTime(value: 1,
                                                  timescale: CMTimeScale(project.canvas?.frameRate ?? 30))
                }
                if let targetHeight {
                    if let canvas = project.canvas {
                        // 画布：目标高度按**短边**折算（竖屏 1080×1920 的 1080p
                        // 就是它自己），只缩不放。
                        let size = canvas.exportSize(presetHeight: Int(targetHeight))
                        config.renderSize = CGSize(width: size.width, height: size.height)
                    } else {
                        let ratio = natural.height > 0 ? targetHeight / natural.height : 1
                        config.renderSize = CGSize(width: (natural.width * ratio).rounded(),
                                                   height: targetHeight)
                    }
                }
                session.videoComposition = AVVideoComposition(configuration: config)
            }
        } else {
            guard let s = AVAssetExportSession(asset: composition,
                                               presetName: AVAssetExportPresetAppleM4A) else {
                throw MediaEditError.engineUnavailable
            }
            session = s
        }
        // 变速不变调（频谱算法，质量最高档）；音量/淡变自动化。
        session.audioTimePitchAlgorithm = .spectral
        session.audioMix = audioMix
        if let range {
            session.timeRange = CMTimeRange(
                start: CMTime(seconds: max(0, range.start), preferredTimescale: 600),
                end: CMTime(seconds: max(0.01, range.end), preferredTimescale: 600))
        }
        try? FileManager.default.removeItem(at: destination)
        let stream = session.states(updateInterval: 0.25)
        let watcher = Task {
            for try await state in stream {
                if case .exporting(let value) = state { progress(value.fractionCompleted) }
            }
        }
        defer { watcher.cancel() }
        do {
            try await session.export(to: destination, as: hasVideo ? .mp4 : .m4a)
        } catch {
            // 诊断（永久）：-11838「不支持对此媒体执行该操作」是"复合成的"错误——
            // 记录导出时合成/每个轨道/每段落的真实形态，才定位得了是空轨、超范围
            // 段落还是素材没落盘。
            let trackDump = composition.tracks.map { track in
                let segments = track.segments.map {
                    "\($0.timeMapping.target.start.seconds)-\($0.timeMapping.target.end.seconds)"
                }.joined(separator: ",")
                return "\(track.mediaType.rawValue):\(track.timeRange.start.seconds)-\(track.timeRange.end.seconds) segs=[\(segments)]"
            }.joined(separator: " | ")
            let ns = error as NSError
            Logger(subsystem: "me.siwi.Desire", category: "video").fault(
                "videopro export rejected: \(ns.domain, privacy: .public)/\(ns.code) tracks=[\(trackDump, privacy: .public)] compDuration=\(composition.duration.seconds)")
            throw error
        }
        // 文字片段进导出的方式（v0.8.48 起）：每条文字先渲成带 alpha 的 ProRes 4444
        // 小视频（ensureTextClipVideo，文件名 = 内容键，改文案自动换片），再由
        // buildComposition 叠成视频层——预览重建、直接导出、导出队列、抽帧走的是
        // 同一个 buildComposition，所以导出与预览一致。
        // （2026-11-10 曾写"文字暂不进导出、挪 v0.8.48 批 2"，那是当时的降级；这段注释
        // 留到了 2026-12-04 才改——陈旧注释比没有注释更误导。）
        return destination
    }

    /// 抽当前帧（预览口径，v0.8.89）：把**预览同一条** AVVideoComposition 交给
    /// AVAssetImageGenerator 渲染一张 PNG——Agent/桥「看一眼」与 E2E 的
    /// 「预览抽帧 vs 导出抽帧」对照都走它。
    /// `fullResolution`：按渲染基准尺寸出图（定格要用画布原分辨率），否则预览口径。
    nonisolated static func frameImage(project: TimelineCore.Project, at seconds: Double,
                                       fullResolution: Bool = false)
        async throws -> (data: Data, size: CGSize) {
        let (composition, _, videoConfig) = await buildComposition(project: project)
        let natural = await compositionNaturalSize(composition)
        let base = baseRenderSize(project: project, natural: natural)
        let renderSize = fullResolution ? base
            : previewRenderSize(base, canvas: project.canvas,
                                graded: TimelineCore.needsCustomCompositor(project))
        let generator = AVAssetImageGenerator(asset: composition)
        generator.appliesPreferredTrackTransform = false
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        if let videoConfig {
            generator.videoComposition = AVVideoComposition(configuration: videoConfig(renderSize))
        }
        let cgImage = try await generator.image(at: CMTime(seconds: max(0, seconds),
                                                          preferredTimescale: 600)).image
        let rep = NSBitmapImageRep(cgImage: cgImage)
        guard let data = rep.representation(using: .png, properties: [:]) else {
            throw MediaEditError.engineUnavailable
        }
        return (data, CGSize(width: cgImage.width, height: cgImage.height))
    }

    /// 预览渲染尺寸（`base` = 渲染基准：画布或自然尺寸）。
    /// - 画布工程：**短边**封顶 `maxHeight`（横竖屏一致），只缩不放；
    /// - 自动画布（旧行为不变）：调色工程按高度封顶，非调色原样返回。
    nonisolated static func previewRenderSize(_ base: CGSize, canvas: TimelineCore.Canvas?,
                                              graded: Bool, maxHeight: CGFloat = 1080) -> CGSize {
        if canvas != nil {
            let short = min(base.width, base.height)
            guard short > maxHeight, short > 0 else { return base }
            let scale = maxHeight / short
            return CGSize(width: (base.width * scale / 2).rounded() * 2,
                          height: (base.height * scale / 2).rounded() * 2)
        }
        guard graded, base.height > maxHeight, base.height > 0, base.width > 0 else {
            return base
        }
        let scale = maxHeight / base.height
        return CGSize(width: (base.width * scale / 2).rounded() * 2, height: maxHeight)
    }

    /// 播放基线快照（/videopro/diag；v0.8.89）：预览构建耗时/渲染尺寸、丢帧与停顿
    /// （AVPlayerItemAccessLog）、合成耗时、内存足迹与可用内存。口径：**Release 测**；
    /// Debug 产物只作回归对照。
    func diagnostics() -> [String: Any] {
        var playback: [String: Any] = ["rate": player.rate,
                                       "isPlaying": isPlaying,
                                       "playhead": playhead]
        playback["interactionPreviewRequests"] = interactionPreviewRequests
        playback["interactionPreviewBuilds"] = interactionPreviewBuilds
        let playerTime = player.currentTime().seconds
        if playerTime.isFinite { playback["playerTime"] = playerTime }
        else { playback["playerTime"] = NSNull() }
        playback["clockUpdates"] = playbackClock.updates
        playback["seekQueue"] = seekCoordinator.diagnostics
        if let event = player.currentItem?.accessLog()?.events.last {
            playback["droppedFrames"] = event.numberOfDroppedVideoFrames
            playback["stalls"] = event.numberOfStalls
            playback["observedBitrate"] = event.observedBitrate
        }
        let footprint = ProcessMemory.physFootprintBytes()
        return ["ok": true,
                "session": sessionID.uuidString,
                "duration": TimelineCore.projectDuration(project),
                "tracks": project.tracks.count,
                "canvas": project.canvas.map { ["width": $0.width, "height": $0.height,
                                                "frameRate": $0.frameRate,
                                                "background": $0.background ?? ""] as [String: Any] }
                    ?? NSNull(),
                "clips": project.tracks.reduce(0) { $0 + $1.clips.count },
                "preview": ["buildMs": (lastPreviewBuildMs * 10).rounded() / 10,
                            "renderWidth": Int(lastPreviewRenderSize.width),
                            "renderHeight": Int(lastPreviewRenderSize.height),
                            "graded": TimelineCore.needsCustomCompositor(project),
                            "blends": TimelineCore.hasBlendModes(project),
                            "sources": lastPreviewSources],
                "previewLifecycle": previewDiagnostics(),
                "playback": playback,
                "export": exportStateDescription,
                "exportReport": exportReport(),
                "queue": VideoExportQueue.shared.entries.map { $0.state },
                "exportQueue": VideoExportQueue.shared.entries.map { $0.bridgeJSON },
                "memory": ["footprintMB": footprint.map { Double($0) / 1_048_576 } ?? -1,
                           "totalMB": Double(ProcessInfo.processInfo.physicalMemory) / 1_048_576]]
    }

    private var exportStateDescription: String {
        switch exportState {
        case .idle: return "idle"
        case .running(let progress): return "running \(Int(progress * 100))%"
        case .done(let url): return "done \(url.lastPathComponent)"
        case .failed(let message): return "failed \(message)"
        }
    }

    /// 合成画面的自然尺寸（第一条视频轨的时间映射，缺省 1280×720）。
    private nonisolated static func compositionNaturalSize(_ composition: AVComposition) async -> CGSize {
        // 类型化 track.naturalSize（**不要走 KVC value(forKey:)**：segment 级
        // value(forKey:"naturalSize") 在占位段上抛 valueForUndefinedKey——
        // NSException 穿 async 帧 = 进程终止，2026-11-10 崩溃报告实证）。
        for track in composition.tracks where track.mediaType == .video {
            let size = track.naturalSize
            if size.width > 0, size.height > 0 {
                return size
            }
        }
        return CGSize(width: 1280, height: 720)
    }

    /// 文字轨烧录：每个文字片段一个 CATextLayer，透明度按 [start,end] 显隐。
    /// 位置与预览一致（底部居中），字号随渲染分辨率缩放。
    private nonisolated static func makeTextOverlayTool(clips: [TimelineCore.Clip],
                                                        totalDuration: Double,
                                                        renderSize: CGSize) -> AVVideoCompositionCoreAnimationTool {
        let parent = CALayer()
        parent.frame = CGRect(origin: .zero, size: renderSize)
        let videoLayer = CALayer()
        videoLayer.frame = parent.bounds
        parent.addSublayer(videoLayer)
        let overlay = CALayer()
        overlay.frame = parent.bounds
        overlay.masksToBounds = true
        parent.addSublayer(overlay)

        let fontSize = max(14, renderSize.height * 0.055)
        for clip in clips {
            let textLayer = CATextLayer()
            textLayer.string = NSAttributedString(string: clip.text ?? "", attributes: [
                .font: NSFont.systemFont(ofSize: fontSize, weight: .semibold),
                .foregroundColor: NSColor.white,
                .strokeColor: NSColor.black,
                .strokeWidth: -3.0,
            ])
            textLayer.alignmentMode = .center
            textLayer.isWrapped = true
            let textHeight = fontSize * 1.6
            textLayer.frame = CGRect(x: renderSize.width * 0.08,
                                     y: renderSize.height * 0.08,
                                     width: renderSize.width * 0.84,
                                     height: textHeight)
            textLayer.opacity = 0
            let fadeIn = CABasicAnimation(keyPath: "opacity")
            fadeIn.fromValue = 0
            fadeIn.toValue = 1
            fadeIn.beginTime = clip.start
            fadeIn.duration = min(0.2, clip.duration / 4)
            fadeIn.fillMode = .forwards
            fadeIn.isRemovedOnCompletion = false
            let fadeOut = CABasicAnimation(keyPath: "opacity")
            fadeOut.fromValue = 1
            fadeOut.toValue = 0
            fadeOut.beginTime = clip.end - min(0.2, clip.duration / 4)
            fadeOut.duration = min(0.2, clip.duration / 4)
            fadeOut.fillMode = .forwards
            fadeOut.isRemovedOnCompletion = false
            let group = CAAnimationGroup()
            group.animations = [fadeIn, fadeOut]
            textLayer.add(group, forKey: "show")
            overlay.addSublayer(textLayer)
        }
        return AVVideoCompositionCoreAnimationTool(configuration:
            .init(postProcessingAsVideoLayer: videoLayer, containingLayer: parent))
    }

    /// 直接导出默认落点（新文件；已有文件不覆盖）。
    nonisolated static func directDestination(project: TimelineCore.Project,
                                              forceAudioOnly: Bool,
                                              preset: VideoExportPreset?) -> URL {
        let ext: String
        if let preset {
            ext = preset.fileExtension
        } else {
            let naturalHasVideo = project.tracks.contains {
                ($0.kind == .video || $0.kind == .text) && !$0.clips.isEmpty
            }
            let hasVideo = naturalHasVideo && !forceAudioOnly
            ext = hasVideo ? "mp4" : "m4a"
        }
        return resolveDestination(title: project.title, ext: ext)
    }

    /// 落点：Downloads + 工程名 + 冲突序号（与 MediaEditEngine 同规则）。
    private nonisolated static func resolveDestination(title: String, ext: String) -> URL {
        let sanitized = title
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespaces)
        let base = sanitized.isEmpty ? "timeline" : sanitized
        let directory = StorageRoot.requiredDownloadsDirectory
        var destination = directory.appendingPathComponent("\(base).\(ext)")
        var counter = 2
        while FileManager.default.fileExists(atPath: destination.path) {
            destination = directory.appendingPathComponent("\(base)-\(counter).\(ext)")
            counter += 1
        }
        return destination
    }
}

/// 一次性 resume 门：`requestMediaDataWhenReady` 的回调会按 ready 状态多轮
/// 触发，而 `CheckedContinuation` 只能 resume 一次——重复 resume 直接崩。
private nonisolated final class TextClipResumeGate: @unchecked Sendable {
    private let lock = NSLock()
    private var fired = false

    func fire(_ body: () -> Void) {
        lock.lock()
        let first = !fired
        fired = true
        lock.unlock()
        if first { body() }
    }
}
