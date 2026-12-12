import Foundation
import PDFKit

guard CommandLine.arguments.count > 1,
      let document = PDFDocument(url: URL(fileURLWithPath: CommandLine.arguments[1]))
else {
    print("")
    exit(1)
}
if CommandLine.arguments.count > 2 && CommandLine.arguments[2] == "--pages" {
    var rows = ["pages=\(document.pageCount)"]
    for index in 0..<document.pageCount {
        if let page = document.page(at: index) {
            let box = page.bounds(for: .mediaBox)
            rows.append(String(format: "page=%d %.1fx%.1f", index + 1, box.width, box.height))
        }
    }
    print(rows.joined(separator: "\n"))
    exit(0)
}
print(document.string ?? "")
