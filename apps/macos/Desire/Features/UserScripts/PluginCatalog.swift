import Foundation

/// 扩展目录文档（v0.9.7 件 ①-2）。
///
/// 发现顺序（`PluginCatalogStore`）：用户目录
/// `<data-dir>/Plugins/catalog.json` 优先，缺失才用随包 `catalog.json`。
/// 远程目录拉取本版不启用；目录条目可以是随包资源或 https 下载地址，
/// 后者必须带校验和 + 签名。`publicKey` 在文档顶层作为条目默认公钥。
struct PluginCatalog: Codable, Sendable {
    var version: Int?
    var updatedAt: String?
    var publicKey: String?
    var entries: [PluginCatalogEntry]

    init(version: Int? = nil, updatedAt: String? = nil,
         publicKey: String? = nil, entries: [PluginCatalogEntry] = []) {
        self.version = version
        self.updatedAt = updatedAt
        self.publicKey = publicKey
        self.entries = entries
    }
}
