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
    /// 窄窗头部模式（v0.9.22 ⑧-3）：< 1020pt 时低频按钮收进菜单。
    @State private var compactHeader = false
    @State private var flashNote: String?
    @State private var exporting = false
    /// 幻灯片文字编辑（v0.9.5 件 7-1）：只对 .pptx 开放。
    @State private var showTextEditor = false
    @State private var showTextSlideSheet = false
    /// 主题色板（v0.9.18 ⑦-1）：dk1/lt1/accent1-6。
    @State private var themeColors: [PPTXImageReplaceCore.ThemeColor] = []
    /// 图片缩略图（v0.9.19 ⑦-2）：包内 media 路径 → NSImage（懒加载）。
    @State private var thumbnails: [String: NSImage] = [:]
    @State private var previewThumbnail: NSImage?
    @State private var showThumbnailPreview = false
    /// 待确认删除的幻灯片号（v0.9.21 ⑦-1a）：nil = 没有弹确认。
    @State private var pendingDelete: Int?
    /// 图片裁剪 sheet（v0.9.25 ⑦-2）。
    @State private var cropRequest: PresentationCropRequest?
    /// 添加批注 sheet（v0.9.27 ⑦-1）。
    @State private var commentRequest: PresentationCommentRequest?
    @State private var showPreflight = false
    @State private var showCleanup = false
    @State private var showBackupHistory = false
    @State private var sourceSnapshot: OfficeSourceSnapshot?
    @State private var conflictStamp: OfficeSourceVersionCore.Stamp?
    @State private var showConflict = false
    @State private var pendingCommentDelete: PendingCommentDelete?

    private struct PendingCommentDelete: Equatable {
        let slideIndex: Int
        let id: Int
    }

    private struct PresentationCropRequest: Identifiable {
        let id = UUID()
        let slideIndex: Int
        let pictureIndex: Int
        let name: String
        let initialCrop: PPTXCropCore.Crop?
    }

    private struct PresentationCommentRequest: Identifiable {
        let id = UUID()
        let slideIndex: Int
    }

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
        .onAppear {
            load()
            if sourceSnapshot == nil { sourceSnapshot = OfficeSourceSnapshot(sourceURL: fileURL) }
        }
        .sheet(isPresented: $showTextEditor) {
            PresentationTextEditorSheet(fileURL: fileURL) {
                load()
                flash(String(localized: "Slide text saved · backup: .pptx.bak"))
            }
        }
        .sheet(isPresented: $showTextSlideSheet) {
            PresentationTextSlideSheet(fileURL: fileURL,
                                       slideTitles: (document?.slides ?? []).map(\.title)) { message in
                flashNote = message
            }
        }
        .sheet(isPresented: $showPreflight) {
            OfficePreflightSheet(initialPath: fileURL.path) { showPreflight = false }
        }
        .sheet(isPresented: $showCleanup) {
            OfficeCleanupSheet(path: fileURL.path)
        }
        .sheet(isPresented: $showBackupHistory) {
            OfficeBackupHistorySheet(targetURL: fileURL, onRestored: {
                sourceSnapshot = OfficeSourceSnapshot(sourceURL: fileURL)
                load()
            })
        }
        .sheet(item: $commentRequest) { req in
            PPTXCommentSheet(fileURL: fileURL, slideIndex: req.slideIndex) { note in
                flash(note)
                load()
            }
            .id(req.id)
        }
        .sheet(item: $cropRequest) { req in
            PPTXCropSheet(fileURL: fileURL, slideIndex: req.slideIndex,
                          pictureIndex: req.pictureIndex, pictureName: req.name,
                          preview: previewForCrop(req), initialCrop: req.initialCrop) { note in
                flash(note)
                load()
            }
            .id(req.id)
        }
        .sheet(isPresented: $showConflict) {
            if let snapshot = sourceSnapshot {
                OfficeSourceConflictSheet(
                    fileName: fileURL.lastPathComponent,
                    opened: snapshot.stamp,
                    current: conflictStamp,
                    onReload: {
                        showConflict = false
                        pendingCommentDelete = nil
                        sourceSnapshot = OfficeSourceSnapshot(sourceURL: fileURL)
                        load()
                    },
                    onSaveCopy: {
                        showConflict = false
                        saveCommentCopy()
                    },
                    onCancel: {
                        showConflict = false
                        pendingCommentDelete = nil
                    })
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
        .confirmationDialog(
            String(localized: "Delete this slide?"),
            isPresented: Binding(get: { pendingDelete != nil },
                                 set: { if !$0 { pendingDelete = nil } }),
            titleVisibility: .visible) {
            Button(String(localized: "Delete Slide"), role: .destructive) {
                if let index = pendingDelete { restructure(.delete(index - 1)) }
                pendingDelete = nil
            }
            .accessibilityIdentifier("slide-delete-confirm")
            Button(String(localized: "Cancel"), role: .cancel) { pendingDelete = nil }
                .accessibilityIdentifier("slide-delete-cancel")
        } message: {
            // 结构操作只改放映顺序表：节、自定义放映、跳页链接不会跟着改（v0.9.20 已知的风险），
            // 删除 / 重排前要让用户知道。
            Text(String(localized: "A .pptx.bak backup of the original is kept next to the file. Sections, custom shows and links to other slides are not updated."))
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
            // 窄窗收口（v0.9.22 ⑧-3）：默认 900pt 宽时六个文字按钮会被挤成截断。
            if compactHeader {
                compactActions
            } else {
                fullActions
            }
            Button(String(localized: "Export PDF…")) { exportPDF() }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(document == nil || exporting)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.bar)
        .onGeometryChange(for: Bool.self) { proxy in
            proxy.size.width < 1_020
        } action: { compactHeader = $0 }
    }

    /// 宽窗：全部入口平铺。
    @ViewBuilder
    private var fullActions: some View {
        if fileURL.pathExtension.lowercased() == "pptx" {
            Button(String(localized: "Edit Text…")) { showTextEditor = true }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(document == nil)
            Button(String(localized: "Insert Image Slide…")) { insertImageSlide() }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(document == nil || exporting)
            Button(String(localized: "Insert Text Slide…")) { showTextSlideSheet = true }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(document == nil || exporting)
                .accessibilityIdentifier("pptx-insert-text-slide")
            Button(String(localized: "Compatibility…")) { showPreflight = true }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(document == nil)
                .accessibilityIdentifier("office.preflight.open")
            Button(String(localized: "Clean Copy")) { showCleanup = true }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(document == nil)
                .accessibilityIdentifier("office.cleanup.open")
            Button(String(localized: "Show Backup History…")) { showBackupHistory = true }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(document == nil || exporting)
                .accessibilityIdentifier("office.backupHistory.open")
        }
        Button(String(localized: "Copy Markdown")) { copyMarkdown() }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(document == nil)
        Button(String(localized: "Export Markdown…")) { exportMarkdown() }
            .accessibilityIdentifier("pptx-export-markdown")
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(document == nil)
        Button(String(localized: "Export PPTX…")) { exportPPTX() }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(document == nil || exporting)
    }

    /// 窄窗：低频入口收进「更多」菜单，导出 PDF 保持可见。
    @ViewBuilder
    private var compactActions: some View {
        Menu {
            if fileURL.pathExtension.lowercased() == "pptx" {
                Button(String(localized: "Edit Text…")) { showTextEditor = true }
                    .disabled(document == nil)
                Button(String(localized: "Add Comment…")) {
                    if let first = document?.slides.first {
                        commentRequest = PresentationCommentRequest(slideIndex: first.index)
                    }
                }
                .disabled(document == nil)
                Button(String(localized: "Insert Image Slide…")) { insertImageSlide() }
                    .disabled(document == nil || exporting)
                Button(String(localized: "Insert Text Slide…")) { showTextSlideSheet = true }
                    .disabled(document == nil || exporting)
                    .accessibilityIdentifier("pptx-insert-text-slide")
                Button(String(localized: "Compatibility…")) { showPreflight = true }
                    .disabled(document == nil)
                Button(String(localized: "Clean Copy")) { showCleanup = true }
                    .disabled(document == nil)
                    .accessibilityIdentifier("office.cleanup.open")
                Button(String(localized: "Show Backup History…")) { showBackupHistory = true }
                    .disabled(document == nil || exporting)
                    .accessibilityIdentifier("office.backupHistory.open")
                Divider()
            }
            Button(String(localized: "Copy Markdown")) { copyMarkdown() }
                .disabled(document == nil)
            Button(String(localized: "Export Markdown…")) { exportMarkdown() }
                .disabled(document == nil)
            Button(String(localized: "Export PPTX…")) { exportPPTX() }
                .disabled(document == nil || exporting)
        } label: {
            Label(String(localized: "More"), systemImage: "ellipsis.circle")
        }
        .menuStyle(.borderlessButton)
        .controlSize(.small)
        .accessibilityIdentifier("pptx.more")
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
                if slide.hidden {
                    Image(systemName: "eye.slash")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .help(String(localized: "Hidden slide"))
                        .accessibilityLabel(String(localized: "Hidden slide"))
                }
                Spacer(minLength: 0)
                if isRestructurable { slideMenu(slide) }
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
                            Button(String(localized: "Crop Image…")) {
                                let picIndex = slide.images.firstIndex {
                                    $0.relationshipID == image.relationshipID
                                } ?? 0
                                cropRequest = PresentationCropRequest(
                                    slideIndex: slide.index, pictureIndex: picIndex,
                                    name: image.name, initialCrop: image.crop)
                            }
                            .accessibilityIdentifier("pptx.crop.entry.\(slide.index).\(image.mediaPath)")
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
            if slide.commentsUnsupported {
                HStack(spacing: 5) {
                    Image(systemName: "exclamationmark.bubble")
                        .font(.system(size: 9))
                        .foregroundStyle(.orange)
                    Text(String(localized: "Modern comments aren't supported"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.orange)
                    Spacer(minLength: 0)
                }
                .padding(.leading, 30)
                .accessibilityIdentifier("pptx.comments.unsupported.\(slide.index)")
            } else if !slide.comments.isEmpty {
                commentsSection(slide)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .textBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 10)
            .strokeBorder(Color(nsColor: .separatorColor).opacity(0.35), lineWidth: 0.5))
        .opacity(slide.hidden ? 0.55 : 1)
        // 幻灯片结构（v0.9.21 ⑦-1a）：右键复制 / 隐藏 / 移动 / 删除，原地保存留 .pptx.bak。
        .contextMenu { slideActions(slide) }
        // 卡片收成一个无障碍容器（标识挂在这里，⋯ 菜单是它的子元素）。
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("slide-card-\(slide.index)")
    }

    /// 卡片右上角的 ⋯ 菜单：与右键菜单同一组操作。右键菜单进不了无障碍树
    ///（VoiceOver 用户没法右键、自动化也驱动不了），所以用一个真的菜单按钮。
    /// 菜单闭合时菜单项同样不在树里（2026-12-13 实测，`AXChildren` 为空），
    /// `accessibilityChildren` 把同一组按钮作为无障碍子元素挂上去——不打开菜单
    /// 就能被读屏软件与自动化直接按下。
    private func slideMenu(_ slide: PresentationSlide) -> some View {
        Menu { slideActions(slide) } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 22, height: 18)
                .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(String(localized: "Slide Actions"))
        .accessibilityLabel(String(localized: "Slide Actions"))
        .accessibilityIdentifier("slide-menu-\(slide.index)")
        .accessibilityChildren { slideActions(slide) }
    }

    private func commentsSection(_ slide: PresentationSlide) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Image(systemName: "text.bubble")
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
                Text(String(localized: "Comments"))
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Button(String(localized: "Add Comment…")) {
                    commentRequest = PresentationCommentRequest(slideIndex: slide.index)
                }
                .buttonStyle(.plain)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("pptx.comments.add.\(slide.index)")
            }
            ForEach(Array(slide.comments.enumerated()), id: \.element.id) { _, comment in
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "text.bubble.fill")
                        .font(.system(size: 9))
                        .foregroundStyle(.tertiary)
                        .padding(.top, 2)
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 5) {
                            Text(comment.author.isEmpty ? "Author \(comment.authorId)" : comment.author)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.secondary)
                            if let date = comment.date, !date.isEmpty {
                                Text(date)
                                    .font(.system(size: 9))
                                    .foregroundStyle(.tertiary)
                                    .lineLimit(1)
                            }
                        }
                        Text(comment.text)
                            .font(.system(size: 11.5))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Spacer(minLength: 0)
                    Button(String(localized: "Delete")) { deleteComment(slide: slide, comment: comment) }
                        .buttonStyle(.plain)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("pptx.comments.delete.\(slide.index).\(comment.id)")
                }
                .padding(7)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.07)))
                .accessibilityIdentifier("pptx.comments.row.\(slide.index).\(comment.id)")
            }
        }
        .padding(.leading, 30)
        .accessibilityIdentifier("pptx.comments.section")
    }

    private func deleteComment(slide: PresentationSlide, comment: PPTXCommentCore.Comment) {
        let pending = PendingCommentDelete(slideIndex: slide.index, id: comment.id)
        pendingCommentDelete = pending
        guard sourceStillMatches(), sourceStillMatches() else { return }
        performDeleteComment(slideIndex: pending.slideIndex, idx: pending.id)
    }

    private func sourceStillMatches() -> Bool {
        if sourceSnapshot == nil { sourceSnapshot = OfficeSourceSnapshot(sourceURL: fileURL) }
        guard let snapshot = sourceSnapshot else {
            flash(String(localized: "Could not read this .pptx file."))
            return false
        }
        switch snapshot.currentCheck() {
        case .match:
            return true
        case .changed(_, let current):
            conflictStamp = current
            showConflict = true
            return false
        case .missing:
            flash(String(localized: "The source file no longer exists."))
            return false
        case .unreadable:
            flash(String(localized: "The source file could not be read."))
            return false
        }
    }

    private func performDeleteComment(slideIndex: Int, idx: Int) {
        let source = fileURL
        Task { @MainActor in
            let outcome = await Task.detached {
                Result { try PPTXCommentPatcher.delete(from: source, slideIndex: slideIndex,
                                                       idx: idx, inPlace: true) }
            }.value
            switch outcome {
            case .success(let result):
                pendingCommentDelete = nil
                let backupName = result.backupPath.map { ($0 as NSString).lastPathComponent }
                    ?? ".pptx.bak"
                flash(String(localized: "Comment deleted · backup: \(backupName)"))
                load()
            case .failure(let error):
                flash(error.localizedDescription)
            }
        }
    }

    private func saveCommentCopy() {
        guard let snapshot = sourceSnapshot, let pending = pendingCommentDelete else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = fileURL.deletingPathExtension().lastPathComponent
            + "-copy." + fileURL.pathExtension
        panel.allowedContentTypes = [UTType(filenameExtension: fileURL.pathExtension) ?? .data]
        guard panel.runModal() == .OK, let output = panel.url else { return }
        let ok = snapshot.saveCopy(to: output) { work in
            (try? PPTXCommentPatcher.delete(from: work, slideIndex: pending.slideIndex,
                                            idx: pending.id, inPlace: true)) != nil
        }
        if ok {
            pendingCommentDelete = nil
            flash(String(localized: "Saved a copy with the comment deleted"))
        } else {
            flash(String(localized: "Could not save a copy."))
        }
    }

    /// 右键菜单与 ⋯ 菜单的菜单项（只对 .pptx 显示）。
    @ViewBuilder
    private func slideActions(_ slide: PresentationSlide) -> some View {
        if isRestructurable {
            Button(String(localized: "Add Comment…")) {
                commentRequest = PresentationCommentRequest(slideIndex: slide.index)
            }
            .disabled(slide.commentsUnsupported)
            .accessibilityIdentifier("pptx.comments.add.menu.\(slide.index)")
            Divider()
            Button(String(localized: "Duplicate Slide")) {
                restructure(.duplicate(slide.index - 1))
            }
            .accessibilityIdentifier("slide-duplicate-\(slide.index)")
            Button(String(localized: "Hide Slide")) { restructure(.hide(slide.index - 1)) }
                .disabled(slide.hidden)
                .accessibilityIdentifier("slide-hide-\(slide.index)")
            Button(String(localized: "Show Slide")) { restructure(.show(slide.index - 1)) }
                .disabled(!slide.hidden)
                .accessibilityIdentifier("slide-show-\(slide.index)")
            Divider()
            Button(String(localized: "Move Up")) {
                restructure(.reorder(from: slide.index - 1, to: slide.index - 2))
            }
            .disabled(slide.index <= 1)
            .accessibilityIdentifier("slide-up-\(slide.index)")
            Button(String(localized: "Move Down")) {
                restructure(.reorder(from: slide.index - 1, to: slide.index))
            }
            .disabled(slide.index >= (document?.slides.count ?? 0))
            .accessibilityIdentifier("slide-down-\(slide.index)")
            Divider()
            Button(String(localized: "Delete Slide…"), role: .destructive) {
                pendingDelete = slide.index
            }
            .disabled((document?.slides.count ?? 0) <= 1)
            .accessibilityIdentifier("slide-delete-\(slide.index)")
        }
    }

    /// 幻灯片结构操作（v0.9.21 ⑦-1a）：复制 / 隐藏 / 显示 / 上移 / 下移 / 删除。
    /// 原地保存并留 `.pptx.bak`（与「Edit Text…」同口径）。结构 IO 要求输出不是源文件，
    /// 所以先写到同目录的临时文件，成功后备份原文件、再把临时文件落回原路径；
    /// 任何一步失败原文件都不动。
    private func restructure(_ op: PresentationSlideStructure.Op) {
        guard isRestructurable, document != nil, !exporting else { return }
        exporting = true
        let source = fileURL
        Task { @MainActor in
            // 抛错收在闭包里的 Result：任务是 Task<Result<…>, Never>，`.value` 不必 try。
            let outcome = await Task.detached { () -> Result<Int, Error> in
                Result {
                    let fm = FileManager.default
                    // 临时文件名必须以 .pptx 结尾：结构 IO 写完会回读校验，读取器只认这个扩展名。
                    let temp = source.deletingLastPathComponent()
                        .appendingPathComponent(".\(source.lastPathComponent).\(UUID().uuidString).pptx")
                    defer { try? fm.removeItem(at: temp) }
                    let result = try PresentationSlideStructure.perform(op, source: source, output: temp)
                    let receipt: OfficeBackupHistoryService.BackupReceipt
                    switch OfficeBackupHistoryService.beginBackup(for: source) {
                    case .failure(let error): throw error
                    case .success(let value): receipt = value
                    }
                    do {
                        _ = try fm.replaceItemAt(source, withItemAt: temp)
                        OfficeBackupHistoryService.commitBackup(receipt)
                    } catch {
                        OfficeBackupHistoryService.rollbackBackup(receipt)
                        throw error
                    }
                    return result.slides
                }
            }.value
            exporting = false
            load()
            switch outcome {
            case .success(let count):
                flash(String(localized: "\(count) slides · backup: .pptx.bak"))
            case .failure(let error):
                flash(String(localized: "Could not change the slides: \(error.localizedDescription)"))
            }
        }
    }

    /// 幻灯片结构操作只对 .pptx 开放（右键菜单与自定义动作共用这个判断）。
    private var isRestructurable: Bool {
        fileURL.pathExtension.lowercased() == "pptx"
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
        // 隐藏页不进导出（v0.9.21 ⑦-1a）：与放映时跳过隐藏页同一口径。
        return PresentationReaderCore.markdown(title: document.title,
                                               slides: document.slides.filter { !$0.hidden },
                                               includeNotes: includeNotes)
    }

    private func copyMarkdown() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(markdown(), forType: .string)
        flash(String(localized: "Copied Markdown"))
    }

    private func exportMarkdown() {
        // 另存面板经 ExportSavePanel：自动化可经桥预设目标路径（/diag/save-panel），不弹面板。
        guard let dest = ExportSavePanel.pick(
            defaultName: fileURL.deletingPathExtension().lastPathComponent + ".md",
            types: [.plainText]) else { return }
        do {
            try markdown().write(to: dest, atomically: true, encoding: .utf8)
            flash(String(localized: "Exported → \(dest.lastPathComponent)"))
        } catch {
            flash(String(localized: "Export failed: \(error.localizedDescription)"))
        }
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
        let visibleSlides = document.slides.filter { !$0.hidden }
        let title = document.title
        let notes = includeNotes
        let source = fileURL
        Task { @MainActor in
            // 图片在后台读（unzip 走子进程；最多 40 张、单张 ≤ 8MB）——
            // 与缩略图同一份 mediaData，不阻塞主线程。
            let paths = Array(Set(visibleSlides.flatMap { $0.images.map(\.mediaPath) })).prefix(40)
            let payloads = await Task.detached(priority: .userInitiated) {
                () -> [String: PresentationReaderCore.ImagePayload] in
                var out: [String: PresentationReaderCore.ImagePayload] = [:]
                for path in paths {
                    guard let data = PresentationReader.mediaData(url: source, path: path),
                          data.count <= 8 * 1_024 * 1_024 else { continue }
                    let ext = (path as NSString).pathExtension.lowercased()
                    let mime = ext == "png" ? "image/png"
                        : (ext == "gif" ? "image/gif"
                           : (ext == "webp" ? "image/webp" : "image/jpeg"))
                    out[path] = PresentationReaderCore.ImagePayload(data: data, mime: mime)
                }
                return out
            }.value
            let html = PresentationReaderCore.html(title: title, slides: visibleSlides,
                                                   includeNotes: notes, imageData: payloads)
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

    private func previewForCrop(_ req: PresentationCropRequest) -> NSImage? {
        guard let document, document.slides.indices.contains(req.slideIndex - 1) else { return nil }
        let slide = document.slides[req.slideIndex - 1]
        guard slide.images.indices.contains(req.pictureIndex) else { return nil }
        return thumbnails[slide.images[req.pictureIndex].mediaPath]
    }

    private func flash(_ text: String) {
        flashNote = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            if flashNote == text { flashNote = nil }
        }
    }
}
