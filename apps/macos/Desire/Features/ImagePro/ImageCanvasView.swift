import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// 画布（v0.8.46 重写）：单一坐标变换 `ImageCanvasTransform`。
/// 事件 → base 像素（工具数据一律存 base）；覆盖层 base → 画布坐标。
/// 组件职责：只做"手势 → 文档操作"和覆盖层绘制，不碰像素算法。
struct ImageCanvasView: View {
    @ObservedObject private var session: ImageEditorSession
    @ObservedObject private var canvas: ImageCanvasModel
    @ObservedObject private var document: ImageEditorDocument

    // 交互中的临时几何（一律 base 像素）
    @State private var strokePoints: [CGPoint] = []
    /// 本次笔画的逐点压力（v0.8.85 批 3；鼠标恒 1）。
    @State private var strokePressures: [CGFloat] = []
    /// 变换拖拽的起始（base）。
    @State private var transformDrag: (start: CGPoint, initialScale: Double,
                                       center: CGPoint, baseDistance: CGFloat,
                                       initialOffset: CGSize)?
    @State private var dragStart: CGPoint?
    @State private var dragCurrent: CGPoint?
    @State private var lassoPoints: [CGPoint] = []
    /// 多边形套索（顶点链）：单击进入、点击加点、双击/⏎/近起点闭合、Esc 取消。
    /// 与徒手模式（拖拽）共存于同一工具。
    @State private var lassoVertexMode = false
    @State private var cropRect: CGRect?
    /// 四角透视（v0.9.5 件 6-1）：base 像素坐标 TL/TR/BL/BR。
    @State private var perspectiveCorners: [CGPoint]?
    @State private var perspectiveDragIndex: Int?
    /// 裁剪拉直角度（v0.9.4 件 6-1，±45°）。
    @State private var cropAngle: Double = 0
    @State private var cropDrag: CropDrag?
    @State private var lastCropClick = Date.distantPast
    @State private var combineMode: ImageEditorRaster.SelectionCombine = .replace
    @State private var selectionPulseAt: Date?
    @State private var retouchStart: CGPoint?
    @State private var retouchLast: CGPoint?
    @State private var hoverCanvas: CGPoint?
    @State private var textAnchor: CGPoint?
    @State private var textEntry = ""
    @State private var showTextEntry = false
    /// 非空 = 正在重编辑该文字层（点回文字打开）。
    @State private var editingTextID: UUID?
    @FocusState private var textFocused: Bool
    @State private var panLast: CGPoint?
    @State private var moveStart: CGPoint?
    @State private var moveStartOffset: CGSize = .zero

    private enum CropHandle {
        case topLeft, topRight, bottomLeft, bottomRight
        case top, bottom, left, right
        case inside
    }

    private struct CropDrag {
        var handle: CropHandle
        var startPoint: CGPoint   // canvas
        var startRect: CGRect     // base
        var createdNew: Bool
    }

    init(session: ImageEditorSession) {
        _session = ObservedObject(wrappedValue: session)
        _canvas = ObservedObject(wrappedValue: session.canvas)
        _document = ObservedObject(wrappedValue: session.document)
    }

    private var transform: ImageCanvasTransform {
        ImageCanvasTransform(containerSize: canvas.containerSize,
                             displaySize: document.canvasSize,
                             baseSize: document.canvasSize,
                             geometryOps: [],
                             zoom: canvas.zoom,
                             pan: canvas.pan)
    }

    var body: some View {
        GeometryReader { geo in
            let t = transform
            ZStack(alignment: .topLeading) {
                Color(nsColor: .underPageBackgroundColor)
                imageLayer(t)
                overlays(t)
                    .allowsHitTesting(false)
                if session.isTransformMode {
                    transformOverlay(t)
                        .allowsHitTesting(false)
                }
                ImageEventCatcher(
                    onPoint: { kind, point, flags, pressure in
                        handlePoint(kind, point, flags, pressure)
                    },
                    onMagnify: { delta, anchor in
                        canvas.zoom(by: 1 + delta, anchor: anchor)
                    },
                    onScroll: { dx, dy, anchor, command in
                        if command {
                            canvas.zoom(by: dy < 0 ? 1.1 : 1 / 1.1, anchor: anchor)
                        } else {
                            canvas.pan = CGSize(width: canvas.pan.width - dx,
                                                height: canvas.pan.height - dy)
                        }
                    },
                    onDoubleClick: { anchor in
                        // 多边形套索：双击闭合（最后一击的重复点在提交前去重）。
                        if session.tool == .lasso, lassoVertexMode, lassoPoints.count >= 3 {
                            commitLassoChain()
                            return
                        }
                        guard session.tool == .hand || session.tool == .zoom else { return }
                        if abs(canvas.zoom - canvas.fitZoom) < 0.01 {
                            canvas.zoom(to: 1, anchor: anchor)
                        } else {
                            canvas.fit()
                        }
                    },
                    onSizeChange: { size in
                        syncContainer(size)
                    },
                    onKey: { key in handleCanvasKey(key) }
                )
                if showTextEntry, let anchor = textAnchor {
                    textCard(anchor: t.canvasPoint(fromBasePixel: anchor))
                }
                if let rect = cropRect {
                    cropBar(rect: rect)
                }
                if session.tool == .perspective, perspectiveCorners != nil {
                    perspectiveBar
                }
            }
            .clipped()
            .onDrop(of: [.fileURL], isTargeted: nil) { providers in
                for provider in providers {
                    _ = provider.loadObject(ofClass: URL.self) { url, _ in
                        guard let url else { return }
                        Task { @MainActor in
                            // 大图先问（v0.8.91 件 14）：与"打开"同一道关。
                            guard await LargeImageGuard.place(from: url, into: session.document) != nil else { return }
                            session.flash(String(localized: "Image placed"))
                        }
                    }
                }
                return true
            }
            .onAppear { syncContainer(geo.size) }
            .onChange(of: geo.size) { _, size in syncContainer(size) }
            .onChange(of: document.canvasSize) { _, _ in syncContainer(geo.size) }
            .onChange(of: document.revision) { _, _ in
                syncProbe()
            }
            .onChange(of: session.selectionPulse) { _, _ in
                selectionPulseAt = Date()
            }
            .onChange(of: canvas.zoom) { _, _ in syncProbe() }
            .onChange(of: canvas.pan) { _, _ in syncProbe() }
            .onChange(of: canvas.containerSize) { _, _ in syncProbe() }
            .onChange(of: document.cropRect) { _, rect in
                // 非破坏裁剪（v0.9.23 ⑧-1 目检补）：切到裁剪工具或桥/撤销改动
                // cropRect 时，把文档级裁剪同步进本地覆盖层；拖拽中不打断。
                guard cropDrag == nil, session.tool == .crop else { return }
                cropRect = rect
            }
            .onChange(of: session.tool) { _, _ in
                if session.tool != .crop {
                    cropRect = nil
                    cropAngle = 0
                } else if cropRect == nil, let existing = document.cropRect {
                    // 重新进入裁剪工具时恢复已有裁剪框（此前要等一次点击才出现）。
                    cropRect = existing
                }
                if session.tool == .perspective {
                    if perspectiveCorners == nil { resetPerspectiveCorners() }
                } else {
                    perspectiveCorners = nil
                    perspectiveDragIndex = nil
                }
                if session.tool != .lasso {
                    lassoPoints = []
                    lassoVertexMode = false
                }
                syncProbe()
            }
        }
    }

    // MARK: - 同步

    private func syncContainer(_ size: CGSize) {
        canvas.containerSize = size
        canvas.updateContent(display: document.canvasSize,
                             base: document.canvasSize,
                             ops: [])
        canvas.recomputeFit()
        syncProbe()
    }

    private func probeSelectionBounds() -> CGRect? {
        document.selectionBounds
    }

    private func syncProbe() {
        #if DEBUG
        let t = transform
        ImageEditorDebug.latest = [
            "zoom": Double(canvas.zoom),
            "fitZoom": Double(canvas.fitZoom),
            "isFitMode": canvas.isFitMode,
            "panW": Double(canvas.pan.width), "panH": Double(canvas.pan.height),
            "containerW": Double(canvas.containerSize.width),
            "containerH": Double(canvas.containerSize.height),
            "originX": Double(t.origin.x), "originY": Double(t.origin.y),
            "dispW": Double(t.contentSize.width), "dispH": Double(t.contentSize.height),
            "baseW": document.canvasSize.width, "baseH": document.canvasSize.height,
            "displayScale": Double(t.basePerCanvasPoint),
            "tool": session.tool.rawValue,
            "cropMode": session.tool == .crop,
            "cropRectW": cropRect?.width ?? 0, "cropRectH": cropRect?.height ?? 0,
            "selectionEmpty": document.selection.isEmpty,
            "selectionDesc": document.selection.describe,
            "selectionBounds": probeSelectionBounds().map {
                [Double($0.minX), Double($0.minY), Double($0.width), Double($0.height)]
            } ?? [],
            "brushPoints": strokePoints.count,
            "historyCount": document.historyTitles.count,
            "redoCount": document.redoCount,
            "layers": document.layers.count,
            "activeLayer": document.activeLayer?.name ?? "",
            "textCard": showTextEntry,
            "editingText": editingTextID?.uuidString ?? "",
            "textHit": document.textLayerID(at: session.cursorBase ?? .zero)?.uuidString ?? "",
            "cursorX": session.cursorBase.map { Double($0.x) } ?? -1,
            "cursorY": session.cursorBase.map { Double($0.y) } ?? -1,
            "textEntry": textEntry,
            "textFocused": textFocused,
        ]
        #endif
    }

