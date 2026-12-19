import CoreGraphics
import Foundation

/// ImagePro 链接源批量重链服务（v0.9.41 I-12）。
///
/// 只读扫描文件夹并按纯逻辑分类；apply 全量校验后一次性更新文档（一步 undo），
/// 绝不写/删源文件，不改画布/蒙版/变换/效果。
@MainActor
enum ImageSourceRelinkService {
    enum ServiceError: String, Error, Equatable, Sendable {
        case invalidInput = "invalid-input"
        case editorNotOpen = "editor-not-open"
        case folderNotFound = "folder-not-found"
        case notDirectory = "not-directory"
        case planNotFound = "plan-not-found"
        case planExpired = "plan-expired"
        case layerNotFound = "layer-not-found"
        case unsupportedLayer = "unsupported-layer"
        case candidateNotInPlan = "candidate-not-in-plan"
        case fileUnreadable = "file-unreadable"
        case dimensionMismatch = "dimension-mismatch"
        case changedNotAccepted = "changed-not-accepted"
        case candidateChanged = "candidate-changed"
        case applyFailed = "apply-failed"
    }

    struct ApplyOutcome: Equatable, Sendable {
        var applied: Int
        var acceptedChanged: Int
        var layerIDs: [UUID]
    }

    private static var plans: [UUID: ImageSourceRelinkCore.Plan] = [:]
    private static var planOrder: [UUID] = []

    private static func remember(_ plan: ImageSourceRelinkCore.Plan) {
        plans[plan.id] = plan
        planOrder.removeAll { $0 == plan.id }
        planOrder.append(plan.id)
        while planOrder.count > 32 {
            let old = planOrder.removeFirst()
            plans.removeValue(forKey: old)
        }
    }

    static func preview(folder rawFolder: String,
                        session: ImageEditorSession,
                        now: Date = Date()) -> Result<ImageSourceRelinkCore.Plan, ServiceError> {
        let raw = rawFolder.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty, !raw.contains("\0") else { return .failure(.invalidInput) }
        let url = URL(fileURLWithPath: (raw as NSString).expandingTildeInPath).standardizedFileURL
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else {
            return .failure(.folderNotFound)
        }
        guard isDir.boolValue else { return .failure(.notDirectory) }
        if let values = try? url.resourceValues(forKeys: [.isSymbolicLinkKey]),
           values.isSymbolicLink == true {
            return .failure(.notDirectory)
        }
        let candidates = scanCandidates(folder: url)
        var sources: [ImageSourceRelinkCore.SourceRef] = []
        for layer in session.document.layers {
            guard let source = layer.source else { continue }
            let unsupported = layer.textSpec != nil || layer.shapeSpec != nil
            if source.kind == .embedded && !unsupported { continue }
            let status = LayerSourceCore.status(source)
            let statusText: String
            switch status {
            case .unchanged: statusText = "unchanged"
            case .changed: statusText = "changed"
            case .missing: statusText = "missing"
            case .unreadable: statusText = "unreadable"
            }
            if !unsupported && statusText == "unchanged" { continue }
            if source.kind == .embedded { continue }
            sources.append(ImageSourceRelinkCore.SourceRef(
                layerID: layer.id, layerName: layer.name, fileName: source.fileName,
                kind: source.kind.rawValue, linkedPath: source.linkedPath,
                sha256: source.sha256, pixelWidth: source.pixelWidth,
                pixelHeight: source.pixelHeight, currentStatus: statusText,
                unsupported: unsupported))
        }
        let plan = ImageSourceRelinkCore.buildPlan(
            folder: url, sources: sources, candidates: candidates,
            acceptChanged: false, now: now)
        remember(plan)
        return .success(plan)
    }

