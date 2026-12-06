import Foundation

/// 批量保存页面图片的规划逻辑（v0.8.99）：过滤、去重、截断。
/// 纯逻辑（Foundation-only），进 tests/run.sh。
nonisolated enum ImageBatchPlan {
    struct Image: Equatable {
        var src: String
        var width: Int
        var height: Int
    }

    struct Result: Equatable {
        var selected: [String] = []
        var skippedSmall: Int = 0
        var skippedDuplicate: Int = 0
        var skippedUnsupported: Int = 0
    }

    static let maxCap = 30

    static func plan(images: [Image], minWidth: Int, minHeight: Int,
                     maxItems: Int) -> Result {
        let cap = min(maxCap, max(1, maxItems))
        var result = Result()
        var seen = Set<String>()
        for image in images {
            let src = image.src.trimmingCharacters(in: .whitespacesAndNewlines)
            let lower = src.lowercased()
            guard lower.hasPrefix("http://") || lower.hasPrefix("https://") else {
                result.skippedUnsupported += 1
                continue
            }
            guard image.width >= minWidth, image.height >= minHeight else {
                result.skippedSmall += 1
                continue
            }
            guard seen.insert(src).inserted else {
                result.skippedDuplicate += 1
                continue
            }
            guard result.selected.count < cap else {
                break
            }
            result.selected.append(src)
        }
        return result
    }
}
