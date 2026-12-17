import CryptoKit
import Foundation

/// VideoPro 多渠道多画幅导出服务（v0.9.35 V-07）：顺序导出各渠道画幅与封面，
/// 逐项复用既有导出尝试/回读校验与抽帧渲染；manifest 始终落盘（含失败/取消），
/// 目标已存在默认拒绝覆盖，全程不联网/不上传。
@MainActor
enum VideoChannelExportService {
    static func run(_ body: [String: Any], store: VideoEditorStore) async -> [String: Any] {
        let rawDir = (body["directory"] as? String) ?? (body["destination"] as? String) ?? ""
        let directory = (rawDir as NSString).expandingTildeInPath
        guard !directory.isEmpty else {
            return failureResponse("invalid-input", "Missing destination directory")
        }
        let baseURL = URL(fileURLWithPath: directory, isDirectory: true).standardizedFileURL
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: baseURL.path, isDirectory: &isDir), !isDir.boolValue {
            return failureResponse("invalid-input", "Destination is not a directory")
        }
        let channels: [String]?
        if let list = body["channels"] as? [String] {
            channels = list
        } else if let raw = body["channels"] as? String {
            channels = raw.split(whereSeparator: { $0 == "," || $0 == " " }).map(String.init)
        } else {
            channels = nil
        }
        let covers = (body["covers"] as? Bool) ?? true
        var times: [Double]?
        if let rawTimes = body["times"] as? [Any] {
            var parsed: [Double] = []
            for item in rawTimes {
                if let number = item as? NSNumber { parsed.append(number.doubleValue) }
                else if let string = item as? String, let value = Double(string) { parsed.append(value) }
                else { return failureResponse("invalid-input", "Invalid cover time") }
            }
            times = parsed
        }
        let presetName = (body["preset"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let overwrite = (body["overwrite"] as? Bool) ?? false
        let heightOverride = (body["height"] as? NSNumber)?.intValue
        let project = store.project
        let duration = TimelineCore.projectDuration(project)
        guard duration > 0, duration.isFinite else {
            return failureResponse("empty-timeline", "The timeline is empty")
        }
        let fingerprintData = VideoEditorStore.projectFingerprint(project) ?? Data()
        let fingerprint = SHA256.hash(data: fingerprintData).map { String(format: "%02x", $0) }.joined()
        let resolvedPreset = resolvePreset(name: presetName, store: store)
        let planResult = VideoChannelExportCore.makePlan(
            projectName: project.title.isEmpty ? "video" : project.title,
            projectFingerprint: fingerprint, duration: duration,
            presetName: resolvedPreset.name, channels: channels, covers: covers,
            times: times, heightOverride: heightOverride, overwrite: overwrite,
            background: project.canvas?.background, now: Date())
        let plan: VideoChannelExportCore.Plan
        switch planResult {
        case .success(let value): plan = value
        case .failure(let err):
            return failureResponse(err.code, err.message)
        }
        let fm = FileManager.default
        let folderURL = baseURL.appendingPathComponent(plan.folderRelativePath, isDirectory: true)
        let manifestURL = baseURL.appendingPathComponent(plan.manifestRelativePath)
        if !overwrite {
            var existing: [String] = []
            if fm.fileExists(atPath: manifestURL.path) { existing.append(manifestURL.lastPathComponent) }
            for variant in plan.channels {
                let out = folderURL.appendingPathComponent(variant.outputRelativePath)
                if fm.fileExists(atPath: out.path) { existing.append(variant.outputRelativePath) }
                for cover in variant.coverRelativePaths {
                    let coverURL = folderURL.appendingPathComponent(cover)
                    if fm.fileExists(atPath: coverURL.path) { existing.append(cover) }
                }
            }
            if !existing.isEmpty {
                return failureResponse("output-exists", "Output already exists: \(existing.first ?? "file")")
            }
        } else if fm.fileExists(atPath: folderURL.path) {
            try? fm.removeItem(at: folderURL)
        }
        do {
            try fm.createDirectory(at: folderURL, withIntermediateDirectories: true)
        } catch {
            return failureResponse("invalid-input", "Could not create the output directory")
        }
        var records: [VideoChannelExportCore.ManifestRecord] = plan.channels.map { variant in
            let coverRequests = plan.covers
            let coverFiles = zip(coverRequests, variant.coverRelativePaths).map { request, rel in
                VideoChannelExportCore.CoverFile(label: request.label, time: request.time, path: rel, sha256: "")
            }
            return VideoChannelExportCore.ManifestRecord(
                channelSlug: variant.channelSlug, displayName: variant.displayName,
                width: variant.width, height: variant.height, duration: duration,
                file: variant.outputRelativePath, sha256: "", byteCount: 0,
                coverFiles: coverFiles, status: "pending", errorCode: nil)
        }
        var manifest = VideoChannelExportCore.Manifest(
            projectName: plan.projectName, projectFingerprint: fingerprint,
            sourcePath: store.projectFileURL?.path, canvasWidth: plan.channels.first?.width,
            canvasHeight: plan.channels.first?.height,
            frameRate: project.canvas?.frameRate ?? 30, duration: duration,
            presetName: resolvedPreset.name, startedAt: Date(), finishedAt: nil,
            status: "running", records: records,
            estimatedOutputs: plan.channels.reduce(0) { $0 + 1 + $1.coverRelativePaths.count },
            projectChangedDuringRun: false, cancelled: false)
        guard writeManifest(manifest, to: manifestURL, overwrite: overwrite) else {
            return failureResponse("export-failed", "Could not write the channel export manifest")
        }
        var cancelled = false
        for (index, variant) in plan.channels.enumerated() {
            if Task.isCancelled {
                cancelled = true
                break
            }
            records[index].status = "exporting"
            manifest.records = records
            manifest.status = "running"
            _ = writeManifest(manifest, to: manifestURL, overwrite: true)
            let variantProject = makeVariantProject(
                project: project, variant: variant)
            let destination = folderURL.appendingPathComponent(variant.outputRelativePath)
            do {
                try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                if fm.fileExists(atPath: destination.path) {
                    if overwrite { try? fm.removeItem(at: destination) }
                    else { throw VideoChannelExportError.code("output-exists", "Output already exists") }
                }
                _ = try await VideoExportAttempt.run(
                    project: variantProject, preset: resolvedPreset, destination: destination,
                    targetHeight: nil, forceAudioOnly: false, range: nil,
                    jobID: UUID(), hold: false, progress: { _ in })
                let digest = try sha256File(destination)
                var coverFiles: [VideoChannelExportCore.CoverFile] = []
                for (coverIndex, coverRequest) in plan.covers.enumerated() {
                    if Task.isCancelled {
                        cancelled = true
                        break
                    }
                    guard coverIndex < variant.coverRelativePaths.count else { continue }
                    let relative = variant.coverRelativePaths[coverIndex]
                    let coverURL = folderURL.appendingPathComponent(relative)
                    try fm.createDirectory(at: coverURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                    let frame = try await VideoEditorStore.frameImage(
                        project: variantProject, at: coverRequest.time, fullResolution: true)
                    try frame.data.write(to: coverURL, options: [.atomic])
                    let frameHash = SHA256.hash(data: frame.data).map { String(format: "%02x", $0) }.joined()
                    coverFiles.append(.init(label: coverRequest.label, time: coverRequest.time,
                                            path: relative, sha256: frameHash))
                }
                if cancelled {
                    records[index].status = "cancelled"
                    records[index].errorCode = "cancelled"
                } else {
                    records[index].status = "done"
                    records[index].sha256 = digest.hex
                    records[index].byteCount = digest.bytes
                    records[index].coverFiles = coverFiles
                    records[index].errorCode = nil
                }
            } catch is CancellationError {
                cancelled = true
                records[index].status = "cancelled"
                records[index].errorCode = "cancelled"
            } catch let error as VideoChannelExportError {
                records[index].status = "failed"
                records[index].errorCode = error.code
            } catch {
                records[index].status = "failed"
                records[index].errorCode = "export-failed"
            }
            manifest.records = records
            manifest.status = "running"
            manifest.cancelled = cancelled
            if cancelled {
                manifest.status = "cancelled"
                for rest in (index + 1)..<records.count where records[rest].status == "pending" {
                    records[rest].status = "cancelled"
                    records[rest].errorCode = "cancelled"
                }
                manifest.records = records
                _ = writeManifest(manifest, to: manifestURL, overwrite: true)
                break
            }
            _ = writeManifest(manifest, to: manifestURL, overwrite: true)
        }
        if cancelled {
            for i in records.indices where records[i].status == "pending" || records[i].status == "exporting" {
                records[i].status = "cancelled"
                records[i].errorCode = "cancelled"
            }
        }
        let finalFingerprint = (VideoEditorStore.projectFingerprint(store.project) ?? Data())
        let finalHash = SHA256.hash(data: finalFingerprint).map { String(format: "%02x", $0) }.joined()
        manifest.records = records
        manifest.cancelled = cancelled
        manifest.projectChangedDuringRun = finalHash != fingerprint
        manifest.status = VideoChannelExportCore.manifestStatus(records: records, cancelled: cancelled)
        manifest.finishedAt = Date()
        _ = writeManifest(manifest, to: manifestURL, overwrite: true)
        var out = manifest.bridgeJSON
        out["manifestPath"] = manifestURL.path
        out["folderPath"] = folderURL.path
        out["ok"] = manifest.status == "done"
        out["status"] = manifest.status
        if manifest.status != "done" {
            let code = cancelled ? "cancelled" : "export-failed"
            out["code"] = code
            out["error"] = "Error: \(code)"
        }
        return out
    }

    private struct VideoChannelExportError: Error {
        let code: String
        let message: String
        static func code(_ code: String, _ message: String) -> VideoChannelExportError {
            VideoChannelExportError(code: code, message: message)
        }
    }

    private static func failureResponse(_ code: String, _ message: String) -> [String: Any] {
        ["ok": false, "code": code, "error": "Error: \(code)", "message": message]
    }

    private static func resolvePreset(name: String?, store: VideoEditorStore) -> VideoExportPreset {
        let requested = (name?.isEmpty == false) ? name : (store.selectedExportPresetName.isEmpty ? "H.264 1080p" : store.selectedExportPresetName)
        if let requested, let preset = VideoExportPresetStore.shared.preset(named: requested) {
            return preset.clamped()
        }
        if let first = VideoExportPresetStore.shared.presets.first { return first.clamped() }
        return VideoExportPreset(name: "H.264 1080p", codec: .h264, height: 1080).clamped()
    }

    private static func makeVariantProject(project: TimelineCore.Project,
                                           variant: VideoChannelExportCore.ChannelVariant) -> TimelineCore.Project {
        var updated = project
        updated.canvas = TimelineCore.Canvas(
            width: variant.width, height: variant.height,
            frameRate: project.canvas?.frameRate ?? variant.frameRate,
            background: project.canvas?.background ?? variant.background).clamped()
        let fit = TimelineCore.FitMode(rawValue: variant.fit) ?? .fill
        for trackIndex in updated.tracks.indices where updated.tracks[trackIndex].kind == .video {
            for clipIndex in updated.tracks[trackIndex].clips.indices {
                updated.tracks[trackIndex].clips[clipIndex].fit = fit
            }
        }
        return updated
    }

    private static func writeManifest(_ manifest: VideoChannelExportCore.Manifest,
                                      to url: URL, overwrite: Bool) -> Bool {
        let fm = FileManager.default
        guard let data = VideoChannelExportCore.encode(manifest) else { return false }
        do {
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            if fm.fileExists(atPath: url.path) {
                guard overwrite else { return false }
                let backup = url.appendingPathExtension("bak")
                try? fm.removeItem(at: backup)
                try? fm.copyItem(at: url, to: backup)
            }
            try data.write(to: url, options: [.atomic])
            return true
        } catch {
            return false
        }
    }

    private static func sha256File(_ url: URL) throws -> (hex: String, bytes: Int) {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        var total = 0
        while let chunk = try handle.read(upToCount: 1024 * 512), !chunk.isEmpty {
            hasher.update(data: chunk)
            total += chunk.count
        }
        let hex = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        return (hex, total)
    }
}
