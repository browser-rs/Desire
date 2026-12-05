import Combine
import Foundation
import NaturalLanguage

/// 字幕翻译任务（v0.8.96 件 4）：长任务模式——立刻返回任务 id，译文写进新的
/// 文字轨（默认排在主轨上方），完成时追加会话备注 + 通知。
///
/// 语言包未装时**不替你下载**（报错说明，设置页有下载入口）；逐条缓存
/// （文本哈希 + 语言对）落盘，重跑不重复请求。
@MainActor
final class SubtitleTranslationJobs: ObservableObject {
    struct Job: Identifiable {
        let id: UUID
        var state: String          // running / done / failed / cancelled
        var done: Int
        var total: Int
        var trackID: UUID?
        var target: String
        var error: String?
    }

    enum Failure: LocalizedError {
        case noSubtitleTrack
        case sameLanguage(String)
        case languagePackMissing(String)

        var errorDescription: String? {
            switch self {
            case .noSubtitleTrack:
                return String(localized: "There is no subtitle track to translate.")
            case .sameLanguage(let language):
                return String(localized: "The subtitles are already in \(language).")
            case .languagePackMissing(let language):
                return String(localized: "The on-device language pack for \(language) is not installed — download it in Settings → Translation first.")
            }
        }
    }

    static let shared = SubtitleTranslationJobs()

    @Published private(set) var jobs: [UUID: Job] = [:]

    private var tasks: [UUID: Task<Void, Never>] = [:]
    private var cache: [String: String] = [:]
    private static let cacheKey = "videopro.subtitleTranslations"
    private static let cacheLimit = 4000

    private init() {
        cache = DiskStore.load([String: String].self, key: Self.cacheKey) ?? [:]
    }

    func status(id: UUID) -> Job? { jobs[id] }

    var activeJob: Job? { jobs.values.first { $0.state == "running" } }

    /// 开始翻译一条文字轨。`trackID` 为空 = 第一条文字轨；`target` 为空 = 跟随
    /// 页面翻译的目标语言偏好。返回任务 id（没有可翻的条目 → nil）。
    @discardableResult
    func start(store: VideoEditorStore, trackID: UUID?, target: String?) -> UUID? {
        guard let trackID = trackID ?? store.textTracks.first?.id else { return nil }
        let rows = store.subtitleRows(trackID: trackID)
        guard !rows.isEmpty else { return nil }
        let baseStyle = store.textTrackStyle(trackID: trackID)
        let explicit = target?.trimmingCharacters(in: .whitespacesAndNewlines)
        let id = UUID()
        jobs[id] = Job(id: id, state: "running", done: 0, total: rows.count,
                       trackID: nil, target: explicit ?? "", error: nil)
        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                // 源语言：整轨抽样检测（比逐条稳）。
                let sample = rows.prefix(20).map(\.text).joined(separator: " ")
                let recognizer = NLLanguageRecognizer()
                recognizer.processString(sample)
                guard let source = recognizer.dominantLanguage?.rawValue else {
                    throw SystemTextTranslationService.Failure.cannotDetectLanguage
                }
                let targetID = self.resolvedTarget(source: source, explicit: explicit)
                guard !TranslationLanguageCore.sameLanguage(source, targetID) else {
                    throw Failure.sameLanguage(source)
                }
                self.jobs[id]?.target = targetID
                #if DEBUG
                let mocked = SystemTranslationMock.enabled
                #else
                let mocked = false
                #endif
                if !mocked {
                    let pack = await SystemTextTranslationService.shared.packAvailability(
                        source: source, target: targetID)
                    guard pack == .installed else {
                        throw Failure.languagePackMissing(targetID)
                    }
                }
                var translated = [String?](repeating: nil, count: rows.count)
                var missing: [Int] = []
                for (index, row) in rows.enumerated() {
                    if let hit = self.cache[SubtitleTranslationCore.cacheKey(row.text, target: targetID)] {
                        translated[index] = hit
                    } else {
                        missing.append(index)
                    }
                }
                self.jobs[id]?.done = rows.count - missing.count
                for batch in SubtitleTranslationCore.batches(count: missing.count, limit: 40) {
                    if Task.isCancelled { throw CancellationError() }
                    let indices = Array(missing[batch])
                    let outs = try await SystemTextTranslationService.shared.translate(
                        batch: indices.map { rows[$0].text }, target: targetID)
                    for (offset, index) in indices.enumerated() where offset < outs.count {
                        translated[index] = outs[offset]
                        self.cache[SubtitleTranslationCore.cacheKey(rows[index].text,
                                                                    target: targetID)] = outs[offset]
                    }
                    self.jobs[id]?.done = (self.jobs[id]?.done ?? 0) + indices.count
                }
                let result = zip(rows, translated).compactMap { row, text -> SubtitleRow? in
                    guard let text else { return nil }
                    return SubtitleRow(id: UUID(), start: row.start, end: row.end, text: text)
                }
                guard result.count == rows.count else {
                    throw SystemTextTranslationService.Failure.emptyResult
                }
                guard let newTrack = store.addSubtitleTrack(
                    named: String(localized: "Translation") + " · " + targetID,
                    rows: result,
                    style: SubtitleTranslationCore.translatedStyle(from: baseStyle)) else {
                    throw Failure.noSubtitleTrack
                }
                self.saveCache()
                self.jobs[id]?.state = "done"
                self.jobs[id]?.trackID = newTrack
                AgentScheduler.shared.deliveryTarget?.appendExternalNote(
                    "Translated \(rows.count) subtitle cues to \(targetID) in a new text track")
                ProactiveNotificationStore.shared.deliver(
                    title: String(localized: "Subtitles translated"),
                    body: "\(rows.count) cues → \(targetID)",
                    tier: .routine)
            } catch is CancellationError {
                self.jobs[id]?.state = "cancelled"
            } catch {
                self.jobs[id]?.state = "failed"
                self.jobs[id]?.error = error.localizedDescription
                ProactiveNotificationStore.shared.deliver(
                    title: String(localized: "Subtitle translation failed"),
                    body: error.localizedDescription,
                    tier: .routine)
            }
            self.tasks[id] = nil
        }
        tasks[id] = task
        return id
    }

    func cancel(id: UUID) {
        tasks[id]?.cancel()
        if jobs[id]?.state == "running" {
            jobs[id]?.state = "cancelled"
        }
    }

    private func resolvedTarget(source: String, explicit: String?) -> String {
        if let explicit, !explicit.isEmpty {
            return Locale.Language(identifier: explicit).maximalIdentifier
        }
        let preferred = Locale.preferredLanguages.first ?? "en"
        return TranslationLanguageCore.target(
            sourceIdentifier: source, systemPreferred: preferred,
            fixed: TranslationTargetPreference.fixedIdentifier).identifier
    }

    private func saveCache() {
        if cache.count > Self.cacheLimit { cache = [:] }
        DiskStore.save(cache, key: Self.cacheKey)
    }
}
