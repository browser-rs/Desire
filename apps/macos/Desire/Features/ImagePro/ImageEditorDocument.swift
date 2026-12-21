import Combine
import CoreGraphics
import Foundation
import os

/// 图片文档（v0.8.46 画布重写）：图层账本 + 位图 + 选区 + 历史。
/// 所有像素坐标 = **base 像素（左上原点、y 向下）**。
/// 视图层只调这里的方法，不再自己碰 CGContext / 坐标换算。
@MainActor
final class ImageEditorDocument: ObservableObject {

    // MARK: - 状态

    @Published private(set) var layers: [ImageEditorLayer] = []
    /// 多选集合（v0.9.10 ⑥-1）：不落盘、不进 undo；active 永远在其中。
    @Published private(set) var selectedLayerIDs: Set<UUID> = []
    @Published private(set) var activeLayerID: UUID {
        didSet {
            if !selectedLayerIDs.contains(activeLayerID) {
                selectedLayerIDs = [activeLayerID]
            }
        }
    }
    @Published private(set) var revision = 0
    @Published private(set) var historyTitles: [String] = []
    @Published private(set) var redoCount = 0
    @Published private(set) var selection = ImageEditorSelection()
    /// 打开时的原图（只读锚点，任何编辑都不碰它）："还原全部"一键恢复，
    /// 超大图撤销栈被截断后仍有可靠退路（撤销快照按内存预算只有 2-40 步）。
    private(set) var originalImage: CGImage?
    private(set) var originalName = "Background"
    /// bounds 的缓存包装（selection 是值类型，bounds() 是 mutating——缓存放
    /// 这里跨调用存活；蒙版不变时 maskBounds 不再反复全图扫描）。
    private var selectionBoundsCache: (mask: CGImage, box: CGRect?)?
    /// maskImage 的缓存包装：selectionMask 每次生成 = 96MB 灰度图 + alpha 转换
    /// 全链重跑（96MP 上画一笔 ~900ms 的主因——mask 身份每次都变，下游缓存
    /// 全部失效）。selection 不变期间复用同一产物。
    private var selectionMaskCache: (key: Int, image: CGImage?)?
    func selectionMaskImage() -> CGImage? {
        let sel = selection
        var hasher = Hasher()
        hasher.combine(sel.rect)
        hasher.combine(sel.isEllipse)
        hasher.combine(sel.mask)
        hasher.combine(sel.feather)
        hasher.combine(sel.inverted)
        hasher.combine(sel.selectAll)
        hasher.combine(canvasSize)
        let key = hasher.finalize()
        if let cache = selectionMaskCache, cache.key == key {
            return cache.image
        }
        let image = sel.maskImage(canvasSize: canvasSize)
        selectionMaskCache = (key, image)
        return image
    }
    var selectionBounds: CGRect? {
        if selection.selectAll { return CGRect(origin: .zero, size: canvasSize) }
        if let rect = selection.rect { return rect }
        if let mask = selection.mask {
            if let cache = selectionBoundsCache, cache.mask === mask {
                return cache.box
            }
            let box = ImageEditorRaster.maskBounds(mask)
            selectionBoundsCache = (mask, box)
            return box
        }
        return nil
    }
    @Published private(set) var canvasSize = CGSize(width: 1, height: 1)
    /// 非破坏裁剪（v0.9.22 ⑥-1）：文档级裁剪矩形（画布左上原点，内容坐标）。
    /// 不改位图、不改 canvasSize；导出/批量/帧动画按它裁，撤销可回、工程可存。
    @Published private(set) var cropRect: CGRect? = nil
    /// 动图导入的帧序列（v0.9.24 ⑥-1）：非 nil 时帧动画导出按该顺序取帧（忽略可见性）。
    @Published private(set) var frameSequence: [UUID]? = nil
    /// 导入动图的源帧间隔（供帧动画面板预填；nil = 用面板默认）。
    @Published private(set) var suggestedFrameAnimationDuration: Double? = nil
    /// 动图导入保留的逐帧延时（秒，v0.9.25 ⑥-2）；nil = 统一帧时长。
    @Published private(set) var frameDelays: [Double]? = nil
    /// 最近一次工程恢复的帧数据降级警告（v0.9.46 I-17；`frames-invalid` /
    /// `frame-delays-invalid`）；新文档/保存后清 nil。
    private(set) var frameLoadWarning: String? = nil
    @Published private(set) var isDirty = false
    /// 调整/滤镜的实时预览（不落库、不进历史；保存/导出不含预览）。
    @Published private(set) var previewAdjust: ImageAdjustParams?
    @Published private(set) var previewFilter: ImageFilterPreset?
    /// 专业滤镜实时预览（v0.8.54 专项）。

    private var bitmaps: [UUID: CGImage] = [:]
    /// 文档像素格式（v0.8.85 批 1）：工作色域 + 位深。打开图片时按源图推断
    /// （16 位源 → 16 位工作；广色域源 → P3 工作），新建文档默认 sRGB 8 位。
    private(set) var pixelFormat: ImagePixelFormat = .default
    /// 图层蒙版位图（v0.8.54 批 2）：key = layer.id，灰度图（白 = 显示、黑 = 隐藏）。
    private var masks: [UUID: CGImage] = [:]
    private var undoStack: [HistoryEntry] = []
    private var redoStack: [HistoryEntry] = []
    /// 补丁历史占用的位图字节（undo+redo 合计，条目在两栈间移动不重复计）。
    private var patchBytes = 0
    private var compositeCache: (revision: Int, image: CGImage?)?
    private var thumbnailCache: [UUID: (revision: Int, image: CGImage)] = [:]

    /// 历史深度按画布像素数动态收缩：每步快照持有整套图层位图引用，
    /// 大图不限制会在 40 步内吃掉数 GB（6000×4000 ≈ 每步 96MB 像素）。
    private var maxHistory: Int {
        let pixels = Int(canvasSize.width) * Int(canvasSize.height)
        // 96MP 实测：每步快照持有全图层位图，4 步 ≈ 1.5GB——长会话内存压力把
        // 单笔拖进换页（2026-11-09：RSS 7GB 时单笔 2s+）。>64MP 收到 2 步
        // （undo/redo 各一步的可用下限）。
        if pixels > 64_000_000 { return 2 }
        if pixels > 16_000_000 { return 10 }
        return 40
    }

    /// 显示/导出的有效尺寸（有裁剪 = 裁剪尺寸）。
    var displaySize: CGSize { cropRect?.size ?? canvasSize }

    /// 一步历史：全量快照（结构/几何变化）或**脏矩形补丁**（纯像素变化）。
    /// 补丁只存矩形的前后裁剪——96MP 一笔从"整层位图"降到"笔迹包围盒"。
    private enum HistoryEntry {
        case full(Snapshot)
        case patch(PixelPatch)

        var title: String {
            switch self {
            case .full(let snapshot): return snapshot.title
            case .patch(let patch): return patch.title
            }
        }
    }

    private struct PixelPatch {
        var title: String
        var layerID: UUID
        /// 脏矩形（位图坐标，左上原点，整数）。
        var rect: CGRect
        var before: CGImage?
        var after: CGImage?
        var byteCount: Int
    }

    private struct Snapshot {
        var title: String
        var layers: [ImageEditorLayer]
        var bitmaps: [UUID: CGImage]
        var masks: [UUID: CGImage]
        var groups: [UUID: LayerGroup]
        var activeLayerID: UUID
        var selection: ImageEditorSelection
        var canvasSize: CGSize
        var cropRect: CGRect? = nil
        /// 帧序列/逐帧延时（v0.9.26 ⑥-1）：撤销恢复序列编辑；旧状态 nil 安全。
        var frameSequence: [UUID]? = nil
        var frameDelays: [Double]? = nil
    }

    // MARK: - 初始化

    init(image: CGImage, name: String) {
        canvasSize = CGSize(width: image.width, height: image.height)
        pixelFormat = ImagePixelFormat.inferred(from: image)
        let base = ImageEditorLayer(id: UUID(), name: name.isEmpty ? "Background" : name)
        layers = [base]
        activeLayerID = base.id
        selectedLayerIDs = [base.id]
        bitmaps = [base.id: image]
        originalImage = image
        originalName = base.name
    }

    // MARK: - 查询

    var activeLayer: ImageEditorLayer? {
        layers.first { $0.id == activeLayerID }
    }

    var activeBitmap: CGImage? {
        bitmaps[activeLayerID]
    }

    /// 当前图层内容偏移（文档像素）。
    var activeLayerOffset: CGSize {
        activeLayer?.offset ?? .zero
    }

    func bitmap(for id: UUID) -> CGImage? { bitmaps[id] }

    /// 设置实时预览（滑杆拖动时调用）。nil/neutral = 无预览。
    func setPreview(adjust: ImageAdjustParams?, filter: ImageFilterPreset?) {
        previewAdjust = (adjust?.isNeutral == true) ? nil : adjust
        previewFilter = (filter == nil || filter == ImageFilterPreset.none) ? nil : filter
        compositeCache = nil
        revision += 1
    }

    func clearPreview() {
        guard previewAdjust != nil || previewFilter != nil else { return }
        previewAdjust = nil
        previewFilter = nil
        compositeCache = nil
        revision += 1
    }

    /// 设置图层专业滤镜栈（v0.9.19 ⑥-1；进历史可撤销）。
    func setLayerProFilters(id: UUID, filters: [ImageProFilter]?) {
        guard let idx = layers.firstIndex(where: { $0.id == id }),
              layers[idx].proFilters != filters else { return }
        let next = (filters?.isEmpty == true) ? nil : filters
        pushHistory(next == nil ? "Remove Pro Filter" : "Pro Filter")
        layers[idx].proFilters = next
        compositeCache = nil
        commit()
    }

    /// 合成结果（按图层顺序自下而上，含可见性/透明度/混合）。
    func composite() -> CGImage? {
        if let cache = compositeCache, cache.revision == revision, let image = cache.image {
            return image
        }
        var effective = bitmaps
        var effectiveLayers = layers
        // 组级可见性（v0.8.54 批 3）：组不可见 → 成员层从合成里剔除
        // （成员层的 isVisible 不动——组标志独立于单层开关）。
        effectiveLayers.removeAll { layer in
            guard let gid = layer.groupID, let group = groups[gid],
                  !group.isVisible else { return false }
            return true
        }
        if previewAdjust != nil || previewFilter != nil,
           let base = bitmaps[activeLayerID] {
            if let rendered = ImageEditorRaster.applyEffect(base,
                                                            adjust: previewAdjust,
                                                            filter: previewFilter,
                                                            mask: bitmapMask()) {
                effective[activeLayerID] = rendered
                // 活动层参数已含在预览渲染里——剥掉，否则 Raster 会对同一层
                // 再应用一次（双重调色）。
                if let idx = effectiveLayers.firstIndex(where: { $0.id == activeLayerID }) {
                    effectiveLayers[idx].adjust = nil
                    effectiveLayers[idx].filter = nil
                }
            }
        }
        let image = ImageEditorRaster.composite(layers: effectiveLayers, bitmaps: effective,
                                                size: canvasSize,
                                                masks: masks,
                                                format: pixelFormat)
        compositeCache = (revision, image)
        return image
    }

    private var displayCache: (revision: Int, maxSide: CGFloat, image: CGImage?)?

    /// 画布显示用合成：超大图按 maxSide 降采样（编辑/导出仍全分辨率）。
    ///
    /// 性能（2026-11-09 基准实测，6000×4000 单层）：旧实现 = 全分辨率合成
    /// 535ms + Lanczos 降采样 126ms ≈ 660ms/次（revision 任何变化都重跑）；
    /// 新实现 = **直接在小画布上合成**（各层先按显示比例预缩，缩放结果缓存）
    /// ≈ 90ms/次，编辑/导出链路不变（`composite()` 仍全分辨率）。
    func displayComposite(maxSide: CGFloat = 4096) -> CGImage? {
        let side = max(canvasSize.width, canvasSize.height)
        guard CGFloat(side) > maxSide, maxSide > 64 else { return composite() }
        if let cache = displayCache, cache.revision == revision,
           cache.maxSide == maxSide, let image = cache.image {
            return image
        }
        var effective = bitmaps
        var effectiveLayers = layers
        if previewAdjust != nil || previewFilter != nil,
           let base = bitmaps[activeLayerID] {
            if let rendered = ImageEditorRaster.applyEffect(base,
                                                            adjust: previewAdjust,
                                                            filter: previewFilter,
                                                            mask: bitmapMask()) {
                effective[activeLayerID] = rendered
                if let idx = effectiveLayers.firstIndex(where: { $0.id == activeLayerID }) {
                    effectiveLayers[idx].adjust = nil
                    effectiveLayers[idx].filter = nil
                }
            }
        }
        let image = ImageEditorRaster.composite(
            layers: effectiveLayers, bitmaps: effective, size: canvasSize,
            matching: nil, maxRenderSide: maxSide,
            format: ImagePixelFormat(space: pixelFormat.space, bitDepth: 8))
        displayCache = (revision, maxSide, image)
        return image ?? composite()
    }

    /// 逐帧动画的一帧（v0.9.21 ⑥-1）：只把指定图层画到画布上——不叠加其它层、不含实时
    /// 预览；组不可见的成员返回 nil（不算一帧）。不改文档、不进撤销历史。
    func frameComposite(layerID: UUID) -> CGImage? {
        guard let layer = layers.first(where: { $0.id == layerID }) else { return nil }
        if let groupID = layer.groupID, let group = groups[groupID], !group.isVisible {
            return nil
        }
        return ImageEditorRaster.composite(layers: [layer], bitmaps: bitmaps,
                                           size: canvasSize, masks: masks,
                                           format: pixelFormat)
    }

