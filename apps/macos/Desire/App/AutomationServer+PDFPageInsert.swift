import CoreFoundation
import Foundation

/// PDF 工作台插入/追加页面桥（v0.9.45 O-18）。
/// 只操作当前打开的工作台；`save:true` 写入当前 backing file，默认仅改内存。
extension AutomationServer {
    /// `GET /pdf/pages`：当前 PDF 工作台页数/当前页/能否撤销/未保存标记（只读）。
    static func pdfPagesPayload(_ body: [String: Any]) -> [String: Any] {
        _ = body
        switch PDFPageInsertService.status() {
        case .success(let status):
            return status.bridgeJSON
        case .failure(let failure):
            return PDFPageInsertService.failurePayload(failure)
        }
    }

    /// `POST /pdf/pages/insert {source, spec?, at?, save?}`：
    /// 从本地 `.pdf` 按范围选页插入工作台；`at` 为 1-based 槽位（缺省末尾）。
    static func pdfPagesInsert(_ body: [String: Any]) -> [String: Any] {
        let source = Self.string(body, "source") ?? ""
        let spec: String?
        if let rawSpec = body["spec"], !(rawSpec is NSNull) {
            guard let value = rawSpec as? String else {
                return PDFPageInsertService.failurePayload(.invalidInput)
            }
            spec = value
        } else {
            spec = nil
        }
        let at: Int?
        switch Self.pdfPageInsertOptionalInt(body["at"]) {
        case .success(let value):
            at = value
        case .failure(let failure):
            return PDFPageInsertService.failurePayload(failure)
        }
        let save: Bool
        switch Self.pdfPageInsertBool(body["save"]) {
        case .success(let value):
            save = value
        case .failure(let failure):
            return PDFPageInsertService.failurePayload(failure)
        }
        switch PDFPageInsertService.apply(
            sourcePath: source, spec: spec, at: at, save: save) {
        case .success(let outcome):
            return outcome.bridgeJSON
        case .failure(let failure):
            return PDFPageInsertService.failurePayload(failure)
        }
    }

    /// `POST /pdf/pages/undo`：撤销工作台最近一次页面操作（含插入页段）。
    static func pdfPagesUndo(_ body: [String: Any]) -> [String: Any] {
        _ = body
        switch PDFPageInsertService.undo() {
        case .success(let outcome):
            return outcome.bridgeJSON
        case .failure(let failure):
            return PDFPageInsertService.failurePayload(failure)
        }
    }

    private static func pdfPageInsertOptionalInt(_ raw: Any?)
        -> Result<Int?, PDFPageInsertService.Failure> {
        guard let raw, !(raw is NSNull) else { return .success(nil) }
        if let number = raw as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                return .failure(.invalidInput)
            }
            let value = number.doubleValue
            guard value.isFinite, value.rounded() == value,
                  value >= Double(Int.min), value <= Double(Int.max) else {
                return .failure(.invalidInput)
            }
            return .success(number.intValue)
        }
        if let value = raw as? Int { return .success(value) }
        return .failure(.invalidInput)
    }

    private static func pdfPageInsertBool(_ raw: Any?)
        -> Result<Bool, PDFPageInsertService.Failure> {
        guard let raw, !(raw is NSNull) else { return .success(false) }
        if let number = raw as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                return .success(number.boolValue)
            }
            return .failure(.invalidInput)
        }
        if let value = raw as? Bool { return .success(value) }
        return .failure(.invalidInput)
    }
}
