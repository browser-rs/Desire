import AppKit
import Combine
import CoreGraphics
import os
import CoreImage
import SwiftUI

/// 编辑器会话（v0.8.46 画布重写）：持有文档 + 视口 + 工具设置，
/// 同时也是命令 API（AI/桥）的操作目标。一个编辑器实例 = 一个会话。
@MainActor
final class ImageEditorSession: ObservableObject {
    /// 当前活动编辑器（桥/Agent 命令入口）。弱引用，窗口关闭自动失效。
    static weak var active: ImageEditorSession?

    /// 全部活着的编辑器会话（弱持有，NSHashTable 在对象释放时自动摘除）。
    /// 多窗口各开一个编辑器时，命令 API 靠 file/session 参数路由到指定会话，
    /// 缺省仍打 active（后激活者）。
    private static let registry = NSHashTable<ImageEditorSession>.weakObjects()

    static var liveSessions: [ImageEditorSession] {
        registry.objectEnumerator().allObjects.compactMap { $0 as? ImageEditorSession }
    }

    /// 命令路由：优先 body 里的 `session`（UUID）或 `file`（路径匹配）；两者都
    /// 没给才回落 active（后激活者）。**显式给了却没匹配到 → 返回 nil**，调用方
    /// 报错——宁可失败也不静默改错文档（多窗口时的 AI 事故面）。
    static func resolve(_ body: [String: Any]) -> ImageEditorSession? {
        let rawSession = (body["session"] as? String) ?? (body["session"] as? NSNumber)?.stringValue
        let rawFile = body["file"] as? String
        if let raw = rawSession, !raw.isEmpty, let uuid = UUID(uuidString: raw),
           let hit = liveSessions.first(where: { $0.id == uuid }) {
            return hit
        }
        if let file = rawFile, !file.isEmpty {
            let wanted = (file as NSString).standardizingPath
            if let hit = liveSessions.first(where: { $0.fileURL?.path == wanted }) {
                return hit
            }
        }
        if (rawSession?.isEmpty == false) || (rawFile?.isEmpty == false) {
            return nil
        }
        return active
    }

    /// 会话稳定标识（命令 API 定向路由用）。
    let id = UUID()

    var fileURL: URL?
    /// 工程包路径（v0.8.85 批 2）：非 nil = 该编辑器由 .desimage 打开/保存——
    /// ⌘S 存工程而不是压平回图片。
    private(set) var projectURL: URL?
    var displayName: String
    let document: ImageEditorDocument
    let canvas = ImageCanvasModel()

    // MARK: 工具状态

    @Published var tool: ImageEditorTool = .brush
    @Published var shape: ImageEditorShape = .rectangle
    @Published var primaryColor: Color = .red
    @Published var secondaryColor: Color = .white
    @Published var brushSize: CGFloat = 30
    @Published var brushOpacity: Double = 1
    @Published var brushHardness: Double = 0.8
    // 画笔引擎（v0.8.85 批 3 件 6）：间距/流量/圆度/角度/平滑/压感。
    @Published var brushSpacing: Double = 0.25
    @Published var brushFlow: Double = 1
    @Published var brushRoundness: Double = 1
    @Published var brushAngle: Double = 0
    @Published var brushSmoothing: Double = 0
    @Published var brushPressureSize = true
    @Published var brushPressureFlow = false
    @Published var lineWidth: CGFloat = 4
    @Published var fontSize: CGFloat = 32
    @Published var textFontFamily: String?
    @Published var textWeight = "semibold"
    @Published var textAlignment = "left"
    @Published var textLineSpacing: Double = 1.2
    /// 文本框宽度（0 = 跟随画布）/字距/竖排（v0.8.88）。
    @Published var textMaxWidth: Double = 0
    @Published var textTracking: Double = 0
    @Published var textVertical: Bool = false
    /// 路径文字（v0.9.4 件 6-2）：附着的形状层与排布参数。
    @Published var textPathLayerID: UUID?
    @Published var textPathStartAngle: Double = -90
    @Published var textPathClockwise: Bool = true
    @Published var textPathOffset: Double = 0
    @Published var textPathRadiusPadding: Double = 0
    @Published var textStrokeWidth: CGFloat = 0
    @Published var textStrokeColor: Color = .black
    @Published var textShadow = false
    @Published var textBackground = false
    @Published var textBackgroundColor: Color = .black
    @Published var wandTolerance: Double = 32
    /// 命令/AI 改选区后的画布提示脉冲（v0.8.87 件 7 回显）：
    /// 画布 onChange 后闪一圈强调环；同时进 /image/state 供 E2E 断言。
    @Published private(set) var selectionPulse = 0

    func pulseSelection() { selectionPulse &+= 1 }

    @Published var retouchMode: ImageRetouchMode = .clone
    @Published var retouchStrength: Double = 0.7
    @Published var cloneSample: CGPoint?
    /// 液化变形模式（v0.8.54 批 7）：push / expand / pinch。
    @Published var liquifyMode: ImageLiquifyMode = .push
    /// 蒙版绘制模式（v0.8.54 批 2）：true = 画笔在图层蒙版上画黑/白（而非内容位图）。
    /// 自由变换模式（v0.8.85 批 3 件 5 画布手柄）：进入后画布显示变换框，
    /// 角柄缩放、框内移动；⏎ 提交一步历史、Esc 还原进入前状态。
    @Published var isTransformMode = false
    /// 变换进入时的四元组（Esc/命令取消时还原；画布手柄与命令共用）。
    var transformEntry: (offset: CGSize, scale: Double, rotation: Double,
                         skewX: Double, skewY: Double)?
    @Published var paintOnMask = false
    @Published var gradientRadial = false
    @Published var cornerRadius: CGFloat = 0
    @Published var dashedStroke = false
    @Published var showGrid = false
    @Published var showCenterGuides = true
    @Published var snapping = true
    @Published var selectionFeather: Double = 0
    @Published var fillShapes = false
    @Published var marqueeEllipse = false
    @Published var cropAspect: CGFloat = 0

    // MARK: 面板

    @Published var showLayers = true
    @Published var showHistory = false
    @Published var showAdjustments = false

    // MARK: 状态

    @Published var statusNote: String?
    @Published var cursorBase: CGPoint?
    @Published var loadError: String?
    /// 大图是按缩小后的副本打开的（v0.8.91 件 14）：缩小前的"宽×高"；nil = 原图。
    @Published private(set) var downsampledFrom: String?
    /// PSD 导入警告（跳过调整层/智能对象等）：激活时 toast 一次。
    var pendingPSDNotice: String?
    /// OpenRaster 导入警告（被跳过的坏层等）：激活时 toast 一次。
    var pendingOpenRasterNotice: String?
    /// 动图导入提示（v0.9.24 ⑥-1）：激活时 toast 一次。
    private var pendingAnimatedNotice: String?

    private var noteToken = 0
    private var draftTask: Task<Void, Never>?
    /// 草稿键（v0.9.45 I-16）：文件路径 / 工程包路径 / 每会话唯一的未命名键。
    /// 两个未命名会话不再共用旧的 `"untitled"`；旧全局像素草稿只作一次性迁移回退。
    var draftSourceKey: String {
        if let fileURL { return fileURL.path }
        if let projectURL { return projectURL.path }
        return "untitled-\(id.uuidString)"
    }

    private enum PendingDraftNotice {
        case structured(layers: Int)
        case legacyFallback
    }

    nonisolated struct DraftRestoreOutcome: Equatable, Sendable {
        var ok: Bool
        var structured: Bool
        var legacy: Bool
        var layers: Int
        var kind: String
        var code: String?

        var bridgeJSON: [String: Any] {
            var out: [String: Any] = [
                "ok": ok,
                "structured": structured,
                "legacy": legacy,
                "layers": layers,
                "kind": kind,
            ]
            if let code {
                out["code"] = code
                if !ok { out["error"] = "Error: \(code)" }
            }
            return out
        }
    }

    private var pendingDraftNotice: PendingDraftNotice?
    private var pendingFrameWarningText: String?
    private(set) var lastDraftSaveOutcome: ImageEditorDraft.SaveOutcome?
    private(set) var lastDraftRestoreOutcome: DraftRestoreOutcome?
    private(set) var lastDraftNoticeCode: String?

    // 修饰笔画期间的常驻上下文：戳记直接画进来，避免整图重建。
    var liveRetouchContext: CGContext?
    var liveRetouchBase: CGImage?
    var liveRetouchMask: CGImage?
    var liveRetouchRadius: CGFloat = 10
    private var keyMonitor: Any?

