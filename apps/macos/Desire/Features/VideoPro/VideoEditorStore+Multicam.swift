import Foundation

/// VideoPro 多机位编辑入口（v0.9.11 ⑤-1）。组随工程保存；拍平只替换第一条
/// 视频轨，产出普通 Clip，后续导出/调色/字幕路径不变。
extension VideoEditorStore {
    var multicamGroup: MulticamCore.Group? { project.multicam }

    /// 从素材池建立 2–4 个机位；同一路径去重。
    @discardableResult
    func createMulticam(from media: [SourceMedia]) -> Bool {
        var seen = Set<String>()
        let angles = media.filter { $0.hasVideo && !$0.isStill }
            .filter { seen.insert($0.url.path).inserted }
            .prefix(MulticamCore.maxAngles)
            .map { source in
                MulticamCore.Angle(sourcePath: source.url.path,
                                   label: source.name)
            }
        guard angles.count >= 2 else { return false }
        var next = project
        next.multicam = MulticamCore.Group(angles: Array(angles),
                                           cuts: [],
                                           frameRate: angles.first.flatMap { _ in
                                               media.first?.frameRate ?? 0
                                           } ?? 0)
        commit(next)
        return true
    }

    @discardableResult
    func setMulticamOffset(angleID: UUID, offset: Double) -> Bool {
        guard var group = project.multicam,
              let index = group.angles.firstIndex(where: { $0.id == angleID }) else {
            return false
        }
        if abs(group.angles[index].syncOffset - offset) <= 0.0001,
           group.angles[index].offsetSegments == nil { return false }
        // 手动改常数偏移 = 放弃分段漂移，避免两个来源互相覆盖。
        group.angles[index].offsetSegments = nil
        group.angles[index].syncOffset = offset
        var next = project
        next.multicam = group
        commit(next)
        return true
    }

    /// 应用多机位分段漂移（一次 commit/undo）；空数组 = 清除分段回常数。
    @discardableResult
    func applyMulticamSegments(angleID: UUID,
                               segments: [MulticamCore.OffsetSegment]) -> Bool {
        guard var group = project.multicam,
              let index = group.angles.firstIndex(where: { $0.id == angleID }) else {
            return false
        }
        let normalized = segments
            .filter { $0.start.isFinite && $0.offset.isFinite }
            .sorted { $0.start < $1.start }
        guard group.angles[index].offsetSegments != normalized else { return false }
        group.angles[index].offsetSegments = normalized.isEmpty ? nil : normalized
        var next = project
        next.multicam = group
        commit(next)
        return true
    }

    @discardableResult
    func setMulticamCut(at time: Double, angleID: UUID) -> Bool {
        guard let group = project.multicam,
              let nextGroup = MulticamCore.setCut(group, at: time, angleID: angleID) else {
            return false
        }
        var next = project
        next.multicam = nextGroup
        commit(next)
        return true
    }

    @discardableResult
    func removeMulticamCut(id: UUID) -> Bool {
        guard let group = project.multicam,
              let nextGroup = MulticamCore.removeCut(group, id: id) else {
            return false
        }
        var next = project
        next.multicam = nextGroup
        commit(next)
        return true
    }

    /// 把切点拍平到第一条视频轨。调用方负责覆盖确认；本方法成功即一次 undo。
    @discardableResult
    func buildMulticamTimeline() -> Bool {
        guard let group = project.multicam else { return false }
        let duration = projectDuration
        let segments = MulticamCore.flatten(group, duration: duration)
        guard !segments.isEmpty,
              let trackIndex = project.tracks.firstIndex(where: { $0.kind == .video })
        else { return false }
        var next = project
        next.tracks[trackIndex].clips = segments.map { segment in
            let source = URL(fileURLWithPath: segment.sourcePath)
            var clip = TimelineCore.Clip(
                start: segment.start,
                duration: segment.duration,
                sourceStart: segment.sourceStart,
                sourceURL: source,
                label: source.lastPathComponent)
            clip.fit = nil
            return clip
        }
        next.multicam = group
        commit(next)
        return true
    }
}

extension VideoEditorStore {
    /// 清除多机位组（不删除已拍平的片段）。
    func clearMulticam() {
        guard project.multicam != nil else { return }
        var next = project
        next.multicam = nil
        commit(next)
    }
}

extension VideoEditorStore {
    /// 自动同步/批量修改偏移：一次 commit（一次 undo）。
    @discardableResult
    func setMulticamOffsets(_ offsets: [UUID: Double]) -> Bool {
        guard var group = project.multicam, !offsets.isEmpty else { return false }
        var changed = false
        for index in group.angles.indices {
            guard let value = offsets[group.angles[index].id],
                  abs(group.angles[index].syncOffset - value) > 0.0001 else { continue }
            group.angles[index].syncOffset = value
            changed = true
        }
        guard changed else { return false }
        var next = project
        next.multicam = group
        commit(next)
        return true
    }
}