    // MARK: - 图像层

    @ViewBuilder
    private func imageLayer(_ t: ImageCanvasTransform) -> some View {
        if let cg = session.canvasImage() {
            // 用 CGImage 直出（scale = 1：1 像素 = 1 点），像素级缩放由
            // interpolation 决定：>=100% 用 nearest（像素清晰不糊），
            // <100% 用 high（高质量缩小）。NSImage 包装在 Retina 上会被
            // AppKit 再插值一次，画面发虚（用户实测"画布很模糊"）。
            Image(decorative: cg, scale: 1, orientation: .up)
                .resizable()
                .interpolation(canvas.zoom >= 1 ? .none : .high)
                .frame(width: t.contentSize.width, height: t.contentSize.height)
                .position(x: t.origin.x + t.contentSize.width / 2,
                          y: t.origin.y + t.contentSize.height / 2)
                .shadow(radius: 3)
        }
    }

    // MARK: - 覆盖层

    @ViewBuilder
    private func overlays(_ t: ImageCanvasTransform) -> some View {
        ZStack(alignment: .topLeading) {
            selectionOverlay(t)
            lassoPreview(t)
            shapePreview(t)
            gradientPreview(t)
            strokeLive(t)
            strokePreview(t)
            guideOverlay(t)
            cropOverlay(t)
            perspectiveOverlay(t)
            cloneSampleMarker(t)
            brushCursor(t)
        }
    }