    /// 用多帧图替换文档（v0.9.24 ⑥-1）：每帧一个像素层（首帧可见，其余隐藏），
    /// 帧顺序写入 `frameSequence` 供帧动画导出使用；普通编辑/撤销从该初始状态开始。
    func importAnimatedFrames(_ frames: [CGImage], frameDuration: Double,
                              frameDelays: [Double]? = nil) {
        guard let first = frames.first, frames.count > 1 else { return }
        canvasSize = CGSize(width: first.width, height: first.height)
        pixelFormat = ImagePixelFormat.inferred(from: first)
        layers = frames.enumerated().map { index, _ in
            ImageEditorLayer(id: UUID(), name: "Frame \(index + 1)", isVisible: index == 0)
        }
        bitmaps = [:]
        masks = [:]
        groups = [:]
        for (index, image) in frames.enumerated() {
            bitmaps[layers[index].id] = image
        }
        activeLayerID = layers[0].id
        selectedLayerIDs = [layers[0].id]
        frameSequence = layers.map(\.id)
        frameLoadWarning = nil
        suggestedFrameAnimationDuration = min(FrameAnimationCore.maxDuration,
                                              max(FrameAnimationCore.minDuration, frameDuration))
        self.frameDelays = frameDelays.flatMap {
            AnimatedFrameImportCore.perFrameDelays($0, count: frames.count)
        }
        originalImage = first
        originalName = "Frame 1"
        cropRect = nil
        compositeCache = nil
        revision += 1
    }

    /// 导出/保存用：不含实时预览（预览只是面板里的草稿）。
    func flattened(over backdrop: CGColor?) -> CGImage? {
        let savedAdjust = previewAdjust
        let savedFilter = previewFilter
        previewAdjust = nil
        previewFilter = nil
        compositeCache = nil
        let image = composite()
        previewAdjust = savedAdjust
        previewFilter = savedFilter
        compositeCache = nil
        guard let image else { return nil }
        return ImageEditorRaster.flattened(image, over: backdrop)
    }

    // MARK: - 动作流（v0.8.86 批 3：可重放命令，独立于撤销历史）

    /// 录制顺序 = 实际执行顺序；上限 200 步（超出丢最旧）。
    private(set) var replaySteps: [[String: Any]] = []

    func recordReplay(action: String, params: [String: Any]) {
        replaySteps.append(["action": action, "params": params])
        if replaySteps.count > 200 { replaySteps.removeFirst() }
    }

    func clearReplay() {
        replaySteps.removeAll()
    }

    // MARK: - 历史

    private func pushHistory(_ title: String) {
        pushEntry(.full(Snapshot(title: title, layers: layers, bitmaps: bitmaps,
                                 masks: masks, groups: groups,
                                 activeLayerID: activeLayerID,
                                 selection: selection, canvasSize: canvasSize,
                                 cropRect: cropRect,
                                 frameSequence: frameSequence,
                                 frameDelays: frameDelays)))
    }

    /// 入栈 + 预算：全量快照按 maxHistory、补丁按条数与字节总预算（384MB）
    /// 共同约束；超限从**最旧**开始丢（丢整条，不损失栈自洽）。
    private func pushEntry(_ entry: HistoryEntry) {
        undoStack.append(entry)
        if case .patch(let patch) = entry { patchBytes += patch.byteCount }
        clearRedo()
        let countCap = maxHistory + 80
        while undoStack.count > countCap || patchBytes > 384_000_000 {
            guard undoStack.count > 1 else { break }
            let removed = undoStack.removeFirst()
            if case .patch(let patch) = removed { patchBytes -= patch.byteCount }
        }
        historyTitles = undoStack.map(\.title)
        redoCount = 0
    }

    private func clearRedo() {
        for entry in redoStack {
            if case .patch(let patch) = entry { patchBytes -= patch.byteCount }
        }
        redoStack.removeAll()
    }

    /// 纯像素一步历史：只存脏矩形的前后裁剪（调用方保证矩形覆盖全部变化）。
    private func pushPatch(title: String, layerID: UUID, rect: CGRect,
                           before: CGImage?, after: CGImage?, bytes: Int) {
        pushEntry(.patch(PixelPatch(title: title, layerID: layerID,
                                    rect: rect.integral, before: before,
                                    after: after, byteCount: bytes)))
    }

    /// 位图矩形裁剪。**实测（2026-11-29）：`cropping(to:)` 的原点是左上**
    /// （y 向下，与 base 坐标一致）——不要做 y 翻转（曾把脏矩形镜像到对侧：
    /// 正中笔画正确、上下笔画错位，redo 只回来一笔）。
    private static func croppedRegion(_ image: CGImage, rect: CGRect) -> CGImage? {
        let w = CGFloat(image.width), h = CGFloat(image.height)
        let region = rect.integral.intersection(CGRect(x: 0, y: 0, width: w, height: h))
        guard region.width >= 1, region.height >= 1 else { return nil }
        return image.cropping(to: region)
    }

    /// 把补丁的旧/新裁剪盖回当前位图（其余像素不动）。
    private func applyingPatch(_ patch: PixelPatch, useBefore: Bool) -> CGImage? {
        guard let current = bitmaps[patch.layerID] else { return nil }
        let w = current.width, h = current.height
        let format = ImagePixelFormat.of(current)
        guard let ctx = format.makeContext(width: w, height: h) else { return nil }
        ctx.draw(current, in: CGRect(x: 0, y: 0, width: w, height: h))
        let region = patch.rect.intersection(CGRect(x: 0, y: 0, width: w, height: h))
        guard region.width >= 1, region.height >= 1 else { return current }
        let cgRect = CGRect(x: region.minX, y: CGFloat(h) - region.maxY,
                            width: region.width, height: region.height)
        ctx.clear(cgRect)
        if let piece = useBefore ? patch.before : patch.after {
            ctx.draw(piece, in: cgRect)
        }
        return ctx.makeImage()
    }

    private func commit() {
        revision += 1
        isDirty = true
        historyTitles = undoStack.map(\.title)
        redoCount = redoStack.count
    }

    func undo() {
        guard let entry = undoStack.popLast() else { return }
        switch entry {
        case .full(let snapshot):
            redoStack.append(.full(Snapshot(title: snapshot.title, layers: layers,
                                            bitmaps: bitmaps, masks: masks,
                                            groups: groups, activeLayerID: activeLayerID,
                                            selection: selection, canvasSize: canvasSize,
                                            cropRect: cropRect,
                                            frameSequence: frameSequence,
                                            frameDelays: frameDelays)))
            restore(snapshot)
        case .patch(let patch):
            if let restored = applyingPatch(patch, useBefore: true) {
                bitmaps[patch.layerID] = restored
                ImageEditorRaster.notePrescaleDirty(id: patch.layerID,
                                                    source: restored,
                                                    dirtyRect: patch.rect)
                compositeCache = nil
            }
            redoStack.append(.patch(patch))
        }
        revision += 1
        historyTitles = undoStack.map(\.title)
        redoCount = redoStack.count
        isDirty = true
    }

    func redo() {
        guard let entry = redoStack.popLast() else { return }
        switch entry {
        case .full(let snapshot):
            undoStack.append(.full(Snapshot(title: snapshot.title, layers: layers,
                                            bitmaps: bitmaps, masks: masks,
                                            groups: groups, activeLayerID: activeLayerID,
                                            selection: selection, canvasSize: canvasSize)))
            restore(snapshot)
        case .patch(let patch):
            if let restored = applyingPatch(patch, useBefore: false) {
                bitmaps[patch.layerID] = restored
                ImageEditorRaster.notePrescaleDirty(id: patch.layerID,
                                                    source: restored,
                                                    dirtyRect: patch.rect)
                compositeCache = nil
            }
            undoStack.append(.patch(patch))
        }
        revision += 1
        historyTitles = undoStack.map(\.title)
        redoCount = redoStack.count
        isDirty = true
    }

    /// 历史面板：回退到指定深度（0 = Original）。
    func undo(toDepth depth: Int) {
        let target = max(0, min(depth, undoStack.count))
        while undoStack.count > target { undo() }
    }

    private func restore(_ snapshot: Snapshot) {
        layers = snapshot.layers
        bitmaps = snapshot.bitmaps
        masks = snapshot.masks
        groups = snapshot.groups
        activeLayerID = snapshot.activeLayerID
        selectedLayerIDs = [snapshot.activeLayerID]
        selection = snapshot.selection
        canvasSize = snapshot.canvasSize
        cropRect = snapshot.cropRect
        frameSequence = snapshot.frameSequence
        frameDelays = snapshot.frameDelays
        compositeCache = nil
    }

    func markSaved() {
        isDirty = false
        frameLoadWarning = nil
    }

    // MARK: - 图层

    // MARK: - 文字层（可再编辑）

    /// 新文字 = 自己的透明图层（规格存图层上）。inkBox 扫描一次供命中测试。
    @discardableResult
    func addTextLayer(spec: ImageTextSpec) -> UUID? {
        let trimmed = spec.text.trimmingCharacters(in: .whitespacesAndNewlines)
        var newSpec = resolvedPathSpec(spec)
        guard !trimmed.isEmpty,
              let rendered = ImageEditorRaster.renderTextLayer(newSpec,
                                                               canvasSize: canvasSize)
        else { return nil }
        if let box = ImageEditorRaster.maskBounds(rendered) {
            newSpec.inkBoxX = Double(box.minX)
            newSpec.inkBoxY = Double(box.minY)
            newSpec.inkBoxW = Double(box.width)
            newSpec.inkBoxH = Double(box.height)
        }
        pushHistory("Text")
        let preview = String(trimmed.prefix(12))
        var layer = ImageEditorLayer(id: UUID(), name: "Text · \(preview)")
        layer.textSpec = newSpec
        let index = layers.firstIndex { $0.id == activeLayerID }.map { $0 + 1 } ?? layers.count
        layers.insert(layer, at: index)
        bitmaps[layer.id] = rendered
        activeLayerID = layer.id
        compositeCache = nil
        commit()
        return layer.id
    }

    // MARK: - 调整图层 / 形状层 / 填充（v0.8.85 批 2）

    /// 新建调整图层：无内容像素，参数作用于**其下全部可见层**；蒙版限定范围
    /// （选区转蒙版）。参数可随时改、不烙像素。
    @discardableResult
    func addAdjustmentLayer(adjust: ImageAdjustParams?, filter: ImageFilterPreset?,
                            mask: CGImage?, name: String? = nil) -> UUID? {
        pushHistory("Adjustment Layer")
        var layer = ImageEditorLayer(id: UUID(), name: name ?? "Adjustment")
        layer.isAdjustment = true
        layer.adjust = adjust
        layer.filter = filter
        if mask != nil { layer.hasMask = true }
        let index = layers.firstIndex { $0.id == activeLayerID }.map { $0 + 1 } ?? layers.count
        layers.insert(layer, at: index)
        if let mask { masks[layer.id] = mask }
        activeLayerID = layer.id
        compositeCache = nil
        commit()
        return layer.id
    }

    /// 形状层：透明画布 + 规格渲染；改规格即重渲染（可再编辑）。
    @discardableResult
    func addShapeLayer(spec: ImageShapeSpec, name: String? = nil) -> UUID? {
        guard let rendered = Self.renderShape(spec: spec, canvasSize: canvasSize,
                                              format: pixelFormat) else { return nil }
        pushHistory("Shape Layer")
        var layer = ImageEditorLayer(id: UUID(), name: name ?? "Shape")
        layer.shapeSpec = spec
        let index = layers.firstIndex { $0.id == activeLayerID }.map { $0 + 1 } ?? layers.count
        layers.insert(layer, at: index)
        bitmaps[layer.id] = rendered
        activeLayerID = layer.id
        compositeCache = nil
        commit()
        return layer.id
    }

    @discardableResult
    func updateShapeLayer(_ id: UUID, spec: ImageShapeSpec, record: Bool = true) -> Bool {
        guard let index = layers.firstIndex(where: { $0.id == id }),
              layers[index].shapeSpec != nil else { return false }
        if record { pushHistory("Edit Shape") }
        guard let rendered = Self.renderShape(spec: spec, canvasSize: canvasSize,
                                              format: pixelFormat) else { return false }
        bitmaps[id] = rendered
        layers[index].shapeSpec = spec
        refreshPathTextLayers(shapeID: id)
        compositeCache = nil
        commit()
        return true
    }

    /// 形状规格 → 透明画布上的渲染位图（按画布坐标，内容偏移 0）。
    static func renderShape(spec: ImageShapeSpec, canvasSize: CGSize,
                            format: ImagePixelFormat) -> CGImage? {
        // 布尔结果 path（v0.9.23 ⑥-1）：归一化折线 × 画布尺寸，even-odd 填充。
        if spec.kind == "path" {
            guard let blank = ImageEditorRaster.transparent(size: canvasSize, format: format)
            else { return nil }
            let path = ShapeBooleanCore.path(for: spec, canvasSize: canvasSize)
            return ImageEditorRaster.drawPath(
                blank, path: path,
                stroke: ImageEditorRaster.color(from: spec.strokeHex)
                    ?? CGColor(gray: 1, alpha: 1),
                fill: spec.fillHex.flatMap { ImageEditorRaster.color(from: $0) },
                lineWidth: CGFloat(spec.lineWidth),
                contentOffset: .zero)
        }
        guard let shape = ImageEditorShape(rawValue: spec.kind),
              let blank = ImageEditorRaster.transparent(size: canvasSize, format: format)
        else { return nil }
        return ImageEditorRaster.drawShape(
            blank, shape: shape,
            from: CGPoint(x: spec.fromX, y: spec.fromY),
            to: CGPoint(x: spec.toX, y: spec.toY),
            stroke: ImageEditorRaster.color(from: spec.strokeHex) ?? CGColor(gray: 1, alpha: 1),
            fill: spec.fillHex.flatMap { ImageEditorRaster.color(from: $0) },
            lineWidth: CGFloat(spec.lineWidth),
            cornerRadius: CGFloat(spec.cornerRadius),
            dashed: spec.dashed,
            contentOffset: .zero)
    }

    // MARK: - 形状布尔（v0.9.23 ⑥-1）

    /// 恰好选中两个可布尔形状层（矩形/椭圆/path）。
    var canBooleanSelectedLayers: Bool { booleanPair() != nil }

    private struct BooleanMember {
        let index: Int
        let id: UUID
        let spec: ImageShapeSpec
    }

