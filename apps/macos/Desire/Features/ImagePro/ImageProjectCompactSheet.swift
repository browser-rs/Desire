import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// `.desimage` 工程整理副本 Sheet（v0.9.42 I-13）：只读预览孤儿文件，
/// 显式另存为只含 manifest/期望图层与蒙版的新包；覆盖已有输出必须确认。
struct ImageProjectCompactSheet: View {
    let path: String
    var onClose: () -> Void = {}
    @State private var preview: ImageProjectCompactService.PreviewData?
    @State private var previewError: String?
    @State private var busy = false
    @State private var resultMessage: String?
    @State private var errorMessage: String?
    @State private var pendingOverwrite: String?
    @State private var showOverwriteConfirm = false

    init(path: String, onClose: @escaping () -> Void = {}) {
        self.path = path
        self.onClose = onClose
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "archivebox",
            title: String(localized: "Compact Copy"),
            subtitle: String(localized: "Keep manifest and referenced layers/masks in a new .desimage package without changing the source"),
            width: 660,
            height: 500,
            actions: {
                Button(String(localized: "Close")) { onClose() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityIdentifier("image.compact.close")
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    Text(path)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if busy {
                        ProgressView()
                            .controlSize(.small)
                    }
                    if let preview {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(String(format: String(localized: "Layers: %lld · Kept files: %lld · %@"),
                                        preview.layerCount, preview.expectedCount,
                                        byteText(preview.totalBytes)))
                                .font(.system(size: 11, design: .monospaced))
                            Text(String(format: String(localized: "Orphans: %lld files · %@"),
                                        preview.orphanCount, byteText(preview.orphanBytes)))
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .foregroundStyle(preview.orphanCount > 0 ? .orange : .secondary)
                            if preview.alreadyCompact {
                                Text(String(localized: "Package is already compact (no orphan files)."))
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                            }
                            if preview.truncated {
                                Text(String(format: String(localized: "Showing first %lld of %lld orphan files"),
                                            preview.orphanFiles.count, preview.orphanCount))
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.orange)
                            }
                            if !preview.orphanFiles.isEmpty {
                                ScrollView {
                                    VStack(alignment: .leading, spacing: 3) {
                                        ForEach(Array(preview.orphanFiles.enumerated()), id: \.offset) { _, orphan in
                                            HStack(spacing: 8) {
                                                Text(orphan.path)
                                                    .font(.system(size: 10, design: .monospaced))
                                                    .lineLimit(1)
                                                    .truncationMode(.middle)
                                                Spacer(minLength: 0)
                                                Text(byteText(orphan.bytes))
                                                    .font(.system(size: 9.5, design: .monospaced))
                                                    .foregroundStyle(.secondary)
                                            }
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 3)
                                            .background(RoundedRectangle(cornerRadius: 5)
                                                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55)))
                                            .accessibilityIdentifier("image.compact.orphan.row")
                                        }
                                    }
                                }
                                .frame(maxHeight: 180)
                                .accessibilityIdentifier("image.compact.orphan.list")
                            }
                        }
                        .accessibilityIdentifier("image.compact.preview")
                    } else if let previewError {
                        Text(previewError)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.red)
                            .accessibilityIdentifier("image.compact.previewError")
                    }
                    Text(String(localized: "Compact output will keep manifest + referenced layers/masks. Source files are never changed."))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    if let resultMessage {
                        Text(resultMessage)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("image.compact.result")
                    }
                    if let errorMessage {
                        Text(errorMessage)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.red)
                            .accessibilityIdentifier("image.compact.error")
                    }
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Spacer()
                    Button(String(localized: "Save Compact Copy")) { chooseOutput() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(busy || preview == nil)
                        .accessibilityIdentifier("image.compact.save")
                }
            }
        )
        .task(id: path) { await loadPreview() }
        .alert(String(localized: "Replace existing output?"), isPresented: $showOverwriteConfirm) {
            Button(String(localized: "Replace"), role: .destructive) {
                let output = pendingOverwrite
                pendingOverwrite = nil
                if let output { runApply(to: output, overwrite: true) }
            }
            Button(String(localized: "Cancel"), role: .cancel) { pendingOverwrite = nil }
        } message: {
            Text(String(localized: "An output package already exists at this path. It is replaced only after the new copy verifies; the old output is restored on failure."))
        }
        .accessibilityIdentifier("image.compact.sheet")
    }

    private func byteText(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    private func loadPreview() async {
        busy = true
        previewError = nil
        errorMessage = nil
        let outcome = await ImageProjectCompactService.preview(path: path)
        busy = false
        switch outcome {
        case .success(let data):
            preview = data
        case .failure(let error):
            preview = nil
            previewError = String(format: String(localized: "Preview failed: %@"), error.rawValue)
        }
    }

    private func chooseOutput() {
        let base = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
        let panel = NSSavePanel()
        panel.title = String(localized: "Save Compact Copy")
        panel.nameFieldStringValue = "\(base)-compact.desimage"
        panel.isExtensionHidden = false
        if let type = UTType(filenameExtension: "desimage") {
            panel.allowedContentTypes = [type]
        }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let output = url.path
        if FileManager.default.fileExists(atPath: output) {
            pendingOverwrite = output
            showOverwriteConfirm = true
        } else {
            runApply(to: output, overwrite: false)
        }
    }

    private func runApply(to output: String, overwrite: Bool) {
        guard !busy else { return }
        busy = true
        errorMessage = nil
        resultMessage = nil
        Task { @MainActor in
            let outcome = await ImageProjectCompactService.apply(
                path: path, output: output, overwrite: overwrite)
            busy = false
            switch outcome {
            case .success(let receipt):
                resultMessage = String(format: String(localized: "Saved compact copy to %@ · %lld files · %@ · removed %lld"),
                                       receipt.output, receipt.keptFiles,
                                       byteText(receipt.totalBytes), receipt.removedFiles)
            case .failure(let error):
                if error == .outputExists {
                    pendingOverwrite = output
                    showOverwriteConfirm = true
                } else {
                    errorMessage = String(format: String(localized: "Compact copy failed: %@"),
                                          error.rawValue)
                }
            }
        }
    }
}

