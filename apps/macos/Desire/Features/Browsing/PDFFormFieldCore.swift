import Foundation

/// PDF 表单控件分类（v0.9.6 件 7-2）：PDFKit 的 field type / control type →
/// 可编辑种类；签名与普通按钮只读。纯逻辑，进 harness。
nonisolated enum PDFFormFieldCore {
    enum Kind: String, Equatable {
        case text
        case checkbox
        case radio
        case choice
        case signature
        case button

        var isReadOnly: Bool { self == .signature || self == .button }
    }

    /// `fieldType` 为 PDF 规范缩写（Tx/Ch/Btn/Sig，大小写不敏感）；
    /// `controlType` 是 PDFWidgetControlType.rawValue（-1 unknown / 0 push /
    /// 1 radio / 2 checkbox）。
    static func classify(fieldType: String, controlType: Int) -> Kind {
        var type = fieldType.lowercased()
        while type.hasPrefix("/") { type.removeFirst() }
        switch type {
        case "tx": return .text
        case "ch": return .choice
        case "sig": return .signature
        case "btn":
            switch controlType {
            case 1: return .radio
            case 2: return .checkbox
            default: return .button
            }
        default:
            return .button
        }
    }

    static func isReadOnly(_ kind: Kind) -> Bool { kind.isReadOnly }
}
