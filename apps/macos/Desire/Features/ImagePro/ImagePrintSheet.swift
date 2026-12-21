import AppKit
import SwiftUI

/// 打印面板（v0.8.88 批 2 件 8）：纸张/方向/缩放/边距；确认后走系统打印面板。
/// 物理打印只从 UI 发起——Agent/桥只拿预检几何。
struct ImagePrintSheet: View {
    @ObservedObject var session: ImageEditorSession
    @Environment(\.dismiss) private var dismiss

    @State private var paper = "A4"
    @State private var landscape = false
    @State private var fit = true
    @State private var margins = 12.0

    var body: some View {
        DesireSheetScaffold(
            icon: "printer",
            title: String(localized: "Print Image"),
            width: 340,
            height: 380,
            actions: { EmptyView() },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    DesireSectionCard(padding: 10) {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(String(localized: "Paper"))
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Picker("", selection: $paper) {
                                    Text("A4").tag("A4")
                                    Text("Letter").tag("Letter")
                                }
                                .labelsHidden()
                                .frame(width: 120)
                            }
                            Toggle(String(localized: "Landscape"), isOn: $landscape)
                                .font(.system(size: 10.5))
                            Toggle(String(localized: "Fit to page"), isOn: $fit)
                                .font(.system(size: 10.5))
                            HStack {
                                Text(String(localized: "Margins"))
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                                Slider(value: $margins, in: 0...50)
                                Text(verbatim: "\(Int(margins)) pt")
                                    .font(.system(size: 9.5, design: .monospaced))
                                    .frame(width: 44, alignment: .trailing)
                            }
                        }
                    }
                    if let image = session.document.composite() {
                        let info = ImagePrintCore.preflight(
                            imageWidth: image.width, imageHeight: image.height,
                            paper: paper, landscape: landscape, fit: fit, margins: margins)
                        Text(String(localized: "Printed at \(Int(info.scale * 100))% on \(paper)\(landscape ? " landscape" : "")"))
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Spacer()
                    Button(String(localized: "Cancel")) { dismiss() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Button(String(localized: "Print…")) { printDocument() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                }
            }
        )
    }

    private func printDocument() {
        guard let image = session.document.composite() else { return }
        ImagePrintCore.runPrint(image: image, paper: paper,
                                landscape: landscape, fit: fit, margins: margins)
        dismiss()
    }
}

/// 打印预检/执行（v0.8.88）：几何计算纯函数，执行走 NSPrintOperation。
enum ImagePrintCore {
    struct Preflight {
        var pageWidth: Double
        var pageHeight: Double
        var scale: Double
    }

    static func paperSize(_ paper: String) -> (Double, Double) {
        switch paper {
        case "Letter": return (612, 792)       // 8.5×11 in @72dpi
        default: return (595.28, 841.89)      // A4 @72dpi
        }
    }

    static func preflight(imageWidth: Int, imageHeight: Int,
                          paper: String, landscape: Bool,
                          fit: Bool, margins: Double) -> Preflight {
        let size = paperSize(paper)
        let pageW = landscape ? size.1 : size.0
        let pageH = landscape ? size.0 : size.1
        let availableW = max(1, pageW - margins * 2)
        let availableH = max(1, pageH - margins * 2)
        let w = Double(max(1, imageWidth)), h = Double(max(1, imageHeight))
        let scale = fit ? min(availableW / w, availableH / h) : 1
        return Preflight(pageWidth: pageW, pageHeight: pageH, scale: scale)
    }

    static func runPrint(image: CGImage, paper: String, landscape: Bool,
                         fit: Bool, margins: Double) {
        let info = preflight(imageWidth: image.width, imageHeight: image.height,
                             paper: paper, landscape: landscape, fit: fit,
                             margins: margins)
        let printInfo = NSPrintInfo.shared.copy() as! NSPrintInfo
        printInfo.paperSize = NSSize(width: info.pageWidth, height: info.pageHeight)
        printInfo.orientation = landscape ? .landscape : .portrait
        printInfo.topMargin = margins
        printInfo.bottomMargin = margins
        printInfo.leftMargin = margins
        printInfo.rightMargin = margins
        printInfo.horizontalPagination = .automatic
        printInfo.verticalPagination = .automatic
        printInfo.isHorizontallyCentered = true
        printInfo.isVerticallyCentered = true
        let scaled = NSSize(width: Double(image.width) * info.scale,
                            height: Double(image.height) * info.scale)
        let view = ImagePrintView(image: image, size: scaled)
        let operation = NSPrintOperation(view: view, printInfo: printInfo)
        operation.showsPrintPanel = true
        operation.showsProgressPanel = true
        guard let window = NSApplication.shared.keyWindow
            ?? NSApplication.shared.mainWindow
            ?? NSApplication.shared.windows.first else { return }
        operation.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
    }
}

private final class ImagePrintView: NSView {
    private let image: CGImage
    private let size: NSSize

    init(image: CGImage, size: NSSize) {
        self.image = image
        self.size = size
        super.init(frame: NSRect(origin: .zero, size: size))
    }

    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.current?.cgContext.draw(
            image, in: CGRect(origin: .zero, size: size))
    }
}
