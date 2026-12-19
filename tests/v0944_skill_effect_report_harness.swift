import Foundation

/// v0.9.44 A-15：技能使用效果报告纯逻辑（阈值真值 / 排序 / topTools 截断 /
/// 白名单脱敏 / markdown / manifest / verify 篡改与缺文件）。入口由 tests/main.swift 调用。
func testV0944SkillEffectReport() {
    let now = Date(timeIntervalSince1970: 1_798_000_000)
    let usedAt = now.addingTimeInterval(-3600)
    let sentinelText = "A15-TRIGGER-SENTINEL-用户原话"
    let conversationID = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!

    func record(count: Int,
                outcomes: [Bool],
                tools: [String: Int] = [:],
                lastUsed: Date? = nil,
                conversation: UUID? = nil,
                triggers: [SkillTrigger.Sample]? = nil) -> SkillUsageRecord {
        SkillUsageRecord(count: count,
                         lastUsedAt: lastUsed,
                         lastUsedConversationId: conversation,
                         triggers: triggers,
                         toolNames: tools.isEmpty ? nil : tools,
                         outcomes: outcomes)
    }

    func rewriteManifestDigests(_ manifestData: Data, reportData: Data,
                                markdownData: Data?) -> Data? {
        guard var obj = try? JSONSerialization.jsonObject(with: manifestData) as? [String: Any],
              var files = obj["files"] as? [[String: Any]] else { return nil }
        for index in files.indices {
            guard let path = files[index]["path"] as? String else { continue }
            let data: Data
            if path == "report.json" {
                data = reportData
            } else if path == "report.md", let markdownData {
                data = markdownData
            } else {
                continue
            }
            files[index]["bytes"] = data.count
            files[index]["sha256"] = SkillEffectReportCore.sha256Hex(data)
        }
        obj["files"] = files
        return try? JSONSerialization.data(withJSONObject: obj,
                                           options: [.sortedKeys])
    }

    // 1. 空库 / 空报告
    let emptyReport = SkillEffectReportCore.buildReport(skillNames: [], usage: [:], now: now)
    check("A-15 空报告：零条目且 summary 全零",
          emptyReport.entries.isEmpty && emptyReport.summary.totalSkills == 0
            && emptyReport.summary.withSamples == 0
            && emptyReport.summary.healthy == 0
            && emptyReport.summary.failing == 0
            && emptyReport.summary.insufficientSamples == 0
            && emptyReport.summary.unused == 0)
    switch SkillEffectReportCore.makeReport(skillNames: [], usage: [:], now: now) {
    case .failure(let error):
        eq("A-15 空报告：makeReport 返回 no-skills", error, .noSkills)
    case .success:
        check("A-15 空报告：makeReport 返回 no-skills", false)
    }

    // 2. 未使用技能
    let unusedReport = SkillEffectReportCore.buildReport(
        skillNames: ["unused-skill"], usage: [:], now: now)
    let unused = unusedReport.entries.first
    check("A-15 未使用技能：unused / 0 样本 / 无 rate / 无工具",
          unused?.health == "unused" && unused?.count == 0
            && unused?.observedSamples == 0 && unused?.successRate == nil
            && unused?.recentFailureStreak == 0 && unused?.lastUsedAt == nil
            && unused?.topTools.isEmpty == true && unused?.sampleWindow == 0)

    // 3. 4 样本全成功：样本不足，绝不显示 0%/rate
    let four = record(count: 4, outcomes: [true, true, true, true],
                      tools: ["readPage": 2], lastUsed: usedAt,
                      conversation: conversationID,
                      triggers: [SkillTrigger.Sample(text: sentinelText, count: 2)])
    let fourReport = SkillEffectReportCore.buildReport(
        skillNames: ["four"], usage: ["four": four], now: now)
    let fourEntry = fourReport.entries.first
    check("A-15 4 样本全成功：insufficient-samples 且 successRate 为 nil",
          fourEntry?.health == "insufficient-samples"
            && fourEntry?.observedSamples == 4 && fourEntry?.successes == 4
            && fourEntry?.failures == 0 && fourEntry?.successRate == nil
            && fourEntry?.sampleWindow == 4 && fourEntry?.recentFailureStreak == 0)

    // 4. 5 样本 3 成功：healthy 0.6，末尾 2 败如实记 streak=2
    let five = record(count: 5, outcomes: [true, true, true, false, false],
                      tools: ["readPage": 3], lastUsed: usedAt)
    let fiveReport = SkillEffectReportCore.buildReport(
        skillNames: ["five"], usage: ["five": five], now: now)
    let fiveEntry = fiveReport.entries.first
    check("A-15 5 样本 3 成功：healthy 0.6 + streak 2",
          fiveEntry?.health == "healthy"
            && abs((fiveEntry?.successRate ?? -1) - 0.6) < 0.000_001
            && fiveEntry?.successes == 3 && fiveEntry?.failures == 2
            && fiveEntry?.recentFailureStreak == 2)

    // 5. 末尾 3 败（>=5 样本）：failing-streak，rate 仍按样本阈值给
    let failing = record(count: 12,
                         outcomes: [true, true, true, true, true, false, false, false],
                         tools: ["readPage": 8, "writeText": 5, "click": 2],
                         lastUsed: usedAt, conversation: conversationID,
                         triggers: [SkillTrigger.Sample(text: sentinelText, count: 2)])
    let failingReport = SkillEffectReportCore.buildReport(
        skillNames: ["failing"], usage: ["failing": failing], now: now)
    let failingEntry = failingReport.entries.first
    check("A-15 末尾 3 败：failing-streak / streak 3 / rate 0.625",
          failingEntry?.health == "failing-streak"
            && failingEntry?.observedSamples == 8
            && failingEntry?.successes == 5 && failingEntry?.failures == 3
            && abs((failingEntry?.successRate ?? -1) - 0.625) < 0.000_001
            && failingEntry?.recentFailureStreak == 3
            && failingEntry?.lastUsedAt == usedAt)

    // 6. 3 样本全败（<5）：连败预警早于样本阈值，rate nil
    let shortFailing = record(count: 3, outcomes: [false, false, false])
    let shortEntry = SkillEffectReportCore.buildReport(
        skillNames: ["short-fail"], usage: ["short-fail": shortFailing],
        now: now).entries.first
    check("A-15 3 连败小于样本阈值：failing-streak 且 rate nil",
          shortEntry?.health == "failing-streak"
            && shortEntry?.recentFailureStreak == 3
            && shortEntry?.observedSamples == 3
            && shortEntry?.successRate == nil)

    // 7. 中段失败不算连败（只看末尾）
    let mixed = record(count: 6,
                       outcomes: [false, false, false, true, true, true])
    let mixedEntry = SkillEffectReportCore.buildReport(
        skillNames: ["mixed"], usage: ["mixed": mixed], now: now).entries.first
    check("A-15 中段失败不算连败：末尾 0 败按样本给 healthy 0.5",
          mixedEntry?.health == "healthy"
            && mixedEntry?.recentFailureStreak == 0
            && abs((mixedEntry?.successRate ?? -1) - 0.5) < 0.000_001)

    // 8. 旧记录缺 outcomes：used 但样本不足
    let noOutcomes = record(count: 2, outcomes: [])
    let noOutcomesEntry = SkillEffectReportCore.buildReport(
        skillNames: ["legacy"], usage: ["legacy": noOutcomes],
        now: now).entries.first
    check("A-15 旧记录无 outcomes：insufficient-samples 且 observed 0",
          noOutcomesEntry?.health == "insufficient-samples"
            && noOutcomesEntry?.observedSamples == 0
            && noOutcomesEntry?.successes == 0 && noOutcomesEntry?.failures == 0
            && noOutcomesEntry?.successRate == nil)

    // 9. topTools 截断 8 项 + count 降序 / name 升序 + 名称截断 64
    let manyTools: [String: Int] = [
        "alpha": 10, "beta": 9, "gamma": 8, "delta": 7, "epsilon": 6,
        "zeta": 5, "eta": 5, "theta": 4, "iota": 3, "kappa": 2,
    ]
    let longTool = String(repeating: "x", count: 70)
    let toolRec = record(count: 6, outcomes: [true, true, true, true, true, true],
                         tools: manyTools.merging([longTool: 1]) { a, _ in a })
    let toolEntry = SkillEffectReportCore.buildReport(
        skillNames: ["tools"], usage: ["tools": toolRec], now: now).entries.first
    let topNames = toolEntry?.topTools.map(\.name) ?? []
    let expectedTop = ["alpha", "beta", "gamma", "delta", "epsilon",
                       "eta", "zeta", "theta"]
    check("A-15 topTools 截断 8 项且按 count 降序 / name 升序",
          topNames == expectedTop
            && toolEntry?.topTools.first?.count == 10
            && !topNames.contains("iota") && !topNames.contains("kappa"))
    let cappedTools = record(count: 5, outcomes: [true, true, true, true, true],
                             tools: [longTool: 3])
    let cappedEntry = SkillEffectReportCore.buildReport(
        skillNames: ["cap"], usage: ["cap": cappedTools], now: now).entries.first
    check("A-15 工具名截断 64 字符",
          cappedEntry?.topTools.first?.name.count == 64
            && cappedEntry?.topTools.first?.name == String(repeating: "x", count: 64))

    // 10. 固定排序 + summary 计数
    let combinedUsage: [String: SkillUsageRecord] = [
        "u": record(count: 0, outcomes: []),
        "i": record(count: 3, outcomes: [true, true, false]),
        "healthy-a": record(count: 10, outcomes: [true, true, true, true, false]),
        "healthy-b": record(count: 10, outcomes: [true, true, true, true, true]),
        "f": record(count: 12, outcomes: [true, true, true, true, true, false, false, false]),
        "ghost": record(count: 1, outcomes: []),
    ]
    let combined = SkillEffectReportCore.buildReport(
        skillNames: ["u", "i", "healthy-a", "healthy-b", "f"],
        usage: combinedUsage, now: now)
    let order = combined.entries.map(\.name)
    check("A-15 排序：failing → healthy(count desc/name asc) → insufficient → unused",
          order == ["f", "healthy-a", "healthy-b", "i", "ghost", "u"],
          "order=\(order)")
    check("A-15 summary：total/withSamples/各档计数与条目一致",
          combined.summary.totalSkills == combined.entries.count
            && combined.summary.totalSkills == 6
            && combined.summary.healthy == 2
            && combined.summary.failing == 1
            && combined.summary.insufficientSamples == 2
            && combined.summary.unused == 1
            && combined.summary.withSamples == 4
            && combined.summary.healthy + combined.summary.failing
                + combined.summary.insufficientSamples + combined.summary.unused
                == combined.summary.totalSkills)

    // 11. 报告 JSON / Markdown / manifest：白名单与脱敏
    let report = failingReport
    guard let reportData = SkillEffectReportCore.reportJSON(report),
          let markdownData = SkillEffectReportCore.markdown(report),
          let manifest = SkillEffectReportCore.makeManifest(
              reportData: reportData, markdownData: markdownData,
              report: report, now: now),
          let manifestData = SkillEffectReportCore.manifestJSON(manifest) else {
        check("A-15 报告编码成功", false)
        return
    }
    let reportString = String(data: reportData, encoding: .utf8) ?? ""
    let markdownString = String(data: markdownData, encoding: .utf8) ?? ""
    let manifestString = String(data: manifestData, encoding: .utf8) ?? ""
    let entryJSON = (try? JSONSerialization.jsonObject(with: reportData)) as? [String: Any]
    let firstEntryObj = (entryJSON?["entries"] as? [[String: Any]])?.first ?? [:]
    let allowedEntryKeys: Set<String> = [
        "name", "count", "observedSamples", "successes", "failures",
        "successRate", "health", "recentFailureStreak", "lastUsedAt",
        "topTools", "sampleWindow",
    ]
    check("A-15 报告 JSON 仅白名单字段且不含 triggers/会话 ID/原话",
          Set(firstEntryObj.keys).isSubset(of: allowedEntryKeys)
            && !reportString.contains(sentinelText)
            && !reportString.contains("A15-TRIGGER-SENTINEL")
            && !reportString.contains(conversationID.uuidString)
            && !reportString.contains("lastUsedConversationId")
            && !reportString.lowercased().contains("triggers")
            && !markdownString.contains(sentinelText)
            && !markdownString.contains("A15-TRIGGER-SENTINEL")
            && !markdownString.contains(conversationID.uuidString)
            && !manifestString.contains("A15-TRIGGER-SENTINEL"),
          "keys=\(Array(firstEntryObj.keys))")
    let isoDecoder = JSONDecoder()
    isoDecoder.dateDecodingStrategy = .iso8601
    let decoded = try? isoDecoder.decode(
        SkillEffectReportCore.Report.self, from: reportData)
    check("A-15 报告 JSON 往返一致且 schema/threshold/window 正确",
          decoded == report
            && report.schema == "skill-effect-report/1"
            && report.sampleThreshold == 5 && report.windowSize == 20)
    check("A-15 Markdown 表格：表头/健康/样本不足不显示 0%",
          markdownString.contains("| Skill | Health | Used | Samples | Successes | Failures | Success rate | Recent failures | Last used | Top tools |")
            && markdownString.contains("| failing | failing-streak | 12 | 8 | 5 | 3 | 63% | 3 |")
            && !markdownString.contains("| 0% |"))
    check("A-15 manifest：schema/packSchema/entryCount/两文件 bytes+sha256",
          manifest.schema == "skill-effect-report-pack/1"
            && manifest.reportSchema == "skill-effect-report/1"
            && manifest.entryCount == report.entries.count
            && manifest.files.count == 2
            && manifest.files[0].path == "report.json"
            && manifest.files[0].bytes == reportData.count
            && manifest.files[0].sha256 == SkillEffectReportCore.sha256Hex(reportData)
            && manifest.files[1].path == "report.md"
            && manifest.files[1].bytes == markdownData.count
            && manifest.files[1].sha256 == SkillEffectReportCore.sha256Hex(markdownData)
            && reportData.count + markdownData.count + manifestData.count
                <= SkillEffectReportCore.maxPackBytes)
    check("A-15 导出目录名 UTC",
          SkillEffectReportCore.folderName(now: Date(timeIntervalSince1970: 0))
            == "SkillEffectReport-19700101-000000")

    // 12. verify 正常 / 额外文件 / 篡改 / 缺失 / 坏 JSON / schema / forbidden / count
    let good = SkillEffectReportCore.verify(
        manifestData: manifestData, reportData: reportData,
        markdownData: markdownData, extraFiles: [])
    check("A-15 verify 正常包：ok 无问题且计数/summary 一致",
          good.ok && good.entryCount == report.entries.count
            && good.summary == report.summary && good.issues.isEmpty
            && good.warnings == 0)
    let extra = SkillEffectReportCore.verify(
        files: ["manifest.json": manifestData, "report.json": reportData,
                "report.md": markdownData],
        extraFiles: ["note.txt"])
    check("A-15 verify 额外文件：仅 extra-files warning",
          extra.ok && extra.warnings == 1 && extra.issues.count == 1
            && extra.issues.first?.severity == "warning"
            && extra.issues.first?.code == "extra-files")

    let tamperedMD = markdownData + Data("x".utf8)
    let tampered = SkillEffectReportCore.verify(
        manifestData: manifestData, reportData: reportData,
        markdownData: tamperedMD, extraFiles: [])
    check("A-15 verify 篡改 markdown：bytes-mismatch + sha-mismatch",
          !tampered.ok
            && tampered.issues.contains { $0.code == "bytes-mismatch" }
            && tampered.issues.contains { $0.code == "sha-mismatch" })

    let missingReport = SkillEffectReportCore.verify(
        manifestData: manifestData, reportData: nil,
        markdownData: markdownData, extraFiles: [])
    check("A-15 verify 缺 report.json：missing-file",
          !missingReport.ok
            && missingReport.issues.contains {
                $0.code == "missing-file" && $0.path == "report.json"
            })

    let missingMarkdown = SkillEffectReportCore.verify(
        manifestData: manifestData, reportData: reportData,
        markdownData: nil, extraFiles: [])
    check("A-15 verify 缺 report.md：missing-file",
          !missingMarkdown.ok
            && missingMarkdown.issues.contains {
                $0.code == "missing-file" && $0.path == "report.md"
            })

    let missingManifest = SkillEffectReportCore.verify(
        manifestData: nil, reportData: reportData,
        markdownData: markdownData, extraFiles: [])
    check("A-15 verify 缺 manifest.json：missing-file",
          !missingManifest.ok
            && missingManifest.issues.contains {
                $0.code == "missing-file" && $0.path == "manifest.json"
            })

    let badManifest = SkillEffectReportCore.verify(
        manifestData: Data("{not-json".utf8), reportData: reportData,
        markdownData: markdownData, extraFiles: [])
    check("A-15 verify 坏 manifest：invalid-manifest",
          !badManifest.ok
            && badManifest.issues.contains { $0.code == "invalid-manifest" })

    // 改 report.json 内容并同步 manifest 摘要（模拟恶意重签）。
    func mutatedReportJSON(_ mutate: (inout [String: Any]) -> Void) -> Data? {
        guard var obj = try? JSONSerialization.jsonObject(with: reportData) as? [String: Any]
        else { return nil }
        mutate(&obj)
        return try? JSONSerialization.data(withJSONObject: obj,
                                           options: [.sortedKeys, .withoutEscapingSlashes])
    }

    if let badJSON = mutatedReportJSON({ $0["entries"] = "not-an-array" }),
       let badJSONManifest = rewriteManifestDigests(manifestData, reportData: badJSON,
                                                    markdownData: markdownData) {
        let result = SkillEffectReportCore.verify(
            manifestData: badJSONManifest, reportData: badJSON,
            markdownData: markdownData, extraFiles: [])
        check("A-15 verify 坏 report JSON：invalid-json",
              !result.ok && result.issues.contains { $0.code == "invalid-json" })
    } else {
        check("A-15 verify 坏 report JSON：invalid-json", false)
    }

    if let badSchemaData = mutatedReportJSON({
        $0["schema"] = "skill-effect-report/999"
    }), let badSchemaManifest = rewriteManifestDigests(
        manifestData, reportData: badSchemaData, markdownData: markdownData) {
        let result = SkillEffectReportCore.verify(
            manifestData: badSchemaManifest, reportData: badSchemaData,
            markdownData: markdownData, extraFiles: [])
        check("A-15 verify 不支持 schema：unsupported-schema",
              !result.ok && result.issues.contains { $0.code == "unsupported-schema" })
    } else {
        check("A-15 verify 不支持 schema：unsupported-schema", false)
    }

    if let forbiddenData = mutatedReportJSON({
        $0["triggers"] = [["text": sentinelText, "count": 1]]
    }), let forbiddenManifest = rewriteManifestDigests(
        manifestData, reportData: forbiddenData, markdownData: markdownData) {
        let result = SkillEffectReportCore.verify(
            manifestData: forbiddenManifest, reportData: forbiddenData,
            markdownData: markdownData, extraFiles: [])
        check("A-15 verify 禁止字段 triggers：forbidden-field",
              !result.ok && result.issues.contains { $0.code == "forbidden-field" })
    } else {
        check("A-15 verify 禁止字段 triggers：forbidden-field", false)
    }

    if let countData = mutatedReportJSON({
        if var summary = $0["summary"] as? [String: Any] {
            summary["totalSkills"] = (summary["totalSkills"] as? Int ?? 0) + 1
            $0["summary"] = summary
        }
    }), let countManifest = rewriteManifestDigests(
        manifestData, reportData: countData, markdownData: markdownData) {
        let result = SkillEffectReportCore.verify(
            manifestData: countManifest, reportData: countData,
            markdownData: markdownData, extraFiles: [])
        check("A-15 verify report summary 计数不一致：count-mismatch",
              !result.ok && result.issues.contains { $0.code == "count-mismatch" })
    } else {
        check("A-15 verify report summary 计数不一致：count-mismatch", false)
    }

    if var manifestObj = try? JSONSerialization.jsonObject(with: manifestData) as? [String: Any],
       let entryCount = manifestObj["entryCount"] as? Int {
        manifestObj["entryCount"] = entryCount + 1
        if let mutatedManifest = try? JSONSerialization.data(withJSONObject: manifestObj,
                                                              options: [.sortedKeys]) {
            let result = SkillEffectReportCore.verify(
                manifestData: mutatedManifest, reportData: reportData,
                markdownData: markdownData, extraFiles: [])
            check("A-15 verify manifest entryCount 不一致：count-mismatch",
                  !result.ok && result.issues.contains { $0.code == "count-mismatch" })
        } else {
            check("A-15 verify manifest entryCount 不一致：count-mismatch", false)
        }
    } else {
        check("A-15 verify manifest entryCount 不一致：count-mismatch", false)
    }

    // 13. bridgeJSON：successRate nil 为 NSNull，日期可序列化
    let bridge = report.bridgeJSON
    let bridgeEntries = bridge["entries"] as? [[String: Any]] ?? []
    let bridgeEntry = bridgeEntries.first ?? [:]
    check("A-15 bridge JSON：ok/schema/summary/entries 且 nil rate 为 NSNull",
          (bridge["ok"] as? Bool) == true
            && (bridge["schema"] as? String) == "skill-effect-report/1"
            && (bridge["entryCount"] as? Int) == report.entries.count
            && (bridge["summary"] as? [String: Any])?["failing"] as? Int == 1
            && (bridgeEntry["health"] as? String) == "failing-streak"
            && JSONSerialization.isValidJSONObject(bridge)
            && (fourReport.entries.first?.bridgeJSON["successRate"] as? NSNull) != nil)
}
