import Foundation
import PDFKit

/// PDF 对比 Service（v0.9.25 ⑦-1）：PDFKit 取页文本在 detached 任务里做（不占
/// 主线程；文档在闭包内创建/使用/释放），比较与报告交给 `PDFCompareCore`。
@MainActor
enum PDFCompareService {
    enum Failure: LocalizedError, Sendable {
        case unreadable(String)
        case locked(String)
        case tooManyPages(String, Int)
        case contentTooLarge(String)

        var errorDescription: String? {
            switch self {
            case .unreadable(let name): "Could not read \(name)"
            case .locked(let name): "\(name) is password-protected — unlock it first"
            case .tooManyPages(let name, let count): "\(name) has \(count) pages (limit is 300); split or trim before comparing"
            case .contentTooLarge(let name): "\(name) has too much text to compare at once"
            }
        }
    }

    static func compare(aURL: URL, bURL: URL,
                        options: PDFCompareCore.Options = .init()) async
        -> Result<PDFCompareCore.Report, Failure> {
        let aPath = aURL.path
        let bPath = bURL.path
        let opts = options
        return await Task.detached(priority: .userInitiated) {
            compareSync(aPath: aPath, bPath: bPath, options: opts)
        }.value
    }

    private nonisolated static func compareSync(aPath: String, bPath: String,
                                               options: PDFCompareCore.Options)
        -> Result<PDFCompareCore.Report, Failure> {
        switch extractPages(path: aPath, options: options) {
        case .failure(let failure): return .failure(failure)
        case .success(let aPages):
            switch extractPages(path: bPath, options: options) {
            case .failure(let failure): return .failure(failure)
            case .success(let bPages):
                switch PDFCompareCore.compare(aPages: aPages, bPages: bPages, options: options) {
                case .success(let report): return .success(report)
                case .failure(let failure):
                    return .failure(failure == .tooManyPages
                        ? .tooManyPages(URL(fileURLWithPath: bPath).lastPathComponent, max(aPages.count, bPages.count))
                        : .contentTooLarge(URL(fileURLWithPath: bPath).lastPathComponent))
                }
            }
        }
    }

    private nonisolated static func extractPages(path: String, options: PDFCompareCore.Options)
        -> Result<[String], Failure> {
        let name = URL(fileURLWithPath: path).lastPathComponent
        guard let doc = PDFDocument(url: URL(fileURLWithPath: path)) else {
            return .failure(.unreadable(name))
        }
        guard !doc.isLocked else { return .failure(.locked(name)) }
        guard doc.pageCount <= options.maxPages else {
            return .failure(.tooManyPages(name, doc.pageCount))
        }
        var pages: [String] = []
        var total = 0
        for i in 0..<doc.pageCount {
            let text = doc.page(at: i)?.string ?? ""
            let capped = String(text.prefix(options.maxCharsPerPage))
            total += capped.count
            guard total <= options.maxTotalChars else { return .failure(.contentTooLarge(name)) }
            pages.append(capped)
        }
        return .success(pages)
    }
}
