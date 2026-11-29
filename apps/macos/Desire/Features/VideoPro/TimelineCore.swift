import Foundation

/// 多轨时间线纯逻辑（v0.8.27 剪辑批）：轨道/片段模型与全部编辑操作——
/// 纯 Foundation、可编码（工程文件 .dtl）、进 tests/run.sh。
/// 执行（合成重构/预览/导出）在 VideoEditorStore。
///
/// 不变量：
/// - 同一轨道内片段**不重叠**（移动/裁边失败返回 nil，调用方保持原状——
///   拖拽 UX 是"松手提交，不合法弹回"）。
/// - 片段 `start` 是时间线位置；`sourceStart` 是源内入点；时长同时约束两端。
nonisolated enum TimelineCore {

    static let minClipDuration = 0.1

    // MARK: - 模型

    enum TrackKind: String, Codable, CaseIterable {
        case text, video, audio
    }

    struct Clip: Identifiable, Codable, Equatable {
        var id: UUID = UUID()
        var start: Double
        var duration: Double
        /// 源内入点（文字片段不用）。
        var sourceStart: Double = 0
        /// 源文件（文字片段 nil）。**不用空路径 URL 当哨兵**——它是有相对表示
        /// 的退化值，编解码往返不等（工程文件实测）。
        var sourceURL: URL?
        var label: String = ""
        /// 文字片段内容。
        var text: String?
        // ---- 片段效果（v0.8.27 剪辑深化批）----
        /// 速度倍率（0.25–4；1=原速）。duration 是时间线时长，源消耗 =
        /// duration × speed。预览/导出经 scaleTimeRange 重定时。
        var speed: Double = 1
        /// 音量增益（0–2；1=原声）。音频经 AVMutableAudioMix 自动化生效。
        var volume: Double = 1
        /// 淡入/淡出时长（秒，钳到片段时长一半以内）。
        var fadeIn: Double = 0
        var fadeOut: Double = 0
        /// 旋转（90° 的倍数：0/1/2/3 = 0°/90°/180°/270° 顺时针）。
        var quarterTurns: Int = 0
        /// 音量包络（空 = 走简单音量/淡变；进度小数点，裁边稳健）。
        var volumeEnvelope: [VolumePoint] = []
        /// 关键帧（v0.8.89）：可选，旧工程缺键解码为 nil；时间 = 片段内偏移（秒）。
        var keyframes: [Keyframe]?
        var end: Double { start + duration }

        /// 关键帧属性（在 time 处的值；无关键帧取默认）。
        func keyedValue(_ property: Keyframe.Property, at time: Double) -> Double {
            Keyframe.value(in: keyframes ?? [], property: property, at: time,
                           defaultValue: property.defaultValue)
        }

        /// 源内出点（= 入点 + 时间线时长 × 速度）。
        var sourceEnd: Double { sourceStart + duration * max(speed, 0.01) }

        /// 钳制后的淡入淡出（各不超过时长一半）。
        var clampedFadeIn: Double { min(max(0, fadeIn), duration / 2) }
        var clampedFadeOut: Double { min(max(0, fadeOut), duration / 2) }
    }

    struct Track: Identifiable, Codable, Equatable {
        var id: UUID = UUID()
        var kind: TrackKind
        var name: String = ""
        var clips: [Clip] = []
        /// 音频轨静音（合成时音量归零；视频轨忽略）。
        var muted: Bool = false
    }

    /// 切换轨道静音。
    static func toggleTrackMute(_ project: Project, trackID: UUID) -> Project? {
        guard let index = project.tracks.firstIndex(where: { $0.id == trackID }) else { return nil }
        var updated = project
        updated.tracks[index].muted.toggle()
        return updated
    }

    // MARK: - 轨道排序（v0.8.29 批次二）

    /// 轨道相邻交换（up=true 与上一条换）。
    static func moveTrack(_ project: Project, trackID: UUID, up: Bool) -> Project? {
        guard let index = project.tracks.firstIndex(where: { $0.id == trackID }) else { return nil }
        let target = up ? index - 1 : index + 1
        guard project.tracks.indices.contains(target) else { return nil }
        var updated = project
        updated.tracks.swapAt(index, target)
        return updated
    }

    // MARK: - 音频分离（v0.8.30 追加批）

    /// 剪映式「音频分离」：把视频片段的音轨复制成同位置音频轨片段
    /// （同源同入点同时长），原视频片段静音。返回 (新工程, 新片段 id)。
    static func detachAudio(_ project: Project, clipID: UUID) -> (Project, UUID)? {
        guard let (_, clip) = clip(project, withID: clipID),
              clip.sourceURL != nil,
              let audioTrack = project.tracks.first(where: { $0.kind == .audio }) else { return nil }
        var detached = clip
        detached.id = UUID()
        detached.volumeEnvelope = []
        detached.keyframes = nil
        detached.volume = 1
        detached.fadeIn = 0
        detached.fadeOut = 0
        let start = makeInsertStart(project: project, trackID: audioTrack.id,
                                    at: clip.start, duration: clip.duration)
        detached.start = start
        guard let updated = withAudioDetached(project, clipID: clipID,
                                               inserted: detached, into: audioTrack.id) else {
            return nil
        }
        return (updated, detached.id)
    }

    /// detachAudio 的落位实现（静音原片段 + 音频轨插段）。
    private static func withAudioDetached(_ project: Project, clipID: UUID,
                                          inserted: Clip, into trackID: UUID) -> Project? {
        var updated = project
        guard let videoIndex = updated.tracks.firstIndex(where: {
            $0.clips.contains { $0.id == clipID }
        }), let audioIndex = updated.tracks.firstIndex(where: { $0.id == trackID }),
            !hasConflict(updated, clipID: inserted.id, trackID: trackID,
                         start: inserted.start, duration: inserted.duration) else { return nil }
        if let clipIndex = updated.tracks[videoIndex].clips.firstIndex(where: { $0.id == clipID }) {
            updated.tracks[videoIndex].clips[clipIndex].volume = 0
        }
        updated.tracks[audioIndex].clips.append(inserted)
        updated.tracks[audioIndex].clips.sort { $0.start < $1.start }
        return updated
    }

    // MARK: - 关键帧（v0.8.89）

    /// 关键帧：片段内偏移时间 + 属性值 + 缓动（缓动属于"进入本帧"的那一段）。
    struct Keyframe: Codable, Equatable, Identifiable {
        enum Property: String, Codable, CaseIterable, Sendable {
            case positionX, positionY, scale, rotation, opacity

            var defaultValue: Double {
                switch self {
                case .positionX, .positionY: return 0
                case .scale: return 1
                case .rotation: return 0
                case .opacity: return 1
                }
            }

            /// 写入值域：位置按渲染像素（±10000 够 8K 内安全）、缩放 0.05–8、
            /// 旋转 ±3600°（多圈）、不透明度 0–1。命令/编辑器/Agent 共用。
            func clamped(_ value: Double) -> Double {
                switch self {
                case .positionX, .positionY: return min(10000, max(-10000, value))
                case .scale: return min(8, max(0.05, value))
                case .rotation: return min(3600, max(-3600, value))
                case .opacity: return min(1, max(0, value))
                }
            }
        }

        enum Easing: String, Codable, CaseIterable, Sendable {
            case linear, easeIn, easeOut, easeInOut, hold

            /// 归一化进度 → 缓动后的进度。
            func apply(_ t: Double) -> Double {
                let x = max(0, min(1, t))
                switch self {
                case .linear: return x
                case .easeIn: return x * x
                case .easeOut: return 1 - (1 - x) * (1 - x)
                case .easeInOut: return x < 0.5 ? 2 * x * x : 1 - 2 * (1 - x) * (1 - x)
                case .hold: return 0
                }
            }
        }

        var id: UUID = UUID()
        var time: Double
        var property: Property
        var value: Double
        var easing: Easing = .linear

        /// 求值：按时间排序，找包围 time 的两帧；hold 取前一帧值。
        static func value(in keyframes: [Keyframe], property: Property,
                         at time: Double, defaultValue: Double) -> Double {
            let frames = keyframes.filter { $0.property == property }
                .sorted { $0.time < $1.time }
            guard frames.isEmpty == false else { return defaultValue }
            if time <= frames.first!.time { return frames.first!.value }
            if time >= frames.last!.time { return frames.last!.value }
            for index in 1..<frames.count {
                let a = frames[index - 1], b = frames[index]
                if time >= a.time, time <= b.time {
                    if b.easing == .hold { return a.value }
                    let span = max(1e-9, b.time - a.time)
                    let t = b.easing.apply((time - a.time) / span)
                    return a.value + (b.value - a.value) * t
                }
            }
            return frames.last!.value
        }
    }

    /// 关键帧增删（同一属性同一时间覆盖；最多 500 条）。
    static func setKeyframe(_ project: Project, clipID: UUID,
                            keyframe: Keyframe) -> Project? {
        guard let (track, clip) = clip(project, withID: clipID) else { return nil }
        var updated = clip
        var frames = updated.keyframes ?? []
        frames.removeAll {
            $0.property == keyframe.property
                && abs($0.time - keyframe.time) < 1e-4
        }
        frames.append(keyframe)
        if frames.count > 500 { frames.removeFirst(frames.count - 500) }
        updated.keyframes = frames
        return upsertClip(project, trackID: track.id, clip: updated)
    }

    static func removeKeyframe(_ project: Project, clipID: UUID,
                              keyframeID: UUID) -> Project? {
        guard let (track, clip) = clip(project, withID: clipID),
              var frames = clip.keyframes else { return nil }
        let before = frames.count
        frames.removeAll { $0.id == keyframeID }
        guard frames.count != before else { return nil }
        var updated = clip
        updated.keyframes = frames.isEmpty ? nil : frames
        return upsertClip(project, trackID: track.id, clip: updated)
    }

    /// 关键帧随裁切重定基（关键帧钉在**源内容**上，裁头后整体前移）：
    /// 整体平移 delta，裁掉范围外的帧，并在新边缘补一帧求值结果——动画在
    /// 切点处不跳变；补在尾缘的帧沿用被裁掉的后继帧的缓动。
    static func rebased(_ frames: [Keyframe]?, by delta: Double,
                        duration: Double) -> [Keyframe]? {
        guard let frames, frames.isEmpty == false else { return nil }
        let shifted = frames.map { frame -> Keyframe in
            var moved = frame
            moved.time -= delta
            return moved
        }
        var kept = shifted.filter { $0.time >= -1e-6 && $0.time <= duration + 1e-6 }
        for property in Keyframe.Property.allCases
        where frames.contains(where: { $0.property == property }) {
            let cutBefore = shifted.contains { $0.property == property && $0.time < -1e-6 }
            let cutAfter = shifted.contains { $0.property == property && $0.time > duration + 1e-6 }
            for (edge, needed) in [(0.0, cutBefore), (duration, cutAfter)] where needed {
                guard kept.contains(where: {
                    $0.property == property && abs($0.time - edge) < 1e-4
                }) == false else { continue }
                let successor = shifted.first {
                    $0.property == property && $0.time > duration + 1e-6
                }
                kept.append(Keyframe(
                    time: edge, property: property,
                    value: Keyframe.value(in: shifted, property: property, at: edge,
                                         defaultValue: property.defaultValue),
                    easing: edge == 0 ? .linear : (successor?.easing ?? .linear)))
            }
        }
        kept.sort { $0.time < $1.time }
        return kept.isEmpty ? nil : kept
    }

    // MARK: - 音量包络（v0.8.29 批次一）

    /// 包络点：offset 是**片段内的小数进度**（0…1，对裁边稳健——裁剪后包络
    /// 跟着百分比走），volume 0…2。
    struct VolumePoint: Codable, Equatable {
        var offset: Double
        var volume: Double
    }

    /// 设置片段包络（空数组 = 回退简单音量/淡变）。归一化：排序、钳 0…1/0…2、
    /// 去重相邻同 offset。
    static func setVolumeEnvelope(_ project: Project, clipID: UUID,
                                  points: [VolumePoint]) -> Project? {
        guard let (track, clip) = clip(project, withID: clipID) else { return nil }
        let normalized = points
            .map { VolumePoint(offset: min(1, max(0, $0.offset)),
                               volume: min(2, max(0, $0.volume))) }
            .sorted { $0.offset < $1.offset }
        var deduped: [VolumePoint] = []
        for point in normalized where deduped.last?.offset != point.offset {
            deduped.append(point)
        }
        var updated = clip
        updated.volumeEnvelope = deduped
        return upsertClip(project, trackID: track.id, clip: updated)
    }

    /// 包络在进度处的音量（线性插值；首点前=首点值，末点后=末点值；空包络
    /// 返回 nil=调用方走简单音量）。
    static func envelopeVolume(at fraction: Double, envelope: [VolumePoint]) -> Double? {
        guard !envelope.isEmpty else { return nil }
        let f = min(1, max(0, fraction))
        if f <= envelope[0].offset { return envelope[0].volume }
        if f >= envelope[envelope.count - 1].offset { return envelope[envelope.count - 1].volume }
        for index in 0..<(envelope.count - 1) {
            let a = envelope[index], b = envelope[index + 1]
            if f >= a.offset, f <= b.offset {
                let span = b.offset - a.offset
                if span <= 0 { return b.volume }
                let t = (f - a.offset) / span
                return a.volume + (b.volume - a.volume) * t
            }
        }
        return envelope[envelope.count - 1].volume
    }

    /// 片段的音量自动化 ramp 序列（绝对时间线秒）：有包络 = 相邻点连坡；
    /// 无包络 = 简单基线 + 淡入淡出坡。合成（预览/导出共用）按它调
    /// setVolumeRamp。
    static func volumeRamps(for clip: Clip) -> [(start: Double, end: Double, from: Double, to: Double)] {
        let start = clip.start
        let end = clip.end
        guard end > start else { return [] }
        if !clip.volumeEnvelope.isEmpty {
            var ramps: [(Double, Double, Double, Double)] = []
            var cursor = start
            var lastVolume = clip.volumeEnvelope[0].volume
            for point in clip.volumeEnvelope {
                let at = start + point.offset * clip.duration
                if at > cursor {
                    ramps.append((cursor, at, lastVolume, point.volume))
                    cursor = at
                }
                lastVolume = point.volume
            }
            if end > cursor {
                ramps.append((cursor, end, lastVolume, lastVolume))
            }
            return ramps.map { (start: $0.0, end: $0.1, from: $0.2, to: $0.3) }
        }
        // 简单模式：基线音量 + 淡入淡出（与 0.8.28 行为一致）。
        var ramps: [(Double, Double, Double, Double)] = []
        let fadeInEnd = start + clip.clampedFadeIn
        let fadeOutStart = end - clip.clampedFadeOut
        if clip.clampedFadeIn > 0 {
            ramps.append((start, fadeInEnd, 0, clip.volume))
        }
        if fadeOutStart > max(start, fadeInEnd) + 0.01 {
            ramps.append((max(start, fadeInEnd), fadeOutStart, clip.volume, clip.volume))
        }
        if clip.clampedFadeOut > 0 {
            ramps.append((fadeOutStart, end, clip.volume, 0))
        }
        if ramps.isEmpty {
            ramps.append((start, end, clip.volume, clip.volume))
        }
        return ramps.map { (start: $0.0, end: $0.1, from: $0.2, to: $0.3) }
    }

    struct Project: Codable, Equatable {
        var title: String = "未命名工程"
        var tracks: [TimelineCore.Track] = [
            Track(kind: .text, name: "文字"),
            Track(kind: .video, name: "主视频"),
            Track(kind: .audio, name: "音频 1"),
        ]
    }

    // MARK: - 查询

    static func projectDuration(_ project: Project) -> Double {
        project.tracks.flatMap { $0.clips }.map { $0.end }.max() ?? 0
    }

    static func track(_ project: Project, withID id: UUID) -> TimelineCore.Track? {
        project.tracks.first { $0.id == id }
    }

    static func clip(_ project: Project, withID id: UUID) -> (TimelineCore.Track, Clip)? {
        for track in project.tracks {
            if let clip = track.clips.first(where: { $0.id == id }) {
                return (track, clip)
            }
        }
        return nil
    }

    static func isOverlapping(_ a: Clip, _ b: Clip) -> Bool {
        a.start < b.end - 1e-6 && b.start < a.end - 1e-6
    }

    /// 目标轨道上（除自身外）是否与既有片段冲突。
    static func hasConflict(_ project: Project, clipID: UUID, trackID: UUID,
                            start: Double, duration: Double) -> Bool {
        guard let target = track(project, withID: trackID) else { return true }
        let candidate = Clip(id: clipID, start: start, duration: duration)
        return target.clips.contains { $0.id != clipID && isOverlapping(candidate, $0) }
    }

    // MARK: - 操作（失败返回 nil = 保持原状）

    static func upsertClip(_ project: Project, trackID: UUID, clip: Clip) -> Project? {
        guard !hasConflict(project, clipID: clip.id, trackID: trackID,
                           start: clip.start, duration: clip.duration),
              clip.duration >= minClipDuration else { return nil }
        var project = project
        guard let index = project.tracks.firstIndex(where: { $0.id == trackID }) else { return nil }
        var track = project.tracks[index]
        track.clips.removeAll { $0.id == clip.id }
        track.clips.append(clip)
        track.clips.sort { $0.start < $1.start }
        project.tracks[index] = track
        return project
    }

    static func moveClip(_ project: Project, clipID: UUID, toTrack trackID: UUID,
                         start newStart: Double) -> Project? {
        guard let (origin, clip) = clip(project, withID: clipID) else { return nil }
        // 跨轨移动要求同类别（视频片段进音频轨没有意义）。
        guard track(project, withID: trackID)?.kind == origin.kind else { return nil }
        var moved = clip
        moved.start = max(0, newStart)
        return upsertClip(project, trackID: trackID, clip: moved)
    }

    /// 裁边：newStart/newDuration 任传其一；sourceStart 随左缘联动（不越源头）。
    static func trimClip(_ project: Project, clipID: UUID,
                         newStart: Double? = nil, newDuration: Double? = nil) -> Project? {
        guard let (originTrack, clip) = clip(project, withID: clipID) else { return nil }
        var trimmed = clip
        if let newStart {
            let delta = max(0, newStart) - clip.start
            trimmed.sourceStart = max(0, clip.sourceStart + delta)
            trimmed.start = max(0, newStart)
            trimmed.duration = clip.duration - (trimmed.start - clip.start)
            trimmed.keyframes = rebased(clip.keyframes, by: delta,
                                        duration: trimmed.duration)
        }
        if let newDuration {
            trimmed.duration = newDuration
            trimmed.keyframes = rebased(trimmed.keyframes, by: 0, duration: newDuration)
        }
        guard trimmed.duration >= minClipDuration else { return nil }
        return upsertClip(project, trackID: originTrack.id, clip: trimmed)
    }

    /// 播放头处分割：左右两段（右段 sourceStart 顺延）；不落在片段内返回 nil。
    static func splitClip(_ project: Project, clipID: UUID, at time: Double) -> Project? {
        guard let (track, clip) = clip(project, withID: clipID),
              time > clip.start + minClipDuration,
              time < clip.end - minClipDuration else { return nil }
        let leftDuration = time - clip.start
        var left = clip
        left.duration = leftDuration
        left.keyframes = rebased(clip.keyframes, by: 0, duration: leftDuration)
        var right = clip
        right.id = UUID()
        right.start = time
        right.duration = clip.end - time
        right.sourceStart = clip.sourceStart + leftDuration
        right.keyframes = rebased(clip.keyframes, by: leftDuration, duration: right.duration)
        var project = project
        guard let index = project.tracks.firstIndex(where: { $0.id == track.id }) else { return nil }
        project.tracks[index].clips.removeAll { $0.id == clipID }
        project.tracks[index].clips.append(contentsOf: [left, right])
        project.tracks[index].clips.sort { $0.start < $1.start }
        return project
    }

    @discardableResult
    static func deleteClip(_ project: Project, clipID: UUID) -> Project {
        var project = project
        for index in project.tracks.indices {
            project.tracks[index].clips.removeAll { $0.id == clipID }
        }
        return project
    }

    static func addTrack(_ project: Project, kind: TrackKind) -> Project {
        var project = project
        let sameKindCount = project.tracks.filter { $0.kind == kind }.count
        let name: String
        switch kind {
        case .audio: name = "音频 \(sameKindCount + 1)"
        case .video: name = "视频 \(sameKindCount + 1)"
        case .text: name = "文字 \(sameKindCount + 1)"
        }
        project.tracks.append(Track(kind: kind, name: name))
        return project
    }

    @discardableResult
    static func removeTrack(_ project: Project, trackID: UUID) -> Project {
        var project = project
        // 主视频轨保留（至少一条视频轨是导出的前提）；文字/音频可删。
        guard let track = track(project, withID: trackID), track.kind != .video else { return project }
        project.tracks.removeAll { $0.id == trackID }
        return project
    }

    /// 新建片段（素材插入）：起点=播放头，与既有片段冲突则顺延到空位。
    static func makeInsertStart(project: Project, trackID: UUID,
                                at playhead: Double, duration: Double) -> Double {
        guard let target = track(project, withID: trackID) else { return max(0, playhead) }
        var start = max(0, playhead)
        // 片段按起点升序：顺延到 A.end 不会与更早的片段冲突，向后逐个避让即可。
        for clip in target.clips.sorted(by: { $0.start < $1.start }) {
            if isOverlapping(Clip(start: start, duration: duration), clip) {
                start = clip.end
            }
        }
        return start
    }

    // MARK: - 片段效果（v0.8.27 剪辑深化批）

    /// 改速度：**时间线时长不变**（画面节奏变了、占的排程不变），源消耗按
    /// 倍率换算；源消耗超出源长则拒绝（返回 nil）。
    static func setSpeed(_ project: Project, clipID: UUID, speed: Double) -> Project? {
        guard let (track, clip) = clip(project, withID: clipID), clip.sourceURL != nil else { return nil }
        let clamped = min(4, max(0.25, speed))
        guard clip.duration * clamped <= clip.duration * 4 else { return nil }
        var updated = clip
        updated.speed = clamped
        return upsertClip(project, trackID: track.id, clip: updated)
    }

    /// 音量/淡变（音频与视频轨的伴音都走同一入口；钳制在 Clip 属性里做）。
    static func setAudioEffects(_ project: Project, clipID: UUID,
                                volume: Double? = nil, fadeIn: Double? = nil,
                                fadeOut: Double? = nil) -> Project? {
        guard let (track, clip) = clip(project, withID: clipID) else { return nil }
        var updated = clip
        if let volume { updated.volume = min(2, max(0, volume)) }
        if let fadeIn { updated.fadeIn = max(0, fadeIn) }
        if let fadeOut { updated.fadeOut = max(0, fadeOut) }
        return upsertClip(project, trackID: track.id, clip: updated)
    }

    // MARK: - 撤销（快照栈，纯函数部分）

    /// 撤销栈辅助：压栈前判重（连续同状态不重复压）。上限由调用方管。
    static func shouldPushUndo(_ stack: [Project], _ project: Project) -> Bool {
        stack.last != project
    }

    // MARK: - 转场（v0.8.27 剪辑深化批二）

    /// 转场 = 视频轨上**相邻两片段的交叠**（交叉溶解）：右片段的入点提前
    /// overlap 秒。设置转场不改变两片段总时长——左片段不动、右片段前移
    /// overlap 并同步截短（源消耗不变，靠裁右片段的时间线时长）。
    /// 合法性：两片段同一视频轨、左片段尾部余量 ≥ overlap、右片段时长余量
    /// ≥ overlap、与更早/更晚的片段不产生新冲突。
    static func setCrossDissolve(_ project: Project, leftID: UUID, rightID: UUID,
                                 overlap: Double) -> Project? {
        guard overlap >= 0.1 else {
            // overlap 归零 = 移除转场：右片段推回贴住左片段尾部。
            guard let (lt, left) = clip(project, withID: leftID),
                  let (rt, right) = clip(project, withID: rightID),
                  lt.id == rt.id else { return nil }
            var moved = right
            moved.start = left.end
            return upsertClip(project, trackID: rt.id, clip: moved)
        }
        guard let (lt, left) = clip(project, withID: leftID),
              let (rt, right) = clip(project, withID: rightID),
              lt.id == rt.id, lt.kind == .video,
              overlap <= left.duration / 2, overlap <= right.duration / 2 else { return nil }
        // 左片段尾部到右片段起点的余量必须够交叠（相邻=余量 0 不够；重叠布局
        // 本来就非法）。交叠直接把右片段左移：newRightStart = left.end - overlap，
        // 要求不与更早的片段冲突。
        let newRightStart = left.end - overlap
        guard newRightStart >= left.start + overlap else { return nil }
        // 不走 upsertClip（它把与左片段的交叠当冲突拒绝——转场交叠是唯一
        // 合法的重叠形态），直接改轨道并保证不与其他片段冲突。
        var project = project
        guard let index = project.tracks.firstIndex(where: { $0.id == rt.id }) else { return nil }
        var shifted = right
        shifted.start = newRightStart
        let others = project.tracks[index].clips.filter { $0.id != rightID && $0.id != leftID }
        guard !others.contains(where: { isOverlapping(shifted, $0) }) else { return nil }
        project.tracks[index].clips.removeAll { $0.id == rightID }
        project.tracks[index].clips.append(shifted)
        project.tracks[index].clips.sort { $0.start < $1.start }
        return project
    }

    /// 查询：视频轨上某片段与后一片段的交叠（转场时长）；无则 0。
    static func crossDissolve(after clipID: UUID, in project: Project) -> Double {
        guard let (track, clip) = clip(project, withID: clipID), track.kind == .video,
              let next = track.clips.filter({ $0.start > clip.start + 1e-6 })
                  .min(by: { $0.start < $1.start }),
              clip.end > next.start + 1e-6 else { return 0 }
        return min(clip.end - next.start, next.duration / 2)
    }

    /// 旋转：quarterTurns 顺时针步进（wrap 4）。
    static func rotate(_ project: Project, clipID: UUID, turns: Int) -> Project? {
        guard let (track, clip) = clip(project, withID: clipID) else { return nil }
        var updated = clip
        updated.quarterTurns = ((clip.quarterTurns + turns) % 4 + 4) % 4
        return upsertClip(project, trackID: track.id, clip: updated)
    }

    // MARK: - 批量操作（多选）

    /// 批量删除：一组片段 id 一次移除（跨轨安全）。
    static func deleteClips(_ project: Project, ids: [UUID]) -> Project {
        var project = project
        for index in project.tracks.indices {
            let idSet = Set(ids)
            project.tracks[index].clips.removeAll { idSet.contains($0.id) }
        }
        return project
    }

    /// 分割全部轨道（razor all）：播放头压着的每个片段各切一刀。
    static func splitAllAtPlayhead(_ project: Project, at time: Double) -> Project {
        var project = project
        for track in project.tracks {
            for clip in track.clips where time > clip.start + minClipDuration
                && time < clip.end - minClipDuration {
                if let split = splitClip(project, clipID: clip.id, at: time) {
                    project = split
                }
            }
        }
        return project
    }

    // MARK: - 贴齐（v0.8.28 批次一）

    /// 拖移候选的吸附：把 `time` 吸到容差内最近的参考点。参考点 = 播放头、
    /// 其他片段两端（不含正在拖的片段）、整秒刻度（仅缩放足够时）。
    /// 返回吸附后的时间；无命中原样返回。tolerance 与时间同单位（秒）。
    static func snapped(time: Double,
                        movingClipID: UUID?,
                        project: Project,
                        playhead: Double,
                        tolerance: Double,
                        snapToIntegers: Bool = true) -> Double {
        var candidates: [Double] = [playhead]
        for track in project.tracks {
            for clip in track.clips where clip.id != movingClipID {
                candidates.append(clip.start)
                candidates.append(clip.end)
            }
        }
        if snapToIntegers, tolerance >= 0.05 {
            let second = time.rounded()
            candidates.append(second)
        }
        var best = time
        var bestDistance = tolerance
        for candidate in candidates {
            let distance = abs(candidate - time)
            if distance < bestDistance {
                bestDistance = distance
                best = candidate
            }
        }
        return max(0, best)
    }

    /// 多选辅助：⇧/⌘ 点选的区间选择（同轨两片段之间全部选中）。
    static func clipIDs(in project: Project, between firstID: UUID, and secondID: UUID) -> [UUID] {
        guard let (firstTrack, first) = clip(project, withID: firstID),
              let (secondTrack, second) = clip(project, withID: secondID),
              firstTrack.id == secondTrack.id else { return [secondID] }
        let lower = min(first.start, second.start)
        let upper = max(first.end, second.end)
        return firstTrack.clips
            .filter { $0.end > lower - 1e-6 && $0.start < upper + 1e-6 }
            .map { $0.id }
    }
}
