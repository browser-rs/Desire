import CoreGraphics
import Foundation
import SwiftUI

/// 离屏快照夹具（`videoclipreplace`）：固定替换确认预览（v0.9.45 V-17）。
/// 数据全部在 init 备好，不访问 Store/文件系统/网络。
struct VideoClipReplaceFixtureView: View {
    private let plan: VideoClipReplaceCore.Plan
    private let clipLabel: String
    private let newSourceName: String
    private let trackKind: TimelineCore.TrackKind

    init() {
        var clip = TimelineCore.Clip(
            start: 12.0, duration: 2.0, sourceStart: 0.25,
            sourceURL: URL(fileURLWithPath: "/Users/me/Project/interview-01.mp4"),
            label: "interview-01.mp4")
        clip.speed = 1.25
        clip.speedRampTo = 1.5
        clip.volume = 0.8
        clip.fadeIn = 0.2
        clip.fadeOut = 0.3
        var grade = TimelineCore.ColorGrade()
        grade.exposure = 0.2
        grade.contrast = 0.1
        grade.lutPath = "/Users/me/Library/Application Support/Desire/VideoProLUTs/cinema.cube"
        grade.lutIntensity = 0.8
        grade.preset = .custom
        clip.colorGrade = grade
        clip.keyframes = [TimelineCore.Keyframe(time: 0.5, property: .opacity, value: 1.0)]
        var mask = ClipMaskCore.Mask()
        mask.rect = CGRect(x: 0.1, y: 0.1, width: 0.8, height: 0.8)
        clip.mask = ClipMaskCore.sanitized(mask)
        clip.reversed = false
        clip.deflicker = DeflickerSettings(strength: 0.4)
        let probe = VideoClipReplaceCore.Probe(
            path: "/Users/me/Project/final/interview-01-color.mp4",
            duration: 42.0, hasVideo: true, hasAudio: true, isStill: false)
        let generated: VideoClipReplaceCore.Plan
        if case .success(let value) = VideoClipReplaceCore.replace(
            clip: clip, trackKind: .video, probe: probe, updateLabel: false) {
            generated = value
        } else {
            generated = VideoClipReplaceCore.Plan(
                clipID: clip.id,
                oldSource: URL(fileURLWithPath: "/Users/me/Project/interview-01.mp4"),
                newSource: URL(fileURLWithPath: "/Users/me/Project/final/interview-01-color.mp4"),
                requiredSourceSpan: VideoClipReplaceCore.requiredSourceSpan(for: clip),
                preservedFields: VideoClipReplaceCore.preservedFields(
                    for: clip, sourceKind: "video", labelUpdated: false),
                clearedFields: VideoClipReplaceCore.clearedFieldNames,
                labelUpdated: false,
                sourceKind: "video")
        }
        plan = generated
        clipLabel = clip.label
        newSourceName = generated.newSource.lastPathComponent
        trackKind = .video
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "Replace Media…"))
                        .font(.headline)
                    Text(String(localized: "Keep the clip's timing and edits; only the source media changes."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(String(localized: "Close")) {}
                    .keyboardShortcut(.cancelAction)
            }
            Divider()
            HStack(spacing: 6) {
                Text(VideoClipReplaceCopy.trackKindTitle(trackKind))
                    .font(.system(size: 12, weight: .semibold))
                Text(verbatim: "·")
                    .foregroundStyle(.secondary)
                Text(String(localized: "Clip"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(verbatim: clipLabel)
                    .font(.system(size: 11, design: .monospaced))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Text(VideoClipReplaceCopy.sourceKindTitle(plan.sourceKind))
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 6) {
                Text(String(localized: "New source:"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(verbatim: newSourceName)
                    .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Button(String(localized: "Choose Media…")) {}
                    .controlSize(.small)
            }
            HStack(spacing: 6) {
                Text(String(localized: "Required span:"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(verbatim: String(format: "%.1fs", plan.requiredSourceSpan))
                    .font(.system(size: 11.5, design: .monospaced))
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(.green)
                Spacer()
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(String(localized: "Preserved:"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(String(localized: "Preserved editing: position/timing, speed, fades, volume, grade + LUT, keyframes, mask, audio FX, transitions, blend, crop, link"))
                    .font(.caption)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(String(localized: "Will clear (source-derived):"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(verbatim: plan.clearedFields.joined(separator: ", "))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            Toggle(String(localized: "Use new file name as clip label"), isOn: .constant(false))
                .toggleStyle(.checkbox)
            Spacer(minLength: 0)
            Divider()
            HStack(spacing: 8) {
                Spacer()
                Button(String(localized: "Cancel")) {}
                Button(String(localized: "Replace")) {}
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .frame(width: 580, height: 440)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("video.clip.replace.fixture")
    }
}
