import Foundation

/// DOCX 查看器的图片渲染（v0.9.19 ⑦-2，IO 层）：
///
/// 1. 解包到临时目录，按 `DocxImageCore` 把每个内嵌 `<w:drawing>` 换成文本占位符；
/// 2. 用换过占位符的副本跑 `textutil -convert html`（系统转换器不认图，但认文本）；
/// 3. 把占位符换回 `<img>`（图片先落到临时 `assets/`，`baseURL` 指过去），
///    包一层链接，点图片用系统预览打开。
///
/// 没有内嵌图片 / 不是 docx 时返回 nil，调用方回退原文转换（行为不变）。
nonisolated enum DocxImageRenderer {
    struct Output {
        var html: String
        var baseURL: URL?
        var tempDir: URL
        var imageCount: Int
    }

    static func render(file: URL) -> Output? {
        guard file.pathExtension.lowercased() == "docx" else { return nil }
        let fm = FileManager.default
        let temp = fm.temporaryDirectory
            .appendingPathComponent("desire-docx-view-\(UUID().uuidString)")
        guard (try? fm.createDirectory(at: temp, withIntermediateDirectories: true)) != nil
        else { return nil }
        var keep = false
        defer { if !keep { try? fm.removeItem(at: temp) } }
        let docxDir = temp.appendingPathComponent("docx", isDirectory: true)
        let assets = temp.appendingPathComponent("assets", isDirectory: true)
        guard (try? fm.createDirectory(at: docxDir, withIntermediateDirectories: true)) != nil,
              (try? fm.createDirectory(at: assets, withIntermediateDirectories: true)) != nil
        else { return nil }
        guard (try? ProcessTimeout.run(
            executable: URL(fileURLWithPath: "/usr/bin/unzip"),
            arguments: ["-q", "-o", file.path, "-d", docxDir.path],
            timeout: 30))?.status == 0 else { return nil }
        let documentURL = docxDir.appendingPathComponent("word/document.xml")
        let relsURL = docxDir.appendingPathComponent("word/_rels/document.xml.rels")
        guard let documentXML = try? String(contentsOf: documentURL, encoding: .utf8),
              let relsXML = try? String(contentsOf: relsURL, encoding: .utf8) else {
            return nil
        }
        let images = DocxImageCore.images(documentXML: documentXML, relsXML: relsXML)
        let inline = DocxImageCore.inlineImages(images)
        guard !inline.isEmpty else { return nil }
        let placeholderXML = DocxImageCore.replacingInlineDrawingsWithPlaceholders(
            documentXML: documentXML, images: images)
        do {
            try placeholderXML.write(to: documentURL, atomically: true, encoding: .utf8)
        } catch {
            return nil
        }
        let staged = temp.appendingPathComponent("view.docx")
        guard zip(docxDir, to: staged) else { return nil }
        guard let converted = textutilHTML(staged) else { return nil }

        var sources: [String] = []
        for (index, image) in inline.enumerated() {
            let ext = (image.mediaPath as NSString).pathExtension.lowercased()
            let name = "image-\(index + 1).\(ext.isEmpty ? "png" : ext)"
            let target = assets.appendingPathComponent(name)
            let media = docxDir.appendingPathComponent(image.mediaPath)
            try? fm.copyItem(at: media, to: target)
            sources.append(name)
        }
        let html = DocxImageCore.htmlReplacingPlaceholders(converted, sources: sources)
        keep = true
        return Output(html: html, baseURL: assets, tempDir: temp, imageCount: inline.count)
    }

    private static func zip(_ directory: URL, to output: URL) -> Bool {
        let fm = FileManager.default
        let entries = ((try? fm.contentsOfDirectory(atPath: directory.path)) ?? [])
            .filter { !$0.hasPrefix(".") && $0 != "__MACOSX" }
            .sorted()
        guard !entries.isEmpty,
              let result = try? ProcessTimeout.run(
                executable: URL(fileURLWithPath: "/usr/bin/zip"),
                arguments: ["-q", "-r", output.path] + entries,
                timeout: 30, workingDirectory: directory) else { return false }
        return result.status == 0
    }

    private static func textutilHTML(_ file: URL) -> String? {
        guard let result = try? ProcessTimeout.run(
            executable: URL(fileURLWithPath: "/usr/bin/textutil"),
            arguments: ["-convert", "html", "-stdout", file.path],
            timeout: 30, captureStdout: true), result.status == 0,
            let text = String(data: result.stdout, encoding: .utf8), !text.isEmpty else {
            return nil
        }
        return text
    }
}
