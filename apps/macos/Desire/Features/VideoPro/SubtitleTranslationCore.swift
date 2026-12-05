import Foundation

/// 字幕翻译的纯逻辑（v0.8.96 件 4，进 tests/run.sh）：分批、缓存键、译文轨样式。
nonisolated enum SubtitleTranslationCore {
    /// 按条数分批（每批 ≤ limit；返回下标区间）。
    static func batches(count: Int, limit: Int = 40) -> [Range<Int>] {
        guard count > 0 else { return [] }
        let size = max(1, limit)
        var out: [Range<Int>] = []
        var start = 0
        while start < count {
            let end = min(count, start + size)
            out.append(start..<end)
            start = end
        }
        return out
    }

    /// 缓存键：目标语言 + FNV-1a(64) 文本（跨启动稳定——不能用 `hashValue`，
    /// 它的种子每个进程不同）。
    static func cacheKey(_ text: String, target: String) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        return "\(target.lowercased())|\(String(hash, radix: 16))"
    }

    /// 译文轨样式：比主轨小一号、整体上移，两条同时烧录时不叠在一起。
    static func translatedStyle(from base: TimelineCore.TitleStyle?) -> TimelineCore.TitleStyle {
        var style = base ?? TimelineCore.TitleStyle()
        style.size = max(0.028, style.size * 0.9)
        style.positionY = min(0.9, style.positionY + 0.065)
        style.maxWidth = max(0.5, style.maxWidth)
        return style
    }
}
