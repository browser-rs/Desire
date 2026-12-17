import SwiftUI

/// 直接导出失败诊断行（v0.9.33 V-04）：本地化类别/阶段/指引 + 可重试按钮。
/// 纯渲染；失败分类来自 `VideoExportDiagnosisCore`，不从错误文案猜。
struct VideoExportStatusView: View {
    let failure: VideoExportDiagnosisCore.Failure?
    let destination: URL?
    let onRetry: (() -> Void)?

    var body: some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 11))
                .foregroundStyle(.red)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(failure.map { VideoExportDiagnosisText.failureTitle($0) }
                         ?? String(localized: "Export failed"))
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.red)
                        .lineLimit(1)
                    if let failure {
                        Text(VideoExportDiagnosisText.stageLabel(failure.stage))
                            .font(.system(size: 9, weight: .medium))
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Color.red.opacity(0.12)))
                            .foregroundStyle(.red)
                    }
                }
                if let failure {
                    Text(VideoExportDiagnosisText.guidance(failure.guidance))
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("video.export.retryHelp")
                    if !failure.issues.isEmpty {
                        Text(failure.issues.map { VideoExportDiagnosisText.issueLabel($0) }
                            .joined(separator: " · "))
                            .font(.system(size: 9))
                            .foregroundStyle(.teal)
                            .lineLimit(2)
                    }
                }
                HStack(spacing: 6) {
                    if let destination {
                        Text(destination.path)
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    if failure?.retryable == true, let onRetry {
                        Button(String(localized: "Retry")) { onRetry() }
                            .controlSize(.mini)
                            .accessibilityIdentifier("video.export.retry")
                            .help(String(localized: "Retry the failed export"))
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("video.export.failure")
    }
}
