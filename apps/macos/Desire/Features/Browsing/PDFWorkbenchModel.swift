import AVFoundation
import Combine
import CryptoKit
import Foundation
import PDFKit

/// PDF 工作台模型（v0.8.15 旗舰）：导航（页码/大纲/缩略图）、⌘F 查找、
/// 批注（高亮/下划线/便签/箭头/矩形）、页面管理（旋转/删除/重排/提取）。
/// v0.8.16 深水区：加密解锁、AcroForm 表单字段、阅读进度记忆、
/// 合并/提取静态管道（最近文件右键共用）。
/// View 层只渲染；PDFKit 操作全部收口在这里。
@MainActor
final class PDFWorkbenchModel: ObservableObject {
    let document: PDFDocument

    /// 打开时来自磁盘的文件（v0.9.19 F13）：可搜索副本这类"写到新文件"的动作
    /// 必须用它——全局登记的"最后打开的那份"可能是另一个标签/窗口的 PDF。
    let fileURL: URL?

    /// ⌘S 落点（另存面板默认名）。
    let suggestedName: String

    /// 打开时是否带密码锁（解锁前 PDFView 无内容可渲染）。
    var isLocked: Bool { document.isLocked }

    init(document: PDFDocument, fileName: String, fileURL: URL? = nil) {
        self.document = document
        self.fileURL = fileURL
        self.suggestedName = (fileName as NSString).deletingPathExtension + ".pdf"
        annotationCount = Self.totalAnnotations(of: document)
        refreshOutline()
    }

    static func load(fileURL: URL, fileName: String) -> PDFWorkbenchModel? {
        guard let doc = PDFDocument(url: fileURL) else { return nil }
        return PDFWorkbenchModel(document: doc, fileName: fileName, fileURL: fileURL)
    }

    /// 解锁（v0.8.16）：成功后刷新批注计数与大纲。已解锁返回 true。
    func unlock(withPassword password: String) -> Bool {
        guard document.isLocked else { return true }
        guard document.unlock(withPassword: password) else { return false }
        annotationCount = Self.totalAnnotations(of: document)
        refreshOutline()
        return true
    }

    /// PDFKit 无全文档批注 API——逐页累加（页数量级小，可接受）。
    private static func totalAnnotations(of document: PDFDocument) -> Int {
        var count = 0
        for i in 0..<document.pageCount {
            count += document.page(at: i)?.annotations.count ?? 0
        }
        return count
    }

    // MARK: - 状态

    @Published private(set) var pageIndex: Int = 0
    @Published private(set) var annotationCount: Int = 0
    /// 有未保存改动（批注增删 / 页面操作）。
    @Published private(set) var hasUnsavedChanges = false
    @Published var statusNote: String?

    func updatePageIndex(_ index: Int) {
        guard index >= 0 else { return }
        pageIndex = index
    }

    // MARK: - 查找（⌘F）

    struct SearchState: Equatable {
        var query = ""
        var matches: [PDFSelection] = []
        var current = 0
        var isEmptyQuery: Bool { query.trimmingCharacters(in: .whitespaces).isEmpty }
    }
    @Published private(set) var search = SearchState()

    func runSearch(_ query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else {
            search = SearchState()
            return
        }
        // 大小写不敏感；重跑同一关键字时保持当前命中位置附近（避免跳回首个）。
        let keep = search.query == trimmed ? search.current : 0
        let matches = document.findString(trimmed, withOptions: [.caseInsensitive])
        search = SearchState(query: trimmed, matches: matches, current: matches.isEmpty ? 0 : min(keep, matches.count - 1))
    }

    /// 跳到第 i 个命中（±按钮/回车循环）。
    func selectMatch(at index: Int) -> PDFSelection? {
        guard !search.matches.isEmpty else { return nil }
        let i = (index + search.matches.count) % search.matches.count
        search.current = i
        return search.matches[i]
    }

    // MARK: - 大纲

    struct OutlineItem: Identifiable {
        let id = UUID()
        let label: String
        let indent: Int
        let destination: PDFDestination?
    }

    /// 大纲树展平（indent 表示层级）；无大纲返回空。stored + refresh：
    /// 加密 PDF 解锁前 outlineRoot 拿不到——lazy 求值会把空结果定死。
    @Published private(set) var outlineItems: [OutlineItem] = []