    static func apply(planID: UUID, mappings: [(layerID: UUID, path: String)],
                      acceptChanged: Bool, session: ImageEditorSession,
                      now: Date = Date()) -> Result<ApplyOutcome, ServiceError> {
        guard let plan = plans[planID] else { return .failure(.planNotFound) }
        if now >= plan.expiresAt {
            plans.removeValue(forKey: planID)
            planOrder.removeAll { $0 == planID }
            return .failure(.planExpired)
        }
        guard !mappings.isEmpty else { return .failure(.invalidInput) }
        var seenLayers = Set<UUID>()
        for mapping in mappings {
            guard seenLayers.insert(mapping.layerID).inserted else {
                return .failure(.invalidInput)
            }
        }
        let document = session.document
        let folderPrefix = plan.folder.hasSuffix("/") ? plan.folder : plan.folder + "/"
        var updates: [(layerID: UUID, image: CGImage, source: LayerSource)] = []
        var acceptedChanged = 0

        for mapping in mappings {
            guard let layer = document.layers.first(where: { $0.id == mapping.layerID }) else {
                return .failure(.layerNotFound)
            }
            guard layer.textSpec == nil, layer.shapeSpec == nil else {
                return .failure(.unsupportedLayer)
            }
            guard let oldSource = layer.source, oldSource.kind != .embedded else {
                return .failure(.unsupportedLayer)
            }
            guard let row = plan.rows.first(where: { $0.layerID == mapping.layerID }) else {
                return .failure(.candidateNotInPlan)
            }
            if row.state == .unsupportedLayer { return .failure(.unsupportedLayer) }
            if row.state == .ambiguous || row.state == .invalid || row.state == .unreadable
                || row.state == .missing {
                return .failure(.candidateNotInPlan)
            }
            let standardized = URL(fileURLWithPath: mapping.path).standardizedFileURL
            guard let planned = row.candidates.first(where: { $0.path == standardized.path }) else {
                return .failure(.candidateNotInPlan)
            }
            guard planned.readable else { return .failure(.fileUnreadable) }
            guard standardized.path.hasPrefix(folderPrefix) else {
                return .failure(.candidateNotInPlan)
            }
            guard let values = try? standardized.resourceValues(forKeys: [
                .isSymbolicLinkKey, .isRegularFileKey]),
                values.isSymbolicLink != true, values.isRegularFile == true else {
                return .failure(.fileUnreadable)
            }
            guard let data = try? Data(contentsOf: standardized), !data.isEmpty,
                  data.count <= LayerSourceCore.maxObjectBytes else {
                return .failure(.fileUnreadable)
            }
            let currentHash = LayerSourceCore.hash(data)
            guard currentHash == planned.sha256 else {
                return .failure(.candidateChanged)
            }
            guard let image = ImageTransforms.load(from: standardized) else {
                return .failure(.fileUnreadable)
            }
            let fresh = ImageSourceRelinkCore.Candidate(
                relativePath: planned.relativePath, path: standardized.path,
                width: image.width, height: image.height, sha256: currentHash,
                bytes: data.count, readable: true)
            let status = LayerSourceCore.status(oldSource)
            let statusText: String
            switch status {
            case .unchanged: statusText = "unchanged"
            case .changed: statusText = "changed"
            case .missing: statusText = "missing"
            case .unreadable: statusText = "unreadable"
            }
            let sourceRef = ImageSourceRelinkCore.SourceRef(
                layerID: layer.id, layerName: layer.name, fileName: oldSource.fileName,
                kind: oldSource.kind.rawValue, linkedPath: oldSource.linkedPath,
                sha256: oldSource.sha256, pixelWidth: oldSource.pixelWidth,
                pixelHeight: oldSource.pixelHeight, currentStatus: statusText)
            let check = ImageSourceRelinkCore.validateMapping(
                layerID: layer.id, path: standardized.path, source: sourceRef,
                acceptChanged: acceptChanged, files: [fresh])
            guard check.ok else {
                let code = check.code ?? "apply-failed"
                return .failure(ServiceError(rawValue: code) ?? .applyFailed)
            }
            guard let linked = LayerSourceCore.link(
                url: standardized, fileName: standardized.lastPathComponent,
                pixelWidth: image.width, pixelHeight: image.height) else {
                return .failure(.fileUnreadable)
            }
            if currentHash != oldSource.sha256 { acceptedChanged += 1 }
            updates.append((layer.id, image, linked))
        }
        guard document.applySourceRelinkBatch(updates, title: "Relink Linked Sources") else {
            return .failure(.applyFailed)
        }
        plans.removeValue(forKey: planID)
        planOrder.removeAll { $0 == planID }
        return .success(ApplyOutcome(applied: updates.count,
                                     acceptedChanged: acceptedChanged,
                                     layerIDs: updates.map(\.layerID)))
    }

    private static func scanCandidates(folder: URL) -> [ImageSourceRelinkCore.Candidate] {
        let fm = FileManager.default
        var candidates: [ImageSourceRelinkCore.Candidate] = []
        var scanned = 0
        let limit = ImageSourceRelinkCore.maxScanFiles
        let depthLimit = ImageSourceRelinkCore.maxScanDepth

        func walk(_ dir: URL, depth: Int, prefix: String) {
            guard depth <= depthLimit, scanned < limit else { return }
            let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey, .isDirectoryKey]
            guard let children = try? fm.contentsOfDirectory(
                at: dir, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) else {
                return
            }
            for child in children.sorted(by: { $0.path < $1.path }) {
                if scanned >= limit { return }
                if child.lastPathComponent.hasPrefix(".") { continue }
                guard let values = try? child.resourceValues(forKeys: Set(keys)) else { continue }
                if values.isSymbolicLink == true { continue }
                let relative = prefix.isEmpty ? child.lastPathComponent
                    : prefix + "/" + child.lastPathComponent
                if values.isDirectory == true {
                    if depth < depthLimit {
                        walk(child, depth: depth + 1, prefix: relative)
                    }
                    continue
                }
                guard values.isRegularFile == true else { continue }
                scanned += 1
                let ext = child.pathExtension.lowercased()
                guard ImageSourceRelinkCore.allowedExtensions.contains(ext) else { continue }
                guard let data = try? Data(contentsOf: child), !data.isEmpty,
                      data.count <= LayerSourceCore.maxObjectBytes else {
                    candidates.append(ImageSourceRelinkCore.Candidate(
                        relativePath: relative, path: child.standardizedFileURL.path,
                        width: 0, height: 0, sha256: "", bytes: 0, readable: false))
                    continue
                }
                let hash = LayerSourceCore.hash(data)
                if let image = ImageTransforms.load(from: child) {
                    candidates.append(ImageSourceRelinkCore.Candidate(
                        relativePath: relative, path: child.standardizedFileURL.path,
                        width: image.width, height: image.height,
                        sha256: hash, bytes: data.count, readable: true))
                } else {
                    candidates.append(ImageSourceRelinkCore.Candidate(
                        relativePath: relative, path: child.standardizedFileURL.path,
                        width: 0, height: 0, sha256: hash,
                        bytes: data.count, readable: false))
                }
            }
        }
        walk(folder, depth: 0, prefix: "")
        return candidates
    }
}
