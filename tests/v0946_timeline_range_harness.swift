import Foundation

/// v0.9.46 V-18：时间线导出范围纯逻辑（Core/Project Optional 字段/编解码兼容）。
/// 由 `tests/main.swift` 聚合入口调用；`TimelineRangeCore.swift` 已在 SOURCES。
func testV0946TimelineRange() {
    // MARK: - 常量与错误码

    check("V-18 constants: 0.05s min range / invalid-range code",
          TimelineRangeCore.minRangeSeconds == 0.05
            && TimelineRangeCore.RangeError.tooShort.code == "invalid-range"
            && TimelineRangeCore.RangeError.outOfBounds.code == "invalid-range")

    // MARK: - effective（只读判定，失败按全片）

    check("V-18 effective: nil when either end missing",
          TimelineRangeCore.effective(start: nil, end: 2, duration: 5) == nil
            && TimelineRangeCore.effective(start: 1, end: nil, duration: 5) == nil
            && TimelineRangeCore.effective(start: nil, end: nil, duration: 5) == nil)
    let valid = TimelineRangeCore.effective(start: 1, end: 2.5, duration: 5)
    check("V-18 effective: valid range exact",
          valid?.start == 1 && valid?.end == 2.5)
    check("V-18 effective: rejects inverted / too short / out of bounds / non-finite",
          TimelineRangeCore.effective(start: 3, end: 2, duration: 5) == nil
            && TimelineRangeCore.effective(start: 1, end: 1.02, duration: 5) == nil
            && TimelineRangeCore.effective(start: -0.1, end: 2, duration: 5) == nil
            && TimelineRangeCore.effective(start: 1, end: 5.1, duration: 5) == nil
            && TimelineRangeCore.effective(start: .nan, end: 2, duration: 5) == nil
            && TimelineRangeCore.effective(start: 1, end: .infinity, duration: 5) == nil
            && TimelineRangeCore.effective(start: 1, end: 2, duration: 0) == nil
            && TimelineRangeCore.effective(start: 1, end: 2, duration: -1) == nil)
    let edge = TimelineRangeCore.effective(start: 0, end: 5, duration: 5)
    check("V-18 effective: full timeline bounds accepted",
          edge?.start == 0 && edge?.end == 5)
    let toleranceEnd = TimelineRangeCore.effective(start: 1, end: 5 + 1e-8, duration: 5)
    check("V-18 effective: tiny over-end tolerance clamped to duration",
          toleranceEnd?.end == 5)

    // MARK: - validate（写入严格校验）

    func code(_ result: Result<(start: Double, end: Double), TimelineRangeCore.RangeError>) -> String? {
        if case .failure(let error) = result { return error.code }
        return nil
    }
    func isFailure<T>(_ result: Result<T, TimelineRangeCore.RangeError>,
                      _ expected: TimelineRangeCore.RangeError) -> Bool {
        if case .failure(let error) = result { return error == expected }
        return false
    }
    check("V-18 validate: accepts valid and clamps tiny tolerance",
          (try? TimelineRangeCore.validate(start: 0, end: 5, duration: 5).get())?.end == 5
            && (try? TimelineRangeCore.validate(start: 1, end: 5 + 1e-8, duration: 5).get())?.end == 5)
    check("V-18 validate: rejects inverted / zero / too short / non-finite / negative",
          isFailure(TimelineRangeCore.validate(start: 2, end: 1, duration: 5), .tooShort)
            && isFailure(TimelineRangeCore.validate(start: 1, end: 1, duration: 5), .tooShort)
            && isFailure(TimelineRangeCore.validate(start: 1, end: 1.04, duration: 5), .tooShort)
            && isFailure(TimelineRangeCore.validate(start: -0.1, end: 2, duration: 5), .outOfBounds)
            && isFailure(TimelineRangeCore.validate(start: 1, end: 5.01, duration: 5), .outOfBounds)
            && isFailure(TimelineRangeCore.validate(start: .nan, end: 2, duration: 5), .notFinite)
            && isFailure(TimelineRangeCore.validate(start: 1, end: 2, duration: 0), .invalidInput)
            && isFailure(TimelineRangeCore.validate(start: 0, end: 0.02, duration: 0.02), .projectTooShort))
    check("V-18 validate: 0.05 boundary accepted exactly",
          (try? TimelineRangeCore.validate(start: 1, end: 1.05, duration: 5).get())?.end == 1.05)

    // MARK: - markIn / markOut

    let inOnly = try? TimelineRangeCore.markIn(currentStart: nil, currentEnd: nil,
                                               at: 1.2, duration: 5).get()
    check("V-18 markIn: no end keeps end nil (pending)",
          inOnly?.start == 1.2 && inOnly?.end == nil
            && inOnly?.clearedOut == false && inOnly?.clearedIn == false)
    let inClampLow = try? TimelineRangeCore.markIn(currentStart: nil, currentEnd: nil,
                                                   at: -3, duration: 5).get()
    let inClampHigh = try? TimelineRangeCore.markIn(currentStart: nil, currentEnd: nil,
                                                    at: 99, duration: 5).get()
    check("V-18 markIn: clamps to 0 and duration-min",
          inClampLow?.start == 0
            && abs((inClampHigh?.start ?? -1) - (5 - TimelineRangeCore.minRangeSeconds)) < 1e-9)
    let inKeep = try? TimelineRangeCore.markIn(currentStart: 0.5, currentEnd: 3,
                                               at: 1, duration: 5).get()
    check("V-18 markIn: keeps existing out when spacing sufficient",
          inKeep?.start == 1 && inKeep?.end == 3 && inKeep?.clearedOut == false)
    let inCross = try? TimelineRangeCore.markIn(currentStart: 0.5, currentEnd: 2,
                                                at: 2.2, duration: 5).get()
    check("V-18 markIn: crossing/too-close clears out and reports it",
          inCross?.start == 2.2 && inCross?.end == nil && inCross?.clearedOut == true)
    let inNear = try? TimelineRangeCore.markIn(currentStart: nil, currentEnd: 2,
                                               at: 1.98, duration: 5).get()
    check("V-18 markIn: within min spacing clears out",
          inNear?.end == nil && inNear?.clearedOut == true)
    check("V-18 markIn: rejects non-finite / project too short",
          isFailure(TimelineRangeCore.markIn(currentStart: nil, currentEnd: nil,
                                             at: .nan, duration: 5), .notFinite)
            && isFailure(TimelineRangeCore.markIn(currentStart: nil, currentEnd: nil,
                                                  at: 0, duration: 0.02), .projectTooShort)
            && isFailure(TimelineRangeCore.markIn(currentStart: nil, currentEnd: nil,
                                                  at: 0, duration: 0), .invalidInput))

    let outOnly = try? TimelineRangeCore.markOut(currentStart: nil, currentEnd: nil,
                                                 at: 3.5, duration: 5).get()
    check("V-18 markOut: no start keeps start nil (pending)",
          outOnly?.start == nil && outOnly?.end == 3.5
            && outOnly?.clearedIn == false && outOnly?.clearedOut == false)
    let outClamp = try? TimelineRangeCore.markOut(currentStart: nil, currentEnd: nil,
                                                  at: 99, duration: 5).get()
    let outClampLow = try? TimelineRangeCore.markOut(currentStart: nil, currentEnd: nil,
                                                     at: 0.001, duration: 5).get()
    check("V-18 markOut: clamps to duration and min",
          outClamp?.end == 5
            && outClampLow?.end == TimelineRangeCore.minRangeSeconds)
    let outCross = try? TimelineRangeCore.markOut(currentStart: 3, currentEnd: nil,
                                                  at: 2.5, duration: 5).get()
    check("V-18 markOut: crossing clears in and reports it",
          outCross?.start == nil && outCross?.end == 2.5 && outCross?.clearedIn == true)
    let outKeep = try? TimelineRangeCore.markOut(currentStart: 1, currentEnd: nil,
                                                 at: 4, duration: 5).get()
    check("V-18 markOut: keeps existing in when spacing sufficient",
          outKeep?.start == 1 && outKeep?.end == 4 && outKeep?.clearedIn == false)

    let cleared = TimelineRangeCore.clearing()
    check("V-18 clearing: both nil, flags false",
          cleared.start == nil && cleared.end == nil
            && cleared.clearedOut == false && cleared.clearedIn == false)
    check("V-18 rangeDuration: range length else project duration",
          TimelineRangeCore.rangeDuration((1, 2.5), projectDuration: 5) == 1.5
            && TimelineRangeCore.rangeDuration(nil, projectDuration: 5) == 5
            && TimelineRangeCore.rangeDuration((3, 2), projectDuration: 5) == 0)

    // MARK: - TimelineCore.Project optional fields / decode compatibility

    func makeProject(duration: Double = 3) -> TimelineCore.Project {
        let clip = TimelineCore.Clip(start: 0, duration: duration,
                                     label: "clip", text: "t")
        let track = TimelineCore.Track(kind: .text, name: "T", clips: [clip])
        return TimelineCore.Project(title: "range-test", tracks: [track])
    }
    let base = makeProject()
    check("V-18 project: default range nil and projectRange nil",
          base.rangeStart == nil && base.rangeEnd == nil
            && TimelineCore.projectRange(base) == nil)
    let ranged = TimelineCore.withRange(base, start: 0.5, end: 1.75)
    let projectRange = TimelineCore.projectRange(ranged)
    check("V-18 project: withRange inside duration effective",
          ranged.rangeStart == 0.5 && ranged.rangeEnd == 1.75
            && projectRange?.start == 0.5 && projectRange?.end == 1.75)
    let clearedProject = TimelineCore.clearingRange(ranged)
    check("V-18 project: clearingRange removes both",
          clearedProject.rangeStart == nil && clearedProject.rangeEnd == nil)

    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    let plainData = try? encoder.encode(base)
    let plainObject = plainData.flatMap {
        try? JSONSerialization.jsonObject(with: $0) as? [String: Any]
    } ?? nil
    check("V-18 encode: nil range omits keys (old project shape)",
          plainObject != nil
            && plainObject?["rangeStart"] == nil
            && plainObject?["rangeEnd"] == nil)
    let rangedData = try? encoder.encode(ranged)
    let decodedRanged = rangedData.flatMap {
        try? JSONDecoder().decode(TimelineCore.Project.self, from: $0)
    }
    check("V-18 roundtrip: range fields survive encode/decode",
          decodedRanged?.rangeStart == 0.5 && decodedRanged?.rangeEnd == 1.75
            && decodedRanged == ranged)

    // 旧工程 JSON 没有 range 键（手工构造最简必需字段）仍可解码。
    let legacyJSON = """
    {"title":"legacy","markers":[],"tracks":[],"rangeStart":null}
    """.data(using: .utf8)!
    let decodedLegacyNull = try? JSONDecoder().decode(TimelineCore.Project.self, from: legacyJSON)
    check("V-18 decode: legacy JSON missing/null range decodes nil",
          decodedLegacyNull != nil
            && decodedLegacyNull?.rangeStart == nil
            && decodedLegacyNull?.rangeEnd == nil
            && TimelineCore.projectRange(decodedLegacyNull!) == nil)
    var invalidProject = base
    invalidProject.rangeStart = 5
    invalidProject.rangeEnd = 2
    check("V-18 project: invalid stored range treated as no range (full export)",
          TimelineCore.projectRange(invalidProject) == nil)
    var pendingProject = base
    pendingProject.rangeStart = 1
    check("V-18 project: pending single marker not effective",
          TimelineCore.projectRange(pendingProject) == nil)

    // 编码往返后无效 range 仍保留原值（不静默丢失/改写旧工程数据）。
    let invalidData = try? encoder.encode(invalidProject)
    let decodedInvalid = invalidData.flatMap {
        try? JSONDecoder().decode(TimelineCore.Project.self, from: $0)
    }
    check("V-18 roundtrip: invalid stored range preserved raw, effective nil",
          decodedInvalid?.rangeStart == 5 && decodedInvalid?.rangeEnd == 2
            && TimelineCore.projectRange(decodedInvalid!) == nil)
}
