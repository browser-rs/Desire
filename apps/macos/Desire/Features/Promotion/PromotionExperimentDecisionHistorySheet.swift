import SwiftUI

/// 实验决策历史 Sheet（v0.9.47 P-18）：只读冻结证据。
struct PromotionExperimentDecisionHistorySheet: View {
    let experiment: PromotionExperiment
    @Environment(\.dismiss) private var dismiss
    @State private var entries: [PromotionExperimentDecisionCore.Snapshot] = []
    @State private var selectedID: UUID?
    @State private var warning: String?

    var body: some View {
        DesireSheetScaffold(
            icon: "clock.arrow.circlepath",
            title: String(localized: "Decision History"),
            subtitle: experiment.title,
            width: 720,
            height: 540,
            actions: {},
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    if let warning {
                        DesireSheetNotice(kind: .warning, message: warning)
                    }
                    if entries.isEmpty {
                        DesireSheetEmptyState(
                            symbol: "clock",
                            title: String(localized: "No decision history yet"),
                            message: String(localized: "Recording a decision captures a frozen evidence snapshot."))
                    } else {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 8) {
                                ForEach(entries) { entry in
                                    Button {
                                        selectedID = entry.id
                                    } label: {
                                        HStack(spacing: 8) {
                                            Text(entry.decision)
                                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                                .padding(.horizontal, 6).padding(.vertical, 2)
                                                .background(Capsule().fill(Color.secondary.opacity(0.12)))
                                            Text(MonthlyUsageReportCore.iso(entry.capturedAt))
                                                .font(.system(size: 10.5, design: .monospaced))
                                                .foregroundStyle(.secondary)
                                            if let prev = entry.previousDecision {
                                                Text("\(prev) → \(entry.decision)")
                                                    .font(.system(size: 10.5))
                                                    .foregroundStyle(.secondary)
                                            }
                                            Spacer()
                                            Text(entry.report.detail)
                                                .font(.system(size: 10.5))
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }
                                        .padding(8)
                                        .background(RoundedRectangle(cornerRadius: 8)
                                            .fill(Color(nsColor: .controlBackgroundColor)
                                                .opacity(selectedID == entry.id ? 0.8 : 0.45)))
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityIdentifier("promotion.experiment.history.row.\(entry.id.uuidString)")
                                }
                                if let entry = entries.first(where: { $0.id == selectedID }) ?? entries.first {
                                    detailCard(entry)
                                }
                            }
                        }
                    }
                }
            },
            footer: {
                HStack {
                    Spacer()
                    Button(String(localized: "Close")) { dismiss() }
                        .buttonStyle(.bordered)
                        .keyboardShortcut(.cancelAction)
                }
            })
        .accessibilityIdentifier("promotion.experiment.history.sheet")
        .onAppear(perform: load)
    }

    @ViewBuilder
    private func detailCard(_ entry: PromotionExperimentDecisionCore.Snapshot) -> some View {
        DesireSectionCard {
            VStack(alignment: .leading, spacing: 6) {
                Text("\(String(localized: "Frozen evidence")) · \(MonthlyUsageReportCore.iso(entry.capturedAt)) · \(entry.contentSHA256.prefix(12))")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                if !entry.hypothesis.isEmpty {
                    Text(entry.hypothesis).font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Text("\(String(localized: "Planned samples")): \(entry.plannedSamples) · \(String(localized: "Comparable")): \(entry.report.comparable ? String(localized: "Yes") : String(localized: "No"))")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                ForEach(Array(entry.report.variants.enumerated()), id: \.offset) { _, variant in
                    let avg = variant.average.map { String(format: "%.1f", $0) } ?? "—"
                    Text("\(variant.variant): \(variant.samples) \(String(localized: "samples")) · \(String(localized: "avg")) \(avg) · \(String(localized: "missing")) \(variant.missing)")
                        .font(.system(size: 10.5, design: .monospaced))
                }
                if !entry.report.warnings.isEmpty {
                    Text(entry.report.warnings.joined(separator: " · "))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.orange)
                }
                Text("\(String(localized: "Evidence samples")) (\(entry.samples.count)\(entry.samplesTruncated ? "+" : ""))")
                    .font(.system(size: 11, weight: .semibold))
                    .padding(.top, 2)
                ForEach(Array(entry.samples.prefix(100).enumerated()), id: \.offset) { _, sample in
                    Text("\(sample.variant) · \(sample.title) · \(sample.value.map(String.init) ?? "—") · \(sample.source)")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
    }

    private func load() {
        let result = PromotionExperimentDecisionService.readEntries(experimentID: experiment.id)
        entries = result.entries
        warning = result.warning
        if selectedID == nil { selectedID = entries.first?.id }
    }
}

/// 离屏快照夹具（`GET /panel/snapshot?name=promotionexperimenthistory`）。
struct PromotionExperimentDecisionHistoryFixtureView: View {
    private static let snapshots: [PromotionExperimentDecisionCore.Snapshot] = {
        let expID = UUID()
        var first = PromotionExperimentDecisionCore.Snapshot(
            id: UUID(), experimentID: expID, capturedAt: Date(timeIntervalSince1970: 1_798_700_000),
            decision: "inconclusive", previousDecision: "running", note: nil,
            experimentTitle: "Variant test", hypothesis: "Short titles lift views",
            campaignID: nil, metric: "views", plannedSamples: 2, variants: ["A", "B"],
            startedAt: Date(timeIntervalSince1970: 1_798_000_000),
            report: .init(metric: "views", plannedSamples: 2,
                          variants: [.init(variant: "A", samples: 3, average: 120, missing: 0),
                                     .init(variant: "B", samples: 3, average: 98, missing: 0)],
                          isReady: true, leader: nil, detail: "Tied — no clear winner (sources: manual)",
                          missingSamples: 0, comparable: true, warnings: [], sources: ["manual"],
                          windowedSamples: 0),
            samples: [
                .init(postID: UUID(), title: "Post A", platform: "X", variant: "A", value: 120,
                      source: "manual", windowStart: nil, windowEnd: nil, publishedAt: nil),
                .init(postID: UUID(), title: "Post B", platform: "X", variant: "B", value: 98,
                      source: "manual", windowStart: nil, windowEnd: nil, publishedAt: nil),
            ],
            samplesTruncated: false, contentSHA256: "")
        first.contentSHA256 = PromotionExperimentDecisionCore.contentHash(first)
        return [first]
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "clock.arrow.circlepath")
                Text(String(localized: "Decision History")).font(.system(size: 16, weight: .semibold))
                Spacer()
                Text("Variant test").font(.system(size: 11)).foregroundStyle(.secondary)
            }
            if let entry = Self.snapshots.first {
                HStack(spacing: 8) {
                    Text(entry.decision).font(.system(size: 10, weight: .semibold, design: .monospaced))
                    Text(MonthlyUsageReportCore.iso(entry.capturedAt)).font(.system(size: 10.5, design: .monospaced))
                    Spacer()
                }
                DesireSectionCard {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Frozen evidence · \(entry.contentSHA256.prefix(12))")
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        Text(entry.report.detail).font(.system(size: 11)).foregroundStyle(.secondary)
                        Text("Evidence samples (2)").font(.system(size: 11, weight: .semibold))
                        ForEach(Array(entry.samples.enumerated()), id: \.offset) { _, sample in
                            Text("\(sample.variant) · \(sample.title) · \(sample.value.map(String.init) ?? "—")")
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            Spacer()
        }
        .padding(16)
        .frame(width: 720, height: 540)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("promotion.experiment.history.fixture")
    }
}
