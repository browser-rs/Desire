import Foundation

/// Context Pack（v0.9.8 件 ③-1）：用户选中的标签页/文件保存成可复用上下文包。
/// 只存捕获时的标题、来源与短摘录，不存整页快照；按浏览器档案隔离（nil = Default）。
nonisolated struct ContextPack: Identifiable, Codable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable {
        case tab, file, text, url
    }

    struct Item: Codable, Equatable, Sendable {
        var kind: Kind
        var title: String
        var source: String
        var excerpt: String
        var capturedAt: Date

        init(kind: Kind, title: String, source: String,
             excerpt: String, capturedAt: Date = Date()) {
            self.kind = kind
            self.title = title
            self.source = source
            self.excerpt = excerpt
            self.capturedAt = capturedAt
        }
    }

    let id: UUID
    var name: String
    var createdAt: Date
    var updatedAt: Date
    /// 所属浏览器档案（nil = Default）。旧文件缺键安全。
    var profileID: UUID?
    var items: [Item]

    init(id: UUID = UUID(), name: String, createdAt: Date = Date(),
         updatedAt: Date = Date(), profileID: UUID? = nil, items: [Item] = []) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.profileID = profileID
        self.items = items
    }
}
