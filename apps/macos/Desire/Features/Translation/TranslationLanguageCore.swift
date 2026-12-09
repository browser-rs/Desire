import Foundation

/// 翻译目标语言判定（v0.8.87 批 1）：与 Reader（v0.8.43）同规则——
/// 目标 = 系统首选语言；正文已是该语言则翻成英文。纯逻辑进 tests/run.sh。
///
/// 只接受字符串标识（`NLLanguageRecognizer` 的 rawValue / `Locale` 标识），
/// 不依赖 NaturalLanguage / Translation，便于 harness 覆盖。
nonisolated enum TranslationLanguageCore {

    /// - Parameters:
    ///   - sourceIdentifier: 源语言标识（如 "en" / "zh-Hans" / "ja"），nil = 未检出。
    ///   - systemPreferred: 系统首选语言标识（`Locale.preferredLanguages.first`）。
    /// - Returns: 目标语言标识与缓存键（缓存键用完整标识，避免 zh-Hans/zh-Hant
    ///   在缓存里互相串）。
    static func target(sourceIdentifier: String?,
                       systemPreferred: String,
                       fixed: String? = nil) -> (identifier: String, cacheKey: String) {
        // 固定目标（v0.8.87）：源文已是目标语言 → 英文兜底（同"系统语言"规则）。
        if let fixed, fixed.isEmpty == false, fixed != "system" {
            let fixedID = Locale.Language(identifier: fixed).maximalIdentifier
            if let sourceIdentifier, sameLanguage(sourceIdentifier, fixedID) {
                return ("en", "en")
            }
            return (fixedID, fixedID)
        }
        let system = Locale.Language(identifier: systemPreferred)
        let systemCode = system.languageCode?.identifier
        let sourceCode = sourceIdentifier
            .map { Locale.Language(identifier: $0).languageCode?.identifier }
            ?? nil
        if let sourceCode, let systemCode, sourceCode == systemCode {
            return ("en", "en")
        }
        return (systemPreferred, systemPreferred)
    }

    /// 两个语言标识是否同一种语言（用于"源 == 目标 → 不翻译"守卫）。
    /// 语言码相同还要看 script：zh-Hans / zh-Hant 是不同目标语言。
    static func sameLanguage(_ a: String?, _ b: String?) -> Bool {
        guard let a, let b else { return false }
        let left = Locale.Language(identifier: a)
        let right = Locale.Language(identifier: b)
        guard let leftCode = left.languageCode?.identifier,
              leftCode == right.languageCode?.identifier else { return false }
        if let leftScript = left.script?.identifier,
           let rightScript = right.script?.identifier,
           leftScript != rightScript {
            return false
        }
        return true
    }

    // MARK: - Reader 工具栏目标（v0.9.6 件 ①）

    /// 工具栏可选目标；"" = 跟随系统。只接受白名单，避免任意 BCP-47 写进偏好
    /// 后 Reader 去等一个系统根本没有的翻译语言包。
    static let readerTargets = ["", "zh-Hans", "zh-Hant", "en", "ja"]

    /// 归一化 Reader 目标：nil/空/system → ""；白名单原样；其它 → nil（非法）。
    static func normalizedReaderTarget(_ raw: String?) -> String? {
        let trimmed = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed.lowercased() == "system" { return "" }
        return readerTargets.contains(trimmed) ? trimmed : nil
    }
}
