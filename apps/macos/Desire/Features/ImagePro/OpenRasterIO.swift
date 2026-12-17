import CoreGraphics
import Foundation
import ImageIO

/// OpenRaster（`.ora`）导入/导出 IO（v0.9.29 ⑥-1）：zip 包读写、
/// stack.xml 解析/构建、PNG 图层编码/解码。覆盖前留 `.ora.bak`。
@MainActor
enum OpenRasterIO {
    struct ExportResult {
        var layers: Int
        var groups: Int
        var flattenedGroups: Int
        var skipped: Int
        var warnings: [String]
        var downgradedTo8Bit: Bool
        /// 结构化降级摘要（v0.9.32 I-02）。
        var notices: [ImageExportIntegrityCore.Notice] = []
    }

    struct Loaded {
        var manifest: ImageEditorProjectManifest
        var bitmaps: [UUID: CGImage]
        var groups: [UUID: ImageEditorDocument.LayerGroup]
        var warnings: [String]
    }

    enum IOError: LocalizedError {
        case noImage
        case zipFailed(String)
        case missingMimetype
        case invalidMimetype
        case missingStack
        case missingLayer(String)
        case writeFailed

        var errorDescription: String? {
            switch self {
            case .noImage: return "Could not render the document for OpenRaster export."
            case .zipFailed(let message): return "OpenRaster archive failed: \(message)"
            case .missingMimetype: return "Not an OpenRaster file (missing mimetype)."
            case .invalidMimetype: return "Not an OpenRaster file (mimetype must be image/openraster)."
            case .missingStack: return "OpenRaster file is missing stack.xml."
            case .missingLayer(let src): return "OpenRaster layer is missing or unreadable: \(src)"
            case .writeFailed: return "Could not write the OpenRaster file."
            }
        }
    }

    // MARK: - 导出

