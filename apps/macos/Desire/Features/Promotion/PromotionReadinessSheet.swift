import SwiftUI

/// 就绪预检只读面板（v0.9.35 P-06）：显示 blocker/warning 与固定指纹，零写入。
struct PromotionReadinessSheet: View {
    let post: PromotionPost
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccent) private var appAccent
    @State private var report: PromotionContentReadinessCore.Report

    init(post: PromotionPost) {
        self.post = post
        _report = State(initialValue: PromotionReadinessService.report(for: post, checkAssets: true))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: report.ready ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(report.ready ? Color.green : Color.orange)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "Content Readiness"))
                        .font(.headline)
                    Text("\(post.platform) · \(post.title)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer()
                Text(report.fingerprint)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
            HStack(spacing: 8) {
                Text(report.ready ? String(localized: "Ready to prepare") : String(localized: "Not ready to prepare"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(report.ready ? Color.green : Color.orange)
                if report.blockers.count > 0 {
                    Text(String(localized: "\(report.blockers.count) blocker(s)"))
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.red)
                }
                if report.warnings.count > 0 {
                    Text(String(localized: "\(report.warnings.count) warning(s)"))
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.orange)
                }
                Spacer()
            }
            .accessibilityIdentifier("ops.readiness.summary")
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(report.diagnostics.enumerated()), id: \.offset) { _, item in
                        HStack(alignment: .top, spacing: 6) {
                            Text(item.severity.rawValue)
                                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                                .foregroundStyle(color(for: item.severity))
                                .frame(width: 48, alignment: .leading)
                            Text(item.code.rawValue)
                                .font(.system(size: 9.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .frame(width: 150, alignment: .leading)
                            Text(item.message)
                                .font(.system(size: 10.5))
                                .textSelection(.enabled)
                            Spacer(minLength: 0)
                        }
                        .padding(6)
                        .background(RoundedRectangle(cornerRadius: 6)
                            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55)))
                    }
                }
            }
            .frame(maxHeight: 280)
            .accessibilityIdentifier("ops.readiness.diagnostics")
            HStack {
                Button(String(localized: "Re-check")) {
                    report = PromotionReadinessService.report(for: post, checkAssets: true)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                Spacer()
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(16)
        .frame(width: 560, height: 430)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("ops.readiness.sheet")
    }

    private func color(for severity: PromotionContentReadinessCore.Severity) -> Color {
        switch severity {
        case .blocker: .red
        case .warning: .orange
        case .info: .secondary
        }
    }
}
