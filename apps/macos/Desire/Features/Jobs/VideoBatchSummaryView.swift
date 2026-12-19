import AppKit
import SwiftUI

/// 视频批量 manifest 摘要 + 失败项补跑（v0.9.45 W-17）。纯渲染；
/// 仅终态且 trim/audio 有 failed 时启用重试，点击后先确认只重跑失败项。
struct VideoBatchSummaryView: View {
    let summary: VideoBatchManifestCore.Summary
    let mode: VideoBatchManifestCore.Mode
    let outputDirectoryName: String
    let outputDir: String
    let manifestPath: String
    let failedItems: [VideoBatchManifestCore.Item]
    let canRetry: Bool
    let isRunning: Bool
    let progress: Double?
    let onRetry: (() -> Void)?

    @State private var confirmRetry = false

    init(summary: VideoBatchManifestCore.Summary,
         mode: VideoBatchManifestCore.Mode,
         outputDirectoryName: String,
         outputDir: String,
         manifestPath: String,
         failedItems: [VideoBatchManifestCore.Item] = [],
         canRetry: Bool,
         isRunning: Bool = false,
         progress: Double? = nil,
         onRetry: (() -> Void)?) {
        self.summary = summary
        self.mode = mode
        self.outputDirectoryName = outputDirectoryName
        self.outputDir = outputDir
        self.manifestPath = manifestPath
        self.failedItems = failedItems
        self.canRetry = canRetry
        self.isRunning = isRunning
        self.progress = progress
        self.onRetry = onRetry
    }

    private var shownDone: Int {
        mode == .concat ? summary.skipped : summary.done
    }

    private var iconName: String {
        switch mode {
        case .trim: return "scissors"
        case .audio: return "music.note"
        case .concat: return "arrow.triangle.merge"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: iconName)
                    .foregroundStyle(.tint)
                Text(String(format: String(localized: "%lld done · %lld failed · %lld pending · %lld cancelled"),
                            shownDone, summary.failed, summary.pending, summary.cancelled))
                    .font(.system(size: 11.5, weight: .semibold))
                    .accessibilityIdentifier("jobs.videoBatch.summary")
                Spacer()
            }
            if isRunning {
                if let progress {
                    ProgressView(value: progress)
                        .frame(width: 140)
                } else {
                    ProgressView()
                        .controlSize(.small)
                }
            }
            Text(String(format: String(localized: "Manifest: %@ (backup on rewrite)"),
                        manifestPath))
                .font(.system(size: 9.5, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
            HStack(spacing: 8) {
                if canRetry, mode != .concat, summary.failed > 0, onRetry != nil {
                    Button(String(format: String(localized: "Retry Failed (%lld)"),
                                  summary.failed)) {
                        confirmRetry = true
                    }
                    .controlSize(.small)
                    .accessibilityIdentifier("jobs.videoBatch.retry")
                }
                Button(String(localized: "Show Output")) {
                    NSWorkspace.shared.activateFileViewerSelecting(
                        [URL(fileURLWithPath: outputDir)])
                }
                .controlSize(.small)
                .accessibilityIdentifier("jobs.videoBatch.output")
            }
            if !failedItems.isEmpty {
                ForEach(Array(failedItems.prefix(3).enumerated()), id: \.offset) { _, item in
                    Text(String(format: String(localized: "%@ — %@ (attempts %lld)"),
                                item.sourceRelativePath,
                                item.errorCode?.rawValue ?? "unknown",
                                item.attempts))
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 7)
            .fill(Color.primary.opacity(0.04)))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("jobs.videoBatch.panel")
        .alert(String(localized: "Retry failed items"), isPresented: $confirmRetry) {
            Button(String(localized: "Retry failed items")) { onRetry?() }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text(String(localized: "Only failed items will be retried. Finished outputs will not be re-encoded."))
        }
    }
}