    private func booleanPair() -> (bottom: BooleanMember, top: BooleanMember)? {
        guard selectedLayerIDs.count == 2 else { return nil }
        let picked = layers.enumerated().compactMap { index, layer -> BooleanMember? in
            guard selectedLayerIDs.contains(layer.id), let spec = layer.shapeSpec,
                  ShapeBooleanCore.isBooleanCandidate(spec) else { return nil }
            return BooleanMember(index: index, id: layer.id, spec: spec)
        }
        guard picked.count == 2 else { return nil }
        let sorted = picked.sorted { $0.index < $1.index }
        return (sorted[0], sorted[1])
    }

    /// 布尔：下层 ∘ 上层 → 烘焙成新 path 形状层（源形状隐藏，可撤销；不可拆回）。
    @discardableResult
    func applyShapeBoolean(operation: ShapeBooleanCore.Operation) -> UUID? {
        guard let pair = booleanPair(),
              let baked = ShapeBooleanCore.bakedSpec(pair.bottom.spec, pair.top.spec,
                                                     operation: operation,
                                                     canvasSize: canvasSize),
              let rendered = Self.renderShape(spec: baked, canvasSize: canvasSize,
                                              format: pixelFormat) else { return nil }
        pushHistory("Shape Boolean")
        var layer = ImageEditorLayer(id: UUID(), name: operation.localizedTitle)
        layer.shapeSpec = baked
        for id in [pair.bottom.id, pair.top.id] {
            if let index = layers.firstIndex(where: { $0.id == id }) {
                layers[index].isVisible = false
            }
        }
        let insertAt = min(max(pair.bottom.index, pair.top.index) + 1, layers.count)
        layers.insert(layer, at: insertAt)
        bitmaps[layer.id] = rendered
        activeLayerID = layer.id
        selectedLayerIDs = [layer.id]
        compositeCache = nil
        commit()
        return layer.id
    }

    /// 填充不透明度（0…1）：只作用于内容（样式之前），与 opacity 分离。
    /// 矢量路径蒙版（v0.9.18 ⑥-1）：nil = 移除；非法路径不写入。
    @discardableResult
    func setVectorMask(_ mask: VectorMaskCore.Mask?, for id: UUID,
                       record: Bool = true) -> Bool {
        guard let index = layers.firstIndex(where: { $0.id == id }) else { return false }
        let clean = mask.flatMap { VectorMaskCore.sanitized($0) }
        if mask != nil, clean == nil { return false }
        if record {
            pushHistory(clean == nil ? "Remove Vector Mask" : "Vector Mask")
        }
        layers[index].vectorMask = clean
        compositeCache = nil
        commit()
        return true
    }

    func setLayerFill(_ id: UUID, fill: Double, record: Bool = true) {
        guard let index = layers.firstIndex(where: { $0.id == id }) else { return }
        if record { pushHistory("Fill Layer") }
        layers[index].fillOpacity = min(1, max(0, fill))
        compositeCache = nil
        commit()
    }

    /// 从工程包恢复（文档整体替换，历史清空）。
    func restoreProject(manifest: ImageEditorProjectManifest,
                        bitmaps: [UUID: CGImage],
                        masks: [UUID: CGImage],
                        groups: [UUID: LayerGroup]) {
        canvasSize = CGSize(width: manifest.canvasWidth, height: manifest.canvasHeight)
        cropRect = manifest.cropRect
        pixelFormat = ImagePixelFormat(
            space: ImagePixelFormat.WorkingSpace(rawValue: manifest.workingSpace) ?? .sRGB,
            bitDepth: manifest.bitDepth,
            sourceProfileName: manifest.sourceProfileName)
        self.layers = manifest.layers.map { record in
            var layer = ImageEditorLayer(id: record.id, name: record.name)
            layer.isVisible = record.visible
            layer.opacity = record.opacity
            layer.fillOpacity = record.fillOpacity
            layer.blend = ImageEditorBlend.allCases.first {
                $0.rawValue.lowercased() == record.blend.lowercased() } ?? .normal
            layer.offset = CGSize(width: record.offsetX, height: record.offsetY)
            layer.scale = record.scale
            layer.rotation = record.rotation
            layer.skewX = record.skewX
            layer.skewY = record.skewY
            layer.isLocked = record.locked
            layer.isAdjustment = record.isAdjustment
            layer.hasMask = record.hasMask
            layer.maskInverted = record.maskInverted
            layer.vectorMask = record.vectorMask
            layer.groupID = record.groupID
            layer.textSpec = record.textSpec
            layer.shapeSpec = record.shapeSpec
            layer.source = record.source
            layer.psdAdjustment = record.psdAdjustment
            layer.adjust = record.adjust
            layer.filter = record.filter.flatMap { raw in
                ImageFilterPreset.allCases.first { $0.rawValue == raw } }
            layer.proFilters = record.proFilters
            layer.style = record.style
            layer.clipsToLayerBelow = record.clipsToLayerBelow == true ? true : nil
            return layer
        }
        self.bitmaps = bitmaps
        self.masks = masks
        self.groups = groups
        releaseOrphanedClipping()
        activeLayerID = manifest.activeLayerID
        selection = ImageEditorSelection()
        undoStack.removeAll()
        redoStack.removeAll()
        historyTitles = []
        replaySteps.removeAll()
        redoCount = 0
        previewAdjust = nil
        previewFilter = nil
        compositeCache = nil
        displayCache = nil
        originalImage = nil
        let sanitizedFrames = ImageFrameRoundtripCore.sanitize(
            frameSequence: manifest.frameSequence,
            frameDelays: manifest.frameDelays,
            layerIDs: Set(manifest.layers.map(\.id)))
        frameSequence = sanitizedFrames.frameSequence
        frameDelays = sanitizedFrames.frameDelays
        if let firstDelay = sanitizedFrames.frameDelays?.first {
            suggestedFrameAnimationDuration = min(
                FrameAnimationCore.maxDuration,
                max(FrameAnimationCore.minDuration, firstDelay))
        } else {
            suggestedFrameAnimationDuration = nil
        }
        frameLoadWarning = sanitizedFrames.warning?.rawValue
        isDirty = false
        revision += 1
    }

    /// 从结构化崩溃草稿恢复（v0.9.45 I-16）：复用工程恢复路径保留图层/蒙版/
    /// 文字/形状/调整/滤镜/crop，但草稿是未保存的修改——恢复后必须标脏，且
    /// 可选保留源图锚点供"还原全部"使用（不改变 `.desimage` 的恢复语义）。
    func restoreProjectForDraft(manifest: ImageEditorProjectManifest,
                                bitmaps: [UUID: CGImage],
                                masks: [UUID: CGImage],
                                groups: [UUID: LayerGroup],
                                originalImage: CGImage? = nil,
                                originalName: String? = nil) {
        restoreProject(manifest: manifest, bitmaps: bitmaps, masks: masks, groups: groups)
        if let originalImage {
            self.originalImage = originalImage
            self.originalName = originalName ?? "Background"
        }
        isDirty = true
    }

    /// 路径文字（v0.9.4 件 6-2）：形状层 → 几何快照。形状不存在/不是椭圆或
    /// 矩形时清掉附着，文字回退锚点（渲染层无需再查图层）。
    private func resolvedPathSpec(_ spec: ImageTextSpec) -> ImageTextSpec {
        var out = spec
        guard let layerID = spec.pathLayerID else {
            out.pathGeometry = nil
            return out
        }
        if let shape = layers.first(where: { $0.id == layerID })?.shapeSpec,
           let geometry = ImagePathGeometry(shape: shape) {
            out.pathGeometry = geometry
        } else {
            out.pathLayerID = nil
            out.pathGeometry = nil
        }
        return out
    }

    /// 形状规格变化后，重渲染附着在它上面的文字层（文字随形状走）。
    private func refreshPathTextLayers(shapeID: UUID) {
        guard let shape = layers.first(where: { $0.id == shapeID })?.shapeSpec else { return }
        for index in layers.indices {
            guard var spec = layers[index].textSpec,
                  spec.pathLayerID == shapeID else { continue }
            if let geometry = ImagePathGeometry(shape: shape) {
                spec.pathGeometry = geometry
            } else {
                spec.pathLayerID = nil
                spec.pathGeometry = nil
            }
            if let rendered = ImageEditorRaster.renderTextLayer(spec,
                                                                canvasSize: canvasSize) {
                bitmaps[layers[index].id] = rendered
                if let box = ImageEditorRaster.maskBounds(rendered) {
                    spec.inkBoxX = Double(box.minX)
                    spec.inkBoxY = Double(box.minY)
                    spec.inkBoxW = Double(box.width)
                    spec.inkBoxH = Double(box.height)
                }
            }
            layers[index].textSpec = spec
        }
    }

    /// 形状层被删除/合并后，附着的文字回退为锚点文字。
    private func detachPathTextLayers(shapeID: UUID) {
        for index in layers.indices {
            guard var spec = layers[index].textSpec,
                  spec.pathLayerID == shapeID else { continue }
            spec.pathLayerID = nil
            spec.pathGeometry = nil
            if let rendered = ImageEditorRaster.renderTextLayer(spec,
                                                                canvasSize: canvasSize) {
                bitmaps[layers[index].id] = rendered
                if let box = ImageEditorRaster.maskBounds(rendered) {
                    spec.inkBoxX = Double(box.minX)
                    spec.inkBoxY = Double(box.minY)
                    spec.inkBoxW = Double(box.width)
                    spec.inkBoxH = Double(box.height)
                }
            }
            layers[index].textSpec = spec
        }
    }

    /// 重编辑文字层：位图按新规格重渲染；offset/scale/rotation 保留
    /// （几何不动 = 视觉位置不变）。空文本由调用方决定（UI 删层）。
    @discardableResult
    func updateTextLayer(_ id: UUID, spec: ImageTextSpec) -> Bool {
        guard let index = layers.firstIndex(where: { $0.id == id }),
              layers[index].textSpec != nil, !layers[index].isLocked else { return false }
        let trimmed = spec.text.trimmingCharacters(in: .whitespacesAndNewlines)
        var newSpec = resolvedPathSpec(spec)
        guard !trimmed.isEmpty,
              let rendered = ImageEditorRaster.renderTextLayer(newSpec,
                                                               canvasSize: canvasSize)
        else { return false }
        if let box = ImageEditorRaster.maskBounds(rendered) {
            newSpec.inkBoxX = Double(box.minX)
            newSpec.inkBoxY = Double(box.minY)
            newSpec.inkBoxW = Double(box.width)
            newSpec.inkBoxH = Double(box.height)
        }
        pushHistory("Edit Text")
        layers[index].textSpec = newSpec
        layers[index].name = "Text · \(String(trimmed.prefix(12)))"
        bitmaps[id] = rendered
        compositeCache = nil
        commit()
        return true
    }

    func textSpec(of id: UUID) -> ImageTextSpec? {
        layers.first { $0.id == id }?.textSpec
    }

    /// 命中测试（文字工具点回）：从上往下找第一个文字墨迹命中（容差 8px）。
    func textLayerID(at base: CGPoint) -> UUID? {
        for layer in layers.reversed() where layer.isVisible && layer.textSpec != nil {
            guard let spec = layer.textSpec else { continue }
            let local = CGPoint(x: base.x - layer.offset.width,
                                y: base.y - layer.offset.height)
            let box = CGRect(x: spec.inkBoxX, y: spec.inkBoxY,
                             width: spec.inkBoxW, height: spec.inkBoxH)
                .insetBy(dx: -8, dy: -8)
            if box.contains(local) { return layer.id }
        }
        return nil
    }

    @discardableResult
    func addLayer(name: String? = nil, bitmap: CGImage? = nil) -> UUID? {
        pushHistory("New Layer")
        let layer = ImageEditorLayer(id: UUID(),
                                     name: name ?? "Layer \(layers.count)")
        let index = layers.firstIndex { $0.id == activeLayerID }.map { $0 + 1 } ?? layers.count
        layers.insert(layer, at: index)
        bitmaps[layer.id] = bitmap ?? ImageEditorRaster.transparent(size: canvasSize,
                                                                    format: pixelFormat)
        activeLayerID = layer.id
        compositeCache = nil
        commit()
        return layer.id
    }

    func duplicateActiveLayer() {
        guard let index = layers.firstIndex(where: { $0.id == activeLayerID }),
              let bitmap = bitmaps[activeLayerID] else { return }
        pushHistory("Duplicate Layer")
        var copy = layers[index]
        copy.id = UUID()
        copy.name += " copy"
        layers.insert(copy, at: index + 1)
        bitmaps[copy.id] = bitmap
        // 蒙版一并复制（v0.8.54 批 6）
        if let mask = masks[layers[index].id] {
            masks[copy.id] = mask
        }
        activeLayerID = copy.id
        compositeCache = nil
        commit()
    }

    func deleteActiveLayer() {
        guard layers.count > 1,
              let index = layers.firstIndex(where: { $0.id == activeLayerID }) else { return }
        pushHistory("Delete Layer")
        let removed = layers.remove(at: index)
        bitmaps[removed.id] = nil
        masks[removed.id] = nil
        detachPathTextLayers(shapeID: removed.id)
        // 删除组内最后一员时解散该组（空组无意义）
        if let gid = removed.groupID,
           !layers.contains(where: { $0.groupID == gid }) {
            groups[gid] = nil
        }
        let next = min(index, layers.count - 1)
        activeLayerID = layers[max(0, next)].id
        releaseOrphanedClipping()
        compositeCache = nil
        commit()
    }

    /// PSD 导出用：把单层按画布渲染成 8-bit RGBA 图像。渲染副本把
    /// opacity 置 1、可见置 true、blend 置 normal——PSD 记录里另存这些
    /// 元数据，避免重复应用；调整层无内容像素，由调用方跳过。
    /// PSD 导出用：图层蒙版（灰度）；不存在返回 nil。反相由 writer 处理。
    func psdMask(for layer: ImageEditorLayer) -> CGImage? {
        masks[layer.id]
    }

    func renderedLayerForPSD(_ layer: ImageEditorLayer) -> CGImage? {
        guard !layer.isAdjustment, bitmaps[layer.id] != nil else { return nil }
        var copy = layer
        copy.opacity = 1
        copy.isVisible = true
        copy.blend = .normal
        return ImageEditorRaster.composite(
            layers: [copy], bitmaps: bitmaps, size: canvasSize,
            masks: masks,
            format: ImagePixelFormat(space: pixelFormat.space,
                                     bitDepth: pixelFormat.clampedBitDepth))
    }

