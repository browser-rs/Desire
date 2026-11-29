import Combine
import Foundation
import NaturalLanguage
import SwiftUI
import Translation
import WebKit
import os

/// **端上整页翻译**（v0.8.87 批 1）：Apple `Translation` 框架把页面块就地替换
/// 或对照回填——零 token、离线、页面内容不出本机。
///
/// 复用 `BilingualReadingService` 的块管线（`bilingual-translate.js` 的
/// collect/apply/replace/clear），区别只在翻译端：`TranslationSession` 分批
/// （8 段/批）+ 渐进回填，缓存键按 (urlKey, engine=system, 目标语言) 分。
/// 翻译会话由 SwiftUI `.translationTask(configuration:)` 驱动（同 Reader）。
@MainActor
final class SystemPageTranslationService: ObservableObject {
    static let shared = SystemPageTranslationService()

    enum Mode: String {
        case replace
        case interlinear
    }

    struct Block: Decodable {
        let id: String
        let text: String
    }
    private struct CollectResult: Decodable {
        let blocks: [Block]
    }

    /// 开着端上翻译的标签。
    @Published private(set) var activeTabIDs: Set<UUID> = []
    @Published private(set) var replaceTabIDs: Set<UUID> = []
    @Published private(set) var isRunning = false
    @Published private(set) var doneCount = 0
    @Published private(set) var totalCount = 0
    @Published private(set) var lastError: String?
    /// 语言对不可用时给"改用 AI 翻译"的提示标记（翻译条据此给按钮）。
    @Published private(set) var suggestsAI = false
    /// 语言包未安装（系统会弹下载确认）：此时不要显示成"翻译中 0/N"。
    @Published private(set) var needsLanguageDownload = false
    @Published private(set) var lastCacheHits = 0
    @Published private(set) var lastSourceLanguage = ""
    @Published private(set) var lastTargetLanguage = ""
    /// `.translationTask` 的驱动配置；非 nil 且变化时框架开新会话。
    @Published var configuration: TranslationSession.Configuration?

    private var modes: [UUID: Mode] = [:]
    private var runToken = 0
    private var pendingBlocks: [Block] = []
    private var pendingWebView: WKWebView?
    private var pendingCacheKey: String?
    private var pendingGlossary: [(term: String, translation: String)] = []
    private var pendingTarget = ""
    private var pendingSource = ""
    private var pendingTabID: UUID?
    private var pendingMode: Mode = .replace

    /// 与双语管线同一预算（块数 + 字符数双闸），长页只翻前 300 块。
    private static let maxBlocks = 300
    private static let maxChars = 1_200_000
    private static let chunkSize = 8

    private init() {}

    func isOn(tabID: UUID) -> Bool { activeTabIDs.contains(tabID) }
    func isReplace(tabID: UUID) -> Bool { replaceTabIDs.contains(tabID) }
    func mode(for tabID: UUID) -> Mode? { modes[tabID] }

    /// 开关：同模式再点 = 关；换模式 = 先停再开。与 AI 双语互斥由调用方保证。
    func toggle(webView: WKWebView, tabID: UUID, mode: Mode) {
        if activeTabIDs.contains(tabID), modes[tabID] == mode {
            stop(webView: webView, tabID: tabID)
            return
        }
        if activeTabIDs.contains(tabID) {
            stop(webView: webView, tabID: tabID)
        }
        activeTabIDs.insert(tabID)
        modes[tabID] = mode
        if mode == .replace {
            replaceTabIDs.insert(tabID)
        } else {
            replaceTabIDs.remove(tabID)
        }
        start(webView: webView, tabID: tabID, mode: mode)
    }

    func stop(webView: WKWebView, tabID: UUID) {
        activeTabIDs.remove(tabID)
        replaceTabIDs.remove(tabID)
        modes.removeValue(forKey: tabID)
        runToken += 1
        isRunning = false
        doneCount = 0
        totalCount = 0
        lastCacheHits = 0
        lastError = nil
        suggestsAI = false
        needsLanguageDownload = false
        lastSourceLanguage = ""
        lastTargetLanguage = ""
        configuration = nil
        pendingBlocks = []
        pendingWebView = nil
        pendingCacheKey = nil
        pendingGlossary = []
        webView.evaluateJavaScript(
            "window.__desireBilingualClear && window.__desireBilingualClear();",
            completionHandler: nil)
    }

