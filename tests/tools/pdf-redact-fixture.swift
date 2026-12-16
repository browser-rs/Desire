import AppKit
import PDFKit
import CoreGraphics

/// 生成/检查涂黑验证夹具（v0.9.32 O-04）：
///   swift pdf-redact-fixture.swift <out.pdf>             # 3 页含可选文字 + 页 1 矩形批注
///   swift pdf-redact-fixture.swift <in.pdf> --inspect    # JSON: 每页文字/批注/边界
let args = CommandLine.arguments
let path = args[1]
let url = URL(fileURLWithPath: path)

if args.count >= 3, args[2] == "--inspect" {
    guard let doc = PDFDocument(url: url) else {
        print("{\"error\":\"unreadable\"}")
        exit(1)
    }
    var pages: [[String: Any]] = []
    for index in 0..<doc.pageCount {
        guard let page = doc.page(at: index) else { continue }
        let box = page.bounds(for: .mediaBox)
        pages.append([
            "width": box.width, "height": box.height,
            "rotation": page.rotation,
            "text": page.string ?? "",
            "annotations": page.annotations.map { $0.type ?? "" },
        ])
    }
    let payload: [String: Any] = ["pageCount": doc.pageCount, "pages": pages]
    let data = try! JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
    print(String(data: data, encoding: .utf8)!)
    exit(0)
}

let mediaBox = CGRect(x: 0, y: 0, width: 400, height: 500)
let titles = ["SECRET-ALPHA page one", "KEEP-PAGE-2 visible text", "KEEP-PAGE-3 visible text"]
let consumer = CGDataConsumer(url: url as CFURL)!
guard let ctx = CGContext(consumer: consumer, mediaBox: nil, nil) else {
    fputs("cannot create PDF context\n", stderr)
    exit(1)
}
for title in titles {
    var box = mediaBox
    let boxData = Data(bytes: &box, count: MemoryLayout<CGRect>.size)
    ctx.beginPDFPage([kCGPDFContextMediaBox as String: boxData] as CFDictionary)
    ctx.setFillColor(CGColor(gray: 1, alpha: 1))
    ctx.fill(mediaBox)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
    let text = NSAttributedString(string: title, attributes: [
        .font: NSFont.systemFont(ofSize: 22),
        .foregroundColor: NSColor.black,
    ])
    text.draw(at: CGPoint(x: 40, y: 330))
    NSGraphicsContext.restoreGraphicsState()
    ctx.endPDFPage()
}
ctx.closePDF()

guard let doc = PDFDocument(url: url) else {
    fputs("cannot reopen generated PDF\n", stderr)
    exit(1)
}
if let page = doc.page(at: 0) {
    let annotation = PDFAnnotation(bounds: CGRect(x: 40, y: 300, width: 320, height: 140),
                                   forType: .square, withProperties: nil)
    page.addAnnotation(annotation)
}
let tmp = url.deletingLastPathComponent().appendingPathComponent(".pdf-redact-fixture-tmp.pdf")
guard doc.write(to: tmp) else {
    fputs("cannot write annotated PDF\n", stderr)
    exit(1)
}
try? FileManager.default.removeItem(at: url)
do {
    try FileManager.default.moveItem(at: tmp, to: url)
} catch {
    fputs("cannot move annotated PDF: \(error)\n", stderr)
    exit(1)
}
print("{\"ok\":true,\"path\":\"\(url.path)\"}")
