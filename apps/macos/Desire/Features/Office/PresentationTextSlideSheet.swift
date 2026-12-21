import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// 插入纯文字页 Sheet（v0.9.47 O-20）。
struct PresentationTextSlideSheet: View {
    let fileURL: URL
    let slideTitles: [String]
    let onDone: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var bodyText = ""
    @State private var positionMode = 0
    @State private var afterSlide = 1
    @State private var busy = false
    @State private var errorText: String?

    private var slideCount: Int { slideTitles.count }

    var body: some View {
        DesireSheetScaffold(
            icon: "text.badge.plus",
            title: String(localized: "Insert Text Slide"),
            subtitle: fileURL.lastPathComponent,
            width: 540,
            height: 520,
            actions: {},
            content: {
                VStack(alignment: .leading, spacing: 12) {
                    DesireSectionCard {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(String(localized: "Title"))
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                            TextField("", text: $title)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 12.5))
                                .accessibilityIdentifier("pptx.textslide.title")
                            Divider().opacity(0.5)
                            Text(String(localized: "Body (one bullet per line)"))
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                            TextEditor(text: $bodyText)
                                .font(.system(size: 12.5))
                                .frame(minHeight: 150)
                                .overlay(RoundedRectangle(cornerRadius: 6)
                                    .strokeBorder(Color.secondary.opacity(0.2), lineWidth: 0.5))
                                .accessibilityIdentifier("pptx.textslide.body")
                        }
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text(String(localized: "Position"))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                        Picker("", selection: $positionMode) {
                            Text(String(localized: "At end of deck")).tag(0)
                            Text(String(localized: "After slide")).tag(1)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        if positionMode == 1, slideCount > 1 {
                            Picker("", selection: $afterSlide) {
                                ForEach(Array(slideTitles.enumerated()), id: \.offset) { index, title in
                                    Text("\(index + 1). \(title.isEmpty ? String(localized: "Slide") : title)")
                                        .tag(index + 1)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.menu)
                            .frame(maxWidth: 360)
                            .accessibilityIdentifier("pptx.textslide.after")
                        }
                    }
                    if let errorText {
                        DesireSheetNotice(kind: .error, message: errorText)
                    }
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Spacer()
                    Button(String(localized: "Cancel")) { dismiss() }
                        .keyboardShortcut(.cancelAction)
                    Button(busy ? String(localized: "Saving…") : String(localized: "Save As…")) { save() }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                        .disabled(busy || (title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            && bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
                        .accessibilityIdentifier("pptx.textslide.save")
                }
            })
        .accessibilityIdentifier("pptx.textslide.sheet")
    }

    private func save() {
        let save = NSSavePanel()
        save.nameFieldStringValue = fileURL.deletingPathExtension().lastPathComponent + "-with-text-slide.pptx"
        if let type = UTType(filenameExtension: "pptx") { save.allowedContentTypes = [type] }
        guard save.runModal() == .OK, let dest = save.url else { return }
        let after: Int? = positionMode == 1 ? max(0, min(afterSlide - 1, slideCount - 1)) : nil
        let source = fileURL
        let titleValue = title
        let bodyValue = bodyText
        busy = true
        errorText = nil
        Task { @MainActor in
            let outcome = await Task.detached {
                Result { try PresentationTextSlideInsert.insert(
                    from: source, title: titleValue, body: bodyValue,
                    afterSlideIndex: after, to: dest) }
            }.value
            busy = false
            switch outcome {
            case .success(let result):
                onDone(String(format: String(localized: "Text slide added → %@ (%lld slides)"),
                              dest.lastPathComponent, Int64(result.slides)))
                dismiss()
            case .failure(let error):
                errorText = String(format: String(localized: "Could not insert the text slide: %@"),
                                   error.localizedDescription)
            }
        }
    }
}