    static func export(document: ImageEditorDocument,
                       to url: URL) throws -> ExportResult {
        let fm = FileManager.default
        let canvas = document.canvasSize
        let fullWidth = max(1, Int(canvas.width.rounded()))
        let fullHeight = max(1, Int(canvas.height.rounded()))
        // 非破坏裁剪一致性（v0.9.30 ⑥-1）：ORA 的 stack 画布、图层位图/偏移与
        // mergedimage 全部按同一 cropRect 输出，不再出现“合成图裁了、图层没裁”。
        let cropRect = document.cropRect.map { $0.integral }
        let width = cropRect.map { max(1, Int($0.width.rounded())) } ?? fullWidth
        let height = cropRect.map { max(1, Int($0.height.rounded())) } ?? fullHeight
        guard width > 0, height > 0 else { throw IOError.noImage }
        let tmpRoot = fm.temporaryDirectory
            .appendingPathComponent("desire-ora-\(UUID().uuidString)")
        let work = tmpRoot.appendingPathComponent("work")
        let outZip = tmpRoot.appendingPathComponent("out.ora")
        let dataDir = work.appendingPathComponent("data")
        defer { try? fm.removeItem(at: tmpRoot) }
        try fm.createDirectory(at: dataDir, withIntermediateDirectories: true)
        try Data(OpenRasterCore.mimetype.utf8)
            .write(to: work.appendingPathComponent("mimetype"))

        var warnings: [String] = []
        var noticeCodes: [ImageExportIntegrityCore.NoticeCode] = []
        let downgraded = document.pixelFormat.clampedBitDepth >= 16
        if downgraded {
            warnings.append("16-bit document downgraded to 8-bit PNG layers")
            noticeCodes.append(.bitDepthDowngraded)
        }
        var nodes: [OpenRasterCore.Node] = []
        var layerIndex = 0
        var skipped = 0
        var groups = 0
        var flattenedGroups = 0
        var processedGroups = Set<UUID>()
        var flattenedGroupIDs = Set<UUID>()
        let all = document.layers
        var index = 0
        while index < all.count {
            let layer = all[index]
            if let groupID = layer.groupID, let group = document.groups[groupID],
               !processedGroups.contains(groupID), !flattenedGroupIDs.contains(groupID) {
                let memberIndices = all.indices.filter { all[$0].groupID == groupID }
                let contiguous = !memberIndices.isEmpty
                    && memberIndices == Array(memberIndices.first!...memberIndices.last!)
                if contiguous, memberIndices.first == index {
                    var children: [OpenRasterCore.Node] = []
                    for memberIndex in memberIndices {
                        if let node = appendNode(
                            for: all[memberIndex], document: document, namePrefix: nil,
                            cropRect: cropRect,
                            work: work, layerIndex: &layerIndex, skipped: &skipped,
                            warnings: &warnings, noticeCodes: &noticeCodes) {
                            children.append(node)
                        }
                    }
                    if !children.isEmpty {
                        var groupNode = OpenRasterCore.Node(
                            kind: .group,
                            name: OpenRasterCore.sanitizedLayerName(group.name),
                            visible: group.isVisible)
                        groupNode.children = children
                        nodes.append(groupNode)
                        groups += 1
                    }
                    processedGroups.insert(groupID)
                    index = memberIndices.last! + 1
                    continue
                }
                flattenedGroupIDs.insert(groupID)
                flattenedGroups += 1
            }
            let prefix = layer.groupID.flatMap { id in
                flattenedGroupIDs.contains(id) ? document.groups[id]?.name : nil
            }
            if let node = appendNode(for: layer, document: document, namePrefix: prefix,
                                     cropRect: cropRect,
                                     work: work, layerIndex: &layerIndex,
                                     skipped: &skipped, warnings: &warnings,
                                     noticeCodes: &noticeCodes) {
                nodes.append(node)
            }
            index += 1
        }
        guard layerIndex > 0, !nodes.isEmpty else { throw IOError.noImage }
        let imageName = url.deletingPathExtension().lastPathComponent
        let xml = OpenRasterCore.stackXML(width: Double(width), height: Double(height),
                                          name: imageName, nodes: nodes)
        try Data(xml.utf8).write(to: work.appendingPathComponent(OpenRasterCore.stackPath))
        guard let composite = document.composite(),
              let merged = document.croppedForExport(composite) as CGImage? else {
            throw IOError.noImage
        }
        try ImageTransforms.save(merged,
                                 to: work.appendingPathComponent(OpenRasterCore.mergedPath),
                                 options: .default, sourceProperties: nil)
        let zip = URL(fileURLWithPath: "/usr/bin/zip")
        try runProcess(zip, ["-X", "-0", outZip.path, "mimetype"], cwd: work)
        try runProcess(zip, ["-X", "-r", outZip.path,
                             OpenRasterCore.stackPath, "data", OpenRasterCore.mergedPath],
                       cwd: work)
        try runProcess(URL(fileURLWithPath: "/usr/bin/unzip"),
                       ["-t", outZip.path], cwd: work)
        if fm.fileExists(atPath: url.path) {
            let backup = url.deletingPathExtension().appendingPathExtension("ora.bak")
            try? fm.removeItem(at: backup)
            try? fm.copyItem(at: url, to: backup)
        }
        try? fm.removeItem(at: url)
        try fm.moveItem(at: outZip, to: url)
        return ExportResult(layers: layerIndex, groups: groups,
                            flattenedGroups: flattenedGroups, skipped: skipped,
                            warnings: warnings, downgradedTo8Bit: downgraded,
                            notices: ImageExportIntegrityCore.aggregate(noticeCodes))
    }

