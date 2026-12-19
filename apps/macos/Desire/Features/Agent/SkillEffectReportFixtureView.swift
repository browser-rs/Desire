import AppKit
import Foundation
import SwiftUI

/// 离屏快照夹具（`skilleffectreport`）：固定 4 条示例报告（failing / healthy /
/// insufficient / unused）与校验结果，不读取真实 `SkillStore`。
struct SkillEffectReportFixtureView: View {
    private let report: SkillEffectReportCore.Report

    init() {
        let now = Date(timeIntervalSince1970: 1_797_768_000)
        let usage: [String: SkillUsageRecord] = [
            "reply-writer": SkillUsageRecord(
                count: 12,
                lastUsedAt: now.addingTimeInterval(-1800),
                lastUsedConversationId: nil,
                triggers: nil,
                toolNames: ["readPage": 8, "writeText": 5, "click": 2],
                outcomes: [true, true, true, true, true, false, false, false]),
            "summarize": SkillUsageRecord(
                count: 3,
                lastUsedAt: now.addingTimeInterval(-3600),
                lastUsedConversationId: nil,
                triggers: nil,
                toolNames: ["readPage": 3],
                outcomes: [true, true, false]),
            "weekly-report": SkillUsageRecord(
                count: 10,
                lastUsedAt: now.addingTimeInterval(-7200),
                lastUsedConversationId: nil,
                triggers: nil,
                toolNames: ["readPage": 6, "writeText": 4],
                outcomes: [true, true, true, true, true, true, true, true, false, false]),
        ]
        report = SkillEffectReportCore.buildReport(
            skillNames: ["reply-writer", "summarize", "weekly-report", "archive-digest"],
            usage: usage, now: now)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "chart.bar.doc.horizontal")
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "Skill Effect Report"))
                        .font(.headline)
                    Text(String(format: String(localized: "Local usage only · sample threshold %lld · generated %@"),
                                Int64(report.sampleThreshold),
                                Self.formatDate(report.generatedAt)))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            HStack(spacing: 8) {
                chip(String(localized: "Healthy"), count: report.summary.healthy, color: .green)
                chip(String(localized: "Failing"), count: report.summary.failing, color: .red)
                chip(String(localized: "Insufficient samples"),
                     count: report.summary.insufficientSamples, color: .orange)
                chip(String(localized: "Unused"), count: report.summary.unused, color: .gray)
                Spacer(minLength: 0)
            }
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(report.entries.enumerated()), id: \.offset) { _, entry in
                    entryRow(entry)
                }
            }
            .accessibilityIdentifier("skills.effectReport.list")
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.seal.fill")
                        .foregroundStyle(.green)
                    Text(String(format: String(localized: "Verify: PASS (warnings %lld)"), Int64(0)))
                        .font(.system(size: 12, weight: .semibold))
                    Text(verbatim: "SkillEffectReport-20261220-120000")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(String(localized: "No issues found."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55)))
            .accessibilityIdentifier("skills.effectReport.issues")
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                Button(String(localized: "Export Report…")) {}
                    .accessibilityIdentifier("skills.effectReport.export")
                Button(String(localized: "Verify Pack…")) {}
                    .accessibilityIdentifier("skills.effectReport.verify")
                Spacer()
                Button(String(localized: "Close")) {}
                    .accessibilityIdentifier("skills.effectReport.close")
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("skills.effectReport.sheet")
    }

    private func chip(_ label: String, count: Int, color: Color) -> some View {
        Text(verbatim: "\(label) \(count)")
            .font(.system(size: 10.5, weight: .medium))
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Capsule().fill(color.opacity(0.12)))
    }

    private func entryRow(_ entry: SkillEffectReportCore.Entry) -> some View {
        let color = healthColor(entry.health)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Circle()
                    .fill(color)
                    .frame(width: 7, height: 7)
                Text(entry.name)
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1)
                Text(healthLabel(entry.health))
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(color)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(color.opacity(0.12)))
                Spacer(minLength: 4)
                if let rate = entry.successRate {
                    Text(String(format: String(localized: "rate %@"), percentText(rate)))
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(color)
                } else {
                    Text(verbatim: "—")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.tertiary)
                }
            }
            HStack(spacing: 6) {
                Text(String(format: String(localized: "used %lld"), Int64(entry.count)))
                Text(verbatim: "·")
                Text(String(format: String(localized: "samples %lld"),
                            Int64(entry.observedSamples)))
                Text(verbatim: "·")
                Text(String(format: String(localized: "streak %lld"),
                            Int64(entry.recentFailureStreak)))
                if let lastUsedAt = entry.lastUsedAt {
                    Text(verbatim: "·")
                    Text(String(format: String(localized: "last used %@"),
                                Self.formatDate(lastUsedAt)))
                }
            }
            .font(.system(size: 10))
            .foregroundStyle(.secondary)
            if !entry.topTools.isEmpty {
                let tools = entry.topTools
                    .map { "\($0.name) \($0.count)" }
                    .joined(separator: ", ")
                Text(String(format: String(localized: "tools: %@"), tools))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8)
            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55)))
        .accessibilityIdentifier("skills.effectReport.row.\(entry.name)")
    }

    private func healthLabel(_ health: String) -> String {
        switch health {
        case SkillEffectReportCore.Health.healthy.rawValue:
            String(localized: "Healthy")
        case SkillEffectReportCore.Health.failingStreak.rawValue:
            String(localized: "Failing")
        case SkillEffectReportCore.Health.insufficientSamples.rawValue:
            String(localized: "Insufficient samples")
        default:
            String(localized: "Unused")
        }
    }

    private func healthColor(_ health: String) -> Color {
        switch health {
        case SkillEffectReportCore.Health.healthy.rawValue: .green
        case SkillEffectReportCore.Health.failingStreak.rawValue: .red
        case SkillEffectReportCore.Health.insufficientSamples.rawValue: .orange
        default: .gray
        }
    }

    private func percentText(_ rate: Double) -> String {
        "\(Int((rate * 100).rounded()))%"
    }

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f
    }()

    private static func formatDate(_ date: Date) -> String {
        dateFormatter.string(from: date)
    }
}
