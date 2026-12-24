import AppKit
import SwiftUI

/// 图片批量编辑 manifest 摘要 + 失败项补跑 + 取消后继续剩余项 + 逐图覆盖入口
/// （v0.9.33 I-05；v0.9.52 I-23 增加 resume / overrides）。纯渲染。
struct ImageBatchEditSummaryView: View {
    let summary: ImageBatchEditManifestCore.Summary
    let outputDir: String
    let manifestPath: String
    let canRetry: Bool
    let onRetry: (() -> Void)?
    let canResume: Bool
    let onResume: (() -> Void)?
    let onOverrides: (() -> Void)?

    init(summary: ImageBatchEditManifestCore.Summary,
         outputDir: String,
         manifestPath: String,
         canRetry: Bool,
         onRetry: (() -> Void)?,
         canResume: Bool = false,
         onResume: (() -> Void)? = nil,
         onOverrides: (() -> Void)? = nil) {
        self.summary = summary
        self.outputDir = outputDir
        self.manifestPath = manifestPath
        self.canRetry = canRetry
        self.onRetry = onRetry
        self.canResume = canResume
        self.onResume = onResume
        self.onOverrides = onOverrides
    }

    private var remainingCount: Int {
        summary.cancelled + summary.pending
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "photo.stack")
                    .foregroundStyle(.tint)
                Text(String(format: String(localized: "Edited %lld/%lld · %lld failed"),
                            summary.done, summary.total, summary.failed))
                    .font(.system(size: 11.5, weight: .semibold))
                    .accessibilityIdentifier("jobs.imageBatch.summary")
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
                if canResume, remainingCount > 0, let onResume {
                    Button(String(format: String(localized: "Continue Remaining (%lld)"),
                                  remainingCount)) {
                        onResume()
                    }
                    .controlSize(.small)
                    .accessibilityIdentifier("jobs.imageBatch.resume")
                }
                if canRetry, summary.failed > 0, let onRetry {
                    Button(String(format: String(localized: "Retry Failed (%lld)"),
                                  summary.failed)) {
                        onRetry()
                    }
                    .controlSize(.small)
                    .accessibilityIdentifier("jobs.imageBatch.retry")
                }
                if let onOverrides {
                    Button(String(localized: "Overrides…")) { onOverrides() }
                        .controlSize(.small)
                        .accessibilityIdentifier("jobs.imageBatch.overrides")
                }
                Button(String(localized: "Show Output")) {
                    NSWorkspace.shared.activateFileViewerSelecting(
                        [URL(fileURLWithPath: outputDir)])
                }
                .controlSize(.small)
                .accessibilityIdentifier("jobs.imageBatch.output")
            }
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 7)
            .fill(Color.primary.opacity(0.04)))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("jobs.imageBatch.panel")
    }
}