    func refreshOutline() {
        guard !document.isLocked, let root = document.outlineRoot else {
            outlineItems = []
            return
        }
        var items: [OutlineItem] = []
        func walk(_ node: PDFOutline, indent: Int) {
            for i in 0..<node.numberOfChildren {
                guard let child = node.child(at: i) else { continue }
                items.append(OutlineItem(label: child.label ?? "", indent: indent, destination: child.destination))
                walk(child, indent: indent + 1)
            }
        }
        walk(root, indent: 0)
        outlineItems = items
    }

    // MARK: - 缩略图（懒生成缓存）

    private var thumbnailCache: [Int: NSImage] = [:]
    private var thumbnailTaskInFlight: Set<Int> = []

    /// 取缩略图；未生成时在主线程串行补（PDFDocument/页面建议主线程使用，
    /// 逐页 Task 分摊不阻塞渲染），就绪后回调刷新。
    func thumbnail(for index: Int, width: CGFloat, onReady: @escaping () -> Void) -> NSImage? {
        if let cached = thumbnailCache[index] { return cached }
        guard index >= 0, index < document.pageCount,
              let page = document.page(at: index),
              !thumbnailTaskInFlight.contains(index) else { return nil }
        thumbnailTaskInFlight.insert(index)
        let renderSize = CGSize(width: width * 2, height: width * 2 * 4 / 3)   // 2x for Retina
        let displaySize = NSSize(width: width, height: width * 4 / 3)          // 竖版 A4 近似占位
        Task { @MainActor [weak self] in
            let image = page.thumbnail(of: renderSize, for: .mediaBox)
            image.size = displaySize
            self?.thumbnailCache[index] = image
            self?.thumbnailTaskInFlight.remove(index)
            onReady()
        }
        return nil
    }

    // MARK: - AcroForm 表单字段（v0.8.16；v0.9.6 勾选/单选/下拉）

    typealias FormFieldKind = PDFFormFieldCore.Kind

    struct FormFieldRef: Identifiable {
        /// 稳定 id（v0.9.20 H3）：页号 + 页内 widget 序号 + 字段名。此前是每次
        /// `formFields()` 都新建的 UUID——`ForEach` 每次重绘都换身份，文本框在
        /// 第一次按键后就会被重建、丢焦点。
        let id: String
        let annotation: PDFAnnotation
        let pageIndex: Int
        let name: String
        let value: String
        let kind: FormFieldKind
        /// 下拉/列表选项（仅 choice）。
        let options: [String]

        var isText: Bool { kind == .text }
        var isReadOnly: Bool { kind.isReadOnly || annotation.isReadOnly }
    }

    /// 全文档 widget 字段清单（type == "Widget" 是可靠标记）。
    func formFields() -> [FormFieldRef] {
        var out: [FormFieldRef] = []
        for i in 0..<document.pageCount {
            guard let page = document.page(at: i) else { continue }
            for (aIndex, a) in page.annotations.enumerated() where a.type == "Widget" {
                let kind = PDFFormFieldCore.classify(
                    fieldType: a.widgetFieldType.rawValue,
                    controlType: a.widgetControlType.rawValue)
                let value: String
                switch kind {
                case .text, .choice:
                    value = a.widgetStringValue ?? ""
                case .checkbox, .radio:
                    value = a.buttonWidgetState == .onState ? "on" : "off"
                case .signature, .button:
                    value = kindLabel(a.widgetFieldType)
                }
                let name = a.fieldName ?? String(localized: "Untitled field")
                out.append(FormFieldRef(
                    id: "p\(i)-w\(aIndex)-\(name)",
                    annotation: a,
                    pageIndex: i,
                    name: name,
                    value: value,
                    kind: kind,
                    options: a.choices ?? []))
            }
        }
        return out
    }

    private func kindLabel(_ kind: PDFAnnotationWidgetSubtype) -> String {
        switch kind {
        case .button: return String(localized: "Button")
        case .choice: return String(localized: "Choice")
        case .signature: return String(localized: "Signature")
        default: return String(localized: "Field")
        }
    }

