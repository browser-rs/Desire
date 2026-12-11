import CoreGraphics
import Foundation

/// PDF 表单创建规格的纯逻辑（v0.9.18 ⑦-2，Foundation-only）。
///
/// 只支持文本/复选框；rect 用 0–1 归一化（左上原点，UI 直观），真正写 PDF 时
/// 再翻成页面坐标。重名/越界/过小/非有限值一律拒绝；上限 100 个字段。
nonisolated enum PDFFormCreateCore {
    enum FieldType: String, Codable, Equatable, Sendable {
        case text
        case checkbox
    }

    struct Field: Codable, Equatable, Sendable {
        var name: String
        var type: FieldType
        /// 1-based 页号。
        var page: Int
        /// 0–1，左上原点。
        var rect: CGRect
        var defaultValue: String?
        var checked: Bool?
    }

    enum Error: LocalizedError, Equatable {
        case empty
        case tooMany(Int)
        case invalidName(String)
        case duplicateName(String)
        case pageOutOfRange(String, Int, Int)
        case invalidRect(String)
        case invalidValue(String)

        var errorDescription: String? {
            switch self {
            case .empty: "No form fields to create"
            case .tooMany(let count): "Too many fields (\(count)); the limit is 100"
            case .invalidName(let name): "Invalid field name '\(name)'"
            case .duplicateName(let name): "Duplicate field name '\(name)'"
            case .pageOutOfRange(let name, let page, let count):
                "Field '\(name)' points to page \(page), but the PDF has \(count) page(s)"
            case .invalidRect(let name): "Field '\(name)' needs a rect inside 0–1 with visible size"
            case .invalidValue(let name): "Field '\(name)' has an invalid default value"
            }
        }
    }

    static let maxFields = 100
    static let minSide = 0.01

    static func validate(_ fields: [Field], pageCount: Int) -> Result<[Field], Error> {
        guard !fields.isEmpty else { return .failure(.empty) }
        guard fields.count <= maxFields else { return .failure(.tooMany(fields.count)) }
        var seen = Set<String>()
        var out: [Field] = []
        for raw in fields {
            var field = raw
            field.name = field.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard isValidName(field.name) else {
                return .failure(.invalidName(raw.name))
            }
            guard seen.insert(field.name).inserted else {
                return .failure(.duplicateName(field.name))
            }
            guard field.page >= 1, field.page <= pageCount else {
                return .failure(.pageOutOfRange(field.name, field.page, pageCount))
            }
            guard isFinite(field.rect), field.rect.minX >= 0, field.rect.minY >= 0,
                  field.rect.maxX <= 1, field.rect.maxY <= 1,
                  field.rect.width >= minSide, field.rect.height >= minSide else {
                return .failure(.invalidRect(field.name))
            }
            if field.type == .text, let value = field.defaultValue,
               value.count > 1_000 || value.unicodeScalars.contains(where: {
                   CharacterSet.controlCharacters.contains($0)
               }) {
                return .failure(.invalidValue(field.name))
            }
            out.append(field)
        }
        return .success(out)
    }

    static func isValidName(_ name: String) -> Bool {
        !name.isEmpty && name.count <= 128
            && !name.unicodeScalars.contains(where: {
                CharacterSet.controlCharacters.contains($0)
            })
    }

    private static func isFinite(_ rect: CGRect) -> Bool {
        rect.origin.x.isFinite && rect.origin.y.isFinite
            && rect.width.isFinite && rect.height.isFinite
    }

    /// 归一化（左上）→ PDF 页面坐标（左下）。
    static func pageRect(_ normalized: CGRect, pageBounds: CGRect) -> CGRect {
        let x = pageBounds.minX + normalized.minX * pageBounds.width
        let y = pageBounds.minY
            + (1 - normalized.maxY) * pageBounds.height
        return CGRect(x: x, y: y,
                      width: normalized.width * pageBounds.width,
                      height: normalized.height * pageBounds.height)
    }
}
