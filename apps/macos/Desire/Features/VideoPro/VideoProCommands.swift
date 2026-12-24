import AppKit
import AVFoundation
import CoreFoundation
import Foundation
import os

/// VideoPro 命令 API（对齐 ImageEditorCommands）：UI、桥（POST /video/edit）、
/// Agent 共用同一套动作。时间值一律**秒**（时间线位置），与缩放无关。
/// 会话目标 = `VideoEditorStore.active`（当前打开的多轨编辑器）；
/// `editTimeline`（Agent 批式合成）不走这里——它离线构工程直接导出。
@MainActor
enum VideoProCommands {

    /// 没有编辑器会话就在新标签打开 VideoPro，等它登记（≤6 秒）。右键"加入 VideoPro"、
    /// 讲解视频"在 VideoPro 里打开"、素材互通（v0.8.91 件 10）共用——此前三处各抄
    /// 一份轮询。
    static func openEditorIfNeeded() async -> VideoEditorStore? {
        if let store = VideoEditorStore.active { return store }
        // `addTab(url: "desire://…")` 只建标签、不开内页——内页要经 InternalPages 路由
        //（桥 /new-tab 也是加完标签再 open）。此前直接 addTab，编辑器永远不登记：
        // 没开编辑器时"在 VideoPro 里打开"静默等满 6 秒什么都不发生（E70 首跑抓到）。
        guard let destination = InternalPages.parse("desire://videopro") else { return nil }
        InternalPages.openAnywhere(destination)
        for _ in 0..<24 {
            try? await Task.sleep(for: .milliseconds(250))
            if let store = VideoEditorStore.active { return store }
        }
        return nil
    }

