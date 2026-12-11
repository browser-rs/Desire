import Foundation

/// IDN 同形域名识别（v0.9.18 ①-2，Foundation-only）。
///
/// `URL.host` 给的是 punycode（`xn--…`）；这里按 RFC 3492 解码标签，把常见
/// 西里尔/希腊混淆字符折叠成拉丁，再与品牌 token/官方域首标签精确比较。
/// 只有“折叠后精确命中品牌且原标签不是该 ASCII 形式”才算命中；合法 IDN 放行。
nonisolated enum HomographCore {
    private static let confusables: [Unicode.Scalar: Character] = [
        // Cyrillic（小写）
        "а": "a", "е": "e", "о": "o", "р": "p", "с": "c", "у": "y", "х": "x",
        "і": "i", "ј": "j", "ѕ": "s", "ԁ": "d", "һ": "h", "ӏ": "l",
        "ԛ": "q", "ԝ": "w", "ԍ": "g", "ѵ": "v",
        // Greek（小写）
        "α": "a", "ε": "e", "ι": "i", "κ": "k", "ο": "o", "ρ": "p",
        "τ": "t", "υ": "u", "χ": "x", "ν": "v",
    ]

    static func foldConfusables(_ text: String) -> String {
        var out = ""
        for scalar in text.lowercased().unicodeScalars {
            if let replacement = confusables[scalar] {
                out.append(replacement)
            } else {
                out.unicodeScalars.append(scalar)
            }
        }
        return out
    }

    /// RFC 3492 解码；非 `xn--` 或非法输入返回 nil。
    static func decodePunycodeLabel(_ label: String) -> String? {
        let lowered = label.lowercased()
        guard lowered.hasPrefix("xn--"), lowered.count > 4 else { return nil }
        let input = Array(lowered.dropFirst(4))
        guard !input.isEmpty else { return nil }
        let base: UInt32 = 36
        let tMin: UInt32 = 1
        let tMax: UInt32 = 26
        var output: [Unicode.Scalar] = []
        var index = 0
        if let dash = input.firstIndex(of: "-") {
            for character in input[0..<dash] {
                guard let scalar = character.unicodeScalars.first else { return nil }
                output.append(scalar)
            }
            index = dash + 1
        } else {
            index = 0
        }
        var n: UInt32 = 128
        var i: UInt32 = 0
        var bias: UInt32 = 72

        func digit(_ character: Character) -> UInt32? {
            guard let ascii = character.asciiValue else { return nil }
            switch ascii {
            case 48...57: return UInt32(ascii - 48) + 26
            case 97...122: return UInt32(ascii - 97)
            case 65...90: return UInt32(ascii - 65)
            default: return nil
            }
        }
        func threshold(_ k: UInt32, _ bias: UInt32) -> UInt32 {
            if k <= bias { return tMin }
            if k >= bias + tMax { return tMax }
            return k - bias
        }
        func adapt(_ delta: UInt32, _ points: UInt32, _ first: Bool) -> UInt32 {
            var delta = first ? delta / 700 : delta / 2
            delta += delta / points
            var k: UInt32 = 0
            while delta > ((base - tMin) * tMax) / 2 {
                delta /= base - tMin
                k += base
            }
            return k + (base - tMin + 1) * delta / (delta + 38)
        }

        while index < input.count {
            let oldi = i
            var w: UInt32 = 1
            var k: UInt32 = base
            while true {
                guard index < input.count, let d = digit(input[index]) else { return nil }
                index += 1
                let (product, overflow) = d.multipliedReportingOverflow(by: w)
                guard !overflow else { return nil }
                let (sum, addOverflow) = i.addingReportingOverflow(product)
                guard !addOverflow else { return nil }
                i = sum
                let t = threshold(k, bias)
                if d < t { break }
                let (nextW, wOverflow) = w.multipliedReportingOverflow(by: base - t)
                guard !wOverflow else { return nil }
                w = nextW
                let (nextK, kOverflow) = k.addingReportingOverflow(base)
                guard !kOverflow else { return nil }
                k = nextK
            }
            let points = UInt32(output.count) + 1
            let (delta, deltaOverflow) = i.subtractingReportingOverflow(oldi)
            guard !deltaOverflow else { return nil }
            bias = adapt(delta, points, oldi == 0)
            let (nAdd, nOverflow) = n.addingReportingOverflow(i / points)
            guard !nOverflow else { return nil }
            n = nAdd
            i = i % points
            guard let scalar = Unicode.Scalar(n) else { return nil }
            output.insert(scalar, at: Int(i))
            i += 1
        }
        return String(String.UnicodeScalarView(output))
    }

    /// 命中返回品牌名；官方域由调用方先放行。
    static func brandLookalike(host: String, brands: [String: Set<String>]) -> String? {
        var host = host.lowercased()
        while host.hasSuffix(".") { host.removeLast() }
        guard !host.isEmpty, !host.contains(":") else { return nil }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        for label in labels {
            guard let decoded = decodePunycodeLabel(label) else { continue }
            let folded = foldConfusables(decoded)
            guard folded != decoded.lowercased() else { continue }
            // 先按品牌键精确匹配——多个品牌的域名集合会互相包含官方域
            // （icloud 名下也有 apple.com），先遍历域名会把结果记成后一个品牌。
            if brands[folded] != nil { return folded }
            for (brand, domains) in brands {
                for domain in domains {
                    let first = domain.split(separator: ".").first.map(String.init) ?? ""
                    if !first.isEmpty, folded == first { return brand }
                }
            }
        }
        return nil
    }
}