    /// 批量填充的字段元数据（v0.9.12 ⑦-2）：radio/checkbox 附状态名。
    func bulkFields() -> [PDFFormBulkCore.Field] {
        let fields = formFields()
        return fields.map { field in
            let states = fields.filter {
                $0.name == field.name && ($0.kind == .radio || $0.kind == .checkbox)
            }.compactMap { $0.annotation.buttonWidgetStateString }.filter { !$0.isEmpty }
            return PDFFormBulkCore.Field(
                name: field.name, kind: field.kind.rawValue,
                options: field.options, readOnly: field.isReadOnly,
                states: Array(Set(states)).sorted())
        }
    }

    /// 应用批量 plan；调用方先检查 `isValid`（或显式跳过错误）。
    @discardableResult
    func applyBulk(_ plan: PDFFormBulkCore.Plan,
                   skipErrors: Bool = false) -> Int {
        guard plan.isValid || skipErrors else { return 0 }
        let fields = formFields()
        var applied = 0
        for assignment in plan.assignments {
            let matches = fields.filter { $0.name == assignment.name }
            guard !matches.isEmpty else { continue }
            for field in matches {
                switch field.kind {
                case .text:
                    setFormValue(field.annotation, value: assignment.value)
                    applied += 1
                case .choice:
                    if field.options.isEmpty || field.options.contains(assignment.value) {
                        setFormChoice(field.annotation, value: assignment.value)
                        applied += 1
                    }
                case .checkbox:
                    if let checked = assignment.checked {
                        setFormButton(field.annotation, on: checked)
                        applied += 1
                    }
                case .radio:
                    if let checked = assignment.checked {
                        setFormButton(field.annotation, on: checked)
                        applied += 1
                    } else if field.annotation.buttonWidgetStateString == assignment.value {
                        setFormButton(field.annotation, on: true)
                        applied += 1
                    }
                case .signature, .button:
                    break
                }
            }
        }
        return applied
    }

    /// 导出当前可编辑字段的值（JSON/CSV 由 UI/桥决定格式）。
    /// 单选组（v0.9.20 H4）：导出**选中项的状态名**，不是逐 widget 的 on/off——
    /// 同名控件后者覆盖前者会把选中项丢掉，且 `on`/`off` 再导入时匹配不到任何
    /// 状态名（PDFFormBulkCore 的单选值语义是状态名）。未选中导出空串。
    func formValues() -> [String: String] {
        var out: [String: String] = [:]
        for field in formFields() where !field.isReadOnly {
            switch field.kind {
            case .radio:
                if field.annotation.buttonWidgetState == .onState {
                    let stateName = field.annotation.buttonWidgetStateString
                    out[field.name] = stateName.isEmpty ? "on" : stateName
                } else if out[field.name] == nil {
                    out[field.name] = ""
                }
            default:
                out[field.name] = field.value
            }
        }
        return out
    }

    /// 写文本字段值（TextField 每次变更调用）：只标脏、不重算批注数
    ///（v0.8.21：表单编辑不改批注数量，totalAnnotations 每键全页扫描是浪费）。
    func setFormValue(_ annotation: PDFAnnotation, value: String) {
        annotation.widgetStringValue = value
        hasUnsavedChanges = true
    }

    /// 勾选/单选（v0.9.6）：单选取同 fieldName 的兄弟项置 off，**最后**再置 on
    ///（PDFKit 的 radiosInUnison 会让"先 on 再 off 兄弟"把整组清掉）。
    func setFormButton(_ annotation: PDFAnnotation, on: Bool) {
        if on, annotation.widgetControlType.rawValue == 1,
           let name = annotation.fieldName {
            for pageIndex in 0..<document.pageCount {
                guard let page = document.page(at: pageIndex) else { continue }
                for other in page.annotations
                where other.type == "Widget" && other !== annotation
                    && other.widgetFieldType == .button
                    && other.widgetControlType.rawValue == 1
                    && other.fieldName == name {
                    other.buttonWidgetState = .offState
                }
            }
        }
        annotation.buttonWidgetState = on ? .onState : .offState
        hasUnsavedChanges = true
    }

    /// 下拉/列表选项（v0.9.6）。
    func setFormChoice(_ annotation: PDFAnnotation, value: String) {
        annotation.widgetStringValue = value
        hasUnsavedChanges = true
    }

    // MARK: - 阅读进度记忆（v0.8.16：按路径哈希，列宽记忆同款键族）

    struct ReadingPosition: Codable {
        var page: Int
        var zoom: Double
    }

