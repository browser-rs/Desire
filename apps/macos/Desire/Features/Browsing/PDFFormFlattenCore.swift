import Foundation

/// PDF 表单 flatten 的拒绝条件与输出名（v0.9.14 ⑦-2，Foundation-only）。
///
/// 栅格化会丢失文本层与签名语义：加密/锁定/带签名域的 PDF 一律拒绝，
/// 输出必须是新文件。
nonisolated enum PDFFormFlattenCore {
    enum Refusal: String, Equatable, Sendable {
        case encrypted
        case locked
        case signed

        var message: String {
            switch self {
            case .encrypted: "This PDF is encrypted and cannot be flattened."
            case .locked: "This PDF is locked and cannot be flattened."
            case .signed: "This PDF has signature fields; flattening would invalidate them."
            }
        }
    }

    static func refusal(encrypted: Bool, locked: Bool,
                        hasSignatureField: Bool) -> Refusal? {
        if encrypted { return .encrypted }
        if locked { return .locked }
        if hasSignatureField { return .signed }
        return nil
    }

    static func outputName(_ base: String) -> String {
        let trimmed = base.trimmingCharacters(in: .whitespacesAndNewlines)
        let stem = trimmed.isEmpty ? "document" : trimmed
        return "\(stem)-form-flattened.pdf"
    }
}
