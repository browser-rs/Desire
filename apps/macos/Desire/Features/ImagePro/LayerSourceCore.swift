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
    var createdAt: Date

    init(kind: Kind, fileName: String, pixelWidth: Int, pixelHeight: Int,
         sha256: String, embeddedPNG: Data? = nil, bookmark: Data? = nil,
         createdAt: Date = Date()) {
        self.kind = kind
        self.fileName = fileName
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.sha256 = sha256
        self.embeddedPNG = embeddedPNG
        self.bookmark = bookmark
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
                           dataHash: String) -> LayerSource {
        LayerSource(kind: .linked, fileName: fileName,
                    pixelWidth: max(1, pixelWidth),
                    pixelHeight: max(1, pixelHeight),
                    sha256: dataHash, bookmark: bookmark)
    }

    /// 源不可读/被删：保留元数据但标 Missing，不留悬空路径。
    static func missing(from source: LayerSource) -> LayerSource {
        var next = source
        next.kind = .missing
        next.embeddedPNG = nil
        next.bookmark = nil
        return next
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
