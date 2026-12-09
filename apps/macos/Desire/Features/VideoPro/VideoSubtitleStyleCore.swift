import Foundation

/// 字幕样式整轨应用（v0.9.8 件 ⑤-1，Foundation-only）。
///
/// 把一条文字片段的 `TitleStyle` 复制到同轨所有文字片段：文字/时间/位置不动，
/// 各片段的入场动画清空（避免整轨逐条动画），一次返回完整工程供 Store 一步
/// undo。只接受 text 轨，不碰视频/音频/标题设计器的其它字段。
nonisolated enum VideoSubtitleStyleCore {
    struct Result: Equatable {
        let project: TimelineCore.Project
        let count: Int
        let style: TimelineCore.TitleStyle
    }

    /// 目标轨里会被覆盖的文字片段数（UI 确认文案/按钮可用性）。
    static func targetCount(in project: TimelineCore.Project, trackID: UUID) -> Int {
        guard let track = project.tracks.first(where: { $0.id == trackID }),
              track.kind == .text else { return 0 }
        return track.clips.filter { $0.text != nil }.count
    }

    /// 以 `sourceClipID` 的样式覆盖 `trackID` 上所有文字片段。
    /// 源片段不存在/不是文字、目标不是 text 轨或没有文字片段 → nil。
    static func apply(from sourceClipID: UUID,
                      trackID: UUID,
                      in project: TimelineCore.Project) -> Result? {
        guard let source = TimelineCore.clip(project, withID: sourceClipID)?.1,
              source.text != nil,
              let trackIndex = project.tracks.firstIndex(where: { $0.id == trackID }),
              project.tracks[trackIndex].kind == .text else { return nil }

        var style = (source.titleStyle ?? .legacy).clamped()
        style.animation = nil

        var updated = project
        var count = 0
        for clipIndex in updated.tracks[trackIndex].clips.indices
        where updated.tracks[trackIndex].clips[clipIndex].text != nil {
            updated.tracks[trackIndex].clips[clipIndex].titleStyle = style
            count += 1
        }
        guard count > 0 else { return nil }
        return Result(project: updated, count: count, style: style)
    }
}
