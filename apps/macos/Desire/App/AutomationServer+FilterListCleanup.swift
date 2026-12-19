import AppKit
import Foundation
import SwiftUI

/// 过滤订阅规则清洗预览与安全另存桥（v0.9.44 B-15）。
///
/// 端点：
///   POST /filters/cleanup/preview     {id?:string, text?:string, path?:string, options?}
///   POST /filters/cleanup/apply       {planID, outputPath?, overwrite?, saveAsCustomList?:{name?}, confirm:true}
///   POST /filters/cleanup/clear-plan  {planID}
///
/// 统一错误形状：`{ok:false, code, error:"Error: <code>"}`；成功响应只返回
/// stats/cleanedText/样本行号原因与保存回执，不回显源 raw（samples 不带预览文本）。
/// 离屏快照：`filterlistcleanup`（`filterListCleanupSnapshot(name:width:height:)`）。
///
/// 集成到 shared `AutomationServer.swift`（本项不直接改动共享文件）：
///   case ("POST", "/filters/cleanup/preview"):
///       return try Self.json(Self.filterListCleanupPreview(body))
///   case ("POST", "/filters/cleanup/apply"):
///       return try Self.json(await Self.filterListCleanupApply(body))
///   case ("POST", "/filters/cleanup/clear-plan"):
///       return try Self.json(Self.filterListCleanupClearPlan(body))
/// `panelSnapshot` 开头：`if let snap = await Self.filterListCleanupSnapshot(name: name, width: width, height: height) { return snap }`
extension AutomationServer {
    private static func filterListCleanupFailure(_ code: String) -> [String: Any] {
        ["ok": false, "code": code, "error": "Error: \(code)"]
    }

    private static func filterListCleanupISO(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }

    private static func filterListCleanupOptionsPayload(
        _ options: FilterListCleanupCore.Options) -> [String: Any] {
        [
            "removeComments": options.removeComments,
            "removeBlank": options.removeBlank,
            "removeDuplicates": options.removeDuplicates,
            "dropUnsupported": options.dropUnsupported,
            "dropCosmetic": options.dropCosmetic,
            "normalizeWhitespace": options.normalizeWhitespace,
        ]
    }

    private static func filterListCleanupStatsPayload(
        _ stats: FilterListCleanupCore.Stats) -> [String: Any] {
        [
            "inputLines": stats.inputLines,
            "kept": stats.kept,
            "comments": stats.comments,
            "blank": stats.blank,
            "duplicates": stats.duplicates,
            "unsupported": stats.unsupported,
            "customCosmetic": stats.customCosmetic,
            "cosmetic": stats.customCosmetic,
            "unknown": stats.unknown,
        ]
    }

    private static func filterListCleanupSamplesPayload(
        _ samples: [FilterListCleanupCore.Sample]) -> [[String: Any]] {
        samples.map { sample in
            var row: [String: Any] = ["line": sample.line, "reason": sample.reason]
            if let duplicateOf = sample.duplicateOf { row["duplicateOf"] = duplicateOf }
            return row
        }
    }

    private static func filterListCleanupSourcePayload(
        _ body: [String: Any]) -> Result<FilterListCleanupCore.Source, FilterListCleanupServiceError> {
        let keys = ["id", "text", "path"].filter { key in
            guard let value = body[key] else { return false }
            return !(value is NSNull)
        }
        guard keys.count == 1, let key = keys.first,
              let value = body[key] as? String else {
            return .failure(.invalidInput)
        }
        switch key {
        case "id":
            let id = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !id.isEmpty, FilterListHistoryCore.validListID(id) else {
                return .failure(.invalidInput)
            }
            return .success(.list(id: id))
        case "path":
            let path = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !path.isEmpty else { return .failure(.invalidInput) }
            return .success(.file(path: path))
        case "text":
            return .success(.text(value))
        default:
            return .failure(.invalidInput)
        }
    }

