// PDF 界面尾巴的夹具与探针（v0.9.21 ⑦-1b，tests/ui-tails-e2e.py 用）。
//
//   swift pdf-tails-fixture.swift make <out.pdf>
//       两页、每页三行**矢量文字**（可被 PDFKit 提取）：第 1 页中部是机密行，
//       并预置一个盖住它的矩形批注（查看器「导出涂黑副本」把矩形批注当涂黑区域）。
//   swift pdf-tails-fixture.swift text <in.pdf> <page, 1 起>   打印该页可提取的文字
//   swift pdf-tails-fixture.swift pages <in.pdf>                页数
//   swift pdf-tails-fixture.swift squares <in.pdf>              每页的矩形批注数（JSON）
//   swift pdf-tails-fixture.swift ink <in.pdf> <page>           该页"中灰 / 纯黑"像素占比（JSON）
//   swift pdf-tails-fixture.swift lock <in.pdf> <password>      无密码是否打不开、给定密码能否打开（JSON）
//
// ink 的用途：水印是画在栅格化页面上的半透明灰字——中灰像素占比明显高于原页，
// 就证明水印真的画上去了；涂黑副本则看纯黑像素占比上升、文字提取为空。
import AppKit
import CoreText
import PDFKit

func pageDocument(_ path: String) -> PDFDocument? {
    guard let document = PDFDocument(url: URL(fileURLWithPath: path)), document.pageCount > 0 else {
        return nil
    }
    return document
}

/// 把一页画进 8 位 RGBA 位图，逐像素统计。
func pixelStats(_ page: PDFPage) -> (midGray: Double, black: Double)? {
    let box = page.bounds(for: .mediaBox)
    let scale: CGFloat = 2
    let size = CGSize(width: max(1, box.width * scale), height: max(1, box.height * scale))
    let image = page.thumbnail(of: size, for: .mediaBox)
    guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
    let width = cg.width, height = cg.height
    var pixels = [UInt8](repeating: 0, count: width * height * 4)
    let drawn: Bool = pixels.withUnsafeMutableBytes { buffer in
        guard let context = CGContext(data: buffer.baseAddress, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return false
        }
        context.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
        return true
    }
    guard drawn else { return nil }
    var midGray = 0, black = 0
    for offset in stride(from: 0, to: pixels.count, by: 4) {
        let luminance = (Int(pixels[offset]) + Int(pixels[offset + 1]) + Int(pixels[offset + 2])) / 3
        if (150...240).contains(luminance) { midGray += 1 }
        if luminance < 40 { black += 1 }
    }
    let total = Double(width * height)
    return (Double(midGray) / total, Double(black) / total)
}

func makePDF(_ path: String) -> Bool {
    var media = CGRect(x: 0, y: 0, width: 400, height: 300)
    guard let context = CGContext(URL(fileURLWithPath: path) as CFURL, mediaBox: &media, nil) else {
        return false
    }
    let attributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 14), .foregroundColor: NSColor.black]
    for number in 1...2 {
        context.beginPDFPage(nil)
        let lines = [(40.0, 260.0, "Invoice 2026 - page \(number)"),
                     (40.0, 150.0, "TOPSECRET-99 account number"),
                     (40.0, 40.0, "Thank you for your business")]
        for (x, y, text) in lines {
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
            context.textPosition = CGPoint(x: x, y: y)
            CTLineDraw(line, context)
        }
        context.endPDFPage()
    }
    context.closePDF()
    guard let document = pageDocument(path), let first = document.page(at: 0) else { return false }
    let cover = PDFAnnotation(bounds: CGRect(x: 34, y: 138, width: 232, height: 22),
                              forType: .square, withProperties: nil)
    cover.color = .systemRed
    first.addAnnotation(cover)
    return document.write(to: URL(fileURLWithPath: path))
}

let arguments = CommandLine.arguments
guard arguments.count >= 3 else {
    print("usage: pdf-tails-fixture.swift make|text|squares|ink|lock …")
    exit(2)
}
switch arguments[1] {
case "make":
    exit(makePDF(arguments[2]) ? 0 : 1)
case "text":
    guard arguments.count >= 4, let document = pageDocument(arguments[2]),
          let number = Int(arguments[3]), let page = document.page(at: number - 1) else {
        print("")
        exit(1)
    }
    print(page.string ?? "")
case "pages":
    guard let document = pageDocument(arguments[2]) else { print("0"); exit(1) }
    print(document.pageCount)
case "squares":
    guard let document = pageDocument(arguments[2]) else { print("[]"); exit(1) }
    var counts: [Int] = []
    for index in 0..<document.pageCount {
        // type 不带斜杠（"Square"），常量的 rawValue 带（"/Square"）。
        let square = PDFAnnotationSubtype.square.rawValue.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        counts.append(document.page(at: index)?.annotations.filter { $0.type == square }.count ?? 0)
    }
    print(String(data: try! JSONSerialization.data(withJSONObject: counts), encoding: .utf8)!)
case "ink":
    guard arguments.count >= 4, let document = pageDocument(arguments[2]),
          let number = Int(arguments[3]), let page = document.page(at: number - 1),
          let stats = pixelStats(page) else { print("{}"); exit(1) }
    let report: [String: Double] = ["midGray": stats.midGray, "black": stats.black]
    print(String(data: try! JSONSerialization.data(withJSONObject: report), encoding: .utf8)!)
case "lock":
    // 加密文件在解锁前 pageCount 是 0：这里不能套用 pageDocument 的"至少一页"守卫。
    guard arguments.count >= 4, let document = PDFDocument(url: URL(fileURLWithPath: arguments[2])) else {
        print("{}")
        exit(1)
    }
    let lockedWithoutPassword = document.isLocked && !document.unlock(withPassword: "definitely-wrong")
    let unlocked = document.unlock(withPassword: arguments[3])
    let report: [String: Bool] = ["lockedWithoutPassword": lockedWithoutPassword,
                                  "unlockedWithPassword": unlocked]
    print(String(data: try! JSONSerialization.data(withJSONObject: report), encoding: .utf8)!)
default:
    print("unknown mode: \(arguments[1])")
    exit(2)
}
