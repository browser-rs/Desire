import AppKit
import Foundation

let output = CommandLine.arguments.count > 1
    ? CommandLine.arguments[1] : "/tmp/scan.png"
let size = NSSize(width: 900, height: 500)
let image = NSImage(size: size)
image.lockFocus()
NSColor.white.setFill()
NSRect(origin: .zero, size: size).fill()
let text = "SEARCHABLE MARKER 2026" as NSString
text.draw(at: NSPoint(x: 70, y: 220), withAttributes: [
    .font: NSFont.systemFont(ofSize: 54, weight: .semibold),
    .foregroundColor: NSColor.black,
])
("中文识别标记 2026" as NSString).draw(
    at: NSPoint(x: 70, y: 280), withAttributes: [
        .font: NSFont.systemFont(ofSize: 40, weight: .semibold),
        .foregroundColor: NSColor.black,
    ])
("scanned page without a text layer" as NSString).draw(
    at: NSPoint(x: 70, y: 160), withAttributes: [
        .font: NSFont.systemFont(ofSize: 28),
        .foregroundColor: NSColor.darkGray,
    ])
image.unlockFocus()
guard let tiff = image.tiffRepresentation,
      let rep = NSBitmapImageRep(data: tiff),
      let png = rep.representation(using: .png, properties: [:]) else {
    fatalError("could not render fixture")
}
try png.write(to: URL(fileURLWithPath: output))
print(output)
