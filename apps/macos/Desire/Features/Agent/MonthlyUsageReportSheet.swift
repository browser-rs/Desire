import AppKit
import SwiftUI

/// 月度用量/成本报告 Sheet（v0.9.47 A-17）。
struct MonthlyUsageReportSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccent) private var appAccent: Color
    var onClose: (() -> Void)? = nil
    @State private var month: String = MonthlyUsageReportService.defaultMonth()
    @State private var built: MonthlyUsageReportCore.Built?
    @State private var errorText: String?
    @State private var notice: String?
    @State private var busy = false

    var body: some View {
        DesireSheetScaffold(
            icon: "calendar.badge.clock",
            title: String(localized: "Monthly Usage"),
            subtitle: month,
            width: 760,
            height: 580,
            actions: {
                Button(String(localized: "Refresh")) { reload() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            },
            content: {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        Button { shiftMonth(-1) } label: {
                            Image(systemName: "chevron.left")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .help(String(localized: "Previous month"))
                        Text(month)
                            .font(.system(size: 13, weight: .semibold, design: .monospaced))
                        Button { shiftMonth(1) } label: {
                            Image(systemName: "chevron.right")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .help(String(localized: "Next month"))
                        Button(String(localized: "This Month")) {
                            month = MonthlyUsageReportService.defaultMonth()
                            reload()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        Spacer()
                    }
                    if let errorText {
                        DesireSheetNotice(kind: .error, message: errorText)
                    }
                    if let notice {
                        DesireSheetNotice(kind: .info, message: notice)
                    }
                    if let built {
                        reportBody(built)
                    } else if errorText == nil {
                        ProgressView().controlSize(.small)
                            .frame(maxWidth: .infinity, minHeight: 120)
                    }
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Button(String(localized: "Export Pack…")) { exportPack() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(built == nil || busy)
                        .accessibilityIdentifier("agent.monthly.export")
                    Button(String(localized: "Verify Pack…")) { verifyPack() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(busy)
                        .accessibilityIdentifier("agent.monthly.verify")
                    Spacer()
                    Button(String(localized: "Close")) { close() }
                        .buttonStyle(.borderedProminent)
                        .tint(appAccent)
                        .keyboardShortcut(.cancelAction)
                }
            })
        .accessibilityIdentifier("agent.monthly.sheet")
        .onAppear(perform: reload)
    }

    private func costText(for report: MonthlyUsageReportCore.Report) -> String {
        if report.cost.state == "known" {
            return report.cost.totalUSD.map { String(format: "$%.2f", $0) } ?? "$0"
        }
        if report.cost.state == "partial" {
            return String(format: String(localized: "Partial · known %@"),
                          report.cost.knownUSD.map { String(format: "$%.2f", $0) } ?? "$0")
        }
        return String(localized: "Price not set")
    }

    @ViewBuilder
    private func reportBody(_ built: MonthlyUsageReportCore.Built) -> some View {
        let report = built.report
        let costText = costText(for: report)
        VStack(alignment: .leading, spacing: 10) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 10)], spacing: 10) {
                metricCard(String(localized: "Tokens"), AgentUsage.formatTokens(report.totals.tokens))
                metricCard(String(localized: "Cost"), costText)
                metricCard(String(localized: "Turns"), "\(report.totals.turns)")
                metricCard(String(localized: "Active Days"), "\(report.totals.activeDays)")
            }
            if report.cost.state != "known" {
                DesireSheetNotice(
                    kind: .warning,
                    message: report.cost.state == "partial"
                        ? String(localized: "Some calls have no price configured; the total cost is unknown.")
                        : String(localized: "Price is not configured for some models; no total cost is shown."),
                    detail: report.cost.unpricedModels.isEmpty ? nil
                        : report.cost.unpricedModels.joined(separator: ", "))
            }
            if let budget = report.budget {
                DesireSheetNotice(
                    kind: budget.state == "reached" ? .warning : .info,
                    message: String(format: String(localized: "This month budget: %@ used of %@ (%@)"),
                                    budget.spent.map { String(format: "$%.2f", $0) } ?? "—",
                                    String(format: "$%.2f", budget.limit), budget.state))
            }
            if report.models.isEmpty {
                DesireSheetEmptyState(symbol: "tray", title: String(localized: "No usage in this month"),
                                      message: String(localized: "Nothing was recorded for the selected month."))
            } else {
                DesireSectionCard {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(String(localized: "Models"))
                            .font(.system(size: 11.5, weight: .semibold))
                        ForEach(Array(report.models.enumerated()), id: \.offset) { _, row in
                            HStack(spacing: 8) {
                                Text(row.model == UsageStats.subagentModelKey
                                     ? String(localized: "Unattributed") : row.model)
                                    .font(.system(size: 11.5, weight: .medium))
                                    .lineLimit(1)
                                Spacer(minLength: 8)
                                Text(AgentUsage.formatTokens(row.tokens))
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                Text(row.costUSD.map { String(format: "$%.2f", $0) }
                                     ?? (row.costState == "partial" ? String(localized: "Partial") : String(localized: "Unknown")))
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(row.costUSD == nil ? .orange : .secondary)
                                    .frame(width: 84, alignment: .trailing)
                            }
                        }
                    }
                }
            }
            DesireSectionCard {
                VStack(alignment: .leading, spacing: 4) {
                    Text(String(localized: "Daily"))
                        .font(.system(size: 11.5, weight: .semibold))
                    ForEach(report.days.filter { $0.tokens > 0 || $0.turns > 0 }.suffix(10)) { day in
                        HStack(spacing: 8) {
                            Text(day.date)
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(AgentUsage.formatTokens(day.tokens))
                                .font(.system(size: 10.5, design: .monospaced))
                            Text("\(day.turns) turns")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
            }
        }
    }

    private func metricCard(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 10.5)).foregroundStyle(.secondary)
            Text(value).font(.system(size: 15, weight: .semibold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.45)))
    }

    private func shiftMonth(_ delta: Int) {
        let parts = month.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 2 else { return }
        var calendar = Calendar.current
        calendar.timeZone = .current
        var comps = DateComponents()
        comps.year = parts[0]
        comps.month = parts[1]
        comps.day = 1
        guard let base = calendar.date(from: comps),
              let shifted = calendar.date(byAdding: .month, value: delta, to: base) else { return }
        month = MonthlyUsageReportCore.monthKey(shifted, calendar: calendar)
        reload()
    }

    private func reload() {
        busy = true
        errorText = nil
        switch MonthlyUsageReportService.build(month: month) {
        case .success(let value):
            built = value
        case .failure(let failure):
            built = nil
            errorText = failure == .invalidMonth
                ? String(localized: "Enter a valid month (YYYY-MM).")
                : String(localized: "Could not build the monthly report.")
        }
        busy = false
    }

    private func exportPack() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = String(localized: "Export Here")
        guard panel.runModal() == .OK, let parent = panel.url else { return }
        let result = MonthlyUsageReportService.bridgeExport(month: month, directory: parent.path)
        if result["ok"] as? Bool == true {
            let path = result["path"] as? String ?? ""
            notice = String(format: String(localized: "Exported to %@"), path)
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
        } else {
            let code = result["code"] as? String ?? ""
            errorText = code == "output-exists"
                ? String(localized: "UsageReport already exists in that folder; choose another folder.")
                : String(localized: "Could not export the monthly report.")
        }
    }

    private func verifyPack() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.prompt = String(localized: "Verify")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let result = MonthlyUsageReportService.bridgeVerify(path: url.path)
        if result["ok"] as? Bool == true, result["valid"] as? Bool == true {
            notice = String(format: String(localized: "Pack verified for %@"), result["month"] as? String ?? "")
            errorText = nil
        } else {
            let errors = (result["errors"] as? [String] ?? []).joined(separator: ", ")
            errorText = String(format: String(localized: "Pack verification failed: %@"), errors.isEmpty ? "invalid" : errors)
        }
    }

    private func close() {
        if let onClose { onClose() } else { dismiss() }
    }
}