    /// 命令入口。`store` 仅在 UI 内部直调时显式给；桥/Agent 省略它，由
    /// `session`/`file` 参数路由到对应编辑器会话（缺省 = 当前活动编辑器）。
    static func apply(_ body: [String: Any],
                      store explicitStore: VideoEditorStore? = nil) async -> [String: Any] {
        // v0.9.53 V-25：导出队列是进程级状态，不依赖已打开的编辑器会话
        // （重启后会话/内页可能尚未恢复，队列 list/requeue/clear-finished 仍须可用）。
        if let earlyAction = (body["action"] as? String)?.lowercased(), earlyAction == "exportqueue" {
            do {
                return try exportQueueOp(body)
            } catch {
                return ["error": error.localizedDescription]
            }
        }
        guard let store = explicitStore ?? VideoEditorStore.resolve(body) else {
            return ["error": VideoEditorStore.hasExplicitTarget(body)
                    ? "No video editor session matches the given session/file. GET /video/state lists sessions."
                    : "No video editor is open. Open VideoPro (desire://videopro) first."]
        }
        guard let action = (body["action"] as? String)?.lowercased(), !action.isEmpty else {
            return ["error": "Missing action"]
        }
        do {
            switch action {
            case "state":
                return state(store)
            case "new":
                store.newProject()
                store.noteProjectFile(nil)
                // 明确开新工程 = 不恢复旧草稿：关掉提示但**不删**草稿文件
                //（用户以后打开那个工程时还能恢复）。不关的话新工程的编辑
                // 会一直被"待决策草稿"挡住不落盘。
                store.pendingDraftNotice = false
                return ["ok": true]
            case "addmedia":
                let paths = (body["paths"] as? [String]) ?? []
                guard !paths.isEmpty else { return ["error": "addmedia needs paths"] }
                let urls = paths.map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) }
                store.addSourceFiles(urls)
                return ["ok": true, "count": store.sources.count]
            case "addclip":
                return try await addClip(body, store: store)
            case "addimage":
                var imageBody = body
                imageBody["track"] = "video"
                return try await addClip(imageBody, store: store)
            case "addimagesequence":
                // 图片序列导入（v0.9.23 ⑤-2）：目录里的 png/jpg/jpeg 按编号/自然序
                // 等长追加到第一条视频轨。
                let rawFolder = (body["folder"] as? String) ?? (body["path"] as? String) ?? ""
                let folder = URL(fileURLWithPath: (rawFolder as NSString).expandingTildeInPath)
                var isDirectory: ObjCBool = false
                guard !rawFolder.isEmpty,
                      FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory),
                      isDirectory.boolValue else {
                    return ["error": "addimagesequence needs an existing folder"]
                }
                if let requested = Self.number(body["fps"]),
                   !ImageSequenceCore.isValidFPS(requested) {
                    return ["error": "fps must be 1–60"]
                }
                let fps = Self.number(body["fps"]) ?? ImageSequenceCore.defaultFPS
                let analysis = ImageSequenceCore.analyze(
                    urls: ImageSequenceCore.imageURLs(in: folder), fps: fps)
                guard !analysis.frames.isEmpty else {
                    return ["error": "no png/jpg images in folder"]
                }
                let usable = analysis.frames.filter { VideoEditorStore.imageSize(at: $0) != nil }
                guard !usable.isEmpty else {
                    return ["error": "no decodable images in folder"]
                }
                guard let track = store.project.tracks.first(where: { $0.kind == .video }),
                      let next = TimelineCore.appendImageSequence(store.project,
                                                                  trackID: track.id,
                                                                  frames: usable,
                                                                  fps: analysis.fps) else {
                    return ["error": "addimagesequence rejected (no video track or bad fps)"]
                }
                store.addSourceFiles(usable)
                store.commit(next)
                return ["ok": true, "count": usable.count, "fps": analysis.fps,
                        "frameDuration": 1.0 / analysis.fps,
                        "missing": analysis.missing, "truncated": analysis.truncated,
                        "numbered": analysis.numbered, "totalFound": analysis.totalFound]
            case "addtext":
                guard let text = body["text"] as? String, !text.isEmpty else {
                    return ["error": "addtext needs text"]
                }
                let at = Self.number(body["at"]) ?? store.playhead
                let duration = Self.number(body["duration"]) ?? 3
                let trackID = store.project.tracks.first(where: { $0.kind == .text })?.id
                    ?? store.project.tracks.first!.id
                var style: TimelineCore.TitleStyle?
                if let presetName = (body["preset"] as? String)?.lowercased(),
                   let preset = TimelineCore.TitlePreset(rawValue: presetName) {
                    style = TimelineCore.TitleStyle.applying(preset: preset, to: nil)
                }
                let clip = TimelineCore.Clip(start: max(0, at), duration: max(0.5, duration),
                                             sourceURL: nil,
                                             label: String(text.prefix(12)), text: text,
                                             titleStyle: style)
                guard let next = TimelineCore.upsertClip(store.project, trackID: trackID, clip: clip) else {
                    return ["error": "addtext rejected (overlap or too short)"]
                }
                store.commit(next)
                return ["ok": true]
            case "split":
                // at 缺省 = 播放头；拆所有轨道（时间线位置的编辑语义）
                let at = Self.number(body["at"]) ?? store.playhead
                store.setPlayhead(at)
                store.splitAllTracks()
                return ["ok": true]
            case "trim":
                guard let id = Self.uuid(body["id"]) else { return ["error": "trim needs id"] }
                return try trimClip(id, body, store: store)
            case "move":
                guard let id = Self.uuid(body["id"]) else { return ["error": "move needs id"] }
                guard let (originTrack, _) = clipPair(in: store.project, id: id) else {
                    return ["error": "clip not found"]
                }
                let trackID = Self.uuid(body["track"]) ?? originTrack
                guard let at = Self.number(body["at"]) ?? (body["at"] == nil ? nil : 0) else {
                    return ["error": "move needs at"]
                }
                guard let next = TimelineCore.moveClip(store.project, clipID: id,
                                                       toTrack: trackID, start: at) else {
                    return ["error": "move rejected (overlap or track-kind mismatch)"]
                }
                store.commit(next)
                return ["ok": true]
            case "delete":
                let ids = (body["ids"] as? [String])?.compactMap(UUID.init) ?? []
                if !ids.isEmpty {
                    store.deleteClips(ids)
                } else {
                    store.deleteSelectedClips()
                }
                return ["ok": true]
            case "select":
                if let id = Self.uuid(body["id"]) {
                    store.select(clipID: id)
                    return ["ok": true, "selected": id.uuidString]
                }
                store.clearSelection()
                return ["ok": true, "selected": ""]
            case "link":
                // 音视频联动（v0.9.23 ⑤-1）：≥2 条片段成组，移动/裁边/分割/删除跟随。
                let ids = (body["ids"] as? [String])?.compactMap { UUID(uuidString: $0) } ?? []
                guard let next = TimelineCore.linkClips(store.project, ids: ids),
                      let first = ids.first,
                      let linkID = TimelineCore.clip(next, withID: first)?.1.linkID else {
                    return ["error": "link needs ids of at least two existing clips"]
                }
                store.commit(next)
                return ["ok": true, "linkID": linkID.uuidString,
                        "ids": TimelineCore.linkedIDs(next, clipID: first).map(\.uuidString)]
            case "unlink":
                let id = Self.uuid(body["id"])
                    ?? ((body["ids"] as? [String])?.first.flatMap { UUID(uuidString: $0) })
                guard let id, TimelineCore.clip(store.project, withID: id) != nil else {
                    return ["error": "unlink needs id or ids"]
                }
                store.commit(TimelineCore.unlinkClips(store.project, clipID: id))
                return ["ok": true]
            case "setclip":
                guard let id = Self.uuid(body["id"]) else { return ["error": "setclip needs id"] }
                return try setClip(id, body, store: store)
            case "mask":
                guard let id = Self.uuid(body["id"]) else { return ["error": "mask needs id"] }
                guard let (trackID, _) = clipPair(in: store.project, id: id) else {
                    return ["error": "clip not found"]
                }
                let op = (body["op"] as? String ?? "set").lowercased()
                var project = store.project
                guard let trackIndex = project.tracks.firstIndex(where: { $0.id == trackID }),
                      let index = project.tracks[trackIndex].clips.firstIndex(where: {
                          $0.id == id
                      }) else {
                    return ["error": "track or clip not found"]
                }
                if op == "track" {
                    let clip = project.tracks[trackIndex].clips[index]
                    guard let source = clip.sourceURL else {
                        return ["error": "clip has no source file"]
                    }
                    let frames = await SubjectTracker.track(
                        url: source, sourceStart: clip.sourceStart,
                        duration: clip.duration)
                    guard !frames.isEmpty else {
                        return ["error": "No subject found"]
                    }
                    var mask = clip.mask ?? ClipMaskCore.Mask()
                    mask.subject = true
                    mask.keyframes = frames
                    guard let sanitized = ClipMaskCore.sanitized(mask) else {
                        return ["error": "mask rect has zero area"]
                    }
                    project.tracks[trackIndex].clips[index].mask = sanitized
                    store.commit(project)
                    return ["ok": true, "tracked": frames.count,
                            "mask": Self.maskDict(sanitized)]
                }
                if op == "clear" {
                    project.tracks[trackIndex].clips[index].mask = nil
                    store.commit(project)
                    return ["ok": true, "mask": NSNull()]
                }
                // 手绘贝塞尔路径（v0.9.18 ⑤-1）：op=set 设置整条路径；
                // op=keyframe 追加/替换某时刻的关键帧。路径优先于形状/主体。
                if op == "set" || op == "keyframe", body["path"] != nil {
                    guard let rawPoints = body["path"] as? [Any] else {
                        return ["error": "path must be an array of {x,y} points"]
                    }
                    var points: [CGPoint] = []
                    for raw in rawPoints {
                        if let dict = raw as? [String: Any],
                           let x = (dict["x"] as? NSNumber)?.doubleValue,
                           let y = (dict["y"] as? NSNumber)?.doubleValue {
                            points.append(CGPoint(x: x, y: y))
                        } else if let pair = raw as? [Any], pair.count == 2,
                                  let x = (pair[0] as? NSNumber)?.doubleValue,
                                  let y = (pair[1] as? NSNumber)?.doubleValue {
                            points.append(CGPoint(x: x, y: y))
                        } else {
                            return ["error": "each path point needs numeric x and y"]
                        }
                    }
                    guard let cleaned = RotoMaskCore.sanitizedPath(points) else {
                        return ["error": "invalid path (3–32 finite points, non-zero area)"]
                    }
                    let time = max(0, (body["at"] as? NSNumber)?.doubleValue ?? 0)
                    var mask = project.tracks[trackIndex].clips[index].mask
                        ?? ClipMaskCore.Mask()
                    if op == "set" {
                        mask.pathKeyframes = [ClipMaskCore.PathKeyframe(
                            time: time, points: cleaned)]
                    } else {
                        var frames = mask.pathKeyframes ?? []
                        frames.removeAll { abs($0.time - time) < 0.0001 }
                        frames.append(ClipMaskCore.PathKeyframe(time: time,
                                                               points: cleaned))
                        mask.pathKeyframes = frames
                    }
                    if let smooth = body["smooth"] as? Bool {
                        mask.smoothPath = smooth
                    }
                    mask.subject = false
                    guard let sanitized = ClipMaskCore.sanitized(mask) else {
                        return ["error": "mask path has zero area"]
                    }
                    project.tracks[trackIndex].clips[index].mask = sanitized
                    store.commit(project)
                    return ["ok": true, "points": cleaned.count,
                            "keyframes": sanitized.pathKeyframes?.count ?? 0,
                            "mask": Self.maskDict(sanitized)]
                }
                if op == "keyframe" {
                    return ["error": "keyframe needs path points"]
                }
                var mask = ClipMaskCore.Mask()
                if let shape = body["shape"] as? String,
                   let parsed = ClipMaskCore.Shape(rawValue: shape.lowercased()) {
                    mask.shape = parsed
                }
                if let raw = body["rect"] as? [String: Any] {
                    let x = (raw["x"] as? NSNumber)?.doubleValue ?? 0
                    let y = (raw["y"] as? NSNumber)?.doubleValue ?? 0
                    let w = (raw["width"] as? NSNumber)?.doubleValue ?? 0
                    let h = (raw["height"] as? NSNumber)?.doubleValue ?? 0
                    mask.rect = CGRect(x: x, y: y, width: w, height: h)
                }
                if let feather = (body["feather"] as? NSNumber)?.doubleValue {
                    mask.feather = feather
                }
                if let invert = body["invert"] as? Bool { mask.invert = invert }
                if let opacity = (body["opacity"] as? NSNumber)?.doubleValue {
                    mask.opacity = opacity
                }
                if let subject = body["subject"] as? Bool { mask.subject = subject }
                guard let sanitized = ClipMaskCore.sanitized(mask) else {
                    return ["error": "mask rect has zero area"]
                }
                project.tracks[trackIndex].clips[index].mask = sanitized
                store.commit(project)
                return ["ok": true, "mask": [
                    "shape": sanitized.shape.rawValue,
                    "rect": ["x": sanitized.rect.minX, "y": sanitized.rect.minY,
                             "width": sanitized.rect.width, "height": sanitized.rect.height],
                    "feather": sanitized.feather, "invert": sanitized.invert,
                    "opacity": sanitized.opacity, "subject": sanitized.subject,
                ]]
            case "envelope":
                guard let id = Self.uuid(body["id"]) else { return ["error": "envelope needs id"] }
                let rawPoints = (body["points"] as? [[String: Any]]) ?? []
                var points: [TimelineCore.VolumePoint] = []
                for point in rawPoints {
                    guard let at = point["at"] as? NSNumber,
                          let volume = point["volume"] as? NSNumber else { continue }
                    points.append(TimelineCore.VolumePoint(
                        offset: at.doubleValue,
                        volume: min(2, max(0, volume.doubleValue))))
                }
                guard let next = TimelineCore.setVolumeEnvelope(store.project, clipID: id,
                                                                points: points) else {
                    return ["error": "envelope rejected (clip not found)"]
                }
                store.commit(next)
                return ["ok": true, "points": points.count]
            case "keyframe":
                return try keyframeOp(body, store: store)
            case "color":
                return try colorOp(body, store: store)
            case "colorlook":
                return colorLookOp(body, store: store)
            case "frame":
                return try await currentFrame(body, store: store)
            case "scopes":
                return try await scopesOp(body, store: store)
            case "titlestyle":
                return try titleStyleOp(body, store: store)
            case "audiofx":
                return try audioFX(body, store: store)
            case "deflicker":
                return try await deflickerOp(body, store: store)
            case "audionorm":
                return try await audioNormOp(body, store: store)
            case "duck":
                return try duckOp(body, store: store)
            case "speedramp":
                return try speedRampOp(body, store: store)
            case "canvas":
                return canvasOp(body, store: store)
            case "recipe":
                return recipeOp(body, store: store)
            case "exportsegments":
                return try await exportSegmentsOp(body, store: store)
            case "loudness":
                let op = (body["op"] as? String)?.lowercased() ?? "set"
                switch op {
                case "get":
                    return ["ok": true, "loudnessTarget": store.project.loudnessTarget ?? NSNull()]
                case "clear":
                    store.setProjectLoudness(nil)
                    return ["ok": true, "loudnessTarget": NSNull()]
                default:
                    guard let raw = Self.number(body["target"]),
                          let target = TimelineCore.clampLoudnessTarget(raw) else {
                        return ["error": "loudness set needs target (LUFS, -40…-5)"]
                    }
                    store.setProjectLoudness(target)
                    return ["ok": true, "loudnessTarget": target]
                }
            case "freeze":
                guard let id = await store.freezeFrame(at: Self.number(body["at"]),
                                                       duration: Self.number(body["duration"]) ?? 1) else {
                    return ["error": "freeze needs a time inside a video clip (and duration >= 0.1)"]
                }
                return ["ok": true, "id": id.uuidString]
            case "reverse":
                guard let id = Self.uuid(body["id"]) else { return ["error": "reverse needs id"] }
                do {
                    try await store.reverseClip(id)
                    return ["ok": true,
                            "warning": "audio is not reversed (the clip is silent)"]
                } catch {
                    return ["error": error.localizedDescription]
                }
            case "marker":
                return try markerOp(body, store: store)
            case "range":
                return rangeOp(body, store: store)
            case "ripple":
                return try rippleOp(body, store: store)
            case "scene":
                return try await sceneOp(body, store: store)
            case "smartcut":
                return try smartCutOp(body, store: store)
            case "autoreframe":
                return try await autoReframeOp(body, store: store)
            case "roll":
                return try rollOp(body, store: store)
            case "slip":
                return try await slipOp(body, store: store)
            case "proxy":
                return try proxyOp(body, store: store)
            case "exportpreset":
                return try exportPresetOp(body, store: store)
            case "exportqueue":
                return try exportQueueOp(body)
            case "transition":
                guard let left = Self.uuid(body["left"]),
                      let right = Self.uuid(body["right"]) else {
                    return ["error": "transition needs left/right clip ids"]
                }
                let overlap = Self.number(body["overlap"]) ?? 0.5
                // 转场类型（v0.8.90）：挂在**后片段**上（进入它的效果）；非法类型报错。
                var type: TimelineCore.TransitionType?
                if let raw = body["type"] as? String {
                    guard let parsed = TimelineCore.TransitionType.allCases.first(where: {
                        $0.rawValue.lowercased() == raw.lowercased()
                    }) else {
                        return ["error": "type must be dissolve|dipToBlack|dipToWhite|wipeLeft|wipeRight|pushUp|pushDown|zoom"]
                    }
                    type = parsed
                }
                guard var next = TimelineCore.setCrossDissolve(store.project, leftID: left,
                                                                 rightID: right, overlap: overlap) else {
                    return ["error": "transition rejected (adjacent clips required)"]
                }
                // 类型直写（不走 upsertClip：交叠形成后右片段与左片段重叠，upsertClip
                // 会把它当冲突拒绝——E2E 实测后写类型全部丢失、八种转场全渲染成溶解）。
                if let type, overlap >= 0.1,
                   let typed = TimelineCore.setIncomingTransition(next, clipID: right, type: type) {
                    next = typed
                }
                store.commit(next)
                return ["ok": true, "overlap": TimelineCore.crossDissolve(after: left, in: store.project),
                        "type": (store.project.tracks.flatMap(\.clips).first { $0.id == right }?.incomingTransition ?? .dissolve).rawValue]
            case "track":
                return try trackOp(body, store: store)
            case "mixsnapshot":
                return try mixSnapshotOp(body, store: store)
            case "play":
                if let seek = Self.number(body["seek"]) {
                    store.setPlayhead(max(0, seek))
                }
                if (body["toggle"] as? Bool) == true {
                    store.togglePlay()
                }
                return ["ok": true, "playing": store.isPlaying, "playhead": store.playhead]
            case "zoom":
                guard let pps = Self.number(body["pps"]), pps >= 8, pps <= 600 else {
                    return ["error": "zoom needs pps (8...600)"]
                }
                store.pixelsPerSecond = pps
                return ["ok": true, "pps": pps]
            case "undo":
                store.undo()
                return ["ok": true, "canUndo": store.canUndo]
            case "export":
                return try await export(body, store: store)
            case "channelexport":
                return await VideoChannelExportService.run(body, store: store)
            case "parity":
                return try await parityOp(body, store: store)
            case "exportanimation":
                return try await exportAnimationOp(body, store: store)
            case "exportframes":
                return try await exportFramesOp(body, store: store)
            case "addsubtitles":
                guard let path = body["path"] as? String, !path.isEmpty else {
                    return ["error": "addsubtitles needs path (.srt/.vtt/.ass)"]
                }
                let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
                let target: SubtitleImportTarget
                if body["newTrack"] as? Bool == true {
                    target = .newTrack(named: body["name"] as? String)
                } else if let id = Self.textTrackID(body["track"], store: store) {
                    target = .track(id)
                } else {
                    target = .firstTextTrack
                }
                guard let result = store.importSubtitles(from: url, target: target) else {
                    return ["error": "No subtitle cues parsed from \(url.lastPathComponent)"]
                }
                guard result.added > 0 else {
                    return ["error": "All cues overlap existing clips"]
                }
                return ["ok": true, "added": result.added, "skipped": result.skipped,
                        "track": result.trackID.uuidString]
            case "exportsubtitles":
                guard let path = body["path"] as? String, !path.isEmpty else {
                    return ["error": "exportsubtitles needs path (.srt)"]
                }
                let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
                let trackID = Self.textTrackID(body["track"], store: store)
                let format = SubtitleCore.Format(rawValue:
                    (body["format"] as? String ?? "srt").lowercased()) ?? .srt
                guard let count = store.exportSubtitles(
                    to: url, trackID: trackID,
                    bilingual: body["bilingual"] as? Bool ?? false,
                    format: format) else {
                    return ["error": "No text clips to export"]
                }
                return ["ok": true, "path": url.path, "count": count,
                        "format": format.rawValue]
            case "subtitles":
                return try Self.subtitlesOp(body, store: store)
            case "draft":
                switch (body["op"] as? String) ?? "status" {
                case "save":
                    let key = store.draftSourceKey
                    let ok = VideoEditorDraft.save(store.project, for: key)
                    if ok {
                        VideoDraftLibrary.note(sourceKey: key, title: store.project.title,
                                               projectPath: store.projectFileURL?.path)
                    }
                    return ["ok": ok, "key": key]
                case "restore":
                    return ["ok": store.restoreDraft(), "key": store.draftSourceKey]
                case "discard":
                    store.discardDraft()
                    return ["ok": true]
                case "list":
                    let current = VideoDraftLibrary.currentDraftKey()
                    let items = VideoDraftLibrary.items(currentDraftKey: current)
                    return ["ok": true, "currentKey": current,
                            "corruptCount": items.filter(\.corrupt).count,
                            "drafts": items.map { item -> [String: Any] in
                                var row: [String: Any] = [
                                    "keyHash": item.keyHash, "title": item.title,
                                    "bytes": item.bytes, "corrupt": item.corrupt,
                                    "current": item.isCurrent,
                                ]
                                if let modified = item.modified {
                                    row["modified"] = ISO8601DateFormatter().string(from: modified)
                                }
                                if let projectPath = item.projectPath, !projectPath.isEmpty {
                                    row["projectPath"] = projectPath
                                }
                                return row
                            }]
                case "open":
                    guard let keyHash = body["keyHash"] as? String, !keyHash.isEmpty else {
                        return ["error": "draft open needs keyHash"]
                    }
                    guard VideoDraftLibrary.loadProject(keyHash: keyHash) != nil else {
                        return ["error": "draft-not-found"]
                    }
                    return ["ok": store.loadDraftFromLibrary(keyHash: keyHash),
                            "key": store.draftSourceKey]
                case "delete":
                    guard let keyHash = body["keyHash"] as? String, !keyHash.isEmpty else {
                        return ["error": "draft delete needs keyHash"]
                    }
                    let removed = VideoDraftLibrary.remove(keyHash: keyHash)
                    return ["ok": removed, "keyHash": keyHash]
                case "cleanup":
                    let removed = VideoDraftLibrary.cleanCorrupt()
                    return ["ok": true, "removed": removed]
                default:
                    return ["ok": true,
                            "key": store.draftSourceKey,
                            "exists": VideoEditorDraft.exists(for: store.draftSourceKey),
                            "pending": store.pendingDraftNotice,
                            "modified": VideoEditorDraft.modified(for: store.draftSourceKey)
                                .map { ISO8601DateFormatter().string(from: $0) } ?? ""]
                }
            case "save":
                guard let path = body["path"] as? String, !path.isEmpty else {
                    return ["error": "save needs path (.dtl)"]
                }
                let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
                let allowReplaceCorrupt = (body["allowReplaceCorrupt"] as? Bool) ?? false
                switch store.saveProject(to: url, allowReplaceCorrupt: allowReplaceCorrupt) {
                case .success(let receipt):
                    var out: [String: Any] = [
                        "ok": true, "path": url.path,
                        "bytes": receipt.bytes, "sha256": receipt.sha256,
                        "warnings": receipt.warnings,
                    ]
                    if let backup = receipt.backupPath { out["backup"] = backup }
                    if let history = receipt.historyID { out["history"] = history }
                    return out
                case .failure(let error):
                    return ["ok": false, "code": error.rawValue,
                            "error": "Error: \(error.rawValue)",
                            "message": VideoProjectSaveService.message(for: error)]
                }
            case "relink":
                guard let from = body["from"] as? String, !from.isEmpty,
                      let to = body["to"] as? String, !to.isEmpty else {
                    return ["error": "relink needs from and to (paths)"]
                }
                guard let source = store.sources.first(where: { $0.url.path == from }) else {
                    return ["error": "no source at \(from)"]
                }
                store.relinkSource(source, to: URL(fileURLWithPath: to))
                return ["ok": true, "path": to]
            case "removesource":
                guard let path = body["path"] as? String, !path.isEmpty else {
                    return ["error": "removesource needs path"]
                }
                guard let source = store.sources.first(where: { $0.url.path == path }) else {
                    return ["error": "no source at \(path)"]
                }
                store.removeSource(source)
                return ["ok": true, "sources": store.sources.count]
            case "load":
                guard let path = body["path"] as? String, !path.isEmpty else {
                    return ["error": "load needs path (.dtl)"]
                }
                let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
                guard let decoded = try? JSONDecoder().decode(
                    TimelineCore.Project.self, from: Data(contentsOf: url)) else {
                    return ["error": "load failed"]
                }
                store.loadProject(from: url)
                store.noteProjectFile(url)
                return ["ok": true, "duration": TimelineCore.projectDuration(decoded)]
            default:
                return ["error": "Unknown action: \(action)"]
            }
        } catch let error as VideoProError {
            return ["error": error.message]
        } catch {
            return ["error": error.localizedDescription]
        }
    }

    // MARK: - 动作实现

    private struct VideoProError: Error {
        let message: String
    }

    private static func number(_ value: Any?) -> Double? {
        if let d = value as? Double { return d }
        if let i = value as? Int { return Double(i) }
        if let s = value as? String { return Double(s) }
        return nil
    }

    private static func uuid(_ value: Any?) -> UUID? {
        (value as? String).flatMap(UUID.init(uuidString:))
    }

    /// (trackID, clip) 查找。
    private static func clipPair(in project: TimelineCore.Project,
                                 id: UUID) -> (UUID, TimelineCore.Clip)? {
        for track in project.tracks {
            if let clip = track.clips.first(where: { $0.id == id }) {
                return (track.id, clip)
            }
        }
        return nil
    }

    private static func maskDict(_ mask: ClipMaskCore.Mask?) -> Any {
        guard let mask else { return NSNull() }
        return ["shape": mask.shape.rawValue,
                "rect": ["x": mask.rect.minX, "y": mask.rect.minY,
                         "width": mask.rect.width, "height": mask.rect.height],
                "feather": mask.feather, "invert": mask.invert,
                "opacity": mask.opacity, "subject": mask.subject,
                "keyframes": mask.keyframes.count,
                "pathKeyframes": mask.pathKeyframes?.count ?? 0,
                "pathPoints": mask.pathKeyframes?.last?.points.count ?? 0,
                "smoothPath": mask.smoothPath]
    }

    private static func state(_ store: VideoEditorStore) -> [String: Any] {
        let project = store.project
        let anySolo = AudioMixCore.anySolo(in: project)
        let tracks: [[String: Any]] = project.tracks.map { track in
            ["id": track.id.uuidString, "kind": track.kind.rawValue,
             "name": track.name, "muted": track.muted,
             "solo": track.solo == true,
             "gainDB": TimelineCore.clampTrackGainDB(track.gainDB ?? 0),
             "audible": AudioMixCore.isAudible(track: track, anySolo: anySolo),
             "clips": track.clips.count]
        }
        let clips: [[String: Any]] = project.tracks.flatMap { track in
            track.clips.map { clip in
                ["id": clip.id.uuidString, "track": track.id.uuidString,
                 "kind": track.kind.rawValue, "start": clip.start,
                 "duration": clip.duration, "sourceStart": clip.sourceStart,
                 "label": clip.label, "text": clip.text ?? "",
                 "speed": clip.speed, "volume": clip.volume,
                 "fadeIn": clip.fadeIn, "fadeOut": clip.fadeOut,
                 "quarterTurns": clip.quarterTurns,
                 "envelope": clip.volumeEnvelope.count,
                 "keyframes": keyframeDicts(clip),
                 "color": colorDict(clip.colorGrade),
                 "deflicker": clip.deflicker.map { d -> [String: Any] in
                     ["strength": d.strength, "gainCount": d.gains?.count ?? 0,
                      "sampleInterval": d.sampleInterval]
                 } ?? NSNull(),
                 "chroma": chromaDict(clip.chromaKey),
                 "mask": maskDict(clip.mask),
                 "title": titleStyleDict(clip.titleStyle),
                 "normalizeDBFS": clip.normalizeDBFS ?? NSNull(),
                 "loudnessTarget": clip.loudnessTarget ?? NSNull(),
                 "ducking": duckingDict(clip.ducking),
                 // 音频处理链（v0.9.19 ⑤-1）：摘要给命令面/E2E 断言。
                 "audioFX": clip.audioFX.map { fx -> [String: Any] in
                     ["eqBands": fx.eq.count,
                      "compressor": fx.compressor != nil,
                      "denoise": fx.denoise != nil,
                      "gate": fx.gate != nil,
                      "limiterCeilingDB": fx.limiterCeilingDB ?? NSNull()]
                 } ?? NSNull(),
                 "speedRampTo": clip.speedRampTo ?? NSNull(),
                 "fit": (clip.fit ?? .fit).rawValue,
                 "flipH": clip.isFlippedH, "flipV": clip.isFlippedV,
                 "crop": cropDict(clip.crop),
                 "blend": (clip.blend ?? .normal).rawValue,
                 "still": clip.still,
                 "incomingTransition": (clip.incomingTransition ?? .dissolve).rawValue,
                 "reversed": clip.reversed ?? false,
                 "linkID": clip.linkID?.uuidString ?? NSNull(),
                 "selected": store.multiSelection.contains(clip.id) || store.selectedClipID == clip.id]
            }
        }
        let export: [String: Any]
        switch store.exportState {
        case .idle: export = ["state": "idle"]
        case .running(let progress): export = ["state": "running", "progress": progress]
        case .done(let url): export = ["state": "done", "path": url.path]
        case .failed(let message): export = ["state": "failed", "error": message]
        }
        // 多编辑器会话清单：桥/Agent 按 session/file 定向（ImagePro 同款）。
        let sessions: [[String: Any]] = VideoEditorStore.liveSessions.map { session in
            ["session": session.sessionID.uuidString,
             "file": session.projectFileURL?.path ?? "",
             "title": session.project.title,
             "active": session === VideoEditorStore.active,
             "duration": TimelineCore.projectDuration(session.project),
             "clips": session.project.tracks.reduce(0) { $0 + $1.clips.count }]
        }
        return ["ok": true,
                "session": store.sessionID.uuidString,
                "file": store.projectFileURL?.path ?? "",
                "sessions": sessions,
                "duration": TimelineCore.projectDuration(project),
                "playhead": store.playhead,
                "playing": store.isPlaying,
                "tracks": tracks,
                "clips": clips,
                "sources": store.sources.map { source -> [String: Any] in
                    let proxy = ProxyMediaStore.shared.proxyURL(for: source.url)
                    let state = ProxyMediaStore.shared.state(for: source.url)
                    let stateName: String
                    switch state {
                    case .none: stateName = "none"
                    case .generating: stateName = "generating"
                    case .ready: stateName = "ready"
                    case .failed(let message): stateName = "failed: \(message)"
                    }
                    var row: [String: Any] = ["id": source.id.uuidString,
                                              "path": source.url.path, "name": source.name,
                                              "duration": source.duration,
                                              "missing": source.isMissing,
                                              "width": Int(source.resolution?.width ?? 0),
                                              "height": Int(source.resolution?.height ?? 0),
                                              "proxy": proxy?.path ?? "", "proxyState": stateName]
                    if let fileSizeBytes = source.fileSizeBytes {
                        row["fileSizeBytes"] = fileSizeBytes
                    }
                    return row
                },
                "previewSources": store.lastPreviewSources,
                "previewLifecycle": store.previewDiagnostics(),
                "recipes": TimelineCore.Recipe.builtins.map { ["id": $0.id.uuidString, "name": $0.name] },
                "exportPresets": VideoExportPresetStore.shared.presets.map {
                    ["id": $0.id.uuidString, "name": $0.name, "codec": $0.codec.rawValue,
                     "height": $0.height, "frameRate": $0.frameRate,
                     "videoBitrateKbps": $0.videoBitrateKbps,
                     "audioBitrateKbps": $0.audioBitrateKbps]
                },
                "selectedExportPreset": store.selectedExportPresetName,
                "proxyUsageBytes": ProxyMediaStore.shared.diskUsage,
                "autoProxy": ProxyMediaStore.autoEnabled,
                "selected": store.multiSelection.map(\.uuidString),
                "markers": store.project.markers.map {
                    ["id": $0.id.uuidString, "time": $0.time, "name": $0.name]
                },
                "canUndo": store.canUndo,
                "canvas": canvasDict(project.canvas),
                "loudnessTarget": project.loudnessTarget ?? NSNull(),
                "pps": store.pixelsPerSecond,
                "export": export,
                "range": store.rangeSummary(),
                "exportReport": store.exportReport(),
                "queue": VideoExportQueue.shared.entries.map { $0.state },
                "exportQueue": VideoExportQueue.shared.entries.map { $0.bridgeJSON },
                // 命令表（Agent/桥自发现）：与 `apply` 的 case 一一对应，套件断言零差异。
                "capabilities": actionNames,
                "keyframeProperties": TimelineCore.Keyframe.Property.allCases.map(\.rawValue),
                "easings": TimelineCore.Keyframe.Easing.allCases.map(\.rawValue)]
    }

    /// 全部命令名（state.capabilities 的唯一来源；新增 case 必须同步这里）。
    static let actionNames: [String] = [
        "state", "new", "addmedia", "addclip", "addtext", "split", "trim", "move",
        "delete", "select", "setclip", "envelope", "keyframe", "color", "colorlook", "frame",
        "titlestyle", "audionorm", "duck", "speedramp", "marker", "range", "ripple", "smartcut", "scopes",
        "autoreframe",
        "roll", "slip", "proxy", "exportpreset", "exportqueue", "transition",
        "track", "mixsnapshot", "play", "zoom", "undo", "export", "addsubtitles", "exportsubtitles",
        "subtitles",
        "draft", "save", "load", "canvas", "addimage", "freeze", "reverse", "loudness",
        "recipe", "exportsegments", "exportanimation", "exportframes", "parity",
        "channelexport",
    ]

    /// 调色的 JSON 形态（state 用）：中性 = NSNull。
    private static func colorDict(_ grade: TimelineCore.ColorGrade?) -> Any {
        guard let grade else { return NSNull() }
        return ["exposure": grade.exposure, "contrast": grade.contrast,
                "saturation": grade.saturation, "warmth": grade.warmth,
                "tint": grade.tint, "highlights": grade.highlights,
                "shadows": grade.shadows, "sharpen": grade.sharpen,
                "vignette": grade.vignette, "preset": grade.preset.rawValue,
                "lut": grade.lutPath, "lutIntensity": grade.lutIntensity]
    }

    /// 绿幕参数的 JSON 形态（state 用）。
    private static func chromaDict(_ key: TimelineCore.ChromaKey?) -> Any {
        guard let key else { return NSNull() }
        return ["enabled": key.enabled, "colorHex": key.colorHex,
                "similarity": key.similarity, "smoothness": key.smoothness,
                "spill": key.spill]
    }

    /// 闪避参数的 JSON 形态（state 用）。
    private static func duckingDict(_ ducking: TimelineCore.Clip.Ducking?) -> Any {        guard let ducking else { return NSNull() }
        return ["amountDB": ducking.amountDB, "attack": ducking.attack, "release": ducking.release]
    }

    /// 标题样式的 JSON 形态（state 用）。
    private static func titleStyleDict(_ style: TimelineCore.TitleStyle?) -> Any {
        guard let style else { return NSNull() }
        return ["font": style.font, "weight": style.weight, "size": style.size,
                "color": style.color, "strokeWidth": style.strokeWidth,
                "strokeColor": style.strokeColor, "shadow": style.shadow,
                "background": style.background, "backgroundColor": style.backgroundColor,
                "backgroundPadding": style.backgroundPadding,
                "alignment": style.alignment.rawValue,
                "positionX": style.positionX, "positionY": style.positionY,
                "maxWidth": style.maxWidth, "safeArea": style.safeArea,
                "preset": style.preset.rawValue,
                "animation": (style.animation ?? .none).rawValue]
    }

    /// 关键帧的 JSON 形态（state / keyframe list 共用）。
    private static func keyframeDicts(_ clip: TimelineCore.Clip) -> [[String: Any]] {
        (clip.keyframes ?? []).sorted {
            ($0.property.rawValue, $0.time) < ($1.property.rawValue, $1.time)
        }.map { frame in
            ["id": frame.id.uuidString, "property": frame.property.rawValue,
             "time": frame.time, "value": frame.value, "easing": frame.easing.rawValue]
        }
    }

    /// 插片段：at 缺省 = 该轨道末尾（首尾相接）。
    private static func addClip(_ body: [String: Any], store: VideoEditorStore) async throws -> [String: Any] {
        guard let rawPath = body["path"] as? String, !rawPath.isEmpty else {
            throw VideoProError(message: "addclip needs path")
        }
        let url = URL(fileURLWithPath: (rawPath as NSString).expandingTildeInPath)
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw VideoProError(message: "file not found: \(url.lastPathComponent)")
        }
        // 素材池登记（异步探测，UI 可见）；命令层不等它——自己同步探测。
        store.addSourceFiles([url])
        // 静态图（v0.8.90）：没有时长，duration = 参数或默认 3s，固定落视频轨。
        let isStill = VideoEditorStore.isImageURL(url)
        let asset = AVURLAsset(url: url)
        let probed: Double?
        if isStill {
            probed = VideoEditorStore.defaultStillDuration
        } else {
            probed = await MediaEditProbe.duration(url)
        }
        let hasVideo: Bool
        if isStill {
            hasVideo = true
        } else {
            hasVideo = ((try? await asset.loadTracks(withMediaType: .video).count) ?? 0) > 0
        }
        guard let probed, probed > 0 else {
            throw VideoProError(message: "cannot probe duration (unsupported container?)")
        }
        let kindName = (body["track"] as? String)?.lowercased() ?? (hasVideo ? "video" : "audio")
        guard let kind: TimelineCore.TrackKind = kindName == "audio" ? .audio : (kindName == "video" ? .video : nil) else {
            throw VideoProError(message: "track must be video or audio")
        }
        if isStill, kind == .audio {
            throw VideoProError(message: "images go to the video track")
        }
        if isStill, VideoEditorStore.imageSize(at: url) == nil {
            throw VideoProError(message: "cannot decode image (unsupported or corrupt)")
        }
        // 可指名轨道（多条音频轨时按 id 落位）；不给就用该类别第一条。
        let track: TimelineCore.Track
        if let rawTrack = body["trackID"] as? String {
            guard let trackID = UUID(uuidString: rawTrack),
                  let named = store.project.tracks.first(where: { $0.id == trackID }) else {
                throw VideoProError(message: "trackID not found")
            }
            guard named.kind == kind else {
                throw VideoProError(message: "trackID kind mismatch (expected \(kindName))")
            }
            track = named
        } else if let first = store.project.tracks.first(where: { $0.kind == kind }) {
            track = first
        } else {
            throw VideoProError(message: "no \(kindName) track")
        }
        let inPoint = max(0, Self.number(body["in"]) ?? 0)
        let speed = min(4, max(0.25, Self.number(body["speed"]) ?? 1))
        let volume = min(2, max(0, Self.number(body["volume"]) ?? 1))
        let duration: Double
        if let requested = Self.number(body["duration"]), requested > 0 {
            duration = requested
        } else {
            guard probed > inPoint else {
                throw VideoProError(message: "in-point beyond source end; pass duration")
            }
            duration = (probed - inPoint) / speed
        }
        let trackEnd = track.clips.map { $0.end }.max() ?? 0
        let at = Self.number(body["at"]) ?? trackEnd
        var clip = TimelineCore.Clip(start: max(0, at), duration: duration,
                                     sourceStart: inPoint, sourceURL: url,
                                     label: url.lastPathComponent,
                                     speed: isStill ? 1 : speed, volume: volume)
        clip.isStill = isStill ? true : nil
        guard var next = TimelineCore.upsertClip(store.project, trackID: track.id, clip: clip) else {
            throw VideoProError(message: "addclip rejected (overlap or too short)")
        }
        // 画布采纳（v0.8.90）：自动画布 + 插入前无视频片段 → 钉成素材显示画幅。
        if kind == .video, next.canvas == nil,
           let geometry = await VideoEditorStore.probeGeometry(url),
           let canvas = TimelineCore.canvasToAdopt(
                in: store.project,
                width: Int(geometry.size.width.rounded()),
                height: Int(geometry.size.height.rounded()),
                frameRate: geometry.frameRate) {
            next.canvas = canvas
        }
        store.commit(next)
        return ["ok": true, "id": clip.id.uuidString, "start": clip.start, "duration": duration,
                "canvas": canvasDict(next.canvas)]
    }

    /// 裁边（等效 trim handle）：start（裁头，入点随速度折算平移）/ duration /
    /// sourceStart 任意组合。
    private static func trimClip(_ id: UUID, _ body: [String: Any],
                                 store: VideoEditorStore) throws -> [String: Any] {
        guard let (trackID, original) = clipPair(in: store.project, id: id) else {
            throw VideoProError(message: "clip not found")
        }
        var clip = original
        let minDuration = TimelineCore.minClipDuration
        var headDelta: Double?
        if let newStart = Self.number(body["start"]), newStart != clip.start {
            let delta = newStart - clip.start
            guard let moved = TimelineCore.moveClip(store.project, clipID: id,
                                                    toTrack: trackID, start: newStart) else {
                throw VideoProError(message: "start rejected (overlap)")
            }
            store.commit(moved)
            clip.sourceStart = max(0, clip.sourceStart + delta * max(clip.speed, 0.01))
            clip.duration = max(minDuration, clip.duration - delta)
            headDelta = delta
        }
        if let newDuration = Self.number(body["duration"]) {
            clip.duration = max(minDuration, newDuration)
        }
        // 关键帧钉在源内容上：裁头后整体前移、裁掉的边缘补求值帧（同 UI 裁边）。
        if headDelta != nil || body["duration"] != nil {
            clip.keyframes = TimelineCore.rebased(clip.keyframes, by: headDelta ?? 0,
                                                  duration: clip.duration)
        }
        if let newSourceStart = Self.number(body["sourceStart"]) {
            clip.sourceStart = max(0, newSourceStart)
        }
        guard let next = TimelineCore.upsertClip(store.project, trackID: trackID, clip: clip) else {
            throw VideoProError(message: "trim rejected")
        }
        store.commit(next)
        return ["ok": true, "start": clip.start, "duration": clip.duration,
                "sourceStart": clip.sourceStart]
    }

    /// 片段属性：speed/volume/fadeIn/fadeOut/rotate（rotate 作用于选中）。
    private static func setClip(_ id: UUID, _ body: [String: Any],
                                store: VideoEditorStore) throws -> [String: Any] {
        guard store.project.tracks.flatMap({ $0.clips }).contains(where: { $0.id == id }) else {
            throw VideoProError(message: "clip not found")
        }
        store.select(clipID: id)
        if let speed = Self.number(body["speed"]) {
            store.setSpeed(of: id, min(4, max(0.25, speed)))
        }
        let volume = Self.number(body["volume"])
        let fadeIn = Self.number(body["fadeIn"])
        let fadeOut = Self.number(body["fadeOut"])
        if volume != nil || fadeIn != nil || fadeOut != nil {
            store.setAudioEffects(of: id, volume: volume,
                                  fadeIn: fadeIn, fadeOut: fadeOut)
        }
        if let turns = (body["rotate"] as? NSNumber)?.intValue, turns != 0 {
            store.rotateSelected(turns)
        }
        // 构图（v0.8.90）：fit / flipH / flipV / crop 任意组合，一次提交。
        if body["fit"] != nil || body["flipH"] != nil || body["flipV"] != nil || body["crop"] != nil
            || body["blend"] != nil || body["chroma"] != nil {
            guard let (trackID, original) = clipPair(in: store.project, id: id) else {
                throw VideoProError(message: "clip not found")
            }
            var clip = original
            if let name = body["fit"] as? String {
                guard let fit = TimelineCore.FitMode(rawValue: name.lowercased()) else {
                    throw VideoProError(message: "fit must be fit|fill|stretch")
                }
                clip.fit = fit
            }
            if let flip = body["flipH"] as? Bool { clip.flipH = flip }
            if let flip = body["flipV"] as? Bool { clip.flipV = flip }
            if let name = body["blend"] as? String {
                // 大小写不敏感（softLight/hardLight 驼峰别被 lowercased 吃掉）
                guard let blend = TimelineCore.BlendMode.allCases.first(where: {
                    $0.rawValue.lowercased() == name.lowercased()
                }) else {
                    throw VideoProError(message: "blend must be normal|multiply|screen|overlay|darken|lighten|add|softLight|hardLight")
                }
                clip.blend = blend == .normal ? nil : blend
            }
            if let raw = body["crop"] {
                if raw is NSNull {
                    clip.crop = nil
                } else if let dict = raw as? [String: Any] {
                    // 只给部分边时其余沿用它？不——裁切是整体语义：缺省边 = 0。
                    let edges = TimelineCore.CropEdges(
                        left: Self.number(dict["left"]) ?? 0, top: Self.number(dict["top"]) ?? 0,
                        right: Self.number(dict["right"]) ?? 0, bottom: Self.number(dict["bottom"]) ?? 0)
                    guard edges.isValid else {
                        throw VideoProError(message: "crop invalid: each edge 0...0.45 and opposite edges must sum to < 0.5")
                    }
                    clip.crop = edges.isEmpty ? nil : edges
                } else {
                    throw VideoProError(message: "crop must be an object {left,top,right,bottom} or null")
                }
            }
            if let raw = body["chroma"] {
                if raw is NSNull {
                    clip.chromaKey = nil
                } else if let dict = raw as? [String: Any] {
                    var key = clip.chromaKey ?? TimelineCore.ChromaKey()
                    if let enabled = dict["enabled"] as? Bool { key.enabled = enabled }
                    if let hex = (dict["colorHex"] as? String) ?? (dict["color"] as? String) {
                        guard VideoChromaCore.Key(hex: hex) != nil else {
                            throw VideoProError(message: "chroma colorHex must be #RRGGBB")
                        }
                        key.colorHex = hex
                    }
                    if let value = Self.number(dict["similarity"]) { key.similarity = value }
                    if let value = Self.number(dict["smoothness"]) { key.smoothness = value }
                    if let value = Self.number(dict["spill"]) { key.spill = value }
                    clip.chromaKey = key.enabled ? key.clamped() : nil
                } else {
                    throw VideoProError(message: "chroma must be an object {enabled,colorHex,similarity,smoothness,spill} or null")
                }
            }
            guard let next = TimelineCore.upsertClip(store.project, trackID: trackID, clip: clip) else {
                throw VideoProError(message: "setclip framing rejected")
            }
            store.commit(next)
        }
        return ["ok": true]
    }

    /// 关键帧（v0.8.89）：op add（默认）/ move / remove / clear / list。
    /// - add：id + property + value；time = 片段内偏移（秒），缺省取 at（时间线
    ///   位置）再缺省取播放头；easing 缺省 linear。同属性同时间覆盖，返回关键帧 id。
    /// - move：id + keyframe + time（新偏移）。
    /// - remove：id + keyframe（单帧）或 property（整条属性轨）。
    /// - clear：id（全部属性）。
    /// - list：id 缺省 = 全部片段。
    private static func keyframeOp(_ body: [String: Any],
                                   store: VideoEditorStore) throws -> [String: Any] {
        let op = (body["op"] as? String)?.lowercased() ?? "add"
        let property = (body["property"] as? String).flatMap { name in
            TimelineCore.Keyframe.Property.allCases.first {
                $0.rawValue.lowercased() == name.lowercased()
            }
        }
        if op == "list" {
            if let id = Self.uuid(body["id"]) {
                guard let (_, clip) = clipPair(in: store.project, id: id) else {
                    throw VideoProError(message: "clip not found")
                }
                let curves = TimelineCore.Keyframe.Property.allCases.map { property -> [String: Any] in
                    let points = KeyframeCurveCore.points(from: clip.keyframes ?? [], property: property)
                    return ["property": property.rawValue,
                            "points": points.map {
                                ["time": $0.time, "value": $0.value,
                                 "easing": $0.easing.rawValue]
                            }]
                }.filter { !(($0["points"] as? [[String: Any]])?.isEmpty ?? true) }
                return ["ok": true, "id": id.uuidString,
                        "keyframes": keyframeDicts(clip), "curves": curves]
            }
            let all: [[String: Any]] = store.project.tracks.flatMap { track in
                track.clips.map { ["id": $0.id.uuidString, "keyframes": keyframeDicts($0)] }
            }
            return ["ok": true, "clips": all]
        }
        guard let id = Self.uuid(body["id"]) else {
            throw VideoProError(message: "keyframe needs id (clip)")
        }
        guard let (trackID, clip) = clipPair(in: store.project, id: id) else {
            throw VideoProError(message: "clip not found")
        }
        // 关键帧时间 = 片段内偏移：time 直接给偏移，at 给时间线位置，都没有 = 播放头。
        func offset() -> Double {
            if let time = Self.number(body["time"]) { return time }
            if let at = Self.number(body["at"]) { return at - clip.start }
            return store.playhead - clip.start
        }
        func commitFrame(_ frame: TimelineCore.Keyframe) throws -> [String: Any] {
            guard let next = TimelineCore.setKeyframe(store.project, clipID: id,
                                                      keyframe: frame) else {
                throw VideoProError(message: "keyframe rejected")
            }
            store.commit(next)
            return ["ok": true, "keyframe": frame.id.uuidString,
                    "property": frame.property.rawValue, "time": frame.time,
                    "value": frame.value, "easing": frame.easing.rawValue]
        }
        switch op {
        case "copy":
            guard let property else {
                throw VideoProError(message: "keyframe copy needs property")
            }
            guard let clipboard = KeyframeCurveCore.clipboard(
                from: clip.keyframes ?? [], property: property) else {
                throw VideoProError(message: "no keyframes for property \(property.rawValue)")
            }
            store.keyframeClipboard = clipboard
            return ["ok": true, "property": property.rawValue,
                    "points": clipboard.points.count]
        case "paste":
            guard let clipboard = store.keyframeClipboard else {
                throw VideoProError(message: "keyframe clipboard is empty")
            }
            let propertyToPaste = property ?? clipboard.property
            guard propertyToPaste == clipboard.property else {
                throw VideoProError(message: "clipboard holds \(clipboard.property.rawValue), not \(propertyToPaste.rawValue)")
            }
            let start = min(max(0, offset()), clip.duration)
            let pasted = KeyframeCurveCore.pasted(
                clipboard, at: start,
                into: (clip.keyframes ?? []).filter { $0.property != propertyToPaste })
            var updated = clip
            updated.keyframes = pasted.isEmpty ? nil : pasted
            guard let next = TimelineCore.upsertClip(store.project, trackID: trackID,
                                                     clip: updated) else {
                throw VideoProError(message: "keyframe paste rejected")
            }
            store.commit(next)
            return ["ok": true, "property": propertyToPaste.rawValue,
                    "pasted": clipboard.points.count, "at": start]
        case "add", "set":
            guard let property else {
                throw VideoProError(message: "keyframe property must be one of: "
                                    + TimelineCore.Keyframe.Property.allCases.map(\.rawValue)
                                        .joined(separator: ", "))
            }
            guard let rawValue = Self.number(body["value"]) else {
                throw VideoProError(message: "keyframe add needs value")
            }
            let easing = (body["easing"] as? String)
                .flatMap(TimelineCore.Keyframe.Easing.init(rawValue:)) ?? .linear
            let time = min(max(0, offset()), clip.duration)
            var frameID = Self.uuid(body["keyframe"])
            if frameID == nil {
                // 没给关键帧 id：落在既有帧上就是"改值"（保住 id），否则新建。
                frameID = clip.keyframes?.first(where: {
                    $0.property == property && abs($0.time - time) < 1e-4
                })?.id
            }
            return try commitFrame(TimelineCore.Keyframe(
                id: frameID ?? UUID(),
                time: time,
                property: property,
                value: property.clamped(rawValue),
                easing: easing))
        case "move":
            guard let frameID = Self.uuid(body["keyframe"]),
                  let time = Self.number(body["time"]),
                  let existing = clip.keyframes?.first(where: { $0.id == frameID }) else {
                throw VideoProError(message: "keyframe move needs keyframe (id) and time")
            }
            var moved = existing
            moved.time = min(max(0, time), clip.duration)
            return try commitFrame(moved)
        case "remove":
            if let frameID = Self.uuid(body["keyframe"]) {
                guard let next = TimelineCore.removeKeyframe(store.project, clipID: id,
                                                             keyframeID: frameID) else {
                    throw VideoProError(message: "keyframe not found")
                }
                store.commit(next)
                return ["ok": true, "removed": frameID.uuidString]
            }
            guard let property else {
                throw VideoProError(message: "keyframe remove needs keyframe (id) or property")
            }
            var updated = clip
            let before = updated.keyframes?.count ?? 0
            let kept = (updated.keyframes ?? []).filter { $0.property != property }
            guard kept.count != before else {
                throw VideoProError(message: "no keyframes for property \(property.rawValue)")
            }
            updated.keyframes = kept.isEmpty ? nil : kept
            guard let next = TimelineCore.upsertClip(store.project, trackID: trackID,
                                                     clip: updated) else {
                throw VideoProError(message: "keyframe remove rejected")
            }
            store.commit(next)
            return ["ok": true, "removed": before - kept.count]
        case "clear":
            guard let frames = clip.keyframes, frames.isEmpty == false else {
                throw VideoProError(message: "clip has no keyframes")
            }
            var updated = clip
            updated.keyframes = nil
            guard let next = TimelineCore.upsertClip(store.project, trackID: trackID,
                                                     clip: updated) else {
                throw VideoProError(message: "keyframe clear rejected")
            }
            store.commit(next)
            return ["ok": true, "removed": frames.count]
        default:
            throw VideoProError(message: "keyframe op must be add|move|remove|clear|list|copy|paste")
        }
    }

    /// 调色（v0.8.89；v0.9.28 加烘焙导出/批量复用）：
    /// op set（默认，缺省字段保持现值）/ preset / clear / lut / lutoff / exportlut / applylut。
    /// - set：id + exposure/contrast/saturation/warmth/tint/highlights/shadows/
    ///   sharpen/vignette/lutIntensity（只给要改的字段；全中性自动清除）。
    /// - preset：id + name: none|mono|warm|cool|film|clarity
    /// - lut：id + path（.cube 复制进受管目录）；lutoff：id（移除 LUT）
    /// - exportlut：id + path + dimension?（2-64 默认 17）+ title?（烘焙当前完整 grade 写出 .cube）
    /// - applylut：path + ids? 或 allVideoClips?:true（一次性套到多条视频/图片片段，一步 undo）
    private static func colorLookOp(_ body: [String: Any], store: VideoEditorStore) -> [String: Any] {
        let op = (body["op"] as? String)?.lowercased() ?? "list"
        func looksJSON(_ looks: [TimelineCore.ColorLook]) -> [[String: Any]] {
            looks.map { look in
                var row: [String: Any] = ["id": look.id.uuidString, "name": look.name,
                                          "preset": look.grade.preset.rawValue]
                if !look.grade.lutPath.isEmpty { row["lutPath"] = look.grade.lutPath }
                return row
            }
        }
        switch op {
        case "list":
            return ["ok": true, "looks": looksJSON(store.project.colorLooks ?? [])]
        case "save":
            guard let name = body["name"] as? String else { return ["error": "colorlook save needs name"] }
            let clipID: UUID?
            if let raw = body["clip"] as? String { clipID = UUID(uuidString: raw) }
            else { clipID = store.selectedClipID }
            guard let clipID else { return ["error": "colorlook save needs clip or a selected clip"] }
            switch store.saveColorLook(name: name, from: clipID) {
            case .failure(let failure): return ["error": failure.rawValue]
            case .success(let look):
                return ["ok": true, "look": ["id": look.id.uuidString, "name": look.name],
                        "looks": looksJSON(store.project.colorLooks ?? [])]
            }
        case "apply":
            guard let raw = body["id"] as? String, let id = UUID(uuidString: raw),
                  let rawClip = body["clip"] as? String, let clipID = UUID(uuidString: rawClip) else {
                return ["error": "colorlook apply needs id and clip"]
            }
            if let failure = store.applyColorLook(id, on: clipID) { return ["error": failure.rawValue] }
            return ["ok": true, "applied": id.uuidString, "clip": clipID.uuidString]
        case "rename":
            guard let raw = body["id"] as? String, let id = UUID(uuidString: raw),
                  let name = body["name"] as? String else {
                return ["error": "colorlook rename needs id and name"]
            }
            if let failure = store.renameColorLook(id, newName: name) { return ["error": failure.rawValue] }
            return ["ok": true, "looks": looksJSON(store.project.colorLooks ?? [])]
        case "remove":
            guard let raw = body["id"] as? String, let id = UUID(uuidString: raw) else {
                return ["error": "colorlook remove needs id"]
            }
            if let failure = store.removeColorLook(id) { return ["error": failure.rawValue] }
            return ["ok": true, "looks": looksJSON(store.project.colorLooks ?? [])]
        default:
            return ["error": "colorlook op must be list|save|apply|rename|remove"]
        }
    }

    private static func colorOp(_ body: [String: Any],
                                store: VideoEditorStore) throws -> [String: Any] {
        let op = (body["op"] as? String)?.lowercased() ?? "set"
        if op == "applylut" {
            guard let rawPath = body["path"] as? String, !rawPath.isEmpty else {
                throw VideoProError(message: "color applylut needs path (.cube)")
            }
            let hasAllKey = body["allVideoClips"] != nil && !(body["allVideoClips"] is NSNull)
            let all = (body["allVideoClips"] as? Bool) == true
            if hasAllKey, !all {
                throw VideoProError(message: "allVideoClips must be true when provided")
            }
            var ids: [UUID] = []
            let hasIDsKey = body["ids"] != nil && !(body["ids"] is NSNull)
            if hasIDsKey {
                guard let rawIDs = body["ids"] as? [String] else {
                    throw VideoProError(message: "ids must be an array of clip UUID strings")
                }
                for raw in rawIDs {
                    guard let parsed = UUID(uuidString: raw) else {
                        throw VideoProError(message: "invalid clip id: \(raw)")
                    }
                    ids.append(parsed)
                }
            }
            if all && hasIDsKey {
                throw VideoProError(message: "applylut takes ids or allVideoClips:true, not both")
            }
            guard all || hasIDsKey else {
                throw VideoProError(message: "applylut needs ids or allVideoClips:true")
            }
            let targets = all ? store.allVideoClipIDs : ids
            let updated = try store.applyLUTToClips(ids: targets, path: rawPath)
            return ["ok": true, "updated": updated, "allVideoClips": all]
        }
        guard let id = Self.uuid(body["id"]) else {
            throw VideoProError(message: "color needs id (clip)")
        }
        guard let (_, clip) = clipPair(in: store.project, id: id) else {
            throw VideoProError(message: "clip not found")
        }
        var grade = clip.colorGrade ?? TimelineCore.ColorGrade()
        switch op {
        case "set", "update":
            let fields: [(String, WritableKeyPath<TimelineCore.ColorGrade, Double>)] = [
                ("exposure", \TimelineCore.ColorGrade.exposure),
                ("contrast", \TimelineCore.ColorGrade.contrast),
                ("saturation", \TimelineCore.ColorGrade.saturation),
                ("warmth", \TimelineCore.ColorGrade.warmth),
                ("tint", \TimelineCore.ColorGrade.tint),
                ("highlights", \TimelineCore.ColorGrade.highlights),
                ("shadows", \TimelineCore.ColorGrade.shadows),
                ("sharpen", \TimelineCore.ColorGrade.sharpen),
                ("vignette", \TimelineCore.ColorGrade.vignette),
                ("lutIntensity", \TimelineCore.ColorGrade.lutIntensity),
            ]
            var changed = 0
            for (name, keyPath) in fields {
                if let value = Self.number(body[name]) {
                    grade[keyPath: keyPath] = value
                    changed += 1
                }
            }
            guard changed > 0 else {
                throw VideoProError(message: "color set needs at least one of: "
                                    + fields.map(\.0).joined(separator: ", "))
            }
            grade.preset = .custom
        case "preset":
            guard let raw = (body["name"] as? String)?.lowercased(),
                  let preset = TimelineCore.ColorPreset(rawValue: raw) else {
                throw VideoProError(message: "color preset name must be none|mono|warm|cool|film|clarity")
            }
            grade = TimelineCore.ColorGrade.applying(preset: preset, to: grade)
        case "clear":
            grade = TimelineCore.ColorGrade()
        case "lut":
            guard let rawPath = body["path"] as? String, !rawPath.isEmpty else {
                throw VideoProError(message: "color lut needs path (.cube)")
            }
            let source = URL(fileURLWithPath: (rawPath as NSString).expandingTildeInPath)
            guard FileManager.default.fileExists(atPath: source.path) else {
                throw VideoProError(message: "lut file not found: \(source.lastPathComponent)")
            }
            let managed: URL
            do {
                managed = try ColorGrading.importLUT(from: source)
                _ = try ColorGrading.loadLUT(path: managed.path)
            } catch {
                throw VideoProError(message: "lut parse failed: \(error.localizedDescription)")
            }
            grade.lutPath = managed.path
            grade.lutIntensity = 1
            grade.preset = .custom
        case "lutoff":
            grade.lutPath = ""
        case "exportlut":
            guard let rawPath = body["path"] as? String, !rawPath.isEmpty else {
                throw VideoProError(message: "color exportlut needs path (.cube)")
            }
            let url = URL(fileURLWithPath: (rawPath as NSString).expandingTildeInPath)
            let dimension = Int(Self.number(body["dimension"]) ?? 17)
            let title = body["title"] as? String
            let result = try store.exportLUT(clipID: id, to: url, dimension: dimension,
                                             title: title)
            return ["ok": true,
                    "path": result["path"] ?? url.path,
                    "dimension": result["dimension"] ?? dimension,
                    "bytes": result["bytes"] ?? 0,
                    "title": result["title"] ?? ""]
        default:
            throw VideoProError(message: "color op must be set|preset|clear|lut|lutoff|exportlut|applylut")
        }
        guard let next = TimelineCore.setColorGrade(store.project, clipID: id, grade: grade) else {
            throw VideoProError(message: "color rejected")
        }
        store.commit(next)
        let saved = TimelineCore.clip(next, withID: id)?.1.colorGrade
        return ["ok": true, "color": colorDict(saved)]
    }

    /// 标题样式（v0.8.89）：op set（默认，缺省字段保持现值）/ preset / clear。
    /// - set：id + font/weight/size/color/strokeWidth/strokeColor/shadow/background/
    ///   backgroundColor/backgroundPadding/alignment/positionX/positionY/maxWidth/safeArea
    /// - preset：id + name: none|lowerThird|subtitle|title|verticalCover
    private static func titleStyleOp(_ body: [String: Any],
                                     store: VideoEditorStore) throws -> [String: Any] {
        let op = (body["op"] as? String)?.lowercased() ?? "set"
        guard let id = Self.uuid(body["id"]) else {
            throw VideoProError(message: "titlestyle needs id (clip)")
        }
        guard let (_, clip) = clipPair(in: store.project, id: id) else {
            throw VideoProError(message: "clip not found")
        }
        guard clip.text != nil else {
            throw VideoProError(message: "titlestyle only applies to text clips")
        }
        switch op {
        case "set", "update":
            var style = clip.titleStyle ?? .legacy
            let numbers: [(String, WritableKeyPath<TimelineCore.TitleStyle, Double>)] = [
                ("size", \TimelineCore.TitleStyle.size),
                ("strokeWidth", \TimelineCore.TitleStyle.strokeWidth),
                ("shadow", \TimelineCore.TitleStyle.shadow),
                ("background", \TimelineCore.TitleStyle.background),
                ("backgroundPadding", \TimelineCore.TitleStyle.backgroundPadding),
                ("positionX", \TimelineCore.TitleStyle.positionX),
                ("positionY", \TimelineCore.TitleStyle.positionY),
                ("maxWidth", \TimelineCore.TitleStyle.maxWidth),
            ]
            var changed = 0
            for (name, keyPath) in numbers {
                if let value = Self.number(body[name]) {
                    style[keyPath: keyPath] = value
                    changed += 1
                }
            }
            if let weight = (body["weight"] as? NSNumber)?.intValue {
                style.weight = weight
                changed += 1
            }
            if let font = body["font"] as? String {
                style.font = font
                changed += 1
            }
            for (name, keyPath) in [("color", \TimelineCore.TitleStyle.color),
                                    ("strokeColor", \TimelineCore.TitleStyle.strokeColor),
                                    ("backgroundColor", \TimelineCore.TitleStyle.backgroundColor)] {
                if let value = body[name] as? String {
                    style[keyPath: keyPath] = value
                    changed += 1
                }
            }
            if let raw = (body["alignment"] as? String)?.lowercased() {
                guard let alignment = TimelineCore.TitleStyle.Alignment(rawValue: raw) else {
                    throw VideoProError(message: "alignment must be leading|center|trailing")
                }
                style.alignment = alignment
                changed += 1
            }
            if let safeArea = body["safeArea"] as? Bool {
                style.safeArea = safeArea
                changed += 1
            }
            if let raw = body["animation"] as? String {
                guard let animation = TimelineCore.TitleAnimation.allCases.first(where: {
                    $0.rawValue.lowercased() == raw.lowercased()
                }) else {
                    throw VideoProError(message: "animation must be none|typewriter|slideUp|pop")
                }
                style.animation = animation == .none ? nil : animation
                changed += 1
            }
            guard changed > 0 else {
                throw VideoProError(message: "titlestyle set needs at least one style field")
            }
            style.preset = .custom
            store.setTitleStyle(style, on: id)
        case "preset":
            guard let raw = (body["name"] as? String)?.lowercased(),
                  let preset = TimelineCore.TitlePreset(rawValue: raw) else {
                throw VideoProError(message: "preset name must be none|lowerThird|subtitle|title|verticalCover")
            }
            store.setTitleStyle(TimelineCore.TitleStyle.applying(preset: preset, to: clip.titleStyle),
                                on: id)
        case "clear":
            store.setTitleStyle(nil, on: id)
        default:
            throw VideoProError(message: "titlestyle op must be set|preset|clear")
        }
        let saved = TimelineCore.clip(store.project, withID: id)?.1.titleStyle
        return ["ok": true, "title": titleStyleDict(saved ?? .legacy)]
    }

    /// 音频归一化（v0.8.89）：`targetDBFS`（−30…0，缺省 −1）或 `off:true` 关闭。
    /// 只写目标值；增益在构建混音时按源峰值现算（预览/导出同源，不破坏原素材）。
    private static func audioNormOp(_ body: [String: Any],
                                    store: VideoEditorStore) async throws -> [String: Any] {
        guard let id = Self.uuid(body["id"]) else {
            throw VideoProError(message: "audionorm needs id (clip)")
        }
        guard let (_, clip) = clipPair(in: store.project, id: id),
              let url = clip.sourceURL else {
            throw VideoProError(message: "clip has no audio source")
        }
        if (body["off"] as? Bool) == true {
            store.setNormalize(nil, on: id)
            store.setLoudnessTarget(of: id, target: nil)
            return ["ok": true, "normalizeDBFS": NSNull(), "loudnessTarget": NSNull()]
        }
        // LUFS（v0.8.90）：`targetLUFS` 走综合响度（优先于峰值目标）；回执带实测值。
        if let rawTarget = Self.number(body["targetLUFS"]) {
            let target = TimelineCore.clampLoudnessTarget(rawTarget)
            guard let target else {
                throw VideoProError(message: "targetLUFS must be a number (-40…-5)")
            }
            let consumed = clip.duration * clip.effectiveAverageSpeed
            guard let loud = await AudioLoudness.measure(url: url, start: clip.sourceStart, length: consumed) else {
                throw VideoProError(message: "no audio track found in \(url.lastPathComponent)")
            }
            store.setLoudnessTarget(of: id, target: target)
            let decibels = LoudnessCore.normalizationGain(integrated: loud.integrated,
                                                          truePeak: loud.truePeak, target: target)
            return ["ok": true, "loudnessTarget": target,
                    "integratedLUFS": (loud.integrated * 10).rounded() / 10,
                    "truePeakDBTP": (loud.truePeak * 10).rounded() / 10,
                    "gainDB": (decibels * 10).rounded() / 10,
                    "peakLimited": decibels < target - loud.integrated - 0.05,
                    "gainCapped": decibels > 20 * log10(64)]
        }
        let target = Self.number(body["targetDBFS"]) ?? -1
        // 先分析一遍：没音轨时明确报错，别让用户以为归一化了。
        guard let analysis = await AudioAnalysis.analyze(url: url) else {
            throw VideoProError(message: "no audio track found in \(url.lastPathComponent)")
        }
        store.setNormalize(target, on: id)
        let gain = AudioAnalysis.gain(peakDBFS: analysis.peakDBFS, targetDBFS: min(0, max(-30, target)))
        return ["ok": true, "normalizeDBFS": min(0, max(-30, target)),
                "sourcePeakDBFS": analysis.peakDBFS, "gainDB": 20 * log10(gain)]
    }

    /// 闪避（v0.8.89）：`amountDB`（−30…0，缺省 −12）、`attack`/`release`（秒）；
    /// `off:true` 关闭。区间 = **其他音频片段**（音量 > 0）的时间范围。
    private static func duckOp(_ body: [String: Any],
                               store: VideoEditorStore) throws -> [String: Any] {
        guard let id = Self.uuid(body["id"]) else {
            throw VideoProError(message: "duck needs id (clip)")
        }
        guard let (_, clip) = clipPair(in: store.project, id: id), clip.sourceURL != nil else {
            throw VideoProError(message: "clip has no audio source")
        }
        if (body["off"] as? Bool) == true {
            store.setDucking(nil, on: id)
            return ["ok": true, "ducking": NSNull()]
        }
        var ducking = clip.ducking ?? TimelineCore.Clip.Ducking()
        if let amount = Self.number(body["amountDB"]) { ducking.amountDB = amount }
        if let attack = Self.number(body["attack"]) { ducking.attack = attack }
        if let release = Self.number(body["release"]) { ducking.release = release }
        store.setDucking(ducking, on: id)
        let saved = TimelineCore.clip(store.project, withID: id)?.1.ducking ?? ducking
        return ["ok": true, "ducking": duckingDict(saved)]
    }

    /// 速度曲线（v0.8.89）：视频片段从当前 speed 线性过渡到 `to`（0.25–4）；
    /// `off:true` 关闭。
    private static func speedRampOp(_ body: [String: Any],
                                    store: VideoEditorStore) throws -> [String: Any] {
        guard let id = Self.uuid(body["id"]) else {
            throw VideoProError(message: "speedramp needs id (clip)")
        }
        guard let (trackID, clip) = clipPair(in: store.project, id: id) else {
            throw VideoProError(message: "clip not found")
        }
        guard TimelineCore.track(store.project, withID: trackID)?.kind == .video,
              clip.sourceURL != nil else {
            throw VideoProError(message: "speed ramp applies to video clips only")
        }
        if (body["off"] as? Bool) == true {
            store.setSpeedRamp(nil, on: id)
            return ["ok": true, "speedRampTo": NSNull()]
        }
        guard let to = Self.number(body["to"]) else {
            throw VideoProError(message: "speedramp needs to (0.25...4)")
        }
        store.setSpeedRamp(to, on: id)
        let saved = TimelineCore.clip(store.project, withID: id)?.1
        return ["ok": true, "speed": saved?.speed ?? clip.speed,
                "speedRampTo": saved?.speedRampTo ?? NSNull()]
    }

    /// 标记/章节（v0.8.89）：op add（默认）/ remove / rename / list / export。
    /// - add：at（缺省 = 播放头）+ name?
    /// - remove/rename：id（rename 还要 name）
    /// - export：path（写 "MM:SS 名称" 文本）
    /// 画布（v0.8.90）：get / set（preset 或 width+height，或只给 frameRate/
    /// background 改当前画布）/ clear（回到自动 = 按首段素材）。
    private static func canvasOp(_ body: [String: Any],
                                 store: VideoEditorStore) -> [String: Any] {
        let op = (body["op"] as? String)?.lowercased() ?? "set"
        switch op {
        case "get":
            return ["ok": true, "canvas": canvasDict(store.project.canvas)]
        case "clear":
            store.setCanvas(nil)
            return ["ok": true, "canvas": NSNull()]
        case "set":
            var canvas: TimelineCore.Canvas
            if let name = body["preset"] as? String {
                guard let preset = TimelineCore.Canvas.preset(named: name) else {
                    return ["error": "unknown canvas preset: \(name) (1080p|4k|vertical|square)"]
                }
                // 预设只换尺寸：帧率/背景色沿用当前（可被下面的参数覆盖）。
                canvas = preset
                canvas.frameRate = store.effectiveCanvas.frameRate
                canvas.background = store.effectiveCanvas.background
            } else if body["width"] != nil || body["height"] != nil {
                guard let width = Self.number(body["width"]), let height = Self.number(body["height"]),
                      width > 0, height > 0 else {
                    return ["error": "canvas set needs preset or width+height"]
                }
                canvas = TimelineCore.Canvas(width: Int(width), height: Int(height),
                                             frameRate: store.effectiveCanvas.frameRate,
                                             background: store.effectiveCanvas.background)
            } else {
                // 只改帧率/背景色：以当前生效画布为底（自动画布则按首段素材钉住）。
                canvas = store.effectiveCanvas
            }
            if let rate = Self.number(body["frameRate"]), rate > 0 {
                canvas.frameRate = Int(rate)
            }
            if let background = body["background"] as? String {
                // 空串/"clear" = 回到黑；非法色值报错而不是静默忽略。
                if background.isEmpty || background.lowercased() == "clear" {
                    canvas.background = nil
                } else if let normalized = TimelineCore.Canvas.normalizedBackground(background) {
                    canvas.background = normalized
                } else {
                    return ["error": "background must be #RRGGBB or transparent"]
                }
            }
            let clamped = canvas.clamped()
            store.setCanvas(clamped)
            return ["ok": true, "canvas": canvasDict(clamped)]
        default:
            return ["error": "canvas op must be get|set|clear"]
        }
    }

    /// 裁切的 JSON 形态：不裁 = NSNull。
    private static func cropDict(_ crop: TimelineCore.CropEdges?) -> Any {
        guard let crop else { return NSNull() }
        return ["left": crop.left, "top": crop.top, "right": crop.right, "bottom": crop.bottom]
    }

    /// 画布的 JSON 形态（state/回执用）：自动画布 = NSNull。
    private static func canvasDict(_ canvas: TimelineCore.Canvas?) -> Any {
        guard let canvas else { return NSNull() }
        return ["width": canvas.width, "height": canvas.height,
                "frameRate": canvas.frameRate,
                "background": canvas.background ?? "",
                "transparent": canvas.backgroundIsTransparent,
                "portrait": canvas.isPortrait]
    }

    /// 时间线导出范围（v0.9.46 V-18）：op status（默认）/ set {in,out} / mark {edge:in|out, at?} / clear。
    private static func rangeOp(_ body: [String: Any],
                                store: VideoEditorStore) -> [String: Any] {
        let op = (body["op"] as? String)?.lowercased() ?? "status"
        func failure(_ code: String) -> [String: Any] {
            ["ok": false, "code": code, "error": "Error: \(code)"]
        }
        switch op {
        case "status":
            return ["ok": true, "range": store.rangeSummary()]
        case "set":
            guard let start = Self.number(body["in"]),
                  let end = Self.number(body["out"]) else {
                return failure("invalid-range")
            }
            switch store.setRange(start: start, end: end) {
            case .success(let range):
                return ["ok": true, "range": store.rangeSummary(),
                        "effective": ["start": range.start, "end": range.end]]
            case .failure:
                return failure("invalid-range")
            }
        case "mark":
            guard let edge = (body["edge"] as? String)?.lowercased(),
                  edge == "in" || edge == "out" else {
                return failure("invalid-input")
            }
            var explicitAt: Double? = nil
            if let raw = body["at"], !(raw is NSNull) {
                guard let parsed = Self.number(raw) else { return failure("invalid-range") }
                explicitAt = parsed
            }
            let result: Result<TimelineRangeCore.RangeEdit, TimelineRangeCore.RangeError>
            if edge == "in" {
                result = store.markInAtPlayhead(at: explicitAt)
            } else {
                result = store.markOutAtPlayhead(at: explicitAt)
            }
            switch result {
            case .success(let edit):
                var out: [String: Any] = ["ok": true, "range": store.rangeSummary()]
                if edit.clearedOut { out["clearedOut"] = true }
                if edit.clearedIn { out["clearedIn"] = true }
                return out
            case .failure:
                return failure("invalid-range")
            }
        case "clear":
            store.clearRange()
            return ["ok": true, "range": store.rangeSummary()]
        default:
            return failure("invalid-input")
        }
    }

    private static func markerOp(_ body: [String: Any],
                                 store: VideoEditorStore) throws -> [String: Any] {
        let op = (body["op"] as? String)?.lowercased() ?? "add"
        switch op {
        case "add":
            // at 缺省 = 播放头；同位置去重（把既有标记当结果返回）
            let at = Self.number(body["at"]) ?? store.playhead
            let name = body["name"] as? String
            let before = Set(store.project.markers.map(\.id))
            store.commit(TimelineCore.addMarker(store.project, at: at, name: name))
            guard let marker = store.project.markers.first(where: { !before.contains($0.id) })
                ?? store.project.markers.first(where: { abs($0.time - max(0, at)) < 1e-3 }) else {
                throw VideoProError(message: "marker not added")
            }
            return ["ok": true, "marker": ["id": marker.id.uuidString,
                                           "time": marker.time, "name": marker.name]]
        case "remove":
            guard let id = Self.uuid(body["id"]) else {
                throw VideoProError(message: "marker remove needs id")
            }
            store.removeMarker(id)
            return ["ok": true]
        case "rename":
            guard let id = Self.uuid(body["id"]), let name = body["name"] as? String else {
                throw VideoProError(message: "marker rename needs id and name")
            }
            guard TimelineCore.renameMarker(store.project, id: id, name: name) != nil else {
                throw VideoProError(message: "marker not found")
            }
            store.renameMarker(id, name: name)
            return ["ok": true]
        case "list":
            return ["ok": true, "markers": store.project.markers.map {
                ["id": $0.id.uuidString, "time": $0.time, "name": $0.name]
            }]
        case "export":
            guard let path = body["path"] as? String, !path.isEmpty else {
                throw VideoProError(message: "marker export needs path (.txt)")
            }
            let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
            guard store.exportChapters(to: url) > 0 else {
                throw VideoProError(message: "no markers to export")
            }
            return ["ok": true, "path": url.path]
        default:
            throw VideoProError(message: "marker op must be add|remove|rename|list|export")
        }
    }

    /// 精剪（v0.8.89）：ripple {op: delete|trim, id, duration?}。
    /// 智能剪辑（v0.9.3 件 5-1）：按字幕轨（text clips）或显式 ranges 计算
    /// 保留/删除区间；`mode=preview` 只看，`apply` 走 store（整次一个 undo 步）。
    /// 场景检测（v0.9.20 ⑤-1）：采样帧差分 → 自适应阈值切点；
    /// split 按**降序**切点切段，原 clip id 始终留在左侧部分。
    private static func sceneOp(_ body: [String: Any],
                                store: VideoEditorStore) async throws -> [String: Any] {
        guard let clipID = Self.uuid(body["clip"]) else {
            return ["error": "scene needs clip (uuid)"]
        }
        guard let (_, clip) = TimelineCore.clip(store.project, withID: clipID) else {
            return ["error": "clip not found"]
        }
        let minGap = Self.number(body["minGap"]) ?? 0.5
        let sensitivity = Self.number(body["sensitivity"]) ?? 3
        let op = (body["op"] as? String) ?? "detect"

        if op == "detect" {
            guard let url = clip.sourceURL else {
                return ["error": "clip has no source file"]
            }
            let samples = try await Self.sampleFrameDiffs(url: url, fps: 4)
            let cuts = SceneDetectCore.detect(samples, sensitivity: sensitivity,
                                              minGap: minGap)
            return ["ok": true, "samples": samples.count,
                    "cuts": cuts.map { ["time": $0.time, "confidence": $0.confidence] }]
        }

        guard let cuts = body["cuts"] as? [Double], !cuts.isEmpty else {
            return ["error": "split needs cuts (times, seconds within the clip)"]
        }
        let base = Self.number(body["start"]) ?? clip.start
        let end = base + clip.duration
        let ranges = SceneDetectCore.splitRanges(cuts: cuts, start: base, end: end,
                                                 minSegment: minGap)
        guard !ranges.isEmpty else { return ["error": "no usable cut inside the clip"] }
        var project = store.project
        var applied = 0
        // 从最晚的切点往回切：原 clip id 始终保留在左侧部分。
        for bound in ranges.dropLast().map(\.upperBound).reversed() {
            if let next = TimelineCore.splitClip(project, clipID: clipID, at: bound) {
                project = next
                applied += 1
            }
        }
        store.commit(project)
        return ["ok": true, "applied": applied,
                "clips": store.project.tracks.flatMap { $0.clips }.count]
    }

    /// AVAssetImageGenerator 采样（4fps、64×36 灰度）→ 帧间差分序列。
    private static func sampleFrameDiffs(url: URL, fps: Double) async throws -> [SceneDetectCore.Sample] {
        let asset = AVURLAsset(url: url)
        let duration = CMTimeGetSeconds(try await asset.load(.duration))
        guard duration.isFinite, duration > 0.2 else { return [] }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 64, height: 36)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.1, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.1, preferredTimescale: 600)
        let step = 1.0 / max(0.5, fps)
        var times: [CMTime] = []
        var t = 0.0
        while t < duration {
            times.append(CMTime(seconds: t, preferredTimescale: 600))
            t += step
        }
        var samples: [SceneDetectCore.Sample] = []
        var previous: [UInt8]?
        var index = 0
        do {
        for try await imagePart in generator.images(for: times) {
            defer { index += 1 }
            let cg = try imagePart.image
            guard let data = cg.dataProvider?.data,
                  let bytes = CFDataGetBytePtr(data) else { continue }
            let count = CFDataGetLength(data)
            var diff = 0.0
            if let previous, previous.count == count {
                var total = 0
                for i in stride(from: 0, to: count, by: 4) {
                    total += abs(Int(bytes[i]) - Int(previous[i]))
                }
                diff = Double(total) / Double(max(1, (count / 4) * 255))
            }
            samples.append(SceneDetectCore.Sample(time: Double(index) * step, diff: diff))
            previous = (0..<count).map { bytes[$0] }
        }
        }
        return samples
    }

    /// 去闪烁（v0.9.24 ⑤-1）：strength>0 分析片段源亮度 → 写回增益序列；
    /// strength=0 清除；静态画面跳过不改。
    private static func deflickerOp(_ body: [String: Any], store: VideoEditorStore) async throws -> [String: Any] {
        guard let id = Self.uuid(body["id"]) else { return ["error": "deflicker needs id"] }
        guard let raw = Self.number(body["strength"]) else {
            return ["error": "deflicker needs strength (0...1)"]
        }
        guard let (_, clip) = TimelineCore.clip(store.project, withID: id) else {
            return ["error": "clip not found"]
        }
        let strength = min(1, max(0, raw))
        if strength <= 0.001 {
            guard let next = TimelineCore.setDeflicker(store.project, clipID: id, settings: nil) else {
                return ["error": "clip not found"]
            }
            store.commit(next)
            return ["ok": true, "id": id.uuidString, "cleared": true, "gainCount": 0]
        }
        guard let url = clip.sourceURL, !clip.still else {
            return ["error": "deflicker needs a video clip with a source file"]
        }
        do {
            let result = try await DeflickerAnalyzer.analyze(
                url: url, sourceStart: clip.sourceStart,
                sourceDuration: clip.duration * clip.effectiveAverageSpeed,
                strength: strength)
            if DeflickerCore.shouldSkip(samples: result.samples) {
                return ["ok": true, "id": id.uuidString, "skipped": true,
                        "reason": "brightness is stable; nothing to correct", "gainCount": 0]
            }
            let settings = DeflickerSettings(strength: strength, gains: result.gains,
                                             sampleInterval: result.interval)
            guard let next = TimelineCore.setDeflicker(store.project, clipID: id, settings: settings) else {
                return ["error": "clip not found"]
            }
            store.commit(next)
            let summary = DeflickerCore.summarize(result.gains)
            return ["ok": true, "id": id.uuidString, "gainCount": result.gains.count,
                    "min": summary.minGain, "max": summary.maxGain, "mean": summary.meanGain]
        } catch {
            return ["error": error.localizedDescription]
        }
    }

    private static func smartCutOp(_ body: [String: Any],
                                   store: VideoEditorStore) throws -> [String: Any] {
        guard let clipID = Self.uuid(body["clip"]) else {
            return ["error": "smartcut needs clip (uuid)"]
        }
        guard let (_, clip) = TimelineCore.clip(store.project, withID: clipID) else {
            return ["error": "clip not found"]
        }
        let options = SmartCutCore.Options(
            leadIn: Self.number(body["leadIn"]) ?? 0.12,
            leadOut: Self.number(body["leadOut"]) ?? 0.12,
            minKeep: Self.number(body["minKeep"]) ?? 0.4,
            minSilence: Self.number(body["minSilence"]) ?? 0.35,
            mergeGap: Self.number(body["mergeGap"]) ?? 0.25)
        var speech: [ClosedRange<Double>] = []
        if let raw = body["ranges"] as? [[String: Any]] {
            speech = raw.compactMap { item in
                guard let start = Self.number(item["start"]),
                      let end = Self.number(item["end"]), end > start else { return nil }
                return start...end
            }
        } else if let raw = body["ranges"] as? [[Double]] {
            speech = raw.compactMap { pair in
                guard pair.count == 2, pair[1] > pair[0] else { return nil }
                return pair[0]...pair[1]
            }
        }
        if speech.isEmpty {
            // 默认：与目标片段重叠的字幕轨（text）片段就是说话区间。
            let textTrack = store.project.tracks.first(where: { $0.kind == .text })
            speech = (textTrack?.clips ?? []).compactMap { cue in
                let start = max(cue.start, clip.start)
                let end = min(cue.end, clip.end)
                return end - start > 0.01 ? start...end : nil
            }
        }
        guard !speech.isEmpty else {
            return ["error": "No speech ranges found — transcribe the clip first (subtitles on the text track) or pass ranges"]
        }
        let plan = SmartCutCore.plan(speech: speech,
                                     clip: clip.start...clip.end, options: options)
        guard plan.hasSpeech, !plan.deletions.isEmpty else {
            return ["error": "Nothing to cut — no silence gap reaches minSilence"]
        }
        let mode = (body["mode"] as? String)?.lowercased() ?? "apply"
        let deletions = plan.deletions.map {
            ["start": $0.lowerBound, "end": $0.upperBound]
        }
        if mode == "preview" {
            return ["ok": true, "mode": "preview", "cuts": plan.deletions.count,
                    "saved": plan.savedDuration, "deletions": deletions,
                    "keeps": plan.keeps.map { ["start": $0.lowerBound, "end": $0.upperBound] }]
        }
        guard mode == "apply" else { return ["error": "mode must be preview|apply"] }
        guard let result = store.smartCut(clipID: clipID, deletions: plan.deletions) else {
            return ["error": "Smart cut failed (clip too short or layout changed)"]
        }
        return ["ok": true, "mode": "apply", "cuts": result.cuts,
                "saved": result.saved, "deletions": deletions,
                "duration": TimelineCore.projectDuration(store.project)]
    }

    /// 自动重构（v0.9.3 件 5-2）：采样片段帧 → Vision 主体框 → AutoReframeCore →
    /// positionX/Y/scale 关键帧，并把工程画布切到目标比例。整次一个 undo 步。
    private static func autoReframeOp(_ body: [String: Any],
                                      store: VideoEditorStore) async throws -> [String: Any] {
        guard let clipID = Self.uuid(body["clip"]) else {
            return ["error": "autoreframe needs clip (uuid)"]
        }
        guard let (track, clip) = TimelineCore.clip(store.project, withID: clipID) else {
            return ["error": "clip not found"]
        }
        guard let sourceURL = clip.sourceURL else {
            return ["error": "autoreframe needs a video clip with a source file"]
        }
        let canvasName = (body["canvas"] as? String ?? "9:16").lowercased()
        let target: TimelineCore.Canvas
        switch canvasName {
        case "9:16", "vertical", "portrait": target = .vertical
        case "1:1", "square": target = .square
        case "16:9", "1080p", "hd": target = .hd1080
        default:
            return ["error": "canvas must be 16:9|9:16|1:1"]
        }
        let tracked: Set<TimelineCore.Keyframe.Property> = [.positionX, .positionY, .scale]
        let existing = (clip.keyframes ?? []).filter { tracked.contains($0.property) }
        if !existing.isEmpty, (body["confirmOverwrite"] as? Bool) != true {
            return ["error": "clip already has position/scale keyframes — pass confirmOverwrite=true to replace them"]
        }

        let started = Date()
        let asset = AVURLAsset(url: sourceURL)
        guard let videoTrack = try await asset.loadTracks(withMediaType: .video).first else {
            return ["error": "source has no video track"]
        }
        let natural = try await videoTrack.load(.naturalSize)
        let transform = try await videoTrack.load(.preferredTransform)
        let orientedRect = CGRect(origin: .zero, size: natural).applying(transform)
        let sourceSize = CGSize(width: abs(orientedRect.width), height: abs(orientedRect.height))
        guard sourceSize.width > 0, sourceSize.height > 0 else {
            return ["error": "could not read the video size"]
        }

        // 采样：约 1 帧/秒，最多 60 帧（60s 素材 ≤ 8s 的目标）。
        let maxFrames = min(60, max(4, (body["maxFrames"] as? Int) ?? 48))
        let frameCount = min(maxFrames, max(4, Int(ceil(clip.duration))))
        let sourceSpan = clip.duration * max(0.05, clip.speed)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.25, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.25, preferredTimescale: 600)
        generator.maximumSize = CGSize(width: 960, height: 960)
        var samples: [AutoReframeCore.Sample] = []
        for index in 0..<frameCount {
            let fraction = Double(index) / Double(max(1, frameCount - 1))
            let offset = fraction * clip.duration
            let sourceTime = clip.sourceStart + fraction * sourceSpan
            var box: CGRect?
            if let frame = try? await generator.image(
                at: CMTime(seconds: sourceTime, preferredTimescale: 600)).image,
               let mask = await ImageAICore.subjectMask(frame),
               let bounds = ImageEditorRaster.maskBounds(mask),
               bounds.width >= 4, bounds.height >= 4 {
                box = CGRect(x: bounds.minX / CGFloat(frame.width),
                             y: bounds.minY / CGFloat(frame.height),
                             width: bounds.width / CGFloat(frame.width),
                             height: bounds.height / CGFloat(frame.height))
            }
            samples.append(AutoReframeCore.Sample(time: offset, box: box))
        }
        let options = AutoReframeCore.Options(
            smoothing: min(30, max(1, (body["smoothing"] as? Int) ?? 8)),
            minDelta: Self.number(body["minDelta"]) ?? 0.015,
            maxSpeed: Self.number(body["maxSpeed"]) ?? 0.5,
            strength: Self.number(body["strength"]) ?? 1)
        let plan = AutoReframeCore.plan(samples: samples, duration: clip.duration,
                                        sourceSize: sourceSize,
                                        canvasSize: CGSize(width: target.width,
                                                           height: target.height),
                                        options: options)
        guard plan.hasSubject, !plan.frames.isEmpty else {
            return ["error": "No subject found — nothing to reframe"]
        }
        if (body["mode"] as? String)?.lowercased() == "preview" {
            return ["ok": true, "mode": "preview", "frames": plan.frames.count,
                    "lost": plan.lostFrames, "sampled": plan.sampledFrames,
                    "scale": plan.frames.first?.scale ?? 1]
        }

        // 应用：换画布 → 清旧的位置/缩放关键帧 → 按计划逐帧写入。
        var project = store.project
        project.canvas = target
        var updated = clip
        updated.keyframes = (clip.keyframes ?? []).filter { !tracked.contains($0.property) }
        updated.fit = .fit
        guard var next = TimelineCore.upsertClip(project, trackID: track.id, clip: updated) else {
            return ["error": "could not update the clip"]
        }
        for frame in plan.frames {
            let entries: [(TimelineCore.Keyframe.Property, Double)] = [
                (.positionX, frame.positionX),
                (.positionY, frame.positionY),
                (.scale, frame.scale),
            ]
            for (property, value) in entries {
                next = TimelineCore.setKeyframe(
                    next, clipID: clipID,
                    keyframe: TimelineCore.Keyframe(time: frame.time, property: property,
                                                    value: property.clamped(value),
                                                    easing: .linear)) ?? next
            }
        }
        store.commit(next)
        return ["ok": true, "mode": "apply", "frames": plan.frames.count,
                "keyframes": plan.frames.count * 3, "lost": plan.lostFrames,
                "sampled": plan.sampledFrames, "scale": plan.frames.first?.scale ?? 1,
                "canvas": "\(target.width)x\(target.height)",
                "elapsedMs": Int(Date().timeIntervalSince(started) * 1000)]
    }

    private static func rippleOp(_ body: [String: Any],
                                 store: VideoEditorStore) throws -> [String: Any] {
        guard let id = Self.uuid(body["id"]) else {
            throw VideoProError(message: "ripple needs id (clip)")
        }
        let op = (body["op"] as? String)?.lowercased() ?? "delete"
        switch op {
        case "delete":
            guard TimelineCore.rippleDelete(store.project, clipID: id) != nil else {
                throw VideoProError(message: "clip not found")
            }
            store.rippleDelete(id)
        case "trim":
            guard let duration = Self.number(body["duration"]), duration > 0 else {
                throw VideoProError(message: "ripple trim needs duration")
            }
            guard TimelineCore.rippleTrim(store.project, clipID: id, newDuration: duration) != nil else {
                throw VideoProError(message: "ripple trim rejected (too short or clip not found)")
            }
            store.rippleTrim(id, newDuration: duration)
        default:
            throw VideoProError(message: "ripple op must be delete|trim")
        }
        return ["ok": true, "duration": TimelineCore.projectDuration(store.project)]
    }

    /// roll {left, delta}：两段之间移动剪辑点。
    private static func rollOp(_ body: [String: Any],
                               store: VideoEditorStore) throws -> [String: Any] {
        guard let left = Self.uuid(body["left"]) else {
            throw VideoProError(message: "roll needs left (clip id)")
        }
        guard let delta = Self.number(body["delta"]) else {
            throw VideoProError(message: "roll needs delta")
        }
        guard TimelineCore.rollEditPoint(store.project, leftID: left, delta: delta) != nil else {
            throw VideoProError(message: "roll rejected (clips must be adjacent, durations/source bounds)")
        }
        store.rollEditPoint(leftID: left, delta: delta)
        return ["ok": true]
    }

    /// slip {id, delta}：只改源内入点（不改起点/时长）。
    private static func slipOp(_ body: [String: Any],
                               store: VideoEditorStore) async throws -> [String: Any] {
        guard let id = Self.uuid(body["id"]) else {
            throw VideoProError(message: "slip needs id (clip)")
        }
        guard let delta = Self.number(body["delta"]) else {
            throw VideoProError(message: "slip needs delta")
        }
        guard let (_, clip) = clipPair(in: store.project, id: id),
              let url = clip.sourceURL else {
            throw VideoProError(message: "clip has no source")
        }
        let sourceDuration = await MediaEditProbe.duration(url) ?? 0
        let maxSourceStart = max(0, sourceDuration - clip.duration * clip.effectiveAverageSpeed)
        guard TimelineCore.slip(store.project, clipID: id, delta: delta,
                                maxSourceStart: maxSourceStart) != nil else {
            throw VideoProError(message: "slip rejected (source bounds)")
        }
        store.slip(id, delta: delta, maxSourceStart: maxSourceStart)
        return ["ok": true,
                "sourceStart": TimelineCore.clip(store.project, withID: id)?.1.sourceStart ?? 0]
    }

    /// 导出预设（v0.8.89）：op list | save | delete | import | export | apply。
    /// - save：name + codec（h264|hevc|prores422|prores4444|audio）+ height?/frameRate?/
    ///   videoBitrateKbps?/audioBitrateKbps?/id?（有 id = 更新）
    /// - delete：id 或 name；import/export：path；apply：name（设为 UI 默认导出预设）
    private static func exportPresetOp(_ body: [String: Any],
                                       store: VideoEditorStore) throws -> [String: Any] {
        let op = (body["op"] as? String)?.lowercased() ?? "list"
        switch op {
        case "list":
            return ["ok": true, "presets": VideoExportPresetStore.shared.presets.map {
                ["id": $0.id.uuidString, "name": $0.name, "codec": $0.codec.rawValue,
                 "height": $0.height, "frameRate": $0.frameRate,
                 "videoBitrateKbps": $0.videoBitrateKbps,
                 "audioBitrateKbps": $0.audioBitrateKbps]
            }]
        case "save":
            guard let name = body["name"] as? String, !name.isEmpty,
                  let rawCodec = (body["codec"] as? String)?.lowercased(),
                  let codec = VideoExportPreset.Codec(rawValue: rawCodec) else {
                throw VideoProError(message: "exportpreset save needs name and codec (h264|hevc|prores422|prores4444|audio)")
            }
            var preset = Self.uuid(body["id"]).flatMap { id in
                VideoExportPresetStore.shared.presets.first { $0.id == id }
            } ?? VideoExportPreset(name: name, codec: codec)
            preset.name = name
            preset.codec = codec
            if let height = (body["height"] as? NSNumber)?.intValue { preset.height = height }
            if let frameRate = (body["frameRate"] as? NSNumber)?.intValue { preset.frameRate = frameRate }
            if let bitrate = (body["videoBitrateKbps"] as? NSNumber)?.intValue {
                preset.videoBitrateKbps = bitrate
            }
            if let audio = (body["audioBitrateKbps"] as? NSNumber)?.intValue {
                preset.audioBitrateKbps = audio
            }
            let saved = VideoExportPresetStore.shared.upsert(preset)
            return ["ok": true, "id": saved.id.uuidString, "name": saved.name]
        case "delete":
            if let id = Self.uuid(body["id"]) {
                VideoExportPresetStore.shared.remove(id)
                return ["ok": true]
            }
            guard let name = body["name"] as? String,
                  let preset = VideoExportPresetStore.shared.preset(named: name) else {
                throw VideoProError(message: "exportpreset delete needs id or name")
            }
            VideoExportPresetStore.shared.remove(preset.id)
            return ["ok": true]
        case "import":
            guard let path = body["path"] as? String, !path.isEmpty else {
                throw VideoProError(message: "exportpreset import needs path")
            }
            let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
            do {
                let added = try VideoExportPresetStore.shared.importPresets(from: url)
                return ["ok": true, "added": added]
            } catch {
                throw VideoProError(message: "import failed: \(error.localizedDescription)")
            }
        case "export":
            guard let path = body["path"] as? String, !path.isEmpty else {
                throw VideoProError(message: "exportpreset export needs path")
            }
            let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
            do {
                try VideoExportPresetStore.shared.exportPresets(to: url)
                return ["ok": true, "path": url.path]
            } catch {
                throw VideoProError(message: "export failed: \(error.localizedDescription)")
            }
        case "apply":
            guard let name = body["name"] as? String else {
                throw VideoProError(message: "exportpreset apply needs name")
            }
            guard VideoExportPresetStore.shared.preset(named: name) != nil else {
                throw VideoProError(message: "preset not found: \(name)")
            }
            store.selectedExportPresetName = name
            return ["ok": true, "selected": name]
        default:
            throw VideoProError(message: "exportpreset op must be list|save|delete|import|export|apply")
        }
    }

    /// 区间导出参数（v0.8.90）：in/out（秒）；缺省 nil = 整条。
    private static func attemptFailureResponse(_ failure: VideoExportDiagnosisCore.Failure,
                                               error: Error) -> [String: Any] {
        var out = failure.bridgeJSON
        out["ok"] = false
        if out["error"] == nil {
            out["error"] = failure.detail ?? error.localizedDescription
        }
        return out
    }

    /// 导出范围解析（v0.9.46 V-18）：显式 `in`/`out` 优先（任一出现即按显式，缺省 0/duration，
    /// 严格校验，非法返回 `invalid-range`）；都未给时采用工程保存的有效范围（nil = 全片）。
    private static func exportRange(_ body: [String: Any], duration: Double,
                                    projectRange: (start: Double, end: Double)?)
        -> Result<(start: Double, end: Double)?, TimelineRangeCore.RangeError> {
        let hasIn = body["in"] != nil && !(body["in"] is NSNull)
        let hasOut = body["out"] != nil && !(body["out"] is NSNull)
        guard hasIn || hasOut else { return .success(projectRange) }
        var start = 0.0
        var end = duration
        if hasIn {
            guard let value = Self.number(body["in"]) else { return .failure(.invalidInput) }
            start = value
        }
        if hasOut {
            guard let value = Self.number(body["out"]) else { return .failure(.invalidInput) }
            end = value
        }
        switch TimelineRangeCore.validate(start: start, end: end, duration: duration) {
        case .success(let range): return .success(range)
        case .failure(let error): return .failure(error)
        }
    }

    private static func rangeJSON(_ range: (start: Double, end: Double)?) -> Any {
        guard let range else { return NSNull() }
        return ["start": range.start, "end": range.end]
    }

    /// 出片配方（v0.8.90）：op list（默认）| apply {name 或 path} | export {name, path}。
    /// apply 只改设置（画幅/适配/转场/标题/响度/导出预设），不重排时间线。
    private static func recipeOp(_ body: [String: Any], store: VideoEditorStore) -> [String: Any] {
        let op = (body["op"] as? String)?.lowercased() ?? "list"
        func recipeDict(_ recipe: TimelineCore.Recipe) -> [String: Any] {
            var dict: [String: Any] = ["id": recipe.id.uuidString, "name": recipe.name,
                                       "fit": (recipe.fit ?? .fit).rawValue,
                                       "transition": (recipe.transition ?? .dissolve).rawValue,
                                       "transitionOverlap": recipe.transitionOverlap]
            dict["canvas"] = canvasDict(recipe.canvas)
            dict["titlePreset"] = (recipe.title?.preset ?? .none).rawValue
            dict["titleAnimation"] = (recipe.title?.animation ?? .none).rawValue
            dict["loudnessTarget"] = recipe.loudnessTarget ?? NSNull()
            dict["exportPreset"] = recipe.exportPreset ?? ""
            return dict
        }
        switch op {
        case "list":
            return ["ok": true, "recipes": TimelineCore.Recipe.builtins.map(recipeDict)]
        case "apply":
            let recipe: TimelineCore.Recipe?
            if let name = body["name"] as? String {
                recipe = TimelineCore.Recipe.builtIn(named: name)
            } else if let path = body["path"] as? String {
                recipe = (try? Data(contentsOf: URL(fileURLWithPath: (path as NSString).expandingTildeInPath)))
                    .flatMap { try? SyncJSON.makeDecoder().decode(TimelineCore.Recipe.self, from: $0) }
            } else {
                recipe = nil
            }
            guard let recipe else { return ["error": "recipe apply needs a built-in name or a JSON path"] }
            let preset = store.applyRecipe(recipe)
            return ["ok": true, "recipe": recipe.name, "exportPreset": preset ?? "",
                    "selectedExportPreset": store.selectedExportPresetName]
        case "export":
            guard let name = body["name"] as? String, let recipe = TimelineCore.Recipe.builtIn(named: name),
                  let path = body["path"] as? String else {
                return ["error": "recipe export needs name and path"]
            }
            do {
                let encoder = SyncJSON.makeEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                try encoder.encode(recipe).write(to: URL(fileURLWithPath: (path as NSString).expandingTildeInPath),
                                                 options: .atomic)
                return ["ok": true, "path": path]
            } catch {
                return ["error": "recipe export failed: \(error.localizedDescription)"]
            }
        default:
            return ["error": "recipe op must be list|apply|export"]
        }
    }

    /// 分段导出（v0.8.90）：按标记把时间线切成 N 段（首段从 0、末段到结尾）。
    /// 片段导出 GIF / APNG（v0.9.25 ⑤-1）：format（缺省按扩展名）、path、start/end、fps、
    /// maxWidth、loop。范围夹到时间线内；超 30s / 帧数 >360 / 参数越界直接报错。
    private static func exportAnimationOp(_ body: [String: Any],
                                         store: VideoEditorStore) async throws -> [String: Any] {
        guard let rawPath = body["path"] as? String, !rawPath.isEmpty else {
            throw VideoProError(message: "exportanimation needs path (.gif or .png)")
        }
        let format: VideoAnimationExportCore.Format
        if let rawFormat = (body["format"] as? String)?.lowercased(), !rawFormat.isEmpty {
            guard let parsed = VideoAnimationExportCore.Format(rawValue: rawFormat) else {
                throw VideoProError(message: "format must be gif or apng")
            }
            format = parsed
        } else {
            format = (rawPath as NSString).pathExtension.lowercased() == "png" ? .apng : .gif
        }
        let fps = Self.number(body["fps"]) ?? VideoAnimationExportCore.defaultFPS
        let maxWidth = Self.number(body["maxWidth"]).map { Int($0) }
            ?? VideoAnimationExportCore.defaultWidth
        let loop = Self.number(body["loop"]).map { Int($0) } ?? 0
        let duration = TimelineCore.projectDuration(store.project)
        let planned = VideoAnimationExportCore.plan(
            rangeStart: Self.number(body["start"]),
            rangeEnd: Self.number(body["end"]),
            timelineDuration: duration,
            fps: fps, maxWidth: maxWidth, loop: loop, format: format)
        let plan: VideoAnimationExportCore.Plan
        switch planned {
        case .failure(let failure):
            throw VideoProError(message: "exportanimation rejected: \(failure.rawValue)")
        case .success(let success):
            plan = success
        }
        let requested = URL(fileURLWithPath: (rawPath as NSString).expandingTildeInPath)
        let destination: URL
        if requested.pathExtension.lowercased() == format.fileExtension {
            destination = requested
        } else {
            destination = requested.deletingPathExtension()
                .appendingPathExtension(format.fileExtension)
        }
        let result = try await store.runAnimationExport(plan: plan, to: destination,
                                                        progress: { _ in })
        return ["ok": true, "path": result.url.path, "format": result.format.rawValue,
                "frames": result.frames, "width": result.width, "height": result.height,
                "start": result.start, "end": result.end, "fps": result.fps,
                "loop": result.loop, "duration": result.end - result.start,
                "usedFFmpeg": result.usedFFmpeg]
    }

    /// 导出 PNG / JPEG 帧序列（v0.9.26 ⑤-1）：directory 必须为空/不存在；
    /// range/fps/maxWidth 校验在 FrameSequenceExportCore。
    private static func exportFramesOp(_ body: [String: Any],
                                       store: VideoEditorStore) async throws -> [String: Any] {
        guard let rawDirectory = body["directory"] as? String, !rawDirectory.isEmpty else {
            throw VideoProError(message: "exportframes needs directory")
        }
        let formatRaw = ((body["format"] as? String) ?? "png").lowercased()
        let format: FrameSequenceExportCore.Format
        if let parsed = FrameSequenceExportCore.Format(rawValue: formatRaw) {
            format = parsed
        } else if formatRaw == "jpeg" {
            format = .jpg
        } else {
            throw VideoProError(message: "format must be png or jpg")
        }
        let fps = Self.number(body["fps"]) ?? FrameSequenceExportCore.defaultFPS
        let widthText: String
        if let raw = body["maxWidth"] as? String {
            widthText = raw
        } else if let number = Self.number(body["maxWidth"]) {
            widthText = String(Int(number))
        } else {
            widthText = "source"
        }
        guard let maxWidth = FrameSequenceExportCore.MaxWidth(rawOrInt: widthText) else {
            throw VideoProError(message: "maxWidth must be source|320|480|640|960|1280|1920")
        }
        let quality = Self.number(body["quality"])
        let duration = TimelineCore.projectDuration(store.project)
        let planned = FrameSequenceExportCore.plan(
            rangeStart: Self.number(body["start"]),
            rangeEnd: Self.number(body["end"]),
            timelineDuration: duration, fps: fps, maxWidth: maxWidth,
            format: format, quality: quality)
        let plan: FrameSequenceExportCore.Plan
        switch planned {
        case .failure(let failure):
            throw VideoProError(message: "exportframes rejected: \(failure.rawValue)")
        case .success(let success):
            plan = success
        }
        let directory = URL(fileURLWithPath: (rawDirectory as NSString).expandingTildeInPath)
        let prefix = (body["prefix"] as? String) ?? store.project.title
        let result = try await store.runFrameSequenceExport(
            plan: plan, directory: directory, prefix: prefix, progress: { _ in })
        return ["ok": true, "directory": result.directory.path,
                "path": result.directory.path, "prefix": result.prefix,
                "format": result.format.rawValue, "frames": result.frames,
                "width": result.width, "height": result.height,
                "start": result.start, "end": result.end, "fps": result.fps,
                "quality": result.quality, "duration": result.end - result.start]
    }

    /// 不入队时**合成只构建一次**、逐段复用；queue=true 逐段入队（每段各建合成）。
    private static func exportSegmentsOp(_ body: [String: Any], store: VideoEditorStore) async throws -> [String: Any] {
        let duration = TimelineCore.projectDuration(store.project)
        guard duration > 0.05 else { throw VideoProError(message: "Timeline is empty") }
        let markers = store.project.markers.map { max(0.05, min(duration - 0.05, $0.time)) }.sorted()
        let bounds = [0] + markers + [duration]
        guard bounds.count >= 3 else {
            throw VideoProError(message: "exportsegments needs at least one marker")
        }
        let baseName = (body["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? store.project.title
        // 预设：同 export（名或内联；缺省用当前选中的预设）
        var preset: VideoExportPreset
        if let presetSpec = body["preset"] {
            if let name = presetSpec as? String,
               let found = VideoExportPresetStore.shared.preset(named: name) {
                preset = found
            } else if let spec = presetSpec as? [String: Any],
                      let rawCodec = (spec["codec"] as? String)?.lowercased(),
                      let codec = VideoExportPreset.Codec(rawValue: rawCodec) {
                preset = VideoExportPreset(name: spec["name"] as? String ?? "Custom", codec: codec)
                if let height = (spec["height"] as? NSNumber)?.intValue { preset.height = height }
                if let fps = (spec["frameRate"] as? NSNumber)?.intValue { preset.frameRate = fps }
                if let bitrate = (spec["videoBitrateKbps"] as? NSNumber)?.intValue { preset.videoBitrateKbps = bitrate }
                if let audio = (spec["audioBitrateKbps"] as? NSNumber)?.intValue { preset.audioBitrateKbps = audio }
            } else {
                throw VideoProError(message: "export preset must be a name or {codec, height?, ...}")
            }
        } else if let selected = VideoExportPresetStore.shared.preset(named: store.selectedExportPresetName) {
            preset = selected
        } else {
            preset = .builtins[0]
        }
        let directory = (body["directory"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            .map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) }
            ?? StorageRoot.requiredDownloadsDirectory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var segments: [[String: Any]] = []
        if (body["queue"] as? Bool) == true {
            for (index, window) in zip(bounds, bounds.dropFirst()).enumerated() {
                let destination = directory.appendingPathComponent(
                    "\(baseName)-\(String(format: "%02d", index + 1)).\(preset.fileExtension)")
                let job = VideoExportQueue.shared.enqueue(
                    project: store.project, preset: preset, destination: destination,
                    range: (window.0, window.1))
                segments.append(["index": index + 1, "start": window.0, "end": window.1,
                                 "path": destination.path, "job": job.uuidString, "queued": true])
            }
            return ["ok": true, "queued": true, "segments": segments]
        }
        let composed = await VideoEditorStore.composed(for: store.project)
        let job = JobStore.shared.start(title: String(localized: "Segment export"), kind: .media,
                                        detail: "\(baseName) · \(bounds.count - 1) segments", source: "videopro")
        for (index, window) in zip(bounds, bounds.dropFirst()).enumerated() {
            let destination = directory.appendingPathComponent(
                "\(baseName)-\(String(format: "%02d", index + 1)).\(preset.fileExtension)")
            let result = try await VideoExportAttempt.run(
                project: store.project, preset: preset, destination: destination,
                targetHeight: nil, forceAudioOnly: false,
                range: (window.0, window.1), precomposed: composed,
                jobID: UUID(), hold: false, progress: { _ in })
            segments.append(["index": index + 1, "start": window.0, "end": window.1,
                             "path": destination.path, "verified": true])
            _ = result
        }
        JobStore.shared.finish(job, state: .done, detail: "\(segments.count) segments",
                               artifactURL: segments.first?["path"] as? String)
        return ["ok": true, "segments": segments]
    }

    /// 导出队列（v0.8.89；v0.9.33 V-04 增 retry；v0.9.53 V-25 增 requeue/clear-finished）：
    /// op list（默认）| cancel | retry | requeue | clear-finished。
    private static func exportQueueOp(_ body: [String: Any]) throws -> [String: Any] {
        let op = (body["op"] as? String)?.lowercased() ?? "list"
        switch op {
        case "list":
            return ["ok": true, "loadWarning": VideoExportQueue.shared.loadWarning ?? NSNull(),
                    "queue": VideoExportQueue.shared.entries.map { $0.bridgeJSON }]
        case "cancel":
            guard let job = Self.uuid(body["job"]) else {
                throw VideoProError(message: "exportqueue cancel needs job")
            }
            let entry = VideoExportQueue.shared.entries.first { $0.id == job }
            guard let entry else {
                return ["ok": false, "code": "job-not-found",
                        "error": VideoExportQueue.RetryError.jobNotFound.message]
            }
            guard entry.state == "queued" || entry.state == "running" else {
                return ["ok": false, "code": "cancel-unavailable",
                        "error": "Only queued or running exports can be cancelled."]
            }
            VideoExportQueue.shared.cancel(job)
            return ["ok": true]
        case "retry":
            guard let job = Self.uuid(body["job"]) else {
                return ["ok": false, "code": "invalid-job",
                        "error": VideoExportQueue.RetryError.invalidJob.message]
            }
            switch VideoExportQueue.shared.retry(jobID: job) {
            case .success(let newJob):
                let entry = VideoExportQueue.shared.entries.first { $0.id == newJob }
                return ["ok": true, "job": newJob.uuidString,
                        "retryOf": job.uuidString,
                        "destination": entry?.destination.path ?? ""]
            case .failure(let error):
                return ["ok": false, "code": error.rawValue, "error": error.message]
            }
        case "requeue":
            guard let job = Self.uuid(body["job"]) else {
                return ["ok": false, "code": "invalid-job",
                        "error": VideoExportQueue.RetryError.invalidJob.message]
            }
            switch VideoExportQueue.shared.requeue(jobID: job) {
            case .success(let newJob):
                let entry = VideoExportQueue.shared.entries.first { $0.id == newJob }
                return ["ok": true, "job": newJob.uuidString,
                        "retryOf": job.uuidString,
                        "destination": entry?.destination.path ?? ""]
            case .failure(let error):
                return ["ok": false, "code": error.rawValue, "error": error.message]
            }
        case "clear-finished":
            let removed = VideoExportQueue.shared.clearFinished()
            return ["ok": true, "removed": removed]
        default:
            throw VideoProError(message: "exportqueue op must be list|cancel|retry|requeue|clear-finished")
        }
    }

    /// 代理媒体（v0.8.89）：op status（默认）/ on / off / generate / remove / clear。
    /// - generate/remove：path（素材路径）
    /// - clear：删除全部代理文件与登记
    private static func proxyOp(_ body: [String: Any],
                                store: VideoEditorStore) throws -> [String: Any] {
        let op = (body["op"] as? String)?.lowercased() ?? "status"
        let paths = store.sources.map { source -> [String: Any] in
            let state = ProxyMediaStore.shared.state(for: source.url)
            let proxy = ProxyMediaStore.shared.proxyURL(for: source.url)
            let stateName: String
            switch state {
            case .none: stateName = "none"
            case .generating: stateName = "generating"
            case .ready: stateName = "ready"
            case .failed(let message): stateName = "failed: \(message)"
            }
            return ["path": source.url.path, "proxy": proxy?.path ?? "", "state": stateName]
        }
        switch op {
        case "status":
            return ["ok": true, "auto": ProxyMediaStore.autoEnabled,
                    "usageBytes": ProxyMediaStore.shared.diskUsage, "sources": paths]
        case "on", "off":
            let enabled = ProxyMediaStore.setAutoEnabled(op == "on")
            return ["ok": true, "auto": enabled]
        case "generate":
            let target = try resolveProxyTarget(body, store: store)
            guard ProxyMediaStore.needsProxy(resolution: proxyResolution(target, store: store)) else {
                return ["ok": true, "skipped": "source is not above 1080p"]
            }
            ProxyMediaStore.shared.ensureProxy(for: target)
            return ["ok": true, "state": "generating"]
        case "remove":
            let target = try resolveProxyTarget(body, store: store)
            ProxyMediaStore.shared.removeProxy(for: target)
            return ["ok": true]
        case "clear":
            ProxyMediaStore.shared.clearAll()
            return ["ok": true]
        default:
            throw VideoProError(message: "proxy op must be status|on|off|generate|remove|clear")
        }
    }

    private static func resolveProxyTarget(_ body: [String: Any],
                                           store: VideoEditorStore) throws -> URL {
        guard let path = body["path"] as? String, !path.isEmpty else {
            throw VideoProError(message: "proxy needs path (source file)")
        }
        let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw VideoProError(message: "source not found: \(url.lastPathComponent)")
        }
        return url
    }

    private static func proxyResolution(_ url: URL, store: VideoEditorStore) -> CGSize? {
        if let known = store.sources.first(where: { $0.url == url })?.resolution {
            return known
        }
        return nil
    }

    /// 抽当前帧（v0.8.89）：预览同一条 compositor 渲染 PNG。`dataURI` 回给
    /// Agent 看；`outPath` 可选落盘（E2E 用它做「预览 vs 导出」对照）。
    /// 调色示波器（v0.9.4 件 5-1）：当前帧（或 at）→ 缩略 → 直方图/矢量。
    private static func scopesOp(_ body: [String: Any],
                                 store: VideoEditorStore) async throws -> [String: Any] {
        let at = Self.number(body["at"]) ?? store.playhead
        let rendered: (data: Data, size: CGSize)
        do {
            rendered = try await VideoEditorStore.frameImage(project: store.project, at: at)
        } catch {
            throw VideoProError(message: "scopes render failed: \(error.localizedDescription)")
        }
        guard let result = VideoScopeSampler.analyze(png: rendered.data,
                                                     maxSide: (body["maxSide"] as? Int) ?? 480)
        else {
            throw VideoProError(message: "scopes analysis failed")
        }
        return ["ok": true, "at": at, "samples": result.samples,
                "luma": result.luma, "red": result.red,
                "green": result.green, "blue": result.blue,
                "vectorscope": result.vectorscope,
                "clippedLuma": result.clippedLuma,
                "clippedChannels": result.clippedChannels]
    }

    private static func currentFrame(_ body: [String: Any],
                                     store: VideoEditorStore) async throws -> [String: Any] {
        let at = Self.number(body["at"]) ?? store.playhead
        let rendered: (data: Data, size: CGSize)
        do {
            rendered = try await VideoEditorStore.frameImage(project: store.project, at: at)
        } catch {
            throw VideoProError(message: "frame render failed: \(error.localizedDescription)")
        }
        var result: [String: Any] = ["ok": true, "at": at,
                                     "width": Int(rendered.size.width),
                                     "height": Int(rendered.size.height),
                                     "dataURI": "data:image/png;base64," + rendered.data.base64EncodedString()]
        if let outPath = body["outPath"] as? String, !outPath.isEmpty {
            let url = URL(fileURLWithPath: (outPath as NSString).expandingTildeInPath)
            try rendered.data.write(to: url)
            result["path"] = url.path
        }
        return result
    }

    /// 轨道引用：UUID 或轨道名（v0.8.96 件 3）。
    private static func textTrackID(_ raw: Any?, store: VideoEditorStore) -> UUID? {
        guard let s = raw as? String, !s.isEmpty else { return nil }
        if let id = UUID(uuidString: s) { return id }
        return store.textTracks.first { $0.name == s }?.id
    }

    /// 字幕列表命令（v0.8.96 件 3）：list / merge / split / retime / delete / rename。
    private static func subtitlesOp(_ body: [String: Any], store: VideoEditorStore) throws -> [String: Any] {
        let op = (body["op"] as? String)?.lowercased() ?? "list"
        let tracks = store.textTracks.map { track -> [String: Any] in
            ["id": track.id.uuidString, "name": track.name,
             "count": store.subtitleRows(trackID: track.id).count]
        }
        guard let trackID = Self.textTrackID(body["track"], store: store)
                ?? store.textTracks.first?.id else {
            return ["ok": true, "tracks": tracks, "rows": []]
        }
        switch op {
        case "list":
            let rows = store.subtitleRows(trackID: trackID).map { row -> [String: Any] in
                ["id": row.id.uuidString, "start": row.start, "end": row.end, "text": row.text]
            }
            return ["ok": true, "tracks": tracks, "track": trackID.uuidString, "rows": rows]
        case "merge":
            guard let index = body["index"] as? Int else {
                throw VideoProError(message: "subtitles merge needs index")
            }
            guard store.mergeSubtitleRows(trackID: trackID, at: index) else {
                throw VideoProError(message: "cannot merge at index \(index)")
            }
            return ["ok": true, "count": store.subtitleRows(trackID: trackID).count]
        case "split":
            guard let index = body["index"] as? Int else {
                throw VideoProError(message: "subtitles split needs index")
            }
            guard store.splitSubtitleRow(trackID: trackID, at: index) else {
                throw VideoProError(message: "cannot split at index \(index)")
            }
            return ["ok": true, "count": store.subtitleRows(trackID: trackID).count]
        case "retime":
            guard let index = body["index"] as? Int else {
                throw VideoProError(message: "subtitles retime needs index")
            }
            let rows = store.subtitleRows(trackID: trackID)
            guard rows.indices.contains(index) else {
                throw VideoProError(message: "no subtitle row at \(index)")
            }
            let start = Self.number(body["start"]) ?? rows[index].start
            let end = Self.number(body["end"]) ?? rows[index].end
            guard store.updateSubtitleRow(trackID: trackID, rowID: rows[index].id,
                                          start: start, end: end) else {
                throw VideoProError(message: "retime rejected (overlap or bad range)")
            }
            return ["ok": true]
        case "delete":
            guard let id = Self.uuid(body["id"]) else {
                throw VideoProError(message: "subtitles delete needs id")
            }
            guard store.deleteSubtitleRow(trackID: trackID, rowID: id) else {
                throw VideoProError(message: "no such subtitle row")
            }
            return ["ok": true, "count": store.subtitleRows(trackID: trackID).count]
        case "rename":
            guard let name = body["name"] as? String else {
                throw VideoProError(message: "subtitles rename needs name")
            }
            guard store.renameTextTrack(trackID, to: name) else {
                throw VideoProError(message: "no such track")
            }
            return ["ok": true]
        case "style":
            // 整轨样式（v0.9.8 件 ⑤-1）：from = 源字幕片段；一次 commit 一步 undo。
            guard let from = Self.uuid(body["from"]) else {
                throw VideoProError(message: "subtitles style needs from (source clip id)")
            }
            guard let count = store.applySubtitleStyleToTrack(from: from, trackID: trackID) else {
                throw VideoProError(message: "subtitles style rejected (source/track must be text)")
            }
            let title = store.project.tracks
                .first(where: { $0.id == trackID })?.clips
                .first(where: { $0.text != nil })?.titleStyle
            return ["ok": true, "track": trackID.uuidString, "count": count,
                    "title": titleStyleDict(title ?? .legacy)]
        default:
            throw VideoProError(message: "subtitles op must be list|merge|split|retime|delete|rename|style")
        }
    }

    // MARK: - 轨道混音方案（v0.9.30 ⑤-1）

    private static func mixSnapshotDict(_ snapshot: VideoMixSnapshot) -> [String: Any] {
        ["id": snapshot.id.uuidString,
         "name": snapshot.name,
         "createdAt": ISO.string(from: snapshot.createdAt),
         "schemaVersion": snapshot.schemaVersion,
         "tracks": snapshot.tracks.map { state -> [String: Any] in
             ["trackID": state.trackID.uuidString,
              "muted": state.muted,
              "solo": state.solo,
              "gainDB": state.gainDB]
         }]
    }

    private static func mixSnapshotOp(_ body: [String: Any],
                                      store: VideoEditorStore) throws -> [String: Any] {
        let op = (body["op"] as? String)?.lowercased() ?? "list"
        let rawID = body["id"] ?? body["snapshotID"]
        func parseID() throws -> UUID {
            guard let text = rawID as? String, let id = UUID(uuidString: text) else {
                throw VideoProError(message: "mixsnapshot needs id (UUID)")
            }
            return id
        }
        switch op {
        case "list":
            return ["ok": true,
                    "snapshots": store.mixSnapshots.map(mixSnapshotDict),
                    "ignoredCount": store.ignoredMixSnapshotCount]
        case "save":
            guard let name = body["name"] as? String else {
                throw VideoProError(message: "mixsnapshot save needs name")
            }
            var replacing: UUID?
            if rawID != nil, !(rawID is NSNull) {
                replacing = try parseID()
            }
            switch store.saveMixSnapshot(named: name, replacingID: replacing) {
            case .failure(let failure):
                throw VideoProError(message: "\(failure.code): \(failure.message)")
            case .success(let snapshot):
                return ["ok": true,
                        "snapshot": mixSnapshotDict(snapshot),
                        "count": store.mixSnapshots.count,
                        "ignoredCount": store.ignoredMixSnapshotCount]
            }
        case "apply":
            let id = try parseID()
            switch store.applyMixSnapshot(id: id) {
            case .failure(let failure):
                throw VideoProError(message: "\(failure.code): \(failure.message)")
            case .success(let result):
                return ["ok": true,
                        "applied": result.appliedTrackIDs.count,
                        "appliedTrackIDs": result.appliedTrackIDs.map(\.uuidString),
                        "missingTrackIDs": result.missingTrackIDs.map(\.uuidString),
                        "ignoredTrackIDs": result.ignoredTrackIDs.map(\.uuidString),
                        "unchangedCount": result.unchangedCount,
                        "count": store.mixSnapshots.count,
                        "ignoredCount": store.ignoredMixSnapshotCount]
            }
        case "rename":
            let id = try parseID()
            guard let name = body["name"] as? String else {
                throw VideoProError(message: "mixsnapshot rename needs name")
            }
            switch store.renameMixSnapshot(id: id, name: name) {
            case .failure(let failure):
                throw VideoProError(message: "\(failure.code): \(failure.message)")
            case .success:
                let snapshot = store.mixSnapshots.first(where: { $0.id == id })
                var row: [String: Any] = ["ok": true, "count": store.mixSnapshots.count]
                if let snapshot { row["snapshot"] = mixSnapshotDict(snapshot) }
                return row
            }
        case "remove":
            let id = try parseID()
            switch store.removeMixSnapshot(id: id) {
            case .failure(let failure):
                throw VideoProError(message: "\(failure.code): \(failure.message)")
            case .success:
                return ["ok": true, "removed": true,
                        "count": store.mixSnapshots.count,
                        "ignoredCount": store.ignoredMixSnapshotCount]
            }
        default:
            throw VideoProError(message: "mixsnapshot op must be list|save|apply|rename|remove")
        }
    }

    private static func trackOp(_ body: [String: Any], store: VideoEditorStore) throws -> [String: Any] {
        let op = (body["op"] as? String)?.lowercased() ?? ""
        switch op {
        case "add":
            let kindName = (body["kind"] as? String)?.lowercased() ?? "video"
            guard let kind = TimelineCore.TrackKind(rawValue: kindName) else {
                throw VideoProError(message: "kind must be video|audio|text")
            }
            var project = store.project
            let track = TimelineCore.Track(id: UUID(), kind: kind,
                                           name: body["name"] as? String ?? "")
            project.tracks.append(track)
            store.commit(project)
            return ["ok": true, "id": track.id.uuidString]
        case "mute":
            guard let id = Self.uuid(body["id"]) else {
                throw VideoProError(message: "track mute needs id")
            }
            guard store.project.tracks.contains(where: { $0.id == id }) else {
                throw VideoProError(message: "unknown track id")
            }
            store.toggleTrackMute(id)
            return ["ok": true]
        case "solo":
            guard let id = Self.uuid(body["id"]) else {
                throw VideoProError(message: "track solo needs id")
            }
            guard store.project.tracks.contains(where: { $0.id == id }) else {
                throw VideoProError(message: "unknown track id")
            }
            store.toggleTrackSolo(id)
            return ["ok": true]
        case "gain":
            guard let id = Self.uuid(body["id"]) else {
                throw VideoProError(message: "track gain needs id")
            }
            guard store.project.tracks.contains(where: { $0.id == id }) else {
                throw VideoProError(message: "unknown track id")
            }
            var gain: Double?
            if let raw = body["gainDB"], !(raw is NSNull) {
                if let number = raw as? NSNumber {
                    guard CFGetTypeID(number) != CFBooleanGetTypeID() else {
                        throw VideoProError(message: "gainDB must be a finite number or null")
                    }
                    let value = number.doubleValue
                    guard value.isFinite else {
                        throw VideoProError(message: "gainDB must be a finite number or null")
                    }
                    gain = value
                } else if let value = raw as? Double, value.isFinite {
                    gain = value
                } else {
                    throw VideoProError(message: "gainDB must be a finite number or null")
                }
            }
            store.setTrackGain(id, gainDB: gain)
            return ["ok": true]
        case "move":
            guard let id = Self.uuid(body["id"]) else {
                throw VideoProError(message: "track move needs id")
            }
            store.moveTrack(id, up: (body["up"] as? Bool) ?? true)
            return ["ok": true]
        case "remove":
            guard let id = Self.uuid(body["id"]) else {
                throw VideoProError(message: "track remove needs id")
            }
            var project = store.project
            guard project.tracks.count > 1 else {
                throw VideoProError(message: "cannot remove the last track")
            }
            project.tracks.removeAll { $0.id == id }
            store.commit(project)
            return ["ok": true]
        default:
            throw VideoProError(message: "track op must be add|solo|mute|gain|move|remove")
        }
    }

    /// 音频处理链（v0.9.19 ⑤-1）：get 列已设置的片段；set/clear 改单个片段。
    private static func audioFX(_ body: [String: Any],
                                store: VideoEditorStore) throws -> [String: Any] {
        let op = (body["op"] as? String ?? "get").lowercased()
        if op == "get" {
            let rows: [[String: Any]] = store.project.tracks.flatMap { track in
                track.clips.compactMap { clip -> [String: Any]? in
                    guard let fx = clip.audioFX else { return nil }
                    return ["id": clip.id.uuidString, "label": clip.label,
                            "eqBands": fx.eq.count,
                            "compressor": fx.compressor != nil,
                            "denoise": fx.denoise != nil,
                            "gate": fx.gate != nil,
                            "limiterCeilingDB": fx.limiterCeilingDB ?? NSNull()]
                }
            }
            return ["ok": true, "clips": rows]
        }
        guard let id = Self.uuid(body["id"]) else { return ["error": "audiofx needs id"] }
        let fx: AudioFXSettings?
        if op == "clear" {
            fx = nil
        } else if op == "preset" {
            let name = (body["preset"] as? String ?? body["name"] as? String ?? "").lowercased()
            guard let preset = AudioFXSettings.Preset(rawValue: name) else {
                return ["error": "audiofx preset needs preset (vocal|podcast|music)"]
            }
            fx = AudioFXSettings.preset(preset)
        } else {
            guard let raw = body["settings"] as? [String: Any],
                  let data = try? JSONSerialization.data(withJSONObject: raw),
                  let decoded = try? JSONDecoder().decode(AudioFXSettings.self, from: data) else {
                return ["error": "audiofx set needs settings (denoise/eq/compressor/limiterCeilingDB)"]
            }
            fx = decoded.normalized()
        }
        guard let next = TimelineCore.updateClip(in: store.project, clipID: id, { clip in
            clip.audioFX = fx
        }) else {
            return ["error": "clip not found"]
        }
        store.commit(next)
        return ["ok": true, "active": fx?.isActive ?? false]
    }

    private static func export(_ body: [String: Any], store: VideoEditorStore) async throws -> [String: Any] {
        let log = Logger(subsystem: "me.siwi.Desire", category: "video")
        log.info("videopro export: enter cancelled=\(Task.isCancelled)")
        guard let path = body["path"] as? String, !path.isEmpty else {
            throw VideoProError(message: "export needs path (.mp4 or .m4a)")
        }
        // 预设导出（v0.8.89）：preset = 预设名或内联 {codec,height,...}；
        // queue=true 入队（串行执行，立刻返回 job id）。容器扩展名按预设强制。
        if let presetSpec = body["preset"] {
            var preset: VideoExportPreset
            if let name = presetSpec as? String {
                guard let found = VideoExportPresetStore.shared.preset(named: name) else {
                    throw VideoProError(message: "export preset not found: \(name)")
                }
                preset = found
            } else if let spec = presetSpec as? [String: Any],
                      let rawCodec = (spec["codec"] as? String)?.lowercased(),
                      let codec = VideoExportPreset.Codec(rawValue: rawCodec) {
                preset = VideoExportPreset(name: spec["name"] as? String ?? "Custom", codec: codec)
                if let height = (spec["height"] as? NSNumber)?.intValue { preset.height = height }
                if let fps = (spec["frameRate"] as? NSNumber)?.intValue { preset.frameRate = fps }
                if let bitrate = (spec["videoBitrateKbps"] as? NSNumber)?.intValue {
                    preset.videoBitrateKbps = bitrate
                }
                if let audio = (spec["audioBitrateKbps"] as? NSNumber)?.intValue {
                    preset.audioBitrateKbps = audio
                }
            } else {
                throw VideoProError(message: "export preset must be a name or {codec, height?, ...}")
            }
            let requested = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
            let destination = requested.deletingPathExtension()
                .appendingPathExtension(preset.fileExtension)
            let duration = TimelineCore.projectDuration(store.project)
            let range: (start: Double, end: Double)?
            switch Self.exportRange(body, duration: duration, projectRange: store.effectiveRange) {
            case .success(let resolved): range = resolved
            case .failure:
                return ["ok": false, "code": "invalid-range", "error": "Error: invalid-range"]
            }
            if (body["queue"] as? Bool) == true {
                let job = VideoExportQueue.shared.enqueue(project: store.project, preset: preset,
                                                          destination: destination, range: range)
                return ["ok": true, "queued": true, "job": job.uuidString,
                        "path": destination.path, "preset": preset.name,
                        "range": Self.rangeJSON(range),
                        "exportDuration": TimelineRangeCore.rangeDuration(range, projectDuration: duration)]
            }
            let exportJob = JobStore.shared.start(
                title: String(localized: "Timeline export"), kind: .media,
                detail: "\(store.project.title) · \(preset.name)", source: "videopro")
            do {
                let result = try await VideoExportAttempt.run(
                    project: store.project, preset: preset, destination: destination,
                    targetHeight: nil, forceAudioOnly: false, range: range,
                    precomposed: nil, jobID: exportJob,
                    progress: { fraction in
                        log.info("videopro export: progress \(fraction, format: .fixed(precision: 2))")
                    })
                JobStore.shared.finish(exportJob, state: .done,
                                       detail: destination.lastPathComponent,
                                       artifactURL: destination.path)
                store.noteExportSuccess(destination: destination,
                                        observation: result.observation,
                                        range: range)
                var payload: [String: Any] = ["ok": true, "path": destination.path,
                                              "preset": preset.name,
                                              "duration": duration,
                                              "range": Self.rangeJSON(range),
                                              "exportDuration": TimelineRangeCore.rangeDuration(range, projectDuration: duration),
                                              "verified": true]
                if let size = result.observation.videoSize {
                    payload["width"] = size.width
                    payload["height"] = size.height
                }
                return payload
            } catch {
                let failure = VideoExportDiagnosis.classify(error)
                let cancelled = failure.code == .cancelled
                JobStore.shared.finish(exportJob, state: cancelled ? .cancelled : .failed,
                                       error: cancelled ? nil : error.localizedDescription)
                store.noteExportFailure(destination: destination, failure: failure)
                log.fault("videopro export FAILED: code=\(failure.code.rawValue, privacy: .public) stage=\(failure.stage.rawValue, privacy: .public)")
                return Self.attemptFailureResponse(failure, error: error)
            }
        }
        let ext = (path as NSString).pathExtension.lowercased()
        guard ["mp4", "m4a"].contains(ext) else {
            throw VideoProError(message: "export path must end with .mp4 or .m4a")
        }
        if let height = Self.number(body["height"]), height >= 144 {
            store.exportTargetHeight = height
        }
        store.exportAudioOnly = ext == "m4a"
        let destination = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        let duration = TimelineCore.projectDuration(store.project)
        let range: (start: Double, end: Double)?
        switch Self.exportRange(body, duration: duration, projectRange: store.effectiveRange) {
        case .success(let resolved): range = resolved
        case .failure:
            return ["ok": false, "code": "invalid-range", "error": "Error: invalid-range"]
        }
        let exportJob = JobStore.shared.start(
            title: String(localized: "Timeline export"),
            kind: .media, detail: store.project.title, source: "videopro")
        do {
            let result = try await VideoExportAttempt.run(
                project: store.project, preset: nil, destination: destination,
                targetHeight: store.exportTargetHeight,
                forceAudioOnly: store.exportAudioOnly, range: range,
                precomposed: nil, jobID: exportJob,
                progress: { fraction in
                    log.info("videopro export: progress \(fraction, format: .fixed(precision: 2))")
                })
            JobStore.shared.finish(exportJob, state: .done,
                                   detail: destination.lastPathComponent,
                                   artifactURL: destination.path)
            store.noteExportSuccess(destination: destination,
                                    observation: result.observation,
                                    range: range)
            return ["ok": true, "path": destination.path,
                    "duration": duration,
                    "range": Self.rangeJSON(range),
                    "exportDuration": TimelineRangeCore.rangeDuration(range, projectDuration: duration),
                    "verified": true]
        } catch {
            let failure = VideoExportDiagnosis.classify(error)
            let cancelled = failure.code == .cancelled
            JobStore.shared.finish(exportJob, state: cancelled ? .cancelled : .failed,
                                   error: cancelled ? nil : error.localizedDescription)
            store.noteExportFailure(destination: destination, failure: failure)
            log.fault("videopro export FAILED: code=\(failure.code.rawValue, privacy: .public) stage=\(failure.stage.rawValue, privacy: .public)")
            return Self.attemptFailureResponse(failure, error: error)
        }
    }

    // MARK: - 导出对齐证据（v0.9.34 V-01）

    static func parityOp(_ body: [String: Any], store: VideoEditorStore) async throws -> [String: Any] {
        var destination: URL? = nil
        if let raw = (body["destination"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !raw.isEmpty {
            destination = URL(fileURLWithPath: (raw as NSString).expandingTildeInPath)
        }
        var times: [Double]? = nil
        if let rawTimes = body["times"] {
            guard let array = rawTimes as? [Any] else {
                return ["ok": false, "code": "invalid-time", "error": "times must be an array of seconds"]
            }
            var parsed: [Double] = []
            for item in array {
                guard let value = Self.number(item) else {
                    return ["ok": false, "code": "invalid-time", "error": "times must contain numbers"]
                }
                parsed.append(value)
            }
            times = parsed
        }
        let maxMean = Self.number(body["maxMeanAbsDiff"])
        let maxAudio = Self.number(body["maxAudioDeltaDB"])
        let includeAudio = body["includeAudio"] as? Bool ?? true
        do {
            let report = try await store.runParityCheck(
                destination: destination, times: times,
                maxMeanAbsDiff: maxMean, maxAudioDeltaDB: maxAudio,
                includeAudio: includeAudio)
            var payload = VideoParityCore.bridgeJSON(report)
            payload["ok"] = true
            payload["range"] = store.rangeSummary()
            payload["report"] = VideoParityCore.bridgeJSON(report)
            return payload
        } catch let error as VideoParityCore.VideoParityError {
            return ["ok": false, "code": error.code, "error": error.message]
        } catch {
            return ["ok": false, "code": "reference-failed",
                    "error": error.localizedDescription]
        }
    }

}
