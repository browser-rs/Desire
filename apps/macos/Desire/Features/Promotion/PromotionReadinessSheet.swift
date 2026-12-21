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
        DesireSheetScaffold(
            icon: report.ready ? "checkmark.seal.fill" : "exclamationmark.triangle.fill",
            title: String(localized: "Content Readiness"),
            subtitle: "\(post.platform) · \(post.title)",
            accent: report.ready ? .green : .orange,
            width: 560,
            height: 430,
            actions: {
                Text(report.fingerprint)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.tertiary)
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    DesireSectionCard(padding: 10) {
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
                    }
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
                            .padding(7)
                            .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(Color.primary.opacity(0.03)))
                        }
                    }
                    .accessibilityIdentifier("ops.readiness.diagnostics")
                }
            },
            footer: {
                HStack(spacing: 8) {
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
        )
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
