import Combine
import Foundation
import WebKit

/// Context Pack 仓库（v0.9.8 件 ③-1）。
///
/// 只存捕获时的标题/来源/短摘录（≤4k/项），按浏览器档案隔离（nil = Default）。
/// 注入时统一标记 UNTRUSTED 并做注入扫描；总量 ≤12k 字符。不建向量索引、
/// 不自动摘要——首版只保证“同一批资料可复用”。
@MainActor
final class ContextPackStore: ObservableObject {
    static let shared = ContextPackStore()

    @Published private(set) var packs: [ContextPack] = []

    static let maxItems = ContextPackCore.maxItems
    static let maxExcerpt = ContextPackCore.maxExcerpt
    static let maxPromptChars = ContextPackCore.maxPromptChars
    private let saveKey = "agent.contextPacks"

    private init() {
        if let decoded = DiskStore.load([ContextPack].self, key: saveKey) {
            packs = decoded
        }
    }

    func packs(for profileID: UUID?) -> [ContextPack] {
        ContextPackCore.visible(packs, profileID: profileID)
    }

    func pack(id: UUID, for profileID: UUID?) -> ContextPack? {
        packs(for: profileID).first { $0.id == id }
    }

    @discardableResult
    func create(name: String, items: [ContextPack.Item], profileID: UUID?) -> ContextPack? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !items.isEmpty else { return nil }
        let pack = ContextPack(name: trimmed, profileID: profileID,
                               items: ContextPackCore.normalized(items))
        packs.append(pack)
        save()
        return pack
    }

    @discardableResult
    func update(id: UUID, name: String? = nil, items: [ContextPack.Item]? = nil) -> ContextPack? {
        guard let index = packs.firstIndex(where: { $0.id == id }) else { return nil }
        if let name {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { packs[index].name = trimmed }
        }
        if let items { packs[index].items = ContextPackCore.normalized(items) }
        packs[index].updatedAt = Date()
        save()
        return packs[index]
    }

    func remove(id: UUID) {
        packs.removeAll { $0.id == id }
        save()
    }

    func captureTabs(_ tabs: [Tab], name: String, profileID: UUID?) async -> ContextPack? {
        var items: [ContextPack.Item] = []
        for tab in tabs.prefix(Self.maxItems) where !tab.urlString.isEmpty {
            let title = tab.displayTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            let source = tab.urlString
            let text = await Self.pageText(of: tab)
            items.append(ContextPack.Item(
                kind: .tab,
                title: title.isEmpty ? (URL(string: source)?.host ?? "Tab") : title,
                source: source,
                excerpt: String(text.prefix(Self.maxExcerpt))))
        }
        return create(name: name, items: items, profileID: profileID)
    }

    func captureFiles(_ paths: [String], name: String, profileID: UUID?) -> ContextPack? {
        var items: [ContextPack.Item] = []
        for raw in paths.prefix(Self.maxItems) {
            let url = URL(fileURLWithPath: (raw as NSString).expandingTildeInPath)
            let title = url.lastPathComponent
            let text = DocumentText.extractPlainText(from: url, maxChars: Self.maxExcerpt) ?? ""
            items.append(ContextPack.Item(
                kind: .file,
                title: title.isEmpty ? url.path : title,
                source: url.path,
                excerpt: String(text.prefix(Self.maxExcerpt))))
        }
        return create(name: name, items: items, profileID: profileID)
    }

    /// 会话/定时任务注入块；缺失/跨档案的包跳过，空返回 nil。
    func promptBlock(ids: [UUID], profileID: UUID?) -> String? {
        let visible = packs(for: profileID)
        let selected = ids.compactMap { id in visible.first { $0.id == id } }
        return ContextPackCore.promptBlock(selected)
    }

    private func save() {
        DiskStore.save(packs, key: saveKey)
    }

    private static func pageText(of tab: Tab) async -> String {
        let fallback = tab.browser.internalPage == nil ? tab.displayTitle : ""
        return await withCheckedContinuation { continuation in
            tab.browser.webView.evaluateJavaScript(
                "document.body ? document.body.innerText.substring(0, 8000) : ''") { result, _ in
                let text = (result as? String) ?? fallback
                continuation.resume(returning: text)
            }
        }
    }
}