    private static func appendNode(for layer: ImageEditorLayer,
                                   document: ImageEditorDocument,
                                   namePrefix: String?,
                                   cropRect: CGRect?,
                                   work: URL,
                                   layerIndex: inout Int,
                                   skipped: inout Int,
                                   warnings: inout [String],
                                   noticeCodes: inout [ImageExportIntegrityCore.NoticeCode])
        -> OpenRasterCore.Node? {
        if layer.isAdjustment {
            skipped += 1
            warnings.append("Adjustment layer \"\(layer.name)\" was skipped")
            noticeCodes.append(.adjustmentSkipped)
            return nil
        }
        guard let bitmap = document.bitmap(for: layer.id) else {
            skipped += 1
            warnings.append("Layer \"\(layer.name)\" has no pixels and was skipped")
            noticeCodes.append(.layerSkipped)
            return nil
        }
        var exportBitmap = bitmap
        var exportX = layer.offset.width
        var exportY = layer.offset.height
        if let cropRect {
            let layerRect = CGRect(x: layer.offset.width, y: layer.offset.height,
                                   width: CGFloat(bitmap.width), height: CGFloat(bitmap.height))
            let visible = layerRect.intersection(cropRect)
            guard visible.width >= 1, visible.height >= 1 else {
                skipped += 1
                warnings.append("Layer \"\(layer.name)\" is outside the crop area and was skipped")
                noticeCodes.append(.cropLayerSkipped)
                return nil
            }
            let local = CGRect(x: visible.minX - layerRect.minX,
                               y: visible.minY - layerRect.minY,
                               width: visible.width, height: visible.height).integral
            let bounded = local.intersection(CGRect(x: 0, y: 0,
                                                    width: CGFloat(bitmap.width),
                                                    height: CGFloat(bitmap.height)))
            guard bounded.width >= 1, bounded.height >= 1,
                  let cropped = bitmap.cropping(to: bounded) else {
                skipped += 1
                warnings.append("Layer \"\(layer.name)\" could not be cropped and was skipped")
                noticeCodes.append(.cropLayerSkipped)
                return nil
            }
            exportBitmap = cropped
            exportX = layer.offset.width + bounded.minX - cropRect.minX
            exportY = layer.offset.height + bounded.minY - cropRect.minY
        }
        let fileName = "layer-\(layerIndex + 1).png"
        let src = OpenRasterCore.dataPrefix + fileName
        let dest = work.appendingPathComponent(OpenRasterCore.dataPrefix + fileName)
        do {
            try ImageTransforms.save(exportBitmap, to: dest, options: .default,
                                     sourceProperties: nil)
        } catch {
            skipped += 1
            warnings.append("Layer \"\(layer.name)\" PNG encoding failed: \(error.localizedDescription)")
            noticeCodes.append(.layerSkipped)
            return nil
        }
        layerIndex += 1
        let op = OpenRasterCore.compositeOp(for: layer.blend)
        if layer.blend != .normal, op == "svg:normal" {
            warnings.append("Blend mode \(layer.blend.rawValue) has no OpenRaster equivalent — using normal")
            noticeCodes.append(.blendModeFallback)
        }
        if layer.hasMask || layer.vectorMask != nil {
            warnings.append("Layer \"\(layer.name)\" mask is not exported to OpenRaster")
            noticeCodes.append(.maskOmitted)
        }
        let displayName = namePrefix.map { "\($0) / \(layer.name)" } ?? layer.name
        return OpenRasterCore.Node(
            kind: .layer,
            name: displayName,
            src: src,
            x: Double(exportX),
            y: Double(exportY),
            opacity: min(1, max(0, layer.opacity)),
            visible: layer.isVisible,
            compositeOp: op)
    }

