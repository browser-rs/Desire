import SwiftUI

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

    private var crop: PPTXCropCore.Crop {
        PPTXCropCore.Crop(left: leftPct / 100, top: topPct / 100,
                          right: rightPct / 100, bottom: bottomPct / 100)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "crop")
                    .foregroundStyle(.secondary)
                Text(String(localized: "Crop Image"))
                    .font(.system(size: 13.5, weight: .semibold))
                Spacer()
                Button(String(localized: "Cancel")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            if let preview {
                Image(nsImage: preview)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: 300, maxHeight: 180)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(Color(nsColor: .separatorColor), lineWidth: 0.5))
            }
            Text(String(localized: "Slide \(slideIndex) · Picture \(pictureIndex + 1)")
                 + (pictureName.isEmpty ? "" : " · \(pictureName)"))
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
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
            if let errorText {
                Text(errorText)
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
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
        .padding(16)
        .frame(width: 360)
        .onAppear {
            if let initialCrop {
                leftPct = (initialCrop.left * 100).rounded()
                topPct = (initialCrop.top * 100).rounded()
                rightPct = (initialCrop.right * 100).rounded()
                bottomPct = (initialCrop.bottom * 100).rounded()
            }
        }
        .accessibilityIdentifier("pptx.crop.sheet")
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
}
