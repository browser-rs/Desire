import AppKit
import SwiftUI

/// Office 批量转换 manifest 摘要 + 失败项补跑（v0.9.33 W-06）。纯渲染；
/// 仅终态且有 failed 时启用重试。
struct OfficeBatchSummaryView: View {
    let summary: OfficeBatchManifestCore.Summary
    let outputDir: String
    let manifestPath: String
    let canRetry: Bool
    let onRetry: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "doc.on.doc")
                    .foregroundStyle(.tint)
                Text(String(format: String(localized: "Converted %lld/%lld · %lld failed"),
                            summary.done, summary.total, summary.failed))
                    .font(.system(size: 11.5, weight: .semibold))
                    .accessibilityIdentifier("jobs.officeBatch.summary")
                Spacer()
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
                    .accessibilityIdentifier("jobs.officeBatch.retry")
                }
                Button(String(localized: "Show Output")) {
                    NSWorkspace.shared.activateFileViewerSelecting(
                        [URL(fileURLWithPath: outputDir)])
                }
                .controlSize(.small)
                .accessibilityIdentifier("jobs.officeBatch.output")
            }
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 7)
            .fill(Color.primary.opacity(0.04)))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("jobs.officeBatch.panel")
    }
}