    /// 导航完成后重施（WebView.didFinish 调用；缓存命中秒出）。
    func reapplyIfActive(webView: WKWebView, tabID: UUID) {
        guard activeTabIDs.contains(tabID), let mode = modes[tabID] else { return }
        start(webView: webView, tabID: tabID, mode: mode)
    }

    // MARK: - 准备（收集 → 语言检测 → 可用性 → 缓存）

    private func start(webView: WKWebView, tabID: UUID, mode: Mode) {
        runToken += 1
        let token = runToken
        isRunning = true
        lastError = nil
        suggestsAI = false
        needsLanguageDownload = false
        doneCount = 0
        totalCount = 0
        lastCacheHits = 0
        configuration = nil
        let install = UserScriptLoader.load("bilingual-translate")
        webView.evaluateJavaScript(install) { [weak self] _, _ in
            Task { @MainActor [weak self] in
                await self?.prepare(webView: webView, tabID: tabID,
                                    mode: mode, token: token)
            }
        }
    }

    private func prepare(webView: WKWebView, tabID: UUID,
                         mode: Mode, token: Int) async {
        let collect = "return window.__desireBilingualCollect({ maxBlocks: \(Self.maxBlocks), maxChars: \(Self.maxChars) });"
        let raw: Any?
        do {
            raw = try await webView.callAsyncJavaScript(
                collect, arguments: [:], in: nil, contentWorld: .page)
        } catch {
            finish(token: token, error: String(localized: "Could not read the page text"))
            return
        }
        guard runToken == token else { return }
        guard let raw,
              let data = try? JSONSerialization.data(withJSONObject: raw),
              let collected = try? JSONDecoder().decode(CollectResult.self, from: data),
              collected.blocks.isEmpty == false else {
            finish(token: token, error: String(localized: "No readable paragraphs on this page"))
            return
        }
        let blocks = collected.blocks
        totalCount = blocks.count

        let sample = blocks.prefix(3).map(\.text).joined(separator: " ")
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(sample)
        guard let sourceID = recognizer.dominantLanguage?.rawValue else {
            finish(token: token, error: String(localized: "Could not detect the page language"))
            return
        }
        let preferred = Locale.preferredLanguages.first ?? "en"
        let target = TranslationLanguageCore.target(
            sourceIdentifier: sourceID, systemPreferred: preferred,
            fixed: TranslationTargetPreference.fixedIdentifier)
        lastSourceLanguage = sourceID
        lastTargetLanguage = target.identifier
        if TranslationLanguageCore.sameLanguage(sourceID, target.identifier) {
            finish(token: token,
                   error: String(localized: "This page is already in the target language"))
            return
        }

        let host = (webView.url?.host ?? "").lowercased()
        pendingGlossary = TranslationGlossaryStore.shared.termEntries(for: host)
        pendingWebView = webView
        pendingTabID = tabID
        pendingMode = mode
        pendingTarget = target.cacheKey
        pendingSource = sourceID
        let urlKey = webView.url.map { TranslationCache.urlKey(for: $0) }
        pendingCacheKey = urlKey.map {
            TranslationCache.cacheKey(urlKey: $0, engine: "system",
                                      language: target.cacheKey)
        }

        // 缓存命中直接回填（零会话）；未命中块进翻译会话。
        let model: TranslationCache.CacheModel = pendingCacheKey.flatMap { _ in
            DiskStore.load(TranslationCache.CacheModel.self, key: TranslationCache.storeKey)
        } ?? [:]
        let page = pendingCacheKey.flatMap { model[$0] }
        let pairs = blocks.compactMap { block -> (index: Int, text: String)? in
            guard let index = Int(block.id) else { return nil }
            return (index, block.text)
        }
        let hits = TranslationCache.hits(page: page, pairs: pairs)
        var pending: [Block] = []
        if hits.isEmpty == false {
            var hitBlocks: [Block] = []
            var hitTranslations: [String] = []
            for block in blocks {
                if let index = Int(block.id), let translation = hits[index] {
                    hitBlocks.append(block)
                    hitTranslations.append(translation)
                } else {
                    pending.append(block)
                }
            }
            if hitBlocks.isEmpty == false {
                apply(blocks: hitBlocks, translations: hitTranslations,
                      webView: webView, mode: mode)
                doneCount += hitBlocks.count
                lastCacheHits = hitBlocks.count
            }
        } else {
            pending = blocks
        }
        guard runToken == token else { return }
        guard pending.isEmpty == false else {
            // 全缓存命中：不需要会话，也不该弹语言包下载。
            isRunning = false
            return
        }

        #if DEBUG
        if SystemTranslationMock.enabled {
            await runMock(blocks: pending, webView: webView, mode: mode, token: token)
            return
        }
        #endif

        // 语言对可用性（只在真有未命中块时检查）：installed 直接跑；
        // supported 未安装 → 系统会弹"下载语言以翻译"，下载完成后自动继续；
        // unsupported → 明确报错并给"改用 AI"。
        let availability = LanguageAvailability()
        let status = await availability.status(
            from: Locale.Language(identifier: sourceID),
            to: Locale.Language(identifier: target.identifier))
        guard runToken == token else { return }
        switch status {
        case .installed:
            break
        case .supported:
            needsLanguageDownload = true
        default:
            suggestsAI = true
            finish(token: token, error: String(localized: "On-device translation does not support this language pair — try AI translation instead"))
            return
        }
        pendingBlocks = pending
        var config = TranslationSession.Configuration(
            source: Locale.Language(identifier: sourceID),
            target: Locale.Language(identifier: target.identifier))
        config.invalidate()
        configuration = config
        Log.agent.info("system-translate: \(sourceID, privacy: .public) → \(target.identifier, privacy: .public), \(blocks.count) blocks, \(pending.count) pending, \(self.lastCacheHits) cached")
    }

