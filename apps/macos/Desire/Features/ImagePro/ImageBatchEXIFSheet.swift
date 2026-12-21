import AppKit
import Foundation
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
    @State private var retryPreview: ImageBatchEXIFRetryService.Preview?
    @State private var retryPreviewLoading = false
    @State private var retrying = false
    @State private var retryReceipt: ImageBatchEXIFRetryService.Receipt?
    @State private var retryError: String?
    @State private var displayedProcessed: Int?
    @State private var displayedFailures: Int?

    init(initialFolder: String = "") {
        _folderPath = State(initialValue: initialFolder)
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "photo",
            title: String(localized: "Batch EXIF / Privacy"),
            subtitle: String(localized: "Writes cleaned copies into a new folder. Source files are never modified."),
            width: 560,
            height: 700,
            closeTitle: String(localized: "Close"),
            actions: { EmptyView() },
            content: {
                VStack(alignment: .leading, spacing: 11) {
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
                        resultSection(outcome)
                    }
                }
            },
            footer: {
                HStack {
                    Spacer()
                    Button(String(localized: "Run")) { run() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(running || folderPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("imagebexif.run")
                }
            }
        )
        .accessibilityIdentifier("imagebatchexif.sheet")
    }

    @ViewBuilder
    private func resultSection(_ outcome: ImageBatchEXIFService.Outcome) -> some View {
        let processed = displayedProcessed ?? outcome.processed
        let failedCount = displayedFailures ?? outcome.failures.count
        VStack(alignment: .leading, spacing: 4) {
            Text(String(format: String(localized: "Processed %lld/%lld images"),
                        Int64(processed), Int64(outcome.total)))
                .font(.system(size: 11, weight: .medium))
            Text(String(format: String(localized: "Skipped: %lld · Failed: %lld"),
                        Int64(outcome.skipped.count), Int64(failedCount)))
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(outcome.output.path)
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
            HStack(spacing: 8) {
                Button(String(localized: "Show in Finder")) {
                    NSWorkspace.shared.activateFileViewerSelecting([outcome.output])
                }
                .controlSize(.small)
                if failedCount > 0,
                   FileManager.default.fileExists(atPath: outcome.manifestPath.path) {
                    Button(String(format: String(localized: "Retry %lld Failed…"),
                                  Int64(failedCount))) {
                        requestRetry(manifestPath: outcome.manifestPath.path)
                    }
                    .controlSize(.small)
                    .disabled(running || retrying || retryPreviewLoading)
                    .accessibilityIdentifier("image.batch.exif.retry")
                }
            }
            if retryPreviewLoading || retrying {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    if retrying {
                        Text(String(localized: "Retrying failed items…"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            if let retryPreview {
                retryPreviewSection(retryPreview, manifestPath: outcome.manifestPath.path)
            }
            if let retryReceipt {
                retryReceiptSection(retryReceipt)
            }
            if let retryError, !retryError.isEmpty {
                Text(retryError)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("image.batch.exif.retryError")
            }
        }
    }

    @ViewBuilder
    private func retryPreviewSection(_ preview: ImageBatchEXIFRetryService.Preview,
                                     manifestPath: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(String(format: String(localized: "Attempt %lld/%lld · %@"),
                        Int64(preview.attemptNumber), Int64(preview.maxAttempts),
                        preview.output))
                .font(.system(size: 10.5, design: .monospaced))
                .lineLimit(1)
                .truncationMode(.middle)
                .accessibilityIdentifier("image.batch.exif.retry.preview")
            if !preview.failures.isEmpty {
                Text(String(localized: "Failed sources:"))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                ForEach(Array(preview.failures.enumerated()), id: \.offset) { _, item in
                    Text(verbatim: "\(URL(fileURLWithPath: item.source).lastPathComponent) (\(item.code))")
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .accessibilityIdentifier("image.batch.exif.retry.source")
                }
            }
            if preview.operationMissing {
                Text(String(localized: "This manifest has no saved operation parameters. Re-enter the EXIF settings to retry."))
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("image.batch.exif.retry.operationMissing")
            }
            ForEach(Array(preview.warnings.enumerated()), id: \.offset) { _, warning in
                Text(verbatim: warning)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            HStack(spacing: 8) {
                Button(String(localized: "Retry failed items")) {
                    confirmRetry(manifestPath: manifestPath, preview: preview)
                }
                .controlSize(.small)
                .disabled(retrying || retryPreviewLoading)
                .accessibilityIdentifier("image.batch.exif.retryConfirm")
                Button(String(localized: "Cancel")) {
                    cancelRetry()
                }
                .controlSize(.small)
                .accessibilityIdentifier("image.batch.exif.retryCancel")
            }
        }
        .padding(7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 6)
            .fill(Color.primary.opacity(0.04)))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("image.batch.exif.retryPanel")
    }

    @ViewBuilder
    private func retryReceiptSection(_ receipt: ImageBatchEXIFRetryService.Receipt) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(String(format: String(localized: "Attempt %lld: %lld retried · %lld succeeded · %lld failed · %lld remaining"),
                        Int64(receipt.attempt), Int64(receipt.retried),
                        Int64(receipt.succeeded), Int64(receipt.failed),
                        Int64(receipt.remainingFailures)))
                .font(.system(size: 10.5, weight: .medium))
                .accessibilityIdentifier("image.batch.exif.retryReceipt")
            ForEach(Array(receipt.warnings.enumerated()), id: \.offset) { _, warning in
                Text(verbatim: warning)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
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

    private func currentJob() -> ImageBatchEXIFCore.Job {
        let folder = (folderPath as NSString).expandingTildeInPath
        let outputRaw = outputPath.trimmingCharacters(in: .whitespacesAndNewlines)
        let output = outputRaw.isEmpty ? nil : (outputRaw as NSString).expandingTildeInPath
        return ImageBatchEXIFCore.Job(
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
    }

    private func run() {
        errorText = nil
        outcome = nil
        retryPreview = nil
        retryReceipt = nil
        retryError = nil
        displayedProcessed = nil
        displayedFailures = nil
        running = true
        let job = currentJob()
        Task { @MainActor in
            let result = await ImageBatchEXIFService.run(job)
            running = false
            switch result {
            case .success(let value):
                outcome = value
                displayedProcessed = value.processed
                displayedFailures = value.failures.count
            case .failure(let failure):
                errorText = failure.message
            }
        }
    }

    private func requestRetry(manifestPath: String) {
        retryError = nil
        retryReceipt = nil
        retryPreview = nil
        retryPreviewLoading = true
        Task { @MainActor in
            let result = await ImageBatchEXIFRetryService.preview(manifestPath: manifestPath)
            retryPreviewLoading = false
            switch result {
            case .success(let preview):
                retryPreview = preview
            case .failure(let failure):
                retryError = ImageBatchEXIFRetryService.failureMessage(failure)
            }
        }
    }

    private func confirmRetry(manifestPath: String,
                              preview: ImageBatchEXIFRetryService.Preview) {
        retryError = nil
        retrying = true
        let override: ImageBatchEXIFCore.Job? = preview.operationMissing ? currentJob() : nil
        Task { @MainActor in
            let result = await ImageBatchEXIFRetryService.retry(
                manifestPath: manifestPath, jobOverride: override)
            retrying = false
            switch result {
            case .success(let receipt):
                retryReceipt = receipt
                retryPreview = nil
                displayedProcessed = (displayedProcessed ?? outcome?.processed ?? 0)
                    + receipt.succeeded
                displayedFailures = receipt.remainingFailures
            case .failure(let failure):
                retryError = ImageBatchEXIFRetryService.failureMessage(failure)
            }
        }
    }

    private func cancelRetry() {
        retryPreview = nil
        retryPreviewLoading = false
        retryError = nil
    }
}
