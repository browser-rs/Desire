import AppKit
import Foundation

/// 白板 → PPTX 导出（v0.9.3 件 7-2）：note/table → 文本页，image → 原图页，
/// mermaid/chart/flow/mindmap → 逐块离屏渲染成 PNG 页（`BoardRenderService`，
/// 与面板同一份渲染器）。写出走 `PresentationWriter` 的最小 OOXML 子集。
@MainActor
enum WhiteboardPPTXExport {
    static func deck(board: WhiteboardSpec, width: CGFloat = 960) async -> PresentationDeck {
        var slides: [PresentationDeck.Slide] = []
        for block in board.blocks {
            switch block.type {
            case WhiteboardBlock.Kind.note:
                slides.append(textSlide(for: block))
            case WhiteboardBlock.Kind.table:
                slides.append(tableSlide(for: block))
            case WhiteboardBlock.Kind.image:
                slides.append(imageSlide(for: block) ?? textSlide(for: block))
            default:
                if let rendered = await renderedSlide(for: block, width: width) {
                    slides.append(rendered)
                } else {
                    slides.append(textSlide(for: block))
                }
            }
        }
        return PresentationDeck(title: board.title, slides: slides)
    }

    /// 便签/源码 → 文本页（`## ` 提升为页标题，`- ` 去掉前缀，缩进转要点层级）。
    static func textSlide(for block: WhiteboardBlock) -> PresentationDeck.Slide {
        var title = block.title ?? ""
        var bullets: [PresentationDeck.Bullet] = []
        for raw in block.content.components(separatedBy: "\n") {
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            if trimmed.hasPrefix("## "), bullets.isEmpty, title.isEmpty {
                title = String(trimmed.dropFirst(3))
                continue
            }
            var text = trimmed
            for prefix in ["- ", "* ", "# "] where text.hasPrefix(prefix) {
                text = String(text.dropFirst(prefix.count))
                break
            }
            let indent = raw.prefix { $0 == " " }.count / 2
            bullets.append(.init(level: min(3, indent), text: text))
        }
        if title.isEmpty, let first = bullets.first?.text {
            // v0.9.34 O-06：提升为页标题后不再把同一条当 bullet 重复一次。
            title = first
            bullets.removeFirst()
        }
        return PresentationDeck.Slide(title: title, bullets: bullets, notes: [],
                                      imageData: nil, imageExtension: nil,
                                      imageWidth: nil, imageHeight: nil)
    }

    /// 表格 → 文本页：首行（或块标题）当页标题，其余行逐条成要点。
    static func tableSlide(for block: WhiteboardBlock) -> PresentationDeck.Slide {
        let lines = block.content.components(separatedBy: "\n").filter {
            !$0.trimmingCharacters(in: .whitespaces).isEmpty
        }
        var rows: [String] = []
        if let table = MarkdownTableCore.parse(lines: lines) {
            let matrix = [table.header] + table.rows
            rows = matrix.map { $0.joined(separator: " · ") }
        } else {
            rows = lines.map { line in
                MarkdownTableCore.splitCells(line).joined(separator: " · ")
            }
        }
        var title = block.title ?? ""
        var body = rows
        if title.isEmpty, let first = rows.first {
            title = first
            body = Array(rows.dropFirst())
        }
        return PresentationDeck.Slide(title: title,
                                      bullets: body.map { .init(level: 0, text: $0) },
                                      notes: [], imageData: nil, imageExtension: nil,
                                      imageWidth: nil, imageHeight: nil)
    }

    /// image 块（data URI）→ 原图页；非 data URI 返回 nil（调用方退回渲染/文本）。
    static func imageSlide(for block: WhiteboardBlock) -> PresentationDeck.Slide? {
        let content = block.content
        guard content.hasPrefix("data:image/"),
              let comma = content.firstIndex(of: ",") else { return nil }
        let header = content[content.startIndex..<comma]
        guard header.hasSuffix(";base64") else { return nil }
        let mime = header.dropFirst("data:".count)
            .split(separator: ";").first.map(String.init) ?? "image/png"
        guard let data = Data(base64Encoded: String(content[content.index(after: comma)...])),
              let rep = NSBitmapImageRep(data: data) else { return nil }
        let ext = (mime.contains("jpeg") || mime.contains("jpg")) ? "jpeg" : "png"
        return PresentationDeck.Slide(title: block.title ?? "", bullets: [], notes: [],
                                      imageData: data, imageExtension: ext,
                                      imageWidth: rep.pixelsWide, imageHeight: rep.pixelsHigh)
    }

    private static func renderedSlide(for block: WhiteboardBlock,
                                      width: CGFloat) async -> PresentationDeck.Slide? {
        let spec = WhiteboardSpec(title: block.title ?? "", blocks: [block])
        guard let result = try? await BoardRenderService.shared.render(spec, width: width),
              let tiff = result.image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else { return nil }
        return PresentationDeck.Slide(title: block.title ?? "", bullets: [], notes: [],
                                      imageData: png, imageExtension: "png",
                                      imageWidth: rep.pixelsWide, imageHeight: rep.pixelsHigh)
    }
}
