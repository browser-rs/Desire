import AppKit
import PDFKit

/// 生成/检查 AcroForm 夹具（v0.9.6 件 7-2）。
///   swift pdf-form-fixture.swift <out.pdf>              # 生成
///   swift pdf-form-fixture.swift <in.pdf> --inspect    # 打印字段状态 JSON
let args = CommandLine.arguments
let path = args[1]

if args.count >= 3, args[2] == "--geometry" {
    // v0.9.20 H5：逐页几何（flatten 旋转页的断言面）。
    guard let doc = PDFDocument(url: URL(fileURLWithPath: path)) else {
        print("[]")
        exit(1)
    }
    var pages: [[String: Any]] = []
    for i in 0..<doc.pageCount {
        guard let page = doc.page(at: i) else { continue }
        let box = page.bounds(for: .mediaBox)
        pages.append(["width": box.width, "height": box.height, "rotation": page.rotation])
    }
    let data = try! JSONSerialization.data(withJSONObject: pages, options: [.sortedKeys])
    print(String(data: data, encoding: .utf8)!)
    exit(0)
}

if args.count >= 3, args[2] == "--inspect" {
    guard let doc = PDFDocument(url: URL(fileURLWithPath: path)),
          let page = doc.page(at: 0) else {
        print("[]")
        exit(1)
    }
    var fields: [[String: Any]] = []
    for a in page.annotations where a.type == "Widget" {
        var row: [String: Any] = [
            "name": a.fieldName ?? "",
            "type": a.widgetFieldType.rawValue,
            "control": a.widgetControlType.rawValue,
            "state": a.buttonWidgetState.rawValue,
            "value": a.widgetStringValue ?? "",
            "choices": a.choices ?? [],
        ]
        if !a.buttonWidgetStateString.isEmpty {
            row["stateName"] = a.buttonWidgetStateString
        }
        fields.append(row)
    }
    let data = try! JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys])
    print(String(data: data, encoding: .utf8)!)
    exit(0)
}

// --wide：横版页（400×260），配 --rotate90 才能验证"显示方向宽高交换"。
let pageSize = args.contains("--wide")
    ? NSSize(width: 400, height: 260) : NSSize(width: 400, height: 400)
let image = NSImage(size: pageSize)
image.lockFocus()
NSColor.white.setFill()
NSRect(x: 0, y: 0, width: pageSize.width, height: pageSize.height).fill()
image.unlockFocus()
let doc = PDFDocument()
let page = PDFPage(image: image)!
doc.insert(page, at: 0)

func widget(_ rect: NSRect, type: PDFAnnotationWidgetSubtype,
            control: Int, name: String) -> PDFAnnotation {
    let annotation = PDFAnnotation(bounds: rect, forType: .widget, withProperties: nil)
    annotation.widgetFieldType = type
    if type == .button {
        annotation.widgetControlType = PDFWidgetControlType(rawValue: control)!
    }
    annotation.fieldName = name
    page.addAnnotation(annotation)
    return annotation
}

let checkbox = widget(NSRect(x: 20, y: 320, width: 20, height: 20),
                      type: .button, control: 2, name: "agree")
checkbox.buttonWidgetStateString = "Yes"
checkbox.buttonWidgetState = .offState

// 单选组：先写 off、最后写 on（radiosInUnison=false，否则会互相顶掉）。
let radioLarge = widget(NSRect(x: 60, y: 280, width: 20, height: 20),
                        type: .button, control: 1, name: "size")
radioLarge.radiosInUnison = false
radioLarge.buttonWidgetStateString = "Large"
radioLarge.setValue("Large", forAnnotationKey: .widgetValue)
radioLarge.buttonWidgetState = .offState
let radioSmall = widget(NSRect(x: 20, y: 280, width: 20, height: 20),
                        type: .button, control: 1, name: "size")
radioSmall.radiosInUnison = false
radioSmall.buttonWidgetStateString = "Small"
radioSmall.setValue("Small", forAnnotationKey: .widgetValue)
radioSmall.buttonWidgetState = .onState

let choice = widget(NSRect(x: 20, y: 220, width: 120, height: 24),
                    type: .choice, control: -1, name: "plan")
choice.choices = ["Basic", "Pro"]
choice.widgetStringValue = "Basic"

let text = widget(NSRect(x: 20, y: 160, width: 160, height: 24),
                  type: .text, control: -1, name: "name")
text.widgetStringValue = "Ada"

if !args.contains("--no-signature") {
    _ = widget(NSRect(x: 20, y: 80, width: 160, height: 30),
               type: .signature, control: -1, name: "sig")
}

if args.contains("--rotate90") {
    page.rotation = 90
}

doc.write(to: URL(fileURLWithPath: path))
print(path)