/// 离屏快照夹具（`imageprojectcompact`）：固定预览/孤儿列表。
struct ImageProjectCompactFixtureView: View {
    private let preview = ImageProjectCompactService.PreviewData(
        path: "/Users/demo/Pictures/Poster.desimage",
        layerCount: 3,
        expectedCount: 4,
        keptCount: 4,
        orphanFiles: [
            ImageProjectCompactService.Orphan(path: "layers/old-uuid.png", bytes: 8_600_000),
            ImageProjectCompactService.Orphan(path: "junk.tmp", bytes: 4_100_000),
        ],
        orphanCount: 2,
        orphanBytes: 12_700_000,
        totalBytes: 29_800_000,
        alreadyCompact: false,
        truncated: false)

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "archivebox")
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "Compact Copy"))
                        .font(.headline)
                    Text(preview.path)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            Divider()
            Text(String(format: String(localized: "Layers: %lld · Kept files: %lld · %@"),
                        preview.layerCount, preview.expectedCount,
                        ByteCountFormatter.string(fromByteCount: preview.totalBytes, countStyle: .file)))
                .font(.system(size: 11, design: .monospaced))
            Text(String(format: String(localized: "Orphans: %lld files · %@"),
                        preview.orphanCount,
                        ByteCountFormatter.string(fromByteCount: preview.orphanBytes, countStyle: .file)))
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 3) {
                ForEach(Array(preview.orphanFiles.enumerated()), id: \.offset) { _, orphan in
                    HStack(spacing: 8) {
                        Text(orphan.path)
                            .font(.system(size: 10, design: .monospaced))
                        Spacer()
                        Text(ByteCountFormatter.string(fromByteCount: orphan.bytes, countStyle: .file))
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    .padding(6)
                    .background(RoundedRectangle(cornerRadius: 6)
                        .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55)))
                }
            }
            Text(String(localized: "Compact output will keep manifest + referenced layers/masks. Source files are never changed."))
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
            HStack {
                Spacer()
                Button(String(localized: "Save Compact Copy")) {}
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("image.compact.fixture")
    }
}