    // MARK: - 会话（由 .translationTask 驱动）

    func run(session: TranslationSession) async {
        guard isRunning, pendingBlocks.isEmpty == false,
              let webView = pendingWebView else { return }
        let token = runToken
        let blocks = pendingBlocks
        pendingBlocks = []
        let key = pendingCacheKey
        let glossary = pendingGlossary
        var model: TranslationCache.CacheModel = key.flatMap { _ in
            DiskStore.load(TranslationCache.CacheModel.self, key: TranslationCache.storeKey)
        } ?? [:]
        var failures = 0
        var index = 0
        do {
            while index < blocks.count {
                guard runToken == token else { return }
                let chunk = Array(blocks[index..<min(index + Self.chunkSize, blocks.count)])
                let masked = chunk.map {
                    TranslationTermProtection.mask($0.text, entries: glossary)
                }
                let requests = zip(chunk, masked).map { block, item in
                    TranslationSession.Request(sourceText: item.text,
                                               clientIdentifier: block.id)
                }
                let responses = try await session.translations(from: requests)
                guard runToken == token else { return }
                var byID: [String: String] = [:]
                for response in responses {
                    if let id = response.clientIdentifier {
                        byID[id] = response.targetText
                    }
                }
                var doneBlocks: [Block] = []
                var doneTranslations: [String] = []
                for (block, item) in zip(chunk, masked) {
                    guard let raw = byID[block.id], !raw.isEmpty else {
                        failures += 1
                        continue
                    }
                    let restored = TranslationTermProtection.restore(raw, terms: item.terms)
                    doneBlocks.append(block)
                    doneTranslations.append(restored)
                }
                if doneBlocks.isEmpty == false {
                    apply(blocks: doneBlocks, translations: doneTranslations,
                          webView: webView, mode: pendingMode)
                    doneCount += doneBlocks.count
                }
                if let key, doneBlocks.isEmpty == false {
                    let results = zip(doneBlocks, doneTranslations).compactMap {
                        block, translation -> (index: Int, text: String, translation: String)? in
                        guard let index = Int(block.id) else { return nil }
                        return (index, block.text, translation)
                    }
                    model = TranslationCache.pruned(
                        TranslationCache.merged(model: model, cacheKey: key,
                                                results: results))
                    DiskStore.save(model, key: TranslationCache.storeKey)
                }
                index += Self.chunkSize
            }
            finish(token: token,
                   error: failures > 0
                       ? String(localized: "\(failures) block(s) could not be translated")
                       : nil)
        } catch {
            guard runToken == token else { return }
            finish(token: token, error: error.localizedDescription)
        }
    }