    @ViewBuilder
    private func selectionOverlay(_ t: ImageCanvasTransform) -> some View {
        if session.isRefineActive {
            // 精修预览（v0.8.88）：合成预览盖住画布；否则红色蒙版叠加。
            if let composite = session.refinePreviewComposite {
                Image(decorative: composite, scale: 1)
                    .resizable()
                    .frame(width: t.contentSize.width, height: t.contentSize.height)
                    .position(x: t.origin.x + t.contentSize.width / 2,
                              y: t.origin.y + t.contentSize.height / 2)
                    .allowsHitTesting(false)
            } else if let mask = session.refinePreviewMask {
                Image(decorative: mask, scale: 1)
                    .resizable()
                    .interpolation(.low)
                    .frame(width: t.contentSize.width, height: t.contentSize.height)
                    .scaleEffect(x: 1, y: -1)
                    .position(x: t.origin.x + t.contentSize.width / 2,
                              y: t.origin.y + t.contentSize.height / 2)
                    .opacity(0.38)
                    .colorMultiply(.red)
                    .allowsHitTesting(false)
            }
            if let bounds = session.refineSourceBounds {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                    let phase = timeline.date.timeIntervalSinceReferenceDate
                        .truncatingRemainder(dividingBy: 100) * 9
                    marchingAnts(rect: t.canvasRect(fromBaseRect: bounds),
                                 ellipse: false, phase: phase)
                }
            }
        } else if session.tool == .marquee, let start = dragStart, let current = dragCurrent {
            let rect = t.canvasRect(fromBaseRect: normalized(start, current))
            marchingAnts(rect: rect, ellipse: session.marqueeEllipse, phase: 0)
                .opacity(0.9)
        } else if let bounds = document.selectionBounds {
            // 自定义蒙版（魔棒/套索）：额外把真实形状叠出来（灰度蒙版 screen
            // 提亮），否则只看到包围盒蚂蚁线，完全不知道选了什么。
            if let mask = document.selection.mask {
                Image(decorative: mask, scale: 1)
                    .resizable()
                    .interpolation(.low)
                    .frame(width: t.contentSize.width, height: t.contentSize.height)
                    .scaleEffect(x: 1, y: -1)
                    .position(x: t.origin.x + t.contentSize.width / 2,
                              y: t.origin.y + t.contentSize.height / 2)
                    .opacity(0.28)
                    .blendMode(.screen)
            }
            TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                let phase = timeline.date.timeIntervalSinceReferenceDate
                    .truncatingRemainder(dividingBy: 100) * 9
                let canvasRect = t.canvasRect(fromBaseRect: bounds)
                marchingAnts(rect: canvasRect,
                             ellipse: document.selection.isEllipse,
                             phase: phase)
                // 命令/AI 选区回显（v0.8.87）：1.2s 强调环，之后自然消失。
                let elapsed = selectionPulseAt.map {
                    timeline.date.timeIntervalSince($0)
                } ?? 99
                if elapsed < 1.2 {
                    let strength = 1 - elapsed / 1.2
                    let shape = document.selection.isEllipse
                        ? AnyShape(Ellipse()) : AnyShape(Rectangle())
                    shape.stroke(AnyShapeStyle(.tint),
                                 style: StrokeStyle(lineWidth: 3, dash: [10, 6]))
                        .frame(width: canvasRect.width, height: canvasRect.height)
                        .offset(x: canvasRect.minX, y: canvasRect.minY)
                        .opacity(0.85 * strength)
                        .allowsHitTesting(false)
                }
            }
        }
    }

    private func marchingAnts(rect: CGRect, ellipse: Bool, phase: Double) -> some View {
        ZStack {
            let shape = ellipse ? AnyShape(Ellipse()) : AnyShape(Rectangle())
            shape
                .stroke(Color.black.opacity(0.85),
                        style: StrokeStyle(lineWidth: 1.4, dash: [6, 4], dashPhase: phase))
                .frame(width: rect.width, height: rect.height)
                .offset(x: rect.minX, y: rect.minY)
            shape
                .stroke(Color.white,
                        style: StrokeStyle(lineWidth: 1.4, dash: [6, 4], dashPhase: phase + 5))
                .frame(width: rect.width, height: rect.height)
                .offset(x: rect.minX, y: rect.minY)
        }
    }

    /// 渐变拖动实时预览（此前松手前完全看不到效果）。与
    /// ImageEditorRaster.drawGradient 同几何：线性 = from→to 轴（两端外延纯色），
    /// 径向 = from 圆心、半径 = |to-from|（外延）；颜色 = 前景→背景。
    /// 选区裁剪只在提交时生效（预览不裁，选区有蚂蚁线提示）。
    @ViewBuilder
    private func gradientPreview(_ t: ImageCanvasTransform) -> some View {
        if session.tool == .gradient, let start = dragStart, let current = dragCurrent {
            let a = t.canvasPoint(fromBasePixel: start)
            let b = t.canvasPoint(fromBasePixel: current)
            let colors = Gradient(colors: [session.primaryColor, session.secondaryColor])
            Canvas { context, _ in
                let imageRect = Path(CGRect(origin: t.origin, size: t.contentSize))
                if session.gradientRadial {
                    let radius = max(1, hypot(b.x - a.x, b.y - a.y))
                    context.fill(imageRect, with: .radialGradient(
                        colors, center: a, startRadius: 0, endRadius: radius))
                } else {
                    context.fill(imageRect, with: .linearGradient(
                        colors, startPoint: a, endPoint: b))
                }
            }
            .allowsHitTesting(false)
            .opacity(0.92)
        }
    }

    /// 画笔/橡皮拖动中的实时笔画预览：等宽圆头折线（overlay），落点跟随
    /// 硬度调软边观感。橡皮用中灰色半透明示意"将擦除"，提交时才真正
    /// destinationOut。选区约束在预览中不裁（蚂蚁线已提示边界）。
    @ViewBuilder
    private func strokeLive(_ t: ImageCanvasTransform) -> some View {
        if let points = liveStrokePoints, points.count >= 2 {
            let pts = points.map { t.canvasPoint(fromBasePixel: $0) }
            let width = max(1, session.brushSize * canvas.zoom)
            Canvas { context, _ in
                var path = Path()
                path.move(to: pts[0])
                if pts.count == 2 {
                    path.addLine(to: pts[1])
                } else {
                    for i in 1..<(pts.count - 1) {
                        let mid = CGPoint(x: (pts[i].x + pts[i+1].x) / 2,
                                          y: (pts[i].y + pts[i+1].y) / 2)
                        path.addQuadCurve(to: mid, control: pts[i])
                    }
                    path.addLine(to: pts[pts.count - 1])
                }
                let erase = session.tool == .eraser
                let color = erase
                    ? Color.gray.opacity(0.45)
                    : session.primaryColor.opacity(session.brushOpacity)
                context.stroke(
                    path,
                    with: .color(color),
                    style: StrokeStyle(lineWidth: width,
                                       lineCap: .round, lineJoin: .round))
            }
            .allowsHitTesting(false)
        }
    }

    /// 画布单键：顶点链 ⏎/Esc 优先，其次裁剪应用，其余交会话（工具热键等）。
    private func handleCanvasKey(_ key: String) -> Bool {
        if key == "⌘t" {
            beginTransform()
            return true
        }
        if key == "⇧j" {
            session.tool = .retouch
            session.retouchMode = .smudge
            return true
        }
        if session.isTransformMode {
            if key == "\r" {
                commitTransform()
                return true
            }
            if key == "\u{1b}" {
                cancelTransform()
                return true
            }
        }
        if lassoVertexMode {
            if key == "\r" {
                commitLassoChain()
                return true
            }
            if key == "\u{1b}" {
                lassoPoints = []
                lassoVertexMode = false
                return true
            }
        }
        if key == "\r" {
            if session.tool == .crop, cropRect != nil {
                applyCrop()
                return true
            }
            if session.tool == .perspective, perspectiveCorners != nil {
                applyPerspective()
                return true
            }
            return false
        }
        if key == "\u{1b}", session.tool == .crop, cropRect != nil {
            document.setCrop(nil)
            cropRect = nil
            session.flash(String(localized: "Crop cleared"))
            return true
        }
        if key == "\u{1b}", session.tool == .perspective {
            perspectiveCorners = nil
            perspectiveDragIndex = nil
            session.tool = .move
            return true
        }
        return session.handleKey(key)
    }

    /// 套索提交（徒手/顶点链共用）：去重相邻点 → 多边形蒙版 → 选区布尔。
    private func commitLassoChain() {
        defer {
            lassoPoints = []
            lassoVertexMode = false
        }
        var pts = lassoPoints
        while pts.count > 1,
              let last = pts.last, let prev = pts.dropLast().last,
              hypot(last.x - prev.x, last.y - prev.y) <= 1 {
            pts.removeLast()
        }
        guard pts.count >= 3,
              let mask = ImageEditorRaster.polygonMask(points: pts,
                                                       size: document.canvasSize,
                                                       feather: 0) else { return }
        document.setSelectionMask(mask, feather: session.selectionFeather,
                                  combine: combineMode)
        session.flash(String(localized: "Lasso selection"))
    }

    @ViewBuilder
    private func lassoPreview(_ t: ImageCanvasTransform) -> some View {
        if session.tool == .lasso, lassoPoints.count >= 2 {
            let pts = lassoPoints.map { t.canvasPoint(fromBasePixel: $0) }
            if lassoVertexMode {
                // 顶点链：已放顶点连线 + 到光标的橡皮筋 + 起点标记（点击起点闭合）。
                Path { path in
                    path.move(to: pts[0])
                    for p in pts.dropFirst() { path.addLine(to: p) }
                    if let hover = session.cursorBase.map({ t.canvasPoint(fromBasePixel: $0) }) {
                        path.addLine(to: hover)
                    }
                }
                .stroke(Color.white, style: StrokeStyle(lineWidth: 1.4, dash: [5, 3]))
                .shadow(color: .black.opacity(0.6), radius: 1)
                if let first = pts.first {
                    Circle()
                        .stroke(Color.white, lineWidth: 1.2)
                        .background(Circle().fill(Color.white.opacity(0.25)))
                        .frame(width: 10, height: 10)
                        .position(first)
                }
            } else {
                Path { path in
                    path.move(to: pts[0])
                    for p in pts.dropFirst() { path.addLine(to: p) }
                }
                .stroke(Color.white, style: StrokeStyle(lineWidth: 1.4, dash: [5, 3]))
                .shadow(color: .black.opacity(0.6), radius: 1)
            }
        }
    }

    @ViewBuilder
    private func shapePreview(_ t: ImageCanvasTransform) -> some View {
        if session.tool == .shape, let start = dragStart, let current = dragCurrent {
            let a = t.canvasPoint(fromBasePixel: start)
            let b = t.canvasPoint(fromBasePixel: current)
            let color = session.primaryColor
            switch session.shape {
            case .rectangle, .ellipse:
                let rect = CGRect(x: min(a.x, b.x), y: min(a.y, b.y),
                                  width: abs(b.x - a.x), height: abs(b.y - a.y))
                if session.shape == .ellipse {
                    Ellipse()
                        .stroke(color, lineWidth: max(1, session.lineWidth * canvas.zoom))
                        .frame(width: rect.width, height: rect.height)
                        .offset(x: rect.minX, y: rect.minY)
                } else {
                    Rectangle()
                        .stroke(color, lineWidth: max(1, session.lineWidth * canvas.zoom))
                        .frame(width: rect.width, height: rect.height)
                        .offset(x: rect.minX, y: rect.minY)
                }
            case .line, .arrow:
                Path { path in
                    path.move(to: a)
                    path.addLine(to: b)
                    if session.shape == .arrow {
                        let angle = atan2(b.y - a.y, b.x - a.x)
                        let head: CGFloat = max(10, session.lineWidth * 4) * canvas.zoom
                        for offset in [CGFloat.pi * 0.75, -CGFloat.pi * 0.75] {
                            path.move(to: b)
                            path.addLine(to: CGPoint(x: b.x + head * cos(angle + offset),
                                                     y: b.y + head * sin(angle + offset)))
                        }
                    }
                }
                .stroke(color, lineWidth: max(1, session.lineWidth * canvas.zoom))
            }
        }
    }

    @ViewBuilder
    private func strokePreview(_ t: ImageCanvasTransform) -> some View {
        if (session.tool == .brush || session.tool == .eraser),
           strokePoints.count >= 1 {
            Path { path in
                let pts = strokePoints.map { t.canvasPoint(fromBasePixel: $0) }
                guard let first = pts.first else { return }
                path.move(to: first)
                if pts.count == 1 {
                    path.addLine(to: CGPoint(x: first.x + 0.1, y: first.y))
                } else {
                    for p in pts.dropFirst() { path.addLine(to: p) }
                }
            }
            .stroke(session.tool == .eraser ? Color.white.opacity(0.5)
                                            : session.primaryColor.opacity(session.brushOpacity),
                    style: StrokeStyle(lineWidth: session.brushSize, lineCap: .round,
                                       lineJoin: .round))
            .opacity(0.75)
        }
    }

    @ViewBuilder
    private func cropOverlay(_ t: ImageCanvasTransform) -> some View {
        if session.tool == .crop, let rect = cropRect {
            let c = t.canvasRect(fromBaseRect: rect)
            let full = CGRect(origin: .zero, size: canvas.containerSize)
            ZStack(alignment: .topLeading) {
                Path { path in
                    path.addRect(full); path.addRect(c)
                }
                .fill(Color.black.opacity(0.5), style: FillStyle(eoFill: true))
                Rectangle()
                    .stroke(Color.white.opacity(0.9), lineWidth: 1)
                    .frame(width: c.width, height: c.height)
                    .offset(x: c.minX, y: c.minY)
                Path { path in
                    for i in 1...2 {
                        let x = c.minX + c.width * CGFloat(i) / 3
                        path.move(to: CGPoint(x: x, y: c.minY))
                        path.addLine(to: CGPoint(x: x, y: c.maxY))
                        let y = c.minY + c.height * CGFloat(i) / 3
                        path.move(to: CGPoint(x: c.minX, y: y))
                        path.addLine(to: CGPoint(x: c.maxX, y: y))
                    }
                }
                .stroke(Color.white.opacity(0.35), lineWidth: 0.8)
                // 8 个手柄（角 10pt / 边 8pt）
                ForEach(Array(cropHandlePoints(c).enumerated()), id: \.offset) { _, item in
                    Rectangle()
                        .fill(Color.white)
                        .overlay(Rectangle().stroke(Color.black.opacity(0.7), lineWidth: 1))
                        .frame(width: item.size, height: item.size)
                        .position(item.point)
                }
                // 尺寸标签（图片像素）
                Text(verbatim: "\(Int(rect.width)) × \(Int(rect.height)) px")
                    .font(.system(size: 10, design: .monospaced))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(RoundedRectangle(cornerRadius: 4).fill(.black.opacity(0.65)))
                    .foregroundStyle(.white)
                    .position(x: c.midX, y: max(c.minY - 14, 12))
            }
        }
    }

    @ViewBuilder
    private func brushCursor(_ t: ImageCanvasTransform) -> some View {
        if (session.tool == .brush || session.tool == .eraser || session.tool == .retouch
            || session.tool == .liquify),
           let hover = hoverCanvas {
            Circle()
                .stroke(Color.white.opacity(0.9), lineWidth: 1)
                .background(Circle().stroke(Color.black.opacity(0.5), lineWidth: 1))
                .frame(width: max(2, session.brushSize * canvas.zoom),
                       height: max(2, session.brushSize * canvas.zoom))
                .position(hover)
        }
    }

    @ViewBuilder
    private func textCard(anchor: CGPoint) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            TextEditor(text: $textEntry)
                .font(.system(size: 12))
                .frame(width: 260, height: 84)
                .padding(4)
                .background(RoundedRectangle(cornerRadius: 6)
                    .fill(Color(nsColor: .textBackgroundColor)))
                .focused($textFocused)
            HStack {
                Button(String(localized: "Place")) { commitText() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                Button(String(localized: "Cancel")) {
                    showTextEntry = false
                    textAnchor = nil
                    editingTextID = nil
                    refocusCanvas()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8).fill(.regularMaterial))
        .position(x: min(max(anchor.x, 150), canvas.containerSize.width - 150),
                  y: max(anchor.y, 50))
        .onAppear {
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(150))
                textFocused = true
            }
        }
    }

    @ViewBuilder
    private func cropBar(rect: CGRect) -> some View {
        HStack(spacing: 8) {
            Text(verbatim: "\(Int(rect.width)) × \(Int(rect.height))")
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary)
            Text(String(localized: "Angle"))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Slider(value: $cropAngle, in: -45...45, step: 0.1)
                .controlSize(.mini)
                .frame(width: 130)
                .help(String(localized: "Straighten the image before cropping (±45°); Shift for fine steps"))
            Text(verbatim: String(format: "%+.1f°", cropAngle))
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(abs(cropAngle) > 0.05 ? Color.orange : Color.secondary)
                .frame(width: 52, alignment: .trailing)
            Button(String(localized: "Reset")) { cropAngle = 0 }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(abs(cropAngle) < 0.05)
            Button(String(localized: "Apply")) { applyCrop() }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            Button(String(localized: "Cancel")) {
                cropRect = nil
                cropAngle = 0
                session.tool = .move
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(.regularMaterial))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .padding(12)
    }

    // MARK: - 四角透视（v0.9.5 件 6-1）

    @ViewBuilder
    private func perspectiveOverlay(_ t: ImageCanvasTransform) -> some View {
        if session.tool == .perspective, let corners = perspectiveCorners, corners.count == 4 {
            let points = corners.map { t.canvasPoint(fromBasePixel: $0) }
            Path { path in
                guard let first = points.first else { return }
                path.move(to: first)
                for point in points.dropFirst() { path.addLine(to: point) }
                path.closeSubpath()
            }
            .stroke(Color.white.opacity(0.95), lineWidth: 1.5)
            .background(
                Path { path in
                    guard let first = points.first else { return }
                    path.move(to: first)
                    for point in points.dropFirst() { path.addLine(to: point) }
                    path.closeSubpath()
                }
                .fill(Color.black.opacity(0.08))
            )
            ForEach(Array(points.enumerated()), id: \.offset) { _, point in
                Circle()
                    .fill(Color.white)
                    .overlay(Circle().stroke(Color.black.opacity(0.7), lineWidth: 1))
                    .frame(width: 11, height: 11)
                    .position(point)
            }
        }
    }

    private var perspectiveBar: some View {
        HStack(spacing: 8) {
            Text(String(localized: "Drag the four corners to the document edges"))
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
            Button(String(localized: "Auto Detect")) { autoDetectPerspective() }
                .buttonStyle(.bordered)
                .controlSize(.small)
            Button(String(localized: "Reset")) { resetPerspectiveCorners() }
                .buttonStyle(.bordered)
                .controlSize(.small)
            Button(String(localized: "Apply")) { applyPerspective() }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            Button(String(localized: "Cancel")) {
                perspectiveCorners = nil
                perspectiveDragIndex = nil
                session.tool = .move
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(.regularMaterial))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .padding(12)
    }

    private func resetPerspectiveCorners() {
        let size = document.canvasSize
        perspectiveCorners = [
            .zero,
            CGPoint(x: size.width, y: 0),
            CGPoint(x: 0, y: size.height),
            CGPoint(x: size.width, y: size.height),
        ]
        perspectiveDragIndex = nil
    }

    private func downPerspective(_ base: CGPoint, _ t: ImageCanvasTransform) {
        if perspectiveCorners == nil { resetPerspectiveCorners() }
        guard let corners = perspectiveCorners else { return }
        let radius = max(t.baseLength(14), 3)
        let hit = corners.enumerated().min { lhs, rhs in
            hypot(lhs.element.x - base.x, lhs.element.y - base.y)
                < hypot(rhs.element.x - base.x, rhs.element.y - base.y)
        }
        if let hit,
           hypot(hit.element.x - base.x, hit.element.y - base.y) <= radius {
            perspectiveDragIndex = hit.offset
        } else {
            perspectiveDragIndex = nil
        }
    }

    private func dragPerspective(_ base: CGPoint) {
        guard let index = perspectiveDragIndex, var corners = perspectiveCorners,
              corners.indices.contains(index) else { return }
        let size = document.canvasSize
        corners[index] = CGPoint(x: min(max(0, base.x), size.width),
                                 y: min(max(0, base.y), size.height))
        perspectiveCorners = corners
    }

    private func applyPerspective() {
        guard let corners = perspectiveCorners else { return }
        let ordered = PerspectiveCore.order(corners) ?? corners
        if let issue = PerspectiveCore.issue(corners: ordered, size: document.canvasSize) {
            switch issue {
            case .concave:
                session.flash(String(localized: "The four corners must form a convex quadrilateral"))
            case .outOfBounds:
                session.flash(String(localized: "Corners must stay inside the image"))
            case .degenerate:
                session.flash(String(localized: "Corners are too close together"))
            case .count:
                session.flash(String(localized: "Four corners are required"))
            }
            return
        }
        Task { @MainActor in
            let body: [String: Any] = [
                "action": "perspective",
                "corners": ordered.map { [Double($0.x), Double($0.y)] },
            ]
            let result = await ImageEditorCommands.apply(body, session: session)
            guard result["error"] == nil else {
                session.flash(result["error"] as? String
                              ?? String(localized: "Perspective correction failed"))
                return
            }
            perspectiveCorners = nil
            perspectiveDragIndex = nil
            session.tool = .move
            session.flash(String(localized: "Perspective corrected"))
            syncContainer(canvas.containerSize)
        }
    }

    private func autoDetectPerspective() {
        guard let image = document.composite() else { return }
        session.flash(String(localized: "Detecting document edges…"))
        Task { @MainActor in
            let detected = await Task.detached { PerspectiveDetector.detect(in: image) }.value
            guard let detected else {
                session.flash(String(localized: "No rectangle found — drag the corners manually"))
                return
            }
            perspectiveCorners = detected
            perspectiveDragIndex = nil
            session.flash(String(localized: "Detected document edges"))
        }
    }

    // MARK: - 事件

    private func handlePoint(_ kind: ImageEventCatcher.Kind,
                             _ point: CGPoint,
                             _ flags: NSEvent.ModifierFlags,
                             _ pressure: CGFloat = 1) {
        let t = transform
        switch kind {
        case .moved:
            hoverCanvas = point
            session.cursorBase = t.basePixel(fromCanvas: point)
        case .exited:
            hoverCanvas = nil
            session.cursorBase = nil
        case .down:
            if session.isTransformMode {
                if transformDown(t.basePixel(fromCanvas: point)) { return }
                return  // 变换模式：点空白不落到工具
            }
            down(t, point, flags, pressure)
        case .dragged:
            if session.isTransformMode {
                transformDragged(t.basePixel(fromCanvas: point))
                return
            }
            dragged(t, point, pressure)
        case .up:
            if session.isTransformMode {
                transformUp()
                return
            }
            up(t, point)
        }
        syncProbe()
    }

    private func down(_ t: ImageCanvasTransform, _ point: CGPoint,
                      _ flags: NSEvent.ModifierFlags,
                      _ pressure: CGFloat = 1) {
        let base = t.basePixel(fromCanvas: point)
        #if DEBUG
        // 事件时刻几何快照（大图错位排查：事后探针可能已被首帧 fit 覆盖）
        ImageEditorDebug.lastStamp["evtZoom"] = Double(t.zoom)
        ImageEditorDebug.lastStamp["evtOriginX"] = Double(t.origin.x)
        ImageEditorDebug.lastStamp["evtOriginY"] = Double(t.origin.y)
        ImageEditorDebug.lastStamp["evtContainerW"] = Double(t.containerSize.width)
        ImageEditorDebug.lastStamp["evtContainerH"] = Double(t.containerSize.height)
        ImageEditorDebug.lastStamp["evtDisplayW"] = Double(t.displaySize.width)
        ImageEditorDebug.lastStamp["evtDisplayH"] = Double(t.displaySize.height)
        ImageEditorDebug.lastStamp["evtCanvasX"] = Double(point.x)
        ImageEditorDebug.lastStamp["evtCanvasY"] = Double(point.y)
        ImageEditorDebug.lastStamp["evtBaseX"] = Double(base.x)
        ImageEditorDebug.lastStamp["evtBaseY"] = Double(base.y)
        #endif
        if document.isActiveLayerLocked,
           [.brush, .eraser, .text, .shape, .move].contains(session.tool) {
            session.flash(String(localized: "Layer is locked"))
            return
        }
        // 画笔/形状/文字按文档坐标绘制；图层有缩放/旋转/偏移时先烘平，
        // 否则坐标会被二次变换。非破坏参数同理先烘（否则笔迹也带调色）。
        if [.brush, .eraser, .shape, .text, .gradient].contains(session.tool) {
            document.bakeActiveLayerGeometry()
            document.bakeActiveLayerEffects()
        }
        switch session.tool {
        case .hand:
            panLast = point
        case .move:
            moveStart = base
            moveStartOffset = document.activeLayerOffset
            document.beginContinuousEdit("Move")
        case .zoom:
            canvas.zoom(by: flags.contains(.option) ? 0.8 : 1.25, anchor: point)
        case .retouch:
            if [.clone, .heal].contains(session.retouchMode), flags.contains(.option) {
                session.cloneSample = base
                session.flash(String(localized: "Sample set"))
                return
            }
            document.beginContinuousEdit(session.retouchMode.localizedTitle)
            retouchStart = base
            retouchLast = base
            session.beginLiveRetouch()
            applyRetouch(to: base)
        case .eyedropper:
            if let color = document.sampleColor(at: base) {
                session.setPrimaryColor(color)
            }
        case .brush, .eraser, .liquify:
            strokePoints = [base]
            strokePressures = [pressure]
        case .marquee, .shape, .gradient:
            combineMode = selectionCombine(from: flags)
            dragStart = base
            dragCurrent = base
        case .crop:
            downCrop(point)
        case .perspective:
            downPerspective(base, t)
        case .lasso:
            #if DEBUG
            ImageEditorDebug.lastStamp["lassoVertexMode"] = lassoVertexMode
            ImageEditorDebug.lastStamp["lassoPoints"] = lassoPoints.count
            #endif
            if lassoVertexMode {
                // 顶点链进行中：点击=加点；回到起点附近（≥3 点）=闭合提交。
                if lassoPoints.count >= 3,
                   let first = lassoPoints.first,
                   hypot(base.x - first.x, base.y - first.y) <= 8 {
                    commitLassoChain()
                    return
                }
                if lassoPoints.last.map({ hypot($0.x - base.x, $0.y - base.y) > 1 }) ?? true {
                    lassoPoints.append(base)
                }
                return
            }
            combineMode = selectionCombine(from: flags)
            lassoPoints = [base]
        case .wand:
            combineMode = selectionCombine(from: flags)
        case .text:
            // 点回已有文字 = 重编辑（规格载入卡片与工具选项）；
            // 点空白 = 新建文字层。
            if let hit = document.textLayerID(at: base),
               let spec = document.textSpec(of: hit) {
                beginEditText(spec, layerID: hit)
            } else {
                textAnchor = base
                textEntry = ""
                editingTextID = nil
                showTextEntry = true
            }
        }
    }

    private func dragged(_ t: ImageCanvasTransform, _ point: CGPoint,
                         _ pressure: CGFloat = 1) {
        let base = t.basePixel(fromCanvas: point)
        session.cursorBase = base
        switch session.tool {
        case .hand:
            if let last = panLast {
                canvas.pan = CGSize(width: canvas.pan.width + point.x - last.x,
                                    height: canvas.pan.height + point.y - last.y)
            }
            panLast = point
        case .move:
            if let start = moveStart {
                var target = CGSize(width: moveStartOffset.width + base.x - start.x,
                                    height: moveStartOffset.height + base.y - start.y)
                if session.snapping,
                   let size = document.activeBitmap.map({
                       CGSize(width: CGFloat($0.width), height: CGFloat($0.height)) }) {
                    target = snapOffset(target, layerSize: size)
                }
                document.setLayerOffset(document.activeLayerID, target)
            }
        case .brush, .eraser, .liquify:
            strokePoints.append(base)
            strokePressures.append(pressure)
        case .retouch:
            let start = retouchLast ?? base
            let dist = hypot(base.x - start.x, base.y - start.y)
            let step = max(1, session.brushSize * 0.25)
            var t: CGFloat = 0
            var previous = start
            while t < dist {
                t += step
                let p = CGPoint(x: start.x + (base.x - start.x) * (t / dist),
                                y: start.y + (base.y - start.y) * (t / dist))
                applyRetouch(to: p, source: previous)
                previous = p
            }
            retouchLast = base
        case .marquee, .shape, .gradient:
            dragCurrent = base
        case .crop:
            dragCrop(point)
        case .perspective:
            dragPerspective(base)
        case .lasso:
            // 徒手模式才沿途收点；顶点链的拖拽只是把鼠标挪到下一个顶点。
            if lassoVertexMode == false,
               lassoPoints.last.map({ hypot($0.x - base.x, $0.y - base.y) > 2 }) ?? true {
                lassoPoints.append(base)
            }
        case .eyedropper:
            if let color = document.sampleColor(at: base) {
                session.setPrimaryColor(color)
            }
        case .wand, .text, .zoom:
            break
        }
    }

    private func up(_ t: ImageCanvasTransform, _ point: CGPoint) {
        let base = t.basePixel(fromCanvas: point)
        switch session.tool {
        case .hand:
            panLast = nil
        case .move:
            moveStart = nil
        case .brush, .eraser:
            if strokePoints.isEmpty { strokePoints = [base] }
            commitStroke(t)
        case .liquify:
            if strokePoints.count >= 2 { commitLiquify() }
        case .marquee:
            if let start = dragStart {
                let rect = normalized(start, base)
                if rect.width >= 2, rect.height >= 2 {
                    document.setSelectionRect(rect, ellipse: session.marqueeEllipse,
                                              feather: session.selectionFeather,
                                              combine: combineMode)
                    session.flash(String(localized: "Selection created"))
                } else {
                    document.clearSelection()
                }
            }
            dragStart = nil
            dragCurrent = nil
        case .lasso:
            if lassoVertexMode { return }  // 顶点链：点已在 down 里加过
            // 拖过（多点）= 徒手套索（原行为）；没拖（单击）= 进入顶点链模式。
            if lassoPoints.count >= 2 {
                lassoPoints.append(base)
                commitLassoChain()
            } else {
                lassoVertexMode = true
            }
        case .wand:
            guard let composite = document.composite(),
                  let mask = ImageSelectionAdvanced.magicWandMask(
                      image: composite, start: base,
                      tolerance: session.wandTolerance, contiguous: true) else { return }
            document.setSelectionMask(mask, feather: session.selectionFeather,
                                      combine: combineMode)
            session.flash(String(localized: "Magic wand selection"))
        case .shape:
            commitShape(t)
        case .gradient:
            commitGradient()
        case .crop:
            upCrop()
        case .perspective:
            perspectiveDragIndex = nil
        case .retouch:
            if [.blur, .sharpen].contains(session.retouchMode) {
                applyDeferredRetouch(at: base)
            }
            session.endLiveRetouch()
            retouchStart = nil
            retouchLast = nil
        case .eyedropper, .text, .zoom:
            break
        }
        syncProbe()
    }

    // MARK: - 提交

    /// 一次修饰戳：直接画进常驻上下文（克隆/涂抹=平移取源，减淡/加深=渐变混合），
    /// 然后把上下文快照推给文档显示。模糊/锐化留到松手（模式不支持实时）。
    private func applyRetouch(to point: CGPoint, source: CGPoint? = nil) {
        guard [.clone, .heal, .dodge, .burn, .smudge].contains(session.retouchMode),
              let ctx = session.liveRetouchContext,
              let mask = session.liveRetouchMask,
              let base = session.liveRetouchBase else { return }
        let r = max(1, session.liveRetouchRadius)
        let stampRect = CGRect(x: point.x - r, y: point.y - r,
                               width: r * 2, height: r * 2)
        ctx.saveGState()
        ctx.clip(to: stampRect, mask: mask)
        switch session.retouchMode {
        case .clone, .heal:
            if let sample = session.cloneSample {
                let base2 = session.liveRetouchBase ?? base
                // 整幅平移后让 clip 裁出落章区。旧写法把整幅图缩进笔刷方块
                // （draw(_:in:) 会缩放），实时克隆/修复的落章内容是错的。
                // 翻转空间里画图要内层再翻一次（见 beginLiveRetouch）。
                ctx.saveGState()
                ctx.translateBy(x: point.x - sample.x,
                                y: point.y - sample.y + CGFloat(base2.height))
                ctx.scaleBy(x: 1, y: -1)
                ctx.draw(base2, in: CGRect(x: 0, y: 0,
                                           width: CGFloat(base2.width),
                                           height: CGFloat(base2.height)))
                ctx.restoreGState()
            }
        case .smudge:
            // 实时涂抹：把当前上下文快照平移 (point - source) 后画回，
            // 只保留落章区——上一落章的颜色被拖到当前落章。
            guard let source, source != point, let snapshot = ctx.makeImage() else { break }
            ctx.saveGState()
            // 强度 = 每章搬运比例：1.0 会把内容整块推走（硬边），0.7 才拖出
            // 中间色带；笔刷蒙版本身峰值是 1，不能只靠它表达强度。
            ctx.setAlpha(CGFloat(max(0.05, min(1, session.retouchStrength))))
            ctx.translateBy(x: point.x - source.x,
                            y: point.y - source.y + CGFloat(snapshot.height))
            ctx.scaleBy(x: 1, y: -1)
            ctx.draw(snapshot, in: CGRect(x: 0, y: 0,
                                          width: CGFloat(snapshot.width),
                                          height: CGFloat(snapshot.height)))
            ctx.restoreGState()
        case .dodge, .burn:
            let colors = session.retouchMode == .dodge
                ? [CGColor(gray: 1, alpha: CGFloat(session.retouchStrength) * 0.5),
                   CGColor(gray: 1, alpha: 0)] as CFArray
                : [CGColor(gray: 0, alpha: CGFloat(session.retouchStrength) * 0.7),
                   CGColor(gray: 0, alpha: 0)] as CFArray
            if let gradient = CGGradient(colorsSpace: ctx.colorSpace,
                                         colors: colors, locations: [0, 1]) {
                ctx.setBlendMode(session.retouchMode == .dodge ? .plusLighter : .multiply)
                ctx.drawRadialGradient(gradient,
                                       startCenter: point, startRadius: 0,
                                       endCenter: point, endRadius: r, options: [])
                ctx.setBlendMode(.normal)
            }
        default:
            break
        }
        ctx.restoreGState()
        if let image = ctx.makeImage() {
            document.setBitmapLive(document.activeLayerID, image)
        }
    }

    /// 模糊/锐化：松手时整幅应用一次（区域版留待后续）。
    private func applyDeferredRetouch(at point: CGPoint) {
        guard let bitmap = document.activeBitmap else { return }
        let effect: CGImage?
        if session.retouchMode == .blur {
            effect = ImageEditorRaster.blurred(bitmap, radius: max(1, session.brushSize * 0.35))
        } else {
            effect = ImageEditorRaster.sharpened(bitmap, amount: 0.8)
        }
        guard let effect else { return }
        document.setBitmapLive(document.activeLayerID, effect)
    }

    /// 网格（每 50 图像像素，过密自动放大间距）+ 中心/三分参考线。
    @ViewBuilder
    private func guideOverlay(_ t: ImageCanvasTransform) -> some View {
        if session.showGrid || session.showCenterGuides {
            let content = t.contentSize
            let origin = t.origin
            Path { path in
                if session.showGrid {
                    var step: CGFloat = 50
                    while step * t.zoom < 14 { step *= 2 }
                    var x = step
                    while x < t.displaySize.width {
                        path.move(to: CGPoint(x: origin.x + x * t.zoom, y: origin.y))
                        path.addLine(to: CGPoint(x: origin.x + x * t.zoom,
                                                 y: origin.y + content.height))
                        x += step
                    }
                    var y = step
                    while y < t.displaySize.height {
                        path.move(to: CGPoint(x: origin.x, y: origin.y + y * t.zoom))
                        path.addLine(to: CGPoint(x: origin.x + content.width,
                                                 y: origin.y + y * t.zoom))
                        y += step
                    }
                }
                if session.showCenterGuides {
                    for ratio in [CGFloat(0.5), 1.0 / 3.0, 2.0 / 3.0] {
                        let x = origin.x + content.width * ratio
                        path.move(to: CGPoint(x: x, y: origin.y))
                        path.addLine(to: CGPoint(x: x, y: origin.y + content.height))
                        let y = origin.y + content.height * ratio
                        path.move(to: CGPoint(x: origin.x, y: y))
                        path.addLine(to: CGPoint(x: origin.x + content.width, y: y))
                    }
                }
            }
            .stroke(Color.white.opacity(session.showGrid ? 0.10 : 0.16), lineWidth: 0.6)
        }
    }

    /// 移动吸附：图层中心靠近画布中心/三分线时对齐（阈值 6 图像像素）。
    private func snapOffset(_ offset: CGSize, layerSize: CGSize) -> CGSize {
        let canvas = document.canvasSize
        let threshold: CGFloat = 6
        var result = offset
        let centerX = offset.width + layerSize.width / 2
        let centerY = offset.height + layerSize.height / 2
        for ratio in [CGFloat(0.5), 1.0 / 3.0, 2.0 / 3.0] {
            let targetX = canvas.width * ratio
            if abs(centerX - targetX) <= threshold {
                result.width = targetX - layerSize.width / 2
            }
            let targetY = canvas.height * ratio
            if abs(centerY - targetY) <= threshold {
                result.height = targetY - layerSize.height / 2
            }
        }
        return CGSize(width: result.width.rounded(), height: result.height.rounded())
    }

    @ViewBuilder
    private func cloneSampleMarker(_ t: ImageCanvasTransform) -> some View {
        if session.tool == .retouch, let sample = session.cloneSample {
            let p = t.canvasPoint(fromBasePixel: sample)
            ZStack {
                Circle().stroke(Color.white, lineWidth: 1.2).frame(width: 14, height: 14)
                Rectangle().fill(Color.white).frame(width: 18, height: 1)
                Rectangle().fill(Color.white).frame(width: 1, height: 18)
            }
            .shadow(color: .black.opacity(0.6), radius: 1)
            .position(p)
        }
    }

    /// 拖动中才有值（松手 commitStroke 清空 strokePoints → overlay 消失，
    /// 位图上的真实笔画接管，无闪空）。
    private var liveStrokePoints: [CGPoint]? {
        guard session.tool == .brush || session.tool == .eraser || session.tool == .liquify
        else { return nil }
        return strokePoints.count >= 2 ? strokePoints : nil
    }

    /// 液化变形（v0.8.54 批 7）：沿笔画逐段对内容位图做位移
    /// （与命令 API `liquify` 同一实现；半径/模式取工具选项栏）。
    private func commitLiquify() {
        defer { strokePoints = [] }
        guard let bitmap = document.activeBitmap, strokePoints.count >= 2 else { return }
        var output = bitmap
        let radius = max(2, session.brushSize / 2)
        let mode: LiquifyBrush.Mode
        switch session.liquifyMode {
        case .push: mode = .push
        case .expand: mode = .expand
        case .pinch: mode = .pinch
        }
        var applied = 0
        for i in 1..<strokePoints.count {
            let from = strokePoints[i - 1]
            let to = strokePoints[i]
            let delta = CGPoint(x: to.x - from.x, y: to.y - from.y)
            if let warped = LiquifyBrush.warp(output, center: to, radius: radius,
                                              mode: mode, delta: delta) {
                output = warped
                applied += 1
            }
        }
        guard applied > 0 else { return }
        document.replaceActiveBitmap(output, title: String(localized: "Liquify"))
    }

    private func commitStroke(_ t: ImageCanvasTransform) {
        _ = t
        defer {
            strokePoints = []
            strokePressures = []
        }
        guard let bitmap = document.activeBitmap, strokePoints.isEmpty == false else { return }
        let erase = session.tool == .eraser
        let settings = session.brushSettings
        let mask = document.selectionMaskImage()
        // 平滑（v0.8.85 批 3）：只改中间点，起止精确。
        let points = BrushSmoothing.apply(strokePoints, strength: settings.smoothing)
        let pressures: [CGFloat]? = settings.pressureSize || settings.pressureFlow
            ? strokePressures.map { $0 > 0 ? $0 : 1 }
            : nil
        guard let output = ImageEditorRaster.stroke(
            bitmap, points: points,
            size: session.brushSize,
            color: session.primaryCGColor,
            opacity: session.brushOpacity,
            hardness: session.brushHardness,
            erase: erase,
            clipMask: mask,
            contentOffset: document.activeLayerOffset,
            spacing: CGFloat(settings.spacing),
            flow: CGFloat(settings.flow) * (settings.pressureFlow ? 0.6 : 1),
            roundness: CGFloat(settings.roundness),
            angle: CGFloat(settings.angle),
            pressures: settings.pressureSize ? pressures : nil) else { return }
        // 脏矩形补丁（v0.8.85 批 3 件 20）：笔迹包围盒 + 最大半径。
        let dirty = strokeDirtyRect(points, size: session.brushSize, pressures: pressures)
        document.replaceActiveBitmap(output, title: erase ? "Erase" : "Brush",
                                     dirtyRect: dirty)
        // 动作流（v0.8.86 批 3）：画布笔画在提交点补录（点列 + 全部笔刷参数）。
        var step: [String: Any] = [
            "action": erase ? "eraser" : "brush",
            "params": [
                "points": points.map { [Double($0.x), Double($0.y)] },
                "size": Double(session.brushSize),
                "color": ImageEditorRaster.hexString(from: session.primaryCGColor),
                "opacity": session.brushOpacity,
                "hardness": session.brushHardness,
                "spacing": settings.spacing,
                "flow": settings.flow,
                "roundness": settings.roundness,
                "angle": settings.angle,
            ] as [String: Any],
        ]
        if let pressures, settings.pressureSize {
            step["params"] = (step["params"] as? [String: Any]).map {
                var params = $0
                params["pressures"] = pressures.map { Double($0) }
                return params
            }
        }
        document.recordReplay(action: (step["action"] as? String) ?? "brush",
                              params: (step["params"] as? [String: Any]) ?? [:])
    }

    /// 笔画脏矩形（位图坐标）：点集包围盒外扩最大笔刷半径 + 2px。
    private func strokeDirtyRect(_ points: [CGPoint], size: CGFloat,
                                 pressures: [CGFloat]?) -> CGRect? {
        guard let first = points.first else { return nil }
        var rect = CGRect(origin: first, size: .zero)
        for point in points.dropFirst() {
            rect = rect.union(CGRect(origin: point, size: .zero))
        }
        let maxPressure = pressures?.max() ?? 1
        let radius = size / 2 * max(0.05, maxPressure) + 2
        return rect.insetBy(dx: -radius, dy: -radius)
    }

    private func commitGradient() {
        defer {
            dragStart = nil
            dragCurrent = nil
        }
        guard let start = dragStart, let end = dragCurrent,
              let bitmap = document.activeBitmap else { return }
        let colors = [session.primaryCGColor, ImageEditorRaster.color(from: NSColor(session.secondaryColor))]
        let mask = document.selectionMaskImage()
        guard let output = ImageEditorRaster.drawGradient(
            bitmap, from: start, to: end, colors: colors,
            radial: session.gradientRadial, clipMask: mask,
            contentOffset: document.activeLayerOffset) else { return }
        document.replaceActiveBitmap(output, title: String(localized: "Gradient"))
    }

    // MARK: - 自由变换模式（v0.8.85 批 3 件 5）

    private func beginTransform() {
        guard !session.isTransformMode,
              let layer = document.activeLayer else { return }
        session.transformEntry = (layer.offset, layer.scale, layer.rotation,
                                  layer.skewX, layer.skewY)
        session.isTransformMode = true
        document.beginContinuousEdit("Transform")
        session.flash(String(localized: "Transform: drag corners to scale, ⏎ apply, Esc cancel"))
    }

    private func commitTransform() {
        if let layer = document.activeLayer {
            document.recordReplay(action: "transform", params: [
                "dx": Double(layer.offset.width), "dy": Double(layer.offset.height),
                "scale": layer.scale, "rotation": layer.rotation,
                "skewX": layer.skewX, "skewY": layer.skewY,
            ])
        }
        session.isTransformMode = false
        session.transformEntry = nil
        transformDrag = nil
        session.flash(String(localized: "Transform applied"))
    }

    private func cancelTransform() {
        if let entry = session.transformEntry, let layer = document.activeLayer {
            document.setLayerOffset(layer.id, entry.offset)
            document.setLayerScale(layer.id, entry.scale)
            document.setLayerRotation(layer.id, entry.rotation)
            document.setLayerSkew(layer.id, x: entry.skewX, y: entry.skewY, record: false)
        }
        session.isTransformMode = false
        session.transformEntry = nil
        transformDrag = nil
        session.flash(String(localized: "Transform cancelled"))
    }

    /// 当前活动层在 base 空间的中心与半尺寸（旋转后的包围盒用四角判定）。
    private func transformGeometry() -> (center: CGPoint, halfW: CGFloat,
                                         halfH: CGFloat, rotation: Double)? {
        guard let layer = document.activeLayer,
              let bitmap = document.activeBitmap else { return nil }
        let halfW = CGFloat(bitmap.width) * CGFloat(layer.scale) / 2
        let halfH = CGFloat(bitmap.height) * CGFloat(layer.scale) / 2
        let center = CGPoint(x: layer.offset.width + CGFloat(bitmap.width) / 2,
                             y: layer.offset.height + CGFloat(bitmap.height) / 2)
        return (center, halfW, halfH, layer.rotation)
    }

    private func transformCorners() -> [CGPoint] {
        guard let g = transformGeometry() else { return [] }
        let rad = CGFloat(g.rotation * .pi / 180)
        let cosA = cos(rad), sinA = sin(rad)
        return [(-1.0, -1.0), (1.0, -1.0), (1.0, 1.0), (-1.0, 1.0)].map { sx, sy in
            let lx = CGFloat(sx) * g.halfW
            let ly = CGFloat(sy) * g.halfH
            return CGPoint(x: g.center.x + lx * cosA - ly * sinA,
                           y: g.center.y + lx * sinA + ly * cosA)
        }
    }

    /// 命中的角（0…3）；tol 为 base 像素。
    private func transformCorner(at base: CGPoint, tol: CGFloat = 24) -> Int? {
        for (index, corner) in transformCorners().enumerated()
        where hypot(corner.x - base.x, corner.y - base.y) <= tol {
            return index
        }
        return nil
    }

    private func transformDown(_ base: CGPoint) -> Bool {
        guard session.isTransformMode, let layer = document.activeLayer,
              let g = transformGeometry() else { return false }
        if let _ = transformCorner(at: base),
           let entry = session.transformEntry {
            let distance = hypot(base.x - g.center.x, base.y - g.center.y)
            transformDrag = (base, entry.scale, g.center, max(1, distance),
                             layer.offset)
            return true
        }
        // 框内拖动 = 移动
        let corners = transformCorners()
        if corners.count == 4 {
            let path = CGMutablePath()
            path.move(to: corners[0])
            for corner in corners.dropFirst() { path.addLine(to: corner) }
            path.closeSubpath()
            if path.contains(base) {
                transformDrag = (base, layer.scale, g.center, 0, layer.offset)
                return true
            }
        }
        return false
    }

    private func transformDragged(_ base: CGPoint) {
        guard session.isTransformMode, let drag = transformDrag,
              let layer = document.activeLayer else { return }
        if drag.baseDistance > 0 {
            let distance = hypot(base.x - drag.center.x, base.y - drag.center.y)
            let scale = drag.initialScale * distance / drag.baseDistance
            document.setLayerScale(layer.id, Double(min(8, max(0.05, scale))))
        } else {
            let target = CGSize(width: drag.initialOffset.width + base.x - drag.start.x,
                                height: drag.initialOffset.height + base.y - drag.start.y)
            document.setLayerOffset(layer.id, target)
        }
    }

    private func transformUp() {
        transformDrag = nil
    }

    private func transformOverlay(_ t: ImageCanvasTransform) -> some View {
        let corners = transformCorners().map { t.canvasPoint(fromBasePixel: $0) }
        let g = transformGeometry()
        let centerCanvas = g.map { t.canvasPoint(fromBasePixel: $0.center) }
        return ZStack {
            if corners.count == 4 {
                Path { path in
                    path.addLines(corners)
                    path.closeSubpath()
                }
                .stroke(AnyShapeStyle(.tint), lineWidth: 1)
                ForEach(Array(corners.enumerated()), id: \.offset) { _, point in
                    Rectangle()
                        .fill(AnyShapeStyle(.tint))
                        .frame(width: 9, height: 9)
                        .position(point)
                }
                if let centerCanvas {
                    Image(systemName: "arrow.up.and.down.and.arrow.left.and.right")
                        .font(.system(size: 10))
                        .foregroundStyle(.tint)
                        .position(centerCanvas)
                }
            }
        }
    }

    private func commitShape(_ t: ImageCanvasTransform) {
        defer {
            dragStart = nil
            dragCurrent = nil
        }
        guard let start = dragStart, let current = dragCurrent else { return }
        // 形状提交为**形状层**（v0.8.85 批 2）：规格存层上、位图是渲染结果，
        // 随时可改圆角/描边/颜色重渲染（与文字层同等待遇）。
        var spec = ImageShapeSpec(kind: session.shape.rawValue,
                                  fromX: Double(start.x), fromY: Double(start.y),
                                  toX: Double(current.x), toY: Double(current.y))
        spec.lineWidth = Double(session.lineWidth)
        spec.cornerRadius = Double(session.cornerRadius)
        spec.dashed = session.dashedStroke
        if session.fillShapes, session.shape == .rectangle || session.shape == .ellipse {
            spec.fillHex = ImageEditorRaster.hexString(from: session.primaryCGColor)
            spec.strokeHex = ImageEditorRaster.hexString(from: session.primaryCGColor)
        } else {
            spec.strokeHex = ImageEditorRaster.hexString(from: session.primaryCGColor)
        }
        _ = document.addShapeLayer(spec: spec)
        document.recordReplay(action: "shape", params: [
            "kind": spec.kind, "from": [spec.fromX, spec.fromY],
            "to": [spec.toX, spec.toY], "stroke": spec.strokeHex,
            "width": spec.lineWidth, "cornerRadius": spec.cornerRadius,
            "dashed": spec.dashed,
        ].merging(spec.fillHex.map { ["fill": $0] } ?? [:], uniquingKeysWith: { a, _ in a }))
    }

    /// 把会话里的文字样式字段装进规格（hex 存色）。
    private func textSpec(text: String, anchor: CGPoint) -> ImageTextSpec {
        var spec = ImageTextSpec(text: text, anchorX: Double(anchor.x), anchorY: Double(anchor.y))
        spec.fontName = session.textFontFamily
        spec.weight = session.textWeight
        spec.fontSize = Double(session.fontSize)
        spec.colorHex = ImageEditorRaster.hexString(from: session.primaryCGColor)
        spec.alignment = session.textAlignment
        spec.lineSpacing = session.textLineSpacing
        spec.maxWidth = session.textMaxWidth
        spec.tracking = session.textTracking
        spec.vertical = session.textVertical
        spec.strokeWidth = Double(session.textStrokeWidth)
        spec.strokeColorHex = ImageEditorRaster.hexString(
            from: ImageEditorRaster.color(from: NSColor(session.textStrokeColor)))
        spec.shadow = session.textShadow
        spec.pathLayerID = session.textPathLayerID
        spec.pathStartAngle = session.textPathStartAngle
        spec.pathClockwise = session.textPathClockwise
        spec.pathOffset = session.textPathOffset
        spec.pathRadiusPadding = session.textPathRadiusPadding
        if session.textBackground {
            spec.backgroundHex = ImageEditorRaster.hexString(
                from: ImageEditorRaster.color(from: NSColor(session.textBackgroundColor)))
        }
        return spec
    }

    /// 点回文字层：规格载入会话（卡片与选项栏跟随），进入重编辑态。
    private func beginEditText(_ spec: ImageTextSpec, layerID: UUID) {
        editingTextID = layerID
        document.selectLayer(layerID)
        textEntry = spec.text
        textAnchor = spec.anchor
        session.textFontFamily = spec.fontName
        session.textWeight = spec.weight
        session.fontSize = CGFloat(spec.fontSize)
        if let c = ImageEditorRaster.color(from: spec.colorHex) {
            session.primaryColor = Color(nsColor: NSColor(cgColor: c) ?? .white)
        }
        session.textAlignment = spec.alignment
        session.textLineSpacing = spec.lineSpacing
        session.textMaxWidth = spec.maxWidth
        session.textTracking = spec.tracking
        session.textVertical = spec.vertical
        session.textPathLayerID = spec.pathLayerID
        session.textPathStartAngle = spec.pathStartAngle
        session.textPathClockwise = spec.pathClockwise
        session.textPathOffset = spec.pathOffset
        session.textPathRadiusPadding = spec.pathRadiusPadding
        session.textStrokeWidth = CGFloat(spec.strokeWidth)
        if let c = ImageEditorRaster.color(from: spec.strokeColorHex) {
            session.textStrokeColor = Color(nsColor: NSColor(cgColor: c) ?? .black)
        }
        session.textShadow = spec.shadow
        if let hex = spec.backgroundHex,
           let c = ImageEditorRaster.color(from: hex) {
            session.textBackground = true
            session.textBackgroundColor = Color(nsColor: NSColor(cgColor: c) ?? .black)
        } else {
            session.textBackground = false
        }
        showTextEntry = true
    }

    private func commitText() {
        defer {
            showTextEntry = false
            textAnchor = nil
            editingTextID = nil
            refocusCanvas()
        }
        let trimmed = textEntry.trimmingCharacters(in: .whitespacesAndNewlines)
        // 重编辑：空文本 = 删除该文字层；否则按当前样式重渲染（锚点保留原位）。
        if let id = editingTextID {
            guard trimmed.isEmpty == false else {
                document.selectLayer(id)
                document.deleteActiveLayer()
                return
            }
            let anchor = document.textSpec(of: id)?.anchor
                ?? textAnchor
                ?? CGPoint(x: 20, y: 20)
            _ = document.updateTextLayer(id, spec: textSpec(text: trimmed, anchor: anchor))
            return
        }
        // 新建：文字 = 自己的透明图层（烙进当前层的老行为废弃——不可再编辑）。
        guard let anchor = textAnchor, trimmed.isEmpty == false else { return }
        _ = document.addTextLayer(spec: textSpec(text: trimmed, anchor: anchor))
    }

    // MARK: - 裁剪（拖框 + 8 手柄 + 框内拖动 + 双击应用）

    private func downCrop(_ point: CGPoint) {
        let t = transform
        if let rect = cropRect {
            let canvasRect = t.canvasRect(fromBaseRect: rect)
            if Date().timeIntervalSince(lastCropClick) < 0.35,
               canvasRect.insetBy(dx: -6, dy: -6).contains(point) {
                applyCrop()
                return
            }
            if let handle = cropHandle(at: point, in: canvasRect) {
                cropDrag = CropDrag(handle: handle, startPoint: point,
                                    startRect: rect, createdNew: false)
                lastCropClick = Date()
                return
            }
        }
        if cropRect == nil, let existing = document.cropRect {
            cropRect = existing
            return
        }
        // 新建框：起点吸附到图像像素
        let start = clampToCanvas(t.basePixel(fromCanvas: point))
        cropRect = CGRect(origin: start, size: .zero)
        cropDrag = CropDrag(handle: .bottomRight, startPoint: point,
                            startRect: CGRect(origin: start, size: .zero),
                            createdNew: true)
        lastCropClick = Date()
    }

    private func dragCrop(_ point: CGPoint) {
        guard let drag = cropDrag else { return }
        let t = transform
        let current = clampToCanvas(t.basePixel(fromCanvas: point))
        let start = drag.startRect
        var rect: CGRect
        if drag.createdNew {
            rect = normalized(start.origin, current)
        } else if drag.handle == .inside {
            let startCanvas = t.basePixel(fromCanvas: drag.startPoint)
            let dx = current.x - startCanvas.x
            let dy = current.y - startCanvas.y
            rect = start.offsetBy(dx: dx, dy: dy)
            rect = clampRectInsideCanvas(rect)
        } else {
            var minX = start.minX, minY = start.minY
            var maxX = start.maxX, maxY = start.maxY
            switch drag.handle {
            case .topLeft: minX = current.x; minY = current.y
            case .topRight: maxX = current.x; minY = current.y
            case .bottomLeft: minX = current.x; maxY = current.y
            case .bottomRight: maxX = current.x; maxY = current.y
            case .top: minY = current.y
            case .bottom: maxY = current.y
            case .left: minX = current.x
            case .right: maxX = current.x
            case .inside: break
            }
            rect = CGRect(x: minX, y: minY, width: max(0, maxX - minX), height: max(0, maxY - minY))
        }
        rect = applyCropAspect(rect, createdNew: drag.createdNew)
        rect = clampRectInsideCanvas(rect)
        cropRect = CGRect(x: rect.minX.rounded(), y: rect.minY.rounded(),
                          width: rect.width.rounded(), height: rect.height.rounded())
    }

    private func upCrop() {
        cropDrag = nil
        if let rect = cropRect, rect.width < 4 || rect.height < 4 {
            cropRect = nil
        }
    }

    private func cropHandle(at point: CGPoint, in rect: CGRect) -> CropHandle? {
        let tol: CGFloat = 12
        let pts: [(CropHandle, CGPoint)] = [
            (.topLeft, CGPoint(x: rect.minX, y: rect.minY)),
            (.topRight, CGPoint(x: rect.maxX, y: rect.minY)),
            (.bottomLeft, CGPoint(x: rect.minX, y: rect.maxY)),
            (.bottomRight, CGPoint(x: rect.maxX, y: rect.maxY)),
            (.top, CGPoint(x: rect.midX, y: rect.minY)),
            (.bottom, CGPoint(x: rect.midX, y: rect.maxY)),
            (.left, CGPoint(x: rect.minX, y: rect.midY)),
            (.right, CGPoint(x: rect.maxX, y: rect.midY)),
        ]
        for (handle, p) in pts where abs(point.x - p.x) <= tol && abs(point.y - p.y) <= tol {
            return handle
        }
        if rect.contains(point) { return .inside }
        return nil
    }

    private func applyCropAspect(_ rect: CGRect, createdNew: Bool) -> CGRect {
        guard session.cropAspect > 0, rect.width > 1, rect.height > 1 else { return rect }
        var r = rect
        if createdNew {
            if r.width / session.cropAspect < r.height {
                r.size.height = r.width / session.cropAspect
            } else {
                r.size.width = r.height * session.cropAspect
            }
        } else {
            // 手柄调整：以宽为主锁比例
            r.size.height = r.width / session.cropAspect
        }
        return r
    }

    private func clampToCanvas(_ p: CGPoint) -> CGPoint {
        CGPoint(x: min(max(0, p.x), document.canvasSize.width),
                y: min(max(0, p.y), document.canvasSize.height))
    }

    private func clampRectInsideCanvas(_ rect: CGRect) -> CGRect {
        let bounds = CGRect(origin: .zero, size: document.canvasSize)
        var r = rect.intersection(bounds)
        if r.isNull { r = .zero }
        return r
    }

    /// 裁剪框 8 个手柄的画布坐标（绘制与命中判定共用一套位置）。
    private func cropHandlePoints(_ rect: CGRect) -> [(point: CGPoint, size: CGFloat)] {
        let corner: CGFloat = 10
        let edge: CGFloat = 8
        return [
            (CGPoint(x: rect.minX, y: rect.minY), corner),
            (CGPoint(x: rect.maxX, y: rect.minY), corner),
            (CGPoint(x: rect.minX, y: rect.maxY), corner),
            (CGPoint(x: rect.maxX, y: rect.maxY), corner),
            (CGPoint(x: rect.midX, y: rect.minY), edge),
            (CGPoint(x: rect.midX, y: rect.maxY), edge),
            (CGPoint(x: rect.minX, y: rect.midY), edge),
            (CGPoint(x: rect.maxX, y: rect.midY), edge),
        ]
    }
    private func applyCrop() {
        guard let rect = cropRect else { return }
        let angle = cropAngle
        guard abs(angle) > 0.01 else {
            // 非破坏裁剪（v0.9.22 ⑥-1）：只设文档级 cropRect，位图/画布不动；
            // 覆盖层保留，导出按裁剪尺寸走。要真正裁掉画布用检查器的「应用裁剪」。
            document.setCrop(rect)
            document.recordReplay(action: "setcrop",
                                  params: ["rect": [Double(rect.minX), Double(rect.minY),
                                                    Double(rect.width), Double(rect.height)]])
            cropAngle = 0
            session.flash(String(localized: "Crop set — exports use this frame"))
            syncContainer(canvas.containerSize)
            return
        }
        // 拉直会临时多占一份位图：大图先过护栏（无人值守路径不会走到这里）。
        let pixels = Int(document.canvasSize.width * document.canvasSize.height)
        Task { @MainActor in
            guard await LargeImageGuard.allowsCanvas(pixels: pixels) else { return }
            guard document.straightenAndCrop(degrees: angle, to: rect) else { return }
            document.recordReplay(action: "crop",
                                  params: ["rect": [Double(rect.minX), Double(rect.minY),
                                                    Double(rect.width), Double(rect.height)],
                                           "angle": angle])
            cropRect = nil
            cropAngle = 0
            session.tool = .move
            session.flash(String(localized: "Cropped"))
            syncContainer(canvas.containerSize)
        }
    }

    /// ⇧ = 加选，⌥ = 减选，⇧⌥ = 交叉。
    private func selectionCombine(from flags: NSEvent.ModifierFlags)
        -> ImageEditorRaster.SelectionCombine {
        let shift = flags.contains(.shift)
        let option = flags.contains(.option)
        if shift && option { return .intersect }
        if shift { return .add }
        if option { return .subtract }
        return .replace
    }

    /// 文字输入结束/取消后把第一响应者还给画布，单键快捷键立即可用。
    private func refocusCanvas() {
        guard let view = ImageEventCatcher.EventView.active else { return }
        view.window?.makeFirstResponder(view)
    }

    // MARK: - 工具函数

    private func normalized(_ a: CGPoint, _ b: CGPoint) -> CGRect {
        CGRect(x: min(a.x, b.x), y: min(a.y, b.y),
               width: abs(b.x - a.x), height: abs(b.y - a.y))
    }
}