    private static func positionKey(for path: String) -> String {
        let digest = SHA256.hash(data: Data(path.utf8))
        let hex = digest.prefix(8).map { String(format: "%02x", $0) }.joined()
        return "viewer.pdf.position.\(hex)"
    }

    static func loadPosition(filePath: String) -> ReadingPosition? {
        guard let data = AppPrefs.defaults.data(forKey: positionKey(for: filePath)),
              let pos = try? JSONDecoder().decode(ReadingPosition.self, from: data),
              pos.page >= 0 else { return nil }
        return pos
    }

    func savePosition(filePath: String) {
        let pos = ReadingPosition(page: pageIndex, zoom: Double(zoomValue))
        if let data = try? JSONEncoder().encode(pos) {
            AppPrefs.defaults.set(data, forKey: Self.positionKey(for: filePath))
        }
    }

    /// 当前缩放（视图层经 attachView 同步进来——模型不知道 scaleFactor）。
    var zoomValue: Double = 1

    // MARK: - 合并 / 提取静态管道（v0.8.16：最近文件右键共用；
    // Agent mergePDFs/splitPDF 工具语义一致，互不依赖）

    /// 多 PDF 按序合并；返回总页数（失败 nil）。
    @discardableResult
    static func merge(files: [URL], to dest: URL) -> Int? {
        let out = PDFDocument()
        var inserted = 0
        for file in files {
            guard let doc = PDFDocument(url: file) else { continue }
            for i in 0..<doc.pageCount {
                if let page = doc.page(at: i) {
                    out.insert(page, at: inserted)
                    inserted += 1
                }
            }
        }
        guard inserted > 0, out.write(to: dest) else { return nil }
        return inserted
    }

    /// 按页码范围提取（"1-3,5"，1-based，PageRangeParser）；返回提取页数。
    @discardableResult
    static func extractPages(from src: URL, spec: String, to dest: URL) -> Int? {
        guard let doc = PDFDocument(url: src),
              let indices = PageRangeParser.parse(spec, pageCount: doc.pageCount) else { return nil }
        let out = PDFDocument()
        for (offset, index) in indices.enumerated() {
            if let page = doc.page(at: index) {
                out.insert(page, at: offset)
            }
        }
        guard out.pageCount > 0, out.write(to: dest) else { return nil }
        return out.pageCount
    }

    // MARK: - 批注

    enum AnnotationTool: String, CaseIterable {
        case none, highlight, underline, note, arrow, rectangle, ink

        var icon: String {
            switch self {
            case .none: return "cursorarrow"
            case .highlight: return "highlighter"
            case .underline: return "underline"
            case .note: return "text.bubble"
            case .arrow: return "arrow.up.right"
            case .rectangle: return "rectangle"
            case .ink: return "scribble"
            }
        }
    }

    @Published var tool: AnnotationTool = .none

    /// 选区驱动：把当前选区落成高亮/下划线批注（按行逐条）。
    func annotateSelection(_ selection: PDFSelection?) {
        guard let selection,
              tool == .highlight || tool == .underline else { return }
        let selections = selection.selectionsByLine()
        var added = 0
        for line in selections {
            guard let page = line.pages.first else { continue }
            let bounds = line.bounds(for: page)
            let annotation: PDFAnnotation
            if tool == .highlight {
                annotation = PDFAnnotation(bounds: bounds, forType: .highlight, withProperties: nil)
                annotation.color = NSColor.systemYellow.withAlphaComponent(0.45)
            } else {
                annotation = PDFAnnotation(bounds: bounds, forType: .underline, withProperties: nil)
                annotation.color = NSColor.controlAccentColor
            }
            annotation.contents = line.string ?? ""
            page.addAnnotation(annotation)
            added += 1
        }
        if added > 0 {
            markChanged()
            flash(String(localized: "\(added) annotation(s) added"))
        }
    }

    /// 点击落文字便签（freeText）：弹输入层后由视图回调这里写入。
    func addNote(_ text: String, page: PDFPage, point: CGPoint) {
        let bounds = CGRect(x: point.x, y: point.y, width: 180, height: 44)
        let annotation = PDFAnnotation(bounds: bounds, forType: .freeText, withProperties: nil)
        annotation.contents = text
        annotation.font = .systemFont(ofSize: 11)
        annotation.color = NSColor.controlAccentColor.withAlphaComponent(0.12)
        annotation.fontColor = .labelColor
        page.addAnnotation(annotation)
        markChanged()
    }

