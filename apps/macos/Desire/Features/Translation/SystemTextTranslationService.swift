import Combine
import Foundation
import NaturalLanguage
import Translation

/// **端上文本翻译**（v0.8.87 批 3）：给 Agent 工具与文档翻译用的通用入口——
/// Apple Translation、零 token。会话由 ContentView 根的 `.translationTask` 驱动；
/// 请求排队串行（不同语言对各自开会话），术语表占位保护与页面翻译同源。
///
/// v0.8.96 件 4：加**批量入口**（`translate(batch:)`）——字幕这类成百上千条
/// 短文本在一次会话里批量翻，按 `clientIdentifier` 回填顺序。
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
        /// 一批条目（单串入口 = 一条）；返回顺序与之一一对应。
        let items: [TranslationTermProtection.Masked]
        let source: String
        let target: String
        /// true = 只触发系统语言包下载确认（`prepareTranslation`），不翻译。
        var installOnly = false
        let continuation: CheckedContinuation<[String], Error>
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
            _ = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<[String], Error>) in
                pending.append(Pending(
                    items: [],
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
        guard let first = try await translate(batch: [text], target: target).first else {
            throw Failure.emptyResult
        }
        return first
    }

    /// 批量翻译（v0.8.96 件 4）：返回顺序与输入一一对应，空串原样返回空串。
    /// 源语言按整批文本检测（比逐条稳）；语言包未装时报 `languagePackMissing`。
    func translate(batch texts: [String], target: String? = nil) async throws -> [String] {
        let trimmed = texts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        let sample = trimmed.filter { !$0.isEmpty }.joined(separator: " ")
        guard !sample.isEmpty else { throw Failure.emptyInput }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(sample)
        guard let sourceID = recognizer.dominantLanguage?.rawValue else {
            throw Failure.cannotDetectLanguage
        }
        let targetID = resolvedTarget(sourceID: sourceID, explicit: target)
        let masked = trimmed.map {
            TranslationTermProtection.mask(
                $0, entries: TranslationGlossaryStore.shared.termEntries(for: nil))
        }

        #if DEBUG
        if SystemTranslationMock.enabled {
            let nonEmpty = masked.indices.filter { !masked[$0].text.isEmpty }
            let outs = try await SystemTranslationMock.translate(nonEmpty.map { masked[$0].text })
            var result = Array(repeating: "", count: masked.count)
            for (offset, index) in nonEmpty.enumerated() {
                result[index] = TranslationTermProtection.restore(outs[offset],
                                                                  terms: masked[index].terms)
            }
            return result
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
            pending.append(Pending(items: masked, source: sourceID, target: targetID,
                                   continuation: continuation))
            startNextIfIdle()
        }
    }

    private func resolvedTarget(sourceID: String, explicit: String?) -> String {
        if let explicit, !explicit.isEmpty {
            let fixed = Locale.Language(identifier: explicit).maximalIdentifier
            return TranslationLanguageCore.sameLanguage(sourceID, fixed) ? "en" : fixed
        }
        let preferred = Locale.preferredLanguages.first ?? "en"
        return TranslationLanguageCore.target(
            sourceIdentifier: sourceID, systemPreferred: preferred,
            fixed: TranslationTargetPreference.fixedIdentifier).identifier
    }

    func run(session: TranslationSession) async {
        guard let first = pending.first else { return }
        do {
            if first.installOnly {
                // 系统下载确认：完成（或已缓存）后返回一句话即可。
                try await session.prepareTranslation()
                pending.removeFirst()
                first.continuation.resume(returning: ["installed"])
                finishBatch()
                return
            }
            // 空串不发请求（会话不接受空 sourceText），回填时保持空。
            let nonEmpty = first.items.indices.filter { !first.items[$0].text.isEmpty }
            let requests = nonEmpty.enumerated().map { offset, index in
                TranslationSession.Request(sourceText: first.items[index].text,
                                           clientIdentifier: String(offset))
            }
            let responses = try await session.translations(from: requests)
            var byOffset: [Int: String] = [:]
            for response in responses {
                guard let id = response.clientIdentifier, let offset = Int(id) else { continue }
                byOffset[offset] = response.targetText
            }
            var out = Array(repeating: "", count: first.items.count)
            for (offset, index) in nonEmpty.enumerated() {
                guard let raw = byOffset[offset], !raw.isEmpty else {
                    throw Failure.emptyResult
                }
                out[index] = TranslationTermProtection.restore(raw, terms: first.items[index].terms)
            }
            pending.removeFirst()
            first.continuation.resume(returning: out)
        } catch {
            pending.removeFirst()
            first.continuation.resume(throwing: error)
        }
        finishBatch()
    }

    private func finishBatch() {
        isRunningRequest = false
        configuration = nil
        if pending.isEmpty == false {
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 50_000_000)
                self?.startNextIfIdle()
            }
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