    private func apply(blocks: [Block], translations: [String],
                       webView: WKWebView, mode: Mode?) {
        let items: [[String: String]] = zip(blocks, translations).map {
            ["id": $0.0.id, "text": $0.1]
        }
        guard let data = try? JSONSerialization.data(withJSONObject: items),
              let json = String(data: data, encoding: .utf8) else { return }
        let fn = (mode ?? .replace) == .replace
            ? "__desireBilingualReplace" : "__desireBilingualApply"
        Task { @MainActor in
            _ = try? await webView.callAsyncJavaScript(
                "return window.\(fn)(\(json));",
                arguments: [:], in: nil, contentWorld: .page)
        }
    }

    #if DEBUG
    /// 假引擎路径（E2E）：同一套分块/回填/缓存/术语逻辑，不碰 TranslationSession。
    private func runMock(blocks: [Block], webView: WKWebView,
                         mode: Mode, token: Int) async {
        let key = pendingCacheKey
        let glossary = pendingGlossary
        var model: TranslationCache.CacheModel = key.flatMap { _ in
            DiskStore.load(TranslationCache.CacheModel.self, key: TranslationCache.storeKey)
        } ?? [:]
        var index = 0
        while index < blocks.count {
            guard runToken == token else { return }
            let chunk = Array(blocks[index..<min(index + Self.chunkSize, blocks.count)])
            let masked = chunk.map {
                TranslationTermProtection.mask($0.text, entries: glossary)
            }
            let translated: [String]
            do {
                translated = try await SystemTranslationMock.translate(masked.map(\.text))
            } catch {
                finish(token: token, error: error.localizedDescription)
                return
            }
            guard runToken == token else { return }
            var doneBlocks: [Block] = []
            var doneTranslations: [String] = []
            for (block, item, raw) in zip(zip(chunk, masked), translated).map({
                ($0.0.0, $0.0.1, $0.1)
            }) {
                doneBlocks.append(block)
                doneTranslations.append(
                    TranslationTermProtection.restore(raw, terms: item.terms))
            }
            apply(blocks: doneBlocks, translations: doneTranslations,
                  webView: webView, mode: mode)
            doneCount += doneBlocks.count
            if let key {
                let results = zip(doneBlocks, doneTranslations).compactMap {
                    block, translation -> (index: Int, text: String, translation: String)? in
                    guard let index = Int(block.id) else { return nil }
                    return (index, block.text, translation)
                }
                model = TranslationCache.pruned(
                    TranslationCache.merged(model: model, cacheKey: key,
                                            results: results))
                DiskStore.save(model, key: TranslationCache.storeKey)
            }
            index += Self.chunkSize
        }
        finish(token: token, error: nil)
    }
    #endif

    /// 缓存体量（翻译条/设置）：只统计 system 引擎条目。
    static func cacheSummary() -> (pages: Int, blocks: Int, chars: Int) {
        let model = DiskStore.load(TranslationCache.CacheModel.self,
                                   key: TranslationCache.storeKey) ?? [:]
        return TranslationCache.summary(of: model, engine: "system")
    }

    private func finish(token: Int, error: String?) {
        guard runToken == token else { return }
        isRunning = false
        configuration = nil
        pendingBlocks = []
        lastError = error
        if error == nil {
            totalCount = max(doneCount, 0)
        }
    }
}
