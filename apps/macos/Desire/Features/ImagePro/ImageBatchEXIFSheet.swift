import AppKit
import SwiftUI

/// 批量 EXIF / 隐私清理 sheet（v0.9.28 ⑥-1）：对文件夹内 jpg/png/heic/tiff 写统一
/// 字段或清除 GPS/全部元数据；**只写新目录**（默认 `<folder>/MetadataCleaned`），
/// 绝不覆盖源文件；结果含 manifest 与处理/跳过/失败计数。
struct ImageBatchEXIFSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var folderPath: String
    @State private var outputPath = ""
    @State private var recursive = false
    @State private var titleText = ""
    @State private var artistText = ""
    @State private var copyrightText = ""
    @State private var descriptionText = ""
    @State private var keywordsText = ""
    @State private var clearGPS = false
    @State private var clearAll = false
    @State private var running = false
    @State private var errorText: String?
    @State private var outcome: ImageBatchEXIFService.Outcome?

    init(initialFolder: String = "") {
        _folderPath = State(initialValue: initialFolder)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Text(String(localized: "Batch EXIF / Privacy"))
                    .font(.system(size: 14, weight: .semibold))
                Spacer()
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.borderless)
            }
            Text(String(localized: "Writes cleaned copies into a new folder. Source files are never modified."))
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack(spacing: 6) {
                TextField(String(localized: "Source Folder"), text: $folderPath)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("imagebexif.folder")
                Button(String(localized: "Choose Folder…")) { chooseFolder() }
                    .controlSize(.small)
            }
            TextField(String(localized: "Output Folder (blank = MetadataCleaned)"),
                      text: $outputPath)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("imagebexif.output")
            Toggle(String(localized: "Include subfolders"), isOn: $recursive)
                .toggleStyle(.checkbox)
                .controlSize(.small)

            Divider()

            VStack(alignment: .leading, spacing: 5) {
                field(String(localized: "Title"), $titleText)
                HStack(spacing: 8) {
                    field(String(localized: "Artist"), $artistText)
                    field(String(localized: "Copyright"), $copyrightText)
                }
                field(String(localized: "Description"), $descriptionText)
                field(String(localized: "Keywords (comma separated)"), $keywordsText)
            }

            Divider()

            Toggle(String(localized: "Clear GPS"), isOn: $clearGPS)
                .toggleStyle(.checkbox)
                .controlSize(.small)
                .accessibilityIdentifier("imagebexif.clearGPS")
            Toggle(String(localized: "Clear ALL metadata (overrides fields)"), isOn: $clearAll)
                .toggleStyle(.checkbox)
                .controlSize(.small)
                .accessibilityIdentifier("imagebexif.clearAll")
            if clearAll {
                Text(String(localized: "Clear ALL removes Exif, TIFF, IPTC, GPS and XMP; the fields above are ignored."))
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            } else if clearGPS {
                Text(String(localized: "Clear GPS removes the GPS dictionary only; use Clear ALL to also remove XMP."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if running {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(String(localized: "Processing images…"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if let errorText, !errorText.isEmpty {
                Text(errorText)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let outcome {
                VStack(alignment: .leading, spacing: 4) {
                    Text(String(format: String(localized: "Processed %lld/%lld images"),
                                Int64(outcome.processed), Int64(outcome.total)))
                        .font(.system(size: 11, weight: .medium))
                    Text(String(format: String(localized: "Skipped: %lld · Failed: %lld"),
                                Int64(outcome.skipped.count), Int64(outcome.failures.count)))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(outcome.output.path)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Button(String(localized: "Show in Finder")) {
                        NSWorkspace.shared.activateFileViewerSelecting([outcome.output])
                    }
                    .controlSize(.small)
                }
            }

            Spacer(minLength: 0)

            HStack {
                Spacer()
                Button(String(localized: "Run")) { run() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(running || folderPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("imagebexif.run")
            }
        }
        .padding(16)
        .frame(width: 540, height: 620)
        .accessibilityIdentifier("imagebatchexif.sheet")
    }

    private func field(_ label: String, _ text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 9.5))
                .foregroundStyle(.secondary)
            TextField("", text: text)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 11))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        folderPath = url.path
    }

    private func run() {
        errorText = nil
        outcome = nil
        running = true
        let folder = (folderPath as NSString).expandingTildeInPath
        let outputRaw = outputPath.trimmingCharacters(in: .whitespacesAndNewlines)
        let output = outputRaw.isEmpty ? nil : (outputRaw as NSString).expandingTildeInPath
        let job = ImageBatchEXIFCore.Job(
            folder: folder,
            output: output,
            recursive: recursive,
            limit: ImageBatchEXIFCore.maxFiles,
            title: titleText,
            artist: artistText,
            copyright: copyrightText,
            description: descriptionText,
            keywords: ImageBatchEXIFCore.parseKeywords(keywordsText),
            clearGPS: clearGPS,
            clearAll: clearAll)
        Task { @MainActor in
            let result = await ImageBatchEXIFService.run(job)
            running = false
            switch result {
            case .success(let value):
                outcome = value
            case .failure(let failure):
                errorText = failure.message
            }
        }
    }
}