    private static func runProcess(_ executable: URL, _ arguments: [String],
                                   cwd: URL? = nil) throws {
        let output = try ProcessTimeout.run(executable: executable, arguments: arguments,
                                            timeout: 90, workingDirectory: cwd,
                                            discardStdout: true)
        guard output.status == 0 else {
            throw IOError.zipFailed(output.stderr.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    // MARK: - 导入

    static func load(url: URL) throws -> Loaded {
        let entries = try zipEntries(url)
        for entry in entries where !OpenRasterCore.isSafeZipEntry(entry) {
            throw OpenRasterCore.Failure.unsafeZipEntry(entry)
        }
        guard entries.contains("mimetype") else { throw IOError.missingMimetype }
        let mimeData = try readEntry(url, entry: "mimetype", maxBytes: 64)
        guard let mime = String(data: mimeData, encoding: .utf8) else {
            throw IOError.invalidMimetype
        }
        guard mime == OpenRasterCore.mimetype else { throw IOError.invalidMimetype }
        guard entries.contains(OpenRasterCore.stackPath) else { throw IOError.missingStack }
        let stackData = try readEntry(url, entry: OpenRasterCore.stackPath,
                                      maxBytes: OpenRasterCore.maxStackBytes)
        let parsed = try OpenRasterCore.parseDocument(stackData)
        let plan = try OpenRasterCore.planImport(stack: parsed.stack,
                                                 canvasWidth: parsed.width,
                                                 canvasHeight: parsed.height)
        var bitmaps: [UUID: CGImage] = [:]
        var warnings = plan.warnings
        var totalBytes = 0
        for record in plan.manifest.layers {
            guard let src = plan.layerSources[record.id] else { continue }
            do {
                let data = try readEntry(url, entry: src,
                                         maxBytes: OpenRasterCore.maxLayerBytes)
                totalBytes += data.count
                guard totalBytes <= OpenRasterCore.maxTotalBytes else {
                    throw IOError.missingLayer(src)
                }
                guard let image = decodePNG(data) else {
                    throw IOError.missingLayer(src)
                }
                bitmaps[record.id] = image
            } catch {
                warnings.append("Layer \"\(record.name)\" skipped: \(error.localizedDescription)")
            }
        }
        guard !bitmaps.isEmpty else {
            throw IOError.missingLayer("no readable layers")
        }
        var manifest = plan.manifest
        manifest.layers = manifest.layers.filter { bitmaps[$0.id] != nil }
        if !manifest.layers.contains(where: { $0.id == manifest.activeLayerID }),
           let last = manifest.layers.last {
            manifest.activeLayerID = last.id
        }
        let usedGroups = Set(manifest.layers.compactMap(\.groupID))
        manifest.groups = manifest.groups.filter { usedGroups.contains($0.id) }
        var groups: [UUID: ImageEditorDocument.LayerGroup] = [:]
        for group in manifest.groups {
            groups[group.id] = ImageEditorDocument.LayerGroup(
                id: group.id, name: group.name,
                isCollapsed: group.collapsed, isVisible: group.visible)
        }
        return Loaded(manifest: manifest, bitmaps: bitmaps, groups: groups,
                      warnings: warnings)
    }

    private static func zipEntries(_ url: URL) throws -> [String] {
        let output = try ProcessTimeout.run(
            executable: URL(fileURLWithPath: "/usr/bin/unzip"),
            arguments: ["-Z1", url.path], timeout: 30, captureStdout: true)
        guard output.status == 0 else {
            throw IOError.zipFailed(output.stderr.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return String(decoding: output.stdout, as: UTF8.self)
            .split(whereSeparator: \.isNewline)
            .map(String.init)
            .filter { !$0.isEmpty }
    }

    private static func readEntry(_ url: URL, entry: String, maxBytes: Int) throws -> Data {
        let output = try ProcessTimeout.run(
            executable: URL(fileURLWithPath: "/usr/bin/unzip"),
            arguments: ["-p", url.path, entry], timeout: 60, captureStdout: true)
        guard output.status == 0 else {
            throw IOError.missingLayer(entry)
        }
        guard output.stdout.count <= maxBytes else {
            throw IOError.missingLayer("\(entry) exceeds size limit")
        }
        return output.stdout
    }

    private static func decodePNG(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            return nil
        }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }
}