/// 离屏快照夹具（`GET /panel/snapshot?name=agentmonthlyreport`）。
struct MonthlyUsageReportFixtureView: View {
    private static let sampleReport: MonthlyUsageReportCore.Report = {
        var report = MonthlyUsageReportCore.Report(
            month: "2026-12",
            periodStart: Date(timeIntervalSince1970: 1_796_083_200),
            periodEnd: Date(timeIntervalSince1970: 1_798_761_600),
            generatedAt: Date(timeIntervalSince1970: 1_798_761_600),
            appVersion: "0.9.47",
            totals: .init(tokens: 1_280_000, promptTokens: 900_000, completionTokens: 380_000,
                          cachedTokens: 220_000, cacheHitRate: 0.244, bypassTokens: 12_000,
                          turns: 142, activeDays: 18, conversations: 9),
            cost: .init(state: "partial", totalUSD: nil, knownUSD: 12.4,
                        unpricedTokens: 180_000, unpricedCalls: 2, unpricedModels: ["gpt-x"]),
            models: [
                .init(model: "model-a", tokens: 1_100_000, promptTokens: 780_000,
                      completionTokens: 320_000, cachedTokens: 220_000, cacheHitRate: 0.28,
                      costUSD: 12.4, costState: "known", unpricedTokens: 0),
                .init(model: "gpt-x", tokens: 180_000, promptTokens: 120_000,
                      completionTokens: 60_000, cachedTokens: 0, cacheHitRate: 0,
                      costUSD: nil, costState: "unknown", unpricedTokens: 180_000),
            ],
            days: [
                .init(date: "2026-12-20", tokens: 180_000, turns: 18, costUSD: 2.4, costState: "known"),
                .init(date: "2026-12-21", tokens: 240_000, turns: 22, costUSD: nil, costState: "partial"),
            ],
            budget: .init(limit: 30, spent: nil, state: "unknown-unenforced", limitIsCurrentSetting: true))
        report.contentSHA256 = MonthlyUsageReportCore.contentHash(report)
        return report
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "calendar.badge.clock")
                Text(String(localized: "Monthly Usage")).font(.system(size: 16, weight: .semibold))
                Spacer()
                Text("2026-12").font(.system(size: 12, design: .monospaced))
            }
            HStack(spacing: 10) {
                fixtureMetric("Tokens", AgentUsage.formatTokens(Self.sampleReport.totals.tokens))
                fixtureMetric("Cost", "Partial · known $12.40")
                fixtureMetric("Turns", "142")
                fixtureMetric("Active Days", "18")
            }
            DesireSheetNotice(kind: .warning,
                              message: String(localized: "Some calls have no price configured; the total cost is unknown."),
                              detail: "gpt-x")
            DesireSheetNotice(kind: .info,
                              message: String(format: String(localized: "This month budget: %@ used of %@ (%@)"),
                                              "—", "$30.00", "unknown-unenforced"))
            DesireSectionCard {
                VStack(alignment: .leading, spacing: 6) {
                    Text(String(localized: "Models")).font(.system(size: 11.5, weight: .semibold))
                    ForEach(Array(Self.sampleReport.models.enumerated()), id: \.offset) { _, row in
                        HStack {
                            Text(row.model).font(.system(size: 11.5, weight: .medium))
                            Spacer()
                            Text(AgentUsage.formatTokens(row.tokens)).font(.system(size: 11, design: .monospaced))
                            Text(row.costUSD.map { String(format: "$%.2f", $0) } ?? "Unknown")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.orange)
                                .frame(width: 84, alignment: .trailing)
                        }
                    }
                }
            }
            Spacer()
        }
        .padding(16)
        .frame(width: 760, height: 580)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("agent.monthly.fixture")
    }

    private func fixtureMetric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 10.5)).foregroundStyle(.secondary)
            Text(value).font(.system(size: 15, weight: .semibold, design: .rounded))
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .controlBackgroundColor).opacity(0.45)))
    }
}