    // MARK: - PSD 图层导入（v0.8.88 批 3 件 9）

    /// 用解析出的 PSD 图层重建文档（只读子集；组按 lsct 分节恢复）。
    func importPSDLayers(_ parsed: PSDLayerParser.Result) {
        layers = []
        bitmaps = [:]
        masks = [:]
        groups = [:]
        canvasSize = CGSize(width: parsed.width, height: parsed.height)
        pixelFormat = ImagePixelFormat(space: .sRGB,
                                       bitDepth: parsed.depth == 16 ? 16 : 8)
        var stack: [UUID] = []
        for item in parsed.layers {
            if item.isGroupEnd {
                if stack.isEmpty == false { stack.removeLast() }
                continue
            }
            if item.isGroupStart {
                let gid = UUID()
                groups[gid] = LayerGroup(id: gid,
                                         name: item.name.isEmpty ? "Group" : item.name)
                stack.append(gid)
                continue
            }
            if item.bitmap == nil, let adjustment = item.adjustment {
                var layer = ImageEditorLayer(
                    id: UUID(), name: item.name.isEmpty ? "Adjustment" : item.name)
                layer.isAdjustment = true
                layer.psdAdjustment = adjustment
                layer.opacity = item.opacity
                layer.blend = PSDLayerParser.blend(for: item.blendKey)
                layer.isVisible = item.visible
                layer.groupID = stack.last
                layers.append(layer)
                continue
            }
            guard let bitmap = item.bitmap else { continue }
            var layer = ImageEditorLayer(id: UUID(),
                                         name: item.name.isEmpty ? "Layer" : item.name)
            layer.opacity = item.opacity
            layer.blend = PSDLayerParser.blend(for: item.blendKey)
            layer.clipsToLayerBelow = item.clipping > 0 ? true : nil
            layer.isVisible = item.visible
            layer.offset = CGSize(width: item.rect.minX, height: item.rect.minY)
            layer.groupID = stack.last
            layers.append(layer)
            bitmaps[layer.id] = bitmap
            if let mask = item.mask {
                masks[layer.id] = mask
                layers[layers.count - 1].hasMask = true
            }
            if let smart = item.smartObject {
                let name = smart.fileName ?? item.name
                if smart.isLinked, let path = smart.path,
                   let linked = LayerSourceCore.link(
                    url: URL(fileURLWithPath: path), fileName: name,
                    pixelWidth: bitmap.width, pixelHeight: bitmap.height) {
                    layers[layers.count - 1].source = linked
                } else {
                    layers[layers.count - 1].source = LayerSource(
                        kind: smart.isLinked ? .missing : .embedded,
                        fileName: name, pixelWidth: bitmap.width,
                        pixelHeight: bitmap.height, sha256: "",
                        linkedPath: smart.path)
                }
            }
        }
        if layers.isEmpty {
            let base = ImageEditorLayer(id: UUID(), name: "Layer 1")
            layers = [base]
            bitmaps[base.id] = ImageEditorRaster.transparent(size: canvasSize,
                                                              format: pixelFormat)
        }
        activeLayerID = layers.last!.id
        selection = ImageEditorSelection()
        undoStack.removeAll()
        redoStack.removeAll()
        historyTitles = []
        replaySteps.removeAll()
        redoCount = 0
        previewAdjust = nil
        previewFilter = nil
        compositeCache = nil
        isDirty = false
        originalImage = composite()
        originalName = layers.last?.name ?? "Layer 1"
        revision += 1
    }

    // MARK: - 文档快照（v0.8.88 批 2 件 2）

    struct DocumentSnapshot: Identifiable {
        let id: UUID
        var name: String
        var layers: [ImageEditorLayer]
        var bitmaps: [UUID: CGImage]
        var masks: [UUID: CGImage]
        var selection: ImageEditorSelection
        var canvasSize: CGSize
        var pixelFormat: ImagePixelFormat
        var activeLayerID: UUID
        var groups: [UUID: LayerGroup]
        var thumbnail: CGImage?
    }

    /// 命名快照（会话内，最多 10 个，超出丢最旧）。位图/蒙版是不可变 CGImage，
    /// 快照只持引用——后续编辑替换新图，不会改写快照。
    @Published private(set) var snapshots: [DocumentSnapshot] = []
    static let maxSnapshots = 10

    @discardableResult
    func takeSnapshot(name: String? = nil) -> UUID {
        let snapshot = DocumentSnapshot(
            id: UUID(),
            name: name?.isEmpty == false ? name! : "Snapshot \(snapshots.count + 1)",
            layers: layers, bitmaps: bitmaps, masks: masks,
            selection: selection, canvasSize: canvasSize,
            pixelFormat: pixelFormat, activeLayerID: activeLayerID,
            groups: groups,
            thumbnail: displayComposite(maxSide: 160))
        snapshots.insert(snapshot, at: 0)
        if snapshots.count > Self.maxSnapshots {
            snapshots.removeLast(snapshots.count - Self.maxSnapshots)
        }
        return snapshot.id
    }

    @discardableResult
    func restoreSnapshot(id: UUID) -> Bool {
        guard let snapshot = snapshots.first(where: { $0.id == id }) else { return false }
        pushHistory("Restore Snapshot")
        layers = snapshot.layers
        bitmaps = snapshot.bitmaps
        masks = snapshot.masks
        selection = snapshot.selection
        canvasSize = snapshot.canvasSize
        pixelFormat = snapshot.pixelFormat
        activeLayerID = snapshot.activeLayerID
        selectedLayerIDs = [snapshot.activeLayerID]
        groups = snapshot.groups
        compositeCache = nil
        commit()
        return true
    }

    func deleteSnapshot(id: UUID) {
        snapshots.removeAll { $0.id == id }
    }

    // MARK: - 图层蒙版（v0.8.54 批 2）