    /// 拖拽绘制的箭头/矩形（起终点为页面坐标）。
    func addShape(_ tool: AnnotationTool, page: PDFPage, from: CGPoint, to: CGPoint) {
        let bounds = CGRect(x: min(from.x, to.x), y: min(from.y, to.y),
                            width: abs(to.x - from.x), height: abs(to.y - from.y))
        guard bounds.width > 2 || bounds.height > 2 else { return }
        let annotation: PDFAnnotation
        if tool == .arrow {
            annotation = PDFAnnotation(bounds: bounds, forType: .line, withProperties: nil)
            annotation.startPoint = CGPoint(x: from.x - bounds.minX, y: from.y - bounds.minY)
            annotation.endPoint = CGPoint(x: to.x - bounds.minX, y: to.y - bounds.minY)
            annotation.endLineStyle = .openArrow
        } else {
            annotation = PDFAnnotation(bounds: bounds, forType: .square, withProperties: nil)
        }
        annotation.color = NSColor.controlAccentColor
        let border = PDFBorder()
        border.lineWidth = 1.5
        annotation.border = border
        page.addAnnotation(annotation)
        markChanged()
    }

    /// 墨迹批注（v0.9.13 ⑦-2）：点集简化后落成 PDF ink annotation。
    func addInk(page: PDFPage, points: [CGPoint],
                color: NSColor = .controlAccentColor) {
        let simplified = PDFAnnotationCore.simplified(
            points.map { PDFAnnotationCore.Point(x: $0.x, y: $0.y) })
        guard simplified.count >= 2 else { return }
        let pdfPoints = simplified.map { CGPoint(x: $0.x, y: $0.y) }
        guard let bounds = PDFAnnotationCore.inkBounds(
            simplified, lineWidth: 2) else { return }
        let rect = CGRect(x: bounds.x, y: bounds.y,
                          width: bounds.width, height: bounds.height)
        let annotation = PDFAnnotation(bounds: rect, forType: .ink,
                                       withProperties: nil)
        let path = NSBezierPath()
        path.move(to: pdfPoints[0])
        for point in pdfPoints.dropFirst() { path.line(to: point) }
        path.lineWidth = 2
        annotation.add(path)
        annotation.color = color
        page.addAnnotation(annotation)
        markChanged()
    }

    /// 编辑已有注释的颜色/备注（v0.9.13 ⑦-2）。
    func updateAnnotation(_ annotation: PDFAnnotation,
                          color: NSColor? = nil,
                          contents: String? = nil) {
        if let color { annotation.color = color }
        if let contents { annotation.contents = contents }
        markChanged()
    }

    /// 表单 flatten 前的拒绝条件（加密/锁定/签名域）。
    var formFlattenRefusal: PDFFormFlattenCore.Refusal? {
        PDFFormFlattenCore.refusal(
            encrypted: document.isEncrypted,
            locked: document.isLocked,
            hasSignatureField: formFields().contains { $0.kind == .signature })
    }

    /// 表单 flatten 副本（v0.9.14 ⑦-2）：复用带注释页缩略图的栅格化路径，
    /// widget 值与外观烘进像素，输出不再有表单控件。
    func flattenForm(to url: URL) -> Int? {
        if let refusal = formFlattenRefusal {
            flash(refusal.message)
            return nil
        }
        return flattenAnnotations(to: url)
    }

    /// 注释 flatten 副本（v0.9.13 ⑦-2）：逐页栅格化（含注释）后写成新 PDF；
    /// 表单 widget 不单独处理，签名/可编辑注释不保留。不覆盖源文件。
    func flattenAnnotations(to url: URL) -> Int? {
        guard document.pageCount > 0 else { return nil }
        let out = PDFDocument()
        for index in 0..<document.pageCount {
            guard let page = document.page(at: index) else { continue }
            let box = page.bounds(for: .mediaBox)
            let scale: CGFloat = 2
            // 旋转页（v0.9.20 H5）：`thumbnail` 按**显示方向**出图（90/270 时宽高
            // 已交换），再用未旋转的 mediaBox 尺寸去装会被压扁。按显示方向算尺寸，
            // 烘出来的页 rotation = 0、mediaBox = 显示尺寸。
            let rotated = [90, 270].contains(((page.rotation % 360) + 360) % 360)
            let width = max(1, box.width * scale)
            let height = max(1, box.height * scale)
            let pixelSize = rotated
                ? CGSize(width: height, height: width)
                : CGSize(width: width, height: height)
            let image = page.thumbnail(of: pixelSize, for: .mediaBox)
            guard let flattened = PDFPage(image: image) else { continue }
            flattened.setBounds(CGRect(origin: .zero, size: pixelSize), for: .mediaBox)
            out.insert(flattened, at: out.pageCount)
        }
        guard out.pageCount > 0, out.write(to: url) else { return nil }
        flash(String(localized: "Exported flattened copy → \(url.lastPathComponent)"))
        return out.pageCount
    }