    // MARK: - 初始化

    /// `preloaded`：大图护栏已经问过并解码（缩小副本，或用户确认后的原图）——
    /// 不再走 PSD / 草稿分支，直接以这张图建文档。
    init(fileURL: URL, name: String, preloaded: CGImage? = nil, downsampledFrom: String? = nil) {
        self.fileURL = fileURL
        let resolved = name.isEmpty ? fileURL.lastPathComponent : name
        self.displayName = resolved
        self.downsampledFrom = downsampledFrom
        if let preloaded {
            document = ImageEditorDocument(image: preloaded, name: resolved)
        } else if fileURL.pathExtension.lowercased() == "ora" {
            // OpenRaster 分层导入（v0.9.29 ⑥-1）：先于动图/草稿分支。
            let blank = ImageEditorRaster.transparent(size: CGSize(width: 800, height: 600))!
            document = ImageEditorDocument(image: blank, name: resolved)
            do {
                let loaded = try OpenRasterIO.load(url: fileURL)
                document.restoreProject(manifest: loaded.manifest,
                                        bitmaps: loaded.bitmaps,
                                        masks: [:], groups: loaded.groups)
                if !loaded.warnings.isEmpty {
                    pendingOpenRasterNotice = String(localized: "OpenRaster imported with \(loaded.warnings.count) warning(s)")
                }
            } catch {
                loadError = String(localized: "OpenRaster import failed: \(error.localizedDescription)")
            }
        } else if fileURL.pathExtension.lowercased() == "psd",
           let data = try? Data(contentsOf: fileURL),
           let parsed = PSDLayerParser.parse(data: data),
           parsed.layers.contains(where: { $0.bitmap != nil }),
           let blank = ImageEditorRaster.transparent(
                size: CGSize(width: parsed.width, height: parsed.height)) {
            // PSD 图层导入（v0.8.88 spike）：解析失败/无像素层则回退合成图。
            document = ImageEditorDocument(image: blank, name: resolved)
            document.importPSDLayers(parsed)
            if parsed.warnings.isEmpty == false {
                pendingPSDNotice = String(localized: "\(parsed.warnings.count) PSD layer(s) skipped — unsupported layer type")
            }
        } else if let animated = ImageTransforms.animatedFrames(from: fileURL) {
            let plan = try? AnimatedFrameImportCore.plan(
                frameCount: animated.frames.count, delays: animated.delays,
                sourceName: resolved).get()
            let duration = plan?.frameDuration ?? 0.1
            document = ImageEditorDocument(image: animated.frames[0], name: resolved)
            document.importAnimatedFrames(animated.frames, frameDuration: duration,
                                          frameDelays: plan?.frameDelays)
            pendingAnimatedNotice = String(localized: "Imported \(animated.frames.count) frames — use Frame Animation to export")
        } else if ImageTransforms.animatedFrameCount(from: fileURL) > AnimatedFrameImportCore.maxFrames,
                  let image = ImageTransforms.load(from: fileURL) {
            document = ImageEditorDocument(image: image, name: resolved)
            pendingAnimatedNotice = String(localized: "Animated image has more than 120 frames — opened the first frame only")
        } else if let image = ImageTransforms.load(from: fileURL) {
            // 未保存草稿优先：编辑器视图随标签切换销毁（SelectedTabContent 只挂
            // 当前标签），切回来时若无草稿恢复，3 秒防抖之前的修改就静默丢了。
            // v0.9.45 I-16：结构化草稿优先（完整图层/蒙版/文字/形状/调整/裁切），
            // 损坏/超限/缺失时回退旧像素草稿；两者均无则正常打开源文件。
            switch ImageEditorDraft.loadDraft(for: fileURL.path) {
            case .structured(let draft):
                let base = ImageEditorDocument(image: image, name: resolved)
                base.restoreProjectForDraft(
                    manifest: draft.envelope.manifest,
                    bitmaps: draft.bitmaps, masks: draft.masks,
                    groups: Self.layerGroups(from: draft.envelope.manifest),
                    originalImage: image, originalName: resolved)
                document = base
                flashFrameWarningIfNeeded(immediately: false)
                pendingDraftNotice = .structured(
                    layers: draft.envelope.manifest.layers.count)
            case .legacy(let draftImage, _):
                document = ImageEditorDocument(image: draftImage, name: resolved)
                pendingDraftNotice = .legacyFallback
                lastDraftNoticeCode = ImageEditorDraftCore.Failure
                    .draftFallbackPixel.rawValue
            case .none(let code):
                document = ImageEditorDocument(image: image, name: resolved)
                if let code { lastDraftNoticeCode = code }
            }
        } else {
            document = ImageEditorDocument(
                image: ImageEditorRaster.transparent(size: CGSize(width: 800, height: 600))!,
                name: resolved)
            loadError = String(localized: "Could not load this image.")
        }
        Self.registry.add(self)
    }

    /// 空白文档（模板/新建）。
    init(blankCanvas size: CGSize, name: String) {
        self.fileURL = nil
        self.displayName = name
        let background = ImageEditorRaster.transparent(size: size)
            ?? ImageEditorRaster.transparent(size: CGSize(width: 800, height: 600))!
        document = ImageEditorDocument(image: background, name: name)
        Self.registry.add(self)
        if let migrated = ImageEditorDraft.migrateLegacyUntitled(to: draftSourceKey) {
            installLegacyDraft(migrated)
            pendingDraftNotice = .legacyFallback
            lastDraftNoticeCode = ImageEditorDraftCore.Failure
                .draftFallbackPixel.rawValue
        }
    }

    var isUntitled: Bool { fileURL == nil }

    /// 胶片条/命令切换（v0.8.87）：**同一会话**载入同文件夹另一张图。
    /// 切换前把未落盘修改写进草稿（3s 防抖窗口内的编辑不能丢）；撤销/动作流
    /// 随 `document.reset` 清空。
    @discardableResult
    func loadFile(_ url: URL) -> Bool {
        if fileURL?.standardizedFileURL == url.standardizedFileURL { return true }
        if url.pathExtension.lowercased() == "ora" {
            persistCurrentDraftIfNeeded()
            draftTask?.cancel()
            do {
                let loaded = try OpenRasterIO.load(url: url)
                document.restoreProject(manifest: loaded.manifest,
                                        bitmaps: loaded.bitmaps,
                                        masks: [:], groups: loaded.groups)
                projectURL = nil
                fileURL = url
                displayName = url.lastPathComponent
                downsampledFrom = nil
                pendingDraftNotice = nil
                lastDraftNoticeCode = nil
                canvas.updateContent(display: document.canvasSize,
                                     base: document.canvasSize, ops: [])
                canvas.recomputeFit()
                flash(loaded.warnings.isEmpty
                      ? String(localized: "Loaded \(url.lastPathComponent)")
                      : String(localized: "OpenRaster imported with \(loaded.warnings.count) warning(s)"))
                flashFrameWarningIfNeeded()
                return true
            } catch {
                flash(String(localized: "OpenRaster import failed: \(error.localizedDescription)"))
                return false
            }
        }
        // 目标若有未落盘草稿，优先载入草稿（与 init 的恢复语义一致）——
        // 否则"切走再切回"会把上一轮未保存的编辑丢掉。
        // 大图先问（v0.8.91 件 14）：确认档/拒绝档走异步的"问 → 解码"，普通尺寸仍是同步路径。
        if LargeImageGuard.needsPrompt(for: url) {
            Task { @MainActor in
                switch await LargeImageGuard.load(from: url) {
                case .cancelled:
                    break
                case .image(let image, nil):
                    // 用户选了原图：目标若有未落盘草稿仍优先（与同步路径同一语义）。
                    guard let image else { break }
                    switch ImageEditorDraft.loadDraft(for: url.path) {
                    case .structured(let draft):
                        adoptStructuredDraft(draft, from: url, originalImage: image,
                                             downsampledFrom: nil)
                    case .legacy(let draftImage, _):
                        adopt(draftImage, from: url,
                              draftNotice: .legacyFallback, downsampledFrom: nil)
                    case .none(let code):
                        adopt(image, from: url, draftNotice: nil,
                              downsampledFrom: nil)
                        if let code { lastDraftNoticeCode = code }
                    }
                case .image(let image, let downsampledFrom):
                    if let image {
                        adopt(image, from: url, draftNotice: nil,
                              downsampledFrom: downsampledFrom)
                    }
                }
            }
            return true
        }
        switch ImageEditorDraft.loadDraft(for: url.path) {
        case .structured(let draft):
            adoptStructuredDraft(draft, from: url, originalImage: nil,
                                 downsampledFrom: nil)
        case .legacy(let draftImage, _):
            adopt(draftImage, from: url, draftNotice: .legacyFallback,
                  downsampledFrom: nil)
        case .none(let code):
            guard let image = ImageTransforms.load(from: url) else {
                flash(String(localized: "Could not load this image."))
                return false
            }
            adopt(image, from: url, draftNotice: nil, downsampledFrom: nil)
            if let code { lastDraftNoticeCode = code }
        }
        return true
    }

