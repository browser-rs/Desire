import AppKit
import CoreGraphics
import PDFKit

/// 生成 PDF 预检 E2E 夹具（v0.9.37 O-10）：
///   swift pdf-preflight-fixture.swift <out.pdf> text|scanned|encrypted
let args = CommandLine.arguments
guard args.count >= 3 else {
    fputs("usage: pdf-preflight-fixture.swift <out.pdf> text|scanned|encrypted\n", stderr)
    exit(2)
}
let out = URL(fileURLWithPath: args[1])
let mode = args[2]
let mediaBox = CGRect(x: 0, y: 0, width: 420, height: 320)

func makeTextDocument() -> PDFDocument {
    let data = NSMutableData()
    let consumer = CGDataConsumer(data: data as CFMutableData)!
    guard let ctx = CGContext(consumer: consumer, mediaBox: nil, nil) else {
        fatalError("no context")
    }
    var box = mediaBox
    let boxData = Data(bytes: &box, count: MemoryLayout<CGRect>.size)
    ctx.beginPDFPage([kCGPDFContextMediaBox as String: boxData] as CFDictionary)
    ctx.setFillColor(CGColor(gray: 1, alpha: 1))
    ctx.fill(mediaBox)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
    let text = NSAttributedString(string: "PREFLIGHT-SECRET text layer", attributes: [
        .font: NSFont.systemFont(ofSize: 18),
        .foregroundColor: NSColor.black,
    ])
    text.draw(at: CGPoint(x: 30, y: 200))
    NSGraphicsContext.restoreGraphicsState()
    ctx.endPDFPage()
    ctx.closePDF()
    let doc = PDFDocument(data: data as Data) ?? PDFDocument()
    if let page = doc.page(at: 0) {
        let highlight = PDFAnnotation(bounds: CGRect(x: 30, y: 190, width: 260, height: 36),
                                      forType: .highlight, withProperties: nil)
        page.addAnnotation(highlight)
    }
    return doc
}

func makeScannedDocument() -> PDFDocument {
    let data = NSMutableData()
    let consumer = CGDataConsumer(data: data as CFMutableData)!
    guard let ctx = CGContext(consumer: consumer, mediaBox: nil, nil) else {
        fatalError("no context")
    }
    var box = mediaBox
    let boxData = Data(bytes: &box, count: MemoryLayout<CGRect>.size)
    ctx.beginPDFPage([kCGPDFContextMediaBox as String: boxData] as CFDictionary)
    ctx.setFillColor(CGColor(gray: 1, alpha: 1))
    ctx.fill(mediaBox)
    ctx.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.8, alpha: 1))
    ctx.fill(CGRect(x: 40, y: 80, width: 200, height: 120))
    ctx.endPDFPage()
    ctx.closePDF()
    return PDFDocument(data: data as Data) ?? PDFDocument()
}

switch mode {
case "text":
    guard let doc = makeTextDocument() as PDFDocument?,
          doc.write(to: out) else {
        fputs("write text pdf failed\n", stderr)
        exit(1)
    }
case "scanned":
    guard let doc = makeScannedDocument() as PDFDocument?,
          doc.write(to: out) else {
        fputs("write scanned pdf failed\n", stderr)
        exit(1)
    }
case "encrypted":
    let doc = makeTextDocument()
    guard doc.write(to: out, withOptions: [
        PDFDocumentWriteOption.userPasswordOption: "preflight-pass",
        PDFDocumentWriteOption.ownerPasswordOption: "preflight-pass",
    ]) else {
        fputs("write encrypted pdf failed\n", stderr)
        exit(1)
    }
default:
    fputs("unknown mode\n", stderr)
    exit(2)
}
print("{\"ok\":true,\"path\":\"\(out.path)\"}")
