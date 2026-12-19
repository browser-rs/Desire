import Foundation

/// 技能使用效果报告桥（v0.9.44 A-15）：只读报告预览、三文件包导出与只读核验。
///
/// 路由（由 `AutomationServer.swift` 登记）：
/// - `GET /skills/effect-report` → `skillEffectReportPreview(query)`
/// - `POST /skills/effect-report/export` `{directory, overwrite?}` →
///   `skillEffectReportExport(body)`
/// - `POST /skills/effect-report/verify` `{path}` → `skillEffectReportVerify(body)`
///
/// 返回内容只含白名单字段（name/count/observedSamples/successes/failures/
/// successRate/health/recentFailureStreak/lastUsedAt/topTools）；绝不返回
/// triggers、原始用户文本、lastUsedConversationId 或会话正文；不写 usage/技能/配置。
/// 离屏快照名：`skilleffectreport`（`SkillEffectReportFixtureView`）。
extension AutomationServer {
    private static func skillEffectReportFailure(
        _ error: SkillEffectReportCore.Failure) -> [String: Any] {
        ["ok": false, "code": error.rawValue, "error": "Error: \(error.rawValue)"]
    }

    /// `GET /skills/effect-report`
    static func skillEffectReportPreview(_ query: [String: Any]) -> [String: Any] {
        _ = query
        return SkillEffectReportService.preview()
    }

    /// `POST /skills/effect-report/export` `{directory, overwrite?}`
    static func skillEffectReportExport(_ body: [String: Any]) -> [String: Any] {
        guard let directory = Self.string(body, "directory"),
              !directory.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return skillEffectReportFailure(.invalidInput)
        }
        let overwrite = body["overwrite"] as? Bool ?? false
        switch SkillEffectReportService.export(directory: directory, overwrite: overwrite) {
        case .failure(let error):
            return skillEffectReportFailure(error)
        case .success(let receipt):
            return receipt.bridgeJSON
        }
    }

    /// `POST /skills/effect-report/verify` `{path}`
    static func skillEffectReportVerify(_ body: [String: Any]) -> [String: Any] {
        guard let path = Self.string(body, "path"),
              !path.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return skillEffectReportFailure(.invalidInput)
        }
        return SkillEffectReportService.verify(path: path)
    }
}
