import Foundation
import PDFKit

guard CommandLine.arguments.count > 1,
      let document = PDFDocument(url: URL(fileURLWithPath: CommandLine.arguments[1]))
else {
    print("")
    exit(1)
}
print(document.string ?? "")
