import Combine
import Foundation
import NaturalLanguage
import Translation

/// **端上文本翻译**（v0.8.87 批 3）：给 Agent 工具与文档翻译用的通用入口——
/// Apple Translation、零 token。会话由 ContentView 根的 `.translationTask` 驱动；
/// 请求排队串行（不同语言对各自开会话），术语表占位保护与页面翻译同源。
@MainActor
final class SystemTextTranslationService: ObservableObject {
    static let shared = SystemTextTranslationService()

    enum Failure: LocalizedError {
        case emptyInput
        case cannotDetectLanguage
        case unsupportedPair
        case languagePackMissing
        case emptyResult

        var errorDescription: String? {
            switch self {
            case .emptyInput:
                return "Nothing to translate"
            case .cannotDetectLanguage:
                return "Could not detect the language"
            case .unsupportedPair:
                return "On-device translation does not support this language pair — use the AI translator instead"
            case .languagePackMissing:
                return "The on-device language pack is not installed — translate a page once and confirm the system download first"
            case .emptyResult:
                return "Empty translation result"
            }
        }
    }

    private struct Pending {
        let masked: TranslationTermProtection.Masked
        let source: String
        let target: String
        /// true = 只触发系统语言包下载确认（`prepareTranslation`），不翻译。
        var installOnly = false
        let continuation: CheckedContinuation<String, Error>
    }

    enum PackAvailability: String {
        case installed
        case downloadable
        case unsupported
    }

    /// 语言包状态（设置页展示/下载入口共用）。
    func packAvailability(source: String, target: String) async -> PackAvailability {
        let status = await LanguageAvailability().status(
            from: Locale.Language(identifier: source),
            to: Locale.Language(identifier: target))
        switch status {
        case .installed: return .installed
        case .supported: return .downloadable
        default: return .unsupported
        }
    }

    /// 主动触发语言包下载确认（设置页按钮）。已安装直接返回；不支持报错。
    func prepareLanguagePack(source: String, target: String) async throws {
        switch await packAvailability(source: source, target: target) {
        case .installed:
            return
        case .unsupported:
            throw Failure.unsupportedPair
        case .downloadable:
            _ = try await withCheckedThrowingContinuation { continuation in
                pending.append(Pending(
                    masked: TranslationTermProtection.Masked(text: "", terms: []),
                    source: source, target: target, installOnly: true,
                    continuation: continuation))
                startNextIfIdle()
            }
        }
    }

    /// `.translationTask` 驱动配置（ContentView 根挂载）。
    @Published var configuration: TranslationSession.Configuration?
    private var pending: [Pending] = []
    private var isRunningRequest = false

    private init() {}

    /// 翻译一段文本。`target` 为空 = 跟随系统语言（与页面/Reader 同规则）。
    func translate(_ text: String, target: String? = nil) async throws -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw Failure.emptyInput }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(trimmed)
        guard let sourceID = recognizer.dominantLanguage?.rawValue else {
            throw Failure.cannotDetectLanguage
        }
        let targetID: String
        if let target, !target.isEmpty {
            let fixed = Locale.Language(identifier: target).maximalIdentifier
            targetID = TranslationLanguageCore.sameLanguage(sourceID, fixed) ? "en" : fixed
        } else {
            let preferred = Locale.preferredLanguages.first ?? "en"
            targetID = TranslationLanguageCore.target(
                sourceIdentifier: sourceID, systemPreferred: preferred,
                fixed: TranslationTargetPreference.fixedIdentifier).identifier
        }
        let masked = TranslationTermProtection.mask(
            trimmed,
            entries: TranslationGlossaryStore.shared.termEntries(for: nil))

        #if DEBUG
        if SystemTranslationMock.enabled {
            let out = (try await SystemTranslationMock.translate([masked.text])).first ?? ""
            return TranslationTermProtection.restore(out, terms: masked.terms)
        }
        #endif

        let availability = LanguageAvailability()
        let status = await availability.status(
            from: Locale.Language(identifier: sourceID),
            to: Locale.Language(identifier: targetID))
        switch status {
        case .installed:
            break
        case .supported:
            throw Failure.languagePackMissing
        default:
            throw Failure.unsupportedPair
        }
        return try await withCheckedThrowingContinuation { continuation in
            pending.append(Pending(masked: masked, source: sourceID,
                                   target: targetID, continuation: continuation))
            startNextIfIdle()
        }
    }

    func run(session: TranslationSession) async {
        guard let first = pending.first else { return }
        do {
            if first.installOnly {
                // 系统下载确认：完成（或已缓存）后返回一句话即可。
                try await session.prepareTranslation()
                pending.removeFirst()
                first.continuation.resume(returning: "installed")
                isRunningRequest = false
                configuration = nil
                if pending.isEmpty == false {
                    try? await Task.sleep(nanoseconds: 50_000_000)
                    startNextIfIdle()
                }
                return
            }
            let responses = try await session.translations(from: [
                TranslationSession.Request(sourceText: first.masked.text,
                                           clientIdentifier: "text"),
            ])
            guard let raw = responses.first?.targetText, !raw.isEmpty else {
                throw Failure.emptyResult
            }
            pending.removeFirst()
            first.continuation.resume(
                returning: TranslationTermProtection.restore(raw, terms: first.masked.terms))
        } catch {
            pending.removeFirst()
            first.continuation.resume(throwing: error)
        }
        isRunningRequest = false
        configuration = nil
        if pending.isEmpty == false {
            try? await Task.sleep(nanoseconds: 50_000_000)
            startNextIfIdle()
        }
    }

    private func startNextIfIdle() {
        guard isRunningRequest == false, let first = pending.first else { return }
        isRunningRequest = true
        var config = TranslationSession.Configuration(
            source: Locale.Language(identifier: first.source),
            target: Locale.Language(identifier: first.target))
        config.invalidate()
        configuration = config
    }
}