    /// 换文档的公共段：存当前草稿、换内容、复位画布。
    private func adopt(_ image: CGImage, from url: URL,
                       draftNotice: PendingDraftNotice?, downsampledFrom: String?) {
        persistCurrentDraftIfNeeded()
        draftTask?.cancel()
        pendingDraftNotice = nil
        let name = url.lastPathComponent
        document.reset(image: image, name: name)
        fileURL = url
        projectURL = nil
        displayName = name
        self.downsampledFrom = downsampledFrom
        canvas.updateContent(display: document.canvasSize,
                             base: document.canvasSize, ops: [])
        canvas.recomputeFit()
        if let draftNotice {
            if case .legacyFallback = draftNotice {
                lastDraftNoticeCode = ImageEditorDraftCore.Failure
                    .draftFallbackPixel.rawValue
            }
            flashDraftNotice(draftNotice)
        } else {
            flash(downsampledFrom.map {
                String(format: String(localized: "Loaded %@ — a smaller copy (the original is %@)"), name, $0)
            } ?? String(localized: "Loaded \(name)"))
        }
    }

    /// 换到带结构化草稿的文档：在主 actor 用工程恢复路径完整还原。
    private func adoptStructuredDraft(_ draft: ImageEditorDraft.StructuredDraft,
                                      from url: URL, originalImage: CGImage?,
                                      downsampledFrom: String?) {
        persistCurrentDraftIfNeeded()
        draftTask?.cancel()
        pendingDraftNotice = nil
        lastDraftNoticeCode = nil
        let name = url.lastPathComponent
        installStructuredDraft(draft, originalImage: originalImage, originalName: nil)
        fileURL = url
        projectURL = nil
        displayName = name
        self.downsampledFrom = downsampledFrom
        flashDraftNotice(.structured(
            layers: draft.envelope.manifest.layers.count))
        flashFrameWarningIfNeeded()
    }

    /// 新建文档（模板）：重置当前编辑器内容。普通尺寸当场生效；大图先过护栏
    /// （确认框是异步的），结果不回传——命令入口用 `makeNewDocument`。
    func newDocument(size: CGSize, name: String) {
        if LargeImagePolicy.decide(pixels: Int(size.width) * Int(size.height)) == .normal {
            installBlankDocument(size: size, name: name)
            return
        }
        Task { @MainActor in _ = await makeNewDocument(size: size, name: name) }
    }

    /// 新建文档并等护栏放行：回 false = 超过 250MP 被拒或用户取消。
    @discardableResult
    func makeNewDocument(size: CGSize, name: String) async -> Bool {
        // 大图护栏（v0.8.91 件 14）：超过 100MP 先确认，超过 250MP 不建。
        guard await LargeImageGuard.allowsCanvas(pixels: Int(size.width) * Int(size.height)) else { return false }
        return installBlankDocument(size: size, name: name)
    }

    /// 模板应用路径（v0.9.43 I-14）：Service 已先过护栏，避免大图确认框弹两次。
    @discardableResult
    func makeNewDocument(size: CGSize, name: String, guardChecked: Bool) async -> Bool {
        if !guardChecked {
            guard await LargeImageGuard.allowsCanvas(
                pixels: Int(size.width) * Int(size.height)) else { return false }
        }
        return installBlankDocument(size: size, name: name)
    }

    @discardableResult
    private func installBlankDocument(size: CGSize, name: String) -> Bool {
        guard let blank = ImageEditorRaster.transparent(size: size) else { return false }
        let previousKey = draftSourceKey
        let newKey = "untitled-\(id.uuidString)"
        if document.isDirty, previousKey != newKey {
            _ = saveDraftSynchronously()
        }
        draftTask?.cancel()
        document.reset(image: blank, name: name)
        fileURL = nil
        projectURL = nil
        displayName = name
        downsampledFrom = nil
        // 新的未命名文档从干净状态开始：不继承该会话此前的未命名草稿。
        ImageEditorDraft.remove(for: newKey)
        pendingDraftNotice = nil
        lastDraftNoticeCode = nil
        lastDraftSaveOutcome = nil
        lastDraftRestoreOutcome = nil
        canvas.updateContent(display: size, base: size, ops: [])
        canvas.recomputeFit()
        flash(String(localized: "New document created"))
        return true
    }

    deinit {
        // 生命周期观测（2026-11-07 会话路由排障）：标签关闭后会话必须能释放，
        // 否则弱注册表里留下"可被 AI 寻址的幽灵编辑器"。
        let path = fileURL?.path ?? "untitled-\(id.uuidString)"
        Logger(subsystem: "me.siwi.Desire", category: "app").info(
            "imagepro session deinit \(path, privacy: .public)")
    }

    func activate() {
        if let note = pendingPSDNotice {
            pendingPSDNotice = nil
            flash(note)
        }
        if let note = pendingOpenRasterNotice {
            pendingOpenRasterNotice = nil
            flash(note)
        }
        if let note = pendingAnimatedNotice {
            pendingAnimatedNotice = nil
            flash(note)
        }
        ImageEditorSession.active = self
        // 幂等补注册（init 已注册；set 语义，无副作用）。曾试过"只在 activate
        // 注册"来躲视图 body 的僵尸会话——根因其实是"会话在视图里创建"，
        // 创建点挪到路由层后，init 注册即可覆盖后台标签的未激活会话。
        ImageEditorSession.registry.add(self)
        prewarmDisplayPrescaleIfNeeded()
        if let notice = pendingDraftNotice {
            pendingDraftNotice = nil
            flashDraftNotice(notice)
        }
        if let text = pendingFrameWarningText {
            pendingFrameWarningText = nil
            flash(text)
        }
        installKeyMonitor()
    }

    /// 大图预缩预热（后台）：首笔只做脏矩形增量，不再整层重采样。
    private func prewarmDisplayPrescaleIfNeeded() {
        guard max(canvasSize.width, canvasSize.height) > 4096,
              let bitmap = document.activeBitmap else { return }
        let id = document.activeLayerID
        Task.detached(priority: .utility) {
            ImageEditorRaster.prewarmPrescale(bitmap, id: id, maxSide: 4096)
        }
    }

