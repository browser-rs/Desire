import Foundation

struct PasswordEntry: Identifiable {
    let id: UUID
    var domain: String
    var username: String
    var password: String
    var createdAt: Date
    /// 最近改密（或本版本首次记录）的时间（v0.9.19 F1）：钥匙串条目没有这个
    /// 属性，由 `PasswordStore` 从本地摘要状态补上；nil = 还没有记录。
    /// "过旧"健康提示以它为基准，改密后清除。
    var lastChangedAt: Date? = nil
}
