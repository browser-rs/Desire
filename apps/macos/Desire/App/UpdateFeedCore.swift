import Foundation

/// 更新链路的纯逻辑（v0.9.0 追加项）：GitHub API 被限流时的 **releases.atom
/// 回退**——atom 源不走 API 限流；资产直链由 tag + 架构按发布约定构造。
/// Foundation-only，进 tests/run.sh。
nonisolated enum UpdateFeedCore {
    static let repo = "browser-rs/Desire"
    static let feedURL = URL(string: "https://github.com/browser-rs/Desire/releases.atom")!

    /// atom feed 里第一条 release 的 tag：`<id>tag:github.com,2008:Repository/<id>/<tag></id>`。
    static func latestTag(fromAtom xml: String) -> String? {
        guard let entry = xml.range(of: "<entry>") else { return nil }
        let rest = xml[entry.upperBound...]
        guard let idStart = rest.range(of: "<id>"),
              let idEnd = rest.range(of: "</id>", range: idStart.upperBound..<rest.endIndex) else {
            return nil
        }
        let identifier = rest[idStart.upperBound..<idEnd.lowerBound]
        guard let slash = identifier.lastIndex(of: "/") else { return nil }
        let tag = String(identifier[identifier.index(after: slash)...])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard tag.hasPrefix("v"), tag.count > 1 else { return nil }
        return tag
    }

    /// 全量资产名（与 release 资产命名约定一致：Desire-<tag>-macos-arm64.zip）。
    static func fullAssetName(tag: String, arch: String) -> String {
        "Desire-\(tag)-\(arch).zip"
    }

    /// 资产直链（github.com 下载端点，不受 api.github.com 的限流影响）。
    static func downloadURL(tag: String, name: String) -> URL? {
        URL(string: "https://github.com/\(repo)/releases/download/\(tag)/\(name)")
    }
}