    /// 给活动层添加白色蒙版（全显示，画黑隐藏）。
    func addMask() {
        guard !activeLayerID.uuidString.isEmpty,
              masks[activeLayerID] == nil,
              let bitmap = bitmaps[activeLayerID] else { return }
        pushHistory("Add Mask")
        let w = bitmap.width, h = bitmap.height
        guard let ctx = CGContext(data: nil, width: w, height: h,
                                  bitsPerComponent: 8, bytesPerRow: w,
                                  space: CGColorSpaceCreateDeviceGray(),
                                  bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        masks[activeLayerID] = ctx.makeImage()
        if let idx = layers.firstIndex(where: { $0.id == activeLayerID }) {
            layers[idx].hasMask = true
        }
        compositeCache = nil
        commit()
    }

    /// 移除图层蒙版（内容位图不变）。
    func removeMask() {
        pushHistory("Remove Mask")
        masks[activeLayerID] = nil
        if let idx = layers.firstIndex(where: { $0.id == activeLayerID }) {
            layers[idx].hasMask = false
            layers[idx].maskInverted = false
        }
        compositeCache = nil
        commit()
    }

    /// 反转蒙版（黑白互换）。
    func invertMask() {
        guard let mask = masks[activeLayerID] else { return }
        pushHistory("Invert Mask")
        let w = mask.width, h = mask.height
        guard let ctx = CGContext(data: nil, width: w, height: h,
                                  bitsPerComponent: 8, bytesPerRow: w,
                                  space: CGColorSpaceCreateDeviceGray(),
                                  bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }
        ctx.setFillColor(gray: 0, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.setBlendMode(.difference)
        ctx.draw(mask, in: CGRect(x: 0, y: 0, width: w, height: h))
        masks[activeLayerID] = ctx.makeImage()
        if let idx = layers.firstIndex(where: { $0.id == activeLayerID }) {
            layers[idx].maskInverted.toggle()
        }
        compositeCache = nil
        commit()
    }

    /// 在蒙版上画软边圆（color: 0 = 黑隐藏 / 1 = 白显示）。画笔工具蒙版模式调用。
    func paintMask(at point: CGPoint, radius: CGFloat, gray: Double) {
        guard let mask = masks[activeLayerID] else { return }
        let w = mask.width, h = mask.height
        let softMask = ImageEditorRaster.softMask(
            size: CGSize(width: w, height: h),
            center: CGPoint(x: point.x, y: CGFloat(h) - point.y),
            radius: radius, strength: gray
        )
        guard let overlay = softMask else { return }
        guard let ctx = CGContext(data: nil, width: w, height: h,
                                  bitsPerComponent: 8, bytesPerRow: w,
                                  space: CGColorSpaceCreateDeviceGray(),
                                  bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }
        ctx.draw(mask, in: CGRect(x: 0, y: 0, width: w, height: h))
        // gray > 0.5 = 白（显示），gray < 0.5 = 黑（隐藏）；最大亮度合成。
        ctx.setBlendMode(gray > 0.5 ? .plusLighter : .multiply)
        ctx.draw(overlay, in: CGRect(x: 0, y: 0, width: w, height: h))
        masks[activeLayerID] = ctx.makeImage()
        compositeCache = nil
        revision += 1
    }

    /// 精修结果写成活动层蒙版（v0.8.88）：要求层位图与画布同尺寸且无偏移——
    /// 蒙版在 Raster 里直接乘到层位图上，带 offset 的层需要另一套坐标映射。
    @discardableResult
    func applyRefinedLayerMask(_ mask: CGImage) -> Bool {
        let id = activeLayerID
        guard let bitmap = bitmaps[id],
              let layer = activeLayer,
              Int(layer.offset.width) == 0, Int(layer.offset.height) == 0,
              bitmap.width == Int(canvasSize.width.rounded()),
              bitmap.height == Int(canvasSize.height.rounded()) else {
            return false
        }
        pushHistory("Refine Mask")
        masks[id] = mask
        if let index = layers.firstIndex(where: { $0.id == id }) {
            layers[index].hasMask = true
            layers[index].maskInverted = false
        }
        compositeCache = nil
        commit()
        return true
    }

    /// 精修结果落成新图层（合成位图 + 蒙版），用于"输出到新建图层"。
    @discardableResult
    func addRefinedLayer(bitmap: CGImage, mask: CGImage,
                         name: String = "Refined") -> UUID? {
        guard let id = addLayer(name: name, bitmap: bitmap) else { return nil }
        masks[id] = mask
        if let index = layers.firstIndex(where: { $0.id == id }) {
            layers[index].hasMask = true
            layers[index].maskInverted = false
        }
        compositeCache = nil
        revision += 1
        return id
    }

    /// 蒙版位图（图层面板缩略图 / 导出）。
    func mask(for layerID: UUID) -> CGImage? { masks[layerID] }

    func moveActiveLayer(up: Bool) {
        guard let index = layers.firstIndex(where: { $0.id == activeLayerID }) else { return }
        let target = up ? index + 1 : index - 1
        guard layers.indices.contains(target) else { return }
        pushHistory(up ? "Raise Layer" : "Lower Layer")
        layers.swapAt(index, target)
        releaseOrphanedClipping()
        compositeCache = nil
        commit()
    }

    /// 图层缩略图（按 revision 缓存，面板绘制用）。
    func thumbnail(for id: UUID, maxSide: CGFloat = 48) -> CGImage? {
        if let cached = thumbnailCache[id], cached.revision == revision {
            return cached.image
        }
        guard let bitmap = bitmaps[id] else { return nil }
        let scale = min(1, maxSide / CGFloat(max(bitmap.width, bitmap.height)))
        let w = max(1, Int(CGFloat(bitmap.width) * scale))
        let h = max(1, Int(CGFloat(bitmap.height) * scale))
        guard let small = ImageTransforms.resized(bitmap, width: w, height: h) else { return nil }
        thumbnailCache[id] = (revision, small)
        return small
    }

    // MARK: - 帧序列编辑（v0.9.26 ⑥-1）

    /// 当前帧列表（无 frameSequence 的普通文档返回空数组）。
    func frameSequenceFrames() -> [FrameSequenceEditCore.Frame] {
        guard let ids = frameSequence, !ids.isEmpty else { return [] }
        let names = Dictionary(uniqueKeysWithValues: layers.map { ($0.id, $0.name) })
        let delays = frameDelays.flatMap { $0.count == ids.count ? $0 : nil }
        return FrameSequenceEditCore.frames(ids: ids, names: names, delays: delays)
    }

    private var uniformFrameDefault: Double {
        suggestedFrameAnimationDuration ?? FrameSequenceEditCore.defaultDelay
    }

    private func commitFrameSequence(title: String, ids: [UUID], delays: [Double]?) -> Bool {
        guard ids.count >= 1, ids.count <= FrameSequenceEditCore.maxFrames else { return false }
        if let delays, delays.count != ids.count { return false }
        if let delay = delays?.first(where: { !$0.isFinite || $0 < FrameSequenceEditCore.minDelay || $0 > FrameSequenceEditCore.maxDelay }) {
            _ = delay
            return false
        }
        pushHistory(title)
        frameSequence = ids
        frameDelays = delays
        compositeCache = nil
        commit()
        return true
    }

    @discardableResult
    func moveFrame(from: Int, to: Int) -> FrameSequenceEditCore.Failure? {
        guard let ids = frameSequence, !ids.isEmpty else { return .noSequence }
        guard ids.indices.contains(from), ids.indices.contains(to) else { return .indexOutOfRange }
        guard from != to else { return nil }
        var nextIDs = ids
        let moved = nextIDs.remove(at: from)
        nextIDs.insert(moved, at: to)
        var nextDelays: [Double]?
        if frameDelays != nil {
            var delays = FrameSequenceEditCore.delaysAligned(
                frameDelays, count: ids.count, defaultDelay: uniformFrameDefault)
            let movedDelay = delays.remove(at: from)
            delays.insert(movedDelay, at: to)
            nextDelays = delays
        }
        guard commitFrameSequence(title: "Move Frame", ids: nextIDs, delays: nextDelays) else {
            return .indexOutOfRange
        }
        return nil
    }

    @discardableResult
    func deleteFrame(at index: Int) -> FrameSequenceEditCore.Failure? {
        guard let ids = frameSequence, !ids.isEmpty else { return .noSequence }
        guard ids.indices.contains(index) else { return .indexOutOfRange }
        guard ids.count > 1 else { return .emptySequence }
        var nextIDs = ids
        nextIDs.remove(at: index)
        var nextDelays: [Double]?
        if frameDelays != nil {
            var delays = FrameSequenceEditCore.delaysAligned(
                frameDelays, count: ids.count, defaultDelay: uniformFrameDefault)
            delays.remove(at: index)
            nextDelays = delays
        }
        guard commitFrameSequence(title: "Delete Frame", ids: nextIDs, delays: nextDelays) else {
            return .emptySequence
        }
        return nil
    }

    @discardableResult
    func duplicateFrame(at index: Int) -> FrameSequenceEditCore.Failure? {
        guard let ids = frameSequence, !ids.isEmpty else { return .noSequence }
        guard ids.indices.contains(index) else { return .indexOutOfRange }
        guard ids.count < FrameSequenceEditCore.maxFrames else { return .tooManyFrames }
        guard let source = layers.first(where: { $0.id == ids[index] }) else {
            return .indexOutOfRange
        }
        pushHistory("Duplicate Frame")
        var copy = source
        copy.id = UUID()
        copy.name = "\(source.name) copy"
        let sourceLayerIndex = layers.firstIndex(where: { $0.id == source.id }) ?? (layers.count - 1)
        layers.insert(copy, at: sourceLayerIndex + 1)
        if let bitmap = bitmaps[source.id] { bitmaps[copy.id] = bitmap }
        if let mask = masks[source.id] { masks[copy.id] = mask }
        var nextIDs = ids
        nextIDs.insert(copy.id, at: index + 1)
        var nextDelays: [Double]?
        if frameDelays != nil {
            var delays = FrameSequenceEditCore.delaysAligned(
                frameDelays, count: ids.count, defaultDelay: uniformFrameDefault)
            delays.insert(delays[index], at: index + 1)
            nextDelays = delays
        }
        frameSequence = nextIDs
        frameDelays = nextDelays
        compositeCache = nil
        commit()
        return nil
    }

    @discardableResult
    func setFrameDelay(at index: Int, seconds: Double) -> FrameSequenceEditCore.Failure? {
        guard let ids = frameSequence, !ids.isEmpty else { return .noSequence }
        guard ids.indices.contains(index) else { return .indexOutOfRange }
        guard let clamped = FrameSequenceEditCore.clampedDelay(seconds) else {
            return .invalidDelay
        }
        var delays = FrameSequenceEditCore.delaysAligned(
            frameDelays, count: ids.count, defaultDelay: uniformFrameDefault)
        delays[index] = clamped
        guard commitFrameSequence(title: "Frame Delay", ids: ids, delays: delays) else {
            return .invalidDelay
        }
        return nil
    }

    @discardableResult
    func resetFrameDelays() -> FrameSequenceEditCore.Failure? {
        guard let ids = frameSequence, !ids.isEmpty else { return .noSequence }
        guard frameDelays != nil else { return nil }
        guard commitFrameSequence(title: "Reset Frame Timing", ids: ids, delays: nil) else {
            return .invalidDelay
        }
        return nil
    }

    /// 拖拽排序：传入"自下而上"的新顺序。
    func reorderLayers(_ newOrder: [ImageEditorLayer]) {
        guard newOrder.map(\.id) != layers.map(\.id) else { return }
        pushHistory("Reorder Layers")
        layers = newOrder
        releaseOrphanedClipping()
        compositeCache = nil
        commit()
    }

    struct StackResult {
        let layerID: UUID
        let transforms: [LayerStackCore.Transform]
    }

    /// 自动对齐 + 堆栈（v0.9.20 ⑥-1；v0.9.25 ⑥-1 增加旋转/缩放校正）：
    /// 选中的像素层各自渲染成画布位图，以第一层为基准对齐，按模式逐像素合成
    /// 一个**新图层**插在最上层；原图层保持不动。一次 undo。返回新层 id。
    @discardableResult
    func alignAndStackSelectedLayers(mode: LayerStackCore.Mode, align: Bool) -> UUID? {
        alignAndStackSelectedLayersDetailed(mode: mode, align: align, transform: false)?.layerID
    }

    func alignAndStackSelectedLayersDetailed(mode: LayerStackCore.Mode, align: Bool,
                                             transform: Bool) -> StackResult? {
        let selected = layers.indices.filter {
            selectedLayerIDs.contains(layers[$0].id) && bitmaps[layers[$0].id] != nil
        }
        guard selected.count >= 2 else { return nil }
        let size = canvasSize
        let w = Int(size.width), h = Int(size.height)
        guard w > 0, h > 0 else { return nil }

        // 渲染每层画布位图（先烘参数，再画到画布尺寸——与 mergeDown 同法）。
        // transform=true 用合成器单独渲染该层：包含 rotation/scale/offset；
        // transform=false 保持旧行为（只按 offset 平移，兼容旧桥/测试）。
        var canvases: [CGImage] = []
        for index in selected {
            bakeForMerge(at: index)
            guard let bitmap = bitmaps[layers[index].id] else { continue }
            let rendered: CGImage?
            if transform {
                var solo = layers[index]
                solo.isVisible = true
                solo.opacity = 1
                solo.fillOpacity = 1
                solo.blend = .normal
                solo.groupID = nil
                solo.clipsToLayerBelow = nil
                rendered = ImageEditorRaster.composite(
                    layers: [solo], bitmaps: bitmaps, size: size, masks: masks,
                    format: ImagePixelFormat(space: pixelFormat.space, bitDepth: 8))
            } else {
                guard let ctx = ImagePixelFormat.of(bitmap).makeContext(width: w, height: h) else {
                    continue
                }
                let layer = layers[index]
                ctx.draw(bitmap, in: CGRect(x: layer.offset.width,
                                            y: -layer.offset.height,
                                            width: CGFloat(w), height: CGFloat(h)))
                rendered = ctx.makeImage()
            }
            if let rendered { canvases.append(rendered) }
        }
        guard canvases.count >= 2 else { return nil }

        var stackCanvases = canvases
        var shifts: [(dx: Int, dy: Int)] = Array(repeating: (0, 0), count: canvases.count)
        var transforms = Array(repeating: LayerStackCore.Transform.identity, count: canvases.count)
        if align {
            let baseGray = LayerStackCore.grayscale(canvases[0])
            if transform {
                let rgba8 = ImagePixelFormat(space: pixelFormat.space, bitDepth: 8)
                for index in 1..<canvases.count {
                    let gray = LayerStackCore.grayscale(canvases[index])
                    let estimated: LayerStackCore.Transform
                    switch LayerStackCore.alignSimilarity(base: baseGray, layer: gray) {
                    case .success(let value):
                        estimated = value
                    case .failure:
                        // 低置信度回退到既有平移对齐，不让原本能跑通的堆栈失败。
                        switch LayerStackCore.align(base: baseGray, layer: gray) {
                        case .success(let alignment):
                            estimated = LayerStackCore.Transform(
                                dx: -Double(alignment.dx), dy: -Double(alignment.dy),
                                rotationDegrees: 0, scale: 1, confidence: alignment.confidence)
                        case .failure:
                            return nil
                        }
                    }
                    transforms[index] = estimated
                    guard !estimated.isNearIdentity else { continue }
                    guard let ctx = rgba8.makeContext(width: w, height: h) else { return nil }
                    ctx.interpolationQuality = .high
                    let cx = CGFloat(w) / 2, cy = CGFloat(h) / 2
                    // 文档坐标 y 向下、正角度顺时针；CG 上为 y-up，平移 dy 取反、旋转取负。
                    ctx.translateBy(x: cx + CGFloat(estimated.dx),
                                    y: cy - CGFloat(estimated.dy))
                    ctx.rotate(by: CGFloat(-estimated.rotationDegrees * .pi / 180))
                    ctx.scaleBy(x: CGFloat(estimated.scale), y: CGFloat(estimated.scale))
                    ctx.translateBy(x: -cx, y: -cy)
                    ctx.draw(canvases[index], in: CGRect(x: 0, y: 0,
                                                        width: CGFloat(w), height: CGFloat(h)))
                    guard let aligned = ctx.makeImage() else { return nil }
                    stackCanvases[index] = aligned
                }
                let summary = transforms.map {
                    String(format: "r=%.2f s=%.3f d=%.1f,%.1f c=%.2f",
                           $0.rotationDegrees, $0.scale, $0.dx, $0.dy, $0.confidence)
                }.joined(separator: " | ")
                Logger(subsystem: "me.siwi.Desire", category: "image")
                    .info("stack similarity transforms: \(summary, privacy: .public)")
            } else {
                // 旧平移路径（行为保持）：shifts 来自 align，堆栈采样时再减。
                for image in canvases.dropFirst() {
                    let gray = LayerStackCore.grayscale(image)
                    switch LayerStackCore.align(base: baseGray, layer: gray) {
                    case .success(let alignment):
                        shifts.append((alignment.dx, alignment.dy))
                    case .failure:
                        return nil
                    }
                }
                transforms = shifts.map { shift in
                    LayerStackCore.Transform(dx: -Double(shift.dx), dy: -Double(shift.dy),
                                             rotationDegrees: 0, scale: 1, confidence: 0)
                }
            }
        }

        // 逐像素堆栈（RGBA8）。
        guard let baseData = stackCanvases[0].dataProvider?.data else { return nil }
        let baseCount = CFDataGetLength(baseData)
        var channelSets: [[UInt8]] = [Array((baseData as Data))]
        for image in stackCanvases.dropFirst() {
            guard let data = image.dataProvider?.data else { return nil }
            channelSets.append(Array(data as Data))
        }

        var outPixels = [UInt8](repeating: 0, count: baseCount)
        var y = 0
        while y < h {
            var x = 0
            while x < w {
                let pixel = (y * w + x) * 4
                guard pixel + 3 < baseCount else { x += 1; continue }
                for channel in 0...2 {
                    var values: [Double] = []
                    for (set, shift) in zip(channelSets, shifts) {
                        let sx = x - shift.dx, sy = y - shift.dy
                        guard sx >= 0, sx < w, sy >= 0, sy < h else { continue }
                        let source = (sy * w + sx) * 4 + channel
                        guard source < set.count else { continue }
                        values.append(Double(set[source]))
                    }
                    let stackedValue = min(255, max(0, LayerStackCore.stackPixel(
                        values, mode: mode).rounded()))
                    outPixels[pixel + channel] = UInt8(stackedValue)
                }
                outPixels[pixel + 3] = 255
                x += 1
            }
            y += 1
        }

        guard let context = CGContext(data: &outPixels, width: w, height: h,
                                      bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let stacked = context.makeImage() else { return nil }
        pushHistory("Align & Stack")
        let newID = UUID()
        layers.append(ImageEditorLayer(id: newID, name: "Stack (\(mode.rawValue))"))
        bitmaps[newID] = stacked
        activeLayerID = newID
        selectedLayerIDs = [newID]
        releaseOrphanedClipping()
        compositeCache = nil
        commit()
        return StackResult(layerID: newID, transforms: transforms)
    }

    /// 向下合并：当前图层按自身透明度/混合叠加到下方图层。
    func mergeDown() {
        guard let index = layers.firstIndex(where: { $0.id == activeLayerID }),
              index > 0 else { return }
        // 合并前烘两层参数（合并产生新位图，参数必须落进去）
        bakeForMerge(at: index)
        bakeForMerge(at: index - 1)
        guard let upper = bitmaps[layers[index].id],
              let lower = bitmaps[layers[index - 1].id] else { return }
        pushHistory("Merge Down")
        let size = canvasSize
        let w = Int(size.width), h = Int(size.height)
        let merged: CGImage?
        if let ctx = ImagePixelFormat.of(lower).makeContext(width: w, height: h) {
            let lowerLayer = layers[index - 1]
            let upperLayer = layers[index]
            ctx.draw(lower, in: CGRect(x: lowerLayer.offset.width,
                                       y: -lowerLayer.offset.height,
                                       width: CGFloat(w), height: CGFloat(h)))
            ctx.saveGState()
            ctx.setAlpha(CGFloat(upperLayer.opacity))
            ctx.setBlendMode(upperLayer.blend.cgBlendMode)
            ctx.draw(upper, in: CGRect(x: upperLayer.offset.width,
                                       y: -upperLayer.offset.height,
                                       width: CGFloat(w), height: CGFloat(h)))
            ctx.restoreGState()
            merged = ctx.makeImage()
        } else {
            merged = lower
        }
        guard let merged else { return }
        layers[index - 1].offset = .zero
        bitmaps[layers[index - 1].id] = merged
        let removed = layers.remove(at: index)
        bitmaps[removed.id] = nil
        detachPathTextLayers(shapeID: removed.id)
        activeLayerID = layers[index - 1].id
        releaseOrphanedClipping()
        compositeCache = nil
        commit()
    }

    /// 盖章可见（v0.8.54 批 5）：把全部可见图层的合成结果作为**新图层**
    /// 置顶（不动既有层）——专业编辑器的 ⌘⌥⇧E 语义。
    @discardableResult
    func stampVisible(name: String = "Stamped") -> UUID? {
        guard let flat = composite() else { return nil }
        pushHistory("Stamp Visible")
        let layer = ImageEditorLayer(id: UUID(), name: name)
        layers.append(layer)
        bitmaps[layer.id] = flat
        activeLayerID = layer.id
        masks[layer.id] = nil
        compositeCache = nil
        commit()
        return layer.id
    }

    /// 拼合可见图层为单一背景层（隐藏层丢弃）。
    func flattenLayers() {
        guard layers.count > 1 else { return }
        pushHistory("Flatten")
        guard let flat = ImageEditorRaster.composite(layers: layers, bitmaps: bitmaps,
                                                     size: canvasSize, masks: masks) else { return }
        let background = ImageEditorLayer(id: UUID(), name: "Background")
        layers = [background]
        bitmaps = [background.id: flat]
        activeLayerID = background.id
        compositeCache = nil
        commit()
    }

    /// record 语义同 setLayerOpacity（fx 弹窗滑杆连续帧不进历史）。
    func setLayerStyle(_ id: UUID, style: ImageLayerStyle?, record: Bool = true) {
        guard let index = layers.firstIndex(where: { $0.id == id }) else { return }
        if record { pushHistory("Layer Style") }
        layers[index].style = style
        compositeCache = nil
        revision += 1
        isDirty = true
    }

    func setLayerLocked(_ id: UUID, locked: Bool) {
        guard let index = layers.firstIndex(where: { $0.id == id }) else { return }
        layers[index].isLocked = locked
        commit()
    }

    var debugCachedRevision: Int { compositeCache?.revision ?? -1 }

    func isLayerLocked(_ id: UUID) -> Bool {
        layers.first { $0.id == id }?.isLocked ?? false
    }

    var isActiveLayerLocked: Bool {
        activeLayer?.isLocked ?? false
    }

    /// 单选 / ⌘切换 / Shift 范围（面板顺序 = layers 从下到上）。
    func selectLayer(_ id: UUID, extending: Bool = false, range: Bool = false) {
        guard let index = layers.firstIndex(where: { $0.id == id }) else { return }
        if range, let anchor = layers.firstIndex(where: { $0.id == activeLayerID }) {
            let selected = layers[min(index, anchor)...max(index, anchor)].map(\.id)
            selectedLayerIDs.formUnion(selected)
            activeLayerID = id
            return
        }
        if extending {
            if selectedLayerIDs.contains(id) {
                selectedLayerIDs.remove(id)
                if selectedLayerIDs.isEmpty {
                    selectedLayerIDs = [id]
                    activeLayerID = id
                } else if activeLayerID == id {
                    activeLayerID = selectedLayerIDs.first ?? id
                }
            } else {
                selectedLayerIDs.insert(id)
                activeLayerID = id
            }
            return
        }
        selectedLayerIDs = [id]
        activeLayerID = id
    }

    /// 对齐（v0.9.10 ⑥-1）：选中层一次 offset 调整 + 一步 undo。
    @discardableResult
    func alignSelectedLayers(_ mode: ImageLayerAlignCore.Align) -> Int {
        let frames = layerFrames(selectedLayerIDs)
        let deltas = ImageLayerAlignCore.offsets(
            frames: frames, selected: selectedLayerIDs,
            canvasWidth: Double(canvasSize.width), canvasHeight: Double(canvasSize.height),
            mode: mode)
        return applyLayerDeltas(deltas, title: "Align Layers")
    }

    /// 分布（v0.9.10 ⑥-1）：至少 3 层；按中心等距，首尾不动。
    @discardableResult
    func distributeSelectedLayers(_ axis: ImageLayerAlignCore.Axis) -> Int {
        let deltas = ImageLayerAlignCore.distribution(
            frames: layerFrames(selectedLayerIDs), selected: selectedLayerIDs, axis: axis)
        return applyLayerDeltas(deltas, title: "Distribute Layers")
    }

    private func layerFrames(_ ids: Set<UUID>) -> [UUID: ImageLayerAlignCore.Frame] {
        var out: [UUID: ImageLayerAlignCore.Frame] = [:]
        for layer in layers where ids.contains(layer.id) && !layer.isLocked {
            guard let bitmap = bitmaps[layer.id],
                  let frame = ImageLayerAlignCore.frame(
                    bitmapWidth: bitmap.width, bitmapHeight: bitmap.height,
                    offsetX: Double(layer.offset.width), offsetY: Double(layer.offset.height),
                    scale: layer.scale, rotation: layer.rotation) else { continue }
            out[layer.id] = frame
        }
        return out
    }

    private func applyLayerDeltas(_ deltas: [UUID: ImageLayerAlignCore.Delta],
                                  title: String) -> Int {
        guard !deltas.isEmpty else { return 0 }
        pushHistory(title)
        for index in layers.indices {
            guard let delta = deltas[layers[index].id] else { continue }
            layers[index].offset = CGSize(
                width: (layers[index].offset.width + delta.dx).rounded(),
                height: (layers[index].offset.height + delta.dy).rounded())
        }
        compositeCache = nil
        commit()
        return deltas.count
    }

    func setLayerVisible(_ id: UUID, visible: Bool) {
        guard let index = layers.firstIndex(where: { $0.id == id }) else { return }
        pushHistory(visible ? "Show Layer" : "Hide Layer")
        layers[index].isVisible = visible
        releaseOrphanedClipping()
        compositeCache = nil
        commit()
    }

    // MARK: - 剪贴蒙版（v0.9.6 件 ⑥）

    /// 基底 = 同组、可见、非调整层、位于其下的最近像素层；被剪贴层自己不能当
    /// 别人的基底（首版不做链式剪贴）。
    func clippingBaseID(for layerID: UUID) -> UUID? {
        guard let index = layers.firstIndex(where: { $0.id == layerID }) else { return nil }
        let group = layers[index].groupID
        var cursor = index - 1
        while cursor >= 0 {
            let candidate = layers[cursor]
            if candidate.groupID == group,
               candidate.isVisible,
               !candidate.isAdjustment,
               !candidate.isClipped,
               bitmaps[candidate.id] != nil {
                return candidate.id
            }
            cursor -= 1
        }
        return nil
    }

    /// 建立/解除剪贴链接（一次历史）。基底不合法时返回 false 且不改状态。
    @discardableResult
    func setLayerClipped(_ id: UUID, clipped: Bool) -> Bool {
        guard let index = layers.firstIndex(where: { $0.id == id }) else { return false }
        if layers[index].isClipped == clipped { return true }
        if clipped {
            guard clippingBaseID(for: id) != nil else { return false }
        }
        pushHistory(clipped ? "Create Clipping Mask" : "Release Clipping Mask")
        layers[index].clipsToLayerBelow = clipped ? true : nil
        compositeCache = nil
        commit()
        return true
    }

    /// 结构变化（删除/重排/换组/隐藏基底）后清掉失效链接。
    func releaseOrphanedClipping() {
        var changed = false
        for index in layers.indices where layers[index].isClipped {
            if clippingBaseID(for: layers[index].id) == nil {
                layers[index].clipsToLayerBelow = nil
                changed = true
            }
        }
        if changed { compositeCache = nil }
    }

    /// record=false = 滑杆拖动中的连续帧（调用方在交互开始时
    /// beginContinuousEdit("Opacity Layer") 记一步）；离散调用（命令/桥）
    /// 默认每步进历史。
    func setLayerOpacity(_ id: UUID, opacity: Double, record: Bool = true) {
        guard let index = layers.firstIndex(where: { $0.id == id }) else { return }
        if record { pushHistory("Opacity Layer") }
        layers[index].opacity = min(1, max(0, opacity))
        compositeCache = nil
        commit()
    }

    func setLayerBlend(_ id: UUID, blend: ImageEditorBlend) {
        guard let index = layers.firstIndex(where: { $0.id == id }) else { return }
        pushHistory("Blend Layer")
        layers[index].blend = blend
        compositeCache = nil
        commit()
    }

    func renameLayer(_ id: UUID, name: String) {
        guard let index = layers.firstIndex(where: { $0.id == id }) else { return }
        layers[index].name = name
        commit()
    }

    // MARK: - 位图编辑

    /// 用新位图替换指定图层（一次历史）。`dirtyRect` 非空且该层无文字/形状
    /// 规格时走**脏矩形补丁**（v0.8.85 批 3 件 20）——只存矩形前后裁剪；
    /// 否则走全量快照（规格降级等结构变化需要可回退的完整状态）。
    func replaceBitmap(_ id: UUID, with image: CGImage, title: String,
                       dirtyRect: CGRect? = nil) {
        guard let old = bitmaps[id] else { return }
        let layerHasSpec = layers.first {
            $0.id == id
        }.map { $0.textSpec != nil || $0.shapeSpec != nil } ?? false
        if let dirtyRect, !layerHasSpec, let before = Self.croppedRegion(old, rect: dirtyRect),
           let after = Self.croppedRegion(image, rect: dirtyRect) {
            let bytes = before.width * before.height * 4
                + after.width * after.height * 4
            pushPatch(title: title, layerID: id, rect: dirtyRect,
                      before: before, after: after, bytes: bytes)
            bitmaps[id] = image
            // 显示预缩增量（v0.8.86 批 4）：只重绘脏矩形，别整层重采样。
            ImageEditorRaster.notePrescaleDirty(id: id, source: image,
                                                dirtyRect: dirtyRect)
            compositeCache = nil
            commit()
            return
        }
        pushHistory(title)
        bitmaps[id] = image
        // 位图被任意工具改写（画笔/滤镜/调整…）→ 不再是纯文字层，
        // 规格无法复现视觉，降级为普通像素层（文字工具点回不再可编辑）。
        if let index = layers.firstIndex(where: { $0.id == id }) {
            layers[index].textSpec = nil
            // 形状层同理：位图被别的工具改写 → 规格无法复现视觉，降级。
            layers[index].shapeSpec = nil
        }
        compositeCache = nil
        commit()
    }

    func replaceActiveBitmap(_ image: CGImage, title: String,
                             dirtyRect: CGRect? = nil) {
        replaceBitmap(activeLayerID, with: image, title: title, dirtyRect: dirtyRect)
    }

    /// 透视校正用（v0.9.5 件 6-1）：替换活动层并**把画布改成校正后的尺寸**
    /// （其余层按左上为原点裁切），整次只进一条历史。透视输出的自然尺寸就是
    /// 拉直后的文档矩形，保持原画布会把内容挤在左上并留下透明边。
    func replaceActiveBitmapAndResizeCanvas(_ image: CGImage, title: String) {
        let target = CGSize(width: image.width, height: image.height)
        pushHistory(title)
        bakeOffsets()
        if canvasSize != target {
            let rect = CGRect(origin: .zero, size: target)
            for (id, bitmap) in bitmaps {
                bitmaps[id] = ImageTransforms.cropped(bitmap, rect: rect) ?? bitmap
            }
        }
        bitmaps[activeLayerID] = image
        if let index = layers.firstIndex(where: { $0.id == activeLayerID }) {
            layers[index].textSpec = nil
            layers[index].shapeSpec = nil
        }
        canvasSize = target
        selection = ImageEditorSelection()
        compositeCache = nil
        commit()
    }

    /// 直接改位图但不进历史（画笔拖动中的中间帧；调用方在起始处 push 一次）。
    func setBitmapLive(_ id: UUID, _ image: CGImage) {
        guard bitmaps[id] != nil else { return }
        bitmaps[id] = image
        compositeCache = nil
        revision += 1
        isDirty = true
    }

    /// 为"一次拖动 = 一步历史"准备：拖拽开始前调一次。
    func beginContinuousEdit(_ title: String) {
        pushHistory(title)
    }

    /// 平移当前图层内容（move 工具）。
    /// 移动工具：只改图层偏移（不重采样、不裁内容），取整像素。
    func setLayerOffset(_ id: UUID, _ offset: CGSize) {
        guard let index = layers.firstIndex(where: { $0.id == id }) else { return }
        let rounded = CGSize(width: offset.width.rounded(), height: offset.height.rounded())
        guard layers[index].offset != rounded else { return }
        layers[index].offset = rounded
        compositeCache = nil
        revision += 1
        isDirty = true
    }

    /// 命令 API：相对移动当前图层（一步历史）。
    func nudgeActiveLayer(dx: CGFloat, dy: CGFloat) {
        guard dx != 0 || dy != 0,
              let index = layers.firstIndex(where: { $0.id == activeLayerID }) else { return }
        pushHistory("Move")
        layers[index].offset = CGSize(width: (layers[index].offset.width + dx).rounded(),
                                      height: (layers[index].offset.height + dy).rounded())
        compositeCache = nil
        commit()
    }

    /// 结构性操作（裁剪/缩放/旋转/翻转）前把偏移烘进像素：这些操作会改画布，
    /// 必须让"文档空间 == 位图空间"。
    private func bakeOffsets() {
        for index in layers.indices {
            let id = layers[index].id
            guard let bitmap = bitmaps[id] else { continue }
            bakeLayerGeometry(at: index, bitmap: bitmap)
        }
        compositeCache = nil
    }

    /// 把某一图层的 offset/scale/rotation 烘进画布大小的位图。
    private func bakeLayerGeometry(at index: Int, bitmap: CGImage) {
        let w = Int(canvasSize.width), h = Int(canvasSize.height)
        guard let ctx = ImagePixelFormat.of(bitmap).makeContext(width: w, height: h)
        else { return }
        let layer = layers[index]
        let bw = CGFloat(bitmap.width), bh = CGFloat(bitmap.height)
        let center = CGPoint(x: layer.offset.width + bw / 2,
                             y: CGFloat(h) - layer.offset.height - bh / 2)
        ctx.translateBy(x: center.x, y: center.y)
        if layer.rotation != 0 { ctx.rotate(by: CGFloat(-layer.rotation * .pi / 180)) }
        if layer.scale != 1 { ctx.scaleBy(x: CGFloat(layer.scale), y: CGFloat(layer.scale)) }
        ctx.draw(bitmap, in: CGRect(x: -bw / 2, y: -bh / 2, width: bw, height: bh))
        bitmaps[layer.id] = ctx.makeImage()
        // 文字层烘焙：纯平移折进规格锚点（仍可再编辑）；带缩放/旋转的
        // 烘焙无法用规格复现 → 降级为普通像素层。
        if layers[index].textSpec != nil {
            if layer.rotation == 0 && layer.scale == 1 {
                layers[index].textSpec?.anchorX =
                    (layers[index].textSpec!.anchorX + layer.offset.width).rounded()
                layers[index].textSpec?.anchorY =
                    (layers[index].textSpec!.anchorY + layer.offset.height).rounded()
                layers[index].textSpec?.inkBoxX =
                    (layers[index].textSpec!.inkBoxX + layer.offset.width).rounded()
                layers[index].textSpec?.inkBoxY =
                    (layers[index].textSpec!.inkBoxY + layer.offset.height).rounded()
            } else {
                layers[index].textSpec = nil
            }
        }
        // 形状层烘焙（v0.8.85 批 2）：纯平移折进几何（仍可再编辑）；
        // 带缩放/旋转的烘焙无法用规格复现 → 降级为像素层。
        if layers[index].shapeSpec != nil {
            if layer.rotation == 0 && layer.scale == 1 {
                layers[index].shapeSpec?.fromX += layer.offset.width
                layers[index].shapeSpec?.fromY += layer.offset.height
                layers[index].shapeSpec?.toX += layer.offset.width
                layers[index].shapeSpec?.toY += layer.offset.height
            } else {
                layers[index].shapeSpec = nil
            }
        }
        layers[index].offset = .zero
        layers[index].scale = 1
        layers[index].rotation = 0
    }

    /// 编辑（画笔/文字/形状）前把当前图层的几何烘平，避免坐标二次变换。
    func bakeActiveLayerGeometry() {
        guard let index = layers.firstIndex(where: { $0.id == activeLayerID }),
              let bitmap = bitmaps[activeLayerID] else { return }
        let layer = layers[index]
        guard layer.offset != .zero || layer.scale != 1 || layer.rotation != 0 else { return }
        bakeLayerGeometry(at: index, bitmap: bitmap)
        compositeCache = nil
        revision += 1
    }

    // MARK: - 图层变换（非破坏）

    func setLayerScale(_ id: UUID, _ scale: Double) {
        guard let index = layers.firstIndex(where: { $0.id == id }) else { return }
        layers[index].scale = min(8, max(0.05, scale))
        compositeCache = nil
        revision += 1
        isDirty = true
    }

    func setLayerRotation(_ id: UUID, _ degrees: Double) {
        guard let index = layers.firstIndex(where: { $0.id == id }) else { return }
        var value = degrees.truncatingRemainder(dividingBy: 360)
        if value > 180 { value -= 360 }
        if value < -180 { value += 360 }
        layers[index].rotation = value
        compositeCache = nil
        revision += 1
        isDirty = true
    }

    func resetLayerTransform(_ id: UUID) {
        guard let index = layers.firstIndex(where: { $0.id == id }) else { return }
        layers[index].scale = 1
        layers[index].rotation = 0
        compositeCache = nil
        revision += 1
        isDirty = true
    }

    /// 置入图片为图层（超画布自动等比缩放到适合，居中）。
    @discardableResult
    func placeImage(_ image: CGImage, name: String,
                    historyTitle: String = "Place Image") -> UUID? {
        pushHistory(historyTitle)
        var source = image
        let cw = canvasSize.width, ch = canvasSize.height
        let iw = CGFloat(image.width), ih = CGFloat(image.height)
        if iw > cw || ih > ch, let fitted = ImageTransforms.resized(
            image,
            width: max(1, Int((iw * min(cw / iw, ch / ih)).rounded())),
            height: max(1, Int((ih * min(cw / iw, ch / ih)).rounded()))) {
            source = fitted
        }
        let layer = ImageEditorLayer(id: UUID(), name: name,
                                     offset: CGSize(width: ((cw - CGFloat(source.width)) / 2).rounded(),
                                                    height: ((ch - CGFloat(source.height)) / 2).rounded()))
        let index = layers.firstIndex { $0.id == activeLayerID }.map { $0 + 1 } ?? layers.count
        layers.insert(layer, at: index)
        bitmaps[layer.id] = source
        activeLayerID = layer.id
        compositeCache = nil
        commit()
        return layer.id
    }

    /// 给图层挂/换智能对象来源（v0.9.13 ⑥-2）；不改像素，只换来源元数据。
    func setLayerSource(_ id: UUID, source: LayerSource?) {
        guard let index = layers.firstIndex(where: { $0.id == id }) else { return }
        layers[index].source = source
        commit()
    }

    /// 项目级批量重链（v0.9.41 I-12）：全量校验后一次历史快照，保留图层变换/效果/蒙版。
    @discardableResult
    func applySourceRelinkBatch(_ updates: [(layerID: UUID, image: CGImage, source: LayerSource)],
                                title: String) -> Bool {
        guard !updates.isEmpty else { return false }
        var seen = Set<UUID>()
        for update in updates {
            guard seen.insert(update.layerID).inserted,
                  let index = layers.firstIndex(where: { $0.id == update.layerID }),
                  bitmaps[update.layerID] != nil,
                  layers[index].textSpec == nil, layers[index].shapeSpec == nil,
                  let current = layers[index].source, current.kind != .embedded else {
                return false
            }
        }
        pushHistory(title)
        for update in updates {
            guard let index = layers.firstIndex(where: { $0.id == update.layerID }) else { continue }
            bitmaps[update.layerID] = update.image
            if let existing = layers[index].source {
                layers[index].source = LayerSourceCore.replacing(existing, with: update.source)
            } else {
                layers[index].source = update.source
            }
        }
        compositeCache = nil
        commit()
        return true
    }

    /// 拖动中的平移（不进历史；起始处 beginContinuousEdit 一次）。
    func translateActiveLayerLive(dx: CGFloat, dy: CGFloat) {
        guard let bitmap = bitmaps[activeLayerID],
              let ctx = ImagePixelFormat.of(bitmap).makeContext(width: bitmap.width,
                                                                height: bitmap.height)
        else { return }
        ctx.draw(bitmap, in: CGRect(x: dx, y: -dy, width: CGFloat(bitmap.width), height: CGFloat(bitmap.height)))
        guard let out = ctx.makeImage() else { return }
        setBitmapLive(activeLayerID, out)
    }

    func translateActiveLayer(dx: CGFloat, dy: CGFloat, title: String = "Move") {
        guard let bitmap = bitmaps[activeLayerID],
              let ctx = ImagePixelFormat.of(bitmap).makeContext(width: bitmap.width,
                                                                height: bitmap.height)
        else { return }
        ctx.draw(bitmap, in: CGRect(x: dx, y: -dy, width: CGFloat(bitmap.width), height: CGFloat(bitmap.height)))
        guard let out = ctx.makeImage() else { return }
        replaceActiveBitmap(out, title: title)
    }

    // MARK: - 选区

    func setSelectionRect(_ rect: CGRect, ellipse: Bool, feather: Double,
                          combine: ImageEditorRaster.SelectionCombine = .replace) {
        let clamped = rect.intersection(CGRect(origin: .zero, size: canvasSize))
        guard clamped.width >= 1, clamped.height >= 1 else {
            if combine == .replace { selection = ImageEditorSelection() }
            return
        }
        var shape = ImageEditorSelection()
        shape.rect = clamped
        shape.isEllipse = ellipse
        shape.feather = feather
        if combine == .replace {
            selection = shape
            return
        }
        let existing = selection.maskImage(canvasSize: canvasSize)
        guard let shapeMask = shape.maskImage(canvasSize: canvasSize),
              let merged = ImageEditorRaster.combineMasks(existing, shapeMask,
                                                          mode: combine) else {
            if combine == .add, let shapeMask = shape.maskImage(canvasSize: canvasSize) {
                selection = ImageEditorSelection(mask: shapeMask, feather: 0)
            }
            return
        }
        selection = ImageEditorSelection(mask: merged, feather: 0)
    }

    func setSelectionMask(_ mask: CGImage?, feather: Double,
                          combine: ImageEditorRaster.SelectionCombine = .replace) {
        guard let mask else {
            if combine == .replace { selection = ImageEditorSelection() }
            return
        }
        if combine == .replace {
            var sel = ImageEditorSelection()
            sel.mask = mask
            sel.feather = feather
            selection = sel
            return
        }
        let existing = selection.maskImage(canvasSize: canvasSize)
        guard let merged = ImageEditorRaster.combineMasks(existing, mask, mode: combine) else {
            return
        }
        selection = ImageEditorSelection(mask: merged, feather: 0)
    }

    func selectAll() {
        var sel = ImageEditorSelection()
        sel.selectAll = true
        selection = sel
    }

    func clearSelection() {
        selection = ImageEditorSelection()
    }

    func invertSelection() {
        var sel = selection
        if sel.isEmpty {
            // 无选区反选 = 全选
            selectAll()
            return
        }
        sel.inverted.toggle()
        selection = sel
    }

    // MARK: - 效果

    /// 位图空间的选区蒙版（图层有偏移时平移）。
    private func bitmapMask() -> CGImage? {
        guard let mask = selection.maskImage(canvasSize: canvasSize) else { return nil }
        let offset = activeLayerOffset
        guard offset != .zero else { return mask }
        return ImageEditorRaster.shiftedMask(mask, dx: -offset.width, dy: -offset.height) ?? mask
    }

    // MARK: - 非破坏调整/滤镜（图层级参数）

    /// 设图层调整参数（nil/neutral = 清除）。无选区时**不落像素**——参数挂
    /// 图层上合成时现算，可反复调；落像素工具/导出前烘焙。有选区时参数无法
    /// 表达"只作用选区"，保持烙像素（applyEffect with mask）。
    func setLayerAdjust(_ id: UUID, params: ImageAdjustParams?, record: Bool = true) {
        guard let index = layers.firstIndex(where: { $0.id == id }) else { return }
        let neutral = params == nil || params!.isNeutral
        if neutral {
            guard layers[index].adjust != nil else { return }
            if record { pushHistory("Clear Adjust") }
            layers[index].adjust = nil
        } else {
            if record { pushHistory("Adjust") }
            layers[index].adjust = params
        }
        compositeCache = nil
        commit()
    }

    func setLayerFilter(_ id: UUID, preset: ImageFilterPreset?, record: Bool = true) {
        guard let index = layers.firstIndex(where: { $0.id == id }) else { return }
        let none = preset == nil || preset == ImageFilterPreset.none
        if none {
            guard layers[index].filter != nil else { return }
            if record { pushHistory("Clear Filter") }
            layers[index].filter = nil
        } else {
            if record { pushHistory("Filter") }
            layers[index].filter = preset
        }
        compositeCache = nil
        commit()
    }

    /// 落像素工具前把活动层的参数烘进位图（烘焙后的渲染复用 Raster 的
    /// 效果缓存），参数清空——像素从此就是"底稿"。
    func bakeActiveLayerEffects() {
        bakeLayerEffects(at: layers.firstIndex(where: { $0.id == activeLayerID }) ?? -1)
    }

    /// 按索引烘焙层参数（mergeDown 等结构操作前用）。
    private func bakeLayerEffects(at index: Int) {
        guard index >= 0, index < layers.count,
              let bitmap = bitmaps[layers[index].id],
              layers[index].adjust != nil || layers[index].filter != nil else { return }
        let id = layers[index].id
        let rendered = ImageEditorRaster.effectApplied(
            bitmap, id: id,
            adjust: layers[index].adjust, filter: layers[index].filter)
        bitmaps[id] = rendered
        layers[index].adjust = nil
        layers[index].filter = nil
        compositeCache = nil
        revision += 1
    }

    /// 合并前把样式/蒙版也烘进像素（只用于结构操作，不影响普通像素编辑）。
    private func bakeForMerge(at index: Int) {
        guard index >= 0, index < layers.count,
              let bitmap = bitmaps[layers[index].id] else { return }
        let layer = layers[index]
        let id = layer.id
        var rendered = bitmap
        if layer.adjust != nil || layer.filter != nil {
            rendered = ImageEditorRaster.effectApplied(
                bitmap, id: id, adjust: layer.adjust, filter: layer.filter)
        }
        // 矢量路径蒙版先于栅格蒙版/样式（与 preparedBitmap 同序）。
        if let vector = layer.vectorMask,
           let vectorMask = VectorMaskCore.rasterize(
               vector, width: rendered.width, height: rendered.height) {
            rendered = ImageEditorRaster.maskApplied(
                rendered, mask: vectorMask, inverted: false) ?? rendered
        }
        // 蒙版先于样式（与 ImageEditorRaster.preparedBitmap 同序），否则合并后
        // 外阴影/发光会被蒙版边缘切掉。
        if layer.hasMask, let mask = masks[id] {
            rendered = ImageEditorRaster.maskApplied(
                rendered, mask: mask, inverted: layer.maskInverted) ?? rendered
        }
        if let style = layer.style, style.isActive {
            let styled = ImageEditorRaster.styled(rendered, style: style) ?? rendered
            // v0.9.15 ⑥-1：合并保留扩边（不再裁掉外阴影/发光）。位图变大后
            // 把 offset 左移/上移 pad，内容与效果在画布上的位置不变；
            // 图层尺寸随之变大，这是保留外效果的代价。
            let pad = Int(LayerEffectCore.padding(style).rounded(.up))
            if pad > 0, styled.width == rendered.width + pad * 2,
               styled.height == rendered.height + pad * 2 {
                layers[index].offset.width -= CGFloat(pad)
                layers[index].offset.height -= CGFloat(pad)
            }
            rendered = styled
        }
        bitmaps[id] = rendered
        layers[index].adjust = nil
        layers[index].filter = nil
        layers[index].style = nil
        layers[index].hasMask = false
        layers[index].maskInverted = false
        layers[index].vectorMask = nil
        masks[id] = nil
        compositeCache = nil
        revision += 1
    }

    func applyAdjust(_ params: ImageAdjustParams, title: String = "Adjust") {
        // 无选区：设当前层参数（非破坏）；有选区（v0.8.85 批 2）：新建
        // **调整图层**并把选区转成其蒙版——不再烙像素，参数可反悔。
        if bitmapMask() == nil {
            setLayerAdjust(activeLayerID, params: params)
            return
        }
        _ = addAdjustmentLayer(adjust: params, filter: nil,
                               mask: bitmapMask(), name: title)
    }

    func applyFilter(_ preset: ImageFilterPreset, title: String = "Filter") {
        if bitmapMask() == nil {
            setLayerFilter(activeLayerID, preset: preset)
            return
        }
        _ = addAdjustmentLayer(adjust: nil, filter: preset,
                               mask: bitmapMask(), name: title)
    }

    // MARK: - 几何

    /// 非破坏裁剪（v0.9.22 ⑥-1）：只改文档级 cropRect，位图与 canvasSize 不动；
    /// 传 nil = 还原全图。导出与批处理按它裁。
    func setCrop(_ rect: CGRect?) {
        var next: CGRect?
        if let rect {
            let clamped = rect.intersection(CGRect(origin: .zero, size: canvasSize)).integral
            if clamped.width >= 1, clamped.height >= 1, clamped.size != canvasSize {
                next = clamped
            }
        }
        guard next != cropRect else { return }
        pushHistory("Crop")
        cropRect = next
        compositeCache = nil
        commit()
    }

    /// 把当前 cropRect 真正烙进位图（旧行为；裁完 cropRect 清空）。
    @discardableResult
    func flattenCrop() -> Bool {
        guard let rect = cropRect else { return false }
        cropRect = nil
        crop(to: rect)
        return true
    }

    /// 导出用：按 cropRect 裁合成图（无损；不改变文档）。
    func croppedForExport(_ image: CGImage) -> CGImage {
        guard let rect = cropRect else { return image }
        return ImageTransforms.cropped(image, rect: rect) ?? image
    }

    func crop(to rect: CGRect) {
        let clamped = rect.intersection(CGRect(origin: .zero, size: canvasSize)).integral
        guard clamped.width >= 1, clamped.height >= 1,
              clamped.size != canvasSize else { return }
        pushHistory("Crop")
        bakeOffsets()
        let oldCanvas = canvasSize
        let newCanvas = clamped.size
        transformObjectSpecs(forCrop: clamped, oldCanvas: oldCanvas, newCanvas: newCanvas)
        for (id, bitmap) in bitmaps {
            bitmaps[id] = ImageTransforms.cropped(bitmap, rect: clamped) ?? bitmap
        }
        // v0.9.34 I-03：栅格蒙版必须与位图一起裁，否则裁切后错位。
        for (id, mask) in masks {
            masks[id] = ImageTransforms.cropped(mask, rect: clamped) ?? mask
        }
        canvasSize = newCanvas
        cropRect = nil
        selection = ImageEditorSelection()
        compositeCache = nil
        commit()
    }

    /// 破坏式裁切后把对象规格/矢量蒙版重映射到新画布坐标系（I-03）。
    private func transformObjectSpecs(forCrop crop: CGRect, oldCanvas: CGSize,
                                      newCanvas: CGSize) {
        for index in layers.indices {
            let id = layers[index].id
            let oldBitmap: CGSize
            if let bitmap = bitmaps[id] {
                oldBitmap = CGSize(width: bitmap.width, height: bitmap.height)
            } else {
                oldBitmap = oldCanvas
            }
            if var spec = layers[index].textSpec {
                ImageGeometryTransformCore.remapTextSpec(
                    &spec, crop: crop, oldCanvas: oldCanvas,
                    newSize: newCanvas, oldBitmap: oldBitmap)
                layers[index].textSpec = spec
            }
            if var spec = layers[index].shapeSpec {
                ImageGeometryTransformCore.remapShapeSpec(
                    &spec, crop: crop, oldCanvas: oldCanvas, newSize: newCanvas)
                layers[index].shapeSpec = spec
            }
            if var mask = layers[index].vectorMask {
                ImageGeometryTransformCore.remapVectorMask(
                    &mask, crop: crop, oldBitmap: oldBitmap, newBitmap: newCanvas)
                layers[index].vectorMask = mask
            }
        }
    }

    /// 拉直 + 裁剪（v0.9.4 件 6-1）：先把每层位图/蒙版按角度拉直（覆盖原框、
    /// 无透明角），再按用户选定的矩形裁切；整次一个 undo 步。
    @discardableResult
    func straightenAndCrop(degrees: Double, to rect: CGRect) -> Bool {
        let clamped = rect.intersection(CGRect(origin: .zero, size: canvasSize)).integral
        guard clamped.width >= 1, clamped.height >= 1,
              clamped.size != canvasSize else { return false }
        guard abs(degrees) > 0.01 else {
            crop(to: clamped)
            return true
        }
        pushHistory("Straighten & Crop")
        bakeOffsets()
        let oldCanvas = canvasSize
        for (id, bitmap) in bitmaps {
            let straightened = ImageTransforms.straightened(bitmap, degrees: degrees) ?? bitmap
            bitmaps[id] = ImageTransforms.cropped(straightened, rect: clamped) ?? straightened
        }
        for (id, mask) in masks {
            let straightened = ImageTransforms.straightened(mask, degrees: degrees) ?? mask
            masks[id] = ImageTransforms.cropped(straightened, rect: clamped) ?? straightened
        }
        transformObjectSpecs(forCrop: clamped, oldCanvas: oldCanvas, newCanvas: clamped.size)
        canvasSize = clamped.size
        cropRect = nil
        selection = ImageEditorSelection()
        compositeCache = nil
        commit()
        return true
    }

    /// 改画布尺寸（不缩放内容，内容按中心平移；负空间透明）。
    func resizeCanvas(to size: CGSize) {
        let w = max(1, size.width.rounded())
        let h = max(1, size.height.rounded())
        guard w != canvasSize.width || h != canvasSize.height else { return }
        pushHistory("Canvas Size")
        let dx = (w - canvasSize.width) / 2
        let dy = (h - canvasSize.height) / 2
        for index in layers.indices {
            layers[index].offset = CGSize(width: layers[index].offset.width + dx,
                                          height: layers[index].offset.height + dy)
        }
        canvasSize = CGSize(width: w, height: h)
        selection = ImageEditorSelection()
        compositeCache = nil
        commit()
    }

    /// 用空白画布重置（新建文档）。
    func reset(image: CGImage, name: String) {
        canvasSize = CGSize(width: image.width, height: image.height)
        pixelFormat = ImagePixelFormat.inferred(from: image)
        let base = ImageEditorLayer(id: UUID(), name: name)
        layers = [base]
        bitmaps = [base.id: image]
        masks = [:]
        groups = [:]
        activeLayerID = base.id
        selectedLayerIDs = [base.id]
        selection = ImageEditorSelection()
        cropRect = nil
        frameSequence = nil
        frameDelays = nil
        suggestedFrameAnimationDuration = nil
        frameLoadWarning = nil
        undoStack.removeAll()
        redoStack.removeAll()
        historyTitles = []
        redoCount = 0
        previewAdjust = nil
        previewFilter = nil
        compositeCache = nil
        displayCache = nil
        isDirty = false
        originalImage = image
        originalName = name
        revision += 1
    }

    /// 是否偏离打开/重置时的状态（restoreall / UI 还原按钮的可用判据）。
    /// 不用 isDirty：undo/restoreall 也标脏（历史语义），但"当前内容 === 原图
    /// 且单层同画布"时还原无事可做。
    var hasEdits: Bool {
        guard let original = originalImage else { return false }
        if layers.count != 1 { return true }
        if canvasSize != CGSize(width: original.width, height: original.height) { return true }
        return bitmaps[activeLayerID] !== original
    }

    /// 一键还原全部：恢复打开时的原图（单层、清选区/预览/裁剪后的画布），
    /// 记一步历史（可撤销这个"还原"本身）。画布尺寸跟着原图走。
    @discardableResult
    func restoreOriginal() -> Bool {
        guard let original = originalImage else { return false }
        if hasEdits == false { return false }
        pushHistory("Revert All")
        canvasSize = CGSize(width: original.width, height: original.height)
        let base = ImageEditorLayer(id: UUID(), name: originalName)
        layers = [base]
        bitmaps = [base.id: original]
        activeLayerID = base.id
        selection = ImageEditorSelection()
        previewAdjust = nil
        previewFilter = nil
        compositeCache = nil
        displayCache = nil
        commit()
        return true
    }

    func resize(to size: CGSize) {
        let w = max(1, Int(size.width.rounded()))
        let h = max(1, Int(size.height.rounded()))
        guard w != Int(canvasSize.width) || h != Int(canvasSize.height) else { return }
        pushHistory("Resize")
        bakeOffsets()
        for (id, bitmap) in bitmaps {
            bitmaps[id] = ImageTransforms.resized(bitmap, width: w, height: h) ?? bitmap
        }
        canvasSize = CGSize(width: w, height: h)
        selection = ImageEditorSelection()
        compositeCache = nil
        commit()
    }

    func rotate(clockwise: Bool) {
        pushHistory(clockwise ? "Rotate Right" : "Rotate Left")
        bakeOffsets()
        for (id, bitmap) in bitmaps {
            bitmaps[id] = ImageTransforms.rotated(bitmap, clockwise: clockwise) ?? bitmap
        }
        canvasSize = CGSize(width: canvasSize.height, height: canvasSize.width)
        selection = ImageEditorSelection()
        compositeCache = nil
        commit()
    }

    func flip(horizontal: Bool) {
        pushHistory(horizontal ? "Flip Horizontal" : "Flip Vertical")
        bakeOffsets()
        for (id, bitmap) in bitmaps {
            bitmaps[id] = ImageTransforms.flipped(bitmap, horizontal: horizontal) ?? bitmap
        }
        selection = ImageEditorSelection()
        compositeCache = nil
        commit()
    }

    /// 逐层翻转（v0.8.54 批 3）：只翻转活动层（canvas flip 翻全部）。
    func flipActiveLayer(horizontal: Bool) {
        guard let bitmap = bitmaps[activeLayerID],
              let flipped = ImageTransforms.flipped(bitmap, horizontal: horizontal) else { return }
        pushHistory(horizontal ? "Flip Layer Horizontal" : "Flip Layer Vertical")
        bitmaps[activeLayerID] = flipped
        if let idx = layers.firstIndex(where: { $0.id == activeLayerID }) {
            if horizontal {
                layers[idx].offset.width = -layers[idx].offset.width
            } else {
                layers[idx].offset.height = -layers[idx].offset.height
            }
        }
        compositeCache = nil
        commit()
    }

    // MARK: - 图层组（v0.8.54 批 3）

    struct LayerGroup: Codable, Equatable, Identifiable {
        var id: UUID
        var name: String
        var isCollapsed: Bool = false
        var isVisible: Bool = true
    }

    /// 组元数据（key = group.id）；组的成员 = `layers` 里 groupID 相同的层。
    @Published private(set) var groups: [UUID: LayerGroup] = [:]

    /// 从活动层创建组（活动层加入该组；可继续把其它层加进来）。
    func createGroup(name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let group = LayerGroup(id: UUID(),
                               name: trimmed.isEmpty ? "Group" : trimmed)
        groups[group.id] = group
        if let idx = layers.firstIndex(where: { $0.id == activeLayerID }) {
            layers[idx].groupID = group.id
        }
        pushHistory("Group: \(group.name)")
        commit()
    }

    /// 把活动层加入指定组（跨组移动）。
    func addToGroup(_ layerID: UUID, groupID: UUID) {
        guard groups[groupID] != nil,
              let idx = layers.firstIndex(where: { $0.id == layerID }) else { return }
        pushHistory("Add to Group")
        layers[idx].groupID = groupID
        releaseOrphanedClipping()
        commit()
    }

    /// 把层从所在组移出（保留层本体）。
    func removeFromGroup(_ layerID: UUID) {
        guard let idx = layers.firstIndex(where: { $0.id == layerID }),
              layers[idx].groupID != nil else { return }
        pushHistory("Remove from Group")
        layers[idx].groupID = nil
        releaseOrphanedClipping()
        commit()
    }

    /// 折叠/展开组（UI 状态，不进历史）。
    func toggleGroupCollapsed(_ groupID: UUID) {
        guard var group = groups[groupID] else { return }
        group.isCollapsed.toggle()
        groups[groupID] = group
    }

    /// 组级显示/隐藏（成员层的 isVisible 不动——组标志独立于单层开关）。
    func setGroupVisible(_ groupID: UUID, visible: Bool) {
        guard var group = groups[groupID] else { return }
        group.isVisible = visible
        groups[groupID] = group
        compositeCache = nil
    }

    func renameGroup(_ groupID: UUID, name: String) {
        guard var group = groups[groupID] else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        group.name = trimmed.isEmpty ? group.name : trimmed
        groups[groupID] = group
    }

    /// 解散组（保留层，组内层的 groupID 清空）。
    func dissolveGroup(_ groupID: UUID) {
        guard groups[groupID] != nil else { return }
        pushHistory("Ungroup")
        for idx in layers.indices where layers[idx].groupID == groupID {
            layers[idx].groupID = nil
        }
        groups[groupID] = nil
        commit()
    }

    /// 组是否应渲染（组可见 && 至少一个成员可见）。
    func groupEffectiveVisible(_ groupID: UUID) -> Bool {
        groups[groupID]?.isVisible ?? true
    }

    func groupCollapsed(_ groupID: UUID) -> Bool {
        groups[groupID]?.isCollapsed ?? false
    }

    // MARK: - 采样

    func sampleColor(at point: CGPoint) -> CGColor? {
        guard let composite = composite() else { return nil }
        return ImageEditorRaster.sampleColor(composite, at: point)
    }

    // MARK: - 选区精修（v0.8.54 批 2）

    /// 选区扩张（像素）。
    func expandSelection(_ amount: CGFloat) {
        guard let rect = selection.rect else { return }
        let inflated = rect.insetBy(dx: -amount, dy: -amount)
        selection.rect = inflated.intersection(CGRect(origin: .zero, size: canvasSize))
        compositeCache = nil
        commit()
    }

    /// 选区收缩（像素）。
    func contractSelection(_ amount: CGFloat) {
        guard let rect = selection.rect else { return }
        let deflated = rect.insetBy(dx: amount, dy: amount)
        guard deflated.width > 10, deflated.height > 10 else { return }
        selection.rect = deflated
        compositeCache = nil
        commit()
    }

    /// 活动层斜切（度；X 水平倾斜，Y 垂直倾斜）。非破坏。
    func setLayerSkew(x: Double? = nil, y: Double? = nil) {
        setLayerSkew(activeLayerID, x: x, y: y)
    }

    /// 指定层斜切（v0.8.85 批 3：transform 命令一次历史，record=false）。
    func setLayerSkew(_ id: UUID, x: Double? = nil, y: Double? = nil,
                      record: Bool = true) {
        guard let idx = layers.firstIndex(where: { $0.id == id }) else { return }
        if record { pushHistory("Skew Layer") }
        if let x { layers[idx].skewX = x }
        if let y { layers[idx].skewY = y }
        compositeCache = nil
        commit()
    }
}
