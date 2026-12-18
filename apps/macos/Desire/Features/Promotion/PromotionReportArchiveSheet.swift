import AppKit
import SwiftUI

/// 运营周报冻结与可交付证据包（v0.9.37 P-09）。
/// 冻结后只读；导出只写新目录（report.md / report.json / manifest.json）。
struct PromotionReportArchiveSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccent) private var appAccent
    @State private var metas: [PromotionReportArchiveCore.Meta] = []
    @State private var selectedID: UUID?
    @State private var detail: PromotionReportArchiveCore.Snapshot?
    @State private var periodDays = 7
    @State private var message: String?
    @State private var busy = false
    @State private var invalidCount = 0
    @State private var packVerifyReport: PromotionReportPackVerifyCore.Report?
    @State private var packVerifyName = ""
    @State private var showPackVerify = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "doc.text.magnifyingglass")
                    .foregroundStyle(appAccent)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "Weekly Reports"))
                        .font(.headline)
                    Text(String(localized: "Freeze a report snapshot so it stays reproducible and can be exported as a verified evidence pack."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }

            HStack(spacing: 10) {
                Stepper(String(localized: "Period: \(periodDays) days"),
                        value: $periodDays, in: 1...90)
                    .font(.caption)
                    .accessibilityIdentifier("promotion.reports.period")
                Spacer()
                Button(String(localized: "Freeze Report")) {
                    freeze()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(busy)
                .accessibilityIdentifier("promotion.reports.freeze")
            }

            if let message, !message.isEmpty {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("promotion.reports.message")
            }

            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 5) {
                        Text(String(localized: "Frozen snapshots"))
                            .font(.system(size: 11, weight: .semibold))
                        Text("\(metas.count)")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.tertiary)
                        if invalidCount > 0 {
                            Text(String(localized: "skipped \(invalidCount) unreadable"))
                                .font(.system(size: 9.5))
                                .foregroundStyle(.orange)
                        }
                    }
                    if metas.isEmpty {
                        Text(String(localized: "No frozen reports yet."))
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                            .padding(.top, 6)
                    } else {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(metas) { meta in
                                    Button {
                                        select(meta.id)
                                    } label: {
                                        VStack(alignment: .leading, spacing: 2) {
                                            HStack(spacing: 5) {
                                                Text(Self.dateLabel(meta.periodStart) + " ~ " + Self.dateLabel(meta.periodEnd))
                                                    .font(.system(size: 10.5, weight: .medium))
                                                Spacer()
                                                Text(String(meta.contentSHA256.prefix(8)))
                                                    .font(.system(size: 9, design: .monospaced))
                                                    .foregroundStyle(.tertiary)
                                            }
                                            Text(String(localized: "Published \(meta.summary.publishedInPeriod) · Views measured \(meta.summary.measuredViews) · Missing \(meta.summary.missingViews)"))
                                                .font(.system(size: 9.5))
                                                .foregroundStyle(.secondary)
                                        }
                                        .padding(6)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .background(RoundedRectangle(cornerRadius: 6)
                                            .fill(selectedID == meta.id
                                                  ? appAccent.opacity(0.14)
                                                  : Color(nsColor: .controlBackgroundColor).opacity(0.45)))
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityIdentifier("promotion.reports.row.\(meta.id.uuidString)")
                                }
                            }
                        }
                        .frame(maxHeight: 220)
                    }
                    HStack(spacing: 6) {
                        Button(String(localized: "Export Pack…")) { exportPack() }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(detail == nil || busy)
                            .accessibilityIdentifier("promotion.reports.export")
                        Button(String(localized: "Verify Pack…")) { verifyPack() }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(busy)
                            .accessibilityIdentifier("promotion.reports.verify")
                        Button(String(localized: "Delete")) { deleteSelected() }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(detail == nil || busy)
                            .accessibilityIdentifier("promotion.reports.delete")
                        Button(String(localized: "Copy Markdown")) {
                            if let detail {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(detail.markdown, forType: .string)
                                message = String(localized: "Copied frozen report Markdown")
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(detail == nil)
                        .accessibilityIdentifier("promotion.reports.copy")
                    }
                }
                .frame(width: 250, alignment: .leading)

                Divider()

                VStack(alignment: .leading, spacing: 4) {
                    if let detail {
                        HStack(spacing: 6) {
                            Text(String(localized: "Frozen at \(Self.timestampLabel(detail.createdAt))"))
                                .font(.system(size: 10.5, weight: .medium))
                            Text(String(detail.contentSHA256.prefix(12)))
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundStyle(.tertiary)
                        }
                        ScrollView {
                            Text(detail.markdown)
                                .font(.system(size: 10, design: .monospaced))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(8)
                        }
                        .background(RoundedRectangle(cornerRadius: 6)
                            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.4)))
                        .accessibilityIdentifier("promotion.reports.detail")
                    } else {
                        Text(String(localized: "Select a frozen snapshot to read its immutable Markdown."))
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .padding(16)
        .frame(width: 860, height: 560)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("promotion.reports.sheet")
        .task { reload() }
        .sheet(isPresented: $showPackVerify) {
            if let packVerifyReport {
                PromotionReportPackVerifySheet(fileName: packVerifyName, report: packVerifyReport)
            }
        }
    }

    private func reload(select id: UUID? = nil) {
        let result = PromotionReportArchiveService.listSnapshots()
        metas = result.metas
        invalidCount = result.invalid
        let target = id ?? selectedID ?? result.metas.first?.id
        if let target, result.metas.contains(where: { $0.id == target }) {
            select(target)
        } else {
            selectedID = nil
            detail = nil
        }
    }

    private func select(_ id: UUID) {
        switch PromotionReportArchiveService.loadSnapshot(id: id) {
        case .success(let snapshot):
            selectedID = id
            detail = snapshot
        case .failure(let error):
            selectedID = nil
            detail = nil
            message = error.message
        }
    }

    private func freeze() {
        guard !busy else { return }
        busy = true
        let result = PromotionReportArchiveService.freeze(periodDays: periodDays)
        busy = false
        if result["ok"] as? Bool == true {
            let snapshot = result["snapshot"] as? [String: Any]
            let id = (snapshot?["id"] as? String).flatMap(UUID.init(uuidString:))
            message = String(localized: "Report snapshot frozen")
            reload(select: id)
        } else {
            message = (result["message"] as? String) ?? (result["error"] as? String)
                ?? String(localized: "Could not freeze report")
        }
    }

    private func exportPack() {
        guard let detail, !busy else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = String(localized: "Export Here")
        guard panel.runModal() == .OK, let directory = panel.url else { return }
        busy = true
        let result = PromotionReportArchiveService.export(
            id: detail.id.uuidString, directory: directory.path)
        busy = false
        if result["ok"] as? Bool == true {
            let path = result["folderPath"] as? String ?? directory.path
            message = String(localized: "Exported pack to \(path)")
        } else {
            message = (result["message"] as? String) ?? (result["error"] as? String)
                ?? String(localized: "Could not export report pack")
        }
    }

    private func verifyPack() {
        guard !busy else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = String(localized: "Choose Pack Folder")
        guard panel.runModal() == .OK, let directory = panel.url else { return }
        busy = true
        let report = PromotionReportPackVerifyService.verifyReport(directory: directory.path)
        busy = false
        packVerifyName = directory.lastPathComponent
        packVerifyReport = report
        showPackVerify = true
    }

    private func deleteSelected() {
        guard let detail, !busy else { return }
        busy = true
        let result = PromotionReportArchiveService.delete(id: detail.id.uuidString)
        busy = false
        if result["ok"] as? Bool == true {
            selectedID = nil
            self.detail = nil
            message = String(localized: "Report snapshot deleted")
            reload()
        } else {
            message = (result["message"] as? String) ?? (result["error"] as? String)
                ?? String(localized: "Could not delete report")
        }
    }

    private static func dateLabel(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale.current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    private static func timestampLabel(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale.current
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.string(from: date)
    }
}

