import AppKit
import Foundation
import PDFKit

/// 向 PDF 添加文本/复选框字段（v0.9.18 ⑦-2）。
///
/// 用 PDFKit widget annotation 写**新文件**：加密/锁定/带签名域拒绝；已有字段保留；
/// 不创建签名域。写后重新打开校验字段名/类型。
@MainActor
enum PDFFormCreator {
    struct Result: Equatable, Sendable {
        var output: URL
        var pageCount: Int
        var fieldCount: Int
        var addedNames: [String]
    }

    enum CreateError: LocalizedError, Equatable {
        case unreadableSource
        case secured
        case signed
        case outputExists
        case samePath
        case invalid(String)
        case writeFailed
        case verificationFailed

        var errorDescription: String? {
            switch self {
            case .unreadableSource: "Could not read this PDF"
            case .secured: "Encrypted or locked PDFs cannot be edited"
            case .signed: "This PDF has signature fields; adding fields would invalidate them"
            case .outputExists: "Output already exists"
            case .samePath: "Output must differ from the source"
            case .invalid(let reason): reason
            case .writeFailed: "Could not write the new PDF"
            case .verificationFailed: "The new PDF could not be verified"
            }
        }
    }

    static func create(from source: URL,
                       fields: [PDFFormCreateCore.Field],
                       to output: URL) throws -> Result {
        guard source.standardizedFileURL != output.standardizedFileURL else {
            throw CreateError.samePath
        }
        guard !FileManager.default.fileExists(atPath: output.path) else {
            throw CreateError.outputExists
        }
        guard let document = PDFDocument(url: source) else {
            throw CreateError.unreadableSource
        }
        guard !document.isEncrypted, !document.isLocked else {
            throw CreateError.secured
        }
        let pageCount = document.pageCount
        for index in 0..<pageCount {
            guard let page = document.page(at: index) else { continue }
            if page.annotations.contains(where: {
                $0.widgetFieldType == PDFAnnotationWidgetSubtype.signature
            }) {
                throw CreateError.signed
            }
        }
        let validated: [PDFFormCreateCore.Field]
        switch PDFFormCreateCore.validate(fields, pageCount: pageCount) {
        case .success(let values): validated = values
        case .failure(let error): throw CreateError.invalid(error.localizedDescription)
        }

        for field in validated {
            guard let page = document.page(at: field.page - 1) else {
                throw CreateError.invalid("Page \(field.page) is missing")
            }
            let bounds = page.bounds(for: .mediaBox)
            let rect = PDFFormCreateCore.pageRect(field.rect, pageBounds: bounds)
            // 字段名/类型/值必须在 withProperties 里给：新建 annotation 的
            // fieldName setter 不写 /T，PDFKit 会按 textN 自动命名。
            var properties: [String: Any] = [
                "/T": field.name as NSString,
                "/FT": (field.type == .text ? "/Tx" : "/Btn") as NSString,
            ]
            switch field.type {
            case .text:
                let value = field.defaultValue ?? ""
                properties["/V"] = value as NSString
            case .checkbox:
                let state = (field.checked ?? false) ? "/On" : "/Off"
                properties["/V"] = state as NSString
                properties["/AS"] = state as NSString
            }
            let annotation = PDFAnnotation(bounds: rect, forType: .widget,
                                           withProperties: properties)
            annotation.color = NSColor.black
            switch field.type {
            case .text:
                annotation.widgetFieldType = .text
                annotation.widgetStringValue = field.defaultValue ?? ""
                annotation.widgetDefaultStringValue = field.defaultValue ?? ""
                annotation.font = NSFont.systemFont(ofSize: max(8, rect.height * 0.55))
                annotation.fontColor = NSColor.black
                annotation.backgroundColor = NSColor.white
            case .checkbox:
                annotation.widgetFieldType = .button
                annotation.widgetControlType = .checkBoxControl
                annotation.buttonWidgetStateString = "On"
                annotation.buttonWidgetState = (field.checked ?? false) ? .onState : .offState
                annotation.backgroundColor = NSColor.white
            }
            page.addAnnotation(annotation)
        }

        guard document.write(to: output),
              let reopened = PDFDocument(url: output) else {
            throw CreateError.writeFailed
        }
        var found = Set<String>()
        for index in 0..<reopened.pageCount {
            guard let page = reopened.page(at: index) else { continue }
            for annotation in page.annotations where annotation.type == "Widget" {
                if let name = annotation.fieldName, !name.isEmpty {
                    found.insert(name)
                }
            }
        }
        guard validated.allSatisfy({ found.contains($0.name) }) else {
            throw CreateError.verificationFailed
        }
        return Result(output: output, pageCount: reopened.pageCount,
                      fieldCount: found.count,
                      addedNames: validated.map(\.name))
    }
}
