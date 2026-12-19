import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// VideoPro 片段替换素材服务（v0.9.45 V-17）。
///
/// 只读探测本地普通媒体（AVURLAsset/ImageIO，拒绝目录/符号链接/非媒体，无网络），
/// preview 零写；apply 在异步探测后重新解析 clip 再以一次 `replaceSource` 提交
/// （一步 undo）。新素材未在媒体池时只追加，旧素材/任何源文件都不删除/不修改。
@MainActor
enum VideoClipReplaceService {
    typealias Probe = VideoClipReplaceCore.Probe
    typealias Failure = VideoClipReplaceCore.Failure

    struct ReplaceReceipt: Equatable, Sendable {
        var clipID: UUID
        var oldSource: URL
        var newSource: URL
        var sourceAdded: Bool
        var preservedFields: [String]
        var clearedFields: [String]
        var labelUpdated: Bool

        var bridgeJSON: [String: Any] {
            [
                "ok": true,
                "clipID": clipID.uuidString,
                "oldSource": oldSource.path,
                "newSource": newSource.path,
                "sourceAdded": sourceAdded,
                "preserved": preservedFields,
                "cleared": clearedFields,
                "labelUpdated": labelUpdated,
            ]
        }
    }

    static func failureJSON(_ failure: Failure) -> [String: Any] {
        ["ok": false, "code": failure.rawValue, "error": "Error: \(failure.rawValue)"]
    }

