import AVFoundation
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// VideoPro 缺失素材批量重链服务（v0.9.39 V-11）。
///
/// 扫描只读文件系统并在后台执行；应用前全量校验，失败零修改；不改素材文件。
nonisolated enum VideoMediaRelinkService {
    private static func failure(_ code: String, _ message: String,
                                extra: [String: Any] = [:]) -> [String: Any] {
        var out: [String: Any] = ["ok": false, "code": code,
                                  "error": "Error: \(code)", "message": message]
        for (key, value) in extra { out[key] = value }
        return out
    }

    private static func isSymlink(_ url: URL) -> Bool {
        if (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) != nil {
            return true
        }
        return (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true
    }

    private static func fileSize(_ path: String) -> Int64? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path),
              let number = attrs[.size] as? NSNumber else { return nil }
        return number.int64Value
    }

    static func kind(for url: URL) -> VideoMediaRelinkCore.Kind {
        let ext = url.pathExtension.lowercased()
        guard !ext.isEmpty, let type = UTType(filenameExtension: ext) else { return .unknown }
        if type.conforms(to: .image) { return .image }
        if type.conforms(to: .audio) { return .audio }
        if type.conforms(to: .movie) || type.conforms(to: .video)
            || type.conforms(to: .audiovisualContent) {
            return .video
        }
        return .unknown
    }

    @MainActor
    static func request(for source: VideoEditorStore.SourceMedia) -> VideoMediaRelinkCore.Request {
        VideoMediaRelinkCore.Request(
            id: source.id,
            originalPath: source.url.path,
            displayName: source.name,
            duration: source.duration,
            hasVideo: source.hasVideo,
            isStill: source.isStill,
            width: source.resolution.map { Double($0.width) },
            height: source.resolution.map { Double($0.height) },
            fileSizeBytes: source.fileSizeBytes,
            isMissing: source.isMissing)
    }

    private static func enumerateFiles(root: String) -> ([String], Bool) {
        let fm = FileManager.default
        var files: [String] = []
        var stack: [(path: String, depth: Int)] = [(root, 0)]
        while let current = stack.popLast() {
            if Task.isCancelled { return (files, false) }
            guard let names = try? fm.contentsOfDirectory(atPath: current.path) else { continue }
            for name in names.sorted() {
                if name.hasPrefix(".") { continue }
                let full = (current.path as NSString).appendingPathComponent(name)
                let url = URL(fileURLWithPath: full)
                if isSymlink(url) { continue }
                let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey,
                                                               .isSymbolicLinkKey])
                if values?.isSymbolicLink == true { continue }
                if values?.isDirectory == true {
                    let nextDepth = current.depth + 1
                    if nextDepth < VideoMediaRelinkCore.maxScanDepth {
                        stack.append((full, nextDepth))
                    }
                    continue
                }
                guard values?.isRegularFile == true else { continue }
                guard current.depth + 1 <= VideoMediaRelinkCore.maxScanDepth else { continue }
                files.append(url.standardizedFileURL.path)
            }
        }
        let sorted = files.sorted()
        if sorted.count > VideoMediaRelinkCore.maxCandidates {
            return (Array(sorted.prefix(VideoMediaRelinkCore.maxCandidates)), true)
        }
        return (sorted, false)
    }

    private static func probeCandidate(path: String) async -> VideoMediaRelinkCore.Candidate {
        let url = URL(fileURLWithPath: path)
        let name = url.lastPathComponent
        let size = fileSize(path)
        let mediaKind = kind(for: url)
        var readable = false
        var duration: Double?
        var width: Double?
        var height: Double?
        switch mediaKind {
        case .image:
            if let source = CGImageSourceCreateWithURL(url as CFURL, nil),
               CGImageSourceGetCount(source) > 0,
               let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
               let pixelWidth = properties[kCGImagePropertyPixelWidth] as? Int,
               let pixelHeight = properties[kCGImagePropertyPixelHeight] as? Int,
               pixelWidth > 0, pixelHeight > 0 {
                readable = true
                width = Double(pixelWidth)
                height = Double(pixelHeight)
            }
        case .video, .audio:
            if let probed = await MediaEditProbe.duration(url), probed.isFinite, probed > 0 {
                readable = true
                duration = probed
            }
            if readable, mediaKind == .video,
               let geometry = await VideoEditorStore.probeGeometry(url) {
                width = Double(geometry.size.width)
                height = Double(geometry.size.height)
            }
        case .unknown:
            readable = false
        }
        return VideoMediaRelinkCore.Candidate(
            path: path, name: name, kind: mediaKind, fileSizeBytes: size,
            duration: duration, width: width, height: height, readable: readable)
    }

    private static func scanDetached(folder: String,
                                     requests: [VideoMediaRelinkCore.Request]) async -> [String: Any] {
        if Task.isCancelled { return failure("cancelled", "Scan cancelled") }
        let (files, truncated) = enumerateFiles(root: folder)
        if Task.isCancelled { return failure("cancelled", "Scan cancelled") }
        var byName: [String: [String]] = [:]
        for path in files {
            let name = VideoMediaRelinkCore.normalizeName(path)
            byName[name, default: []].append(path)
        }
        var pathsToProbe = Set<String>()
        for request in requests {
            let name = VideoMediaRelinkCore.normalizeName(
                request.displayName.isEmpty ? request.originalPath : request.displayName)
            for path in byName[name] ?? [] { pathsToProbe.insert(path) }
        }
        var candidatesByPath: [String: VideoMediaRelinkCore.Candidate] = [:]
        for path in pathsToProbe.sorted() {
            if Task.isCancelled { return failure("cancelled", "Scan cancelled") }
            candidatesByPath[path] = await probeCandidate(path: path)
        }
        if Task.isCancelled { return failure("cancelled", "Scan cancelled") }
        var items: [[String: Any]] = []
        var matchedCount = 0
        var ambiguousCount = 0
        var missingCount = 0
        var unreadableCount = 0
        for request in requests {
            let name = VideoMediaRelinkCore.normalizeName(
                request.displayName.isEmpty ? request.originalPath : request.displayName)
            let candidates = (byName[name] ?? []).compactMap { candidatesByPath[$0] }
            let match = VideoMediaRelinkCore.match(request: request, candidates: candidates)
            switch match.status {
            case .matched: matchedCount += 1
            case .ambiguous: ambiguousCount += 1
            case .missing: missingCount += 1
            case .unreadable: unreadableCount += 1
            }
            items.append(match.bridgeJSON)
        }
        return [
            "ok": true,
            "folder": folder,
            "scannedCount": files.count,
            "truncated": truncated,
            "missingCount": requests.count,
            "matchedCount": matchedCount,
            "ambiguousCount": ambiguousCount,
            "unreadableCount": unreadableCount,
            "items": items,
        ]
    }

    /// 扫描文件夹并匹配缺失素材（只读，不改 store/文件）。
    static func scan(folder rawFolder: String,
                     requests: [VideoMediaRelinkCore.Request]) async -> [String: Any] {
        guard let folder = VideoMediaRelinkCore.normalizedPath(rawFolder) else {
            return failure("invalid-input", "Folder is required")
        }
        var isDirectory: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: folder, isDirectory: &isDirectory)
        guard exists else {
            return failure("folder-not-found", "Folder not found")
        }
        guard isDirectory.boolValue else {
            return failure("not-directory", "Path is not a folder")
        }
        let task = Task.detached(priority: .userInitiated) {
            await scanDetached(folder: folder, requests: requests)
        }
        let result = await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
        if Task.isCancelled || task.isCancelled {
            return failure("cancelled", "Scan cancelled")
        }
        return result
    }

    private static func targetInfo(path: String) -> VideoMediaRelinkCore.TargetInfo {
        let fm = FileManager.default
        let url = URL(fileURLWithPath: path)
        let symlink = isSymlink(url)
        var isDirectory: ObjCBool = false
        let exists = fm.fileExists(atPath: path, isDirectory: &isDirectory)
        let regular = exists && !isDirectory.boolValue
        let readable = regular && fm.isReadableFile(atPath: path)
        let size = regular ? fileSize(path) : nil
        let mediaKind = kind(for: url)
        return VideoMediaRelinkCore.TargetInfo(
            path: path, exists: exists || symlink, isRegularFile: regular,
            isSymlink: symlink, readable: readable, fileSizeBytes: size, kind: mediaKind)
    }

    /// 整批应用：先全量校验，全部合法后一次更新工程并用一步 undo。
    @MainActor
    static func apply(mappings: [[String: String]], store: VideoEditorStore) -> [String: Any] {
        guard !mappings.isEmpty else {
            return failure("invalid-input", "At least one mapping is required")
        }
        var parsed: [VideoMediaRelinkCore.Mapping] = []
        for raw in mappings {
            guard let idRaw = raw["id"], let id = UUID(uuidString: idRaw),
                  let newPath = raw["newPath"] else {
                return failure("invalid-input", "Each mapping needs id and newPath")
            }
            parsed.append(VideoMediaRelinkCore.Mapping(id: id, newPath: newPath))
        }
        let requests = store.sources.map { request(for: $0) }
        var targets: [String: VideoMediaRelinkCore.TargetInfo] = [:]
        for mapping in parsed {
            if let path = VideoMediaRelinkCore.normalizedPath(mapping.newPath) {
                targets[path] = targetInfo(path: path)
            }
        }
        let validated: [VideoMediaRelinkCore.ValidatedMapping]
        switch VideoMediaRelinkCore.validateMappings(mappings: parsed, sources: requests,
                                                    targets: targets) {
        case .failure(let error):
            return failure(error.rawValue, "Mapping validation failed: \(error.rawValue)")
        case .success(let value):
            validated = value
        }
        var urlBySource: [UUID: URL] = [:]
        for mapping in validated {
            urlBySource[mapping.sourceID] = URL(fileURLWithPath: mapping.newPath)
        }
        let applied = store.applyBatchRelink(urlBySource)
        return [
            "ok": true,
            "appliedCount": applied,
            "sources": store.sources.map { source -> [String: Any] in
                var row: [String: Any] = ["id": source.id.uuidString,
                                          "path": source.url.path,
                                          "name": source.name,
                                          "missing": source.isMissing]
                if let bytes = source.fileSizeBytes { row["fileSizeBytes"] = bytes }
                return row
            },
        ]
    }
}
