import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// ImagePro 编辑器主界面（v0.8.46 重写）：顶栏 / 工具选项 / 工具轨 / 画布 /
/// 检查器（图层·历史·调整）/ 状态栏。所有编辑动作走 ImageEditorDocument。
struct ImageEditorView: View {
    var onBack: () -> Void

    @StateObject private var session: ImageEditorSession
    @ObservedObject private var document: ImageEditorDocument
    /// 可同屏堆叠的检查器（v0.8.87 件 11）：同一列竖向分屏，顺序=打开顺序。
    @State private var inspectors: [Inspector] = []
    @State private var exportFormat = "png"
    /// 导出选项（v0.8.54 批 7）：质量与缩放，随导出面板调整。
    @AppStorage("imagePro.exportQuality", store: AppPrefs.defaults) private var exportQuality: Double = 0.92
    @AppStorage("imagePro.exportScale", store: AppPrefs.defaults) private var exportScale: Double = 1
    /// 色彩/位深/DPI（v0.8.85 批 1）：preserve 跟随文档；0 = 跟随。
    @AppStorage("imagePro.exportProfile", store: AppPrefs.defaults) private var exportProfile = "preserve"
    @AppStorage("imagePro.exportDepth", store: AppPrefs.defaults) private var exportDepth = 0
    @AppStorage("imagePro.exportDPI", store: AppPrefs.defaults) private var exportDPI = 0.0
    @AppStorage("imagePro.exportSharpen", store: AppPrefs.defaults) private var outputSharpen = 0.0
    /// 检查器宽度（v0.8.86 批 3 件 11）：可拖宽并记忆（220–480）。
    @AppStorage("imagePro.inspectorWidth", store: AppPrefs.defaults) private var inspectorWidth = 272.0
    /// 专业功能首启提示（v0.8.87 可发现性）：只弹一次，用户点掉即记住。
    @AppStorage("imagePro.didShowProTipV1", store: AppPrefs.defaults) private var didShowProTip = false
    @State private var inspectorDragStart: Double?
    @State private var showExportSheet = false
    /// 逐帧动画导出弹层（v0.9.21 ⑥-1）。
    @State private var showFrameAnimationSheet = false
    /// 帧序列编辑弹层（v0.9.26 ⑥-1）。
    @State private var showFrameSequenceSheet = false
    @State private var showStackSheet = false
    @State private var showAlphaTrim = false
    @State private var showPrintSheet = false
    @State private var showAI = false
    @State private var showTextStyle = false
    @ObservedObject private var textPresets = ImageTextPresetStore.shared
    @State private var showSaveTextPreset = false
    @State private var textPresetName = ""
    @ObservedObject private var brushPresets = ImageBrushPresetStore.shared
    @ObservedObject private var templateStore = ImageTemplateStore.shared
    @State private var showSaveBrushPreset = false
    @State private var brushPresetName = ""
    @State private var brushPresetToDelete: ImageBrushPreset?
    @State private var showDeleteBrushPreset = false
    @State private var showCanvasSize = false
    @State private var showBatchEXIFSheet = false
    @State private var showProjectAuditSheet = false
    @State private var showSourceRelinkSheet = false
    @State private var showPresetLibrary = false
    @State private var showTemplateLibrary = false
    @State private var exportReportContext: ImageExportReportContext?
    @State private var showImageSize = false
    @State private var sizeWidth = ""
    @State private var sizeHeight = ""
    @State private var pendingTemplate: ImageEditorTemplate?
    @State private var pendingCustomTemplate: ImageTemplateCore.Template?
    @State private var showDiscardAlert = false
    @State private var aiPrompt = ""
    @Environment(\.appAccent) private var appAccent

    enum Inspector: String, CaseIterable {
        case layers, history, adjustments, histogram, refine
        var symbol: String {
            switch self {
            case .layers: return "square.3.layers.3d"
            case .history: return "clock.arrow.circlepath"
            case .adjustments: return "slider.horizontal.3"
            case .histogram: return "chart.bar"
            case .refine: return "wand.and.rays"
            }
        }
        var title: String {
            switch self {
            case .layers: return String(localized: "Layers")
            case .history: return String(localized: "History")
            case .adjustments: return String(localized: "Adjustments")
            case .histogram: return String(localized: "Histogram")
            case .refine: return String(localized: "Refine Selection")
            }
        }
    }

