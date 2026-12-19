import Foundation

private func expectClipReplaceFailure<T>(
    _ name: String,
    _ result: Result<T, VideoClipReplaceCore.Failure>,
    _ expected: VideoClipReplaceCore.Failure
) {
    switch result {
    case .failure(let failure):
        eq(name, failure, expected)
    case .success:
        check(name, false, "unexpected success")
    }
}

/// V-17 替换片段素材 Core harness：源跨度（speed/ramp/sourceStart/still）、
/// video→video/audio/still 规则、字段保留与 source-derived 清空、标签规则、
/// 全部错误码/边界、Codable 往返无 schema 变化。
/// Integration: call `testV0945VideoClipReplace()` from `tests/main.swift` and add
/// `VideoClipReplaceCore.swift` + this file to `tests/run.sh` SOURCES.
func testV0945VideoClipReplace() {
    let oldURL = URL(fileURLWithPath: "/tmp/project/old/red.mp4")
    let blueURL = URL(fileURLWithPath: "/tmp/project/blue.mp4")
    let linkID = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!

    func makeProbe(_ path: String = "/tmp/project/blue.mp4",
                   duration: Double = 42,
                   hasVideo: Bool = true,
                   hasAudio: Bool = true,
                   isStill: Bool = false) -> VideoClipReplaceCore.Probe {
        VideoClipReplaceCore.Probe(path: path, duration: duration,
                                   hasVideo: hasVideo, hasAudio: hasAudio,
                                   isStill: isStill)
    }

    func makeRichClip() -> TimelineCore.Clip {
        var clip = TimelineCore.Clip(
            start: 4.5, duration: 2.0, sourceStart: 0.25,
            sourceURL: oldURL, label: "red.mp4")
        clip.speed = 1.25
        clip.speedRampTo = 1.5
        clip.volume = 0.65
        clip.fadeIn = 0.2
        clip.fadeOut = 0.3
        clip.quarterTurns = 2
        clip.volumeEnvelope = [
            TimelineCore.VolumePoint(offset: 0, volume: 1),
            TimelineCore.VolumePoint(offset: 0.5, volume: 0.4),
            TimelineCore.VolumePoint(offset: 1, volume: 0.9),
        ]
        clip.keyframes = [
            TimelineCore.Keyframe(time: 0.25, property: .positionX,
                                  value: 120, easing: .easeInOut),
            TimelineCore.Keyframe(time: 0.75, property: .scale, value: 1.2),
        ]
        var grade = TimelineCore.ColorGrade()
        grade.exposure = 0.35
        grade.contrast = -0.2
        grade.saturation = 0.3
        grade.warmth = 0.15
        grade.tint = -0.1
        grade.highlights = 0.2
        grade.shadows = 0.1
        grade.sharpen = 0.4
        grade.vignette = 0.25
        grade.preset = .custom
        grade.lutPath = "/tmp/luts/cinema.cube"
        grade.lutIntensity = 0.75
        clip.colorGrade = grade
        clip.deflicker = DeflickerSettings(strength: 0.55, gains: [1.0, 1.05],
                                           sampleInterval: 0.2)
        clip.chromaKey = TimelineCore.ChromaKey(
            enabled: true, colorHex: "#00FF00", similarity: 0.5,
            smoothness: 0.2, spill: 0.4)
        clip.audioFX = AudioFXSettings.preset(.vocal)
        clip.titleStyle = TimelineCore.TitleStyle.legacy
        clip.normalizeDBFS = -1
        clip.loudnessTarget = -16
        clip.ducking = TimelineCore.Clip.Ducking(amountDB: -10, attack: 0.1,
                                                 release: 0.2)
        clip.fit = .fill
        clip.flipH = true
        clip.flipV = false
        clip.crop = TimelineCore.CropEdges(left: 0.1, top: 0.05,
                                           right: 0.1, bottom: 0.05)
        clip.mask = ClipMaskCore.sanitized(ClipMaskCore.Mask(
            rect: CGRect(x: 0.1, y: 0.1, width: 0.8, height: 0.8), feather: 3))
        clip.blend = .multiply
        clip.incomingTransition = .wipeLeft
        clip.reversed = true
        clip.linkID = linkID
        return clip
    }

    // ---- requiredSourceSpan ----
    do {
        var clip = TimelineCore.Clip(start: 0, duration: 2.0, sourceStart: 0.25,
                                     sourceURL: oldURL, label: "a.mp4")
        clip.speed = 1.5
        check("V-17 span: sourceStart + duration×speed",
              abs(VideoClipReplaceCore.requiredSourceSpan(for: clip) - 3.25) < 1e-9,
              "\(VideoClipReplaceCore.requiredSourceSpan(for: clip))")
    }
    do {
        var clip = TimelineCore.Clip(start: 0, duration: 4.0, sourceStart: 1.0,
                                     sourceURL: oldURL, label: "a.mp4")
        clip.speed = 1.0
        clip.speedRampTo = 3.0
        check("V-17 span: speed ramp uses effectiveAverageSpeed",
              abs(VideoClipReplaceCore.requiredSourceSpan(for: clip) - 9.0) < 1e-9,
              "\(VideoClipReplaceCore.requiredSourceSpan(for: clip))")
    }
    do {
        var clip = TimelineCore.Clip(start: 0, duration: 3.0, sourceStart: 2.0,
                                     sourceURL: oldURL, label: "a.png")
        clip.speed = 1.0
        clip.isStill = true
        check("V-17 span: still clip ignores meaningless sourceStart",
              abs(VideoClipReplaceCore.requiredSourceSpan(for: clip) - 3.0) < 1e-9,
              "\(VideoClipReplaceCore.requiredSourceSpan(for: clip))")
    }

    // ---- video → video 计划 + 字段保留 ----
    let rich = makeRichClip()
    let videoProbe = makeProbe()
    let plan: VideoClipReplaceCore.Plan
    switch VideoClipReplaceCore.replace(clip: rich, trackKind: .video,
                                        probe: videoProbe, updateLabel: false) {
    case .failure(let failure):
        check("V-17 video→video replace succeeds", false, failure.rawValue)
        return
    case .success(let value):
        plan = value
    }
    check("V-17 plan: ids/paths/source kind/required span",
          plan.clipID == rich.id
            && plan.oldSource.path == oldURL.path
            && plan.newSource.path == blueURL.path
            && plan.sourceKind == "video"
            && abs(plan.requiredSourceSpan - 3.0) < 1e-9)
    eq("V-17 plan: clearedFields only source-derived reversed/deflicker",
       plan.clearedFields, ["reversed", "deflicker"])
    let expectedPreserved = [
        "id", "start", "duration", "sourceStart", "speed", "speedRampTo",
        "volume", "fadeIn", "fadeOut", "volumeEnvelope", "quarterTurns",
        "audioFX", "colorGrade", "keyframes", "mask", "chromaKey", "blend",
        "fit", "flipH", "flipV", "crop", "incomingTransition", "linkID",
        "normalizeDBFS", "loudnessTarget", "ducking", "titleStyle", "label",
    ]
    eq("V-17 plan: preservedFields exact list", plan.preservedFields,
       expectedPreserved)
    check("V-17 plan: label unchanged by default",
          plan.labelUpdated == false && plan.preservedFields.contains("label"))
    let planJSON = plan.bridgeJSON
    check("V-17 plan bridgeJSON: keys + values",
          planJSON["ok"] as? Bool == true
            && planJSON["clipID"] as? String == rich.id.uuidString
            && planJSON["oldSource"] as? String == oldURL.path
            && planJSON["newSource"] as? String == blueURL.path
            && planJSON["sourceKind"] as? String == "video"
            && planJSON["labelUpdated"] as? Bool == false
            && (planJSON["cleared"] as? [String]) == ["reversed", "deflicker"]
            && (planJSON["preserved"] as? [String]) == expectedPreserved
            && (planJSON["requiredSourceSpan"] as? Double ?? -1) == 3.0,
          "\(planJSON)")

    let updated = VideoClipReplaceCore.apply(clip: rich, plan: plan)
    var expected = rich
    expected.sourceURL = blueURL
    expected.reversed = nil
    expected.deflicker = nil
    eq("V-17 apply video→video: only sourceURL/reversed/deflicker change", updated,
       expected)
    check("V-17 apply: timing/speed/fades/volume/envelope preserved",
          updated.id == rich.id && updated.start == rich.start
            && updated.duration == rich.duration
            && updated.sourceStart == rich.sourceStart
            && updated.speed == rich.speed
            && updated.speedRampTo == rich.speedRampTo
            && updated.volume == rich.volume && updated.fadeIn == rich.fadeIn
            && updated.fadeOut == rich.fadeOut
            && updated.volumeEnvelope == rich.volumeEnvelope)
    check("V-17 apply: grade/LUT/keyframes/mask/audioFX/chroma/blend/crop preserved",
          updated.colorGrade == rich.colorGrade
            && updated.colorGrade?.lutPath == "/tmp/luts/cinema.cube"
            && updated.colorGrade?.lutIntensity == 0.75
            && updated.keyframes == rich.keyframes
            && updated.mask == rich.mask
            && updated.audioFX == rich.audioFX
            && updated.chromaKey == rich.chromaKey
            && updated.blend == .multiply && updated.fit == .fill
            && updated.crop == rich.crop && updated.flipH == true
            && updated.flipV == false && updated.quarterTurns == 2)
    check("V-17 apply: transitions/link/label/ducking/normalize preserved",
          updated.incomingTransition == .wipeLeft
            && updated.linkID == linkID && updated.label == "red.mp4"
            && updated.ducking == rich.ducking
            && updated.normalizeDBFS == rich.normalizeDBFS
            && updated.loudnessTarget == rich.loudnessTarget
            && updated.titleStyle == rich.titleStyle)
    check("V-17 apply: source-derived fields cleared",
          updated.reversed == nil && updated.deflicker == nil)
    check("V-17 apply: original clip value untouched",
          rich.sourceURL == oldURL && rich.reversed == true
            && rich.deflicker != nil && rich.sourceStart == 0.25)
    if let data = try? JSONEncoder().encode(updated),
       let decoded = try? JSONDecoder().decode(TimelineCore.Clip.self, from: data) {
        eq("V-17 Codable roundtrip unchanged (no schema fields added)", decoded,
           updated)
    } else {
        check("V-17 Codable roundtrip unchanged (no schema fields added)", false)
    }

    // ---- video → still ----
    let stillProbe = makeProbe("/tmp/project/blue.png", duration: 0,
                               hasVideo: false, hasAudio: false, isStill: true)
    switch VideoClipReplaceCore.replace(clip: rich, trackKind: .video,
                                        probe: stillProbe, updateLabel: false) {
    case .failure(let failure):
        check("V-17 video→still replace succeeds", false, failure.rawValue)
    case .success(let stillPlan):
        check("V-17 video→still: sourceKind image, required span still computed",
              stillPlan.sourceKind == "image"
                && abs(stillPlan.requiredSourceSpan - 3.0) < 1e-9
                && !stillPlan.preservedFields.contains("sourceStart")
                && stillPlan.preservedFields.contains("label"))
        let stillClip = VideoClipReplaceCore.apply(clip: rich, plan: stillPlan)
        check("V-17 video→still: isStill true, sourceStart 0, effects/timing kept",
              stillClip.isStill == true && stillClip.sourceStart == 0
                && stillClip.sourceURL == URL(fileURLWithPath: "/tmp/project/blue.png")
                && stillClip.duration == rich.duration
                && stillClip.speed == rich.speed
                && stillClip.colorGrade == rich.colorGrade
                && stillClip.keyframes == rich.keyframes
                && stillClip.mask == rich.mask
                && stillClip.label == rich.label
                && stillClip.reversed == nil && stillClip.deflicker == nil)
    }
    // still → video
    var stillSource = rich
    stillSource.isStill = true
    stillSource.sourceStart = 7.0
    switch VideoClipReplaceCore.replace(clip: stillSource, trackKind: .video,
                                        probe: videoProbe, updateLabel: false) {
    case .failure(let failure):
        check("V-17 still→video replace succeeds", false, failure.rawValue)
    case .success(let stillToVideoPlan):
        let converted = VideoClipReplaceCore.apply(clip: stillSource, plan: stillToVideoPlan)
        check("V-17 still→video: span starts at 0, isStill cleared, sourceStart reset",
              abs(stillToVideoPlan.requiredSourceSpan - 2.75) < 1e-9
                && converted.isStill == nil && converted.sourceStart == 0
                && converted.sourceURL == blueURL)
    }
    // explicit false isStill stays false on non-still replacement
    var explicitFalse = rich
    explicitFalse.isStill = false
    if case .success(let falsePlan) = VideoClipReplaceCore.replace(
        clip: explicitFalse, trackKind: .video, probe: videoProbe) {
        let result = VideoClipReplaceCore.apply(clip: explicitFalse, plan: falsePlan)
        check("V-17 video→video: explicit isStill=false preserved", result.isStill == false)
    } else {
        check("V-17 video→video: explicit isStill=false preserved", false)
    }

    // ---- audio track 规则 ----
    let audioProbe = makeProbe("/tmp/project/tone.m4a", duration: 10,
                               hasVideo: false, hasAudio: true, isStill: false)
    switch VideoClipReplaceCore.replace(clip: rich, trackKind: .audio,
                                        probe: audioProbe, updateLabel: false) {
    case .failure(let failure):
        check("V-17 audio→audio replace succeeds", false, failure.rawValue)
    case .success(let audioPlan):
        check("V-17 audio→audio: sourceKind audio, sourceStart preserved",
              audioPlan.sourceKind == "audio"
                && audioPlan.preservedFields.contains("sourceStart"))
    }
    switch VideoClipReplaceCore.replace(clip: rich, trackKind: .audio,
                                        probe: videoProbe, updateLabel: false) {
    case .failure(let failure):
        check("V-17 audio track accepts video with audio", false, failure.rawValue)
    case .success(let avPlan):
        check("V-17 audio track accepts video with audio", avPlan.sourceKind == "video")
    }
    expectClipReplaceFailure(
        "V-17 video track rejects audio-only",
        VideoClipReplaceCore.replace(clip: rich, trackKind: .video, probe: audioProbe),
        .kindMismatch)
    let videoNoAudioProbe = makeProbe(duration: 10, hasVideo: true,
                                      hasAudio: false, isStill: false)
    expectClipReplaceFailure(
        "V-17 audio track rejects video without audio",
        VideoClipReplaceCore.replace(clip: rich, trackKind: .audio,
                                     probe: videoNoAudioProbe),
        .kindMismatch)

    // ---- unsupported / invalid ----
    expectClipReplaceFailure(
        "V-17 text track unsupported",
        VideoClipReplaceCore.replace(clip: rich, trackKind: .text, probe: videoProbe),
        .unsupportedClip)
    var noSource = rich
    noSource.sourceURL = nil
    expectClipReplaceFailure(
        "V-17 clip without sourceURL unsupported",
        VideoClipReplaceCore.replace(clip: noSource, trackKind: .video,
                                     probe: videoProbe),
        .unsupportedClip)
    var textClip = rich
    textClip.text = "hello"
    expectClipReplaceFailure(
        "V-17 clip with text unsupported",
        VideoClipReplaceCore.replace(clip: textClip, trackKind: .video,
                                     probe: videoProbe),
        .unsupportedClip)
    var negativeStart = rich
    negativeStart.sourceStart = -0.1
    expectClipReplaceFailure(
        "V-17 negative sourceStart invalid-input",
        VideoClipReplaceCore.replace(clip: negativeStart, trackKind: .video,
                                     probe: videoProbe),
        .invalidInput)
    var zeroDuration = rich
    zeroDuration.duration = 0
    expectClipReplaceFailure(
        "V-17 zero clip duration invalid-input",
        VideoClipReplaceCore.replace(clip: zeroDuration, trackKind: .video,
                                     probe: videoProbe),
        .invalidInput)
    expectClipReplaceFailure(
        "V-17 empty probe path invalid-input",
        VideoClipReplaceCore.replace(clip: rich, trackKind: .video,
                                     probe: makeProbe("")),
        .invalidInput)
    expectClipReplaceFailure(
        "V-17 probe non-finite duration source-unreadable",
        VideoClipReplaceCore.replace(clip: rich, trackKind: .video,
                                     probe: makeProbe(duration: .nan)),
        .sourceUnreadable)
    expectClipReplaceFailure(
        "V-17 probe zero duration source-unreadable",
        VideoClipReplaceCore.replace(clip: rich, trackKind: .video,
                                     probe: makeProbe(duration: 0)),
        .sourceUnreadable)

    // ---- same source (normalized path) ----
    expectClipReplaceFailure(
        "V-17 same source with normalized ./.. rejected",
        VideoClipReplaceCore.replace(
            clip: rich, trackKind: .video,
            probe: makeProbe("/tmp/project/old/../old/./red.mp4")),
        .sameSource)

    // ---- too short / tolerance / still exemption ----
    expectClipReplaceFailure(
        "V-17 2.998s source too short for 3.0s span",
        VideoClipReplaceCore.replace(
            clip: rich, trackKind: .video,
            probe: makeProbe(duration: 2.998)),
        .sourceTooShort)
    switch VideoClipReplaceCore.replace(
        clip: rich, trackKind: .video,
        probe: makeProbe(duration: 2.9995)) {
    case .failure(let failure):
        check("V-17 1ms tolerance accepts 2.9995s for 3.0s span", false, failure.rawValue)
    case .success:
        check("V-17 1ms tolerance accepts 2.9995s for 3.0s span", true)
    }
    switch VideoClipReplaceCore.replace(
        clip: rich, trackKind: .video,
        probe: makeProbe("/tmp/project/blue.png", duration: 0,
                         hasVideo: false, hasAudio: false, isStill: true)) {
    case .failure(let failure):
        check("V-17 still new source skips duration check", false, failure.rawValue)
    case .success:
        check("V-17 still new source skips duration check", true)
    }

    // ---- updateLabel ----
    if case .success(let labeled) = VideoClipReplaceCore.replace(
        clip: rich, trackKind: .video,
        probe: makeProbe("/tmp/project/final/blue-take.mp4"),
        updateLabel: true) {
        check("V-17 updateLabel=true: labelUpdated, label removed from preserved",
              labeled.labelUpdated == true
                && !labeled.preservedFields.contains("label")
                && labeled.preservedFields.contains("sourceStart"))
        let result = VideoClipReplaceCore.apply(clip: rich, plan: labeled)
        eq("V-17 updateLabel=true: label becomes filename without extension",
           result.label, "blue-take")
    } else {
        check("V-17 updateLabel=true: labelUpdated, label removed from preserved",
              false)
    }
    if case .success(let unlabeled) = VideoClipReplaceCore.replace(
        clip: rich, trackKind: .video, probe: videoProbe) {
        let result = VideoClipReplaceCore.apply(clip: rich, plan: unlabeled)
        check("V-17 updateLabel=false: label preserved exactly",
              unlabeled.labelUpdated == false && result.label == "red.mp4")
    } else {
        check("V-17 updateLabel=false: label preserved exactly", false)
    }

    // ---- failure code surface ----
    eq("V-17 error codes match bridge contract",
       Set(VideoClipReplaceCore.Failure.allCases.map(\.rawValue)),
       Set(["invalid-input", "no-session", "clip-not-found", "unsupported-clip",
            "source-missing", "source-unreadable", "not-media", "kind-mismatch",
            "source-too-short", "same-source", "confirm-required", "commit-failed"]))
}
