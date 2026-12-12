import Combine
import CryptoKit
import Foundation

/// 页面批注（0.3.7）：划选高亮的持久化存储。每页一个桶（URL 归一化
/// 后哈希为 DiskStore key），高亮记录 {text, colorIndex, createdAt}——
/// 锚定用**文本**而非 XPath（动态页面 XPath 不可靠；恢复时按文本
/// 查找首次出现处包裹）。
@MainActor
final class AnnotationStore: ObservableObject {
    static let shared = AnnotationStore()

    /// 高亮色板（与 SelectionAIBar 的色点一一对应）。
    static let palette: [String] = ["yellow", "green", "blue", "pink"]

    @Published private(set) var pageHighlights: [String: [PageHighlight]] = [:]

    struct PageHighlight: Codable, Identifiable {
        let id: UUID
        let url: String
        let text: String
        var colorIndex: Int
        let createdAt: Date
        /// 跨节点锚点（v0.9.19 ③-2）：quote 前后的 40 字符上下文；旧记录 nil。
        var prefix: String? = nil
        var suffix: String? = nil
        /// 用户备注（右键菜单可编辑）。
        var note: String? = nil
    }

    private init() {}

    static func bucketKey(for url: String) -> String {
        let normalized = URL(string: url).map { "\($0.host ?? "")\($0.path)" } ?? url
        let digest = SHA256.hash(data: Data(normalized.utf8))
        return "annotations." + digest.map { String(format: "%02x", $0) }.prefix(16).joined()
    }

    func highlights(for url: String) -> [PageHighlight] {
        let key = Self.bucketKey(for: url)
        if let cached = pageHighlights[key] { return cached }
        let loaded = DiskStore.load([PageHighlight].self, key: key) ?? []
        pageHighlights[key] = loaded
        return loaded
    }

    /// R2-13：didFinish 热路径用的变体——DiskStore.load 是同步 IO，挪到
    /// 后台任务执行（缓存命中时同步返回）。结果照常写缓存。
    func highlightsInBackground(for url: String) async -> [PageHighlight] {
        let key = Self.bucketKey(for: url)
        if let cached = pageHighlights[key] { return cached }
        let keyCopy = key
        let loaded = await Task.detached(priority: .utility) {
            DiskStore.load([PageHighlight].self, key: keyCopy) ?? []
        }.value
        pageHighlights[key] = loaded
        return loaded
    }

    @discardableResult
    func add(url: String, text: String, colorIndex: Int, id: UUID = UUID(),
             prefix: String? = nil, suffix: String? = nil,
             note: String? = nil, title: String = "") -> PageHighlight {
        let highlight = PageHighlight(id: id, url: url, text: text,
                                      colorIndex: max(0, min(colorIndex, Self.palette.count - 1)),
                                      createdAt: Date(), prefix: prefix, suffix: suffix,
                                      note: note)
        let key = Self.bucketKey(for: url)
        var list = pageHighlights[key] ?? []
        // 同页同文本重复划选 → 更新颜色而不是追加。
        list.removeAll { $0.text == text }
        list.append(highlight)
        pageHighlights[key] = list
        DiskStore.save(list, key: key)
        // 进摘录库（v0.9.19 ③-2）：网页高亮与阅读模式/PDF 同一条融合管线。
        let host = URL(string: url)?.host ?? url
        _ = ExcerptStore.shared.add(kind: .webHighlight,
                                    title: title.isEmpty ? host : title,
                                    source: url, content: text, note: note)
        return highlight
    }

    /// 只补锚点/备注（JS 侧恢复时回传的上下文；用户手划高亮走这条路）。
    func setAnchors(id: UUID, url: String, prefix: String?, suffix: String?) {
        let key = Self.bucketKey(for: url)
        guard var list = pageHighlights[key],
              let index = list.firstIndex(where: { $0.id == id }) else { return }
        if let prefix { list[index].prefix = prefix }
        if let suffix { list[index].suffix = suffix }
        pageHighlights[key] = list
        DiskStore.save(list, key: key)
    }

    @discardableResult
    func update(id: UUID, url: String, colorIndex: Int? = nil,
                note: String? = nil) -> PageHighlight? {
        let key = Self.bucketKey(for: url)
        guard var list = pageHighlights[key],
              let index = list.firstIndex(where: { $0.id == id }) else { return nil }
        if let colorIndex {
            list[index].colorIndex = max(0, min(colorIndex, Self.palette.count - 1))
        }
        if let note { list[index].note = note }
        pageHighlights[key] = list
        DiskStore.save(list, key: key)
        // 同步摘录备注（按来源 + 原文找同一条；颜色在页面上体现）。
        if let note {
            for excerpt in ExcerptStore.shared.excerpts
            where excerpt.kind == .webHighlight && excerpt.source == url
                && excerpt.content == list[index].text {
                ExcerptStore.shared.updateNote(id: excerpt.id, note: note)
                break
            }
        }
        return list[index]
    }

    func remove(id: UUID, url: String) {
        let key = Self.bucketKey(for: url)
        var list = pageHighlights[key] ?? []
        let removed = list.first { $0.id == id }
        list.removeAll { $0.id == id }
        pageHighlights[key] = list
        DiskStore.save(list, key: key)
        if let removed {
            for excerpt in ExcerptStore.shared.excerpts
            where excerpt.kind == .webHighlight && excerpt.source == url
                && excerpt.content == removed.text {
                ExcerptStore.shared.remove(id: excerpt.id)
                break
            }
        }
    }

    /// Agent/导出用：当前页全部高亮的纯文本。
    func exportText(for url: String) -> String {
        let list = highlights(for: url)
        guard !list.isEmpty else { return "" }
        return list.enumerated().map { i, h in
            "[\(i + 1)] (color: \(Self.palette[min(h.colorIndex, Self.palette.count - 1)])) \(h.text)"
        }.joined(separator: "\n")
    }
}
