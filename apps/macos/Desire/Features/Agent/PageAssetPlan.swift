import Foundation

/// 页面资源打包的纯规划（v0.8.100）：过滤、去重、上限、文件名。
/// Foundation-only，进 tests/run.sh。
nonisolated struct PageAsset: Equatable {
    var url: String
    /// images | styles | scripts | fonts | media
    var kind: String
}

nonisolated enum PageAssetPlan {
    static let maxCap = 50

    struct Plan: Equatable {
        var selected: [PageAsset] = []
        var skippedDuplicate = 0
        var skippedUnsupported = 0
        var truncated = false
    }

    static func plan(assets: [PageAsset], kind: String, maxItems: Int) -> Plan {
        let wanted = kind.lowercased()
        let cap = max(1, min(maxItems, maxCap))
        var result = Plan()
        var seen = Set<String>()
        for asset in assets {
            guard let url = URL(string: asset.url),
                  let scheme = url.scheme?.lowercased(),
                  scheme == "http" || scheme == "https" else {
                result.skippedUnsupported += 1
                continue
            }
            let normalized = url.absoluteString
            if seen.contains(normalized) {
                result.skippedDuplicate += 1
                continue
            }
            seen.insert(normalized)
            if wanted != "all", asset.kind.lowercased() != wanted {
                continue
            }
            if result.selected.count >= cap {
                result.truncated = true
                continue
            }
            result.selected.append(PageAsset(url: normalized, kind: asset.kind.lowercased()))
        }
        return result
    }

    static func filename(for url: URL, index: Int) -> String {
        let host = sanitize(url.host ?? "page")
        var base = url.lastPathComponent
        if base.isEmpty || base == "/" {
            base = "asset-\(index + 1)"
        }
        return sanitize(host + "-" + base)
    }

    static func sanitize(_ name: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._"))
        let cleaned = name.unicodeScalars.map { allowed.contains($0) ? Character($0) : "-" }
        let text = String(cleaned).trimmingCharacters(in: CharacterSet(charactersIn: "-."))
        return text.isEmpty ? "asset" : String(text.prefix(120))
    }
}
