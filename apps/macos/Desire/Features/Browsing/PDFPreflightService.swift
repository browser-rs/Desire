import CoreGraphics
import Foundation
import PDFKit

/// PDF 只读兼容预检服务（v0.9.37 O-10）。
/// 只读页面/批注/表单/签名域/附件计数与文本层存在性，不返回页面文本，
/// 不写文件；超扫描上限标记 scanLimited 而不崩溃。
@MainActor
enum PDFPreflightService {
    private struct ScanResult: Sendable {
        var input: PDFPreflightCore.Input?
        var code: String?
        var sizeBytes: Int
    }

    private static func failure(_ code: String, _ message: String = "") -> [String: Any] {
        ["ok": false, "code": code, "error": "Error: \(code)",
         "message": message.isEmpty ? code : message]
    }

    nonisolated private static func attachmentCount(url: URL) -> Int? {
        guard let doc = CGPDFDocument(url as CFURL),
              let catalog = doc.catalog else { return nil }
        var names: CGPDFDictionaryRef?
        guard CGPDFDictionaryGetDictionary(catalog, "Names", &names), let names else {
            return 0
        }
        var embedded: CGPDFDictionaryRef?
        guard CGPDFDictionaryGetDictionary(names, "EmbeddedFiles", &embedded),
              let embedded else { return 0 }
        var arr: CGPDFArrayRef?
        guard CGPDFDictionaryGetArray(embedded, "Names", &arr), let arr else {
            return 0
        }
        return CGPDFArrayGetCount(arr) / 2
    }

    static func inspect(path rawPath: String) async -> [String: Any] {
        let path = (rawPath as NSString).expandingTildeInPath
        guard !path.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return failure("invalid-input", "path is required")
        }
        let url = URL(fileURLWithPath: path).standardizedFileURL
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir),
              !isDir.boolValue else {
            return failure("not-found", "PDF file does not exist")
        }
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        let scanned = await Task.detached(priority: .utility) { () -> ScanResult in
            guard let document = PDFDocument(url: url) else {
                return ScanResult(input: nil, code: "invalid-pdf", sizeBytes: size)
            }
            guard document.pageCount > 0 else {
                return ScanResult(input: nil, code: "invalid-pdf", sizeBytes: size)
            }
            let encrypted = document.isEncrypted
            let locked = document.isLocked
            let pageCount = document.pageCount
            let scanPages = min(pageCount, PDFPreflightCore.maxScanPages)
            var textPages = 0
            var annotationCounts: [String: Int] = [:]
            var fieldCounts: [String: Int] = [:]
            var annotationTotal = 0
            var fieldTotal = 0
            var scanLimited = scanPages < pageCount
            for index in 0..<scanPages {
                if Task.isCancelled { break }
                guard let page = document.page(at: index) else { continue }
                if let text = page.string,
                   !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    textPages += 1
                }
                for annotation in page.annotations {
                    if annotationTotal >= PDFPreflightCore.maxAnnotations {
                        scanLimited = true
                        break
                    }
                    annotationTotal += 1
                    if annotation.type == "Widget" {
                        if fieldTotal < PDFPreflightCore.maxFields {
                            fieldTotal += 1
                            let kind = PDFFormFieldCore.classify(
                                fieldType: annotation.widgetFieldType.rawValue,
                                controlType: annotation.widgetControlType.rawValue)
                            fieldCounts[kind.rawValue, default: 0] += 1
                        } else {
                            scanLimited = true
                        }
                    } else {
                        let type = annotation.type ?? "Unknown"
                        annotationCounts[type, default: 0] += 1
                    }
                }
                if scanLimited, annotationTotal >= PDFPreflightCore.maxAnnotations { break }
            }
            let hasSignature = (fieldCounts["signature"] ?? 0) > 0
            let input = PDFPreflightCore.Input(
                encrypted: encrypted, locked: locked, pageCount: pageCount,
                scannedPages: scanPages, textPages: textPages,
                annotationCounts: annotationCounts, fieldCounts: fieldCounts,
                hasSignatureFields: hasSignature,
                attachmentCount: attachmentCount(url: url),
                hasOutline: document.outlineRoot != nil, scanLimited: scanLimited)
            return ScanResult(input: input, code: nil, sizeBytes: size)
        }.value
        if let code = scanned.code { return failure(code) }
        guard let input = scanned.input else { return failure("invalid-pdf") }
        let report = PDFPreflightCore.assess(input)
        var out = report.bridgeJSON
        out["path"] = url.path
        out["readOnly"] = true
        out["sizeBytes"] = scanned.sizeBytes
        out["pageCount"] = input.pageCount
        out["scannedPages"] = input.scannedPages
        out["summary"] = report.summary
        return out
    }
}
