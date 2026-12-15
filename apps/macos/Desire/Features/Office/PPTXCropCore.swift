import Foundation

/// PPTX 图片裁剪的纯逻辑（v0.9.25 ⑦-2，Foundation-only，进 harness）：
/// 矩形裁剪 `a:srcRect`（分数 0…0.49，四舍五入到 3 位；对边和 ≤0.98）、
/// XML 单位转换（1/1000 百分比）、在指定 `<p:pic>` 的 `<a:blipFill>` 内插入/
/// 替换/清除 srcRect。媒体字节与 xfrm 不动。
nonisolated enum PPTXCropCore {
    struct Crop: Codable, Equatable, Sendable {
        var left: Double
        var top: Double
        var right: Double
        var bottom: Double

        static let zero = Crop(left: 0, top: 0, right: 0, bottom: 0)
        var isZero: Bool { left <= 0 && top <= 0 && right <= 0 && bottom <= 0 }
    }

    enum Failure: String, Error, Equatable {
        case invalidCrop = "crop values must be fractions 0…0.49 with opposite edges summing to ≤0.98"
        case noSuchPicture = "no matching picture on that slide"
        case missingBlipFill = "that picture has no blipFill (unsupported picture)"
        case malformedSlide = "could not edit the slide XML"
    }

    static func rounded(_ value: Double) -> Double {
        (value * 1000).rounded() / 1000
    }

    static func validate(_ crop: Crop) -> Failure? {
        let values = [crop.left, crop.top, crop.right, crop.bottom]
        guard values.allSatisfy({ $0.isFinite && $0 >= 0 && $0 <= 0.49 }) else {
            return .invalidCrop
        }
        let normalized = Crop(left: rounded(crop.left), top: rounded(crop.top),
                              right: rounded(crop.right), bottom: rounded(crop.bottom))
        guard normalized.left + normalized.right <= 0.98,
              normalized.top + normalized.bottom <= 0.98 else {
            return .invalidCrop
        }
        return nil
    }

    static func normalized(_ crop: Crop) -> Crop {
        Crop(left: min(0.49, max(0, rounded(crop.left))),
             top: min(0.49, max(0, rounded(crop.top))),
             right: min(0.49, max(0, rounded(crop.right))),
             bottom: min(0.49, max(0, rounded(crop.bottom))))
    }

    /// 分数 → OOXML 1/1000 百分比（0.125 = 12.5% = 12500），夹 0…49000。
    static func thousandths(_ fraction: Double) -> Int {
        let raw = Int((fraction * 100_000).rounded())
        return min(49_000, max(0, raw))
    }

    static func fraction(fromThousandths raw: String?) -> Double {
        guard let raw, let n = Int(raw) else { return 0 }
        return min(0.49, max(0, Double(n) / 100_000))
    }

    static func srcRectXML(_ crop: Crop) -> String {
        let c = normalized(crop)
        return "<a:srcRect l=\"\(thousandths(c.left))\" t=\"\(thousandths(c.top))\" "
            + "r=\"\(thousandths(c.right))\" b=\"\(thousandths(c.bottom))\"/>"
    }

    // MARK: - 定位 `<p:pic>`

    private static func pictureRanges(in slideXML: String) -> [Range<String.Index>] {
        guard let regex = try? NSRegularExpression(pattern: #"<p:pic\b[^>]*>.*?</p:pic>"#,
                                                   options: [.dotMatchesLineSeparators]) else { return [] }
        let ns = slideXML as NSString
        return regex.matches(in: slideXML, range: NSRange(location: 0, length: ns.length))
            .compactMap { Range($0.range, in: slideXML) }
    }

    private static func srcRectPattern() -> NSRegularExpression? {
        try? NSRegularExpression(pattern: #"<a:srcRect\b[^>]*/?>"#)
    }

    /// 读取第 pictureIndex 个 `<p:pic>` 的裁剪（无 srcRect = 全 0）；找不到图片返回 nil。
    static func read(slideXML: String, pictureIndex: Int) -> Crop? {
        let ranges = pictureRanges(in: slideXML)
        guard ranges.indices.contains(pictureIndex) else { return nil }
        let pic = String(slideXML[ranges[pictureIndex]])
        guard let regex = srcRectPattern() else { return nil }
        let ns = pic as NSString
        guard let match = regex.firstMatch(in: pic, range: NSRange(location: 0, length: ns.length)),
              let range = Range(match.range, in: pic) else { return .zero }
        let tag = String(pic[range])
        func attr(_ name: String) -> String? {
            guard let r = tag.range(of: "\(name)=\"") else { return nil }
            let rest = tag[r.upperBound...]
            guard let end = rest.firstIndex(of: "\"") else { return nil }
            return String(rest[..<end])
        }
        return Crop(left: fraction(fromThousandths: attr("l")),
                    top: fraction(fromThousandths: attr("t")),
                    right: fraction(fromThousandths: attr("r")),
                    bottom: fraction(fromThousandths: attr("b")))
    }

    /// 在 slideXML 的第 pictureIndex 个 `<p:pic>` 上写裁剪；crop == nil / isZero 则移除 srcRect。
    static func apply(slideXML: String, pictureIndex: Int, crop: Crop?) throws -> String {
        if let crop {
            if let failure = validate(crop) { throw failure }
        }
        let ranges = pictureRanges(in: slideXML)
        guard ranges.indices.contains(pictureIndex) else { throw Failure.noSuchPicture }
        let range = ranges[pictureIndex]
        var pic = String(slideXML[range])
        guard let regex = srcRectPattern() else { throw Failure.malformedSlide }
        let ns = pic as NSString
        let existing = regex.firstMatch(in: pic, range: NSRange(location: 0, length: ns.length))
        let replaceWith: String = (crop == nil || crop?.isZero == true) ? "" : srcRectXML(crop!)
        if let existing, let existingRange = Range(existing.range, in: pic) {
            pic.replaceSubrange(existingRange, with: replaceWith)
        } else if !replaceWith.isEmpty {
            guard let blipFillOpen = pic.range(of: #"<[A-Za-z0-9]+:blipFill\b[^>]*>"#,
                                               options: .regularExpression),
                  let blipFillEnd = pic.range(of: #"</[A-Za-z0-9]+:blipFill>"#,
                                              options: .regularExpression,
                                              range: blipFillOpen.lowerBound..<pic.endIndex),
                  let blip = pic.range(of: #"<a:blip\b[^>]*/>"#,
                                       options: .regularExpression,
                                       range: blipFillOpen.upperBound..<blipFillEnd.lowerBound) else {
                throw Failure.missingBlipFill
            }
            pic.insert(contentsOf: replaceWith, at: blip.upperBound)
        }
        var out = slideXML
        out.replaceSubrange(range, with: pic)
        return out
    }
}