    /// 批注列表（跳过链接等系统注；带所在页码供跳转）。
    func allAnnotations() -> [(annotation: PDFAnnotation, pageIndex: Int)] {
        var result: [(PDFAnnotation, Int)] = []
        for i in 0..<document.pageCount {
            guard let page = document.page(at: i) else { continue }
            // 表单控件不是"批注"（v0.9.19 F14）：混进列表后右键"删除批注"
            // 会把字段本身删掉。表单有独立的 fields 清单。
            for a in page.annotations where a.type != "Link" && a.type != "Widget" {
                result.append((a, i))
            }
        }
        return result
    }

    func removeAnnotation(_ annotation: PDFAnnotation, pageIndex: Int) {
        guard let page = document.page(at: pageIndex) else { return }
        page.removeAnnotation(annotation)
        markChanged()
    }

    // MARK: - 全文朗读（v0.8.20 基础件 3）

    /// AVSpeechSynthesizer 端上合成：逐页投递（每页一个 utterance，
    /// didFinish 后自进下一页），游标即 pageIndex。零费用、数据不出机。
    private let speech = SpeechCoordinator()

    @Published private(set) var isSpeaking = false
    @Published private(set) var speakingPaused = false

    func toggleSpeech() {
        if isSpeaking {
            if speakingPaused {
                speech.resume()
                speakingPaused = false
            } else {
                speech.pause()
                speakingPaused = true
            }
            return
        }
        isSpeaking = true
        speakingPaused = false
        speech.onFinish = { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.isSpeaking else { return }
                self.speakPage(self.pageIndex + 1)
            }
        }
        speakPage(pageIndex)
    }

    func stopSpeech() {
        speech.stop()
        isSpeaking = false
        speakingPaused = false
    }

    private func speakPage(_ index: Int) {
        guard index >= 0, index < document.pageCount,
              let page = document.page(at: index),
              let text = page.string?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else {
            stopSpeech()
            return
        }
        pageIndex = index
        speech.speak(text)
    }

    // MARK: - 页面管理

    /// 页面操作撤销栈（记录逆操作，上限 50）。
    private enum PageOp {
        case deleted(page: PDFPage, index: Int)
        case moved(from: Int, to: Int)
        case rotated(page: PDFPage, previousRotation: Int)
        /// v0.9.45 O-18：一次插入的连续页段；保留源文档强引用直到撤销/模型释放。
        case insertedPages(count: Int, index: Int, source: PDFDocument,
                           previousPageIndex: Int, previousDirty: Bool,
                           previousStatusNote: String?)
    }
    private var pageUndoStack: [PageOp] = []
    var canUndoPage: Bool { !pageUndoStack.isEmpty }

    var pageCount: Int { document.pageCount }

    func rotatePage(_ index: Int) {
        guard let page = document.page(at: index) else { return }
        let previous = page.rotation
        page.rotation = (previous + 90) % 360
        pageUndoStack.append(.rotated(page: page, previousRotation: previous))
        markChanged()
    }

    func deletePage(_ index: Int) {
        guard document.pageCount > 1, let page = document.page(at: index) else { return }
        document.removePage(at: index)
        pageUndoStack.append(.deleted(page: page, index: index))
        pageIndex = min(pageIndex, document.pageCount - 1)
        invalidateThumbnails(after: index)
        markChanged()
    }

    func movePage(from: Int, to: Int) {
        guard from != to, from >= 0, from < document.pageCount,
              to >= 0, to < document.pageCount,
              let page = document.page(at: from) else { return }
        document.removePage(at: from)
        document.insert(page, at: to)
        pageUndoStack.append(.moved(from: from, to: to))
        invalidateThumbnails()
        markChanged()
    }

    /// 提取单页为新 PDF（落面板选的位置）。
    func extractPage(_ index: Int, to url: URL) -> Bool {
        guard let page = document.page(at: index) else { return false }
        let out = PDFDocument()
        out.insert(page, at: 0)
        return out.write(to: url)
    }

    /// 把另一份 PDF 的指定页（0-based，按顺序）插入到 0-based 槽位（v0.9.45 O-18）。
    /// 仅修改内存文档；源文档被 undo 记录强引用保留。失败（越界/超上限/页缺失）零改。
    @discardableResult
    func insertPages(from source: PDFDocument, indices: [Int], at insertionIndex: Int) -> Int? {
        guard source !== document, !indices.isEmpty else { return nil }
        let targetCount = document.pageCount
        guard insertionIndex >= 0, insertionIndex <= targetCount else { return nil }
        guard indices.count <= PDFPageInsertCore.maxSelectedPages else { return nil }
        guard targetCount + indices.count <= PDFPageInsertCore.maxPagesPerDocument else { return nil }
        var pages: [PDFPage] = []
        pages.reserveCapacity(indices.count)
        for sourceIndex in indices {
            guard sourceIndex >= 0, sourceIndex < source.pageCount,
                  let page = source.page(at: sourceIndex) else { return nil }
            pages.append(page)
        }
        let previousPageIndex = pageIndex
        let previousDirty = hasUnsavedChanges
        let previousStatusNote = statusNote
        for (offset, page) in pages.enumerated() {
            document.insert(page, at: insertionIndex + offset)
        }
        let inserted = pages.count
        pageIndex = PDFPageInsertCore.adjustedPageIndex(
            current: previousPageIndex, insertionIndex: insertionIndex,
            insertedCount: inserted, newPageCount: document.pageCount)
        pageUndoStack.append(.insertedPages(
            count: inserted, index: insertionIndex, source: source,
            previousPageIndex: previousPageIndex, previousDirty: previousDirty,
            previousStatusNote: previousStatusNote))
        invalidateThumbnails(after: insertionIndex)
        markChanged()
        flash(String(localized: "Inserted \(inserted) page(s)"))
        return inserted
    }

    /// 保存失败时回滚最近一次插入（v0.9.45 O-18）：只接受栈顶的 `insertedPages`，
    /// 移除页段并恢复插入前的页码/脏标记/提示，保持"零变化"。
    @discardableResult
    func rollbackLastInsertedPages() -> Bool {
        guard let last = pageUndoStack.last else { return false }
        guard case .insertedPages(let count, let index, _, let previousPageIndex,
                                  let previousDirty, let previousStatusNote) = last else {
            return false
        }
        guard let range = PDFPageInsertCore.undoRange(
            pageCount: document.pageCount, count: count, index: index) else {
            return false
        }
        for pageNumber in range.reversed() {
            document.removePage(at: pageNumber)
        }
        pageUndoStack.removeLast()
        pageIndex = min(max(previousPageIndex, 0), max(0, document.pageCount - 1))
        hasUnsavedChanges = previousDirty
        annotationCount = Self.totalAnnotations(of: document)
        invalidateThumbnails(after: index)
        statusNote = previousStatusNote
        return true
    }

    @discardableResult
    func undoPageOperation() -> Bool {
        guard let op = pageUndoStack.popLast() else { return false }
        switch op {
        case .deleted(let page, let index):
            document.insert(page, at: min(index, document.pageCount))
        case .moved(let from, let to):
            // 逆操作：把 now-at-to 的页面搬回 from。
            if let page = document.page(at: to) {
                document.removePage(at: to)
                document.insert(page, at: from)
            }
        case .rotated(let page, let previousRotation):
            page.rotation = previousRotation
        case .insertedPages(let count, let index, _, _, _, _):
            guard let range = PDFPageInsertCore.undoRange(
                pageCount: document.pageCount, count: count, index: index) else {
                return false
            }
            for pageNumber in range.reversed() {
                document.removePage(at: pageNumber)
            }
            pageIndex = PDFPageInsertCore.pageIndexAfterRemoval(
                current: pageIndex, range: range,
                remainingPageCount: document.pageCount)
        }
        invalidateThumbnails()
        markChanged()
        return true
    }

    private func invalidateThumbnails(after index: Int? = nil) {
        if let index {
            for key in thumbnailCache.keys where key >= index { thumbnailCache[key] = nil }
        } else {
            thumbnailCache.removeAll()
        }
    }

    // MARK: - 保存

    /// PDF 多来自临时下载文件，保存统一走另存面板（写回会落进临时目录拿不到）。
    func save(to url: URL) -> Bool {
        let ok = document.write(to: url)
        if ok {
            hasUnsavedChanges = false
            flash(String(localized: "Saved → \(url.lastPathComponent)"))
        } else {
            flash(String(localized: "Save failed"))
        }
        return ok
    }

    // MARK: - 视图指令通道（跳转/选区/便签落点——不经 NotificationCenter，
    // 多标签各开各的 PDF 时广播会串台；视图 attach 进来，指令直达自己的 PDFView）

    weak var attachedView: PDFWorkbenchMouseView?

    func requestGoToPage(_ index: Int) {
        attachedView?.goToPageInDocument(index)
    }

    func requestGoToDestination(_ destination: PDFDestination) {
        attachedView?.go(to: destination)
    }

    func requestSelect(_ selection: PDFSelection) {
        attachedView?.setCurrentSelection(selection, animate: true)
        attachedView?.go(to: selection)
    }

    /// 关掉查找时清掉选区高亮。
    func clearSearchSelection() {
        attachedView?.setCurrentSelection(nil, animate: false)
    }

    /// 当前选区文本 + 起始页号（选区上白板用；无选区返回 nil）。
    func currentSelectionWithPage() -> (text: String, pageIndex: Int)? {
        guard let selection = attachedView?.currentSelection,
              let text = selection.string, !text.isEmpty else { return nil }
        let page = selection.pages.first ?? attachedView?.currentPage
        let index = (page.flatMap { document.index(for: $0) }) ?? pageIndex
        return (text, index)
    }

    /// 便签落点（视图层点击 → 输入层 → addNote）。
    struct PendingNote: Equatable {
        let pageIndex: Int
        let point: CGPoint
    }
    @Published var pendingNote: PendingNote?

    // MARK: - 私有

    private func markChanged() {
        hasUnsavedChanges = true
        annotationCount = Self.totalAnnotations(of: document)
    }

    private func flash(_ text: String) {
        statusNote = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            if self?.statusNote == text { self?.statusNote = nil }
        }
    }
}

