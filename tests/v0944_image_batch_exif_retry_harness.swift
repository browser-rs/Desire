import Foundation

/// v0.9.44 I-15：批量 EXIF 清理失败补跑与 v2 manifest 的纯逻辑断言。
/// Integration: call `testV0944ImageBatchEXIFRetry()` from `tests/main.swift` and add
/// `ImageBatchEXIFRetryCore.swift` + this file to `tests/run.sh` SOURCES.
func testV0944ImageBatchEXIFRetry() {
    typealias Core = ImageBatchEXIFCore
    typealias Retry = ImageBatchEXIFRetryCore

    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(
        "desire-v0944-i15-\(UUID().uuidString)", isDirectory: true)
    let folder = root.appendingPathComponent("Photos", isDirectory: true)
    let output = folder.appendingPathComponent("MetadataCleaned", isDirectory: true)
    try? fm.createDirectory(at: output, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }

    let aJpg = folder.appendingPathComponent("a.jpg")
    let bJpg = folder.appendingPathComponent("b.jpg")
    let cJpg = folder.appendingPathComponent("c.jpg")
    let dJpg = folder.appendingPathComponent("d.jpg")
    for url in [aJpg, bJpg, cJpg, dJpg] {
        fm.createFile(atPath: url.path, contents: Data([0xFF, 0xD8]))
    }
    let oldOutput = output.appendingPathComponent("a.jpg")
    fm.createFile(atPath: oldOutput.path, contents: Data([1, 2, 3]))
    let manifestURL = output.appendingPathComponent("manifest.json")

    let jobID = UUID(uuidString: "11111111-1111-4111-8111-111111111111")!
    let overrideID = UUID(uuidString: "22222222-2222-4222-8222-222222222222")!
    let now = Date(timeIntervalSince1970: 1_700_000_000)

    // MARK: v1 decode / old makeManifest compatibility

    let v1Job = Core.Job(
        id: jobID, folder: folder.path, output: output.path,
        title: "  Title  ", keywords: [" a ", "a", "b"],
        clearGPS: true, createdAt: now)
    let v1 = Core.makeManifest(
        job: v1Job, output: output, processed: 1, total: 3,
        skipped: [folder.appendingPathComponent("notes.txt")],
        failures: [
            Core.FailureRow(source: bJpg.path, error: "write failed"),
            Core.FailureRow(source: cJpg.path, error: "write failed"),
        ],
        files: [Core.FileRow(source: aJpg.path, output: oldOutput.path)])
    eq("I-15 v1: makeManifest stays version 1", v1.version, 1)
    check("I-15 v1: new optional fields default nil",
          v1.operation == nil && v1.retryOfBatchID == nil && v1.attempts == nil
            && v1.failures.allSatisfy { $0.code == nil }
            && v1.files.allSatisfy { $0.retried == nil })

    let legacyJSON = """
    {"version":1,"folder":"\(folder.path)","output":"\(output.path)","processed":1,"total":2,"skipped":[],"failures":[{"source":"b.jpg","error":"write failed"}],"files":[{"source":"a.jpg","output":"\(oldOutput.path)","renamed":true}],"fieldsApplied":["title"],"cleared":[]}
    """
    if let legacy = try? JSONDecoder().decode(Core.Manifest.self, from: Data(legacyJSON.utf8)) {
        check("I-15 v1: legacy JSON decodes with nil v2 fields",
              legacy.version == 1 && legacy.operation == nil
                && legacy.retryOfBatchID == nil && legacy.attempts == nil
                && legacy.failures.first?.code == nil
                && legacy.files.first?.retried == nil
                && legacy.files.first?.renamed == true)
    } else {
        check("I-15 v1: legacy JSON decodes with nil v2 fields", false)
    }

    if let data = try? JSONEncoder().encode(v1),
       let decoded = try? JSONDecoder().decode(Core.Manifest.self, from: data),
       let text = String(data: data, encoding: .utf8) {
        check("I-15 v1: roundtrip preserves old fields", decoded == v1)
        check("I-15 v1: encoding omits v2 optional keys",
              !text.contains("\"operation\"") && !text.contains("\"attempts\"")
                && !text.contains("\"retryOfBatchID\"") && !text.contains("\"retried\"")
                && !text.contains("\"code\""))
    } else {
        check("I-15 v1: roundtrip preserves old fields", false)
        check("I-15 v1: encoding omits v2 optional keys", false)
    }

    // MARK: v2 decode

    let fixedAttempt = Core.Attempt(
        number: 1, startedAt: now, finishedAt: now.addingTimeInterval(3),
        retriedSources: 2, succeeded: 1, failed: 1,
        failureCodes: ["source-missing": 1])
    let storedOperation = Core.Job(
        id: overrideID, folder: folder.path, output: output.path,
        title: "Stored", keywords: ["k"], clearGPS: true, createdAt: now)
    let bOutput = output.appendingPathComponent("b.jpg")
    let v2 = Core.Manifest(
        version: 2, folder: folder.path, output: output.path,
        processed: 2, total: 3, skipped: [],
        failures: [Core.FailureRow(
            source: cJpg.path, error: "source missing", code: "source-missing")],
        files: [
            Core.FileRow(source: aJpg.path, output: oldOutput.path),
            Core.FileRow(source: bJpg.path, output: bOutput.path, retried: true),
        ],
        fieldsApplied: ["title", "keywords"], cleared: ["gps"],
        operation: storedOperation, retryOfBatchID: jobID, attempts: [fixedAttempt])
    if let data = try? JSONEncoder().encode(v2),
       let decoded = try? JSONDecoder().decode(Core.Manifest.self, from: data) {
        check("I-15 v2: operation/retryOf/attempts/retried/code roundtrip",
              decoded == v2 && decoded.operation?.id == overrideID
                && decoded.retryOfBatchID == jobID
                && decoded.attempts?.first == fixedAttempt
                && decoded.files.last?.retried == true
                && decoded.failures.first?.code == "source-missing")
    } else {
        check("I-15 v2: operation/retryOf/attempts/retried/code roundtrip", false)
    }
    if case .success(let decoded) = Retry.decodeManifest(Data(legacyJSON.utf8)) {
        check("I-15 decodeManifest: v1 accepted with nil operation/attempts",
              decoded.version == 1 && decoded.operation == nil && decoded.attempts == nil)
    } else {
        check("I-15 decodeManifest: v1 accepted with nil operation/attempts", false)
    }
    if case .failure(let error) = Retry.decodeManifest(Data(#"{"version":3}"#.utf8)) {
        eq("I-15 decodeManifest: version 3 unsupported", error, .unsupportedVersion)
    } else {
        check("I-15 decodeManifest: version 3 unsupported", false)
    }
    let invalidCases: [Data] = [
        Data("not json".utf8),
        Data(#"{"folder":"/tmp"}"#.utf8),
        Data(repeating: 0x7B, count: Retry.maxManifestBytes + 1),
    ]
    check("I-15 decodeManifest: malformed/missing-version/oversized invalid",
          invalidCases.allSatisfy {
              if case .failure(let error) = Retry.decodeManifest($0) {
                  return error == .invalidManifest
              }
              return false
          })

    // MARK: path / manifest validation

    var sameOutput = v1
    sameOutput.output = folder.path
    eq("I-15 path guard: output == source folder -> output-invalid",
       Retry.validate(sameOutput), .outputInvalid)
    var ancestorOutput = v1
    ancestorOutput.output = root.path
    eq("I-15 path guard: output ancestor of source -> output-invalid",
       Retry.validate(ancestorOutput), .outputInvalid)
    var escape = v1
    escape.failures = [Core.FailureRow(source: "../escape.jpg", error: "write failed")]
    eq("I-15 path guard: ../ failure source -> path-escape",
       Retry.validate(escape), .pathEscape)
    var outside = v1
    outside.failures = [Core.FailureRow(
        source: root.appendingPathComponent("outside.jpg").path, error: "write failed")]
    eq("I-15 path guard: absolute outside folder -> source-outside-folder",
       Retry.validate(outside), .sourceOutsideFolder)
    var negative = v1
    negative.processed = -1
    eq("I-15 path guard: negative counts -> invalid-manifest",
       Retry.validate(negative), .invalidManifest)

    let symlinkSource = folder.appendingPathComponent("link.jpg")
    try? fm.createSymbolicLink(at: symlinkSource, withDestinationURL: bJpg)
    var symlinkManifest = v1
    symlinkManifest.failures = [Core.FailureRow(
        source: symlinkSource.path, error: "write failed")]
    if case .failure(let error) = Retry.plan(
        manifest: symlinkManifest, manifestPath: manifestURL,
        jobOverride: Core.Job(folder: folder.path, output: output.path, clearGPS: true)) {
        eq("I-15 path guard: symlink failure source rejected", error, .pathEscape)
    } else {
        check("I-15 path guard: symlink failure source rejected", false)
    }

    let outputLink = root.appendingPathComponent("out-link", isDirectory: true)
    try? fm.createSymbolicLink(at: outputLink, withDestinationURL: output)
    var symlinkOutput = v1
    symlinkOutput.output = outputLink.path
    if case .failure(let error) = Retry.plan(
        manifest: symlinkOutput, manifestPath: manifestURL,
        jobOverride: Core.Job(folder: folder.path, output: outputLink.path, clearGPS: true)) {
        eq("I-15 path guard: symlink output rejected", error, .outputInvalid)
    } else {
        check("I-15 path guard: symlink output rejected", false)
    }

    // MARK: plan

    var noFailures = v2
    noFailures.failures = []
    if case .failure(let error) = Retry.plan(manifest: noFailures, manifestPath: manifestURL) {
        eq("I-15 plan: no failures -> no-failures", error, .noFailures)
    } else {
        check("I-15 plan: no failures -> no-failures", false)
    }
    if case .failure(let error) = Retry.plan(manifest: v1, manifestPath: manifestURL) {
        eq("I-15 plan: v1 without operation -> missing-operation-snapshot",
           error, .missingOperationSnapshot)
    } else {
        check("I-15 plan: v1 without operation -> missing-operation-snapshot", false)
    }

    let override = Core.Job(
        id: overrideID, folder: folder.path, output: output.path,
        recursive: true, limit: 50, title: "  New Title ", artist: "   ",
        copyright: nil, description: " Desc ", keywords: [" x ", "x", "y"],
        clearGPS: true, clearAll: false, createdAt: now)
    guard case .success(let plan1) = Retry.plan(
        manifest: v1, manifestPath: manifestURL, jobOverride: override) else {
        check("I-15 plan: v1 + jobOverride succeeds", false)
        return
    }
    check("I-15 plan: v1 upgrade normalizes operation",
          plan1.job.id == overrideID && plan1.job.folder == folder.path
            && plan1.job.output == output.path && plan1.job.title == "New Title"
            && plan1.job.artist == nil && plan1.job.description == "Desc"
            && plan1.job.keywords == ["x", "y"] && plan1.job.clearGPS)
    check("I-15 plan: only failures listed, existing outputs collected",
          plan1.failedSources == [bJpg.path, cJpg.path]
            && plan1.existingOutputs == [oldOutput.path]
            && plan1.attemptNumber == 1 && plan1.warnings.isEmpty
            && plan1.manifestPath == manifestURL.standardizedFileURL.path)

    if case .success(let planV2) = Retry.plan(manifest: v2, manifestPath: manifestURL) {
        check("I-15 plan: v2 uses stored operation and next attempt number",
              planV2.job.id == overrideID && planV2.job.title == "Stored"
                && planV2.job.keywords == ["k"] && planV2.attemptNumber == 2
                && planV2.failedSources == [cJpg.path]
                && planV2.existingOutputs == [oldOutput.path, bOutput.path])
    } else {
        check("I-15 plan: v2 uses stored operation and next attempt number", false)
    }

    var relativeManifest = v1
    relativeManifest.failures = [Core.FailureRow(source: "b.jpg", error: "write failed")]
    if case .success(let relativePlan) = Retry.plan(
        manifest: relativeManifest, manifestPath: manifestURL, jobOverride: override) {
        eq("I-15 plan: relative failure source resolves inside folder",
           relativePlan.failedSources, [bJpg.path])
    } else {
        check("I-15 plan: relative failure source resolves inside folder", false)
    }

    var missingManifest = v1
    let missingSource = folder.appendingPathComponent("gone.jpg").path
    missingManifest.failures = [Core.FailureRow(source: missingSource, error: "write failed")]
    if case .success(let missingPlan) = Retry.plan(
        manifest: missingManifest, manifestPath: manifestURL, jobOverride: override) {
        check("I-15 plan: missing source stays listed and marked source-missing",
              missingPlan.failedSources == [missingSource]
                && missingPlan.warnings.contains("source-missing:\(missingSource)"))
    } else {
        check("I-15 plan: missing source stays listed and marked source-missing", false)
    }

    var mismatch = override
    mismatch.folder = root.path
    if case .failure(let error) = Retry.plan(
        manifest: v1, manifestPath: manifestURL, jobOverride: mismatch) {
        eq("I-15 plan: override folder mismatch -> invalid-input", error, .invalidInput)
    } else {
        check("I-15 plan: override folder mismatch -> invalid-input", false)
    }
    if case .failure(let error) = Retry.plan(
        manifest: v1, manifestPath: manifestURL,
        jobOverride: Core.Job(folder: folder.path, output: output.path)) {
        eq("I-15 plan: override with no operation -> invalid-input", error, .invalidInput)
    } else {
        check("I-15 plan: override with no operation -> invalid-input", false)
    }

    let nineAttempts = (1...9).map { number in
        Core.Attempt(number: number, startedAt: now, finishedAt: now,
                     retriedSources: 0, succeeded: 0, failed: 0)
    }
    var nineManifest = v2
    nineManifest.attempts = nineAttempts
    if case .success(let tenthPlan) = Retry.plan(
        manifest: nineManifest, manifestPath: manifestURL) {
        eq("I-15 plan: 9 attempts allows attempt 10",
           tenthPlan.attemptNumber, 10)
    } else {
        check("I-15 plan: 9 attempts allows attempt 10", false)
    }
    var tenManifest = v2
    tenManifest.attempts = (1...10).map { number in
        Core.Attempt(number: number, startedAt: now, finishedAt: now,
                     retriedSources: 0, succeeded: 0, failed: 0)
    }
    if case .failure(let error) = Retry.plan(
        manifest: tenManifest, manifestPath: manifestURL) {
        eq("I-15 plan: 10 attempts -> attempt-limit", error, .attemptLimit)
    } else {
        check("I-15 plan: 10 attempts -> attempt-limit", false)
    }

    // MARK: applyManifest

    let appliedV2 = Retry.applyManifest(
        v1, plan: plan1,
        results: [
            Retry.ItemResult(source: bJpg.path, success: true, output: bOutput.path),
            Retry.ItemResult(source: cJpg.path, success: false,
                             code: Retry.sourceMissingCode),
        ],
        startedAt: now, finishedAt: now.addingTimeInterval(5))
    eq("I-15 apply: version upgraded to 2", appliedV2.version, 2)
    check("I-15 apply: old successful file preserved, retried file appended",
          appliedV2.files.count == 2 && appliedV2.files[0] == v1.files[0]
            && appliedV2.files[1].source == bJpg.path
            && appliedV2.files[1].output == bOutput.path
            && appliedV2.files[1].retried == true
            && appliedV2.files[1].renamed == nil)
    check("I-15 apply: failure updated with code and processed/total cumulative",
          appliedV2.failures.count == 1
            && appliedV2.failures[0].source == cJpg.path
            && appliedV2.failures[0].code == "source-missing"
            && appliedV2.failures[0].error == "source missing"
            && appliedV2.processed == 2 && appliedV2.total == 3)
    check("I-15 apply: operation/attempt/failureCodes saved",
          appliedV2.operation == plan1.job
            && appliedV2.attempts?.count == 1
            && appliedV2.attempts?[0].number == 1
            && appliedV2.attempts?[0].retriedSources == 2
            && appliedV2.attempts?[0].succeeded == 1
            && appliedV2.attempts?[0].failed == 1
            && appliedV2.attempts?[0].failureCodes == ["source-missing": 1]
            && appliedV2.fieldsApplied == ["title", "description", "keywords"]
            && appliedV2.cleared == ["gps"]
            && appliedV2.retryOfBatchID == nil)

    let writeFailed = Retry.applyManifest(
        v1, plan: plan1,
        results: [
            Retry.ItemResult(source: bJpg.path, success: false,
                             code: Retry.writeFailedCode),
            Retry.ItemResult(source: cJpg.path, success: false,
                             code: Retry.sourceMissingCode),
        ],
        startedAt: now, finishedAt: now.addingTimeInterval(5))
    check("I-15 apply: write-failed codes merge, files unchanged",
          writeFailed.files == v1.files
            && writeFailed.failures.count == 2
            && writeFailed.failures[0].code == "write-failed"
            && writeFailed.failures[0].error == "write failed"
            && writeFailed.failures[1].code == "source-missing"
            && writeFailed.attempts?[0].failureCodes
                == ["write-failed": 1, "source-missing": 1]
            && writeFailed.processed == 1)

    let partial = Retry.applyManifest(
        v1, plan: plan1,
        results: [Retry.ItemResult(
            source: bJpg.path, success: true, output: bOutput.path, renamed: true)],
        startedAt: now, finishedAt: now.addingTimeInterval(5))
    check("I-15 apply: failures not in results stay untouched",
          partial.failures.count == 1
            && partial.failures[0] == v1.failures[1]
            && partial.files.last?.renamed == true
            && partial.attempts?[0].retriedSources == 1)

    let clearJournal = Core.Job(
        id: UUID(), folder: folder.path, output: output.path,
        title: "ignored", clearAll: true, createdAt: now)
    if case .success(let clearPlan) = Retry.plan(
        manifest: v1, manifestPath: manifestURL, jobOverride: clearJournal) {
        let cleared = Retry.applyManifest(
            v1, plan: clearPlan,
            results: [Retry.ItemResult(source: bJpg.path, success: true, output: bOutput.path)],
            startedAt: now, finishedAt: now)
        check("I-15 apply: clearAll operation clears fieldsApplied",
              clearPlan.job.clearAll && clearPlan.job.title == nil
                && cleared.fieldsApplied == [] && cleared.cleared == ["all"])
    } else {
        check("I-15 apply: clearAll operation clears fieldsApplied", false)
    }

    if case .success(let plan2) = Retry.plan(
        manifest: appliedV2, manifestPath: manifestURL) {
        let appliedSecond = Retry.applyManifest(
            appliedV2, plan: plan2,
            results: [Retry.ItemResult(source: cJpg.path, success: true,
                                       output: output.appendingPathComponent("c.jpg").path)],
            startedAt: now, finishedAt: now.addingTimeInterval(2))
        check("I-15 apply: retryOfBatchID set on retry and attempts append",
              appliedSecond.retryOfBatchID == overrideID
                && appliedSecond.attempts?.count == 2
                && appliedSecond.attempts?.last?.number == 2
                && appliedSecond.failures.isEmpty
                && appliedSecond.processed == 3)
        var carried = appliedSecond
        carried.failures = [Core.FailureRow(source: dJpg.path, error: "write failed")]
        if case .success(let plan3) = Retry.plan(
            manifest: carried, manifestPath: manifestURL) {
            let third = Retry.applyManifest(
                carried, plan: plan3,
                results: [Retry.ItemResult(
                    source: dJpg.path, success: true,
                    output: output.appendingPathComponent("d.jpg").path)],
                startedAt: now, finishedAt: now)
            check("I-15 apply: retryOfBatchID preserved across retries",
                  third.retryOfBatchID == overrideID
                    && third.attempts?.count == 3
                    && third.attempts?.last?.number == 3)
        } else {
            check("I-15 apply: retryOfBatchID preserved across retries", false)
        }
    } else {
        check("I-15 apply: retryOfBatchID set on retry and attempts append", false)
        check("I-15 apply: retryOfBatchID preserved across retries", false)
    }

    var pruned = v2
    pruned.attempts = (1...10).map { number in
        Core.Attempt(number: number, startedAt: now, finishedAt: now,
                     retriedSources: 0, succeeded: 0, failed: 0)
    }
    pruned.failures = [Core.FailureRow(source: dJpg.path, error: "write failed")]
    let prunePlan = Retry.RetryPlan(
        manifestPath: manifestURL.path, output: output.path,
        job: storedOperation, failedSources: [dJpg.path],
        existingOutputs: [], attemptNumber: 11, warnings: [])
    let prunedResult = Retry.applyManifest(
        pruned, plan: prunePlan,
        results: [Retry.ItemResult(source: dJpg.path, success: false,
                                   code: Retry.writeFailedCode)],
        startedAt: now, finishedAt: now)
    check("I-15 apply: attempts pruned to last 10",
          prunedResult.attempts?.count == 10
            && prunedResult.attempts?.first?.number == 2
            && prunedResult.attempts?.last?.number == 11)

    // MARK: errors / helpers

    let allFailures: [Retry.Failure] = [
        .invalidInput, .invalidManifest, .unsupportedVersion, .noFailures,
        .missingOperationSnapshot, .attemptLimit, .sourceOutsideFolder,
        .pathEscape, .outputInvalid, .writeFailed, .manifestWriteFailed,
        .verificationFailed,
    ]
    eq("I-15 failure codes: raw values",
       allFailures.map(\.rawValue),
       ["invalid-input", "invalid-manifest", "unsupported-version", "no-failures",
        "missing-operation-snapshot", "attempt-limit", "source-outside-folder",
        "path-escape", "output-invalid", "write-failed", "manifest-write-failed",
        "verification-failed"])
    check("I-15 failure codes: all have messages",
          allFailures.allSatisfy { !$0.message.isEmpty })
    eq("I-15 resolvePath: relative source resolves inside folder",
       Retry.resolvePath("b.jpg", folder: folder.path), bJpg.path)
    eq("I-15 resolvePath: absolute source stays absolute",
       Retry.resolvePath(bJpg.path, folder: folder.path), bJpg.path)
}