    /// 窗口级单键快捷键（工具/删除/Esc）：NSView 失去焦点（点过面板、刚提交文字）
    /// 后仍可用；正在编辑文本字段时不拦截。
    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self,
                  ImageEditorSession.active === self,
                  let window = event.window,
                  window == NSApp.keyWindow else { return event }
            if let responder = window.firstResponder,
               responder is NSText || responder is NSTextView {
                return event
            }
            let blockers: NSEvent.ModifierFlags = [.command, .control, .option]
            guard event.modifierFlags.intersection(blockers).isEmpty,
                  let chars = event.charactersIgnoringModifiers, chars.count == 1
            else { return event }
            return self.handleKey(chars.lowercased()) ? nil : event
        }
    }

    func removeKeyMonitor() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
    }

    var canvasSize: CGSize { document.canvasSize }
    var displayImage: CGImage? { document.composite() }
    /// 透明边裁切扫描状态（v0.9.30 ⑥-1）：首次打开面板/命令时创建。
    lazy var alphaTrim = ImageAlphaTrimStore(document: document)

    /// 画布显示用（超大图降采样；坐标仍按 base 画布计算）。
    func canvasImage(maxSide: CGFloat = 4096) -> CGImage? {
        document.displayComposite(maxSide: maxSide)
    }

    // MARK: - 提示

    /// 工程/草稿恢复后若帧数据被降级（v0.9.46 I-17），给一次短提示并返回 true。
    @discardableResult
    private func flashFrameWarningIfNeeded(immediately: Bool = true) -> Bool {
        guard let raw = document.frameLoadWarning else { return false }
        let text: String
        if raw == ImageFrameRoundtripCore.Warning.droppedFrames.rawValue {
            text = String(localized: "Frame sequence ignored (invalid data)")
        } else {
            text = String(localized: "Frame delays reset (invalid data)")
        }
        if immediately {
            pendingFrameWarningText = nil
            flash(text)
        } else {
            pendingFrameWarningText = text
        }
        return true
    }

    func flash(_ text: String) {
        statusNote = text
        noteToken += 1
        let token = noteToken
        // weak 捕获：强捕获会把"刚关闭的编辑器"在 2.5s 提示窗内继续钉活，
        // 弱注册表里留下可被 AI 寻址的幽灵会话（2026-11-07 路由 E2E 实测）。
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2.5))
            guard let self, self.noteToken == token else { return }
            self.statusNote = nil
        }
    }

    // MARK: - 颜色

    var primaryCGColor: CGColor {
        ImageEditorRaster.color(from: NSColor(primaryColor))
    }

    func setPrimaryColor(_ cg: CGColor) {
        primaryColor = Color(nsColor: NSColor(cgColor: cg) ?? .red)
    }

    // MARK: - 文字样式预设（v0.9.8 件 ⑥-1）

    /// 会话里当前文字样式（新文字默认）。用于保存预设。
    func textStyleSpec() -> ImageTextSpec {
        var spec = ImageTextSpec(text: "", anchorX: 0, anchorY: 0)
        spec.fontName = textFontFamily
        spec.weight = textWeight
        spec.fontSize = Double(fontSize)
        spec.colorHex = ImageEditorRaster.hexString(from: primaryCGColor)
        spec.alignment = textAlignment
        spec.lineSpacing = textLineSpacing
        spec.strokeWidth = Double(textStrokeWidth)
        spec.strokeColorHex = ImageEditorRaster.hexString(
            from: ImageEditorRaster.color(from: NSColor(textStrokeColor)))
        spec.shadow = textShadow
        spec.maxWidth = textMaxWidth
        spec.tracking = textTracking
        spec.vertical = textVertical
        spec.pathLayerID = textPathLayerID
        spec.pathStartAngle = textPathStartAngle
        spec.pathClockwise = textPathClockwise
        spec.pathOffset = textPathOffset
        spec.pathRadiusPadding = textPathRadiusPadding
        if textBackground {
            spec.backgroundHex = ImageEditorRaster.hexString(
                from: ImageEditorRaster.color(from: NSColor(textBackgroundColor)))
        }
        return spec
    }

    /// 把样式写回会话控件（新文字默认）。
    func applyTextStyle(_ spec: ImageTextSpec) {
        textFontFamily = spec.fontName
        textWeight = spec.weight
        fontSize = CGFloat(spec.fontSize)
        if let c = ImageEditorRaster.color(from: spec.colorHex) {
            primaryColor = Color(nsColor: NSColor(cgColor: c) ?? .white)
        }
        textAlignment = spec.alignment
        textLineSpacing = spec.lineSpacing
        textStrokeWidth = CGFloat(spec.strokeWidth)
        if let c = ImageEditorRaster.color(from: spec.strokeColorHex) {
            textStrokeColor = Color(nsColor: NSColor(cgColor: c) ?? .black)
        }
        textShadow = spec.shadow
        textMaxWidth = spec.maxWidth
        textTracking = spec.tracking
        textVertical = spec.vertical
        if let hex = spec.backgroundHex,
           let c = ImageEditorRaster.color(from: hex) {
            textBackground = true
            textBackgroundColor = Color(nsColor: NSColor(cgColor: c) ?? .black)
        } else {
            textBackground = false
        }
    }

    /// 套用预设：总是更新会话默认；若目标层（缺省 = 当前活动文字层）是文字层，
    /// 同时改写它的样式（`updateTextLayer` 会记一步 undo）。返回被改写的层 id。
    @discardableResult
    func applyTextPreset(_ preset: ImageTextPreset, to layerID: UUID? = nil) -> UUID? {
        let styled = ImageTextPresetCore.applying(preset, to: textStyleSpec())
        applyTextStyle(styled)

        let target = layerID ?? (document.textSpec(of: document.activeLayerID) != nil
                                 ? document.activeLayerID : nil)
        guard let target, let existing = document.textSpec(of: target) else { return nil }
        let updated = ImageTextPresetCore.applying(preset, to: existing)
        return document.updateTextLayer(target, spec: updated) ? target : nil
    }

    // MARK: - 保存 / 导出

    @discardableResult
    func saveInPlace() -> Bool {
        if let projectURL { return saveProject(to: projectURL) }
        guard let fileURL else { return saveAs() }
        guard let output = document.flattened(over: nil) else {
            flash(String(localized: "Nothing to save"))
            return false
        }
        do {
            let fm = FileManager.default
            if fm.fileExists(atPath: fileURL.path) {
                let backup = fileURL.deletingPathExtension()
                    .appendingPathExtension(fileURL.pathExtension + ".bak")
                try? fm.removeItem(at: backup)
                try? fm.copyItem(at: fileURL, to: backup)
            }
            // 源元数据（EXIF/ICC 之外的属性）保留：保存前从原文件读一次。
            var sourceProps: [CFString: Any]?
            if let src = CGImageSourceCreateWithURL(fileURL as CFURL, nil),
               let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] {
                sourceProps = props
            }
            try ImageTransforms.save(output, to: fileURL,
                                     options: .default, sourceProperties: sourceProps)
            // 侧车工程（v0.8.85 批 2）：有图层结构（多图层/调整层/形状/文字）
            // 时同时写 <name>.desimage——压平的图片丢了图层与参数，工程补回。
            let structured = document.layers.count > 1 || document.layers.contains {
                $0.isAdjustment || $0.shapeSpec != nil || $0.textSpec != nil
                    || $0.adjust != nil || $0.filter != nil
            }
            if structured {
                let sidecar = fileURL.deletingPathExtension()
                    .appendingPathExtension(ImageEditorProjectManifest.packageExtension)
                _ = writeProjectPackage(to: sidecar)
            }
            clearDraftState(for: [draftSourceKey])
            document.markSaved()
            flash(String(localized: "Saved"))
            return true
        } catch {
            flash(String(localized: "Save failed: \(error.localizedDescription)"))
            return false
        }
    }

    // MARK: - 工程文件（v0.8.85 批 2 件 11a）

    /// 保存工程包并跟踪为当前工程（⌘S 之后存工程）。
    @discardableResult
    func saveProject(to url: URL) -> Bool {
        saveProjectOutcome(to: url).ok
    }

    /// v0.9.37 I-08：原子保存并返回结构化结果（供桥/UI 回执）。
    func saveProjectOutcome(to url: URL) -> ImageProjectPackageService.SaveOutcome {
        let previousKey = draftSourceKey
        let outcome = saveProjectPackage(to: url)
        if outcome.ok {
            projectURL = url
            document.markSaved()
            clearDraftState(for: [previousKey, draftSourceKey])
            flash(String(localized: "Project saved"))
        } else {
            flash(String(localized: "Project save failed: \(outcome.code ?? "save-failed")"))
        }
        return outcome
    }

    /// 打开工程包（整体替换文档，历史清空）。工程路径若有崩溃草稿，优先恢复草稿
    /// （结构化完整还原；损坏/缺失回退旧像素），工程文件本身只读不动。
    @discardableResult
    func openProject(from url: URL) -> Bool {
        let targetKey = url.path
        switch ImageEditorDraft.loadDraft(for: targetKey) {
        case .structured(let draft):
            if draftSourceKey != targetKey { persistCurrentDraftIfNeeded() }
            draftTask?.cancel()
            installStructuredDraft(draft, originalImage: nil, originalName: nil)
            projectURL = url
            fileURL = nil
            displayName = url.deletingPathExtension().lastPathComponent
            pendingDraftNotice = nil
            lastDraftNoticeCode = nil
            flashDraftNotice(.structured(
                layers: draft.envelope.manifest.layers.count))
            flashFrameWarningIfNeeded()
            return true
        case .legacy(let image, _):
            if draftSourceKey != targetKey { persistCurrentDraftIfNeeded() }
            draftTask?.cancel()
            installLegacyDraft(image)
            projectURL = url
            fileURL = nil
            displayName = url.deletingPathExtension().lastPathComponent
            pendingDraftNotice = nil
            lastDraftNoticeCode = ImageEditorDraftCore.Failure
                .draftFallbackPixel.rawValue
            flashDraftNotice(.legacyFallback)
            return true
        case .none(let code):
            if draftSourceKey != targetKey { persistCurrentDraftIfNeeded() }
            draftTask?.cancel()
            if let code { lastDraftNoticeCode = code }
        }
        do {
            let manifestURL = url.appendingPathComponent(
                ImageEditorProjectManifest.FileLayout.manifest)
            let data = try Data(contentsOf: manifestURL)
            let manifest = try JSONDecoder().decode(ImageEditorProjectManifest.self,
                                                    from: data)
            if let error = manifest.validationError() {
                flash(error)
                return false
            }
            var bitmaps: [UUID: CGImage] = [:]
            var masks: [UUID: CGImage] = [:]
            for record in manifest.layers {
                if record.hasBitmap && !record.isAdjustment {
                    let layerURL = url.appendingPathComponent(
                        ImageEditorProjectManifest.FileLayout.layer(record.id))
                    guard let image = ImageTransforms.load(from: layerURL) else {
                        flash(String(localized: "Project is missing a layer image"))
                        return false
                    }
                    bitmaps[record.id] = image
                }
                if record.hasMask {
                    let maskURL = url.appendingPathComponent(
                        ImageEditorProjectManifest.FileLayout.mask(record.id))
                    if let mask = ImageTransforms.load(from: maskURL) {
                        masks[record.id] = mask
                    }
                }
            }
            document.restoreProject(manifest: manifest, bitmaps: bitmaps,
                                    masks: masks, groups: Self.layerGroups(from: manifest))
            projectURL = url
            fileURL = nil
            displayName = url.deletingPathExtension().lastPathComponent
            pendingDraftNotice = nil
            lastDraftNoticeCode = nil
            canvas.updateContent(display: document.canvasSize,
                                 base: document.canvasSize, ops: [])
            canvas.recomputeFit()
            if !flashFrameWarningIfNeeded() {
                flash(String(localized: "Project opened"))
            }
            return true
        } catch {
            flash(String(localized: "Project open failed: \(error.localizedDescription)"))
            return false
        }
    }

    /// 写工程包（不跟踪 projectURL、不 flash——侧车保存复用）。
    @discardableResult
    private func writeProjectPackage(to url: URL) -> Bool {
        let outcome = saveProjectPackage(to: url)
        if !outcome.ok {
            flash(String(localized: "Project save failed: \(outcome.code ?? "save-failed")"))
        }
        return outcome.ok
    }

    private func saveProjectPackage(to url: URL) -> ImageProjectPackageService.SaveOutcome {
        let manifest = currentProjectManifest()
        var bitmaps: [UUID: CGImage] = [:]
        var masks: [UUID: CGImage] = [:]
        for layer in document.layers {
            if !layer.isAdjustment, let bitmap = document.bitmap(for: layer.id) {
                bitmaps[layer.id] = bitmap
            }
            if layer.hasMask, let mask = document.mask(for: layer.id) {
                masks[layer.id] = mask
            }
        }
        return ImageProjectPackageService.save(
            manifest: manifest, bitmaps: bitmaps, masks: masks, to: url)
    }

    private func currentProjectManifest() -> ImageEditorProjectManifest {
        let records = document.layers.map { layer -> ImageEditorProjectManifest.LayerRecord in
            var record = ImageEditorProjectManifest.LayerRecord(
                id: layer.id, name: layer.name)
            record.visible = layer.isVisible
            record.opacity = layer.opacity
            record.fillOpacity = layer.fillOpacity
            record.blend = layer.blend.rawValue
            record.offsetX = Double(layer.offset.width)
            record.offsetY = Double(layer.offset.height)
            record.scale = layer.scale
            record.rotation = layer.rotation
            record.skewX = layer.skewX
            record.skewY = layer.skewY
            record.locked = layer.isLocked
            record.isAdjustment = layer.isAdjustment
            record.hasMask = layer.hasMask
            record.maskInverted = layer.maskInverted
            record.vectorMask = layer.vectorMask
            record.groupID = layer.groupID
            record.textSpec = layer.textSpec
            record.shapeSpec = layer.shapeSpec
            record.adjust = layer.adjust
            record.filter = layer.filter?.rawValue
            record.proFilters = layer.proFilters
            record.style = layer.style
            record.clipsToLayerBelow = layer.isClipped ? true : nil
            record.source = layer.source
            record.psdAdjustment = layer.psdAdjustment
            record.hasBitmap = !layer.isAdjustment && document.bitmap(for: layer.id) != nil
            return record
        }
        let groups = document.groups.values.map {
            ImageEditorProjectManifest.GroupRecord(
                id: $0.id, name: $0.name,
                collapsed: $0.isCollapsed, visible: $0.isVisible)
        }
        return ImageEditorProjectManifest(
            canvasWidth: document.canvasSize.width,
            canvasHeight: document.canvasSize.height,
            cropX: document.cropRect.map { Double($0.minX) },
            cropY: document.cropRect.map { Double($0.minY) },
            cropWidth: document.cropRect.map { Double($0.width) },
            cropHeight: document.cropRect.map { Double($0.height) },
            workingSpace: document.pixelFormat.space.rawValue,
            bitDepth: document.pixelFormat.bitDepth,
            sourceProfileName: document.pixelFormat.sourceProfileName,
            activeLayerID: document.activeLayerID,
            layers: records,
            groups: groups,
            frameSequence: document.frameSequence,
            frameDelays: document.frameDelays)
    }

    private static func layerGroups(from manifest: ImageEditorProjectManifest)
        -> [UUID: ImageEditorDocument.LayerGroup] {
        var groups: [UUID: ImageEditorDocument.LayerGroup] = [:]
        for group in manifest.groups {
            groups[group.id] = ImageEditorDocument.LayerGroup(
                id: group.id, name: group.name,
                isCollapsed: group.collapsed, isVisible: group.visible)
        }
        return groups
    }

    // MARK: - 选区精修（v0.8.88 批 1）

    enum RefineOutput: String, CaseIterable, Identifiable {
        case selection
        case layerMask
        case newLayer
        var id: String { rawValue }
    }

    struct RefineInputBox: @unchecked Sendable {
        let mask: CGImage
        let guide: CGImage?
    }

    struct RefinePreviewBox: @unchecked Sendable {
        let mask: CGImage?
        let weight: CGImage?
        let composite: CGImage?
    }

    @Published var refineParameters = ImageMaskRefinement.Parameters()
    @Published var refineOutput: RefineOutput = .selection
    @Published var refineBackground: ImageMaskRefinement.Background = .overlay
    @Published private(set) var isRefineActive = false
    @Published private(set) var refinePreviewMask: CGImage?
    @Published private(set) var refinePreviewWeight: CGImage?
    @Published private(set) var refinePreviewComposite: CGImage?
    @Published private(set) var refinePreviewReady = false
    @Published private(set) var refineSourceBounds: CGRect?

    private var refineSourceMask: CGImage?
    private var refineGuide: CGImage?
    private var refineTask: Task<Void, Never>?
    /// 预览计算尺度（交互延迟与质量的折中；应用时再放大到文档尺寸）。
    private let refinePreviewSide = 1024

    /// 进入精修：抓当前选区与合成图；无选区返回 false。
    @discardableResult
    func beginRefine() -> Bool {
        guard document.selection.isEmpty == false,
              let mask = document.selectionMaskImage() else { return false }
        refineTask?.cancel()
        // 每次进入从默认参数开始（命令在 begin 之后再写入本次参数）。
        refineParameters = ImageMaskRefinement.Parameters()
        refineOutput = .selection
        refineBackground = .overlay
        refineSourceMask = mask
        refineGuide = document.displayComposite(maxSide: CGFloat(refinePreviewSide))
        refineSourceBounds = document.selectionBounds
        refinePreviewMask = nil
        refinePreviewWeight = nil
        refinePreviewComposite = nil
        refinePreviewReady = false
        isRefineActive = true
        scheduleRefinePreview(immediate: true)
        return true
    }

    /// 参数/背景变化后重算（防抖；后台算，主线程只挂结果）。
    func scheduleRefinePreview(immediate: Bool = false) {
        refineTask?.cancel()
        guard isRefineActive, let source = refineSourceMask else { return }
        let parameters = refineParameters
        let background = refineBackground
        let side = refinePreviewSide
        let scale = min(1, Double(side) / Double(max(source.width, source.height)))
        let targetW = max(1, Int((Double(source.width) * scale).rounded()))
        let targetH = max(1, Int((Double(source.height) * scale).rounded()))
        let input = RefineInputBox(mask: source, guide: refineGuide)
        refineTask = Task { [weak self] in
            if immediate == false {
                try? await Task.sleep(for: .milliseconds(120))
            }
            guard Task.isCancelled == false else { return }
            let box = await Task.detached(priority: .userInitiated) {
                () -> RefinePreviewBox in
                let result = ImageMaskRefinement.refine(
                    mask: input.mask, guide: input.guide, parameters: parameters,
                    previewMaxSide: side,
                    outputSize: CGSize(width: targetW, height: targetH))
                var composite: CGImage?
                if background != .overlay, background != .original,
                   let mask = result.mask, let guide = input.guide {
                    let image = parameters.decontaminate > 0
                        ? (result.weight.flatMap {
                            ImageMaskRefinement.decontaminated(image: guide, mask: mask,
                                                                weight: $0)
                        } ?? guide)
                        : guide
                    composite = ImageMaskRefinement.previewComposite(
                        image: image, mask: mask, background: background)
                }
                return RefinePreviewBox(mask: result.mask, weight: result.weight,
                                        composite: composite)
            }.value
            guard Task.isCancelled == false else { return }
            self?.refinePreviewMask = box.mask
            self?.refinePreviewWeight = box.weight
            self?.refinePreviewComposite = box.composite
            self?.refinePreviewReady = true
        }
    }

    /// 应用：选区 / 活动层蒙版 / 新建图层（可带净化颜色）。
    @discardableResult
    func applyRefine() -> Bool {
        guard isRefineActive, let previewMask = refinePreviewMask else { return false }
        let width = Int(document.canvasSize.width.rounded())
        let height = Int(document.canvasSize.height.rounded())
        guard let mask = ImageMaskRefinement.upscaled(previewMask,
                                                      width: width, height: height) else {
            return false
        }
        switch refineOutput {
        case .selection:
            document.setSelectionMask(mask, feather: 0, combine: .replace)
        case .layerMask:
            guard document.applyRefinedLayerMask(mask) else {
                flash(String(localized: "Active layer must match the canvas to take a refined mask — use New Layer instead"))
                return false
            }
            document.clearSelection()
        case .newLayer:
            var image = document.composite()
            if refineParameters.decontaminate > 0, let weight = refinePreviewWeight,
               let fullWeight = ImageMaskRefinement.upscaled(weight,
                                                             width: width, height: height),
               let source = image {
                image = ImageMaskRefinement.decontaminated(image: source, mask: mask,
                                                            weight: fullWeight)
            }
            guard let image else {
                flash(String(localized: "Could not render the layer"))
                return false
            }
            document.addRefinedLayer(bitmap: image, mask: mask)
            document.clearSelection()
        }
        endRefine()
        flash(String(localized: "Refined selection applied"))
        return true
    }

    /// 退出精修（取消/应用后）：清预览、停任务，不动文档。
    func endRefine() {
        refineTask?.cancel()
        refineTask = nil
        refineSourceMask = nil
        refineGuide = nil
        refinePreviewMask = nil
        refinePreviewWeight = nil
        refinePreviewComposite = nil
        refinePreviewReady = false
        refineSourceBounds = nil
        isRefineActive = false
    }

    /// 当前画笔设置（命令默认值 / state 读数 / 渲染参数）。
    var brushSettings: ImageBrushSettings {
        ImageBrushSettings(size: Double(brushSize), opacity: brushOpacity,
                           hardness: brushHardness, spacing: brushSpacing,
                           flow: brushFlow, roundness: brushRoundness,
                           angle: brushAngle, smoothing: brushSmoothing,
                           pressureSize: brushPressureSize,
                           pressureFlow: brushPressureFlow).clamped
    }

    /// 套用内置预设（大小保留——内置预设描述笔尖形态，不描述尺寸）。
    func applyBrushPreset(_ preset: ImageBrushSettings.Preset) {
        let s = preset.settings
        brushHardness = s.hardness
        brushSpacing = s.spacing
        brushFlow = s.flow
        brushRoundness = s.roundness
        brushAngle = s.angle
        brushPressureSize = s.pressureSize
        brushPressureFlow = s.pressureFlow
    }

    /// 套用用户预设：保存的是整组画笔参数（含尺寸/不透明度/平滑），全部还原。
    func applyBrushSettings(_ settings: ImageBrushSettings) {
        let s = settings.clamped
        brushSize = CGFloat(s.size)
        brushOpacity = s.opacity
        brushHardness = s.hardness
        brushSpacing = s.spacing
        brushFlow = s.flow
        brushRoundness = s.roundness
        brushAngle = s.angle
        brushSmoothing = s.smoothing
        brushPressureSize = s.pressureSize
        brushPressureFlow = s.pressureFlow
    }

    /// 开始一次修饰笔画：创建与图层同尺寸的常驻上下文（y-down）。
    func beginLiveRetouch() {
        guard let base = document.activeBitmap else { return }
        let w = base.width, h = base.height
        guard let ctx = ImagePixelFormat.of(base).makeContext(width: w, height: h)
        else { return }
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: 1, y: -1)
        // 外层翻转让落章能用文档坐标（y-down）；CGContextDrawImage 在翻转
        // 空间里会把图上下镜像，底图必须再做一次内层翻转才正（2026-11-29
        // 实测：旧写法实时克隆/减淡存盘后整层上下翻转）。
        ctx.saveGState()
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(base, in: CGRect(x: 0, y: 0, width: CGFloat(w), height: CGFloat(h)))
        ctx.restoreGState()
        liveRetouchContext = ctx
        liveRetouchBase = base
        liveRetouchRadius = brushSize / 2
        let r = Int(max(1, liveRetouchRadius))
        guard let maskCtx = ImagePixelFormat.of(base).makeContext(width: r * 2, height: r * 2)
        else { return }
        let colors = [CGColor(gray: 1, alpha: 1), CGColor(gray: 1, alpha: 1),
                      CGColor(gray: 1, alpha: 0)] as CFArray
        if let gradient = CGGradient(colorsSpace: maskCtx.colorSpace,
                                     colors: colors, locations: [0, 0.6, 1]) {
            maskCtx.drawRadialGradient(
                gradient, startCenter: CGPoint(x: r, y: r), startRadius: 0,
                endCenter: CGPoint(x: r, y: r), endRadius: CGFloat(r), options: [])
        }
        liveRetouchMask = maskCtx.makeImage()
    }

    func endLiveRetouch() {
        defer {
            liveRetouchContext = nil
            liveRetouchBase = nil
            liveRetouchMask = nil
        }
        guard let ctx = liveRetouchContext,
              let image = ctx.makeImage(),
              let id = document.activeLayer?.id else { return }
        document.setBitmapLive(id, image)
    }

    // MARK: - 草稿（v0.9.45 I-16：结构化 + 旧像素回退）

    private func captureDraftSnapshot(maxSide: CGFloat = 4096) -> ImageEditorDraft.Snapshot {
        let manifest = currentProjectManifest()
        var bitmaps: [UUID: CGImage] = [:]
        var masks: [UUID: CGImage] = [:]
        for layer in document.layers {
            if !layer.isAdjustment, let bitmap = document.bitmap(for: layer.id) {
                bitmaps[layer.id] = bitmap
            }
            if layer.hasMask, let mask = document.mask(for: layer.id) {
                masks[layer.id] = mask
            }
        }
        let flattened = document.displayComposite(maxSide: maxSide)
        return ImageEditorDraft.Snapshot(
            sourceKey: draftSourceKey, savedAt: Date(), manifest: manifest,
            bitmaps: bitmaps, masks: masks, flattened: flattened)
    }

    /// 桥/显式保存：在主 actor 捕获完整快照，再 detached 写结构化草稿（失败回退像素）。
    func saveDraftNow() async -> ImageEditorDraft.SaveOutcome {
        draftTask?.cancel()
        let snapshot = captureDraftSnapshot()
        let outcome = await Task.detached(priority: .utility) {
            ImageEditorDraft.save(snapshot: snapshot)
        }.value
        lastDraftSaveOutcome = outcome
        lastDraftNoticeCode = outcome.code
        return outcome
    }

    /// 同步保存（切换文档/新建文档前保留未落盘修改）。
    @discardableResult
    private func saveDraftSynchronously() -> ImageEditorDraft.SaveOutcome {
        let snapshot = captureDraftSnapshot()
        let outcome = ImageEditorDraft.save(snapshot: snapshot)
        lastDraftSaveOutcome = outcome
        lastDraftNoticeCode = outcome.code
        return outcome
    }

    private func persistCurrentDraftIfNeeded() {
        guard document.isDirty else { return }
        _ = saveDraftSynchronously()
    }

    private func clearDraftState(for keys: [String]) {
        draftTask?.cancel()
        for key in Set(keys) where !key.isEmpty {
            ImageEditorDraft.remove(for: key)
        }
        pendingDraftNotice = nil
        lastDraftNoticeCode = nil
        lastDraftSaveOutcome = nil
        lastDraftRestoreOutcome = nil
    }

    /// 当前草稿状态（`/image/edit action:"draft" op:"status"` 同源）。
    func draftStatus() -> ImageEditorDraft.Status {
        ImageEditorDraft.status(for: draftSourceKey)
    }

    /// 放弃草稿：清除结构化 + 旧像素两代并复位恢复提示（不动文档像素）。
    func discardDraft() {
        clearDraftState(for: [draftSourceKey])
    }

    private func flashDraftNotice(_ notice: PendingDraftNotice) {
        switch notice {
        case .structured(let layers):
            flash(String(format: String(localized: "Recovered %lld layers from draft"),
                         Int64(layers)))
        case .legacyFallback:
            lastDraftNoticeCode = ImageEditorDraftCore.Failure
                .draftFallbackPixel.rawValue
            flash(String(localized: "Recovered flattened draft (layers unavailable)"))
        }
    }

    private func installStructuredDraft(_ draft: ImageEditorDraft.StructuredDraft,
                                        originalImage: CGImage?,
                                        originalName: String?) {
        document.restoreProjectForDraft(
            manifest: draft.envelope.manifest,
            bitmaps: draft.bitmaps, masks: draft.masks,
            groups: Self.layerGroups(from: draft.envelope.manifest),
            originalImage: originalImage, originalName: originalName)
        canvas.updateContent(display: document.canvasSize,
                             base: document.canvasSize, ops: [])
        canvas.recomputeFit()
    }

    private func installLegacyDraft(_ image: CGImage) {
        document.reset(image: image, name: displayName)
        canvas.updateContent(display: CGSize(width: image.width, height: image.height),
                             base: CGSize(width: image.width, height: image.height), ops: [])
        canvas.recomputeFit()
    }

    private func loadDraftForRestore() -> ImageEditorDraft.DraftLoad {
        let loaded = ImageEditorDraft.loadDraft(for: draftSourceKey)
        if case .none(let code) = loaded, code == nil,
           fileURL == nil, projectURL == nil,
           let migrated = ImageEditorDraft.migrateLegacyUntitled(to: draftSourceKey) {
            let fallback = ImageEditorDraftCore.Failure.draftFallbackPixel.rawValue
            lastDraftNoticeCode = fallback
            return .legacy(migrated, code: fallback)
        }
        return loaded
    }

    /// 编辑后 3s 防抖写草稿（崩溃/强杀后可恢复）：主 actor 捕获 manifest +
    /// 图层/蒙版位图 + 显示级 flatten 回退图，detached 写结构化草稿。
    ///
    /// 草稿用**显示级**合成（4096 内）：flattened() 全分辨率在 96MP 上
    /// ~600ms 且跑在主线程——连续作画时防抖 Task 每次醒来都把下一笔卡住
    /// （实测笔画 60ms → 530ms 交替）。草稿只用于崩溃恢复，显示分辨率足够。
    func scheduleDraftSave() {
        draftTask?.cancel()
        guard document.isDirty else { return }
        // 大图草稿降频降分辨率（v0.8.88 批 4）：96MP 每 3 秒把显示图编码成
        // PNG 会持续抢 CPU/IO，把笔画命令面往返压到 190ms+（Release 实测）；
        // 草稿只用于崩溃恢复，1024 显示图 + 20s 间隔足够，又不干扰作画。
        let pixels = document.canvasSize.width * document.canvasSize.height
        let large = pixels > 50_000_000
        let delay: Duration = large ? .seconds(20) : .seconds(3)
        let draftSide: CGFloat = large ? 1024 : 4096
        draftTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: delay)
            guard let self, !Task.isCancelled, self.document.isDirty else { return }
            let snapshot = self.captureDraftSnapshot(maxSide: draftSide)
            let outcome = await Task.detached(priority: .utility) {
                ImageEditorDraft.save(snapshot: snapshot)
            }.value
            guard !Task.isCancelled else { return }
            self.lastDraftSaveOutcome = outcome
            self.lastDraftNoticeCode = outcome.code
        }
    }

    /// 恢复草稿的结果版（结构化 → restoreProject；坏/缺 → 旧像素 reset + 提示）。
    func restoreDraftOutcome() -> DraftRestoreOutcome {
        draftTask?.cancel()
        switch loadDraftForRestore() {
        case .structured(let draft):
            installStructuredDraft(draft, originalImage: nil, originalName: nil)
            let layers = document.layers.count
            let outcome = DraftRestoreOutcome(
                ok: true, structured: true, legacy: false, layers: layers,
                kind: ImageEditorDraftCore.DraftKind.structured.rawValue, code: nil)
            lastDraftRestoreOutcome = outcome
            lastDraftNoticeCode = nil
            flash(String(format: String(localized: "Recovered %lld layers from draft"),
                         Int64(layers)))
            flashFrameWarningIfNeeded()
            return outcome
        case .legacy(let image, let code):
            installLegacyDraft(image)
            let outcome = DraftRestoreOutcome(
                ok: true, structured: false, legacy: true, layers: 1,
                kind: ImageEditorDraftCore.DraftKind.pixel.rawValue, code: code)
            lastDraftRestoreOutcome = outcome
            lastDraftNoticeCode = code
            flash(String(localized: "Recovered flattened draft (layers unavailable)"))
            return outcome
        case .none(let code):
            let outcome = DraftRestoreOutcome(
                ok: false, structured: false, legacy: false, layers: 0,
                kind: ImageEditorDraftCore.DraftKind.none.rawValue, code: code)
            lastDraftRestoreOutcome = outcome
            lastDraftNoticeCode = code
            return outcome
        }
    }

    /// 恢复草稿（兼容旧调用；返回是否恢复成功）。
    @discardableResult
    func restoreDraft() -> Bool {
        restoreDraftOutcome().ok
    }

    /// 放弃未保存修改，重新从磁盘加载（文件不存在返回 false）。
    @discardableResult
    func revertToSaved() -> Bool {
        guard let fileURL, let image = ImageTransforms.load(from: fileURL) else { return false }
        // Revert = 用户明确放弃未保存修改：草稿必须清掉，否则下次打开
        // 又被自动恢复回来（等于 Revert 无效）。结构化 + 旧像素两代一起清。
        clearDraftState(for: [draftSourceKey])
        document.reset(image: image, name: displayName)
        canvas.updateContent(display: CGSize(width: image.width, height: image.height),
                             base: CGSize(width: image.width, height: image.height),
                             ops: [])
        canvas.recomputeFit()
        flash(String(localized: "Reverted to saved file"))
        return true
    }

    /// 另存为（无标题文档 / 手动导出）。
    @discardableResult
    func saveAs() -> Bool {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = (displayName as NSString).deletingPathExtension + ".png"
        panel.allowedContentTypes = []
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        guard let output = document.flattened(over: nil) else { return false }
        let previousKey = draftSourceKey
        do {
            try ImageTransforms.save(output, to: url)
            fileURL = url
            displayName = url.lastPathComponent
            document.markSaved()
            clearDraftState(for: [previousKey, url.path])
            flash(String(localized: "Saved"))
            return true
        } catch {
            flash(String(localized: "Save failed: \(error.localizedDescription)"))
            return false
        }
    }

    /// 复制当前合成到剪贴板（PNG）。
    @discardableResult
    func copyToClipboard() -> Bool {
        guard let composite = document.composite() else { return false }
        let nsImage = NSImage(cgImage: composite,
                              size: NSSize(width: composite.width, height: composite.height))
        guard let tiff = nsImage.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else { return false }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setData(png, forType: .png)
        flash(String(localized: "Copied to clipboard"))
        return true
    }

    // MARK: - 粘贴为图层（v0.9.7 件 ⑥-1）

    /// ⌘V / 工具栏：把剪贴板里的图片置入为新图层（一步历史 "Paste Layer"）。
    /// 不改剪贴板内容；超 100MP 的位图在内存里降采样后再置入。
    @discardableResult
    func pasteImageFromClipboard() -> UUID? {
        guard let image = Self.clipboardImage() else {
            flash(String(localized: "No image on the clipboard"))
            return nil
        }
        return pasteImage(image, name: String(localized: "Pasted Image"))
    }

    /// 置入一张位图（桥 base64/path 与剪贴板共用）。不放大：`placeImage` 只按
    /// 画布 fit 并居中。
    @discardableResult
    func pasteImage(_ image: CGImage, name: String) -> UUID? {
        let placement = ImageEditorPasteCore.placement(width: image.width, height: image.height)
        guard placement.pixels > 0 else {
            flash(String(localized: "No image on the clipboard"))
            return nil
        }
        var source = image
        if placement.downsampled,
           let resized = ImageTransforms.resized(image, width: placement.width,
                                                 height: placement.height) {
            source = resized
        }
        guard let id = document.placeImage(source, name: name,
                                           historyTitle: "Paste Layer") else { return nil }
        if placement.downsampled {
            flash(String(format: String(localized: "Pasted a downsampled copy (%ld × %ld → %ld × %ld)"),
                         placement.originalWidth, placement.originalHeight,
                         placement.width, placement.height))
        } else {
            flash(String(localized: "Pasted as a new layer"))
        }
        return id
    }

    /// 剪贴板里的图片（NSImage 覆盖 PNG/TIFF/文件 URL 等常见表示）。
    static func clipboardImage() -> CGImage? {
        guard let image = NSImage(pasteboard: .general) else { return nil }
        return image.cgImage(forProposedRect: nil, context: nil, hints: nil)
    }

    /// 最近一次导出是否因无法保持 16 位而降级（仅 PSD；桥/工具回执用）。
    private(set) var lastExportDowngradedTo8Bit = false
    /// 最近一次 OpenRaster 导出结果（桥回执用）。
    private(set) var lastOpenRasterExport: OpenRasterIO.ExportResult?
    /// 最近一次 PSD/ORA 导出降级报告（v0.9.32 I-02；仅内存态）。
    @Published private(set) var lastExportReport: ImageExportIntegrityCore.Report?
    /// 最近一次导出拒绝/失败码（v0.9.47 I-18）。
    private(set) var lastExportErrorCode: String?

    func export(format: String, to url: URL, quality: Double = 0.92,
                scale: Double = 1, options: ImageSaveOptions = .default,
                watermark: ImageWatermarkParams? = nil) -> Bool {
        lastExportDowngradedTo8Bit = false
        lastOpenRasterExport = nil
        lastExportReport = nil
        lastExportErrorCode = nil
        if let watermark {
            if !ImageWatermarkValidation.supportsWatermark(format: format) {
                lastExportErrorCode = ImageWatermarkValidation.unsupportedFormatCode
                return false
            }
            if let code = ImageWatermarkValidation.code(watermark) {
                lastExportErrorCode = code
                return false
            }
        }
        if format.lowercased() == "ora" {
            do {
                let result = try OpenRasterIO.export(document: document, to: url)
                lastOpenRasterExport = result
                lastExportReport = ImageExportIntegrityCore.oraReport(
                    layers: result.layers, groups: result.groups,
                    skipped: result.skipped, flattenedGroups: result.flattenedGroups,
                    downgradedTo8Bit: result.downgradedTo8Bit,
                    noticeCodes: result.notices.map(\.code))
                var note = String(localized: "Exported OpenRaster with \(result.layers) layer(s)")
                if result.skipped > 0 {
                    note += " · " + String(localized: "\(result.skipped) layer(s) skipped")
                }
                if result.downgradedTo8Bit {
                    note += " · " + String(localized: "8-bit output")
                }
                flash(note)
                return true
            } catch {
                flash(String(localized: "OpenRaster export failed: \(error.localizedDescription)"))
                return false
            }
        }
        if format.lowercased() == "psd" {
            do {
                let result = try PSDWriter.export(document: document, to: url)
                lastExportDowngradedTo8Bit = result.downgradedTo8Bit
                lastExportReport = ImageExportIntegrityCore.psdReport(
                    layers: result.layers, skipped: result.skipped,
                    downgradedTo8Bit: result.downgradedTo8Bit,
                    groups: result.groups, flattenedGroups: result.flattenedGroups,
                    flattenedVectorMasks: result.flattenedVectorMasks)
                var note = String(localized: "Exported PSD with \(result.layers) layer(s)")
                if result.skipped > 0 {
                    note += " · " + String(localized: "\(result.skipped) layer(s) skipped")
                }
                if result.downgradedTo8Bit {
                    note += " · " + String(localized: "8-bit output")
                }
                if result.groups > 0 {
                    note += " · " + String(localized: "\(result.groups) group(s)")
                }
                if result.flattenedGroups > 0 {
                    note += " · " + String(localized: "\(result.flattenedGroups) non-contiguous group(s) flattened")
                }
                if result.flattenedVectorMasks > 0 {
                    note += " · " + String(localized: "\(result.flattenedVectorMasks) vector mask(s) flattened to raster")
                }
                flash(note)
                return true
            } catch {
                flash(String(localized: "PSD export failed: \(error.localizedDescription)"))
                return false
            }
        }
        guard let composite = document.composite() else { return false }
        // 非破坏裁剪（v0.9.22 ⑥-1）：导出按文档级 cropRect 裁；PSD 导出自 v0.9.23 ⑧-2
        // 也按 cropRect 裁（见 PSDWriter）。
        var source = document.croppedForExport(composite)
        if scale != 1, scale > 0.05 {
            // v0.9.34 I-03：缩放必须基于已裁切的 source；此前用未裁切 composite
            // 计算尺寸并缩放 composite，导致 scale≠1 时丢掉 cropRect。
            let crop = document.cropRect?.integral
            let dims = ImageGeometryTransformCore.scaledExportDimensions(
                sourceWidth: composite.width, sourceHeight: composite.height,
                cropWidth: Int(crop?.width ?? CGFloat(composite.width)),
                cropHeight: Int(crop?.height ?? CGFloat(composite.height)),
                scale: Double(scale))
            if let resized = ImageTransforms.resized(source, width: dims.width, height: dims.height) {
                source = resized
            }
        }
        let needsBackdrop = ["jpg", "jpeg"].contains(format.lowercased())
        let flattened = ImageEditorRaster.flattened(source,
                                                    over: needsBackdrop ? CGColor(gray: 1, alpha: 1) : nil)
        guard var output = flattened else { return false }
        if let watermark {
            guard let rendered = ImageWatermarkRenderer.render(output, params: watermark) else {
                lastExportErrorCode = ImageWatermarkValidation.renderFailedCode
                return false
            }
            output = rendered
        }
        do {
            var saveOptions = options
            saveOptions.quality = quality
            try ImageTransforms.save(output, to: url, options: saveOptions,
                                     sourceProperties: nil)
            flash(String(localized: "Exported"))
            return true
        } catch {
            flash(String(localized: "Export failed: \(error.localizedDescription)"))
            return false
        }
    }

    // MARK: - 键盘

    /// 单键快捷键（事件层直送）。返回是否消费。
    func handleKey(_ key: String) -> Bool {
        if let tool = ImageEditorTool.allCases.first(where: { $0.hotKey == key }),
           key.count == 1, key.first?.isLetter == true {
            self.tool = tool
            return true
        }
        switch key {
        case "\u{1b}":
            document.clearSelection()
            tool = tool == .crop ? .move : tool
            return true
        case "x":
            let holder = primaryColor
            primaryColor = secondaryColor
            secondaryColor = holder
            return true
        case "d":
            primaryColor = .white
            secondaryColor = .black
            return true
        case "[":
            brushSize = max(1, brushSize - 2)
            retouchStrength = retouchStrength
            return true
        case "]":
            brushSize = min(300, brushSize + 2)
            return true
        case "\u{7f}", "\u{8}":  // delete/backspace
            if !document.selection.isEmpty {
                deleteSelectionContents()
                return true
            }
            return false
        default:
            return false
        }
    }

    /// 删除选区内容（填充透明）。
    func deleteSelectionContents() {
        guard let bitmap = document.activeBitmap,
              let mask = document.selection.maskImage(canvasSize: document.canvasSize)
        else { return }
        guard let ctx = ImageEditorRaster.drawingContext(bitmap) else { return }
        ctx.setBlendMode(.destinationOut)
        // mask 是灰度：先转成 alpha 蒙版再裁切
        if let clip = ImageEditorRaster.alphaMask(from: mask) {
            ctx.clip(to: CGRect(x: 0, y: 0, width: bitmap.width, height: bitmap.height),
                     mask: clip)
            ctx.setFillColor(CGColor(gray: 0, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: bitmap.width, height: bitmap.height))
        }
        if let out = ctx.makeImage() {
            document.replaceActiveBitmap(out, title: "Clear Selection")
        }
    }

}