    /// `POST /filters/cleanup/preview`：只读分析源（本地列表 raw / 本地文件 /
    /// 内联文本），绝不联网；返回计划 ID、统计、样本与清洗后预览文本。
    static func filterListCleanupPreview(_ body: [String: Any]) -> [String: Any] {
        let source: FilterListCleanupCore.Source
        switch filterListCleanupSourcePayload(body) {
        case .failure(let error): return filterListCleanupFailure(error.rawValue)
        case .success(let value): source = value
        }
        let options: FilterListCleanupCore.Options
        switch FilterListCleanupCore.parseOptions(body["options"]) {
        case .failure(let error): return filterListCleanupFailure(error.rawValue)
        case .success(let value): options = value
        }
        switch FilterListCleanupService.shared.preview(source, options: options) {
        case .failure(let error):
            return filterListCleanupFailure(error.rawValue)
        case .success(let preview):
            var sourcePayload: [String: Any] = [
                "kind": preview.sourceKind,
                "name": preview.sourceName,
                "bytes": preview.sourceBytes,
                "lineCount": preview.sourceLineCount,
            ]
            if let id = preview.sourceID { sourcePayload["id"] = id }
            if let path = preview.sourcePath { sourcePayload["path"] = path }

            var payload: [String: Any] = [
                "ok": true,
                "planID": preview.planID,
                "source": sourcePayload,
                "sourceKind": preview.sourceKind,
                "sourceName": preview.sourceName,
                "bytes": preview.sourceBytes,
                "lineCount": preview.sourceLineCount,
                "options": filterListCleanupOptionsPayload(preview.options),
                "stats": filterListCleanupStatsPayload(preview.report.stats),
                "samples": filterListCleanupSamplesPayload(preview.report.samples),
                "samplesTruncated": preview.report.samplesTruncated,
                "warnings": preview.report.warnings,
                "cleanedText": preview.report.cleanedText,
                "createdAt": filterListCleanupISO(preview.createdAt),
                "expiresAt": filterListCleanupISO(preview.expiresAt),
                "expiresAtEpoch": preview.expiresAt.timeIntervalSince1970,
            ]
            if let id = preview.sourceID { payload["sourceID"] = id }
            if let path = preview.sourcePath { payload["sourcePath"] = path }
            return payload
        }
    }

    /// `POST /filters/cleanup/apply`：按计划另存新 `.txt`（覆盖先 `.bak`）和/或
    /// 新建禁用的自定义本地列表；必须 `confirm: true`，源/历史/现网规则不变。
    static func filterListCleanupApply(_ body: [String: Any]) async -> [String: Any] {
        guard let rawPlanID = body["planID"] as? String else {
            return filterListCleanupFailure("invalid-input")
        }
        let planID = rawPlanID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !planID.isEmpty else { return filterListCleanupFailure("invalid-input") }

        var confirm = false
        if let rawConfirm = body["confirm"], !(rawConfirm is NSNull) {
            guard let value = rawConfirm as? Bool else {
                return filterListCleanupFailure("invalid-input")
            }
            confirm = value
        }
        guard confirm else { return filterListCleanupFailure("confirm-required") }

        if let rawOptions = body["options"], !(rawOptions is NSNull) {
            let options: FilterListCleanupCore.Options
            switch FilterListCleanupCore.parseOptions(rawOptions) {
            case .failure(let error):
                return filterListCleanupFailure(error.rawValue)
            case .success(let value):
                options = value
            }
            if let planned = FilterListCleanupService.shared.planOptions(planID),
               planned != options {
                return filterListCleanupFailure("stale-preview")
            }
        }

        var overwrite = false
        if let rawOverwrite = body["overwrite"], !(rawOverwrite is NSNull) {
            guard let value = rawOverwrite as? Bool else {
                return filterListCleanupFailure("invalid-input")
            }
            overwrite = value
        }

        var hasOutputPath = false
        var outputPath: String?
        if let rawOutput = body["outputPath"], !(rawOutput is NSNull) {
            guard let value = rawOutput as? String else {
                return filterListCleanupFailure("invalid-input")
            }
            guard !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return filterListCleanupFailure("invalid-input")
            }
            hasOutputPath = true
            outputPath = value
        }

        var wantsList = false
        var listName: String?
        if let rawList = body["saveAsCustomList"], !(rawList is NSNull) {
            if let dict = rawList as? [String: Any] {
                wantsList = true
                if let rawName = dict["name"], !(rawName is NSNull) {
                    guard let value = rawName as? String else {
                        return filterListCleanupFailure("invalid-input")
                    }
                    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                    listName = trimmed.isEmpty ? nil : value
                }
            } else if let flag = rawList as? Bool, flag {
                wantsList = true
            } else {
                return filterListCleanupFailure("invalid-input")
            }
        }

