import Foundation

/// OpenRaster（`.ora`）纯逻辑（v0.9.29 ⑥-1）：stack.xml 构建/解析、混合模式映射、
/// 路径安全与导入计划。Foundation-only，进 tests/run.sh。
nonisolated enum OpenRasterCore {
    static let mimetype = "image/openraster"
    static let stackPath = "stack.xml"
    static let mergedPath = "mergedimage.png"
    static let dataPrefix = "data/"
    static let maxLayers = 100
    static let maxDepth = 8
    static let maxImportPixels = 100_000_000
    static let maxStackBytes = 2_000_000
    static let maxLayerBytes = 100 * 1024 * 1024
    static let maxTotalBytes = 1024 * 1024 * 1024

    enum Failure: Error, Equatable {
        case invalidMimetype
        case missingMimetype
        case missingStack
        case stackTooLarge
        case malformedXML(String)
        case badRoot
        case missingCanvas
        case canvasMismatch
        case tooManyPixels
        case tooManyLayers
        case tooDeep
        case unknownElement(String)
        case missingName(String)
        case missingSource(String)
        case unsafePath(String)
        case emptyStack
        case unsafeZipEntry(String)
        case missingLayer(String)
    }

    struct Node: Equatable, Sendable {
        enum Kind: Equatable, Sendable {
            case layer
            case group
        }
        var kind: Kind
        var name: String
        var src: String?
        var x: Double?
        var y: Double?
        var opacity: Double = 1
        var visible: Bool = true
        var compositeOp: String = "svg:normal"
        var children: [Node] = []
    }

    struct Stack: Equatable, Sendable {
        var name: String?
        var nodes: [Node]
        var warnings: [String] = []
    }

    struct ParsedDocument: Equatable, Sendable {
        var width: Double
        var height: Double
        var name: String?
        var stack: Stack
    }

    struct ImportPlan: Equatable, Sendable {
        var manifest: ImageEditorProjectManifest
        var layerSources: [UUID: String]
        var warnings: [String]
    }

    // MARK: - 混合模式

    static func compositeOp(for blend: ImageEditorBlend) -> String {
        switch blend {
        case .normal: return "svg:normal"
        case .darken: return "svg:darken"
        case .multiply: return "svg:multiply"
        case .colorBurn: return "svg:color-burn"
        case .lighten: return "svg:lighten"
        case .screen: return "svg:screen"
        case .colorDodge: return "svg:color-dodge"
        case .overlay: return "svg:overlay"
        case .softLight: return "svg:soft-light"
        case .hardLight: return "svg:hard-light"
        case .difference: return "svg:difference"
        case .exclusion: return "svg:exclusion"
        case .hue: return "svg:hue"
        case .saturation: return "svg:saturation"
        case .color: return "svg:color"
        case .luminosity: return "svg:luminosity"
        case .add: return "svg:plus-lighter"
        case .linearBurn, .subtract, .divide,
             .vividLight, .linearLight, .pinLight, .hardMix:
            return "svg:normal"
        }
    }

    /// 返回 (ImageEditorBlend, 未知 op 时的 warning)。
    static func blend(forCompositeOp raw: String) -> (blend: ImageEditorBlend, warning: String?) {
        let op = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch op {
        case "", "svg:normal": return (.normal, nil)
        case "svg:darken": return (.darken, nil)
        case "svg:multiply": return (.multiply, nil)
        case "svg:color-burn": return (.colorBurn, nil)
        case "svg:lighten": return (.lighten, nil)
        case "svg:screen": return (.screen, nil)
        case "svg:color-dodge": return (.colorDodge, nil)
        case "svg:overlay": return (.overlay, nil)
        case "svg:soft-light": return (.softLight, nil)
        case "svg:hard-light": return (.hardLight, nil)
        case "svg:difference": return (.difference, nil)
        case "svg:exclusion": return (.exclusion, nil)
        case "svg:hue": return (.hue, nil)
        case "svg:saturation": return (.saturation, nil)
        case "svg:color": return (.color, nil)
        case "svg:luminosity": return (.luminosity, nil)
        case "svg:plus-lighter": return (.add, nil)
        default:
            return (.normal, "Unknown composite-op '\(raw)' — falling back to normal")
        }
    }

    // MARK: - 名称 / 路径安全

    static func sanitizedLayerName(_ raw: String) -> String {
        let scalars = raw.unicodeScalars.filter {
            !CharacterSet.controlCharacters.contains($0)
        }
        let cleaned = String(String.UnicodeScalarView(scalars))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let truncated = String(cleaned.prefix(120))
        return truncated.isEmpty ? "Layer" : truncated
    }

    static func escapeXML(_ raw: String) -> String {
        raw.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }

    /// 只允许 `data/` 下的相对 PNG 路径；拒绝绝对路径/反斜杠/`..`/空段/非 png。
    static func sanitizedDataPath(_ raw: String?) -> String? {
        guard let raw, !raw.isEmpty, !raw.hasPrefix("/"), !raw.contains("\\"),
              !raw.contains("\0"), !raw.contains(":"),
              raw.hasPrefix(dataPrefix) else { return nil }
        let components = raw.split(separator: "/", omittingEmptySubsequences: false)
        guard components.count >= 2, components.first.map(String.init) == "data" else { return nil }
        for component in components {
            let text = String(component)
            guard !text.isEmpty, text != ".", text != ".." else { return nil }
        }
        guard raw.lowercased().hasSuffix(".png") else { return nil }
        let file = String(components.last ?? "")
        guard file.count > 4 else { return nil }
        return raw
    }

    static func isSafeZipEntry(_ raw: String) -> Bool {
        guard !raw.isEmpty, !raw.hasPrefix("/"), !raw.contains("\\"),
              !raw.contains("\0") else { return false }
        var trimmed = raw
        if trimmed.hasSuffix("/") { trimmed.removeLast() }
        guard !trimmed.isEmpty else { return false }
        for component in trimmed.split(separator: "/", omittingEmptySubsequences: false) {
            let text = String(component)
            if text.isEmpty || text == "." || text == ".." { return false }
        }
        return true
    }

    // MARK: - XML 构建

    static func formatNumber(_ value: Double) -> String {
        let v = value.isFinite ? value : 0
        if abs(v - v.rounded()) < 1e-6 { return String(Int(v.rounded())) }
        var text = String(format: "%.4f", v)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text
    }

    private static func attrString(_ pairs: [(String, String)]) -> String {
        pairs.map { "\($0.0)=\"\(escapeXML($0.1))\"" }.joined(separator: " ")
    }

    private static func nodeXML(_ node: Node, indent: String) -> String {
        let name = sanitizedLayerName(node.name)
        let visibility = node.visible ? "visible" : "hidden"
        let opacity = formatNumber(min(1, max(0, node.opacity)))
        if node.kind == .group {
            var attrs: [(String, String)] = [
                ("name", name), ("visibility", visibility), ("opacity", opacity),
            ]
            if let x = node.x { attrs.append(("x", formatNumber(x))) }
            if let y = node.y { attrs.append(("y", formatNumber(y))) }
            let head = indent + "<stack " + attrString(attrs) + ">"
            let children = node.children.map { nodeXML($0, indent: indent + "  ") }
            return ([head] + children + [indent + "</stack>"]).joined(separator: "\n")
        }
        let src = node.src ?? ""
        let attrs: [(String, String)] = [
            ("name", name),
            ("src", src),
            ("x", formatNumber(node.x ?? 0)),
            ("y", formatNumber(node.y ?? 0)),
            ("opacity", opacity),
            ("visibility", visibility),
            ("composite-op", node.compositeOp.isEmpty ? "svg:normal" : node.compositeOp),
        ]
        return indent + "<layer " + attrString(attrs) + "/>"
    }

    static func stackXML(width: Double, height: Double, name: String,
                         nodes: [Node]) -> String {
        let rootAttrs = attrString([
            ("version", "0.0.3"),
            ("w", formatNumber(width)),
            ("h", formatNumber(height)),
            ("name", sanitizedLayerName(name)),
        ])
        let body = nodes.map { nodeXML($0, indent: "    ") }.joined(separator: "\n")
        let lines = [
            "<?xml version=\"1.0\" encoding=\"UTF-8\"?>",
            "<image \(rootAttrs)>",
            "  <stack>",
        ] + (body.isEmpty ? [] : [body]) + [
            "  </stack>",
            "</image>",
        ]
        return lines.joined(separator: "\n")
    }

    // MARK: - XML 解析

    private final class ParserDelegate: NSObject, XMLParserDelegate {
        let expectedWidth: Double
        let expectedHeight: Double
        var imageSeen = false
        var rootStackSeen = false
        var width: Double = 0
        var height: Double = 0
        var rootName: String?
        var rootStackName: String?
        var rootNodes: [Node] = []
        var stackDepth = 0
        var layerCount = 0
        var warnings: [String] = []
        var failure: OpenRasterCore.Failure?

        final class Frame {
            let isRoot: Bool
            let group: OpenRasterCore.Node?
            var children: [OpenRasterCore.Node] = []
            init(isRoot: Bool, group: OpenRasterCore.Node?) {
                self.isRoot = isRoot
                self.group = group
            }
        }
        var frames: [Frame] = []

        init(expectedWidth: Double, expectedHeight: Double) {
            self.expectedWidth = expectedWidth
            self.expectedHeight = expectedHeight
        }

        func fail(_ error: OpenRasterCore.Failure) {
            if failure == nil { failure = error }
        }

        private func double(_ attrs: [String: String], _ key: String) throws -> Double? {
            guard let raw = attrs[key] else { return nil }
            guard let value = Double(raw.trimmingCharacters(in: .whitespacesAndNewlines)),
                  value.isFinite else {
                throw OpenRasterCore.Failure.malformedXML("invalid \(key)")
            }
            return value
        }

        private func visibility(_ attrs: [String: String]) -> Bool {
            attrs["visibility"]?.lowercased() != "hidden"
        }

        func parser(_ parser: XMLParser, didStartElement elementName: String,
                    namespaceURI: String?, qualifiedName qName: String?,
                    attributes attributeDict: [String: String] = [:]) {
            guard failure == nil else { return }
            do {
                switch elementName {
                case "image":
                    guard !imageSeen else { throw OpenRasterCore.Failure.badRoot }
                    imageSeen = true
                    guard let w = try double(attributeDict, "w"),
                          let h = try double(attributeDict, "h"),
                          w > 0, h > 0 else {
                        throw OpenRasterCore.Failure.missingCanvas
                    }
                    width = w
                    height = h
                    if expectedWidth > 0, abs(w - expectedWidth) > 0.001 {
                        throw OpenRasterCore.Failure.canvasMismatch
                    }
                    if expectedHeight > 0, abs(h - expectedHeight) > 0.001 {
                        throw OpenRasterCore.Failure.canvasMismatch
                    }
                    if w * h > Double(OpenRasterCore.maxImportPixels) {
                        throw OpenRasterCore.Failure.tooManyPixels
                    }
                    if let rawName = attributeDict["name"] {
                        rootName = OpenRasterCore.sanitizedLayerName(rawName)
                    }
                case "stack":
                    guard imageSeen else { throw OpenRasterCore.Failure.badRoot }
                    if frames.isEmpty {
                        guard !rootStackSeen else { throw OpenRasterCore.Failure.badRoot }
                        rootStackSeen = true
                        if let raw = attributeDict["name"] {
                            rootStackName = OpenRasterCore.sanitizedLayerName(raw)
                        }
                        frames.append(Frame(isRoot: true, group: nil))
                    } else {
                        let depth = frames.count
                        guard depth <= OpenRasterCore.maxDepth else {
                            throw OpenRasterCore.Failure.tooDeep
                        }
                        let opacity = try double(attributeDict, "opacity") ?? 1
                        var group = Node(kind: .group,
                                         name: OpenRasterCore.sanitizedLayerName(
                                            attributeDict["name"] ?? "Group"),
                                         opacity: min(1, max(0, opacity)),
                                         visible: visibility(attributeDict))
                        group.x = try double(attributeDict, "x")
                        group.y = try double(attributeDict, "y")
                        frames.append(Frame(isRoot: false, group: group))
                    }
                case "layer":
                    guard !frames.isEmpty else { throw OpenRasterCore.Failure.badRoot }
                    guard layerCount < OpenRasterCore.maxLayers else {
                        throw OpenRasterCore.Failure.tooManyLayers
                    }
                    let rawName = attributeDict["name"]
                        ?? ""
                    guard !rawName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                        throw OpenRasterCore.Failure.missingName("layer")
                    }
                    guard let rawSrc = attributeDict["src"], !rawSrc.isEmpty else {
                        throw OpenRasterCore.Failure.missingSource(rawName)
                    }
                    guard let src = OpenRasterCore.sanitizedDataPath(rawSrc) else {
                        throw OpenRasterCore.Failure.unsafePath(rawSrc)
                    }
                    let opacity = try double(attributeDict, "opacity") ?? 1
                    let rawOp = attributeDict["composite-op"] ?? "svg:normal"
                    let mapped = OpenRasterCore.blend(forCompositeOp: rawOp)
                    if let warning = mapped.warning { warnings.append(warning) }
                    var node = Node(kind: .layer,
                                    name: OpenRasterCore.sanitizedLayerName(rawName),
                                    src: src,
                                    opacity: min(1, max(0, opacity)),
                                    visible: visibility(attributeDict),
                                    compositeOp: OpenRasterCore.compositeOp(for: mapped.blend))
                    node.x = try double(attributeDict, "x") ?? 0
                    node.y = try double(attributeDict, "y") ?? 0
                    layerCount += 1
                    frames[frames.count - 1].children.append(node)
                default:
                    throw OpenRasterCore.Failure.unknownElement(elementName)
                }
            } catch let error as OpenRasterCore.Failure {
                fail(error)
            } catch {
                fail(.malformedXML(error.localizedDescription))
            }
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String,
                    namespaceURI: String?, qualifiedName qName: String?) {
            guard failure == nil else { return }
            if elementName == "stack" {
                guard let frame = frames.popLast() else {
                    fail(.badRoot)
                    return
                }
                if frame.isRoot {
                    rootNodes = frame.children
                } else {
                    guard var group = frame.group, !frames.isEmpty else {
                        fail(.badRoot)
                        return
                    }
                    group.children = frame.children
                    frames[frames.count - 1].children.append(group)
                }
            }
        }

        func parser(_ parser: XMLParser, parseErrorOccurred parseError: Error) {
            fail(.malformedXML(parseError.localizedDescription))
        }
    }

    static func parseDocument(_ data: Data) throws -> ParsedDocument {
        if data.count > maxStackBytes { throw Failure.stackTooLarge }
        let delegate = ParserDelegate(expectedWidth: 0, expectedHeight: 0)
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        let ok = parser.parse()
        if let failure = delegate.failure { throw failure }
        guard ok, delegate.imageSeen, delegate.rootStackSeen,
              delegate.frames.isEmpty else {
            throw Failure.malformedXML(parser.parserError?.localizedDescription ?? "stack.xml missing or invalid")
        }
        let stack = Stack(name: delegate.rootStackName, nodes: delegate.rootNodes,
                          warnings: delegate.warnings)
        return ParsedDocument(width: delegate.width, height: delegate.height,
                              name: delegate.rootName, stack: stack)
    }

    static func parseStackXML(_ data: Data, canvasWidth: Double = 0,
                              canvasHeight: Double = 0) throws -> Stack {
        if data.count > maxStackBytes { throw Failure.stackTooLarge }
        let delegate = ParserDelegate(expectedWidth: canvasWidth, expectedHeight: canvasHeight)
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        let ok = parser.parse()
        if let failure = delegate.failure { throw failure }
        guard ok, delegate.imageSeen, delegate.rootStackSeen,
              delegate.frames.isEmpty else {
            throw Failure.malformedXML(parser.parserError?.localizedDescription ?? "stack.xml missing or invalid")
        }
        return Stack(name: delegate.rootStackName, nodes: delegate.rootNodes,
                     warnings: delegate.warnings)
    }

    // MARK: - 导入计划

    static func planImport(stack: Stack, canvasWidth: Double,
                           canvasHeight: Double) throws -> ImportPlan {
        guard canvasWidth.isFinite, canvasHeight.isFinite,
              canvasWidth > 0, canvasHeight > 0 else {
            throw Failure.missingCanvas
        }
        if canvasWidth * canvasHeight > Double(maxImportPixels) {
            throw Failure.tooManyPixels
        }
        var layers: [ImageEditorProjectManifest.LayerRecord] = []
        var groups: [ImageEditorProjectManifest.GroupRecord] = []
        var layerSources: [UUID: String] = [:]
        var warnings = stack.warnings

        func visit(_ nodes: [Node], groupID: UUID?, depth: Int) throws {
            guard depth <= maxDepth else { throw Failure.tooDeep }
            for node in nodes {
                switch node.kind {
                case .layer:
                    guard layers.count < maxLayers else { throw Failure.tooManyLayers }
                    guard let rawSrc = node.src else {
                        throw Failure.missingSource(node.name)
                    }
                    guard let src = sanitizedDataPath(rawSrc) else {
                        throw Failure.unsafePath(rawSrc)
                    }
                    let mapped = blend(forCompositeOp: node.compositeOp)
                    if let warning = mapped.warning { warnings.append(warning) }
                    let id = UUID()
                    var record = ImageEditorProjectManifest.LayerRecord(
                        id: id, name: sanitizedLayerName(node.name))
                    record.visible = node.visible
                    record.opacity = min(1, max(0, node.opacity))
                    record.blend = mapped.blend.rawValue
                    record.offsetX = node.x ?? 0
                    record.offsetY = node.y ?? 0
                    record.groupID = groupID
                    layers.append(record)
                    layerSources[id] = src
                case .group:
                    let gid = UUID()
                    let record = ImageEditorProjectManifest.GroupRecord(
                        id: gid, name: sanitizedLayerName(node.name),
                        visible: node.visible)
                    groups.append(record)
                    if abs(node.opacity - 1) > 0.001 {
                        warnings.append("Group opacity is not supported by this editor — kept at 1")
                    }
                    try visit(node.children, groupID: gid, depth: depth + 1)
                }
            }
        }
        try visit(stack.nodes, groupID: nil, depth: 0)
        guard let first = layers.first else { throw Failure.emptyStack }
        var manifest = ImageEditorProjectManifest(
            canvasWidth: canvasWidth, canvasHeight: canvasHeight,
            activeLayerID: first.id, layers: layers, groups: groups)
        manifest.workingSpace = "sRGB"
        manifest.bitDepth = 8
        return ImportPlan(manifest: manifest, layerSources: layerSources, warnings: warnings)
    }
}
