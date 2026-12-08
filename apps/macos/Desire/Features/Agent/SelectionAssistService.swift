import Combine
import Foundation
import NaturalLanguage
import Translation

/// 划词就地卡的**流式旁路调用**（v0.7.25 旗舰）：不产生会话消息、不占 Agent
/// 回合——旁路档案（bypassPreferences）优先，流式 delta 直接进卡片。
/// 用量经 `onUsage` 上报（v0.8.91 件 8 起全部调用方都记账：划词卡/桥端点记
/// `selectionAssist`、阅读摘要记 `readerSummary`、截图 OCR 翻译记 `ocrTranslation`）。
@MainActor
enum SelectionAssistService {
    /// 流式跑一次；`onDelta` 逐段回调（主 actor）；返回最终全文。
    /// 错误如实抛出（卡片显示失败态 + 一键转面板）。
    static func stream(text: String, mode: SelectionAssistMode,
                       onDelta: @MainActor (String) -> Void,
                       onUsage: (@MainActor (Int, Int, String?) -> Void)? = nil) async throws -> String {
        try await stream(text: text,
                   systemPrompt: SelectionAssistMode.systemPrompt(for: mode),
                   userPrompt: SelectionAssistMode.userPrompt(for: text, mode: mode),
                   onDelta: onDelta, onUsage: onUsage)
    }

    /// 复用同一旁路管道的自定义提示版本（v0.8.6：阅读模式 AI 摘要——
    /// 不属于划词模式枚举，但档案选择/流解析/用量上报完全一致）。
    static func stream(text: String,
                       systemPrompt: String,
                       userPrompt: String,
                       onDelta: @MainActor (String) -> Void,
                       onUsage: (@MainActor (Int, Int, String?) -> Void)? = nil) async throws -> String {
        guard let prefs = AppState.live?.aiPreference else {
            throw NSError(domain: "SelectionAssist", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "Agent 配置未就绪"])
        }
        let sidePrefs = prefs.bypassPreferences() ?? prefs
        let messages = [
            AgentMessage(role: .system, content: systemPrompt),
            AgentMessage(role: .user, content: userPrompt),
        ]
        var output = ""
        var usagePrompt = 0
        var usageCompletion = 0
        var reportedModel: String?
        for try await event in AgentStreamWatchdog.wrap(sidePrefs.provider.stream(messages: messages, tools: [], prefs: sidePrefs)) {
            switch event {
            case .text(let delta):
                output += delta
                onDelta(output)
            case .usage(let prompt, let completion):
                usagePrompt = prompt
                usageCompletion = completion
            case .model(let name):
                reportedModel = name
            default:
                break
            }
        }
        if usagePrompt > 0 || usageCompletion > 0 {
            onUsage?(usagePrompt, usageCompletion, reportedModel)
        }
        let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw NSError(domain: "SelectionAssist", code: 2,
                          userInfo: [NSLocalizedDescriptionKey: "模型没有返回内容"])
        }
        return trimmed
    }
}

/// 卡片状态机（View 层只渲染它）。取消语义：新一次 run 自动取消上一次。
@MainActor
final class SelectionAssistCardModel: ObservableObject {
    enum Phase: Equatable {
        case idle
        case streaming
        case done
        case failed(String)
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var text = ""
    @Published private(set) var mode: SelectionAssistMode = .explain
    @Published private(set) var sourceText = ""

    /// 就地改写（v0.9.4 件 3-1）：预览 → 应用 → 撤销 的卡片状态。
    enum ApplyState: Equatable {
        case idle
        case applied
        case undone
        case rejected(String)
    }

    @Published private(set) var applyState: ApplyState = .idle
    @Published private(set) var rewritePreset: SelectionRewritePreset = .polish
    @Published var rewriteInstruction = ""
    private var rewriteTask: Task<Void, Never>?

    private var task: Task<Void, Never>?

    /// 本机翻译（v0.8.87）：由卡片的 .translationTask 驱动；零 token。
    @Published var localConfiguration: TranslationSession.Configuration?
    private var pendingLocalText = ""
    private var pendingGlossary: [(term: String, translation: String)] = []

    var isActive: Bool { phase == .streaming }

    /// 划词本机翻译：语言对可用 → 开会话；不支持 → 明确错误（AI 入口仍在）。
    func runLocal(_ source: String) {
        let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        task?.cancel()
        localConfiguration = nil
        sourceText = trimmed
        mode = .translate
        text = ""
        phase = .streaming
        let preferred = Locale.preferredLanguages.first ?? "en"
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(trimmed)
        guard let sourceID = recognizer.dominantLanguage?.rawValue else {
            phase = .failed(String(localized: "Could not detect the language"))
            return
        }
        let target = TranslationLanguageCore.target(
            sourceIdentifier: sourceID, systemPreferred: preferred,
            fixed: TranslationTargetPreference.fixedIdentifier)
        pendingLocalText = trimmed
        pendingGlossary = TranslationGlossaryStore.shared.termEntries(for: nil)
        #if DEBUG
        if SystemTranslationMock.enabled {
            let masked = TranslationTermProtection.mask(trimmed,
                                                        entries: pendingGlossary)
            Task { @MainActor [weak self] in
                guard let self else { return }
                let out = (try? await SystemTranslationMock.translate([masked.text]))?.first
                guard let out else {
                    self.phase = .failed(String(localized: "Translation failed"))
                    return
                }
                self.text = TranslationTermProtection.restore(out, terms: masked.terms)
                self.phase = .done
            }
            return
        }
        #endif
        let availability = LanguageAvailability()
        Task { @MainActor [weak self] in
            guard let self else { return }
            let status = await availability.status(
                from: Locale.Language(identifier: sourceID),
                to: Locale.Language(identifier: target.identifier))
            switch status {
            case .installed, .supported:
                if status == .supported {
                    text = String(localized: "Confirm the language download in the system prompt — translation continues automatically")
                }
                var config = TranslationSession.Configuration(
                    source: Locale.Language(identifier: sourceID),
                    target: Locale.Language(identifier: target.identifier))
                config.invalidate()
                localConfiguration = config
            default:
                phase = .failed(String(localized: "On-device translation does not support this language pair — try AI translation instead"))
            }
        }
    }