        let writeFile = !wantsList || hasOutputPath
        var result: [String: Any] = ["ok": true, "planID": planID]
        var warnings: [String] = []

        if writeFile {
            switch FilterListCleanupService.shared.applyFile(
                planID: planID, outputPath: outputPath,
                overwrite: overwrite, confirm: true) {
            case .failure(let error):
                return filterListCleanupFailure(error.rawValue)
            case .success(let saved):
                result["outputPath"] = saved.outputPath
                result["output"] = saved.outputPath
                result["path"] = saved.outputPath
                result["bytes"] = saved.bytes
                result["lineCount"] = saved.lineCount
                result["overwritten"] = saved.overwritten
                result["sourceUnchanged"] = true
                if let backup = saved.backupPath { result["backupPath"] = backup }
                warnings.append(contentsOf: saved.warnings)
            }
        }

        if wantsList {
            switch await FilterListCleanupService.shared.applyList(
                planID: planID, name: listName, confirm: true) {
            case .failure(let error):
                return filterListCleanupFailure(error.rawValue)
            case .success(let saved):
                result["listID"] = saved.listID
                result["savedListID"] = saved.listID
                result["id"] = saved.listID
                result["listName"] = saved.listName
                result["savedListName"] = saved.listName
                result["name"] = saved.listName
                result["kind"] = "local"
                result["enabled"] = false
                result["compiled"] = saved.compiled
                result["sourceUnchanged"] = true
                if let count = saved.ruleCount { result["ruleCount"] = count }
                if let warning = saved.warning { result["warning"] = warning }
                if let error = saved.compileError { result["compileError"] = error }
                warnings.append(contentsOf: saved.warnings)
            }
        }

        var seen = Set<String>()
        result["warnings"] = warnings.filter { seen.insert($0).inserted }
        return result
    }

    /// `POST /filters/cleanup/clear-plan`：丢弃内存清洗计划（不写任何文件）。
    static func filterListCleanupClearPlan(_ body: [String: Any]) -> [String: Any] {
        guard let rawPlanID = body["planID"] as? String else {
            return filterListCleanupFailure("invalid-input")
        }
        let planID = rawPlanID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !planID.isEmpty else { return filterListCleanupFailure("invalid-input") }
        switch FilterListCleanupService.shared.clearPlan(planID) {
        case .failure(let error):
            return filterListCleanupFailure(error.rawValue)
        case .success:
            return ["ok": true, "planID": planID, "cleared": true]
        }
    }

    /// 固定离屏夹具渲染（`filterlistcleanup`），由 `panelSnapshot` 按名称调用。
    static func filterListCleanupSnapshot(name: String, width: CGFloat?,
                                          height: CGFloat?) async -> [String: Any]? {
        guard name == "filterlistcleanup" else { return nil }
        let defaultSize = NSSize(width: 620, height: 620)
        let size = NSSize(width: max(360, width ?? defaultSize.width),
                          height: max(320, height ?? defaultSize.height))
        let host = NSHostingView(
            rootView: AnyView(FilterListCleanupFixtureView()
                .appAccent(AppAccent.current)
                .frame(width: size.width, height: size.height)))
        host.frame = NSRect(origin: .zero, size: size)
        host.appearance = NSApp.windows.first { $0.isVisible && $0.frame.width > 800 }?.effectiveAppearance
            ?? NSApp.effectiveAppearance
        host.layoutSubtreeIfNeeded()
        for _ in 0..<6 {
            try? await Task.sleep(for: .milliseconds(70))
            host.needsLayout = true
            host.layoutSubtreeIfNeeded()
        }
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
            return ["error": "bitmap alloc failed"]
        }
        host.cacheDisplay(in: host.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else {
            return ["error": "encode failed"]
        }
        let path = AutomationOutput.path("desire_filterlistcleanup_panel.png")
        do {
            try png.write(to: URL(fileURLWithPath: path))
        } catch {
            return ["error": "write failed"]
        }
        return ["path": path, "width": rep.pixelsWide, "height": rep.pixelsHigh]
    }
}
