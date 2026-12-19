import Foundation

/// v0.9.45 W-17：视频批量逐项 manifest 的纯逻辑断言（schema/路径/上限/状态迁移/摘要/校验）。
/// Integration: 在 `tests/main.swift` 调用 `testV0945VideoBatchManifest()`，
/// 并把 `VideoBatchManifestCore.swift` + 本文件加入 `tests/run.sh` SOURCES。
func testV0945VideoBatchManifest() {
    typealias Core = VideoBatchManifestCore

    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    let t1 = t0.addingTimeInterval(12)
    let folder = URL(fileURLWithPath: "/tmp/w17-source", isDirectory: true)

    func baseOptions(_ recursive: Bool = false) -> Core.Options {
        Core.Options(start: 1, end: 4, recursive: recursive, height: 720)
    }

    func makeManifest(_ items: [Core.Item], mode: Core.Mode = .trim,
                      options: Core.Options? = nil,
                      outputDirectoryName: String = "Trimmed",
                      concat: String? = nil) -> Core.Manifest {
        Core.Manifest(
            version: Core.currentVersion, mode: mode,
            options: options ?? baseOptions(),
            outputDirectoryName: outputDirectoryName, items: items,
            concatOutputRelativePath: concat,
            createdAt: t0, updatedAt: t0)
    }

    func decodeFailure(_ data: Data) -> Core.ValidationFailure? {
        if case .failure(let failure) = Core.decodeAndValidate(data) {
            return failure
        }
        return nil
    }

    // MARK: - 常量 / 枚举

    check("W-17 常量：version 1 / manifest.json / .bak / 5000 条 / 1MB",
          Core.currentVersion == 1
            && Core.manifestFileName == "manifest.json"
            && Core.backupFileName == "manifest.json.bak"
            && Core.maxItems == 5_000
            && Core.maxAttempts == 99
            && Core.maxManifestBytes == 1024 * 1024
            && Core.allowedOutputDirectoryNames == ["Audio", "Merged", "Trimmed"])
    eq("W-17 mode raw 值", Core.Mode.allCases.map(\.rawValue),
       ["trim", "audio", "concat"])
    eq("W-17 state raw 值", Core.ItemState.allCases.map(\.rawValue),
       ["pending", "done", "failed", "cancelled", "skipped"])
    eq("W-17 errorCode raw 值", Core.ErrorCode.allCases.map(\.rawValue),
       ["source-missing", "read-failed", "render-failed", "write-failed",
        "cancelled", "unknown"])
    eq("W-17 默认输出目录名",
       [Core.outputDirectoryName(for: .trim),
        Core.outputDirectoryName(for: .audio),
        Core.outputDirectoryName(for: .concat)],
       ["Trimmed", "Audio", "Merged"])
    check("W-17 concat 输出文件名",
          Core.concatOutputFileName(audioOnly: false) == "merged.mp4"
            && Core.concatOutputFileName(audioOnly: true) == "merged.m4a")

    // MARK: - 路径安全

    let validPaths = ["a.mp4", "sub/clip.mov", "a/b/c m4v.m4v", "file_01-trimmed.mp4"]
    let invalidPaths = ["", "/abs.mp4", "~/a.mp4", "../a.mp4", "a/../b.mp4",
                        "a/./b.mp4", "a\\b.mp4", "a//b.mp4", "a/", ".", "..",
                        "a/\0b.mp4"]
    check("W-17 相对路径：安全子路径允许、绝对/../反斜杠/空段拒绝",
          validPaths.allSatisfy { Core.isValidRelativePath($0) }
            && invalidPaths.allSatisfy { !Core.isValidRelativePath($0) })
    let inside = Core.resolveInside(folder, relative: "sub/clip.mov")
    check("W-17 resolveInside：合法相对路径落在 base 内，逃逸返回 nil",
          inside?.path == "/tmp/w17-source/sub/clip.mov"
            && Core.resolveInside(folder, relative: "../clip.mov") == nil
            && Core.resolveInside(folder, relative: "/tmp/clip.mov") == nil)
    let sourceFile = folder.appendingPathComponent("sub/clip.mov")
    eq("W-17 relativePath：目录内返回相对路径",
       Core.relativePath(of: sourceFile, in: folder), "sub/clip.mov")
    check("W-17 relativePath：目录外/非法路径返回 nil",
          Core.relativePath(of: URL(fileURLWithPath: "/tmp/other/clip.mov"),
                            in: folder) == nil)

    // MARK: - 构造 / 排序 / 编解码

    let files = [folder.appendingPathComponent("b.mp4"),
                 folder.appendingPathComponent("a.mp4"),
                 folder.appendingPathComponent("sub/clip.mov"),
                 URL(fileURLWithPath: "/tmp/outside/c.mp4")]
    let planned = Core.plannedItems(files: files, folder: folder)
    eq("W-17 plannedItems：目录内去重排序（相对路径）、目录外丢弃",
       planned.map(\.sourceRelativePath), ["a.mp4", "b.mp4", "sub/clip.mov"])
    check("W-17 plannedItems：初始 pending/attempts 0/无输出",
          planned.allSatisfy {
              $0.state == .pending && $0.attempts == 0
                && $0.outputRelativePath == nil && $0.errorCode == nil
                && $0.lastAttemptAt == nil
          })

    let nested = Core.Options(start: 0.5, end: 3.5, recursive: true, height: 1080)
    let manifest = Core.makeManifest(files: files, folder: folder, options: nested,
                                     mode: .trim, now: t0)
    check("W-17 makeManifest：schema 字段/时间/输出目录名",
          manifest.version == 1 && manifest.mode == .trim
            && manifest.options == nested
            && manifest.outputDirectoryName == "Trimmed"
            && manifest.items.count == 3
            && manifest.createdAt == t0 && manifest.updatedAt == t0
            && manifest.concatOutputRelativePath == nil)
    let manifestData = (try? Core.encode(manifest)) ?? Data()
    let manifestText = String(data: manifestData, encoding: .utf8) ?? ""
    check("W-17 encode：合法 manifest 可编码且不含绝对路径",
          !manifestData.isEmpty && !manifestText.contains("/tmp/w17-source")
            && !manifestText.contains("/tmp/outside")
            && manifestText.contains("sourceRelativePath")
            && manifestText.contains("clip.mov"))
    if case .success(let decoded) = Core.decodeAndValidate(manifestData) {
        eq("W-17 decode/validate：合法 manifest roundtrip 一致", decoded, manifest)
    } else {
        check("W-17 decode/validate：合法 manifest roundtrip 一致", false)
    }
    let audioManifest = Core.makeManifest(files: ["a.mp4"], options: baseOptions(),
                                          mode: .audio, now: t0)
    let concatManifest = Core.makeManifest(files: ["a.mp4"], options: baseOptions(),
                                           mode: .concat, now: t0)
    check("W-17 makeManifest：audio→Audio / concat→Merged",
          audioManifest.outputDirectoryName == "Audio"
            && concatManifest.outputDirectoryName == "Merged"
            && Core.validate(audioManifest) == nil
            && Core.validate(concatManifest) == nil)

    // 输出命名沿用旧版避让规则
    eq("W-17 outputFileName：trim 首项/冲突 -2/-3",
       [Core.outputFileName(sourceRelativePath: "clip.mp4", mode: .trim, counter: 1),
        Core.outputFileName(sourceRelativePath: "sub/clip.mp4", mode: .trim, counter: 2),
        Core.outputFileName(sourceRelativePath: "clip.mp4", mode: .trim, counter: 3)],
       ["clip-trimmed.mp4", "clip-trimmed-2.mp4", "clip-trimmed-3.mp4"])
    eq("W-17 outputFileName：audio 无 -trimmed 后缀且用 m4a",
       [Core.outputFileName(sourceRelativePath: "sub/clip.mov", mode: .audio, counter: 1),
        Core.outputFileName(sourceRelativePath: "clip.mov", mode: .audio, counter: 2)],
       ["clip.m4a", "clip-2.m4a"])

    // MARK: - 校验

    let validDone = Core.Item(sourceRelativePath: "a.mp4",
                              outputRelativePath: "a-trimmed.mp4",
                              state: .done, attempts: 1, lastAttemptAt: t0)
    let validFailed = Core.Item(sourceRelativePath: "b.mp4", state: .failed,
                                errorCode: .readFailed, attempts: 1, lastAttemptAt: t0)
    let valid = makeManifest([validDone, validFailed])
    check("W-17 validate：合法混合状态返回 nil", Core.validate(valid) == nil)
    check("W-17 validate：未知版本拒绝 invalid-version",
          Core.validate(makeManifest([validDone, validFailed]).with(version: 2)) == .invalidVersion)
    check("W-17 validate：非法输出目录名拒绝",
          Core.validate(makeManifest([], outputDirectoryName: "Elsewhere"))
            == .invalidOutputDirectory)
    check("W-17 validate：options start/end/height 范围与顺序",
          Core.validateOptions(Core.Options(start: -1, end: nil, recursive: false)) == .invalidOptions
            && Core.validateOptions(Core.Options(start: 4, end: 4, recursive: false)) == .invalidOptions
            && Core.validateOptions(Core.Options(start: nil, end: 0, recursive: false)) == .invalidOptions
            && Core.validateOptions(Core.Options(recursive: false, height: 0)) == .invalidOptions
            && Core.validateOptions(Core.Options(recursive: false, height: .nan)) == .invalidOptions
            && Core.validateOptions(Core.Options(start: .infinity, recursive: false)) == .invalidOptions
            && Core.validateOptions(Core.Options(start: 0, end: 1, recursive: true,
                                                 height: 8192)) == nil)

    var badPath = valid
    badPath.items[0].sourceRelativePath = "../escape.mp4"
    var badOutputPath = valid
    badOutputPath.items[0].outputRelativePath = "/abs/out.mp4"
    let badConcatOutput = makeManifest([validDone], mode: .concat,
                                       outputDirectoryName: "Merged",
                                       concat: "../merged.mp4")
    check("W-17 validate：源/输出/concat 输出路径逃逸拒绝 path-escape",
          Core.validate(badPath) == .pathEscape
            && Core.validate(badOutputPath) == .pathEscape
            && Core.validate(badConcatOutput) == .pathEscape)
    let nonConcatOutput = makeManifest([validDone], mode: .trim,
                                       outputDirectoryName: "Trimmed",
                                       concat: "merged.mp4")
    check("W-17 validate：非 concat 不得带 concatOutputRelativePath",
          Core.validate(nonConcatOutput) == .manifestInvalid)
    let validConcat = makeManifest([validDone], mode: .concat,
                                   outputDirectoryName: "Merged",
                                   concat: "merged.mp4")
    check("W-17 validate：concat 安全合并输出允许",
          Core.validate(validConcat) == nil)

    let dupID = Core.Item(id: validDone.id, sourceRelativePath: "c.mp4",
                          outputRelativePath: "c-trimmed.mp4", state: .done, attempts: 1)
    let dupOutput = Core.Item(sourceRelativePath: "c.mp4",
                              outputRelativePath: validDone.outputRelativePath,
                              state: .done, attempts: 1)
    var missingOutput = validDone
    missingOutput.outputRelativePath = nil
    var missingError = validFailed
    missingError.errorCode = nil
    var attemptsTooHigh = validDone
    attemptsTooHigh.attempts = 100
    var attemptsNegative = validFailed
    attemptsNegative.attempts = -1
    check("W-17 validate：重复 ID/重复输出/done 缺输出/失败缺错误码/attempts 越界",
          Core.validate(makeManifest([validDone, dupID])) == .duplicateID
            && Core.validate(makeManifest([validDone, dupOutput])) == .duplicateOutput
            && Core.validate(makeManifest([missingOutput])) == .missingOutput
            && Core.validate(makeManifest([missingError])) == .invalidErrorCode
            && Core.validate(makeManifest([attemptsTooHigh])) == .attemptsOutOfRange
            && Core.validate(makeManifest([attemptsNegative])) == .attemptsOutOfRange)

    let tooMany = makeManifest((0..<5_001).map {
        Core.Item(sourceRelativePath: "clip\($0).mp4")
    })
    let maxItemsManifest = makeManifest((0..<5_000).map {
        Core.Item(sourceRelativePath: "clip\($0).mp4")
    })
    check("W-17 validate：5000 条通过、5001 条拒绝 too-many-items",
          Core.validate(maxItemsManifest) == nil
            && Core.validate(tooMany) == .tooManyItems)

    // 损坏/旧字段/未知版本/未知错误码解码拒绝
    let jsonObject = (try? JSONSerialization.jsonObject(with: manifestData))
        as? [String: Any] ?? [:]
    var unknownMode = jsonObject
    unknownMode["mode"] = "copy"
    let unknownModeData = (try? JSONSerialization.data(withJSONObject: unknownMode)) ?? Data()
    var missingVersion = jsonObject
    missingVersion.removeValue(forKey: "version")
    let missingVersionData = (try? JSONSerialization.data(withJSONObject: missingVersion)) ?? Data()
    var missingRecursive = jsonObject
    var optionsObject = missingRecursive["options"] as? [String: Any] ?? [:]
    optionsObject.removeValue(forKey: "recursive")
    missingRecursive["options"] = optionsObject
    let missingRecursiveData = (try? JSONSerialization.data(withJSONObject: missingRecursive)) ?? Data()
    let failedData = Core.makeManifest(
        relativePaths: ["b.mp4"], options: baseOptions(), mode: .trim,
        now: t0)
    var failedJSON = (try? JSONSerialization.jsonObject(
        with: (try? Core.encode(failedData)) ?? Data())) as? [String: Any] ?? [:]
    var failedItemsJSON = failedJSON["items"] as? [[String: Any]] ?? []
    if !failedItemsJSON.isEmpty {
        failedItemsJSON[0]["state"] = "failed"
        failedItemsJSON[0]["errorCode"] = "bogus-code"
        failedJSON["items"] = failedItemsJSON
    }
    let unknownErrorData = (try? JSONSerialization.data(withJSONObject: failedJSON)) ?? Data()
    check("W-17 decode：坏 JSON/缺字段/未知 mode/未知 errorCode/未知版本拒绝",
          decodeFailure(Data("{ broken".utf8)) == .manifestInvalid
            && decodeFailure(Data("{}".utf8)) == .manifestInvalid
            && decodeFailure(unknownModeData) == .manifestInvalid
            && decodeFailure(missingVersionData) == .manifestInvalid
            && decodeFailure(missingRecursiveData) == .manifestInvalid
            && decodeFailure(unknownErrorData) == .manifestInvalid)

    var hugeManifest = valid
    hugeManifest.items[0].sourceRelativePath = String(
        repeating: "a", count: Core.maxManifestBytes + 16) + ".mp4"
    var tooLargeRejected = false
    do {
        _ = try Core.encode(hugeManifest)
    } catch let failure as Core.ValidationFailure {
        tooLargeRejected = failure == .manifestTooLarge
    } catch {
        tooLargeRejected = false
    }
    let oversizedBytes = Data(repeating: 0x20, count: Core.maxManifestBytes + 1)
    check("W-17 上限：manifest 超 1MB 编码/解码均拒绝 manifest-too-large",
          Core.validate(hugeManifest) == nil && tooLargeRejected
            && decodeFailure(oversizedBytes) == .manifestTooLarge)

    // MARK: - 摘要 / 重试索引

    let summaryItems = [
        Core.Item(sourceRelativePath: "a.mp4", outputRelativePath: "a-trimmed.mp4",
                  state: .done, attempts: 2),
        Core.Item(sourceRelativePath: "b.mp4", outputRelativePath: "b-trimmed.mp4",
                  state: .done, attempts: 1),
        Core.Item(sourceRelativePath: "c.mp4", state: .failed,
                  errorCode: .renderFailed, attempts: 3),
        Core.Item(sourceRelativePath: "d.mp4", state: .pending),
        Core.Item(sourceRelativePath: "e.mp4", state: .cancelled,
                  errorCode: .cancelled),
        Core.Item(sourceRelativePath: "f.mp4", state: .skipped),
    ]
    let summaryManifest = makeManifest(summaryItems)
    let summary = Core.summary(summaryManifest)
    check("W-17 summary：逐状态计数/attemptsSum/retryableCount",
          summary.total == 6 && summary.done == 2 && summary.failed == 1
            && summary.pending == 1 && summary.cancelled == 1 && summary.skipped == 1
            && summary.attemptsSum == 6 && summary.retryableCount == 1)
    eq("W-17 retryIndices：只返回 failed 索引",
       Core.retryIndices(summaryManifest), [2])
    let concatWithFailure = makeManifest(summaryItems, mode: .concat,
                                         outputDirectoryName: "Merged",
                                         concat: "merged.mp4")
    let concatSummary = Core.summary(concatWithFailure)
    check("W-17 concat：retryableCount 0 且 retryIndices 为空",
          concatSummary.retryableCount == 0
            && Core.retryIndices(concatWithFailure).isEmpty)

    // MARK: - mark

    var mutable = makeManifest([Core.Item(sourceRelativePath: "a.mp4"),
                                Core.Item(sourceRelativePath: "b.mp4"),
                                Core.Item(sourceRelativePath: "c.mp4")])
    let didDone = Core.mark(&mutable, index: 0, state: .done,
                            outputRelativePath: "a-trimmed.mp4", now: t1)
    check("W-17 mark(done)：写入输出/清错误码/attempts+1/时间更新",
          didDone
            && mutable.items[0].state == .done
            && mutable.items[0].outputRelativePath == "a-trimmed.mp4"
            && mutable.items[0].errorCode == nil
            && mutable.items[0].attempts == 1
            && mutable.items[0].lastAttemptAt == t1
            && mutable.updatedAt == t1)
    let beforeBadMark = mutable
    let badDone = Core.mark(&mutable, index: 1, state: .done,
                            outputRelativePath: "../bad.mp4", now: t1)
    let outOfRange = Core.mark(&mutable, index: 99, state: .failed,
                               errorCode: .unknown, now: t1)
    check("W-17 mark：非法输出/越界索引返回 false 且不改 manifest",
          !badDone && !outOfRange && mutable == beforeBadMark)
    let didFailed = Core.mark(&mutable, index: 1, state: .failed, now: t1)
    check("W-17 mark(failed)：缺省 errorCode=unknown、清输出、attempts+1",
          didFailed
            && mutable.items[1].state == .failed
            && mutable.items[1].outputRelativePath == nil
            && mutable.items[1].errorCode == .unknown
            && mutable.items[1].attempts == 1
            && mutable.items[1].lastAttemptAt == t1)
    let didFailed2 = Core.mark(&mutable, index: 2, state: .failed,
                               errorCode: .sourceMissing, now: t1)
    let didCancel = Core.mark(&mutable, index: 2, state: .cancelled, now: t1)
    check("W-17 mark(failed/cancelled)：显式错误码、cancelled 不增 attempts",
          didFailed2 && didCancel
            && mutable.items[2].state == .cancelled
            && mutable.items[2].errorCode == .cancelled
            && mutable.items[2].outputRelativePath == nil
            && mutable.items[2].attempts == 1)
    var capManifest = makeManifest([
        Core.Item(sourceRelativePath: "cap.mp4", state: .failed,
                  errorCode: .unknown, attempts: 99),
    ])
    _ = Core.mark(&capManifest, index: 0, state: .failed, errorCode: .readFailed, now: t1)
    var skippedManifest = makeManifest([Core.Item(sourceRelativePath: "s.mp4")])
    _ = Core.mark(&skippedManifest, index: 0, state: .skipped, errorCode: nil, now: t1)
    var pendingManifest = makeManifest([Core.Item(sourceRelativePath: "p.mp4")])
    _ = Core.mark(&pendingManifest, index: 0, state: .pending, now: t1)
    check("W-17 mark：attempts 上限 99；skipped/pending 不增 attempts",
          capManifest.items[0].attempts == 99
            && capManifest.items[0].errorCode == .readFailed
            && skippedManifest.items[0].attempts == 0
            && skippedManifest.items[0].state == .skipped
            && pendingManifest.items[0].attempts == 0
            && pendingManifest.items[0].state == .pending)

    // MARK: - cancelPending

    var cancelManifest = makeManifest([
        Core.Item(sourceRelativePath: "a.mp4", state: .pending),
        Core.Item(sourceRelativePath: "b.mp4", outputRelativePath: "b-trimmed.mp4",
                  state: .done, attempts: 1),
        Core.Item(sourceRelativePath: "c.mp4", state: .failed,
                  errorCode: .renderFailed, attempts: 1),
        Core.Item(sourceRelativePath: "d.mp4", state: .pending),
        Core.Item(sourceRelativePath: "e.mp4", state: .skipped, errorCode: nil),
    ])
    let cancelledCount = Core.cancelPending(&cancelManifest, now: t1)
    check("W-17 cancelPending：pending→cancelled、保留 done/failed/skipped",
          cancelledCount == 2
            && cancelManifest.items[0].state == .cancelled
            && cancelManifest.items[0].errorCode == .cancelled
            && cancelManifest.items[0].attempts == 0
            && cancelManifest.items[1].state == .done
            && cancelManifest.items[1].outputRelativePath == "b-trimmed.mp4"
            && cancelManifest.items[2].state == .failed
            && cancelManifest.items[2].errorCode == .renderFailed
            && cancelManifest.items[3].state == .cancelled
            && cancelManifest.items[4].state == .skipped
            && cancelManifest.updatedAt == t1)
    let secondCancelled = Core.cancelPending(&cancelManifest, now: t1.addingTimeInterval(5))
    check("W-17 cancelPending：无 pending 返回 0 且不改 updatedAt",
          secondCancelled == 0
            && cancelManifest.updatedAt == t1
            && Core.summary(cancelManifest).cancelled == 2)

    // MARK: - 桥 JSON

    let bridgeDone = Core.itemBridgeJSON(index: 0, item: validDone)
    let bridgeFailed = Core.itemBridgeJSON(index: 1, item: validFailed)
    check("W-17 itemBridgeJSON：仅相对路径/状态/attempts/time，无绝对路径",
          bridgeDone["index"] as? Int == 0
            && bridgeDone["sourceRelativePath"] as? String == "a.mp4"
            && bridgeDone["outputRelativePath"] as? String == "a-trimmed.mp4"
            && bridgeDone["state"] as? String == "done"
            && bridgeDone["attempts"] as? Int == 1
            && bridgeDone["errorCode"] == nil
            && (bridgeDone["lastAttemptAt"] as? String)?.contains("T") == true
            && bridgeFailed["outputRelativePath"] is NSNull
            && bridgeFailed["errorCode"] as? String == "read-failed"
            && !(bridgeDone.values.map { "\($0)" }.joined().contains("/tmp/")))
    let summaryBridge = Core.summary(summaryManifest).bridgeJSON
    check("W-17 summary bridgeJSON：包含 attemptsSum/retryableCount",
          summaryBridge["total"] as? Int == 6
            && summaryBridge["attemptsSum"] as? Int == 6
            && summaryBridge["retryableCount"] as? Int == 1
            && summaryBridge["skipped"] as? Int == 1)
}

private extension VideoBatchManifestCore.Manifest {
    func with(version: Int) -> VideoBatchManifestCore.Manifest {
        var copy = self
        copy.version = version
        return copy
    }
}
