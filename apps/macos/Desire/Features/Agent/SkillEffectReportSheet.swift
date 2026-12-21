import AppKit
import Foundation
import SwiftUI

/// 技能使用效果报告 Sheet（v0.9.44 A-15）：只读展示 `SkillStore.shared.usage`
/// 派生的白名单报告（样本数/成功率/健康档/最近使用/常用工具），支持导出
/// `SkillEffectReport-<UTC>/` 三文件包并只读核验；不修改 usage/技能/配置。
struct SkillEffectReportSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccent) private var appAccent
    @ObservedObject private var store = SkillStore.shared

    @State private var generatedAt = Date()
    @State private var errorText: String?
    @State private var resultText: String?
    @State private var verifyReport: SkillEffectReportCore.VerifyReport?
    @State private var verifyName = ""

    private var report: SkillEffectReportCore.Report {
        SkillEffectReportCore.buildReport(skillNames: store.skills.map(\.name),
                                          usage: store.usage, now: generatedAt)
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "chart.bar.doc.horizontal",
            title: String(localized: "Skill Effect Report"),
            subtitle: String(format: String(localized: "Local usage only · sample threshold %lld · generated %@"),
                             Int64(report.sampleThreshold),
                             Self.formatDate(report.generatedAt)),
            width: 780,
            height: 620,
            actions: { EmptyView() },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    summaryChips(report.summary)
                    if report.entries.isEmpty {
                        emptyState
                    } else {
                        entryList
                    }
                    if let errorText {
                        DesireSheetNotice(kind: .error, message: errorText)
                            .textSelection(.enabled)
                            .accessibilityIdentifier("skills.effectReport.error")
                    }
                    if let resultText {
                        Text(resultText)
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("skills.effectReport.result")
                    }
                    if let verifyReport {
                        verifySection(verifyReport)
                    }
                }
            },
            footer: { footer }
        )
        .onAppear { generatedAt = Date() }
        .accessibilityIdentifier("skills.effectReport.sheet")
    }
    private func summaryChips(_ summary: SkillEffectReportCore.Summary) -> some View {
        HStack(spacing: 8) {
            chip(String(localized: "Healthy"), count: summary.healthy, color: .green)
            chip(String(localized: "Failing"), count: summary.failing, color: .red)
            chip(String(localized: "Insufficient samples"),
                 count: summary.insufficientSamples, color: .orange)
            chip(String(localized: "Unused"), count: summary.unused, color: .gray)
            Spacer(minLength: 0)
        }
    }

    private func chip(_ label: String, count: Int, color: Color) -> some View {
        Text(verbatim: "\(label) \(count)")
            .font(.system(size: 10.5, weight: .medium))
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Capsule().fill(color.opacity(0.12)))
    }

    private var entryList: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(report.entries.enumerated()), id: \.offset) { _, entry in
                entryRow(entry)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .accessibilityIdentifier("skills.effectReport.list")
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
                    .truncationMode(.tail)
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
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.45)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5))
        .accessibilityIdentifier("skills.effectReport.row.\(entry.name)")
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "chart.bar.doc.horizontal")
                .font(.system(size: 22))
                .foregroundStyle(.tertiary)
            Text(String(localized: "No skills yet"))
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(.secondary)
            Text(String(localized: "Nothing to export — the skills library is empty."))
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityIdentifier("skills.effectReport.empty")
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Button(String(localized: "Export Report…")) { exportReport() }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(report.entries.isEmpty)
                .accessibilityIdentifier("skills.effectReport.export")
            Button(String(localized: "Verify Pack…")) { verifyPack() }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityIdentifier("skills.effectReport.verify")
            Spacer()
            Button(String(localized: "Close")) { dismiss() }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("skills.effectReport.close")
        }
    }

    private func verifySection(_ report: SkillEffectReportCore.VerifyReport) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: report.ok ? "checkmark.seal.fill" : "xmark.seal.fill")
                    .foregroundStyle(report.ok ? Color.green : Color.red)
                Text(report.ok
                     ? String(localized: "Verify: PASS (warnings \(report.warnings))")
                     : String(localized: "Verify: FAIL (issues \(report.issues.count))"))
                    .font(.system(size: 12, weight: .semibold))
                if !verifyName.isEmpty {
                    Text(verifyName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if report.issues.isEmpty {
                Text(String(localized: "No issues found."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(Array(report.issues.enumerated()), id: \.offset) { _, issue in
                        Text("\(issue.severity.uppercased()) · \(issue.code) · \(issue.path) — \(issue.detail)")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(issue.severity == "error" ? Color.red : Color.orange)
                            .textSelection(.enabled)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.45)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5))
        .accessibilityIdentifier("skills.effectReport.issues")
    }

    private func exportReport() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = String(localized: "Export Here")
        guard panel.runModal() == .OK, let directory = panel.url else { return }
        errorText = nil
        resultText = nil
        verifyReport = nil
        switch SkillEffectReportService.export(directory: directory.path) {
        case .failure(let error):
            errorText = String(format: String(localized: "Error: %@"), error.rawValue)
        case .success(let receipt):
            resultText = String(
                format: String(localized: "Exported effect report · %lld skills · %lld files · %@"),
                Int64(receipt.entryCount), Int64(receipt.files.count), receipt.folderPath)
        }
    }

    private func verifyPack() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = String(localized: "Verify")
        guard panel.runModal() == .OK, let directory = panel.url else { return }
        errorText = nil
        resultText = nil
        let report = SkillEffectReportService.verifyReport(path: directory.path)
        verifyReport = report
        verifyName = directory.lastPathComponent
        if report.ok {
            resultText = String(
                format: String(localized: "Verify: PASS (warnings %lld)"),
                Int64(report.warnings))
        } else {
            resultText = String(
                format: String(localized: "Verify: FAIL (issues %lld)"),
                Int64(report.issues.count))
        }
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
