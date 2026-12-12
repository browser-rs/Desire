import Foundation

/// 文件附件抽取（v0.9.19 ②-1）：复用既有取文管道，结果有界（12k 字符）。
@MainActor
enum AttachmentService {
    static func extract(from url: URL) async -> AttachmentCore.Attachment? {
        guard let kind = AttachmentCore.kind(forExtension: url.pathExtension) else { return nil }
        let limit = AttachmentCore.maxTextChars
        let text: String? = await Task.detached(priority: .userInitiated) { () -> String? in
            switch kind {
            case .pdf:
                return PDFTextExtractor.extractText(from: url, maxChars: limit)
            case .document:
                return DocumentText.extractPlainText(from: url, maxChars: limit)
            case .spreadsheet:
                let sheet = SpreadsheetReader.readXLSX(from: url, maxRows: 400, maxCols: 40)
                    ?? SpreadsheetReader.readCSV(from: url, maxRows: 400, maxCols: 40)
                guard let sheet else { return nil }
                return SpreadsheetReader.markdown(from: sheet)
            case .presentation:
                guard case .success(let doc) = PresentationReader.read(
                    url: url, maxSlides: 40, includeNotes: false) else { return nil }
                return PresentationReaderCore.markdown(title: doc.title, slides: doc.slides,
                                                       includeNotes: false)
            case .text:
                return (try? String(contentsOf: url, encoding: .utf8))
            }
        }.value
        guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        let capped = AttachmentCore.capped(text)
        return AttachmentCore.Attachment(id: UUID(), name: url.lastPathComponent,
                                         kind: kind, text: capped.text,
                                         truncated: capped.truncated)
    }
}
