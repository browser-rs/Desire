import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// 演示文稿查看器（v0.8.26 办公增强）：PPTX 直开——按幻灯片顺序列出
/// 标题 / 要点 / 备注，可导出 Markdown 或 PDF。解析走 `PresentationReader`
/// （系统 unzip + DrawingML XML），不依赖 Office。
struct PresentationViewerView: View {
    @Environment(\.appAccent) private var appAccent: Color
    let fileURL: URL
    let fileName: String
    let onBack: () -> Void

    @State private var document: PresentationDocument?
    @State private var loadError: String?
    @State private var isLoading = true
    @State private var includeNotes = true
    @State private var flashNote: String?
    @State private var exporting = false
    /// 幻灯片文字编辑（v0.9.5 件 7-1）：只对 .pptx 开放。
    @State private var showTextEditor = false
    /// 主题色板（v0.9.18 ⑦-1）：dk1/lt1/accent1-6。
    @State private var themeColors: [PPTXImageReplaceCore.ThemeColor] = []
    /// 图片缩略图（v0.9.19 ⑦-2）：包内 media 路径 → NSImage（懒加载）。
    @State private var thumbnails: [String: NSImage] = [:]
    @State private var previewThumbnail: NSImage?
    @State private var showThumbnailPreview = false

    var body: some View {
        VStack(spacing: 0) {
            header
            if let loadError {
                VStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 24))
                        .foregroundStyle(.secondary)
                    Text(loadError)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 420)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let document {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        if let flashNote {
                            Text(flashNote)
                                .font(.system(size: 11))
                                .foregroundStyle(appAccent)
                        }
                        ForEach(document.slides, id: \.index) { slide in
                            slideCard(slide)
                        }
                    }
                    .padding(16)
                }
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            statusBar
        }
        .background(Color(nsColor: .controlBackgroundColor))
        .onAppear(perform: load)
        .sheet(isPresented: $showTextEditor) {
            PresentationTextEditorSheet(fileURL: fileURL) {
                load()
                flash(String(localized: "Slide text saved · backup: .pptx.bak"))
            }
        }
        .sheet(isPresented: $showThumbnailPreview) {
            VStack(spacing: 12) {
                if let previewThumbnail {
                    Image(nsImage: previewThumbnail)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 720, maxHeight: 540)
                }
                Button(String(localized: "Close")) { showThumbnailPreview = false }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(16)
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Button { onBack() } label: {
                Label(String(localized: "Back to Page"), systemImage: "chevron.left")
                    .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.plain)
            .foregroundStyle(appAccent)
            Text(fileName)
                .font(.system(size: 11))
                .lineLimit(1)
                .truncationMode(.middle)
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            if !themeColors.isEmpty {
                HStack(spacing: 3) {
                    ForEach(themeColors, id: \.name) { color in
                        Circle()
                            .fill(Self.color(hex: color.hex))
                            .frame(width: 12, height: 12)
                            .overlay(Circle().strokeBorder(.primary.opacity(0.18)))
                            .help("\(color.name) #\(color.hex)")
                    }
                }
                .accessibilityLabel(String(localized: "Theme colors"))
            }
            Toggle(String(localized: "Show Notes"), isOn: $includeNotes)
                .toggleStyle(.checkbox)
                .controlSize(.small)
            if fileURL.pathExtension.lowercased() == "pptx" {
                Button(String(localized: "Edit Text…")) { showTextEditor = true }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(document == nil)
                Button(String(localized: "Insert Image Slide…")) { insertImageSlide() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(document == nil || exporting)
            }
            Button(String(localized: "Copy Markdown")) { copyMarkdown() }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(document == nil)
            Button(String(localized: "Export Markdown…")) { exportMarkdown() }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(document == nil)
            Button(String(localized: "Export PPTX…")) { exportPPTX() }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(document == nil || exporting)
            Button(String(localized: "Export PDF…")) { exportPDF() }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(document == nil || exporting)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private func slideCard(_ slide: PresentationSlide) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text("\(slide.index)")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(appAccent)
                    .frame(width: 22, height: 18)
                    .background(Capsule().fill(appAccent.opacity(0.12)))
                Text(slide.title.isEmpty ? String(localized: "Slide \(slide.index)") : slide.title)
                    .font(.system(size: 14, weight: .semibold))
                    .textSelection(.enabled)
            }
            if !slide.images.isEmpty {
                HStack(alignment: .center, spacing: 6) {
                    ForEach(Array(slide.images.prefix(4).enumerated()), id: \.offset) { _, image in
                        Button {
                            previewThumbnail = thumbnails[image.mediaPath]
                            showThumbnailPreview = previewThumbnail != nil
                        } label: {
                            Group {
                                if let thumb = thumbnails[image.mediaPath] {
                                    Image(nsImage: thumb)
                                        .resizable()
                                        .scaledToFit()
                                } else {
                                    Image(systemName: "photo")
                                        .font(.system(size: 14))
                                        .foregroundStyle(.tertiary)
                                }
                            }
                            .frame(width: 64, height: 44)
                            .background(Color.secondary.opacity(0.08))
                            .clipShape(RoundedRectangle(cornerRadius: 5))
                            .overlay(RoundedRectangle(cornerRadius: 5)
                                .strokeBorder(.primary.opacity(0.12)))
                        }
                        .buttonStyle(.plain)
                        .help(image.name.isEmpty ? image.mediaPath : image.name)
                        .contextMenu {
                            Button(String(localized: "Replace Image…")) {
                                replaceImage(slide: slide, image: image)
                            }
                        }
                    }
                    if slide.images.count > 4 {
                        Text(verbatim: "+\(slide.images.count - 4)")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.tertiary)
                    }
                    Text(String(localized: "\(slide.images.count) image(s)"))
                        .font(.system(size: 9.5))
                        .foregroundStyle(.tertiary)
                }
                .padding(.leading, 30)
            }
            if !slide.bullets.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(Array(slide.bullets.enumerated()), id: \.offset) { _, bullet in
                        HStack(alignment: .top, spacing: 6) {
                            Text("•")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .padding(.leading, CGFloat(min(max(bullet.level, 0), 6)) * 14)
                            Text(bullet.text)
                                .font(.system(size: 12.5))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .padding(.leading, 30)
            }
            if includeNotes, !slide.notes.isEmpty {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "note.text")
                        .font(.system(size: 9))
                        .foregroundStyle(.tertiary)
                        .padding(.top, 2)
                    Text(slide.notes.joined(separator: " / "))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.08)))
                .padding(.leading, 30)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .textBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 10)
            .strokeBorder(Color(nsColor: .separatorColor).opacity(0.35), lineWidth: 0.5))
    }

    private var statusBar: some View {
        HStack(spacing: 12) {
            if let document {
                Text(String(localized: "\(document.slides.count) slides"))
                    .monospacedDigit()
                Text(document.title)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            Text(fileURL.path)
                .lineLimit(1)
                .truncationMode(.middle)
                .foregroundStyle(.tertiary)
        }
        .font(.system(size: 10))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(.bar)
    }

    private func load() {
        let url = fileURL
        Task { @MainActor in
            let result = await Task.detached { PresentationReader.read(url: url) }.value
            isLoading = false
            switch result {
            case .success(let doc):
                document = doc
                themeColors = PresentationImageReplacer.theme(of: url)
                loadThumbnails(doc)
            case .failure(let error):
                loadError = error.message
            }
        }
    }

    private static func color(hex: String) -> Color {
        let clean = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard clean.count == 6, let value = UInt32(clean, radix: 16) else {
            return .secondary
        }
        return Color(red: Double((value >> 16) & 0xFF) / 255,
                     green: Double((value >> 8) & 0xFF) / 255,
                     blue: Double(value & 0xFF) / 255)
    }

    private func markdown() -> String {
        guard let document else { return "" }
        return PresentationReaderCore.markdown(title: document.title, slides: document.slides,
                                               includeNotes: includeNotes)
    }

    private func copyMarkdown() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(markdown(), forType: .string)
        flash(String(localized: "Copied Markdown"))
    }

    private func exportMarkdown() {
        guard let document else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = fileURL.deletingPathExtension().lastPathComponent + ".md"
        panel.allowedContentTypes = [.plainText]
        guard panel.runModal() == .OK, let dest = panel.url else { return }
        do {
            try markdown().write(to: dest, atomically: true, encoding: .utf8)
            flash(String(localized: "Exported → \(dest.lastPathComponent)"))
        } catch {
            flash(String(localized: "Export failed: \(error.localizedDescription)"))
        }
        _ = document
    }

    private func exportPPTX() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = fileURL.deletingPathExtension().lastPathComponent + ".pptx"
        if let type = UTType(filenameExtension: "pptx") { panel.allowedContentTypes = [type] }
        guard panel.runModal() == .OK, let dest = panel.url else { return }
        // v0.9.15 ⑦-2：查看器不持有可编辑的 deck；原样复制才能保留未编辑
        // slide 的图片、关系、主题与版式（此前重建 deck 会丢图和布局）。
        exporting = true
        do {
            if FileManager.default.fileExists(atPath: dest.path) {
                try FileManager.default.removeItem(at: dest)
            }
            try FileManager.default.copyItem(at: fileURL, to: dest)
            exporting = false
            flash(String(localized: "Exported → \(dest.lastPathComponent)"))
        } catch {
            exporting = false
            flash(String(localized: "PPTX export failed"))
        }
    }

    /// 追加一页全屏图片（v0.9.15 ⑦-2）：选图 → 另存新 .pptx，原文件不动。
    private func insertImageSlide() {
        let open = NSOpenPanel()
        open.canChooseFiles = true
        open.canChooseDirectories = false
        open.allowsMultipleSelection = false
        open.allowedContentTypes = [.png, .jpeg]
        guard open.runModal() == .OK, let image = open.url else { return }

        let save = NSSavePanel()
        save.nameFieldStringValue = fileURL.deletingPathExtension().lastPathComponent
            + "-with-image.pptx"
        if let type = UTType(filenameExtension: "pptx") {
            save.allowedContentTypes = [type]
        }
        guard save.runModal() == .OK, let dest = save.url else { return }
        exporting = true
        Task { @MainActor in
            let outcome = await Task.detached {
                Result { try PresentationImageInsert.insert(
                    from: fileURL, image: image, to: dest) }
            }.value
            exporting = false
            switch outcome {
            case .success(let result):
                flash(String(localized: "Image slide added → \(dest.lastPathComponent) (\(result.slides) slides)"))
            case .failure(let error):
                flash(String(localized: "Could not insert the image slide: \(error.localizedDescription)"))
            }
        }
    }

    private func exportPDF() {
        guard let document else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = fileURL.deletingPathExtension().lastPathComponent + ".pdf"
        panel.allowedContentTypes = [.pdf]
        guard panel.runModal() == .OK, let dest = panel.url else { return }
        exporting = true
        let html = PresentationReaderCore.html(title: document.title, slides: document.slides,
                                               includeNotes: includeNotes)
        Task { @MainActor in
            let ok = await DocumentConvert.renderHTMLToPDF(html, to: dest)
            exporting = false
            flash(ok ? String(localized: "Exported → \(dest.lastPathComponent)")
                     : String(localized: "PDF export failed"))
        }
    }

    /// 缩略图懒加载（v0.9.19 ⑦-2）：每张 media 只读一次，最多 40 张。
    private func loadThumbnails(_ document: PresentationDocument) {
        let url = fileURL
        var paths: [String] = []
        for slide in document.slides {
            for image in slide.images where !paths.contains(image.mediaPath) {
                paths.append(image.mediaPath)
            }
        }
        paths = Array(paths.prefix(40))
        DispatchQueue.global(qos: .utility).async {
            var loaded: [String: NSImage] = [:]
            for path in paths {
                if let data = PresentationReader.mediaData(url: url, path: path),
                   let image = NSImage(data: data) {
                    loaded[path] = image
                }
            }
            DispatchQueue.main.async {
                thumbnails = loaded
            }
        }
    }

    /// 右键缩略图替换（v0.9.19 ⑦-2）：复用 PresentationImageReplacer（共用
    /// media 会新增一份、只改本页 rel），输出新文件。
    private func replaceImage(slide: PresentationSlide,
                              image: PPTXImageCore.SlideImage) {
        let open = NSOpenPanel()
        open.allowedContentTypes = [.png, .jpeg]
        open.canChooseDirectories = false
        open.allowsMultipleSelection = false
        guard open.runModal() == .OK, let chosen = open.url else { return }
        let save = NSSavePanel()
        let base = (fileName as NSString).deletingPathExtension
        save.nameFieldStringValue = "\(base)-slide\(slide.index)-replaced.pptx"
        save.allowedContentTypes = [.init(filenameExtension: "pptx") ?? .data]
        guard save.runModal() == .OK, let out = save.url else { return }
        let pictureIndex = slide.images.firstIndex {
            $0.relationshipID == image.relationshipID
        } ?? 0
        do {
            let result = try PresentationImageReplacer.replace(
                from: fileURL, image: chosen, slideIndex: slide.index,
                pictureIndex: pictureIndex,
                pictureName: image.name.isEmpty ? nil : image.name, to: out)
            flash(String(localized: "Image replaced → \(out.lastPathComponent) (\(result.mediaPath))"))
        } catch {
            flash(String(localized: "Replace failed: \(error.localizedDescription)"))
        }
    }

    private func flash(_ text: String) {
        flashNote = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            if flashNote == text { flashNote = nil }
        }
    }
}
