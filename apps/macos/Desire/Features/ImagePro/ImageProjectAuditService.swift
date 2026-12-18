import CoreGraphics
import Foundation

/// `.desimage` 工程预检/链接源收集服务（v0.9.36 I-07）。
/// audit 永不写盘；collect 只写新工程包并独立回读，不修改源工程。
@MainActor
enum ImageProjectAuditService {
    private static func resolve(_ path: String) -> URL {
        URL(fileURLWithPath: (path as NSString).expandingTildeInPath).standardizedFileURL
    }

    private static func relativeFiles(in root: URL) -> Set<String> {
        let base = root.resolvingSymlinksInPath().standardizedFileURL.path
        guard let enumerator = FileManager.default.enumerator(
            at: URL(fileURLWithPath: base, isDirectory: true),
            includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles]) else { return [] }
        var out = Set<String>()
        for case let url as URL in enumerator {
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard values?.isRegularFile == true, values?.isSymbolicLink != true else { continue }
            let path = url.resolvingSymlinksInPath().standardizedFileURL.path
            guard path.hasPrefix(base + "/") else { continue }
            out.insert(String(path.dropFirst(base.count + 1)))
        }
        return out
    }

    private static func loadManifest(_ root: URL) -> ImageEditorProjectManifest? {
        let url = root.appendingPathComponent(ImageEditorProjectManifest.FileLayout.manifest)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(ImageEditorProjectManifest.self, from: data)
    }

    private static func layerInputs(manifest: ImageEditorProjectManifest,
                                    files: Set<String>,
                                    masks: Set<String>) -> [ImageProjectAuditCore.LayerInput] {
        manifest.layers.map { layer in
            guard let source = layer.source else {
                return ImageProjectAuditCore.LayerInput(
                    id: layer.id, name: layer.name,
                    hasBitmap: layer.hasBitmap, hasMask: layer.hasMask)
            }
            let status = LayerSourceCore.status(source)
            let statusText: String
            switch status {
            case .unchanged: statusText = "unchanged"
            case .changed: statusText = "changed"
            case .missing: statusText = "missing"
            case .unreadable: statusText = "unreadable"
            }
            var bytes: Int? = source.embeddedPNG?.count
            if source.kind != .embedded {
                if let url = LayerSourceCore.resolveURL(source) {
                    let values = try? url.resourceValues(forKeys: [.fileSizeKey])
                    bytes = values?.fileSize
                }
            }
            return ImageProjectAuditCore.LayerInput(
                id: layer.id, name: layer.name,
                hasBitmap: layer.hasBitmap, hasMask: layer.hasMask,
                sourceKind: source.kind.rawValue,
                sourceStatus: source.kind == .embedded ? "embedded" : statusText,
                sourceFileName: source.fileName,
                sourceBytes: bytes,
                hasLinkedPath: source.kind != .embedded
                    && (LayerSourceCore.resolveURL(source) != nil))
        }
    }

    static func audit(path: String) -> [String: Any] {
        let root = resolve(path)
        let backup = ImageProjectPackageService.backupStatus(path: root.path)
        let backupAvailable = backup["available"] as? Bool ?? false
        let backupValid = backup["valid"] as? Bool ?? false
        let historyCount = backup["historyCount"] as? Int ?? 0
        let historyInvalidCount = backup["historyInvalidCount"] as? Int ?? 0
        func failure(_ code: String) -> [String: Any] {
            ["ok": false, "code": code, "error": "Error: \(code)",
             "backupAvailable": backupAvailable, "backupValid": backupValid,
             "historyCount": historyCount, "historyInvalidCount": historyInvalidCount]
        }
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: root.path, isDirectory: &isDir),
              isDir.boolValue else {
            return failure("project-not-found")
        }
        guard let manifest = loadManifest(root) else {
            return failure("invalid-package")
        }
        let files = relativeFiles(in: root)
        let masks = Set(files.filter { $0.hasPrefix("masks/") })
        let inputs = layerInputs(manifest: manifest, files: files, masks: masks)
        let report = ImageProjectAuditCore.audit(ImageProjectAuditCore.Input(
            manifestVersion: manifest.version,
            canvasWidth: manifest.canvasWidth, canvasHeight: manifest.canvasHeight,
            activeLayerID: manifest.activeLayerID, layers: inputs,
            files: files, masks: masks))
        var out = report.bridgeJSON
        out["ok"] = report.ok
        out["readOnly"] = true
        out["path"] = root.path
        out["summary"] = report.summary
        out["backupAvailable"] = backupAvailable
        out["backupValid"] = backupValid
        out["historyCount"] = historyCount
        out["historyInvalidCount"] = historyInvalidCount
        return out
    }

    static func collect(path: String, output: String, acceptChanged: Bool) -> [String: Any] {
        let sourceRoot = resolve(path)
        let outputURL = resolve(output)
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: sourceRoot.path, isDirectory: &isDir),
              isDir.boolValue else {
            return ["ok": false, "code": "project-not-found",
                    "error": "Error: project-not-found"]
        }
        guard let manifest = loadManifest(sourceRoot) else {
            return ["ok": false, "code": "invalid-package",
                    "error": "Error: invalid-package"]
        }
        let files = relativeFiles(in: sourceRoot)
        let masks = Set(files.filter { $0.hasPrefix("masks/") })
        let inputs = layerInputs(manifest: manifest, files: files, masks: masks)
        let report = ImageProjectAuditCore.audit(ImageProjectAuditCore.Input(
            manifestVersion: manifest.version,
            canvasWidth: manifest.canvasWidth, canvasHeight: manifest.canvasHeight,
            activeLayerID: manifest.activeLayerID, layers: inputs,
            files: files, masks: masks))
        if sourceRoot.path == outputURL.path {
            return ["ok": false, "code": "output-exists",
                    "error": "Error: output-exists"]
        }
        if FileManager.default.fileExists(atPath: outputURL.path) {
            return ["ok": false, "code": "output-exists",
                    "error": "Error: output-exists"]
        }
        let decision = ImageProjectAuditCore.collectDecision(
            report, acceptChanged: acceptChanged)
        guard decision.ok else {
            let code = decision.code ?? "collect-blocked"
            var out = report.bridgeJSON
            out["ok"] = false
            out["code"] = code
            out["error"] = "Error: \(code)"
            return out
        }
        let fm = FileManager.default
        let parent = outputURL.deletingLastPathComponent()
        let temp = parent.appendingPathComponent(".desimage-collect-\(UUID().uuidString)",
                                                 isDirectory: true)
        do {
            try fm.createDirectory(at: temp.appendingPathComponent("layers", isDirectory: true),
                                   withIntermediateDirectories: true)
            try fm.createDirectory(at: temp.appendingPathComponent("masks", isDirectory: true),
                                   withIntermediateDirectories: true)
            var updatedManifest = manifest
            var sources = updatedManifest.layers
            var embeddedBytes = report.totalEmbeddedBytes
            for index in sources.indices {
                guard var source = sources[index].source,
                      source.kind == .linked || source.kind == .missing else { continue }
                guard let url = LayerSourceCore.resolveURL(source) else {
                    throw NSError(domain: "imageProject", code: 1, userInfo: [
                        NSLocalizedDescriptionKey: "unreadable-linked-source"])
                }
                let status = LayerSourceCore.status(source)
                if status == .missing {
                    throw NSError(domain: "imageProject", code: 2, userInfo: [
                        NSLocalizedDescriptionKey: "missing-linked-source"])
                }
                if status == .unreadable {
                    throw NSError(domain: "imageProject", code: 3, userInfo: [
                        NSLocalizedDescriptionKey: "unreadable-linked-source"])
                }
                if case .changed = status, !acceptChanged {
                    throw NSError(domain: "imageProject", code: 4, userInfo: [
                        NSLocalizedDescriptionKey: "source-changed"])
                }
                guard let image = ImageTransforms.load(from: url) else {
                    throw NSError(domain: "imageProject", code: 5, userInfo: [
                        NSLocalizedDescriptionKey: "unreadable-linked-source"])
                }
                let pngURL = temp.appendingPathComponent("source-\(UUID().uuidString).png")
                try ImageTransforms.save(image, to: pngURL, options: .default,
                                         sourceProperties: nil)
                let pngData = try Data(contentsOf: pngURL)
                try? fm.removeItem(at: pngURL)
                embeddedBytes += pngData.count
                guard pngData.count <= ImageProjectAuditCore.maxObjectBytes,
                      embeddedBytes <= ImageProjectAuditCore.maxProjectBytes else {
                    throw NSError(domain: "imageProject", code: 6, userInfo: [
                        NSLocalizedDescriptionKey: "source-too-large"])
                }
                guard let embedded = LayerSourceCore.makeEmbedded(
                    data: pngData, fileName: source.fileName,
                    pixelWidth: image.width, pixelHeight: image.height) else {
                    throw NSError(domain: "imageProject", code: 7, userInfo: [
                        NSLocalizedDescriptionKey: "source-too-large"])
                }
                source = embedded
                sources[index].source = source
            }
            updatedManifest.layers = sources
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let manifestData = try encoder.encode(updatedManifest)
            try manifestData.write(
                to: temp.appendingPathComponent(ImageEditorProjectManifest.FileLayout.manifest),
                options: [.atomic])
            for layer in manifest.layers {
                if layer.hasBitmap {
                    let relative = ImageEditorProjectManifest.FileLayout.layer(layer.id)
                    let src = sourceRoot.appendingPathComponent(relative)
                    let dst = temp.appendingPathComponent(relative)
                    if fm.fileExists(atPath: src.path) {
                        try fm.copyItem(at: src, to: dst)
                    }
                }
                if layer.hasMask {
                    let relative = ImageEditorProjectManifest.FileLayout.mask(layer.id)
                    let src = sourceRoot.appendingPathComponent(relative)
                    let dst = temp.appendingPathComponent(relative)
                    if fm.fileExists(atPath: src.path) {
                        try fm.copyItem(at: src, to: dst)
                    }
                }
            }
            // 独立回读校验：manifest 可解码、无缺失/未嵌入源、层文件仍在。
            guard let reread = loadManifest(temp) else {
                throw NSError(domain: "imageProject", code: 8, userInfo: [
                    NSLocalizedDescriptionKey: "verification-failed"])
            }
            let newFiles = relativeFiles(in: temp)
            let newMasks = Set(newFiles.filter { $0.hasPrefix("masks/") })
            let newInputs = layerInputs(manifest: reread, files: newFiles, masks: newMasks)
            let newReport = ImageProjectAuditCore.audit(ImageProjectAuditCore.Input(
                manifestVersion: reread.version,
                canvasWidth: reread.canvasWidth, canvasHeight: reread.canvasHeight,
                activeLayerID: reread.activeLayerID, layers: newInputs,
                files: newFiles, masks: newMasks))
            guard newReport.ok, newReport.linkedSourceCount == 0 else {
                throw NSError(domain: "imageProject", code: 9, userInfo: [
                    NSLocalizedDescriptionKey: "verification-failed"])
            }
            try fm.createDirectory(at: parent, withIntermediateDirectories: true)
            try fm.moveItem(at: temp, to: outputURL)
            var out = newReport.bridgeJSON
            out["ok"] = true
            out["output"] = outputURL.path
            out["source"] = sourceRoot.path
            out["embeddedTotalBytes"] = embeddedBytes
            out["verified"] = true
            return out
        } catch {
            try? fm.removeItem(at: temp)
            let ns = error as NSError
            let code = ns.userInfo[NSLocalizedDescriptionKey] as? String ?? "collect-blocked"
            return ["ok": false, "code": code, "error": "Error: \(code)"]
        }
    }
}
