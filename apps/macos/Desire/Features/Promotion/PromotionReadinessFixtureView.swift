import SwiftUI

/// 离屏快照夹具（v0.9.35 P-06）：固定报告在 init 备好，不读用户数据。
struct PromotionReadinessFixtureView: View {
    let report: PromotionContentReadinessCore.Report
    let title: String
    let platform: String

    init() {
        let input = PromotionContentReadinessCore.Input(
            title: "Desire v0.9.35 发布预告：TODO 补链接",
            body: "这是一个用于离屏快照的固定草稿，包含占位符和过度承诺词，便于验证 blocker 与 warning 的展示层次。",
            platform: "X",
            url: nil,
            appVersion: "0.9.35",
            recentTitles: ["Desire v0.9.35 发布预告：TODO 补链接"],
            channel: PromotionContentReadinessCore.ChannelSnapshot(
                slug: "x", platform: "X", maxTitleLength: 80, maxBodyLength: 1200,
                hashtags: "#macOS #browser"),
            assets: [
                PromotionContentReadinessCore.AssetProbe(
                    relativeName: "../outside.png", path: "/tmp/outside.png", exists: true, readable: true),
                PromotionContentReadinessCore.AssetProbe(
                    relativeName: "missing.png", path: "/tmp/missing.png", exists: false, readable: false),
            ],
            evidenceRefs: ["not a link"])
        title = input.title
        platform = input.platform
        report = PromotionContentReadinessCore.report(input)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: report.ready ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(report.ready ? Color.green : Color.orange)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "Content Readiness")).font(.headline)
                    Text("\(platform) · \(title)").font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                Spacer()
                Text(report.fingerprint).font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
            Text(report.ready ? String(localized: "Ready to prepare") : String(localized: "Not ready to prepare"))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(report.ready ? Color.green : Color.orange)
            ForEach(Array(report.diagnostics.enumerated()), id: \.offset) { _, item in
                HStack(alignment: .top, spacing: 6) {
                    Text(item.severity.rawValue)
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                        .foregroundStyle(item.severity == .blocker ? .red : .orange)
                        .frame(width: 48, alignment: .leading)
                    Text(item.code.rawValue)
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(width: 150, alignment: .leading)
                    Text(item.message).font(.system(size: 10.5))
                    Spacer(minLength: 0)
                }
                .padding(6)
                .background(RoundedRectangle(cornerRadius: 6)
                    .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55)))
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("ops.readiness.sheet")
    }
}