    func runLocalTranslation(session: TranslationSession) async {
        let masked = TranslationTermProtection.mask(pendingLocalText,
                                                    entries: pendingGlossary)
        do {
            let responses = try await session.translations(from: [
                TranslationSession.Request(sourceText: masked.text,
                                           clientIdentifier: "selection"),
            ])
            guard let raw = responses.first?.targetText, !raw.isEmpty else {
                phase = .failed(String(localized: "Translation failed"))
                return
            }
            text = TranslationTermProtection.restore(raw, terms: masked.terms)
            phase = .done
        } catch {
            if (error as? CancellationError) != nil { return }
            phase = .failed(error.localizedDescription)
        }
    }

    /// `mode == nil` = 自动判定（解释入口）。空文本忽略。
    func run(_ source: String, mode requested: SelectionAssistMode? = nil) {
        let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let resolved = requested ?? SelectionAssistMode.detect(trimmed)
        task?.cancel()
        sourceText = trimmed
        mode = resolved
        text = ""
        phase = .streaming
        task = Task { @MainActor [weak self] in
            do {
                let final = try await SelectionAssistService.stream(
                    text: trimmed, mode: resolved,
                    onDelta: { partial in self?.text = partial },
                    onUsage: { prompt, completion, model in
                        // 划词卡成本入账（v0.7.26）：记到会话内最近助手消息的旁路属性。
                        guard let app = AppState.live, let session = AgentScheduler.shared.deliveryTarget else { return }
                        _ = app
                        session.attributeAssistantBypassUsage(
                            kind: "selectionAssist", prompt: prompt,
                            completion: completion, model: model)
                    }
                )
                guard let self, !Task.isCancelled else { return }
                self.text = final
                self.phase = .done
            } catch {
                guard let self, !Task.isCancelled else { return }
                if (error as? URLError)?.code == .cancelled { return }
                self.phase = .failed(error.localizedDescription)
            }
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
        rewriteTask?.cancel()
        rewriteTask = nil
        if phase == .streaming { phase = .idle }
    }

    /// 就地改写：与解释/翻译共用旁路流；提示词带预设/自由要求。
    /// 换预设或改要求都重新预览，已经应用过的内容不回滚（撤销走 onUndo）。
    func runRewrite(_ source: String, preset: SelectionRewritePreset? = nil,
                    instruction: String? = nil) {
        let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let preset { rewritePreset = preset }
        if let instruction { rewriteInstruction = instruction }
        task?.cancel()
        rewriteTask?.cancel()
        sourceText = trimmed
        mode = .rewrite
        text = ""
        phase = .streaming
        applyState = .idle
        let goal = rewriteInstruction.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedInstruction = goal.isEmpty ? rewritePreset.instruction : goal
        rewriteTask = Task { @MainActor [weak self] in
            do {
                let final = try await SelectionAssistService.stream(
                    text: trimmed,
                    systemPrompt: SelectionEditCore.systemPrompt(),
                    userPrompt: SelectionEditCore.userPrompt(text: trimmed,
                                                            instruction: resolvedInstruction),
                    onDelta: { partial in self?.text = partial },
                    onUsage: { prompt, completion, model in
                        AgentScheduler.shared.deliveryTarget?.attributeAssistantBypassUsage(
                            kind: "selectionRewrite", prompt: prompt,
                            completion: completion, model: model)
                    })
                guard let self, !Task.isCancelled else { return }
                self.text = final
                self.phase = .done
            } catch {
                guard let self, !Task.isCancelled else { return }
                if (error as? URLError)?.code == .cancelled { return }
                self.phase = .failed(error.localizedDescription)
            }
        }
    }

    func setRewritePreset(_ preset: SelectionRewritePreset) {
        guard preset != rewritePreset else { return }
        rewritePreset = preset
        runRewrite(sourceText)
    }

    func markRewriteApplied() { applyState = .applied }
    func markRewriteUndone() { applyState = .undone }
    func markRewriteRejected(_ reason: String) { applyState = .rejected(reason) }
    func clearRewriteResult() { applyState = .idle }

    func reset() {
        cancel()
        phase = .idle
        text = ""
        sourceText = ""
        applyState = .idle
        rewriteInstruction = ""
    }
}
