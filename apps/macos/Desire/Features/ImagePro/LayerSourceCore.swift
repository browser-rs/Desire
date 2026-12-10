import CryptoKit
import Foundation

/// 智能对象来源（v0.9.13 ⑥-2，Foundation-only）。
///
/// v1 只做“嵌入 PNG 源 + 可选书签”，不做 PSD SoLd/链接解析；
/// 图层变换/效果/蒙版仍由 `ImageEditorLayer` 持有。
nonisolated struct LayerSource: Codable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable {
        case embedded
        case linked
        case missing
    }

    var kind: Kind
    var fileName: String
    var pixelWidth: Int
    var pixelHeight: Int
    var sha256: String
    var embeddedPNG: Data?
    var bookmark: Data?
    /// v0.9.15 ⑥-1：链接源路径（沙盒关闭时可直接重开；书签只作续期）。
    var linkedPath: String? = nil
    var createdAt: Date

    init(kind: Kind, fileName: String, pixelWidth: Int, pixelHeight: Int,
         sha256: String, embeddedPNG: Data? = nil, bookmark: Data? = nil,
         linkedPath: String? = nil, createdAt: Date = Date()) {
        self.kind = kind
        self.fileName = fileName
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.sha256 = sha256
        self.embeddedPNG = embeddedPNG
        self.bookmark = bookmark
        self.linkedPath = linkedPath
        self.createdAt = createdAt
    }
}

nonisolated enum LayerSourceCore {
    static let maxObjectBytes = 50 * 1024 * 1024
    static let maxProjectBytes = 500 * 1024 * 1024

    static func hash(_ data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    static func makeEmbedded(data: Data, fileName: String,
                             pixelWidth: Int, pixelHeight: Int) -> LayerSource? {
        guard !data.isEmpty, data.count <= maxObjectBytes else { return nil }
        return LayerSource(kind: .embedded, fileName: fileName,
                           pixelWidth: max(1, pixelWidth),
                           pixelHeight: max(1, pixelHeight),
                           sha256: hash(data), embeddedPNG: data)
    }

    static func makeLinked(bookmark: Data, fileName: String,
                           pixelWidth: Int, pixelHeight: Int,
                           dataHash: String, linkedPath: String? = nil) -> LayerSource {
        LayerSource(kind: .linked, fileName: fileName,
                    pixelWidth: max(1, pixelWidth),
                    pixelHeight: max(1, pixelHeight),
                    sha256: dataHash, bookmark: bookmark,
                    linkedPath: linkedPath)
    }

    /// 从磁盘文件建链接源（书签 + 当前 hash）。失败返回 nil。
    static func link(url: URL, fileName: String? = nil,
                     pixelWidth: Int, pixelHeight: Int) -> LayerSource? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let bookmark = try? url.bookmarkData(
            options: [.withSecurityScope],
            includingResourceValuesForKeys: nil, relativeTo: nil)
        return makeLinked(bookmark: bookmark ?? Data(), fileName: fileName ?? url.lastPathComponent,
                          pixelWidth: pixelWidth, pixelHeight: pixelHeight,
                          dataHash: hash(data), linkedPath: url.path)
    }

    /// 源不可读/被删：保留元数据与路径（Relink 需要），标 Missing。
    static func missing(from source: LayerSource) -> LayerSource {
        var next = source
        next.kind = .missing
        next.embeddedPNG = nil
        return next
    }

    enum LinkStatus: Equatable, Sendable {
        case unchanged
        case changed(String)
        case missing
        case unreadable
    }

    static func resolveURL(_ source: LayerSource) -> URL? {
        if let path = source.linkedPath, !path.isEmpty {
            return URL(fileURLWithPath: path)
        }
        guard let bookmark = source.bookmark, !bookmark.isEmpty else { return nil }
        var stale = false
        return try? URL(resolvingBookmarkData: bookmark,
                        options: [.withSecurityScope],
                        relativeTo: nil, bookmarkDataIsStale: &stale)
    }

    static func status(_ source: LayerSource,
                       fileManager: FileManager = .default) -> LinkStatus {
        guard source.kind != .embedded else { return .unchanged }
        guard let url = resolveURL(source) else { return .unreadable }
        guard fileManager.fileExists(atPath: url.path) else { return .missing }
        guard let data = try? Data(contentsOf: url) else { return .unreadable }
        let current = hash(data)
        return current == source.sha256 ? .unchanged : .changed(current)
    }

    static func isWithinObjectLimit(_ source: LayerSource) -> Bool {
        (source.embeddedPNG?.count ?? 0) <= maxObjectBytes
    }

    static func totalEmbeddedBytes(_ sources: [LayerSource]) -> Int {
        sources.compactMap { $0.embeddedPNG?.count }.reduce(0, +)
    }

    static func projectWithinLimit(_ sources: [LayerSource]) -> Bool {
        totalEmbeddedBytes(sources) <= maxProjectBytes
    }

    /// 替换源时保留图层自身的变换/效果/蒙版，只换像素来源。
    static func replacing(_ source: LayerSource,
                          with replacement: LayerSource) -> LayerSource {
        var next = replacement
        next.createdAt = source.createdAt
        return next
    }
}
