import Foundation

/// PDF 注释/flatten 的纯逻辑（v0.9.13 ⑦-2，Foundation-only）。
///
/// 只描述注释几何、墨迹点简化与 flatten 计划；PDFKit 的创建/绘制在
/// `PDFWorkbenchModel`。表单 widget 与链接永不进入 flatten。
nonisolated enum PDFAnnotationCore {
    struct Point: Equatable, Sendable {
        var x: Double
        var y: Double
    }

    struct Rect: Equatable, Sendable {
        var x: Double
        var y: Double
        var width: Double
        var height: Double
    }

    struct Annotation: Identifiable, Equatable, Sendable {
        var id: String
        var page: Int
        var type: String
        var rect: Rect
        var colorHex: String
        var contents: String

        init(id: String, page: Int, type: String, rect: Rect,
             colorHex: String = "#FFD400", contents: String = "") {
            self.id = id
            self.page = max(0, page)
            self.type = type
            self.rect = rect
            self.colorHex = PDFAnnotationCore.normalizedHex(colorHex)
            self.contents = String(contents.prefix(2000))
        }
    }

    struct PagePlan: Equatable, Sendable {
        var page: Int
        var annotationIDs: [String]
    }

    static let flattenableTypes: Set<String> = [
        "highlight", "underline", "strikeout", "note", "text", "ink",
        "line", "square", "circle", "freeText"
    ]

    static func isFlattenable(_ annotation: Annotation) -> Bool {
        flattenableTypes.contains(annotation.type.lowercased())
    }

    static func flattenPlan(annotations: [Annotation]) -> [PagePlan] {
        var byPage: [Int: [String]] = [:]
        for annotation in annotations where isFlattenable(annotation) {
            byPage[annotation.page, default: []].append(annotation.id)
        }
        return byPage.keys.sorted().map {
            PagePlan(page: $0, annotationIDs: byPage[$0]!.sorted())
        }
    }

    static func simplified(_ points: [Point], minDistance: Double = 1.5) -> [Point] {
        guard let first = points.first else { return [] }
        var result = [first]
        for point in points.dropFirst() {
            let last = result[result.count - 1]
            let dx = point.x - last.x
            let dy = point.y - last.y
            if (dx * dx + dy * dy).squareRoot() >= max(0, minDistance) {
                result.append(point)
            }
        }
        if let last = points.last, result.last != last {
            result.append(last)
        }
        return result
    }

    static func inkBounds(_ points: [Point], lineWidth: Double = 2) -> Rect? {
        guard let first = points.first else { return nil }
        var minX = first.x, maxX = first.x
        var minY = first.y, maxY = first.y
        for point in points.dropFirst() {
            minX = min(minX, point.x)
            maxX = max(maxX, point.x)
            minY = min(minY, point.y)
            maxY = max(maxY, point.y)
        }
        let pad = max(0, lineWidth) / 2 + 1
        return Rect(x: minX - pad, y: minY - pad,
                    width: max(1, maxX - minX + pad * 2),
                    height: max(1, maxY - minY + pad * 2))
    }

    static func isEmpty(_ rect: Rect) -> Bool {
        rect.width <= 1 || rect.height <= 1
    }

    static func normalizedHex(_ raw: String) -> String {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard text.count == 7, text.hasPrefix("#"),
              text.dropFirst().allSatisfy({ $0.isHexDigit }) else {
            return "#FFD400"
        }
        return text
    }

    static func outputIsDistinct(source: String, output: String) -> Bool {
        let a = URL(fileURLWithPath: source).standardizedFileURL.path
        let b = URL(fileURLWithPath: output).standardizedFileURL.path
        return a != b
    }

    static func suggestedOutputName(for source: String) -> String {
        let url = URL(fileURLWithPath: source)
        let base = url.deletingPathExtension().lastPathComponent
        return "\(base)-flattened.pdf"
    }
}