    private static func isSymlink(_ url: URL) -> Bool {
        if (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) != nil {
            return true
        }
        return (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true
    }

    /// 本地媒体探针（只读元数据/图像头，不整段解码、不写文件）。
    static func probe(url rawURL: URL, forKind trackKind: TimelineCore.TrackKind) async
        -> Result<Probe, Failure> {
        guard let normalized = VideoClipReplaceCore.normalizedPath(rawURL.path) else {
            return .failure(.invalidInput)
        }
        let url = URL(fileURLWithPath: normalized)
        let fm = FileManager.default
        if isSymlink(url) { return .failure(.sourceUnreadable) }
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: normalized, isDirectory: &isDirectory) else {
            return .failure(.sourceMissing)
        }
        guard !isDirectory.boolValue else { return .failure(.sourceUnreadable) }
        guard fm.isReadableFile(atPath: normalized) else {
            return .failure(.sourceUnreadable)
        }
        guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
              values.isRegularFile == true, values.isSymbolicLink != true else {
            return .failure(.sourceUnreadable)
        }
        let ext = url.pathExtension.lowercased()
        guard !ext.isEmpty, let type = UTType(filenameExtension: ext) else {
            return .failure(.notMedia)
        }
        if type.conforms(to: .image) {
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  CGImageSourceGetCount(source) > 0,
                  let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil)
                    as? [CFString: Any],
                  let width = properties[kCGImagePropertyPixelWidth] as? Int, width > 0,
                  let height = properties[kCGImagePropertyPixelHeight] as? Int, height > 0,
                  CGImageSourceCreateImageAtIndex(
                    source, 0,
                    [kCGImageSourceShouldCacheImmediately: false] as CFDictionary) != nil else {
                return .failure(.sourceUnreadable)
            }
            return .success(Probe(path: normalized, duration: 0,
                                  hasVideo: false, hasAudio: false, isStill: true))
        }
        let isAudioVisual = type.conforms(to: .movie) || type.conforms(to: .video)
            || type.conforms(to: .audio) || type.conforms(to: .audiovisualContent)
        guard isAudioVisual else { return .failure(.notMedia) }
        let asset = AVURLAsset(url: url)
        do {
            let duration = try await asset.load(.duration).seconds
            guard duration.isFinite, duration > 0 else {
                return .failure(.sourceUnreadable)
            }
            let videoTracks = (try? await asset.loadTracks(withMediaType: .video)) ?? []
            let audioTracks = (try? await asset.loadTracks(withMediaType: .audio)) ?? []
            let hasVideo = !videoTracks.isEmpty
            let hasAudio = !audioTracks.isEmpty
            guard hasVideo || hasAudio else { return .failure(.sourceUnreadable) }
            return .success(Probe(path: normalized, duration: duration,
                                  hasVideo: hasVideo, hasAudio: hasAudio, isStill: false))
        } catch {
            return .failure(.sourceUnreadable)
        }
    }

    private static func resolveClip(in store: VideoEditorStore, clipID: UUID)
        -> (TimelineCore.Track, TimelineCore.Clip)? {
        TimelineCore.clip(store.project, withID: clipID)
    }

    private static func isSupported(_ track: TimelineCore.Track,
                                    _ clip: TimelineCore.Clip) -> Bool {
        track.kind != .text && clip.sourceURL != nil && clip.text == nil
    }

    private static func expandedURL(_ path: String) -> URL {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        return URL(fileURLWithPath: (trimmed as NSString).expandingTildeInPath)
    }

    /// 只读预览：探测新源并返回 Core 计划；不改 store/文件。
    static func preview(store: VideoEditorStore, clipID: UUID, path: String,
                        updateLabel: Bool = false) async
        -> Result<VideoClipReplaceCore.Plan, Failure> {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .failure(.invalidInput) }
        guard let (track, clip) = resolveClip(in: store, clipID: clipID) else {
            return .failure(.clipNotFound)
        }
        guard isSupported(track, clip) else { return .failure(.unsupportedClip) }
        if let oldURL = clip.sourceURL,
           VideoClipReplaceCore.sameSource(oldURL: oldURL, newPath: trimmed) {
            return .failure(.sameSource)
        }
        let newProbe: Probe
        switch await probe(url: expandedURL(trimmed), forKind: track.kind) {
        case .failure(let failure): return .failure(failure)
        case .success(let value): newProbe = value
        }
        // 探测是异步的：用最新 clip/轨道生成计划（不写任何状态）。
        guard let (currentTrack, currentClip) = resolveClip(in: store, clipID: clipID) else {
            return .failure(.clipNotFound)
        }
        guard isSupported(currentTrack, currentClip) else {
            return .failure(.unsupportedClip)
        }
        return VideoClipReplaceCore.replace(
            clip: currentClip, trackKind: currentTrack.kind,
            probe: newProbe, updateLabel: updateLabel)
    }

    private static func makeSourceMedia(for probe: Probe,
                                        url: URL) -> VideoEditorStore.SourceMedia {
        let isStill = probe.isStill
        let imageResolution = isStill ? VideoEditorStore.imageSize(at: url) : nil
        let duration = isStill ? VideoEditorStore.defaultStillDuration : probe.duration
        return VideoEditorStore.SourceMedia(
            url: url,
            duration: duration,
            hasVideo: isStill ? true : probe.hasVideo,
            resolution: imageResolution,
            displayResolution: imageResolution,
            frameRate: 0,
            isStill: isStill,
            isMissing: false,
            fileSizeBytes: VideoEditorStore.fileSize(at: url))
    }

    /// 确认后应用：confirm 必须为 true；异步探测后重新解析 clip 并重验，最后一次
    /// `replaceSource` 原子提交（一步 undo）。任何失败均零修改。
    static func apply(store: VideoEditorStore, clipID: UUID, path: String,
                      updateLabel: Bool = false, confirm: Bool) async
        -> Result<ReplaceReceipt, Failure> {
        guard confirm else { return .failure(.confirmRequired) }
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .failure(.invalidInput) }
        guard let (track, clip) = resolveClip(in: store, clipID: clipID) else {
            return .failure(.clipNotFound)
        }
        guard isSupported(track, clip) else { return .failure(.unsupportedClip) }
        if let oldURL = clip.sourceURL,
           VideoClipReplaceCore.sameSource(oldURL: oldURL, newPath: trimmed) {
            return .failure(.sameSource)
        }
        let newProbe: Probe
        switch await probe(url: expandedURL(trimmed), forKind: track.kind) {
        case .failure(let failure): return .failure(failure)
        case .success(let value): newProbe = value
        }
        // 异步探测期间可能被删除/改源/改成文字：提交前重新解析当前 clip 再重验。
        guard let (currentTrack, currentClip) = resolveClip(in: store, clipID: clipID) else {
            return .failure(.clipNotFound)
        }
        guard isSupported(currentTrack, currentClip) else {
            return .failure(.unsupportedClip)
        }
        let plan: VideoClipReplaceCore.Plan
        switch VideoClipReplaceCore.replace(
            clip: currentClip, trackKind: currentTrack.kind,
            probe: newProbe, updateLabel: updateLabel) {
        case .failure(let failure): return .failure(failure)
        case .success(let value): plan = value
        }
        let updatedClip = VideoClipReplaceCore.apply(clip: currentClip, plan: plan)
        let source = makeSourceMedia(for: newProbe, url: plan.newSource)
        switch store.replaceSource(of: clipID, newClip: updatedClip,
                                   addingSource: source) {
        case .clipNotFound:
            return .failure(.clipNotFound)
        case .rejected:
            return .failure(.commitFailed)
        case .replaced(let sourceAdded):
            return .success(ReplaceReceipt(
                clipID: clipID,
                oldSource: plan.oldSource,
                newSource: plan.newSource,
                sourceAdded: sourceAdded,
                preservedFields: plan.preservedFields,
                clearedFields: plan.clearedFields,
                labelUpdated: plan.labelUpdated))
        }
    }
}