/// 合成器收口（v0.8.20）：delegate 需要 NSObject 继承——独立小类持有
/// AVSpeechSynthesizer，onFinish 回调给 model（model 不必继承 NSObject）。
/// @MainActor 隔离（合成器主线程使用惯例）+ 显式unchecked Sendable 存储仅内部。
@MainActor
final class SpeechCoordinator: NSObject, AVSpeechSynthesizerDelegate {
    // delegate 回调可能来自任意线程——nonisolated 转发主 actor。
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer,
                                       didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.onFinish?() }
    }
    private let synthesizer = AVSpeechSynthesizer()
    var onFinish: (() -> Void)?

    func speak(_ text: String) {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: Locale.current.identifier)
        synthesizer.delegate = self
        synthesizer.speak(utterance)
    }

    func pause() { synthesizer.pauseSpeaking(at: .word) }
    func resume() { synthesizer.continueSpeaking() }
    func stop() { synthesizer.stopSpeaking(at: .immediate) }

}

/// 当前打开的 PDF 工作台（v0.9.6 件 7-2）：桥的 `/pdf/form` 用它驱动
/// 勾选/单选/下拉并保存；只保留最近一个 viewer，窗口关闭后 weak 自动失效。
@MainActor
final class PDFWorkbenchRegistry {
    static let shared = PDFWorkbenchRegistry()
    private(set) weak var model: PDFWorkbenchModel?
    private(set) var fileURL: URL?

    private init() {}

    func register(_ model: PDFWorkbenchModel, fileURL: URL) {
        self.model = model
        self.fileURL = fileURL
    }

    /// 关闭 PDF 标签时清掉指向该文件的登记（模型仍被视图状态短暂保留时
    /// `/pdf/pages` 也应立即报告 no-open-pdf）。
    func unregister(fileURL: URL) {
        let target = fileURL.standardizedFileURL.path
        guard self.fileURL?.standardizedFileURL.path == target else { return }
        model = nil
        self.fileURL = nil
    }
}
