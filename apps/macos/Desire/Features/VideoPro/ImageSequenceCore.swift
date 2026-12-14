import Foundation

/// 图片序列导入的纯逻辑（v0.9.23 ⑤-2）：目录扫描（png/jpg/jpeg）、自然排序、
/// 编号前缀一致时按编号排并报缺号、上限 600 帧、帧率 1–60。
/// Foundation-only——harness 可单测；写片段在 `TimelineCore.appendImageSequence`。
nonisolated enum ImageSequenceCore {
    static let maxFrames = 600
    static let minFPS: Double = 1
    static let maxFPS: Double = 60
    static let defaultFPS: Double = 24
    static let imageExtensions: Set<String> = ["png", "jpg", "jpeg"]

    struct Sequence: Equatable, Sendable {
        /// 实际要导入的帧（已排序并截到 maxFrames）。
        let frames: [URL]
        let fps: Double
        /// 编号一致时 [min...max] 内缺的号（不拒绝，仅提示）。
        let missing: [Int]
        /// 超过 maxFrames 被截断。
        let truncated: Bool
        /// 目录里匹配到的图片总数（截断前）。
        let totalFound: Int
        /// 是否按编号前缀一致排序（false = 自然排序兜底）。
        let numbered: Bool
    }

    static func isValidFPS(_ value: Double) -> Bool {
        value.isFinite && value >= minFPS && value <= maxFPS
    }

    static func clampedFPS(_ raw: Double?) -> Double {
        guard let raw, raw.isFinite else { return defaultFPS }
        return min(maxFPS, max(minFPS, raw))
    }

    /// 目录里的图片文件（不递归；隐藏文件跳过；扩展名大小写不敏感）。
    static func imageURLs(in folder: URL, fileManager: FileManager = .default) -> [URL] {
        guard let items = try? fileManager.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else {
            return []
        }
        return items.filter { imageExtensions.contains($0.pathExtension.lowercased()) }
    }

    /// 自然排序：数字段按数值比，其他按不区分大小写字典序。
    static func naturalCompare(_ a: String, _ b: String) -> Bool {
        let left = tokens(a.lowercased())
        let right = tokens(b.lowercased())
        for index in 0..<min(left.count, right.count) {
            let l = left[index]
            let r = right[index]
            if l == r { continue }
            let lNum = Int(l), rNum = Int(r)
            if let lNum, let rNum { return lNum < rNum }
            return l < r
        }
        return left.count < right.count
    }

    /// 把字符串切成数字段/非数字段（"frame_00010.png" → ["frame_", "10", ".png"]）。
    private static func tokens(_ text: String) -> [String] {
        var out: [String] = []
        var current = ""
        var currentIsDigit: Bool?
        for ch in text {
            let isDigit = ch.isNumber
            if let previous = currentIsDigit, previous != isDigit {
                out.append(current)
                current = ""
            }
            current.append(ch)
            currentIsDigit = isDigit
        }
        if !current.isEmpty { out.append(current) }
        return out
    }

    /// 文件名主干末尾的数字与它之前的前缀（"frame_00010" → ("frame_", 10)）。
    static func trailingNumber(of stem: String) -> (prefix: String, number: Int)? {
        var digits = ""
        var end = stem.endIndex
        while end > stem.startIndex {
            let previous = stem.index(before: end)
            let ch = stem[previous]
            guard ch.isNumber, ch.isASCII else { break }
            digits.insert(ch, at: digits.startIndex)
            end = previous
        }
        guard !digits.isEmpty, let number = Int(digits) else { return nil }
        return (String(stem[..<end]), number)
    }

    /// 分析一组图片 URL：编号前缀一致 → 按编号排 + 缺号；否则自然排序。
    static func analyze(urls: [URL], fps: Double? = nil) -> Sequence {
        let targetFPS = clampedFPS(fps)
        guard !urls.isEmpty else {
            return Sequence(frames: [], fps: targetFPS, missing: [], truncated: false,
                            totalFound: 0, numbered: false)
        }
        let parsed = urls.map { trailingNumber(of: $0.deletingPathExtension().lastPathComponent) }
        let prefixes = Set(parsed.compactMap { $0?.prefix })
        if parsed.allSatisfy({ $0 != nil }), prefixes.count == 1 {
            let pairs = zip(urls, parsed.compactMap { $0 })
                .sorted { lhs, rhs in
                    lhs.1.number != rhs.1.number
                        ? lhs.1.number < rhs.1.number
                        : naturalCompare(lhs.0.lastPathComponent, rhs.0.lastPathComponent)
                }
            let sorted = pairs.map(\.0)
            let numbers = pairs.map(\.1.number)
            var missing: [Int] = []
            if let first = numbers.first, let last = numbers.last,
               last >= first, last - first <= 10_000 {
                let present = Set(numbers)
                for number in first...last where !present.contains(number) {
                    missing.append(number)
                }
            }
            return Sequence(frames: Array(sorted.prefix(maxFrames)), fps: targetFPS,
                            missing: missing, truncated: sorted.count > maxFrames,
                            totalFound: sorted.count, numbered: true)
        }
        let sorted = urls.sorted { naturalCompare($0.lastPathComponent, $1.lastPathComponent) }
        return Sequence(frames: Array(sorted.prefix(maxFrames)), fps: targetFPS,
                        missing: [], truncated: sorted.count > maxFrames,
                        totalFound: sorted.count, numbered: false)
    }
}
