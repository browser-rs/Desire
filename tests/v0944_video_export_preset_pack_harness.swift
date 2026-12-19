import Foundation

private typealias V16Core = VideoExportPresetPackageCore

/// V-16 导出预设包 harness：schema/校验/范围/重名/冲突三策略/内置保护/rename 长度/
/// manifest/verify 篡改/缺文件/额外文件。纯 Foundation（Core + VideoExportPreset）。
func testV0944VideoExportPresetPack() {
    let now = Date(timeIntervalSince1970: 0)

    func preset(_ name: String, codec: String = "h264", height: Int = 1080,
                frameRate: Int = 0, video: Int = 8000, audio: Int = 128)
        -> V16Core.PackPreset {
        V16Core.PackPreset(name: name, codec: codec, height: height, frameRate: frameRate,
                           videoBitrateKbps: video, audioBitrateKbps: audio)
    }

    func expectFailure<T>(_ name: String, _ result: Result<T, V16Core.Failure>,
                          _ expected: V16Core.Failure) {
        switch result {
        case .failure(let failure):
            eq(name, failure, expected)
        case .success:
            check(name, false, "unexpected success")
        }
    }

    // ---- 常量 / 目录名 ----
    eq("V-16 包 schema", V16Core.schema, "desire-video-export-presets/1")
    eq("V-16 manifest schema", V16Core.manifestSchema,
       "desire-video-export-presets-pack/1")
    eq("V-16 包目录名 UTC", V16Core.packageDirectoryName(now: now),
       "VideoPresetPack-19700101-000000Z")
    check("V-16 内置名保留（大小写不敏感）",
          V16Core.isBuiltinName("h.264 1080p")
            && V16Core.isBuiltinName("Audio Only")
            && !V16Core.isBuiltinName("My Phone 4K"))

    // ---- 校验：合法边界 / 范围 / 重名 / 字段 ----
    let valid: [V16Core.PackPreset] = [
        preset("  Alpha  "),
        preset("ProRes Alpha", codec: "prores4444", height: 0, frameRate: 60,
               video: 0, audio: 512),
        preset("Boundary Low", codec: "hevc", height: 144, frameRate: 0,
               video: 500, audio: 32),
        preset("Boundary High", codec: "audio", height: 8192, frameRate: 120,
               video: 200_000, audio: 512),
    ]
    if case .success(let normalized) = V16Core.validatedPresets(valid) {
        check("V-16 校验：边界值通过且名称 trim 标记 normalized",
              normalized.count == 4
                && normalized[0].name == "Alpha" && normalized[0].normalized
                && !normalized[1].normalized && normalized[1].codec == .prores4444
                && normalized[2].height == 144 && normalized[2].videoBitrateKbps == 500
                && normalized[3].audioBitrateKbps == 512 && normalized[3].frameRate == 120)
    } else {
        check("V-16 校验：边界值通过且名称 trim 标记 normalized", false)
    }
    expectFailure("V-16 校验：空 presets invalid-pack", V16Core.validatedPresets([]),
                  .invalidPack)
    let many = (0..<101).map { preset("P\($0)") }
    expectFailure("V-16 校验：101 条 too-many-presets",
                  V16Core.validatedPresets(many), .tooManyPresets)
    expectFailure("V-16 校验：大小写不敏感重名 duplicate-name",
                  V16Core.validatedPresets([preset("Same"), preset("same")]),
                  .duplicateName)
    expectFailure("V-16 校验：未知 codec invalid-codec",
                  V16Core.validatedPresets([preset("Bad Codec", codec: "av1")]),
                  .invalidCodec)
    expectFailure("V-16 校验：height -1 invalid-range",
                  V16Core.validatedPresets([preset("H1", height: -1)]), .invalidRange)
    expectFailure("V-16 校验：height 9000 invalid-range",
                  V16Core.validatedPresets([preset("H2", height: 9000)]), .invalidRange)
    expectFailure("V-16 校验：height 143 invalid-range",
                  V16Core.validatedPresets([preset("H3", height: 143)]), .invalidRange)
    expectFailure("V-16 校验：frameRate 121 invalid-range",
                  V16Core.validatedPresets([preset("F1", frameRate: 121)]), .invalidRange)
    expectFailure("V-16 校验：audioBitrate 31 invalid-range",
                  V16Core.validatedPresets([preset("A1", audio: 31)]), .invalidRange)
    expectFailure("V-16 校验：audioBitrate 513 invalid-range",
                  V16Core.validatedPresets([preset("A2", audio: 513)]), .invalidRange)
    expectFailure("V-16 校验：videoBitrate 499 invalid-range",
                  V16Core.validatedPresets([preset("B1", video: 499)]), .invalidRange)
    expectFailure("V-16 校验：videoBitrate 200001 invalid-range",
                  V16Core.validatedPresets([preset("B2", video: 200_001)]), .invalidRange)
    expectFailure("V-16 校验：ProRes 4444 非 0 码率 invalid-range",
                  V16Core.validatedPresets([preset("P4444", codec: "prores4444",
                                                   height: 0, video: 8000)]),
                  .invalidRange)
    expectFailure("V-16 校验：名称超 60 invalid-preset",
                  V16Core.validatedPresets([preset(String(repeating: "x", count: 61))]),
                  .invalidPreset)
    expectFailure("V-16 校验：空/空白名称 invalid-preset",
                  V16Core.validatedPresets([preset("   ")]), .invalidPreset)
    expectFailure("V-16 校验：名称含控制字符 invalid-preset",
                  V16Core.validatedPresets([preset("Line\nBreak")]), .invalidPreset)
    // 恰好 100 条合法。
    let hundred = (0..<100).map { preset("Count \($0)") }
    if case .success(let hundredOut) = V16Core.validatedPresets(hundred) {
        check("V-16 校验：100 条上限通过", hundredOut.count == 100)
    } else {
        check("V-16 校验：100 条上限通过", false)
    }

    // ---- Pack 编解码 ----
    let rawPresets: [V16Core.PackPreset] = [
        preset("One"),
        preset("Two", codec: "hevc", height: 720, video: 6000),
    ]
    let packData: Data
    if let encoded = V16Core.encodePack(rawPresets, exportedAt: now) {
        packData = encoded
        let text = String(data: encoded, encoding: .utf8) ?? ""
        check("V-16 pack：schema 与字段白名单（无 id/路径）",
              text.contains("\"schema\"") && text.contains(V16Core.schema)
                && text.contains("\"presets\"")
                && text.contains("\"videoBitrateKbps\"")
                && !text.contains("\"id\"") && !text.contains("path")
                && !text.contains("UUID"))
        switch V16Core.decodeAndValidatePack(encoded) {
        case .success(let validated):
            check("V-16 pack：编解码往返与顺序",
                  validated.pack.presets.count == 2
                    && validated.normalized.map(\.name) == ["One", "Two"]
                    && validated.normalized[1].codec == .hevc
                    && validated.pack.schema == V16Core.schema)
        case .failure(let failure):
            check("V-16 pack：编解码往返与顺序", false, failure.rawValue)
        }
    } else {
        packData = Data()
        check("V-16 pack：编解码往返与顺序", false, "encode failed")
        check("V-16 pack：schema 与字段白名单（无 id/路径）", false)
    }
    if let text = String(data: packData, encoding: .utf8),
       let wrongSchema = text.replacingOccurrences(
           of: V16Core.schema, with: "desire-video-export-presets/99").data(using: .utf8) {
        expectFailure("V-16 pack：未知 schema unsupported-schema",
                      V16Core.decodePack(wrongSchema), .unsupportedSchema)
    } else {
        check("V-16 pack：未知 schema unsupported-schema", false)
    }
    expectFailure("V-16 pack：非 JSON invalid-pack",
                  V16Core.decodePack(Data("not json".utf8)), .invalidPack)
    var oversizePack = packData
    oversizePack.append(Data(repeating: 0x20, count: V16Core.maxPackBytes))
    expectFailure("V-16 pack：超过 1MB pack-too-large",
                  V16Core.decodePack(oversizePack), .packTooLarge)
    if let tooManyData = V16Core.encodePack(many, exportedAt: now) {
        expectFailure("V-16 pack：101 条 too-many-presets",
                      V16Core.decodePack(tooManyData), .tooManyPresets)
    } else {
        check("V-16 pack：101 条 too-many-presets", false)
    }

    // ---- Manifest / verify ----
    let sha = V16Core.sha256Hex(packData)
    let manifest = V16Core.Manifest(
        schema: V16Core.manifestSchema, createdAt: now,
        presetsFile: V16Core.presetsFileName, bytes: packData.count,
        sha256: sha, count: 2)
    let manifestData = V16Core.encodeManifest(manifest) ?? Data()
    if case .success(let decodedManifest) = V16Core.decodeManifest(manifestData) {
        check("V-16 manifest：编解码往返与字段",
              decodedManifest == manifest
                && decodedManifest.presetsFile == "presets.json"
                && decodedManifest.count == 2
                && decodedManifest.bytes == packData.count)
    } else {
        check("V-16 manifest：编解码往返与字段", false)
    }
    let goodVerify = V16Core.verify(
        manifestData: manifestData, presetsData: packData, extraFiles: [])
    check("V-16 verify：完整包通过",
          goodVerify.ok && goodVerify.warnings.isEmpty
            && goodVerify.count == 2 && goodVerify.bytes == packData.count
            && goodVerify.sha256 == sha
            && goodVerify.packSchema == V16Core.schema
            && goodVerify.manifestSchema == V16Core.manifestSchema)
    let extraVerify = V16Core.verify(
        manifestData: manifestData, presetsData: packData,
        extraFiles: ["notes.txt", ".DS_Store"])
    check("V-16 verify：额外文件只 warning",
          extraVerify.ok && extraVerify.warnings.count == 2
            && extraVerify.extraFiles == [".DS_Store", "notes.txt"])
    if let tamperedSame = String(data: packData, encoding: .utf8)?
        .replacingOccurrences(of: "\"One\"", with: "\"Tne\"")
        .data(using: .utf8) {
        let result = V16Core.verify(
            manifestData: manifestData, presetsData: tamperedSame, extraFiles: [])
        check("V-16 verify：同长度篡改 sha-mismatch",
              !result.ok && result.primaryError == .shaMismatch
                && !result.errors.contains(.bytesMismatch))
    } else {
        check("V-16 verify：同长度篡改 sha-mismatch", false)
    }
    let appended = packData + Data(" ".utf8)
    let appendedVerify = V16Core.verify(
        manifestData: manifestData, presetsData: appended, extraFiles: [])
    check("V-16 verify：追加字节 bytes-mismatch + sha-mismatch",
          appendedVerify.primaryError == .bytesMismatch
            && appendedVerify.errors.contains(.shaMismatch))
    let badCountManifest = V16Core.Manifest(
        schema: V16Core.manifestSchema, createdAt: now,
        presetsFile: V16Core.presetsFileName, bytes: packData.count,
        sha256: sha, count: 3)
    let countVerify = V16Core.verify(
        manifestData: V16Core.encodeManifest(badCountManifest),
        presetsData: packData, extraFiles: [])
    check("V-16 verify：count 不符 count-mismatch",
          !countVerify.ok && countVerify.primaryError == .countMismatch)
    check("V-16 verify：缺 presets missing-file",
          V16Core.verify(manifestData: manifestData, presetsData: nil, extraFiles: [])
            .primaryError == .missingFile)
    check("V-16 verify：缺 manifest missing-file",
          V16Core.verify(manifestData: nil, presetsData: packData, extraFiles: [])
            .primaryError == .missingFile)
    check("V-16 verify：坏 manifest invalid-manifest",
          V16Core.verify(manifestData: Data("{}".utf8), presetsData: packData,
                         extraFiles: []).primaryError == .invalidManifest)
    let badPathManifest = V16Core.Manifest(
        schema: V16Core.manifestSchema, createdAt: now,
        presetsFile: "../presets.json", bytes: packData.count, sha256: sha, count: 2)
    check("V-16 verify：manifest 非白名单文件名 invalid-manifest",
          V16Core.verify(manifestData: V16Core.encodeManifest(badPathManifest),
                         presetsData: packData, extraFiles: [])
            .primaryError == .invalidManifest)
    let badSchemaManifest = V16Core.Manifest(
        schema: "desire-video-export-presets-pack/9", createdAt: now,
        presetsFile: V16Core.presetsFileName, bytes: packData.count,
        sha256: sha, count: 2)
    check("V-16 verify：manifest schema 不支持 unsupported-schema",
          V16Core.verify(manifestData: V16Core.encodeManifest(badSchemaManifest),
                         presetsData: packData, extraFiles: [])
            .primaryError == .unsupportedSchema)
    check("V-16 verify：超限 presets pack-too-large",
          V16Core.verify(manifestData: manifestData, presetsData: nil,
                         extraFiles: [], presetsOversize: true)
            .primaryError == .packTooLarge)
    if let packText = String(data: packData, encoding: .utf8),
       let wrongSchemaData = packText.replacingOccurrences(
           of: V16Core.schema, with: "desire-video-export-presets/99").data(using: .utf8) {
        let matching = V16Core.Manifest(
            schema: V16Core.manifestSchema, createdAt: now,
            presetsFile: V16Core.presetsFileName, bytes: wrongSchemaData.count,
            sha256: V16Core.sha256Hex(wrongSchemaData), count: 2)
        check("V-16 verify：presets 未知 schema unsupported-schema",
              V16Core.verify(manifestData: V16Core.encodeManifest(matching),
                             presetsData: wrongSchemaData, extraFiles: [])
                .primaryError == .unsupportedSchema)
    } else {
        check("V-16 verify：presets 未知 schema unsupported-schema", false)
    }

    // ---- 冲突计划 / 应用 ----
    let existing = [
        VideoExportPreset(name: "User Preset", codec: .h264, height: 1080,
                          videoBitrateKbps: 8000, audioBitrateKbps: 128),
        VideoExportPreset(name: "H.264 1080p", codec: .h264, height: 1080,
                          videoBitrateKbps: 8000, audioBitrateKbps: 128),
    ]
    let incoming = [
        preset("H.264 1080p"),
        preset("New One", codec: "hevc", height: 720, video: 6000),
        preset("User Preset", height: 2160),
        preset("Another", codec: "audio", height: 0, video: 0),
    ]
    if case .success(let renamePlan) = V16Core.conflictPlan(
        existing: existing, incoming: incoming, policy: .rename) {
        check("V-16 冲突预览 rename：内置/用户分别改名、新项 add",
              renamePlan.items.count == 4
                && renamePlan.items[0].state == .builtin
                && renamePlan.items[0].action == .rename
                && renamePlan.items[0].finalName == "H.264 1080p 2"
                && renamePlan.items[1].state == .new
                && renamePlan.items[1].action == .add
                && renamePlan.items[2].state == .conflict
                && renamePlan.items[2].action == .rename
                && renamePlan.items[2].finalName == "User Preset 2"
                && renamePlan.items[3].action == .add
                && renamePlan.counts.add == 2 && renamePlan.counts.rename == 2
                && renamePlan.counts.conflicts == 2
                && renamePlan.counts.builtinConflicts == 1
                && !renamePlan.blocked && !renamePlan.requiresConfirm)
    } else {
        check("V-16 冲突预览 rename：内置/用户分别改名、新项 add", false)
    }
    if case .success(let renamePlan) = V16Core.conflictPlan(
        existing: existing, incoming: incoming, policy: .rename),
       case .success(let applied) = V16Core.applyPlan(
        existing: existing, plan: renamePlan, newID: { UUID() }) {
        check("V-16 applyPlan rename：保留现有顺序/id、追加改名与新增",
              applied.count == 6
                && applied[0].id == existing[0].id && applied[1].id == existing[1].id
                && applied[2].name == "H.264 1080p 2" && applied[2].height == 1080
                && applied[3].name == "New One" && applied[3].codec == .hevc
                && applied[4].name == "User Preset 2" && applied[4].height == 2160
                && applied[5].name == "Another" && applied[5].codec == .audio)
    } else {
        check("V-16 applyPlan rename：保留现有顺序/id、追加改名与新增", false)
    }
    if case .success(let skipPlan) = V16Core.conflictPlan(
        existing: existing, incoming: incoming, policy: .skip),
       case .success(let skipped) = V16Core.applyPlan(
        existing: existing, plan: skipPlan, newID: { UUID() }) {
        check("V-16 skip：冲突跳过只追加新预设",
              skipPlan.items[0].action == .skip && skipPlan.items[2].action == .skip
                && skipPlan.counts.skip == 2
                && skipped.count == 4 && skipped[0].id == existing[0].id
                && skipped[2].name == "New One" && skipped[3].name == "Another")
    } else {
        check("V-16 skip：冲突跳过只追加新预设", false)
    }
    if case .success(let replacePlan) = V16Core.conflictPlan(
        existing: existing, incoming: incoming, policy: .replace) {
        check("V-16 replace：内置 blocked、用户 replace 且需确认",
              replacePlan.blocked && replacePlan.requiresConfirm
                && replacePlan.counts.blocked == 1
                && replacePlan.counts.replace == 1
                && replacePlan.items[0].action == .blocked
                && replacePlan.items[2].action == .replace
                && replacePlan.items[2].finalName == "User Preset")
        expectFailure("V-16 applyPlan replace：内置同名拒绝 builtin-name-reserved",
                      V16Core.applyPlan(existing: existing, plan: replacePlan,
                                        newID: { UUID() }),
                      .builtinNameReserved)
    } else {
        check("V-16 replace：内置 blocked、用户 replace 且需确认", false)
    }
    if case .success(let userReplace) = V16Core.conflictPlan(
        existing: existing, incoming: [preset("User Preset", height: 2160)],
        policy: .replace),
       case .success(let replaced) = V16Core.applyPlan(
        existing: existing, plan: userReplace, newID: { UUID() }) {
        check("V-16 applyPlan replace：保留 existing id/name 并替换参数",
              replaced.count == existing.count
                && replaced[0].id == existing[0].id
                && replaced[0].name == "User Preset"
                && replaced[0].height == 2160
                && replaced[1] == existing[1])
    } else {
        check("V-16 applyPlan replace：保留 existing id/name 并替换参数", false)
    }
    let aExisting = [VideoExportPreset(
        name: "A", codec: .h264, height: 1080,
        videoBitrateKbps: 8000, audioBitrateKbps: 128)]
    if case .success(let avoidPlan) = V16Core.conflictPlan(
        existing: aExisting, incoming: [preset("A"), preset("A 2")], policy: .rename) {
        check("V-16 rename：避开 incoming 里即将新增的名称",
              avoidPlan.items[0].finalName == "A 3"
                && avoidPlan.items[1].action == .add
                && avoidPlan.items[1].finalName == "A 2")
    } else {
        check("V-16 rename：避开 incoming 里即将新增的名称", false)
    }
    let longBase = String(repeating: "x", count: 60)
    let longRenamed = V16Core.uniqueName(base: longBase, avoiding: [])
    check("V-16 rename：60 字符名截断后仍 ≤60 且不同",
          longRenamed.count <= 60 && longRenamed != longBase
            && longRenamed.hasSuffix(" 2"))
    check("V-16 rename：避让大小写不敏感已占用序号",
          V16Core.uniqueName(base: "Same", avoiding: ["same 2", "Same 3"])
            == "Same 4")
    expectFailure("V-16 冲突预览：非法 incoming 整包拒绝",
                  V16Core.conflictPlan(existing: existing,
                                       incoming: [preset("Bad", codec: "av1")],
                                       policy: .rename),
                  .invalidCodec)
    expectFailure("V-16 冲突预览：重名 incoming duplicate-name",
                  V16Core.conflictPlan(existing: existing,
                                       incoming: [preset("Dup"), preset("dup")],
                                       policy: .rename),
                  .duplicateName)
}
