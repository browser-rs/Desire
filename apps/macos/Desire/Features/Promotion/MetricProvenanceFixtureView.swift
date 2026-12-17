import SwiftUI

/// 离屏快照夹具（v0.9.36 P-07）：固定指标来源/窗口/覆盖数据，不读用户数据。
struct MetricProvenanceFixtureView: View {
    let posts: [PromotionPost]
    let coverage: MetricProvenanceCore.Coverage
    let comparison: MetricProvenanceCore.CompareResult?

    init() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let windowStart = now.addingTimeInterval(-7 * 86_400)
        let csv = PromotionPost.MetricProvenance(
            sourceKind: "csv", sourceLabel: "平台导出",
            observedAt: now, windowStart: windowStart, windowEnd: now,
            note: "weekly export")
        let legacy = PromotionPost.MetricProvenance()
        let first = PromotionPost(
            platform: "X", title: "Desire v0.9.36 指标来源示例",
            body: "fixed fixture", status: .published,
            url: "https://example.com/post/1", publishedAt: now.addingTimeInterval(-3600),
            metrics: PromotionPost.Metrics(
                views: 320, likes: 12, comments: 0,
                collectedAt: now, provenance: csv),
            metricHistory: [
                .init(at: now.addingTimeInterval(-2 * 86_400), views: 180, likes: 8,
                      comments: nil, provenance: csv),
                .init(at: now, views: 320, likes: 12, comments: 0, provenance: csv),
            ])
        let second = PromotionPost(
            platform: "小红书", title: "旧记录（来源未知）",
            body: "legacy fixture", status: .published,
            url: "https://example.com/post/2", publishedAt: now.addingTimeInterval(-7200),
            metrics: PromotionPost.Metrics(
                views: nil, likes: 3, comments: nil,
                collectedAt: now, provenance: legacy),
            metricHistory: [
                .init(at: now, views: nil, likes: 3, comments: nil, provenance: legacy),
            ])
        posts = [first, second]
        coverage = MetricProvenanceCore.coverage(
            posts: [first, second], from: windowStart, to: now)
        comparison = MetricProvenanceCore.growth(for: first)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "chart.bar.doc.horizontal")
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "Metric provenance & coverage"))
                        .font(.headline)
                    Text(String(localized: "Source, observation window and missing values are kept explicit"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            ForEach(Array(posts.enumerated()), id: \.offset) { _, post in
                let provenance = post.latestProvenance
                VStack(alignment: .leading, spacing: 3) {
                    Text("[\(post.platform)] \(post.title)")
                        .font(.system(size: 11.5, weight: .semibold))
                    HStack(spacing: 8) {
                        Text(String(localized: "Source: \(MetricProvenanceCore.sourceDisplay(provenance))"))
                        if let m = post.latestMetrics {
                            Text(String(localized: "Views: \(m.views.map(String.init) ?? "—")"))
                            Text(String(localized: "Likes: \(m.likes.map(String.init) ?? "—")"))
                            Text(String(localized: "Comments: \(m.comments.map(String.init) ?? "—")"))
                        }
                    }
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
                    if let label = provenance?.sourceLabel, !label.isEmpty {
                        Text(String(localized: "Label: \(label)"))
                            .font(.system(size: 9.5))
                            .foregroundStyle(.tertiary)
                    }
                }
                .padding(6)
                .background(RoundedRectangle(cornerRadius: 6)
                    .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55)))
            }
            if let comparison {
                Text(String(localized: "Views comparison:"))
                    .font(.system(size: 10.5, weight: .medium))
                Text(comparisonText(comparison))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("metricprovenance.comparison")
            }
            Divider()
            Text(String(localized: "Coverage (published posts)"))
                .font(.system(size: 11, weight: .semibold))
            ForEach(MetricProvenanceCore.Field.allCases, id: \.self) { field in
                let row = coverage.field(field)
                let sources = row.sources.keys.sorted()
                    .map { "\($0)×\(row.sources[$0] ?? 0)" }
                    .joined(separator: "/")
                Text("\(field.rawValue): measured \(row.measured)/\(coverage.total) · missing \(row.missing) · zero \(row.zero) · sources \(sources) · windowed \(row.windowed)")
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("ops.metricprovenance.sheet")
    }

    private func comparisonText(_ result: MetricProvenanceCore.CompareResult) -> String {
        switch result {
        case .comparable(let delta, let warnings):
            let suffix = warnings.isEmpty ? "" : " · warnings: \(warnings.joined(separator: "/"))"
            return "comparable · delta \(delta)\(suffix)"
        case .notComparable(let reason):
            return "not comparable · \(reason)"
        }
    }
}
