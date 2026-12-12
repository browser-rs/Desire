import CoreGraphics
import Foundation

/// 可搜索 PDF 的 OCR 计划（v0.9.16 ⑦-2，Foundation-only）。
///
/// Vision 的 boundingBox 是归一化、左下原点；本 core 把它映射到“按页面渲染
/// 出来的位图坐标”（同样是左下原点），再由 writer 用不可见文本模式画上去。
/// 不负责渲染/写文件，便于 harness 覆盖坐标与拒绝条件。
nonisolated enum PDFOCRCore {
    /// 识别语言（v0.9.19 F15）：两条 PDF OCR 路径此前不设，Vision 默认按英文，
    /// 中文扫描件出不了可用文本。图片 OCR 一直用这三门。
    static let recognitionLanguages = ["zh-Hans", "zh-Hant", "en-US"]

    struct OCRLine: Equatable, Sendable {
        var text: String
        var confidence: Double
        /// 归一化框（0–1，左下原点）。
        var box: CGRect

        init(text: String, confidence: Double, box: CGRect) {
            self.text = text
            self.confidence = confidence
            self.box = box
        }
    }

    struct PlannedLine: Equatable, Sendable {
        var text: String
        /// 页面坐标（points，左下原点）。
        var rect: CGRect
        var fontSize: Double
    }

    struct PagePlan: Equatable, Sendable {
        var pageIndex: Int
        var width: Double
        var height: Double
        var lines: [PlannedLine]
    }

    static let minConfidence = 0.25

    /// 加密/锁定/签名域拒绝文案；nil = 可写。
    static func refusal(encrypted: Bool, locked: Bool,
                        hasSignature: Bool) -> String? {
        if encrypted { return "Encrypted PDFs cannot be made searchable." }
        if locked { return "Locked PDFs cannot be made searchable." }
        if hasSignature { return "Signed PDFs cannot be made searchable." }
        return nil
    }

    static func plan(pageIndex: Int, width: Double, height: Double,
                     lines: [OCRLine], minConfidence: Double = minConfidence)
        -> PagePlan {
        guard width > 0, height > 0 else {
            return PagePlan(pageIndex: pageIndex, width: max(0, width),
                            height: max(0, height), lines: [])
        }
        let planned = lines.compactMap { line -> PlannedLine? in
            let text = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, line.confidence >= minConfidence else { return nil }
            let rect = pageRect(line.box, width: width, height: height)
            guard rect.width >= 1, rect.height >= 1 else { return nil }
            return PlannedLine(text: text, rect: rect,
                               fontSize: fontSize(for: text, in: rect))
        }
        // 阅读顺序：从上到下（PDF y 大在上）、同一行从左到右。
        let sorted = planned.sorted {
            if abs($0.rect.midY - $1.rect.midY) > 2 {
                return $0.rect.midY > $1.rect.midY
            }
            return $0.rect.minX < $1.rect.minX
        }
        return PagePlan(pageIndex: pageIndex, width: width, height: height,
                        lines: sorted)
    }

    static func pageRect(_ normalized: CGRect,
                         width: Double, height: Double) -> CGRect {
        let x = clamp(normalized.minX) * width
        let y = clamp(normalized.minY) * height
        let w = clamp(normalized.width) * width
        let h = clamp(normalized.height) * height
        let raw = CGRect(x: x, y: y, width: max(0, w), height: max(0, h))
        let page = CGRect(x: 0, y: 0, width: width, height: height)
        let clipped = raw.intersection(page)
        return clipped.isNull ? .zero : clipped
    }

    /// 字号按框高估算，并按框宽/字符数收窄；4–72pt 钳制。
    static func fontSize(for text: String, in rect: CGRect) -> Double {
        let byHeight = Double(rect.height) * 0.82
        let chars = max(1, text.count)
        // 拉丁字符平均约 0.55em；CJK 更宽，用 0.72 兜底（不可见文本不要求
        // 完美贴合，只要求可提取/可搜索）。
        let perChar = text.unicodeScalars.contains { $0.value > 0x2E80 } ? 0.72 : 0.55
        let byWidth = Double(rect.width) / (Double(chars) * perChar)
        return min(72, max(4, min(byHeight, byWidth)))
    }

    private static func clamp(_ value: CGFloat) -> Double {
        min(1, max(0, Double(value)))
    }
}