/// 离屏快照夹具（`promotionreportsnapshot`）：固定冻结元数据与 Markdown 摘要。
struct PromotionReportArchiveFixtureView: View {
    let snapshot: PromotionReportArchiveCore.Snapshot
    let metas: [PromotionReportArchiveCore.Meta]

    init() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let start = now.addingTimeInterval(-7 * 86_400)
        let summary = PromotionReportArchiveCore.Summary(
            goalCount: 1, publishedInPeriod: 4, totalPublished: 12, accounts: 2,
            interactionsInPeriod: 3, experiments: 1, lessonsInPeriod: 2,
            measuredViews: 11, missingViews: 1, zeroViews: 2)
        let coverage = [
            PromotionReportArchiveCore.CoverageRow(
                field: "views", measured: 11, missing: 1, zero: 0, legacy: 0,
                unknownSource: 0, windowed: 9, sources: ["csv": 9, "manual": 2]),
            PromotionReportArchiveCore.CoverageRow(
                field: "likes", measured: 11, missing: 1, zero: 0, legacy: 1,
                unknownSource: 0, windowed: 8, sources: ["csv": 9, "manual": 2]),
            PromotionReportArchiveCore.CoverageRow(
                field: "comments", measured: 10, missing: 2, zero: 2, legacy: 1,
                unknownSource: 0, windowed: 7, sources: ["csv": 8, "manual": 2]),
        ]
        let markdown = """
        # 运营周报（12-11 ~ 12-18）

        ## 目标进度
        - [推广] 发布推广 v0.9.37 · 已发 4/6（本周 +1）

        ## 平台表现
        - 掘金 · 已发 4 · 已测 3/4 · 缺失 1 · 来源 csv/manual · 平均浏览 245

        ## 指标口径与覆盖
        - views：已测 11/12 · 缺失 1 · 0 值 0 · 来源 csv×9/manual×2 · 有窗口 9
        - likes：已测 11/12 · 缺失 1 · 0 值 0 · 来源 csv×9/manual×2 · 有窗口 8

        ## 实验
        - 标题 A/B：样本 8，同源同窗，暂无显著性结论

        ## 下周建议
        （由智能体结合以上数据与历史经验补充。）
        """
        let markdownHash = PromotionReportArchiveCore.sha256Hex(Data(markdown.utf8))
        var built = PromotionReportArchiveCore.Snapshot(
            id: UUID(uuidString: "55555555-5555-4555-8555-555555555555")!,
            schemaVersion: 1, createdAt: now, periodStart: start, periodEnd: now,
            periodDays: 7, markdown: markdown, markdownSHA256: markdownHash,
            summary: summary, coverage: coverage, contentSHA256: "")
        let probe = PromotionReportArchiveCore.makeSnapshot(
            goals: [], posts: [], accounts: [], lessons: [], interactions: [],
            experiments: [], now: now, periodDays: 7,
            id: built.id)
        if case .success(let frozen) = probe {
            // 仅用其校验过的 contentSHA 公式：夹具内容固定，不依赖用户 Store。
            built.contentSHA256 = PromotionReportArchiveCore.sha256Hex(Data(
                "fixture-\(built.id.uuidString)-\(frozen.contentSHA256)".utf8))
        }
        snapshot = built
        metas = [PromotionReportArchiveCore.meta(built)]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "doc.text.magnifyingglass")
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "Weekly Reports"))
                        .font(.headline)
                    Text(String(localized: "Frozen report · immutable Markdown · verified export pack"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(String(localized: "Frozen snapshots"))
                        .font(.system(size: 11, weight: .semibold))
                    ForEach(metas) { meta in
                        VStack(alignment: .leading, spacing: 2) {
                            Text("2026-12-11 ~ 2026-12-18")
                                .font(.system(size: 10.5, weight: .medium))
                            Text(String(localized: "Published \(meta.summary.publishedInPeriod) · Views measured \(meta.summary.measuredViews) · Missing \(meta.summary.missingViews)"))
                                .font(.system(size: 9.5))
                                .foregroundStyle(.secondary)
                        }
                        .padding(6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 6)
                            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55)))
                    }
                    Text(String(localized: "Export Pack… · Copy Markdown · Delete"))
                        .font(.system(size: 9.5))
                        .foregroundStyle(.tertiary)
                }
                .frame(width: 235, alignment: .leading)
                Divider()
                VStack(alignment: .leading, spacing: 4) {
                    Text(String(localized: "Frozen at 2026-12-18 10:00 · \(String(snapshot.contentSHA256.prefix(12)))"))
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                    ScrollView {
                        Text(snapshot.markdown)
                            .font(.system(size: 10, design: .monospaced))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("promotion.reports.fixture")
    }
}
