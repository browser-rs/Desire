import Foundation

/// v0.9.45 I-16：分层崩溃草稿的纯逻辑断言（envelope/版本/manifest 资产清单/
/// canonical hash/校验/旧 FNV 键/上限/路径安全/回退选择/宽松解码）。
/// Integration: call `testV0945ImageLayeredDraft()` from `tests/main.swift` and add
/// `ImageEditorDraftCore.swift` + this file to `tests/run.sh` SOURCES.
func testV0945ImageLayeredDraft() {
    typealias Core = ImageEditorDraftCore
    typealias Envelope = Core.Envelope
    typealias LayerAsset = Core.LayerAsset

    let now = Date(timeIntervalSince1970: 1_730_000_000.25)
    let baseID = UUID(uuidString: "11111111-1111-4111-8111-111111111111")!
    let textID = UUID(uuidString: "22222222-2222-4222-8222-222222222222")!
    let shapeID = UUID(uuidString: "33333333-3333-4333-8333-333333333333")!
    let adjustID = UUID(uuidString: "44444444-4444-4444-8444-444444444444")!
    let groupID = UUID(uuidString: "55555555-5555-4555-8555-555555555555")!

    var base = ImageEditorProjectManifest.LayerRecord(id: baseID, name: "Background")
    base.hasBitmap = true
    base.hasMask = true
    base.maskInverted = true
    base.offsetX = 3
    base.opacity = 0.8
    base.blend = "multiply"
    base.filter = "mono"
    base.proFilters = [
        ImageProFilter(kind: .gaussianBlur, radius: 4),
        ImageProFilter(kind: .pixelate, radius: 6, enabled: false),
    ]
    var baseStyle = ImageLayerStyle()
    baseStyle.shadowEnabled = true
    baseStyle.shadowRadius = 7
    base.style = baseStyle
    base.groupID = groupID

    var text = ImageEditorProjectManifest.LayerRecord(id: textID, name: "Headline")
    text.hasBitmap = true
    var textSpec = ImageTextSpec(text: "Crash Draft", anchorX: 12, anchorY: 30)
    textSpec.fontName = "Avenir-Bold"
    textSpec.weight = "bold"
    textSpec.fontSize = 22
    textSpec.colorHex = "#FFCC00"
    textSpec.strokeWidth = 1.5
    textSpec.inkBoxX = 12
    textSpec.inkBoxY = 18
    textSpec.inkBoxW = 90
    textSpec.inkBoxH = 26
    text.textSpec = textSpec

    var shape = ImageEditorProjectManifest.LayerRecord(id: shapeID, name: "Accent")
    shape.hasBitmap = true
    shape.shapeSpec = ImageShapeSpec(
        kind: "rectangle", fromX: 5, fromY: 6, toX: 40, toY: 28,
        strokeHex: "#00FF00", fillHex: "#112233", lineWidth: 2,
        cornerRadius: 3, dashed: true)
    shape.vectorMask = VectorMaskCore.Mask(
        points: [CGPoint(x: 0.1, y: 0.1), CGPoint(x: 0.9, y: 0.2),
                 CGPoint(x: 0.5, y: 0.9)],
        feather: 2, inverted: false)
    shape.clipsToLayerBelow = true

    var adjustment = ImageEditorProjectManifest.LayerRecord(id: adjustID, name: "Warm")
    adjustment.hasBitmap = false
    adjustment.isAdjustment = true
    adjustment.hasMask = true
    var params = ImageAdjustParams()
    params.exposure = -0.5
    params.temperature = 20
    adjustment.adjust = params

    let manifest = ImageEditorProjectManifest(
        canvasWidth: 120, canvasHeight: 80,
        cropX: 4, cropY: 5, cropWidth: 100, cropHeight: 64,
        workingSpace: "displayP3", bitDepth: 16, sourceProfileName: "Display P3",
        activeLayerID: textID,
        layers: [base, text, shape, adjustment],
        groups: [ImageEditorProjectManifest.GroupRecord(
            id: groupID, name: "Group", collapsed: true, visible: true)])

    let bitmapAssets = [
        LayerAsset.bitmap(layerID: baseID, bytes: 101, sha256: Core.sha256Hex("b-base")),
        LayerAsset.bitmap(layerID: textID, bytes: 102, sha256: Core.sha256Hex("b-text")),
        LayerAsset.bitmap(layerID: shapeID, bytes: 103, sha256: Core.sha256Hex("b-shape")),
    ]
    let maskAssets = [
        LayerAsset.mask(layerID: baseID, bytes: 201, sha256: Core.sha256Hex("m-base")),
        LayerAsset.mask(layerID: adjustID, bytes: 202, sha256: Core.sha256Hex("m-adjust")),
    ]
    let rawEnvelope = Envelope(
        version: 1, sourceKey: "/tmp/draft-demo.png", savedAt: now,
        manifest: manifest, bitmaps: bitmapAssets, masks: maskAssets,
        contentHash: nil)

    // MARK: 常量与旧 FNV-1a 键

    check("I-16 常量：version=1 / 120 层 / 沿用工程字节上限",
          Core.currentVersion == 1 && Core.maxLayers == 120
            && Core.maxDraftBytes == LayerSourceCore.maxProjectBytes
            && Core.maxFileBytes == LayerSourceCore.maxObjectBytes)
    eq("I-16 旧 FNV 键：untitled 与原算法一致",
       Core.draftHash(for: "untitled"), "d5ef9b0ff12fbe82")
    eq("I-16 旧 FNV 键：文件路径与原算法一致",
       Core.draftHash(for: "/tmp/demo.png"), "ec30d75759c17384")
    let sessionKey = "untitled-11111111-1111-4111-8111-111111111111"
    eq("I-16 旧 FNV 键：未命名会话 id 键稳定",
       Core.draftHash(for: sessionKey), "ad05651b75628a6b")
    var manualHash: UInt64 = 1469598103934665603
    for byte in sessionKey.utf8 {
        manualHash ^= UInt64(byte)
        manualHash = manualHash &* 1099511628211
    }
    eq("I-16 旧 FNV 键：独立实现交叉验证",
       Core.draftHash(for: sessionKey), String(format: "%016llx", manualHash))
    eq("I-16 旧像素文件名", Core.legacyFileName(for: sessionKey),
       "ad05651b75628a6b.png")
    eq("I-16 结构化目录名", Core.structuredDirectoryName(for: sessionKey),
       "ad05651b75628a6b.draft")
    check("I-16 不同文档键互不相同",
          Core.draftHash(for: "/tmp/a.png") != Core.draftHash(for: "/tmp/b.png")
            && Core.draftHash(for: "untitled-\(baseID.uuidString)")
                != Core.draftHash(for: "untitled-\(textID.uuidString)"))

    // MARK: 路径安全

    eq("I-16 位图路径固定由 Core 生成",
       Core.layerFileName(for: baseID), "layers/\(baseID.uuidString).png")
    eq("I-16 蒙版路径固定由 Core 生成",
       Core.maskFileName(for: baseID), "masks/\(baseID.uuidString).png")
    check("I-16 安全相对路径接受规范资产路径",
          Core.isSafeRelativePath(Core.layerFileName(for: baseID))
            && Core.isSafeRelativePath(Core.maskFileName(for: baseID))
            && Core.isSafeRelativePath("layers/plain.png"))
    let unsafePaths = [
        "", "/tmp/x.png", "../x.png", "layers/../x.png", "layers/x/../../y.png",
        "layers\\x.png", "layers//x.png", "layers/./x.png", "layers/x/",
        "layers/\0x.png",
    ]
    check("I-16 路径安全拒绝绝对/穿越/反斜杠/空组件/NUL",
          unsafePaths.allSatisfy { !Core.isSafeRelativePath($0) })

    // MARK: hash / 往返

    let sealed = (try? Core.seal(rawEnvelope)) ?? rawEnvelope
    check("I-16 seal 写入 64 位内容哈希且不改原 envelope",
          Core.isValidSHA256(sealed.contentHash ?? "")
            && rawEnvelope.contentHash == nil)
    check("I-16 canonical hash 确定性",
          (try? Core.canonicalHash(for: rawEnvelope)) == sealed.contentHash
            && (try? Core.canonicalHash(for: sealed)) == sealed.contentHash)
    if let data = try? Core.encodeEnvelope(sealed),
       let decoded = try? Core.decodeEnvelope(data) {
        check("I-16 envelope JSON 往返相等", decoded == sealed)
        check("I-16 往返保留 crop/工作组/来源配置",
              decoded.manifest.canvasWidth == 120
                && decoded.manifest.canvasHeight == 80
                && decoded.manifest.cropRect
                    == CGRect(x: 4, y: 5, width: 100, height: 64)
                && decoded.manifest.workingSpace == "displayP3"
                && decoded.manifest.bitDepth == 16
                && decoded.manifest.sourceProfileName == "Display P3")
        check("I-16 往返保留图层文字/形状/调整/滤镜/蒙版规格",
              decoded.manifest.layers[0].filter == "mono"
                && decoded.manifest.layers[0].proFilters?.count == 2
                && decoded.manifest.layers[0].hasMask
                && decoded.manifest.layers[0].maskInverted
                && decoded.manifest.layers[0].style?.shadowEnabled == true
                && decoded.manifest.layers[0].groupID == groupID
                && decoded.manifest.layers[1].textSpec?.text == "Crash Draft"
                && decoded.manifest.layers[1].textSpec?.fontName == "Avenir-Bold"
                && decoded.manifest.layers[1].textSpec?.strokeWidth == 1.5
                && decoded.manifest.layers[2].shapeSpec?.kind == "rectangle"
                && decoded.manifest.layers[2].shapeSpec?.fillHex == "#112233"
                && decoded.manifest.layers[2].vectorMask?.points.count == 3
                && decoded.manifest.layers[2].vectorMask?.feather == 2
                && decoded.manifest.layers[2].clipsToLayerBelow == true
                && decoded.manifest.layers[3].isAdjustment
                && decoded.manifest.layers[3].adjust?.exposure == -0.5
                && decoded.manifest.layers[3].adjust?.temperature == 20
                && decoded.manifest.groups.first?.collapsed == true)
        check("I-16 往返保留 bitmaps/masks 清单与 contentHash",
              decoded.bitmaps == bitmapAssets && decoded.masks == maskAssets
                && decoded.contentHash == sealed.contentHash
                && decoded.savedAt.timeIntervalSince1970 == now.timeIntervalSince1970)
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            check("I-16 draft.json 字段齐全且位图不入 JSON",
                  obj["version"] as? Int == 1
                    && obj["sourceKey"] as? String == "/tmp/draft-demo.png"
                    && obj["contentHash"] as? String == sealed.contentHash
                    && obj["manifest"] is [String: Any]
                    && (obj["bitmaps"] as? [[String: Any]])?.count == 3
                    && (obj["masks"] as? [[String: Any]])?.count == 2
                    && (obj["bitmaps"] as? [[String: Any]])?.first?["fileName"] as? String
                        == Core.layerFileName(for: baseID)
                    && obj["image"] == nil && obj["bitmapData"] == nil)
        } else {
            check("I-16 draft.json 字段齐全且位图不入 JSON", false)
        }
    } else {
        check("I-16 envelope JSON 往返相等", false)
        check("I-16 往返保留 crop/工作组/来源配置", false)
        check("I-16 往返保留图层文字/形状/调整/滤镜/蒙版规格", false)
        check("I-16 往返保留 bitmaps/masks 清单与 contentHash", false)
        check("I-16 draft.json 字段齐全且位图不入 JSON", false)
    }

    // MARK: 校验

    check("I-16 有效 envelope 通过校验",
          Core.validate(sealed, manifestBytes: 100,
                        expectedSourceKey: "/tmp/draft-demo.png") == nil)
    eq("I-16 期望 sourceKey 不匹配 → draft-invalid",
       Core.validate(sealed, expectedSourceKey: "/tmp/other.png"), .draftInvalid)
    var nilHash = sealed
    nilHash.contentHash = nil
    check("I-16 contentHash 可空（结构有效即可通过）",
          Core.validate(nilHash) == nil)
    var badHash = sealed
    badHash.contentHash = String(repeating: "0", count: 64)
    eq("I-16 contentHash 不匹配 → draft-invalid",
       Core.validate(badHash), .draftInvalid)
    var version2 = sealed
    version2.version = 2
    eq("I-16 version=2 → draft-invalid", Core.validate(version2), .draftInvalid)
    var version0 = sealed
    version0.version = 0
    eq("I-16 version=0 → draft-invalid", Core.validate(version0), .draftInvalid)
    var emptyKey = sealed
    emptyKey.sourceKey = ""
    eq("I-16 空 sourceKey → draft-invalid", Core.validate(emptyKey), .draftInvalid)
    var longKey = nilHash
    longKey.sourceKey = String(repeating: "a", count: Core.maxSourceKeyLength)
    check("I-16 sourceKey 长度=4096 可接受",
          Core.validate(longKey) == nil)
    longKey.sourceKey = String(repeating: "a", count: Core.maxSourceKeyLength + 1)
    eq("I-16 sourceKey 超长 → draft-invalid",
       Core.validate(longKey), .draftInvalid)
    longKey.sourceKey = "ab"
    eq("I-16 sourceKey 多字节长度按 UTF-8 字节拒超限",
       Core.validate({ var copy = nilHash; copy.sourceKey = String(repeating: "é", count: 2049); return copy }()),
       .draftInvalid)

    // 哈希对输入敏感
    var changedDate = rawEnvelope
    changedDate.savedAt = now.addingTimeInterval(1)
    check("I-16 savedAt 变化改变 canonical hash",
          (try? Core.canonicalHash(for: changedDate)) != sealed.contentHash)
    var changedManifest = rawEnvelope
    changedManifest.manifest.layers[0].name = "Renamed"
    check("I-16 manifest 变化改变 canonical hash",
          (try? Core.canonicalHash(for: changedManifest)) != sealed.contentHash)
    var changedAsset = rawEnvelope
    changedAsset.bitmaps[0].sha256 = Core.sha256Hex("other")
    check("I-16 资产哈希变化改变 canonical hash",
          (try? Core.canonicalHash(for: changedAsset)) != sealed.contentHash)

    // MARK: manifest 规则复用与层上限

    var noLayers = manifest
    noLayers.layers = []
    eq("I-16 空图层 manifest → draft-invalid",
       Core.validate(Envelope(sourceKey: "k", manifest: noLayers)), .draftInvalid)
    var dupManifest = manifest
    dupManifest.layers.append(base)
    eq("I-16 重复 layerID → draft-invalid",
       Core.validate(Envelope(sourceKey: "k", manifest: dupManifest)), .draftInvalid)
    var badActive = manifest
    badActive.activeLayerID = UUID()
    eq("I-16 activeLayerID 不在图层中 → draft-invalid",
       Core.validate(Envelope(sourceKey: "k", manifest: badActive)), .draftInvalid)
    let manyLayers = (0..<(Core.maxLayers + 1)).map { index in
        var layer = ImageEditorProjectManifest.LayerRecord(
            id: UUID(), name: "Layer \(index)")
        layer.hasBitmap = false
        layer.isAdjustment = true
        return layer
    }
    let tooManyManifest = ImageEditorProjectManifest(
        canvasWidth: 10, canvasHeight: 10,
        activeLayerID: manyLayers[0].id, layers: manyLayers, groups: [])
    eq("I-16 超过 120 层 → draft-too-large",
       Core.validate(Envelope(sourceKey: "k", manifest: tooManyManifest)),
       .draftTooLarge)

    // MARK: 资产清单一致性

    var missingBitmap = sealed
    missingBitmap.bitmaps.removeLast()
    eq("I-16 缺 hasBitmap 资产 → draft-invalid",
       Core.validate(missingBitmap), .draftInvalid)
    var extraBitmap = sealed
    extraBitmap.bitmaps.append(
        LayerAsset.bitmap(layerID: UUID(), bytes: 10, sha256: Core.sha256Hex("extra")))
    eq("I-16 多余 bitmap 资产 → draft-invalid",
       Core.validate(extraBitmap), .draftInvalid)
    var duplicateBitmap = sealed
    duplicateBitmap.bitmaps.append(duplicateBitmap.bitmaps[0])
    eq("I-16 重复 bitmap 资产 → draft-invalid",
       Core.validate(duplicateBitmap), .draftInvalid)
    var missingMask = sealed
    missingMask.masks.removeLast()
    eq("I-16 缺 hasMask 资产 → draft-invalid",
       Core.validate(missingMask), .draftInvalid)
    var extraMask = sealed
    extraMask.masks.append(
        LayerAsset.mask(layerID: textID, bytes: 10, sha256: Core.sha256Hex("extra")))
    eq("I-16 多余 mask 资产 → draft-invalid",
       Core.validate(extraMask), .draftInvalid)
    var bitmapForAdjustment = sealed
    bitmapForAdjustment.bitmaps.append(
        LayerAsset.bitmap(layerID: adjustID, bytes: 10, sha256: Core.sha256Hex("adj")))
    eq("I-16 调整层不应有位图资产 → draft-invalid",
       Core.validate(bitmapForAdjustment), .draftInvalid)
    var adjustmentWithBitmap = nilHash
    adjustmentWithBitmap.manifest.layers[3].hasBitmap = true
    eq("I-16 isAdjustment+hasBitmap → draft-invalid",
       Core.validate(adjustmentWithBitmap), .draftInvalid)

    // 资产路径校验（全部保持 hash 可空，先触发路径失败）
    var pathEscape = nilHash
    pathEscape.bitmaps[0].fileName = "../\(baseID.uuidString).png"
    eq("I-16 资产路径 .. 逃逸 → draft-invalid",
       Core.validate(pathEscape), .draftInvalid)
    var pathAbsolute = nilHash
    pathAbsolute.bitmaps[0].fileName = "/tmp/\(baseID.uuidString).png"
    eq("I-16 资产绝对路径 → draft-invalid",
       Core.validate(pathAbsolute), .draftInvalid)
    var pathBackslash = nilHash
    pathBackslash.bitmaps[0].fileName = "layers\\\(baseID.uuidString).png"
    eq("I-16 资产反斜杠路径 → draft-invalid",
       Core.validate(pathBackslash), .draftInvalid)
    var pathWrongDir = nilHash
    pathWrongDir.bitmaps[0].fileName = Core.maskFileName(for: baseID)
    eq("I-16 bitmap 误用 masks 路径 → draft-invalid",
       Core.validate(pathWrongDir), .draftInvalid)
    var pathWrongName = nilHash
    pathWrongName.bitmaps[0].fileName = "layers/not-\(baseID.uuidString).png"
    eq("I-16 资产文件名非规范 uuid → draft-invalid",
       Core.validate(pathWrongName), .draftInvalid)
    var maskWrongDir = nilHash
    maskWrongDir.masks[0].fileName = Core.layerFileName(for: baseID)
    eq("I-16 mask 误用 layers 路径 → draft-invalid",
       Core.validate(maskWrongDir), .draftInvalid)

    // 字节/哈希上限
    var zeroBytes = nilHash
    zeroBytes.bitmaps[0].bytes = 0
    eq("I-16 资产 0 字节 → draft-invalid",
       Core.validate(zeroBytes), .draftInvalid)
    var hugeFile = nilHash
    hugeFile.bitmaps[0].bytes = Core.maxFileBytes + 1
    eq("I-16 单文件超限 → draft-too-large",
       Core.validate(hugeFile), .draftTooLarge)
    var badSHA = nilHash
    badSHA.bitmaps[0].sha256 = "not-a-sha"
    eq("I-16 非法 sha256 → draft-invalid",
       Core.validate(badSHA), .draftInvalid)
    var badSHAHex = nilHash
    badSHAHex.bitmaps[0].sha256 = String(repeating: "z", count: 64)
    eq("I-16 非 hex sha256 → draft-invalid",
       Core.validate(badSHAHex), .draftInvalid)
    check("I-16 isValidSHA256 接受 64 位 hex 拒绝短串",
          Core.isValidSHA256(String(repeating: "a", count: 64))
            && !Core.isValidSHA256(String(repeating: "a", count: 63))
            && !Core.isValidSHA256(String(repeating: "A", count: 63) + "!"))
    check("I-16 manifestBytes 挤爆总字节上限 → draft-too-large",
          Core.validate(sealed, manifestBytes: Core.maxDraftBytes) == .draftTooLarge)
    let wideLayers = (0..<11).map { index -> ImageEditorProjectManifest.LayerRecord in
        var layer = ImageEditorProjectManifest.LayerRecord(
            id: UUID(), name: "Wide \(index)")
        layer.hasBitmap = true
        return layer
    }
    let wideManifest = ImageEditorProjectManifest(
        canvasWidth: 10, canvasHeight: 10,
        activeLayerID: wideLayers[0].id, layers: wideLayers, groups: [])
    let wideAssets = wideLayers.map {
        LayerAsset.bitmap(layerID: $0.id, bytes: Core.maxFileBytes,
                          sha256: Core.sha256Hex($0.id.uuidString))
    }
    eq("I-16 多文件合计超总上限 → draft-too-large",
       Core.validate(Envelope(sourceKey: "wide", manifest: wideManifest,
                              bitmaps: wideAssets)),
       .draftTooLarge)

    // 派生辅助与回退选择
    eq("I-16 totalAssetBytes 汇总位图+蒙版",
       Core.totalAssetBytes(sealed),
       bitmapAssets.reduce(0) { $0 + $1.bytes }
        + maskAssets.reduce(0) { $0 + $1.bytes })
    check("I-16 bitmapIDs/maskIDs 与 hasBitmap/hasMask 对齐",
          Core.bitmapIDs(for: manifest) == [baseID, textID, shapeID]
            && Core.maskIDs(for: manifest) == [baseID, adjustID])
    let chosenStructured = Core.preferStructuredIfValid(
        structuredValid: true, legacyExists: true)
    check("I-16 回退选择：有效结构化优先",
          chosenStructured.kind == .structured && chosenStructured.code == nil)
    let chosenLegacy = Core.preferStructuredIfValid(
        structuredValid: false, legacyExists: true)
    check("I-16 回退选择：坏结构化 + 旧像素 → pixel + fallback 码",
          chosenLegacy.kind == .pixel
            && chosenLegacy.code == Core.Failure.draftFallbackPixel.rawValue)
    let chosenNone = Core.preferStructuredIfValid(
        structuredValid: false, legacyExists: false)
    check("I-16 回退选择：两者皆无 → none",
          chosenNone.kind == .none && chosenNone.code == nil)
    let chosenStructuredOnly = Core.preferStructuredIfValid(
        structuredValid: true, legacyExists: false)
    check("I-16 回退选择：仅结构化 → structured",
          chosenStructuredOnly.kind == .structured)

    // 错误码固定
    eq("I-16 错误码固定",
       [Core.Failure.draftInvalid.rawValue, Core.Failure.draftTooLarge.rawValue,
        Core.Failure.draftFallbackPixel.rawValue,
        Core.Failure.draftWriteFailed.rawValue],
       ["draft-invalid", "draft-too-large", "draft-fallback-pixel",
        "draft-write-failed"])
    check("I-16 错误码均有可读消息",
          [Core.Failure.draftInvalid, Core.Failure.draftTooLarge,
           Core.Failure.draftFallbackPixel, Core.Failure.draftWriteFailed]
            .allSatisfy { !$0.message.isEmpty })

    // MARK: 宽松解码（可选字段默认；坏 JSON 拒绝）

    if let data = try? JSONEncoder().encode(sealed),
       var object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
        object.removeValue(forKey: "bitmaps")
        object.removeValue(forKey: "masks")
        object.removeValue(forKey: "contentHash")
        object.removeValue(forKey: "savedAt")
        if let stripped = try? JSONSerialization.data(withJSONObject: object),
           let decoded = try? Core.decodeEnvelope(stripped) {
            check("I-16 缺可选键解码默认：bitmaps/masks 空、contentHash nil、savedAt epoch",
                  decoded.bitmaps.isEmpty && decoded.masks.isEmpty
                    && decoded.contentHash == nil
                    && decoded.savedAt.timeIntervalSince1970 == 0
                    && decoded.version == 1
                    && decoded.sourceKey == "/tmp/draft-demo.png")
        } else {
            check("I-16 缺可选键解码默认：bitmaps/masks 空、contentHash nil、savedAt epoch",
                  false)
        }
        object.removeValue(forKey: "version")
        if let noVersion = try? JSONSerialization.data(withJSONObject: object),
           let decoded = try? Core.decodeEnvelope(noVersion) {
            check("I-16 缺 version 解码为 0 并被 validate 拒绝",
                  decoded.version == 0 && Core.validate(decoded) == .draftInvalid)
        } else {
            check("I-16 缺 version 解码为 0 并被 validate 拒绝", false)
        }
    } else {
        check("I-16 缺可选键解码默认：bitmaps/masks 空、contentHash nil、savedAt epoch",
              false)
        check("I-16 缺 version 解码为 0 并被 validate 拒绝", false)
    }
    check("I-16 坏 JSON 解码失败",
          (try? Core.decodeEnvelope(Data("not json".utf8))) == nil)
    check("I-16 缺 manifest 解码失败",
          (try? Core.decodeEnvelope(Data(#"{"version":1,"sourceKey":"k"}"#.utf8))) == nil)
}
