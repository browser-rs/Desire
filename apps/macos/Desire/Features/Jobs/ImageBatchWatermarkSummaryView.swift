import AppKit
import SwiftUI

/// 批量水印 manifest 摘要 + 失败项补跑（v0.9.48 I-19）。纯渲染；
/// 仅终态且存在 failed 项时启用重试（只补失败项，已完成输出不动）。
struct ImageBatchWatermarkSummaryView: View {
    let summary: ImageBatchWatermarkManifestCore.Summary
    let outputDir: String
    let manifestPath: String
    let failedItems: [ImageBatchWatermarkManifestCore.Item]
    let canRetry: Bool
    let onRetry: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "drop")
                    .foregroundStyle(.tint)
                Text(String(format: String(localized: "Watermarked %lld/%lld · %lld failed"),
                            summary.done, summary.total, summary.failed))
                    .font(.system(size: 11.5, weight: .semibold))
                    .accessibilityIdentifier("jobs.imageBatchWatermark.summary")
                Spacer()
            }
            if summary.cancelled > 0 {
                Text(String(format: String(localized: "%lld cancelled"), summary.cancelled))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            Text(String(format: String(localized: "Manifest: %@ (backup on rewrite)"),
                        manifestPath))
                .font(.system(size: 9.5, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
            HStack(spacing: 8) {
                if canRetry, summary.failed > 0, let onRetry {
                    Button(String(format: String(localized: "Retry Failed (%lld)"),
                                  summary.failed)) {
                        onRetry()
                    }
                    .controlSize(.small)
                    .accessibilityIdentifier("jobs.imageBatchWatermark.retry")
                }
                Button(String(localized: "Show Output")) {
                    NSWorkspace.shared.activateFileViewerSelecting(
                        [URL(fileURLWithPath: outputDir)])
                }
                .controlSize(.small)
                .accessibilityIdentifier("jobs.imageBatchWatermark.output")
            }
            if !failedItems.isEmpty {
                ForEach(Array(failedItems.prefix(3).enumerated()), id: \.offset) { _, item in
                    Text(String(format: String(localized: "%@ — %@ (attempts %lld)"),
                                item.sourceRelativePath,
                                item.errorCode ?? "unknown",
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
        .accessibilityIdentifier("jobs.imageBatchWatermark.panel")
    }
}