    /// 会话由路由层创建并挂在 tab 上（跨标签切换存活），视图只接现成的。
    init(session: ImageEditorSession, onBack: @escaping () -> Void) {
        self.onBack = onBack
        _session = StateObject(wrappedValue: session)
        _document = ObservedObject(wrappedValue: session.document)
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Divider()
            toolOptionsBar
            if !didShowProTip {
                proTipBar
            }
            Divider()
            HStack(spacing: 0) {
                toolRail
                Divider()
                ImageCanvasView(session: session)
                if inspectors.isEmpty == false {
                    // 拖宽手柄（v0.8.86 批 3）：可见分隔条 + 6pt 命中区。
                    Rectangle()
                        .fill(Color(nsColor: .separatorColor))
                        .frame(width: 1)
                        .overlay(
                            Rectangle().fill(.clear).frame(width: 7)
                                .contentShape(Rectangle())
                                .onHover { inside in
                                    if inside { NSCursor.resizeLeftRight.push() }
                                    else { NSCursor.pop() }
                                }
                                .gesture(
                                    DragGesture()
                                        .onChanged { value in
                                            if inspectorDragStart == nil {
                                                inspectorDragStart = inspectorWidth
                                            }
                                            let start = inspectorDragStart ?? inspectorWidth
                                            inspectorWidth = min(480, max(220,
                                                start - value.translation.width))
                                        }
                                        .onEnded { _ in inspectorDragStart = nil }
                                )
                        )
                        .padding(.trailing, 2)
                    VStack(spacing: 0) {
                        ForEach(Array(inspectors.enumerated()), id: \.element) { index, kind in
                            if index > 0 { Divider() }
                            inspectorView(kind)
                                .frame(maxHeight: .infinity)
                        }
                    }
                    .frame(width: CGFloat(inspectorWidth))
                }
            }
            Divider()
            ImageEditorFilmstrip(session: session)
            statusBar
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .sheet(isPresented: $showPrintSheet) {
            ImagePrintSheet(session: session)
        }
        .sheet(isPresented: $showBatchEXIFSheet) {
            ImageBatchEXIFSheet()
        }
        .sheet(isPresented: $showProjectAuditSheet) {
            ImageProjectAuditSheet(
                initialPath: session.projectURL?.path ?? session.fileURL?.path ?? "",
                onClose: { showProjectAuditSheet = false },
                onSourceRelink: { showProjectAuditSheet = false; showSourceRelinkSheet = true })
        }
        .sheet(isPresented: $showSourceRelinkSheet) {
            ImageSourceRelinkSheet(session: session)
        }
        .sheet(isPresented: $showPresetLibrary) {
            ImagePresetLibrarySheet()
        }
        .sheet(isPresented: $showTemplateLibrary) {
            ImageTemplateLibrarySheet(session: session)
        }
        .sheet(isPresented: $showCanvasSize) {
            sizeSheet(title: String(localized: "Canvas Size")) {
                session.document.resizeCanvas(to: CGSize(width: CGFloat(Int(sizeWidth) ?? 0),
                                                          height: CGFloat(Int(sizeHeight) ?? 0)))
            }
        }
        .sheet(isPresented: $showImageSize) {
            sizeSheet(title: String(localized: "Image Size (px)")) {
                session.document.resize(to: CGSize(width: CGFloat(Int(sizeWidth) ?? 0),
                                                    height: CGFloat(Int(sizeHeight) ?? 0)))
            }
        }
        .sheet(isPresented: $showAlphaTrim) {
            ImageAlphaTrimSheet(store: session.alphaTrim)
        }
        .sheet(item: $exportReportContext) { context in
            ImageExportReportSheet(context: context, onReveal: {
                if let url = context.outputURL {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                }
            })
        }
        .alert(String(localized: "Discard unsaved changes?"), isPresented: $showDiscardAlert) {
            Button(String(localized: "Cancel"), role: .cancel) {
                pendingTemplate = nil
                pendingCustomTemplate = nil
            }
            Button(String(localized: "Discard"), role: .destructive) {
                if let template = pendingTemplate { newDocument(template) }
                if let custom = pendingCustomTemplate { applyCustomTemplate(custom) }
                pendingTemplate = nil
                pendingCustomTemplate = nil
            }
        }
        .alert(String(localized: "Save Text Preset"), isPresented: $showSaveTextPreset) {
            TextField(String(localized: "Name"), text: $textPresetName)
            Button(String(localized: "Cancel"), role: .cancel) {}
            Button(String(localized: "Save")) {
                textPresets.save(name: textPresetName, from: session.textStyleSpec())
            }
            .disabled(textPresetName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } message: {
            Text(String(localized: "Stores font, size, color, spacing, stroke, shadow, background, alignment and box settings. Text content and position are not included."))
        }
        .alert(String(localized: "Save Brush Preset"), isPresented: $showSaveBrushPreset) {
            TextField(String(localized: "Name"), text: $brushPresetName)
            Button(String(localized: "Cancel"), role: .cancel) {}
            Button(String(localized: "Save")) {
                switch brushPresets.save(name: brushPresetName,
                                         settings: session.brushSettings) {
                case .saved:
                    break
                case .emptyName:
                    session.flash(String(localized: "Brush preset name cannot be empty"))
                case .reservedName:
                    session.flash(String(localized: "That name is used by a built-in brush"))
                case .limitReached:
                    session.flash(String(localized: "Brush preset limit reached"))
                }
            }
            .disabled(brushPresetName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } message: {
            Text(String(localized: "Stores size, opacity, hardness, spacing, flow, roundness, angle, smoothing and pressure settings. Tool, color and layer are not included."))
        }
        .confirmationDialog(Text(String(localized: "Delete Brush Preset?")),
                            isPresented: $showDeleteBrushPreset,
                            presenting: brushPresetToDelete) { preset in
            Button(String(localized: "Delete"), role: .destructive) {
                brushPresets.delete(id: preset.id)
            }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: { preset in
            Text(preset.name)
        }
        .onAppear { session.activate() }
        .onDisappear { session.removeKeyMonitor() }
        .onChange(of: document.revision) { _, _ in
            session.scheduleDraftSave()
        }
        .onAppear {
            if inspectors.isEmpty { inspectors = [.layers] }
        }
    }

    // MARK: - 顶栏

    private var topBar: some View {
        HStack(spacing: 10) {
            Button {
                onBack()
            } label: {
                Label(String(localized: "Back to Page"), systemImage: "chevron.left")
                    .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.plain)
            .foregroundStyle(appAccent)

            Text(session.displayName)
                .font(.system(size: 11.5, weight: .medium))
                .lineLimit(1)
                .truncationMode(.middle)

            if session.document.isDirty {
                Circle().fill(Color.orange).frame(width: 6, height: 6)
                    .help(String(localized: "Unsaved changes"))
            }

            Text(verbatim: "\(Int(session.canvasSize.width)) × \(Int(session.canvasSize.height))")
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(.tertiary)

            Spacer(minLength: 8)

            // 撤销 / 重做
            iconButton("arrow.uturn.backward", help: String(localized: "Undo (⌘Z)")) {
                session.document.undo()
            }
            .disabled(session.document.historyTitles.isEmpty)
            .keyboardShortcut("z", modifiers: .command)

            iconButton("arrow.uturn.forward", help: String(localized: "Redo (⌘⇧Z)")) {
                session.document.redo()
            }
            .disabled(session.document.redoCount == 0)
            .keyboardShortcut("z", modifiers: [.command, .shift])

            // 粘贴为图层（v0.9.7 件 ⑥-1）：剪贴板图片 → 新图层，fit 居中、不放大。
            iconButton("doc.on.clipboard", help: String(localized: "Paste Image as Layer (⌘V)")) {
                session.pasteImageFromClipboard()
            }
            .keyboardShortcut("v", modifiers: .command)

            Divider().frame(height: 16)

            // 缩放
            zoomGroup

            Divider().frame(height: 16)

            iconButton("square.3.layers.3d", help: String(localized: "Layers")) {
                toggleInspector(.layers)
            }
            .foregroundStyle(inspectors.contains(.layers) ? AnyShapeStyle(appAccent) : AnyShapeStyle(.secondary))
            iconButton("clock.arrow.circlepath", help: String(localized: "History")) {
                toggleInspector(.history)
            }
            .foregroundStyle(inspectors.contains(.history) ? AnyShapeStyle(appAccent) : AnyShapeStyle(.secondary))
            iconButton("slider.horizontal.3", help: String(localized: "Adjustments")) {
                toggleInspector(.adjustments)
            }
            .foregroundStyle(inspectors.contains(.adjustments) ? AnyShapeStyle(appAccent) : AnyShapeStyle(.secondary))
            iconButton("chart.bar", help: String(localized: "Histogram")) {
                toggleInspector(.histogram)
            }
            .foregroundStyle(inspectors.contains(.histogram) ? AnyShapeStyle(appAccent) : AnyShapeStyle(.secondary))
            iconButton("wand.and.rays", help: String(localized: "Refine Selection")) {
                if session.isRefineActive == false { session.beginRefine() }
                toggleInspector(.refine)
            }
            .foregroundStyle(inspectors.contains(.refine) ? AnyShapeStyle(appAccent) : AnyShapeStyle(.secondary))

            Divider().frame(height: 16)

            Button {
                showAI.toggle()
            } label: {
                Image(systemName: "sparkles")
                    .font(.system(size: 12, weight: .medium))
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .foregroundStyle(appAccent)
            .help(String(localized: "Ask AI"))
            .popover(isPresented: $showAI, arrowEdge: .bottom) {
                aiPopover
            }

            Menu {
                Section(String(localized: "New Document")) {
                    ForEach(ImageEditorTemplate.all) { template in
                        Button(template.name) {
                            if session.document.isDirty {
                                pendingCustomTemplate = nil
                                pendingTemplate = template
                                showDiscardAlert = true
                            } else {
                                newDocument(template)
                            }
                        }
                    }
                }
                Section(String(localized: "Custom Templates")) {
                    if templateStore.templates.isEmpty {
                        Text(String(localized: "No templates yet."))
                    } else {
                        ForEach(templateStore.templates) { template in
                            Button {
                                if session.document.isDirty {
                                    pendingTemplate = nil
                                    pendingCustomTemplate = template
                                    showDiscardAlert = true
                                } else {
                                    applyCustomTemplate(template)
                                }
                            } label: {
                                Text(verbatim: "\(template.name) (\(template.width)×\(template.height))")
                            }
                        }
                    }
                    Button(String(localized: "Save Current as Template…")) {
                        showTemplateLibrary = true
                    }
                        .accessibilityIdentifier("image.templates.saveCurrent")
                    Button(String(localized: "Manage Templates…")) {
                        showTemplateLibrary = true
                    }
                        .accessibilityIdentifier("image.templates.manage")
                }
                Section(String(localized: "Canvas Size")) {
                    ForEach(ImageEditorTemplate.all) { template in
                        Button(template.name) {
                            session.document.resizeCanvas(to: template.size)
                        }
                    }
                    ForEach(templateStore.templates) { template in
                        Button {
                            let size = CGSize(width: CGFloat(template.width), height: CGFloat(template.height))
                            let pixels = template.width * template.height
                            Task { @MainActor in
                                guard await LargeImageGuard.allowsCanvas(pixels: pixels) else {
                                    return
                                }
                                session.document.resizeCanvas(to: size)
                            }
                        } label: {
                            Text(verbatim: "\(template.name) (\(template.width)×\(template.height))")
                        }
                    }
                    Button(String(localized: "Custom Canvas Size…")) {
                        sizeWidth = "\(Int(session.canvasSize.width))"
                        sizeHeight = "\(Int(session.canvasSize.height))"
                        showCanvasSize = true
                    }
                }
                Button(String(localized: "Place Image…")) { placeImageFromPanel() }
                Button(String(localized: "Frame from Video…")) { frameFromVideo() }
                Button(String(localized: "Remove Background")) {
                    Task { @MainActor in
                        let result = await ImageEditorCommands.apply(
                            ["action": "cutout", "mode": "erase"],
                            session: session)
                        if let error = result["error"] as? String {
                            session.flash(error)
                        } else {
                            session.flash(String(localized: "Background removed"))
                        }
                    }
                }
                Button(String(localized: "Auto Enhance")) {
                    Task { @MainActor in
                        let result = await ImageEditorCommands.apply(
                            ["action": "enhance", "op": "auto"],
                            session: session)
                        if let error = result["error"] as? String {
                            session.flash(error)
                        } else {
                            session.flash(String(localized: "Auto enhance applied"))
                        }
                    }
                }
                Button(String(localized: "Select and Mask…")) {
                    if session.isRefineActive == false { session.beginRefine() }
                    if inspectors.contains(.refine) == false { inspectors.append(.refine) }
                }
                Divider()
                Button(String(localized: "Print…")) { showPrintSheet = true }
                Menu(String(localized: "Workspace")) {
                    // 预设即"同屏组合"（v0.8.87）：一次开两栏，比单面板实用。
                    Button(String(localized: "Retouch")) {
                        inspectors = [.adjustments, .histogram]
                    }
                    Button(String(localized: "Design")) {
                        inspectors = [.layers, .adjustments]
                    }
                    Button(String(localized: "Inspect")) {
                        inspectors = [.history, .histogram]
                    }
                }
                Menu(String(localized: "Portrait")) {
                    Button(String(localized: "Red Eye")) { runPortrait(op: "redeye") }
                    Button(String(localized: "Even Skin Tone")) { runPortrait(op: "facebalance") }
                    Button(String(localized: "Smooth Skin")) { runPortrait(op: "smooth") }
                    Button(String(localized: "Whiten Teeth")) { runPortrait(op: "teeth") }
                }
                Divider()
                Button(String(localized: "Upscale 2×")) { runEnhance(op: "upscale") }
                Button(String(localized: "Enhance Document")) { runEnhance(op: "document") }
                Button(String(localized: "Content Fill (Selection)")) {
                    Task { @MainActor in
                        let result = await ImageEditorCommands.apply(
                            ["action": "contentfill"],
                            session: session)
                        if let error = result["error"] as? String {
                            session.flash(error)
                        } else {
                            session.flash(String(localized: "Content filled"))
                        }
                    }
                }
                .disabled(session.document.selection.isEmpty)
                Divider()
                Button(String(localized: "Export Actions…")) { exportActionsFromPanel() }
                Button(String(localized: "Replay Actions on Folder…")) { replayActionsFromPanel() }
                Button(String(localized: "Batch EXIF / Privacy…")) { showBatchEXIFSheet = true }
                Button(String(localized: "Project Health…")) { showProjectAuditSheet = true }
                    .accessibilityIdentifier("image.project.health")
                Button(String(localized: "Preset Library…")) { showPresetLibrary = true }
                    .accessibilityIdentifier("image.presetLibrary")
                Button(String(localized: "Save Project…")) { saveProjectFromPanel() }
                Button(String(localized: "Open Project…")) { openProjectFromPanel() }
                Toggle(String(localized: "Show Grid"), isOn: $session.showGrid)
                Toggle(String(localized: "Center Guides"), isOn: $session.showCenterGuides)
                Toggle(String(localized: "Snapping"), isOn: $session.snapping)
                Button(String(localized: "Image Size…")) {
                    sizeWidth = "\(Int(session.canvasSize.width))"
                    sizeHeight = "\(Int(session.canvasSize.height))"
                    showImageSize = true
                }
                Divider()
                Button(String(localized: "Trim Transparent Edges…")) { showAlphaTrim = true }
                    .accessibilityIdentifier("image.trim.open")
                Button(String(localized: "Align & Stack…")) { showStackSheet = true }
                    .disabled(session.document.layers.filter {
                        session.document.selectedLayerIDs.contains($0.id) && !$0.isAdjustment
                    }.count < 2)
                Divider()
                Button(String(localized: "Revert All")) {
                    if session.document.restoreOriginal() {
                        session.canvas.updateContent(
                            display: session.document.canvasSize,
                            base: session.document.canvasSize, ops: [])
                        session.canvas.recomputeFit()
                        session.flash(String(localized: "Restored to original"))
                    }
                }
                .disabled(!session.document.hasEdits)
            } label: {
                Image(systemName: "aspectratio")
                    .font(.system(size: 12, weight: .medium))
                    .frame(width: 24, height: 24)
            }
            .menuIndicator(.hidden)
            .buttonStyle(.plain)
            .help(String(localized: "Canvas"))

            iconButton("square.and.arrow.down", help: String(localized: "Save (⌘S)")) {
                session.saveInPlace()
            }
            .keyboardShortcut("s", modifiers: .command)

            Menu {
                Button(String(localized: "Export as PNG…")) { export(as: "png") }
                Button(String(localized: "Export as JPEG…")) { export(as: "jpg") }
                Button(String(localized: "Export as WebP…")) { export(as: "webp") }
                Button(String(localized: "Export as HEIF…")) { export(as: "heic") }
                Button(String(localized: "Export as TIFF…")) { export(as: "tiff") }
                Button(String(localized: "Export as PSD…")) { export(as: "psd") }
                Button(String(localized: "Export as OpenRaster…")) { export(as: "ora") }
                    .accessibilityIdentifier("image-export-ora")
                Button(String(localized: "Export Frame Animation…")) { showFrameAnimationSheet = true }
                Button(String(localized: "Edit Frame Sequence…")) { showFrameSequenceSheet = true }
                    .disabled(session.document.frameSequence == nil)
                    .accessibilityIdentifier("image.export.frames")
                Divider()
                Button(String(localized: "Export and Add to VideoPro")) { exportToVideoPro() }
                Divider()
                Button(String(localized: "Export Options…")) { showExportSheet = true }
            } label: {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 12, weight: .medium))
                    .frame(width: 24, height: 24)
            }
            .menuIndicator(.hidden)
            .buttonStyle(.plain)
            .help(String(localized: "Export"))
            .sheet(isPresented: $showFrameSequenceSheet) {
                ImageFrameSequenceSheet(document: session.document) {
                    showFrameSequenceSheet = false
                }
            }
            .sheet(isPresented: $showFrameAnimationSheet) {
                FrameAnimationSheet(
                    visibleLayers: session.document.frameSequence?.count
                        ?? session.document.layers.filter(\.isVisible).count,
                    suggestedDuration: session.document.suggestedFrameAnimationDuration,
                    sourceDelays: session.document.frameDelays,
                    onCancel: { showFrameAnimationSheet = false },
                    onExport: { format, order, duration, loop, useSourceTiming in
                        showFrameAnimationSheet = false
                        exportFrameAnimation(format: format, order: order,
                                             frameDuration: duration, loop: loop,
                                             frameDelays: useSourceTiming
                                                ? session.document.frameDelays : nil)
                    })
            }
            .sheet(isPresented: $showStackSheet) {
                LayerStackSheet(
                    selectedCount: session.document.layers.filter {
                        session.document.selectedLayerIDs.contains($0.id) && !$0.isAdjustment
                    }.count,
                    onCancel: { showStackSheet = false },
                    onStack: { mode, align, transform in
                        showStackSheet = false
                        Task { @MainActor in
                            let result = await ImageEditorCommands.apply(
                                ["action": "layer", "op": "stack",
                                 "mode": mode.rawValue, "align": align,
                                 "transform": transform],
                                session: session)
                            if let error = result["error"] as? String {
                                session.flash(error)
                            } else {
                                session.flash(String(localized: "Aligned and stacked layers"))
                            }
                        }
                    })
            }
            .popover(isPresented: $showExportSheet, arrowEdge: .bottom) {
                ImageExportOptionsSheet(format: $exportFormat, quality: $exportQuality,
                                        scale: $exportScale, profile: $exportProfile,
                                        depth: $exportDepth, dpi: $exportDPI,
                                        sharpen: $outputSharpen) { format in
                    export(as: format)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }

    private var zoomGroup: some View {
        HStack(spacing: 4) {
            iconButton("minus.magnifyingglass", help: String(localized: "Zoom Out (⌘-)")) {
                session.canvas.zoomFromCenter(by: 1 / 1.25)
            }
            .keyboardShortcut("-", modifiers: .command)
            Button {
                session.canvas.zoom(to: 1,
                                    anchor: CGPoint(x: session.canvas.containerSize.width / 2,
                                                    y: session.canvas.containerSize.height / 2))
            } label: {
                Text(verbatim: "\(Int((session.canvas.zoom * 100).rounded()))%")
                    .font(.system(size: 10, design: .monospaced))
                    .frame(minWidth: 40)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help(String(localized: "Actual Pixels (⌘1)"))
            .keyboardShortcut("1", modifiers: .command)
            iconButton("plus.magnifyingglass", help: String(localized: "Zoom In (⌘=)")) {
                session.canvas.zoomFromCenter(by: 1.25)
            }
            .keyboardShortcut("=", modifiers: .command)
            iconButton("arrow.down.right.and.arrow.up.left",
                       help: String(localized: "Fit (⌘0)")) {
                session.canvas.fit()
            }
            .keyboardShortcut("0", modifiers: .command)
        }
    }

    /// AI 入口：把自然语言交给当前 Agent 会话，由它调用 editImage 命令。
    private var aiPopover: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(String(localized: "Ask AI to edit this image"))
                .font(.system(size: 11, weight: .semibold))
            TextField(String(localized: "e.g. remove the background, brighten, crop to 1:1"),
                      text: $aiPrompt)
                .textFieldStyle(.roundedBorder)
                .frame(width: 330)
                .onSubmit(sendAIPrompt)
            // 引导工作流（迭代 18b）：一键把预设诉求交给 Agent。两行排布
            // 避免 330pt 弹窗里横向溢出。
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    ForEach(["Crop to 1:1", "Brighten", "Black & White"], id: \.self) { item in
                        chip(item)
                    }
                    Spacer()
                    Button(String(localized: "Send")) { sendAIPrompt() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(aiPrompt.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                HStack(spacing: 6) {
                    ForEach(["Add text", "Remove background", "Make a YouTube cover"], id: \.self) { item in
                        chip(item)
                    }
                    Spacer()
                }
            }
        }
        .padding(12)
    }

    private func chip(_ item: String) -> some View {
        Button(item) {
            aiPrompt = item
            sendAIPrompt()
        }
        .font(.system(size: 10))
        .buttonStyle(.bordered)
        .controlSize(.mini)
    }

    private func sendAIPrompt() {
        let prompt = aiPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else { return }
        guard let target = AgentScheduler.shared.deliveryTarget else {
            session.flash(String(localized: "Open the Agent panel first"))
            return
        }
        let context = """
        当前打开的图片编辑器：\(session.fileURL?.path ?? "未命名文档")（\(Int(session.canvasSize.width))×\(Int(session.canvasSize.height)) 像素）。        请按我的要求编辑：\(prompt)。使用 editImage 工具执行，坐标一律用图片像素，完成后简要说明改了什么。
        """
        target.sendMessage(context)
        aiPrompt = ""
        showAI = false
        session.flash(String(localized: "Sent to Agent"))
    }

    // MARK: - 工具轨

    private var toolRail: some View {
        VStack(spacing: 4) {
            ForEach(ImageEditorTool.allCases, id: \.rawValue) { tool in
                Button {
                    session.tool = tool
                } label: {
                    Image(systemName: tool.symbol)
                        .font(.system(size: 13, weight: .medium))
                        .frame(width: 28, height: 28)
                        .background(RoundedRectangle(cornerRadius: 6)
                            .fill(session.tool == tool
                                  ? AnyShapeStyle(appAccent.opacity(0.18))
                                  : AnyShapeStyle(Color.clear)))
                }
                .buttonStyle(.plain)
                .foregroundStyle(session.tool == tool
                                 ? AnyShapeStyle(appAccent) : AnyShapeStyle(.primary))
                .help("\(tool.localizedTitle)\(tool.hotKey.map { " (\($0.uppercased()))" } ?? "")")
            }
            Spacer()
        }
        .padding(.vertical, 8)
        .frame(width: 44)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.4))
    }

    // MARK: - 工具选项

    private var toolOptionsBar: some View {
        HStack(spacing: 14) {
            Label(session.tool.localizedTitle, systemImage: session.tool.symbol)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.secondary)
            ColorPicker("", selection: $session.primaryColor, supportsOpacity: false)
                .labelsHidden()
                .frame(width: 34, height: 20)
                .help(String(localized: "Foreground Color"))
            Divider().frame(height: 14)
            Group {
                switch session.tool {
                case .brush, .eraser:
                    // 画笔预设（v0.8.85 批 3 / v0.9.9 件 ⑥-1）：内置只读 +
                    // 用户保存的整组画笔参数。
                    Menu {
                        Section(header: Text(String(localized: "Built-in"))) {
                            ForEach(ImageBrushSettings.presets) { preset in
                                Button(preset.localizedName) {
                                    session.applyBrushPreset(preset)
                                }
                            }
                        }
                        if !brushPresets.presets.isEmpty {
                            Section(header: Text(String(localized: "My Brushes"))) {
                                ForEach(brushPresets.presets) { preset in
                                    Menu(preset.name) {
                                        Button(String(localized: "Apply")) {
                                            session.applyBrushSettings(preset.settings)
                                        }
                                        Button(String(localized: "Delete"),
                                               role: .destructive) {
                                            brushPresetToDelete = preset
                                            showDeleteBrushPreset = true
                                        }
                                    }
                                }
                            }
                        }
                        Divider()
                        Button(String(localized: "Save Current Brush…")) {
                            brushPresetName = String(
                                format: String(localized: "Brush %lld"),
                                Int64(brushPresets.presets.count + 1))
                            showSaveBrushPreset = true
                        }
                    } label: {
                        Label(String(localized: "Brush Preset"), systemImage: "paintbrush.pointed")
                            .font(.system(size: 10.5))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .controlSize(.small)
                    optionSlider(String(localized: "Size"), value: $session.brushSize,
                                 range: 1...300, width: 110)
                    optionSlider(String(localized: "Opacity"),
                                 value: Binding(get: { CGFloat(session.brushOpacity) },
                                                set: { session.brushOpacity = Double($0) }),
                                 range: 0.02...1, width: 90)
                    optionSlider(String(localized: "Hardness"),
                                 value: Binding(get: { CGFloat(session.brushHardness) },
                                                set: { session.brushHardness = Double($0) }),
                                 range: 0...1, width: 90)
                    optionSlider(String(localized: "Spacing"),
                                 value: Binding(get: { CGFloat(session.brushSpacing) },
                                                set: { session.brushSpacing = Double($0) }),
                                 range: 0.05...2, width: 80)
                    optionSlider(String(localized: "Flow"),
                                 value: Binding(get: { CGFloat(session.brushFlow) },
                                                set: { session.brushFlow = Double($0) }),
                                 range: 0.05...1, width: 80)
                    optionSlider(String(localized: "Smoothing"),
                                 value: Binding(get: { CGFloat(session.brushSmoothing) },
                                                set: { session.brushSmoothing = Double($0) }),
                                 range: 0...100, width: 80)
                case .marquee:
                    Toggle(String(localized: "Ellipse"), isOn: $session.marqueeEllipse)
                        .toggleStyle(.checkbox)
                        .font(.system(size: 11))
                    optionSlider(String(localized: "Feather"),
                                 value: Binding(get: { CGFloat(session.selectionFeather) },
                                                set: { session.selectionFeather = Double($0) }),
                                 range: 0...0.3, width: 90)
                case .wand:
                    optionSlider(String(localized: "Tolerance"),
                                 value: Binding(get: { CGFloat(session.wandTolerance) },
                                                set: { session.wandTolerance = Double($0) }),
                                 range: 1...120, width: 110)
                    optionSlider(String(localized: "Feather"),
                                 value: Binding(get: { CGFloat(session.selectionFeather) },
                                                set: { session.selectionFeather = Double($0) }),
                                 range: 0...0.3, width: 90)
                case .retouch:
                    Picker("", selection: $session.retouchMode) {
                        ForEach(ImageRetouchMode.allCases, id: \.rawValue) { mode in
                            Text(mode.localizedTitle).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                    .frame(width: 130)
                    optionSlider(String(localized: "Size"), value: $session.brushSize,
                                 range: 2...300, width: 100)
                    optionSlider(String(localized: "Strength"),
                                 value: Binding(get: { CGFloat(session.retouchStrength) },
                                                set: { session.retouchStrength = Double($0) }),
                                 range: 0.05...1, width: 90)
                    if [.clone, .heal].contains(session.retouchMode) {
                        Text(String(localized: "⌥ click to sample"))
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                    }
                case .liquify:
                    Picker("", selection: $session.liquifyMode) {
                        ForEach(ImageLiquifyMode.allCases, id: \.rawValue) { mode in
                            Text(mode.localizedTitle).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 190)
                    optionSlider(String(localized: "Size"), value: $session.brushSize,
                                 range: 4...400, width: 100)
                    Text(String(localized: "Drag to warp pixels"))
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                case .gradient:
                    Toggle(String(localized: "Radial"), isOn: $session.gradientRadial)
                        .toggleStyle(.checkbox)
                        .font(.system(size: 11))
                    ColorPicker("", selection: $session.secondaryColor, supportsOpacity: false)
                        .labelsHidden()
                        .frame(width: 30)
                        .help(String(localized: "End Color"))
                    Text(String(localized: "Drag across the canvas"))
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                case .shape:
                    Picker("", selection: $session.shape) {
                        ForEach(ImageEditorShape.allCases, id: \.rawValue) { shape in
                            Text(shape.localizedTitle).tag(shape)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 220)
                    optionSlider(String(localized: "Width"), value: $session.lineWidth,
                                 range: 1...40, width: 90)
                    Toggle(String(localized: "Fill"), isOn: $session.fillShapes)
                        .toggleStyle(.checkbox)
                        .font(.system(size: 11))
                    Toggle(String(localized: "Dashed"), isOn: $session.dashedStroke)
                        .toggleStyle(.checkbox)
                        .font(.system(size: 11))
                    if session.shape == .rectangle {
                        optionSlider(String(localized: "Corner Radius"),
                                     value: $session.cornerRadius, range: 0...80, width: 80)
                    }
                case .text:
                    textOptions
                case .crop:
                    Text(String(localized: "Aspect"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    ForEach([("Free", CGFloat(0)), ("1:1", 1), ("4:3", 4.0 / 3.0),
                             ("16:9", 16.0 / 9.0)], id: \.0) { label, ratio in
                        Button(label) { session.cropAspect = ratio }
                            .font(.system(size: 10))
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                            .tint(session.cropAspect == ratio ? AnyShapeStyle(appAccent) : nil)
                    }
                    Text(String(localized: "Drag a box, then Apply (⏎)"))
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                    Text(String(localized: "⇧ add · ⌥ subtract · ⇧⌥ intersect"))
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                case .perspective:
                    Text(String(localized: "Drag the four corners, then Apply (⏎)"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                    Text(String(localized: "Auto Detect uses Vision on the current composite"))
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                case .move:
                    moveOptions
                case .hand:
                    Text(String(localized: "Drag to pan · ⌘scroll to zoom"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                case .zoom:
                    Text(String(localized: "Click to zoom in · ⌥click to zoom out"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                case .eyedropper:
                    Text(String(localized: "Click to sample a color"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                case .lasso:
                    Text(String(localized: "Drag to draw a selection"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                    Text(String(localized: "⇧ add · ⌥ subtract · ⇧⌥ intersect"))
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                }
            }
            Spacer(minLength: 8)
            if !session.document.selection.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "circle.dashed")
                        .font(.system(size: 9))
                    Text(session.document.selection.describe)
                        .font(.system(size: 10, design: .monospaced))
                    Button(String(localized: "Deselect")) {
                        session.document.clearSelection()
                    }
                    .font(.system(size: 10))
                    .buttonStyle(.borderless)
                    Button(String(localized: "Invert")) {
                        session.document.invertSelection()
                    }
                    .font(.system(size: 10))
                    .buttonStyle(.borderless)
                }
                .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 38)
    }

    @ViewBuilder
    private var moveOptions: some View {
        if let layer = document.activeLayer {
            HStack(spacing: 6) {
                Text(String(localized: "Scale"))
                    .font(.system(size: 10.5)).foregroundStyle(.secondary)
                Slider(value: Binding(
                    get: { CGFloat(layer.scale) },
                    set: { document.setLayerScale(layer.id, Double($0)) }
                ), in: 0.1...4)
                .controlSize(.mini)
                .frame(width: 100)
                Text(verbatim: String(format: "%.0f%%", layer.scale * 100))
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .frame(width: 38, alignment: .trailing)
            }
            HStack(spacing: 6) {
                Text(String(localized: "Rotation"))
                    .font(.system(size: 10.5)).foregroundStyle(.secondary)
                Slider(value: Binding(
                    get: { CGFloat(layer.rotation) },
                    set: { document.setLayerRotation(layer.id, Double($0)) }
                ), in: -180...180)
                .controlSize(.mini)
                .frame(width: 100)
                Text(verbatim: String(format: "%.0f°", layer.rotation))
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .frame(width: 38, alignment: .trailing)
                Button(String(localized: "Reset")) {
                    document.resetLayerTransform(layer.id)
                }
                .font(.system(size: 10))
                .buttonStyle(.borderless)
            }
            Text(String(localized: "Drag to move · rotation/scale are non-destructive"))
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
        }
    }

    private func frameFromVideo() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.movie, .mpeg4Movie, .quickTimeMovie]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let result = ImageEditorVideo.extractFrame(from: url.path, time: 1.0)
        if let error = result.error {
            session.flash(error)
            return
        }
        guard let image = result.image else { return }
        document.placeImage(image, name: url.lastPathComponent)
        session.flash(String(localized: "Frame placed"))
    }

    private func placeImageFromPanel() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.image]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        // 大图先问（v0.8.91 件 14）：与"打开"同一道关。
        Task { @MainActor in await LargeImageGuard.place(from: url, into: document) }
    }

    /// 可作文字路径的形状层（椭圆/矩形；线/箭头不参与）。
    private var pathShapeLayers: [ImageEditorLayer] {
        document.layers.filter { layer in
            guard let kind = layer.shapeSpec?.kind else { return false }
            return kind == "ellipse" || kind == "rectangle" || kind == "circle"
        }
    }

    private var pathLayerName: String {
        guard let id = session.textPathLayerID,
              let layer = document.layers.first(where: { $0.id == id }) else {
            return String(localized: "Path: None")
        }
        return layer.name
    }

    private var textOptions: some View {
        HStack(spacing: 10) {
            Menu {
                Picker("", selection: Binding(
                    get: { session.textFontFamily ?? "System" },
                    set: { session.textFontFamily = $0 == "System" ? nil : $0 })) {
                    Text(String(localized: "System")).tag("System")
                    ForEach(["Helvetica Neue", "Avenir Next", "PingFang SC",
                             "Songti SC", "Kaiti SC", "Impact", "Georgia",
                             "Menlo", "Futura", "Optima"], id: \.self) { name in
                        Text(name).tag(name)
                    }
                }
                .labelsHidden()
            } label: {
                Label(session.textFontFamily ?? String(localized: "System"),
                      systemImage: "character.textbox")
                    .font(.system(size: 10.5))
            }
            .menuStyle(.borderlessButton)
            .frame(width: 120)

            Picker("", selection: $session.textWeight) {
                Text(String(localized: "Regular")).tag("regular")
                Text(String(localized: "Medium")).tag("medium")
                Text(String(localized: "Semibold")).tag("semibold")
                Text(String(localized: "Bold")).tag("bold")
                Text(String(localized: "Heavy")).tag("heavy")
            }
            .labelsHidden()
            .controlSize(.small)
            .frame(width: 96)

            optionSlider(String(localized: "Font Size"), value: $session.fontSize,
                         range: 8...240, width: 110)
            optionSlider(String(localized: "Text Box Width"),
                         value: Binding(get: { CGFloat(session.textMaxWidth) },
                                        set: { session.textMaxWidth = Double($0) }),
                         range: 0...800, width: 100)
            optionSlider(String(localized: "Tracking"),
                         value: Binding(get: { CGFloat(session.textTracking) },
                                        set: { session.textTracking = Double($0) }),
                         range: -5...40, width: 90)
            Toggle(String(localized: "Vertical Text"), isOn: $session.textVertical)
                .toggleStyle(.checkbox)
                .font(.system(size: 10.5))
                .fixedSize()

            Menu {
                Button(String(localized: "None")) { session.textPathLayerID = nil }
                Divider()
                ForEach(pathShapeLayers) { layer in
                    Button(layer.name) { session.textPathLayerID = layer.id }
                }
                if pathShapeLayers.isEmpty {
                    Text(String(localized: "Draw an ellipse or rectangle first"))
                }
            } label: {
                Label(pathLayerName, systemImage: "circle.dashed")
                    .font(.system(size: 10.5))
            }
            .menuStyle(.borderlessButton)
            .frame(width: 110)
            .help(String(localized: "Attach text to a shape path"))

            HStack(spacing: 2) {
                alignmentButton("text.alignleft", value: "left",
                                help: String(localized: "Align Left"))
                alignmentButton("text.aligncenter", value: "center",
                                help: String(localized: "Align Center"))
                alignmentButton("text.alignright", value: "right",
                                help: String(localized: "Align Right"))
            }

            Button {
                showTextStyle.toggle()
            } label: {
                Label(String(localized: "Style"), systemImage: "paintbrush")
                    .font(.system(size: 10.5))
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
            .popover(isPresented: $showTextStyle, arrowEdge: .bottom) {
                textStyleEditor
            }
        }
    }

    private var textStyleEditor: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(String(localized: "Text Style"))
                    .font(.system(size: 11, weight: .semibold))
                Spacer()
                Menu {
                    Button(String(localized: "Save Current Style…")) {
                        textPresetName = String(format: String(localized: "Preset %lld"), Int64(textPresets.presets.count + 1))
                        showSaveTextPreset = true
                    }
                    if !textPresets.presets.isEmpty {
                        Divider()
                        ForEach(textPresets.presets) { preset in
                            Menu(preset.name) {
                                Button(String(localized: "Apply")) {
                                    session.applyTextPreset(preset)
                                }
                                Button(String(localized: "Delete"), role: .destructive) {
                                    textPresets.delete(id: preset.id)
                                }
                            }
                        }
                    }
                } label: {
                    Label(String(localized: "Presets"), systemImage: "bookmark")
                        .font(.system(size: 10.5))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help(String(localized: "Save and reuse text styles"))
            }
            HStack(spacing: 8) {
                Text(String(localized: "Line Spacing"))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .frame(width: 80, alignment: .leading)
                Slider(value: $session.textLineSpacing, in: 0.8...2.0)
                    .controlSize(.mini)
                Text(verbatim: String(format: "%.2f", session.textLineSpacing))
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .frame(width: 34, alignment: .trailing)
            }
            HStack(spacing: 8) {
                Text(String(localized: "Stroke"))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .frame(width: 80, alignment: .leading)
                Slider(value: $session.textStrokeWidth, in: 0...10)
                    .controlSize(.mini)
                ColorPicker("", selection: $session.textStrokeColor, supportsOpacity: false)
                    .labelsHidden()
                    .frame(width: 30)
            }
            Toggle(String(localized: "Shadow"), isOn: $session.textShadow)
                .toggleStyle(.checkbox)
                .font(.system(size: 10.5))
            HStack(spacing: 8) {
                Toggle(String(localized: "Background"), isOn: $session.textBackground)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 10.5))
                ColorPicker("", selection: $session.textBackgroundColor, supportsOpacity: true)
                    .labelsHidden()
                    .frame(width: 30)
                    .disabled(!session.textBackground)
            }
            Divider()
            Text(String(localized: "Path Text"))
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.secondary)
            pathOptionRow(String(localized: "Start Angle"),
                          value: $session.textPathStartAngle, range: -180...180)
            pathOptionRow(String(localized: "Offset"),
                          value: $session.textPathOffset, range: -200...200)
            pathOptionRow(String(localized: "Radius Padding"),
                          value: $session.textPathRadiusPadding, range: -50...100)
            Toggle(String(localized: "Clockwise"), isOn: $session.textPathClockwise)
                .toggleStyle(.checkbox)
                .font(.system(size: 10.5))
            Text(String(localized: "Pick a shape in the Path menu; text wraps along its outline. Too-long text is truncated."))
                .font(.system(size: 9.5))
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(width: 280)
    }

    private func pathOptionRow(_ title: String, value: Binding<Double>,
                               range: ClosedRange<Double>) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .frame(width: 80, alignment: .leading)
            Slider(value: value, in: range)
                .controlSize(.mini)
                .disabled(session.textPathLayerID == nil)
            Text(verbatim: String(format: "%.0f", value.wrappedValue))
                .font(.system(size: 9.5, design: .monospaced))
                .foregroundStyle(.tertiary)
                .frame(width: 34, alignment: .trailing)
        }
    }

    private func alignmentButton(_ symbol: String, value: String, help: String) -> some View {
        Button {
            session.textAlignment = value
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 10))
                .frame(width: 22, height: 20)
                .background(RoundedRectangle(cornerRadius: 4)
                    .fill(session.textAlignment == value
                          ? AnyShapeStyle(appAccent.opacity(0.18))
                          : AnyShapeStyle(Color.clear)))
        }
        .buttonStyle(.plain)
        .foregroundStyle(session.textAlignment == value
                         ? AnyShapeStyle(appAccent) : AnyShapeStyle(.secondary))
        .help(help)
    }

    private func optionSlider(_ label: String, value: Binding<CGFloat>,
                              range: ClosedRange<CGFloat>, width: CGFloat) -> some View {
        HStack(spacing: 6) {
            Text(label).font(.system(size: 10.5)).foregroundStyle(.secondary)
            Slider(value: value, in: range)
                .controlSize(.mini)
                .frame(width: width)
            Text(verbatim: range.upperBound > 5
                 ? String(format: "%.0f", value.wrappedValue)
                 : String(format: "%.2f", value.wrappedValue))
                .font(.system(size: 9.5, design: .monospaced))
                .foregroundStyle(.tertiary)
                .frame(width: 30, alignment: .leading)
        }
    }

    /// 首启专业功能提示（v0.8.87）：一次性的"功能在哪"速览。
    private var proTipBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "sparkles")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(appAccent)
            Text(String(localized: "Pro tip: ⇧J smudges, ⌘T free-transforms, the Canvas menu has actions & workspaces, and the filmstrip below switches images in this session."))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button(String(localized: "Got it")) {
                didShowProTip = true
            }
            .buttonStyle(.plain)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(appAccent)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.5))
    }

    // MARK: - 检查器

    @ViewBuilder
    private func inspectorView(_ kind: Inspector) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text(kind.title).font(.system(size: 11, weight: .semibold))
                Spacer()
                Button {
                    inspectors.removeAll { $0 == kind }
                } label: {
                    Image(systemName: "xmark").font(.system(size: 9))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            Divider()
            switch kind {
            case .layers:
                ImageEditorLayersPanel(session: session)
            case .history:
                ImageEditorHistoryPanel(session: session)
            case .adjustments:
                ImageEditorAdjustmentsPanel(session: session)
            case .histogram:
                ImageEditorHistogramPanel(session: session)
            case .refine:
                ImageEditorRefinePanel(session: session)
            }
        }
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.35))
    }

    private func toggleInspector(_ kind: Inspector) {
        if let index = inspectors.firstIndex(of: kind) {
            inspectors.remove(at: index)
        } else {
            inspectors.append(kind)
        }
    }

    // MARK: - 状态栏

    private var statusBar: some View {
        HStack(spacing: 10) {
            Text(verbatim: "\(Int(session.canvasSize.width)) × \(Int(session.canvasSize.height)) px")
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.tertiary)
            Divider().frame(height: 12)
            if let cursor = session.cursorBase {
                Text(verbatim: "\(Int(cursor.x)), \(Int(cursor.y))")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
            if !session.document.selection.isEmpty {
                Text(session.document.selection.describe)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if let note = session.statusNote {
                Text(note).font(.system(size: 10.5)).foregroundStyle(appAccent)
            }
            HStack(spacing: 3) {
                Text(verbatim: "\(session.document.layers.count)")
                Text(String(localized: "Layers"))
            }
            .font(.system(size: 10))
            .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 12)
        .frame(height: 24)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.5))
    }

    private func newDocument(_ template: ImageEditorTemplate) {
        session.newDocument(size: template.size, name: template.name)
    }

    private func applyCustomTemplate(_ template: ImageTemplateCore.Template) {
        let applied = template
        Task { @MainActor in
            let result = await ImageTemplateService.applyTemplateToNewDocument(
                applied, session: session)
            if result["ok"] as? Bool == true {
                return
            }
            if result["cancelled"] as? Bool == true { return }
            if let error = result["error"] as? String {
                session.flash(error)
            }
        }
    }

    private func sizeSheet(title: String, apply: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.system(size: 12, weight: .semibold))
            HStack(spacing: 10) {
                Text(String(localized: "Width"))
                    .font(.system(size: 11))
                    .frame(width: 44, alignment: .leading)
                TextField("", text: $sizeWidth)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 90)
                Text(String(localized: "Height"))
                    .font(.system(size: 11))
                    .frame(width: 44, alignment: .leading)
                TextField("", text: $sizeHeight)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 90)
                Text(verbatim: "px").font(.system(size: 10)).foregroundStyle(.tertiary)
            }
            HStack {
                Spacer()
                Button(String(localized: "Cancel")) {
                    showCanvasSize = false
                    showImageSize = false
                }
                .buttonStyle(.bordered)
                Button(String(localized: "Apply")) {
                    apply()
                    showCanvasSize = false
                    showImageSize = false
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(16)
        .frame(width: 340)
    }

    // MARK: - 辅助

    private func iconButton(_ symbol: String, help: String,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .frame(width: 24, height: 24)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .help(help)
    }

    private func runPortrait(op: String) {
        Task { @MainActor in
            let result = await ImageEditorCommands.apply(
                ["action": "portrait", "op": op],
                session: session)
            if let error = result["error"] as? String {
                session.flash(error)
            } else {
                session.flash(String(localized: "Portrait applied"))
            }
        }
    }

    private func runEnhance(op: String) {
        Task { @MainActor in
            let result = await ImageEditorCommands.apply(
                ["action": "enhance", "op": op, "amount": 0.6],
                session: session)
            if let error = result["error"] as? String {
                session.flash(error)
            } else {
                session.flash(String(localized: "Enhanced"))
            }
        }
    }

    private func saveProjectFromPanel() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = (session.fileURL?.deletingPathExtension()
            .lastPathComponent ?? session.displayName)
            + "." + ImageEditorProjectManifest.packageExtension
        panel.allowedContentTypes = []
        guard panel.runModal() == .OK, let url = panel.url else { return }
        _ = session.saveProject(to: url)
    }

    private func exportActionsFromPanel() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "actions.json"
        panel.allowedContentTypes = []
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { @MainActor in
            let result = await ImageEditorCommands.apply(
                ["action": "actions", "op": "export", "path": url.path],
                session: session)
            if let error = result["error"] as? String { session.flash(error) }
            else { session.flash(String(localized: "Actions exported")) }
        }
    }

    private func replayActionsFromPanel() {
        let source = NSOpenPanel()
        source.canChooseDirectories = true
        source.canChooseFiles = false
        guard source.runModal() == .OK, let folder = source.url else { return }
        let target = NSOpenPanel()
        target.canChooseDirectories = true
        target.canChooseFiles = false
        guard target.runModal() == .OK, let output = target.url else { return }
        Task { @MainActor in
            let result = await ImageEditorCommands.apply(
                ["action": "batchjob", "op": "start",
                 "folder": folder.path, "output": output.path],
                session: session)
            if let error = result["error"] as? String {
                session.flash(error)
            } else {
                session.flash(String(localized: "Batch started — progress in Jobs"))
            }
        }
    }

    private func openProjectFromPanel() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        _ = session.openProject(from: url)
    }

    /// 导出成 PNG 并加入 VideoPro（素材互通，v0.8.91 件 10）：落下载目录——工程引用这个
    /// 文件，不放临时目录；然后走与右键"加入 VideoPro"同一条路。
    private func exportToVideoPro() {
        let downloads = StorageRoot.requiredDownloadsDirectory
        let name = session.fileURL.map {
            $0.deletingPathExtension().lastPathComponent
        } ?? session.displayName
        let url = FilePathing.uniqueURL(in: downloads, for: FilePathing.sanitizeFileName(name) + ".png")
        guard session.export(format: "png", to: url, quality: exportQuality, scale: exportScale) else { return }
        Task { @MainActor in
            await CreativeHandoffActions.perform(.videoPro, asset: .init(title: name, fileURL: url))
        }
    }

    /// 逐帧动画导出（v0.9.21 ⑥-1）：先选格式/时长/循环，再选保存位置。
    private func exportFrameAnimation(format: FrameAnimationCore.Format,
                                      order: FrameAnimationCore.FrameOrder,
                                      frameDuration: Double, loop: Int,
                                      frameDelays: [Double]? = nil) {
        let panel = NSSavePanel()
        let stem = session.fileURL.map { $0.deletingPathExtension().lastPathComponent }
            ?? session.displayName
        panel.nameFieldStringValue = stem + "." + format.fileExtension
        panel.allowedContentTypes = [format == .gif ? .gif : .png]
        let response = panel.runModal()
        guard response == .OK, let url = panel.url else { return }
        do {
            let result = try FrameAnimationExport.export(
                document: session.document, format: format, order: order,
                frameDuration: frameDuration, loop: loop, frameDelays: frameDelays, to: url)
            session.flash(String(format: String(localized: "Exported %lld frame(s) as %@"),
                                 result.frames, format.rawValue.uppercased()))
        } catch {
            session.flash(String(localized: "Frame animation export failed: \(error.localizedDescription)"))
        }
    }

    private func export(as format: String) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = session.fileURL.map {
            $0.deletingPathExtension().lastPathComponent + "." + format
        } ?? (session.displayName + "." + format)
        panel.allowedContentTypes = []
        let response = panel.runModal()
        guard response == .OK, let url = panel.url else { return }
        var options = ImageSaveOptions.default
        switch exportProfile {
        case "srgb": options.profile = .sRGB
        case "p3": options.profile = .displayP3
        case "adobe": options.profile = .adobeRGB
        default: options.profile = .preserve
        }
        if exportDepth > 0 { options.bitDepth = exportDepth }
        if exportDPI > 0 { options.dpi = exportDPI }
        options.outputSharpen = outputSharpen
        let ok = session.export(format: format, to: url,
                                quality: exportQuality, scale: exportScale,
                                options: options)
        if ok, let report = session.lastExportReport, report.hasLoss {
            exportReportContext = ImageExportReportContext(outputURL: url, report: report)
        }
    }
}

