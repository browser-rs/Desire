import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// PPTX 图片裁剪 sheet（v0.9.25 ⑦-2）：四边百分比输入（0–49）、预览、重置；
/// 默认原地保存（先留 .pptx.bak，写后 unzip -t + 回读校验）。
struct PPTXCropSheet: View {
    @Environment(\.dismiss) private var dismiss
    let fileURL: URL
    let slideIndex: Int
    let pictureIndex: Int
    let pictureName: String
    let preview: NSImage?
    let initialCrop: PPTXCropCore.Crop?
    let onSaved: (String) -> Void

    @State private var leftPct: Double = 0
    @State private var topPct: Double = 0
    @State private var rightPct: Double = 0
    @State private var bottomPct: Double = 0
    @State private var errorText: String?
    @State private var saving = false
    @State private var sourceSnapshot: OfficeSourceSnapshot?
    @State private var conflictStamp: OfficeSourceVersionCore.Stamp?
    @State private var showConflict = false

    private var crop: PPTXCropCore.Crop {
        PPTXCropCore.Crop(left: leftPct / 100, top: topPct / 100,
                          right: rightPct / 100, bottom: bottomPct / 100)
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "crop",
            title: String(localized: "Crop Image"),
            subtitle: String(localized: "Slide \(slideIndex) · Picture \(pictureIndex + 1)")
                + (pictureName.isEmpty ? "" : " · \(pictureName)"),
            width: 360,
            height: 330,
            actions: { EmptyView() },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    if let preview {
                        Image(nsImage: preview)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(maxWidth: 300, maxHeight: 150)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .stroke(Color(nsColor: .separatorColor), lineWidth: 0.5))
                    }
                    DesireSectionCard(padding: 10) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(String(localized: "Crop each edge in percent (0–49, opposite edges sum ≤ 98)"))
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                            HStack(spacing: 8) {
                                pctField(String(localized: "Left"), $leftPct)
                                pctField(String(localized: "Top"), $topPct)
                            }
                            HStack(spacing: 8) {
                                pctField(String(localized: "Right"), $rightPct)
                                pctField(String(localized: "Bottom"), $bottomPct)
                            }
                        }
                    }
                    if let errorText {
                        DesireSheetNotice(kind: .error, message: errorText)
                    }
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Button(String(localized: "Reset")) {
                        leftPct = 0; topPct = 0; rightPct = 0; bottomPct = 0
                        errorText = nil
                    }
                    Spacer()
                    Button(saving ? String(localized: "Saving…") : String(localized: "Apply")) {
                        save()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(saving)
                    .accessibilityIdentifier("pptx.crop.apply")
                }
            }
        )
        .accessibilityIdentifier("pptx.crop.sheet")
        .onAppear {
            if sourceSnapshot == nil { sourceSnapshot = OfficeSourceSnapshot(sourceURL: fileURL) }
            if let initialCrop {
                leftPct = (initialCrop.left * 100).rounded()
                topPct = (initialCrop.top * 100).rounded()
                rightPct = (initialCrop.right * 100).rounded()
                bottomPct = (initialCrop.bottom * 100).rounded()
            }
        }
        .sheet(isPresented: $showConflict) {
            if let snapshot = sourceSnapshot {
                OfficeSourceConflictSheet(
                    fileName: fileURL.lastPathComponent,
                    opened: snapshot.stamp,
                    current: conflictStamp,
                    onReload: {
                        showConflict = false
                        dismiss()
                    },
                    onSaveCopy: {
                        showConflict = false
                        saveCopy()
                    },
                    onCancel: { showConflict = false })
            }
        }
    }

    private func sourceStillMatches() -> Bool {
        if sourceSnapshot == nil { sourceSnapshot = OfficeSourceSnapshot(sourceURL: fileURL) }
        guard let snapshot = sourceSnapshot else {
            errorText = String(localized: "Could not read this .pptx file.")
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
            errorText = String(localized: "The source file no longer exists.")
            return false
        case .unreadable:
            errorText = String(localized: "The source file could not be read.")
            return false
        }
    }

    private func pctField(_ title: String, _ value: Binding<Double>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
            TextField("0", value: value, format: .number.precision(.fractionLength(0...2)))
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 11.5, design: .monospaced))
                .frame(width: 92)
        }
    }

    private func save() {
        if let failure = PPTXCropCore.validate(crop) {
            errorText = failure.rawValue
            return
        }
        guard sourceStillMatches(), sourceStillMatches() else { return }
        saving = true
        errorText = nil
        let target = crop
        let source = fileURL
        let slide = slideIndex
        let picture = pictureIndex
        Task { @MainActor in
            let outcome = await Task.detached { () -> Result<PresentationImageCropper.Result, Error> in
                Result {
                    try PresentationImageCropper.crop(from: source, slideIndex: slide,
                                                       pictureIndex: picture, crop: target,
                                                       inPlace: true)
                }
            }.value
            saving = false
            switch outcome {
            case .success(let result):
                let backupName = result.backupPath.map {
                    ($0 as NSString).lastPathComponent
                } ?? ".pptx.bak"
                onSaved(String(localized: "Image cropped · backup: \(backupName)"))
                dismiss()
            case .failure(let error):
                errorText = error.localizedDescription
            }
        }
    }

    private func saveCopy() {
        guard let snapshot = sourceSnapshot else { return }
        if let failure = PPTXCropCore.validate(crop) {
            errorText = failure.rawValue
            return
        }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = fileURL.deletingPathExtension().lastPathComponent
            + "-copy." + fileURL.pathExtension
        panel.allowedContentTypes = [UTType(filenameExtension: fileURL.pathExtension) ?? .data]
        guard panel.runModal() == .OK, let output = panel.url else { return }
        let target = crop
        let slide = slideIndex
        let picture = pictureIndex
        let ok = snapshot.saveCopy(to: output) { work in
            guard let result = try? PresentationImageCropper.crop(
                from: work, slideIndex: slide, pictureIndex: picture,
                crop: target, inPlace: true) else { return false }
            let backup = URL(fileURLWithPath: result.backupPath ?? "")
            if !backup.path.isEmpty { try? FileManager.default.removeItem(at: backup) }
            return true
        }
        if ok {
            onSaved(String(localized: "Image crop saved to a copy"))
            dismiss()
        } else {
            errorText = String(localized: "Could not save a copy.")
        }
    }
}