/// 导出选项弹层（v0.8.54 批 7）：质量滑块 + 缩放步进（进 AppStorage 记忆）。
struct ImageExportOptionsSheet: View {
    @ObservedObject private var presetStore = ImageExportPresetStore.shared
    @State private var showSavePreset = false
    @State private var presetName = ""
    @Binding var format: String
    @Binding var quality: Double
    @Binding var scale: Double
    @Binding var profile: String
    @Binding var depth: Int
    @Binding var dpi: Double
    @Binding var sharpen: Double
    let onExport: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    private func apply(_ preset: ImageExportPreset) {
        format = preset.format
        quality = preset.quality
        scale = preset.scale
        profile = preset.profile
        depth = preset.bitDepth
        dpi = preset.dpi
        sharpen = preset.outputSharpen
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(String(localized: "Export Image"))
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Menu {
                    ForEach(presetStore.presets) { preset in
                        Button(preset.name) { apply(preset) }
                    }
                    Divider()
                    Button(String(localized: "Save Current as Preset…")) {
                        presetName = ""
                        showSavePreset = true
                    }
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 10.5))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
            Picker("", selection: $format) {
                Text("PNG").tag("png")
                Text("JPEG").tag("jpg")
                Text("WebP").tag("webp")
                Text("HEIF").tag("heic")
                Text("TIFF").tag("tiff")
                Text("PSD").tag("psd")
                Text("ORA").tag("ora")
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            if format == "psd" {
                Text(String(localized: "PSD: 8-bit RGB, layer groups/masks, names/visibility/opacity preserved; text and shapes are rasterized; adjustment layers are skipped."))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if format == "ora" {
                Text(String(localized: "OpenRaster: layered PNG stack (stack.xml); adjustment layers are skipped and unsupported blend modes fall back to normal."))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if format == "jpg" || format == "webp" || format == "heic" {
                HStack {
                    Text(String(localized: "Quality"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    Slider(value: $quality, in: 0.3...1)
                    Text(verbatim: "\(Int(quality * 100))%")
                        .font(.system(size: 9.5, design: .monospaced))
                        .frame(width: 34, alignment: .trailing)
                }
            }
            HStack {
                Text(String(localized: "Scale"))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                Slider(value: $scale, in: 0.1...3)
                Text(verbatim: String(format: "%.0f%%", scale * 100))
                    .font(.system(size: 9.5, design: .monospaced))
                    .frame(width: 44, alignment: .trailing)
            }
            HStack {
                Text(String(localized: "Output Sharpen"))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                Slider(value: $sharpen, in: 0...1)
                Text(verbatim: String(format: "%.0f%%", sharpen * 100))
                    .font(.system(size: 9.5, design: .monospaced))
                    .frame(width: 34, alignment: .trailing)
            }
            HStack(spacing: 6) {
                Text(String(localized: "Color Profile"))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                Spacer()
                Picker("", selection: $profile) {
                    Text(String(localized: "Preserve")).tag("preserve")
                    Text(verbatim: "sRGB").tag("srgb")
                    Text(verbatim: "Display P3").tag("p3")
                    Text(verbatim: "Adobe RGB").tag("adobe")
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(width: 150)
            }
            HStack(spacing: 6) {
                Text(String(localized: "Bit Depth"))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                Spacer()
                Picker("", selection: $depth) {
                    Text(String(localized: "Auto")).tag(0)
                    Text(verbatim: "8-bit").tag(8)
                    Text(verbatim: "16-bit").tag(16)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 150)
                .disabled(!ImageSaveOptions.supportsDeepColor(format))
            }
            HStack(spacing: 6) {
                Text(verbatim: "DPI")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                TextField("", value: $dpi, format: .number)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 70)
                if dpi <= 0 {
                    Text(String(localized: "Auto"))
                        .font(.system(size: 9.5))
                        .foregroundStyle(.tertiary)
                }
                Spacer()
            }
            Button(String(localized: "Choose File…")) {
                dismiss()
                onExport(format)
            }
            .buttonStyle(.borderedProminent)
            .frame(maxWidth: .infinity)
        }
        .padding(14)
        .frame(width: 340)
        .sheet(isPresented: $showSavePreset) {
            VStack(spacing: 10) {
                Text(String(localized: "Save Preset"))
                    .font(.system(size: 12, weight: .semibold))
                TextField(String(localized: "Preset name"), text: $presetName)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 220)
                HStack {
                    Button(String(localized: "Cancel")) { showSavePreset = false }
                    Button(String(localized: "Save")) {
                        _ = presetStore.save(ImageExportPreset(
                            name: presetName, format: format, quality: quality,
                            scale: scale, profile: profile, bitDepth: depth,
                            dpi: dpi, outputSharpen: sharpen))
                        showSavePreset = false
                    }
                    .disabled(presetName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .padding(16)
        }
    }
}
