import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// 定时任务管理页（Agent 窗口侧栏"任务"目的地，2026-10-10）。
/// 数据与管理 API 全部来自 `AgentScheduler`（与设置页 ScheduledTasksSection
/// 同源）：开关、目标窗口、立即执行、删除。任务的创建走 Agent 的
/// scheduleTask 工具（或设置页提示的口令），这里不重复造创建表单。
struct AgentTasksView: View {
    private static let weekdayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "E"
        return f
    }()
    /// 应用强调色（见 AppAccent.swift：Color.accentColor 不可用）。
    @Environment(\.appAccent) private var appAccent: Color
    @Environment(\.hidesAgentPageHeader) private var hidesPageHeader
    @ObservedObject private var store = AgentScheduler.shared
    @ObservedObject private var batchStore = BatchMediaExportStore.shared
    /// 费用估算用（v0.9.1 件 2）：nil = 不显示费用，只显示 token。
    var preference: AgentPreferenceStore? = nil
    var onBack: () -> Void

    @State private var isCreating = false
    @State private var showAutomationPack = false
    @State private var showTriggerLog = false
    @State private var showTimeZoneBatch = false
    @State private var showDSTReport = false
    /// 导入结果提示（v0.8.20）。
    @State private var importNote: String?

    var body: some View {
        VStack(spacing: 0) {
            if !hidesPageHeader { header }
            if store.tasks.isEmpty {
                emptyState
            } else {
                ScrollView {
                    VStack(spacing: 10) {
                        weekCalendarSection
                        nextRunsSection
                        runTimeline
                        ForEach(store.tasks) { task in
                            AgentTaskCard(task: task, preference: preference)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                }
            }
            crewReportTemplateSection
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .sheet(isPresented: $isCreating) {
            AgentTaskEditorSheet()
        }
        .sheet(isPresented: $showTriggerLog) {
            TriggerDecisionLogSheet()
        }
        .sheet(isPresented: $showAutomationPack) {
            AutomationPackSheet()
        }
        .sheet(isPresented: $showTimeZoneBatch) {
            ScheduleTimeZoneBatchSheet()
        }
        .sheet(isPresented: $showDSTReport) {
            ScheduleDSTReportSheet()
        }
        .toolbar {
            if hidesPageHeader {
                SwiftUI.ToolbarItem(placement: .automatic) {
                    HStack(spacing: 6) {
                        Text("\(store.tasks.count)")
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.secondary)
                        Text(store.tasks.isEmpty
                             ? String(localized: "Scheduled prompts and event triggers")
                             : String(format: String(localized: "%lld enabled · %lld total"),
                                      Int64(store.tasks.filter(\.isEnabled).count),
                                      Int64(store.tasks.count)))
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                    .padding(.horizontal, 8)
                    .fixedSize()
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    Button {
                        showDSTReport = true
                    } label: {
                        Label(String(localized: "DST Report…"), systemImage: "clock.badge.exclamationmark")
                    }
                    .help(String(localized: "DST Report…"))
                    .accessibilityIdentifier("tasks.dstReport")
                    Button {
                        showTriggerLog = true
                    } label: {
                        Label("Trigger Log…", systemImage: "list.bullet.clipboard")
                    }
                    .help(String(localized: "Trigger Log…"))
                    .accessibilityIdentifier("tasks.triggerLog.open")
                    Menu {
                        Button(String(localized: "Export Tasks…")) { exportTasksJSON() }
                        Button(String(localized: "Import Tasks…")) { importTasksJSON() }
                        Divider()
                        Button(String(localized: "Automation Pack…")) { showAutomationPack = true }
                        Divider()
                        Button(String(localized: "Time Zones & Offsets…")) { showTimeZoneBatch = true }
                    } label: {
                        Label("Share", systemImage: "square.and.arrow.up.on.square")
                    }
                    .help(String(localized: "Share task configs as JSON"))
                    Button {
                        isCreating = true
                    } label: {
                        Label(String(localized: "New Task"), systemImage: "plus")
                    }
                    .accessibilityIdentifier("tasks.new")
                }
            }
        }
    }

    /// 值守周视图（v0.8.83 批 4）：7 天网格里同时看任务运行点与批量/下载
    /// 时段窗口；拥挤日与真实重叠（建议错峰）都标出来，只读不改调度。
    private var weekCalendarSection: some View {
        let week = SurveillanceWeek.build(
            from: Date(),
            days: 7,
            tasks: store.tasks.filter(\.isEnabled).map {
                SurveillanceWeek.TaskInput(name: $0.name,
                                           rule: Self.scheduleRule($0.recurrence))
            },
            windows: weekWindowInputs)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: "calendar.badge.clock")
                    .font(.system(size: 10))
                    .foregroundStyle(appAccent)
                Text(String(localized: "Next 7 days"))
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if !week.conflicts.isEmpty {
                    Text(String(localized: "\(week.conflicts.count) overlap(s)"))
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(.orange)
                }
            }
            ScrollView(.horizontal, showsIndicators: true) {
                HStack(alignment: .top, spacing: 6) {
                    ForEach(week.days) { day in
                        weekDayCard(day)
                    }
                }
            }
            if !week.conflicts.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(week.conflicts.prefix(5)) { conflict in
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 8))
                                .foregroundStyle(.orange)
                            Text(String(localized: "\(Self.weekdayFormatter.string(from: conflict.day)) · \(conflict.first) × \(conflict.second) · \(conflict.overlapMinutes) min — consider staggering"))
                                .font(.system(size: 9.5))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.48)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5))
    }

    private func weekDayCard(_ day: SurveillanceWeek.Day) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text(Self.weekdayFormatter.string(from: day.date))
                    .font(.system(size: 9.5, weight: .semibold))
                Text(Self.dayFormatter.string(from: day.date))
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                if day.isCrowded {
                    Image(systemName: "person.3.fill")
                        .font(.system(size: 8))
                        .foregroundStyle(.orange)
                        .help(String(localized: "Crowded day — many runs and windows overlap"))
                }
            }
            if day.entries.isEmpty {
                Text(verbatim: "—")
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
            } else {
                ForEach(day.entries.prefix(5)) { entry in
                    HStack(spacing: 4) {
                        Circle()
                            .fill(weekTint(entry.kind))
                            .frame(width: 4, height: 4)
                        Text(entry.label)
                            .font(.system(size: 8.5))
                            .lineLimit(1)
                        Spacer(minLength: 2)
                        if entry.kind == .task {
                            Text(Self.clockFormatter.string(from: entry.start))
                                .font(.system(size: 8, design: .monospaced))
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
                if day.entries.count > 5 {
                    Text(String(localized: "+\(day.entries.count - 5) more"))
                        .font(.system(size: 8.5))
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .frame(width: 96, alignment: .leading)
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 6)
            .fill(day.hasConflict
                  ? AnyShapeStyle(Color.orange.opacity(0.08))
                  : AnyShapeStyle(Color(nsColor: .windowBackgroundColor).opacity(0.5))))
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(day.hasConflict ? Color.orange.opacity(0.35) : Color.secondary.opacity(0.12),
                        lineWidth: 0.5))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(dayAccessibilityLabel(day)))
    }

    private func dayAccessibilityLabel(_ day: SurveillanceWeek.Day) -> String {
        var parts = [
            Self.weekdayFormatter.string(from: day.date),
            Self.dayFormatter.string(from: day.date),
            String(localized: "\(day.entries.count) item(s)")
        ]
        if day.isCrowded { parts.append(String(localized: "crowded")) }
        if day.hasConflict { parts.append(String(localized: "overlapping windows")) }
        for entry in day.entries.prefix(5) {
            parts.append("\(entry.label) \(Self.clockFormatter.string(from: entry.start))")
        }
        return parts.joined(separator: " · ")
    }

    private func weekTint(_ kind: SurveillanceWeek.Kind) -> Color {
        switch kind {
        case .task: appAccent
        case .batch: .orange
        case .downloads: .blue
        }
    }

    private var weekWindowInputs: [SurveillanceWeek.WindowInput] {
        var inputs = batchStore.batches.compactMap { batch -> SurveillanceWeek.WindowInput? in
            guard let window = batch.window else { return nil }
            return .init(label: "Batch · \(batch.folderName)", kind: .batch, window: window)
        }
        if let download = DownloadStore.live?.downloadWindow {
            inputs.append(.init(label: String(localized: "Downloads"),
                                kind: .downloads, window: download))
        }
        return inputs
    }

    private static func scheduleRule(
        _ recurrence: AgentScheduler.ScheduledTask.Recurrence
    ) -> ScheduleDue.Rule {
        switch recurrence {
        case .everyMinutes(let minutes): .everyMinutes(minutes)
        case .daily(let hour, let minute): .daily(hour: hour, minute: minute)
        case .weekly(let weekday, let hour, let minute):
            .weekly(weekday: weekday, hour: hour, minute: minute)
        case .monthly(let day, let hour, let minute):
            .monthly(day: day, hour: hour, minute: minute)
        case .once(let at):
            .once(at: at)
        }
    }

    private static let clockFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "d"
        return formatter
    }()

    /// 下一次运行（v0.8.82 批 2）：任务日历的紧凑版——最近 3 次。
    private var nextRunsSection: some View {
        let rows = store.tasks
            .filter(\.isEnabled)
            .map { ($0, store.upcomingRuns(for: $0, count: 3)) }
            .filter { !$0.1.isEmpty }
            .sorted { ($0.1.first ?? .distantFuture) < ($1.1.first ?? .distantFuture) }
        return Group {
            if !rows.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 5) {
                        Image(systemName: "calendar")
                            .font(.system(size: 10))
                            .foregroundStyle(appAccent)
                        Text(String(localized: "Next runs"))
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    ForEach(Array(rows.prefix(5).enumerated()), id: \.offset) { _, row in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(row.0.name)
                                .font(.system(size: 11, weight: .medium))
                                .lineLimit(1)
                            Spacer(minLength: 6)
                            VStack(alignment: .trailing, spacing: 1) {
                                ForEach(Array(row.1.enumerated()), id: \.offset) { _, date in
                                    Text(Self.nextRunFormatter.string(from: date))
                                        .font(.system(size: 9.5, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor).opacity(0.48)))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5))
            }
        }
    }

    private static let nextRunFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "E HH:mm"
        return f
    }()

    // MARK: - 运行时间线（v0.8.18 基础件 8）+ crew 报告模板（基础件 6）

    /// 最近 7 天运行分布：手工条形（成功/失败双色），RunRecord 已有数据。
    private var runTimeline: some View {
        let calendar = Calendar.current
        let days = (0..<7).reversed().map { offset -> (label: String, ok: Int, fail: Int) in
            let day = calendar.date(byAdding: .day, value: -offset, to: Date()) ?? Date()
            let dayRuns = store.runs.filter { calendar.isDate($0.firedAt, inSameDayAs: day) }
            let label = Self.weekdayFormatter.string(from: day)
            // 口径对齐 store（AgentScheduler 348 行）：success==false 或
            // status failed/missed 都算失败。
            return (label,
                    dayRuns.filter { $0.success == true }.count,
                    dayRuns.filter { $0.success == false || $0.status == "failed" || $0.status == "missed" }.count)
        }
        let peak = max(1, days.map { max($0.ok, $0.fail) }.max() ?? 1)
        return HStack(alignment: .bottom, spacing: 10) {
            ForEach(days, id: \.label) { day in
                VStack(spacing: 2) {
                    HStack(alignment: .bottom, spacing: 2) {
                        if day.ok > 0 {
                            RoundedRectangle(cornerRadius: 2)
                                .fill(appAccent.opacity(0.75))
                                .frame(width: 8, height: CGFloat(day.ok) / CGFloat(peak) * 34 + 3)
                        }
                        if day.fail > 0 {
                            RoundedRectangle(cornerRadius: 2)
                                .fill(Color.red.opacity(0.6))
                                .frame(width: 8, height: CGFloat(day.fail) / CGFloat(peak) * 34 + 3)
                        }
                        if day.ok == 0 && day.fail == 0 {
                            RoundedRectangle(cornerRadius: 2)
                                .fill(Color.secondary.opacity(0.12))
                                .frame(width: 8, height: 3)
                        }
                    }
                    .frame(height: 37, alignment: .bottom)
                    Text(day.label)
                        .font(.system(size: 8.5))
                        .foregroundStyle(.tertiary)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(String(localized: "Last 7 days"))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                HStack(spacing: 4) {
                    Circle().fill(appAccent.opacity(0.75)).frame(width: 5, height: 5)
                    Text(String(localized: "ok"))
                    Circle().fill(Color.red.opacity(0.6)).frame(width: 5, height: 5)
                    Text(String(localized: "failed"))
                }
                .font(.system(size: 8.5))
                .foregroundStyle(.tertiary)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.48)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5))
    }

    /// crew 报告模板编辑（v0.8.18 基础件 6）：占位符
    /// {{objective}}/{{done}}/{{failed}}/{{duration}}/{{usage}}/{{tasks}}；
    /// 空 = 内置结构。
    @State private var reportTemplateDraft = ""
    @State private var showReportTemplateEditor = false

    private var crewReportTemplateSection: some View {
        Button {
            reportTemplateDraft = AppPrefs.defaults.string(forKey: "crew.reportTemplate") ?? ""
            showReportTemplateEditor = true
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "doc.plaintext")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Text("Crew Report Template…")
                    .font(.system(size: 11.5))
                Spacer()
                if AppPrefs.defaults.string(forKey: "crew.reportTemplate")?.isEmpty == false {
                    Text(String(localized: "customized"))
                        .font(.system(size: 9.5))
                        .foregroundStyle(appAccent)
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $showReportTemplateEditor) {
            crewTemplateEditor
        }
    }

    private var crewTemplateEditor: some View {
        DesireSheetScaffold(
            icon: "doc.plaintext",
            title: String(localized: "Crew Report Template"),
            subtitle: String(localized: "Placeholders: {{objective}} {{done}} {{failed}} {{duration}} {{usage}} and {{tasks}} (per-task sections). Empty = built-in structure."),
            width: 520,
            height: 360,
            actions: {},
            content: {
                TextEditor(text: $reportTemplateDraft)
                    .font(.system(size: 11, design: .monospaced))
                    .padding(6)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color(nsColor: .textBackgroundColor))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5)
                    )
                    .frame(minHeight: 170)
            },
            footer: {
                HStack(spacing: 8) {
                    Button(String(localized: "Reset to Built-in")) {
                        AppPrefs.defaults.removeObject(forKey: "crew.reportTemplate")
                        reportTemplateDraft = ""
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    Spacer()
                    Button(String(localized: "Cancel")) { showReportTemplateEditor = false }
                        .keyboardShortcut(.cancelAction)
                    Button(String(localized: "Save")) {
                        let trimmed = reportTemplateDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                        if trimmed.isEmpty {
                            AppPrefs.defaults.removeObject(forKey: "crew.reportTemplate")
                        } else {
                            AppPrefs.defaults.set(trimmed, forKey: "crew.reportTemplate")
                        }
                        showReportTemplateEditor = false
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                }
            })
    }

    /// 导出/导入任务配置（v0.8.20 替人干活 18）。
    private func exportTasksJSON() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "desire-tasks.json"
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try? store.exportJSON().write(to: url, atomically: true, encoding: .utf8)
    }

    private func importTasksJSON() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url,
              let text = try? String(contentsOf: url, encoding: .utf8) else { return }
        // v0.9.53 W-25：desire-tasks/2（含时区/触发/Context Pack/重试/内置/模板）与 legacy v1。
        switch store.importPortable(text) {
        case .failure(let failure):
            importNote = failure.message
        case .success(let receipt):
            let skipped = receipt.skipped
            let conflicts = skipped.filter { $0.reason == "name-conflict" }.count
            let warnings = receipt.warnings.count
            var note: String
            if receipt.added > 0 {
                note = String(localized: "Imported \(receipt.added) task(s)\(conflicts == 0 ? "" : ", skipped \(conflicts) name conflict(s)")")
            } else {
                note = String(localized: "Nothing imported\(conflicts == 0 ? "" : " — \(conflicts) name conflict(s)")")
            }
            if skipped.count > conflicts {
                note += " · " + String(format: String(localized: "%lld row(s) skipped"), Int64(skipped.count))
            }
            if warnings > 0 {
                note += " · " + String(format: String(localized: "%lld warning(s)"), Int64(warnings))
            }
            importNote = note
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            HoverIcon(systemName: "chevron.left", action: onBack, help: "Back")
                .accessibilityIdentifier("tasks.back")
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(appAccent.opacity(0.13))
                Image(systemName: "clock.badge.checkmark")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(appAccent)
            }
            .frame(width: 36, height: 36)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 7) {
                    Text(String(localized: "Tasks"))
                        .font(.system(size: 16, weight: .semibold))
                    Text("\(store.tasks.count)")
                        .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.primary.opacity(0.07)))
                }
                Text(store.tasks.isEmpty
                     ? String(localized: "Scheduled prompts and event triggers")
                     : String(format: String(localized: "%lld enabled · %lld total"),
                              Int64(store.tasks.filter(\.isEnabled).count),
                              Int64(store.tasks.count)))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 12)
            HStack(spacing: 4) {
                HoverIcon(systemName: "clock.badge.exclamationmark",
                          action: { showDSTReport = true },
                          help: String(localized: "DST Report…"))
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("tasks.dstReport")
                HoverIcon(systemName: "list.bullet.clipboard",
                          action: { showTriggerLog = true },
                          help: String(localized: "Trigger Log…"))
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("tasks.triggerLog.open")
                HoverMenu(systemName: "square.and.arrow.up.on.square",
                          help: String(localized: "Share task configs as JSON")) {
                    Button(String(localized: "Export Tasks…")) { exportTasksJSON() }
                    Button(String(localized: "Import Tasks…")) { importTasksJSON() }
                    Divider()
                    Button(String(localized: "Automation Pack…")) { showAutomationPack = true }
                    Divider()
                    Button(String(localized: "Time Zones & Offsets…")) { showTimeZoneBatch = true }
                    Button(String(localized: "DST Report…")) { showDSTReport = true }
                }
                Divider().frame(height: 16).opacity(0.35).padding(.horizontal, 2)
                Button {
                    isCreating = true
                } label: {
                    Label(String(localized: "New Task"), systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .accessibilityIdentifier("tasks.new")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .overlay(alignment: .bottom) {
            Divider().opacity(0.5)
        }
    }

    private var emptyState: some View {
        DesireSheetEmptyState(
            symbol: "clock.badge.checkmark",
            title: String(localized: "No scheduled tasks yet."),
            message: String(localized: "Prompts that re-run automatically while the app is open. Ask the agent to create one, e.g. 「每天 9 点总结我的待办」."),
            actionTitle: String(localized: "New Task"),
            action: { isCreating = true })
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// 新建任务表单（任务页头部 + 号）：名称 + 提示词 + 周期两档
/// （每 N 分钟 / 每天 HH:MM）。目标窗口创建后按卡片上的选择器改
/// （默认跟随最新窗口）。与 AgentScheduler.add 同一条写入路径。
struct AgentTaskEditorSheet: View {
    /// 应用强调色（见 AppAccent.swift：Color.accentColor 不可用）。
    @Environment(\.appAccent) private var appAccent: Color
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = AgentScheduler.shared

    @State private var name = ""
    @State private var prompt = ""
    /// 节奏（v0.9.23 ④-1）：minutes / daily / monthly / once。
    @State private var scheduleKind = "minutes"
    @State private var minutesText = "30"
    @State private var hourText = "9"
    @State private var minuteText = "0"
    @State private var dayText = "1"
    @State private var onceDate = Date().addingTimeInterval(3600)
    /// 多前驱依赖（v0.9.23 ④-2）：勾选的已存在任务名。
    @State private var selectedDeps: Set<String> = []
    @State private var failureText: String?
    /// 夜间窗口（v0.8.19）：免打扰时段顺延到窗口结束。
    @State private var deferQuiet = false
    /// 事件触发（v0.9.19 ④-1 / v0.9.20 ④-1）："" = 仅按时间；否则 folder/deeplink/feed。
    @State private var triggerKind = ""
    @State private var triggerValue = ""
    /// 订阅关键词与匹配模式（v0.9.21 ④-2，只在 feed 触发器下显示）。
    @State private var triggerKeywords = ""
    @State private var triggerKeywordMode = "any"
    /// 触发条件（v0.9.26 ④-1）：排除词（feed）与 AND 条件（feed/webhook）。
    @State private var triggerExcludeKeywords = ""
    @State private var triggerConditions: [TaskTriggerCondition] = []
    /// Webhook HMAC 签名（v0.9.27 ④-1）：勾选后要求 X-Desire-Signature-256；
    /// 密钥留空表示保存时自动生成。
    @State private var triggerRequireSignature = false
    @State private var triggerRequireTimestamp = false
    @State private var triggerSigningSecret = ""
    /// 任务时区（IANA；空 = 本机）。
    @State private var taskTimeZone = ""
    /// 编辑模式（v0.9.52 W-24）：nil = 新建；非 nil = 原地编辑该任务。
    private let editing: AgentScheduler.ScheduledTask?
    @State private var isEnabled = true
    @State private var weekdayText = "1"
    @State private var chainTo = ""
    @State private var selectedPacks: Set<UUID> = []
    @State private var retryLimitText = ""
    @State private var dailyBudgetText = ""

    init(initialTriggerKind: String = "", initialRequireSignature: Bool = false,
         initialSigningSecret: String = "", initialRequireTimestamp: Bool = false,
         editing: AgentScheduler.ScheduledTask? = nil) {
        self.editing = editing
        _triggerKind = State(initialValue: initialTriggerKind)
        _triggerRequireSignature = State(initialValue: initialRequireSignature)
        _triggerSigningSecret = State(initialValue: initialSigningSecret)
        _triggerRequireTimestamp = State(initialValue: initialRequireTimestamp)
        if let edit = editing {
            _name = State(initialValue: edit.name)
            _prompt = State(initialValue: edit.prompt)
            _isEnabled = State(initialValue: edit.isEnabled)
            _deferQuiet = State(initialValue: edit.deferInQuietHours == true)
            _taskTimeZone = State(initialValue: edit.timeZone ?? "")
            _selectedDeps = State(initialValue: Set(edit.dependsOn ?? []))
            _chainTo = State(initialValue: edit.chainTo ?? "")
            _selectedPacks = State(initialValue: Set(edit.contextPackIDs ?? []))
            _retryLimitText = State(initialValue: edit.retryLimit.map(String.init) ?? "")
            _dailyBudgetText = State(initialValue: edit.dailyTokenBudget.map(String.init) ?? "")
            switch edit.recurrence {
            case .everyMinutes(let m):
                _scheduleKind = State(initialValue: "minutes")
                _minutesText = State(initialValue: String(m))
            case .daily(let h, let mi):
                _scheduleKind = State(initialValue: "daily")
                _hourText = State(initialValue: String(h))
                _minuteText = State(initialValue: String(mi))
            case .weekly(let wd, let h, let mi):
                _scheduleKind = State(initialValue: "weekly")
                _weekdayText = State(initialValue: String(wd))
                _hourText = State(initialValue: String(h))
                _minuteText = State(initialValue: String(mi))
            case .monthly(let d, let h, let mi):
                _scheduleKind = State(initialValue: "monthly")
                _dayText = State(initialValue: String(d))
                _hourText = State(initialValue: String(h))
                _minuteText = State(initialValue: String(mi))
            case .once(let at):
                _scheduleKind = State(initialValue: "once")
                _onceDate = State(initialValue: at)
            }
            if let trigger = edit.trigger {
                _triggerKind = State(initialValue: trigger.kind.rawValue)
                _triggerValue = State(initialValue: trigger.value)
                _triggerKeywords = State(initialValue: (trigger.keywords ?? []).joined(separator: ", "))
                _triggerKeywordMode = State(initialValue: trigger.keywordMode ?? "any")
                _triggerExcludeKeywords = State(initialValue: (trigger.excludeKeywords ?? []).joined(separator: ", "))
                _triggerConditions = State(initialValue: trigger.conditions ?? [])
                _triggerRequireSignature = State(initialValue: trigger.signingSecret?.isEmpty == false)
                _triggerRequireTimestamp = State(initialValue: trigger.requireTimestamp == true)
            }
        }
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "clock.badge.checkmark",
            title: editing == nil ? String(localized: "New Task") : String(localized: "Edit Task"),
            subtitle: editing == nil
                ? String(localized: "Run a prompt or event trigger on a schedule")
                : String(localized: "Changes apply in place and keep runs, chains and secrets"),
            width: 540,
            height: 700,
            actions: {},
            content: {
                DesireSectionCard {
                    VStack(alignment: .leading, spacing: 12) {
                Text("Name")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                TextField(String(localized: "Name"), text: $name)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12))

                Text("Prompt")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                TextEditor(text: $prompt)
                    .font(.system(size: 12))
                    .frame(height: 84)
                    .padding(4)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color(nsColor: .textBackgroundColor)))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .stroke(Color(nsColor: .separatorColor), lineWidth: 0.5)
                    )

                Text("Event trigger")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                Picker(String(localized: "Event trigger"), selection: $triggerKind) {
                    Text("None").tag("")
                    Text("Folder").tag("folder")
                    Text("Deep link").tag("deeplink")
                    Text("Feed").tag("feed")
                    Text("Webhook").tag("webhook")
                }
                .labelsHidden()
                if !triggerKind.isEmpty, triggerKind != "webhook" {
                    TextField(String(localized: "Path / trigger name / feed URL"),
                              text: $triggerValue)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12))
                }
                if triggerKind == "webhook" {
                    Text(String(localized: "Listens on 127.0.0.1 with a per-task secret URL (shown on the task card). POST any body to trigger; up to 16KB becomes untrusted context."))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    Toggle(String(localized: "Require HMAC signature"), isOn: $triggerRequireSignature)
                        .font(.system(size: 11))
                        .accessibilityIdentifier("task.trigger.signing")
                    if triggerRequireSignature {
                        HStack(spacing: 6) {
                            TextField(String(localized: "Signing secret (32–128 hex, empty = generate)"),
                                      text: $triggerSigningSecret)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11, design: .monospaced))
                                .accessibilityIdentifier("task.trigger.signingSecret")
                            Button(String(localized: "Generate")) {
                                triggerSigningSecret = WebhookSignatureCore.newSecret()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .accessibilityIdentifier("task.trigger.generateSecret")
                            Button {
                                guard !triggerSigningSecret.isEmpty else { return }
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(triggerSigningSecret, forType: .string)
                            } label: {
                                Image(systemName: "doc.on.doc")
                                    .font(.system(size: 10.5))
                            }
                            .buttonStyle(.plain)
                            .disabled(triggerSigningSecret.isEmpty)
                            .help(String(localized: "Copy signing secret"))
                            .accessibilityIdentifier("task.trigger.copySecret")
                        }
                        Toggle(String(localized: "Require timestamp (anti-replay)"), isOn: $triggerRequireTimestamp)
                            .font(.system(size: 11))
                            .accessibilityIdentifier("task.trigger.requireTimestamp")
                        Text(triggerRequireTimestamp
                             ? String(localized: "Sender sends X-Desire-Timestamp (Unix seconds, ±5 min) and signs \"<timestamp>.<body>\" with HMAC-SHA256 in X-Desire-Signature-256: sha256=<hex>. Replays within 10 min are rejected.")
                             : String(localized: "Sender signs the raw body with HMAC-SHA256 and sends X-Desire-Signature-256: sha256=<hex>."))
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                }
                if triggerKind == "feed" {
                    TextField(String(localized: "Keywords (comma separated, empty = every article)"),
                              text: $triggerKeywords)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12))
                    Picker(String(localized: "Keyword match"), selection: $triggerKeywordMode) {
                        Text(String(localized: "Any")).tag("any")
                        Text(String(localized: "All")).tag("all")
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    TextField(String(localized: "Exclude keywords (comma separated)"),
                              text: $triggerExcludeKeywords)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12))
                        .accessibilityIdentifier("task.trigger.exclude")
                }
                if triggerKind == "feed" || triggerKind == "webhook" {
                    conditionsEditor
                }
                TextField(String(localized: "Time zone (IANA, empty = this Mac)"),
                          text: $taskTimeZone)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12))

                if !store.tasks.isEmpty {
                    Text("Depends on")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    Menu {
                        ForEach(store.tasks.map(\.name), id: \.self) { candidate in
                            Toggle(candidate, isOn: Binding(
                                get: { selectedDeps.contains(candidate) },
                                set: { isOn in
                                    if isOn { selectedDeps.insert(candidate) }
                                    else { selectedDeps.remove(candidate) }
                                }))
                        }
                    } label: {
                        Text(selectedDeps.isEmpty
                             ? String(localized: "None")
                             : selectedDeps.sorted().joined(separator: ", "))
                            .font(.system(size: 12))
                    }
                    .help(String(localized: "Fires only after every dependency succeeded in this cycle"))
                }

                Picker(String(localized: "Interval"), selection: $scheduleKind) {
                    Text("Minutes").tag("minutes")
                    Text("Daily").tag("daily")
                    Text("Weekly").tag("weekly")
                    Text("Monthly").tag("monthly")
                    Text("Once").tag("once")
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                if scheduleKind == "daily" || scheduleKind == "monthly" || scheduleKind == "weekly" {
                    HStack(spacing: 8) {
                        if scheduleKind == "weekly" {
                            TextField("1", text: $weekdayText)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 12))
                                .frame(width: 44)
                            Text(String(localized: "weekday (1=Sun…7=Sat)"))
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        if scheduleKind == "monthly" {
                            TextField("1", text: $dayText)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 12))
                                .frame(width: 44)
                            Text("day")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        TextField("9", text: $hourText)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12))
                            .frame(width: 56)
                        Text("hour")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        TextField("0", text: $minuteText)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12))
                            .frame(width: 56)
                        Text("minute")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                } else if scheduleKind == "once" {
                    HStack(spacing: 8) {
                        DatePicker(selection: $onceDate,
                                   displayedComponents: [.date, .hourAndMinute]) {
                            Text("Run at")
                        }
                        .labelsHidden()
                        Spacer()
                    }
                } else {
                    HStack(spacing: 8) {
                        TextField("30", text: $minutesText)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12))
                            .frame(width: 72)
                        Text("Minutes")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                }

                Toggle(String(localized: "Enabled"), isOn: $isEnabled)
                    .font(.system(size: 11))
                    .accessibilityIdentifier("task.editor.enabled")
                if !store.tasks.isEmpty {
                    HStack(spacing: 8) {
                        Text(String(localized: "Chain to"))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Picker(String(localized: "Chain to"), selection: $chainTo) {
                            Text(String(localized: "None")).tag("")
                            ForEach(store.tasks.filter { $0.id != editing?.id && $0.name != name }, id: \.name) { candidate in
                                Text(candidate.name).tag(candidate.name)
                            }
                        }
                        .labelsHidden()
                        .controlSize(.small)
                        .accessibilityIdentifier("task.editor.chainTo")
                    }
                }
                if !ContextPackStore.shared.packs.isEmpty {
                    Menu {
                        ForEach(ContextPackStore.shared.packs) { pack in
                            Toggle(pack.name, isOn: Binding(
                                get: { selectedPacks.contains(pack.id) },
                                set: { on in
                                    if on { selectedPacks.insert(pack.id) }
                                    else { selectedPacks.remove(pack.id) }
                                }))
                        }
                    } label: {
                        Text(selectedPacks.isEmpty
                             ? String(localized: "Context packs: None")
                             : String(localized: "Context packs: \(selectedPacks.count) selected"))
                            .font(.system(size: 12))
                    }
                    .accessibilityIdentifier("task.editor.packs")
                }
                HStack(spacing: 8) {
                    TextField(String(localized: "Retry limit (empty = auto)"), text: $retryLimitText)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11))
                        .frame(width: 130)
                        .accessibilityIdentifier("task.editor.retry")
                    TextField(String(localized: "Daily tokens (empty = unlimited)"), text: $dailyBudgetText)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11))
                        .frame(width: 170)
                        .accessibilityIdentifier("task.editor.budget")
                }
Toggle(String(localized: "Defer runs inside quiet hours"), isOn: $deferQuiet)
                .font(.system(size: 11))
                    if let failureText {
                        DesireSheetNotice(kind: .error, message: failureText)
                    }
                    }
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Spacer()
                    Button(String(localized: "Cancel")) { dismiss() }
                        .keyboardShortcut(.cancelAction)
                    Button(String(localized: "Save")) { save() }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                        .disabled(!canSave)
                        .accessibilityIdentifier("task.editor.save")
                }
            })
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var conditionsEditor: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(String(localized: "Conditions (all must match)"))
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
            if triggerConditions.isEmpty {
                Text(String(localized: "No conditions — every matching event fires."))
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
            }
            ForEach(Array(triggerConditions.enumerated()), id: \.offset) { index, rule in
                HStack(spacing: 4) {
                    TextField(String(localized: "path"), text: conditionStringBinding(index, \.path))
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11))
                        .frame(width: 110)
                    Picker("", selection: conditionOpBinding(index)) {
                        ForEach(TaskConditionCore.Op.allCases, id: \.rawValue) { op in
                            Text(op.rawValue).tag(op.rawValue)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 96)
                    .accessibilityIdentifier("task.condition.op.\(index)")
                    if rule.op != "exists" && rule.op != "notExists" {
                        TextField(String(localized: "value"), text: conditionValueBinding(index))
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11))
                    }
                    Toggle("Aa", isOn: conditionCaseBinding(index))
                        .toggleStyle(.checkbox)
                        .controlSize(.mini)
                        .help(String(localized: "Case sensitive"))
                    Button {
                        triggerConditions.remove(at: index)
                    } label: { Image(systemName: "trash") }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                }
                .accessibilityIdentifier("task.condition.row.\(index)")
            }
            if triggerConditions.count < TaskConditionCore.maxConditions {
                Button(String(localized: "Add Condition")) {
                    triggerConditions.append(TaskTriggerCondition(path: "", op: "equals", value: ""))
                    failureText = nil
                }
                .font(.system(size: 11))
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityIdentifier("task.condition.add")
            }
        }
    }

    private func conditionStringBinding(_ index: Int,
                                        _ keyPath: WritableKeyPath<TaskTriggerCondition, String>) -> Binding<String> {
        Binding(
            get: { triggerConditions.indices.contains(index) ? triggerConditions[index][keyPath: keyPath] : "" },
            set: { value in
                guard triggerConditions.indices.contains(index) else { return }
                triggerConditions[index][keyPath: keyPath] = value
                failureText = nil
            })
    }

    private func conditionValueBinding(_ index: Int) -> Binding<String> {
        Binding(
            get: { triggerConditions.indices.contains(index) ? (triggerConditions[index].value ?? "") : "" },
            set: { value in
                guard triggerConditions.indices.contains(index) else { return }
                triggerConditions[index].value = value
                failureText = nil
            })
    }

    private func conditionOpBinding(_ index: Int) -> Binding<String> {
        Binding(
            get: { triggerConditions.indices.contains(index) ? triggerConditions[index].op : "equals" },
            set: { value in
                guard triggerConditions.indices.contains(index) else { return }
                triggerConditions[index].op = value
                if value == "exists" || value == "notExists" {
                    triggerConditions[index].value = nil
                }
                failureText = nil
            })
    }

    private func conditionCaseBinding(_ index: Int) -> Binding<Bool> {
        Binding(
            get: { triggerConditions.indices.contains(index) ? (triggerConditions[index].caseSensitive ?? false) : false },
            set: { value in
                guard triggerConditions.indices.contains(index) else { return }
                triggerConditions[index].caseSensitive = value ? true : nil
            })
    }

    private func save() {
        let recurrence: AgentScheduler.ScheduledTask.Recurrence
        switch scheduleKind {
        case "daily", "monthly", "weekly":
            guard let hour = Int(hourText), (0...23).contains(hour),
                  let minute = Int(minuteText), (0...59).contains(minute) else {
                failureText = "0–23 / 0–59"
                return
            }
            if scheduleKind == "monthly" {
                guard let day = Int(dayText), (1...28).contains(day) else {
                    failureText = "1–28"
                    return
                }
                recurrence = .monthly(day: day, hour: hour, minute: minute)
            } else if scheduleKind == "weekly" {
                guard let weekday = Int(weekdayText), (1...7).contains(weekday) else {
                    failureText = String(localized: "Weekday must be 1–7 (1 = Sunday).")
                    return
                }
                recurrence = .weekly(weekday: weekday, hour: hour, minute: minute)
            } else {
                recurrence = .daily(hour: hour, minute: minute)
            }
        case "once":
            guard onceDate.timeIntervalSinceNow > -60 else {
                failureText = String(localized: "Pick a time in the future.")
                return
            }
            recurrence = .once(at: onceDate)
        default:
            guard let minutes = Int(minutesText), minutes >= 1 else {
                failureText = "≥ 1"
                return
            }
            recurrence = .everyMinutes(minutes)
        }
        let excludes = triggerExcludeKeywords
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let trimmedSigningSecret = triggerSigningSecret
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let existingHasSecret = editing?.trigger?.signingSecret?.isEmpty == false
        if triggerKind == "webhook", triggerRequireSignature,
           !trimmedSigningSecret.isEmpty,
           WebhookSignatureCore.normalizedSecret(trimmedSigningSecret) == nil {
            failureText = String(localized: "Signing secret must be 32–128 hex characters.")
            return
        }
        let cleanedConditions = triggerConditions.map { rule -> TaskTriggerCondition in
            var copy = rule
            copy.path = rule.path.trimmingCharacters(in: .whitespacesAndNewlines)
            let trimmedValue = (rule.value ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            copy.value = (copy.op == "exists" || copy.op == "notExists")
                ? nil : (trimmedValue.isEmpty ? nil : trimmedValue)
            return copy
        }
        if triggerKind == "feed" || triggerKind == "webhook" {
            if let failure = TaskConditionCore.validate(
                conditions: cleanedConditions.isEmpty ? nil : cleanedConditions,
                exclude: triggerKind == "feed" && !excludes.isEmpty ? excludes : nil) {
                failureText = failure.rawValue
                return
            }
        }
        let trigger: AgentScheduler.ScheduledTask.TaskTrigger? = {
            let kind: AgentScheduler.ScheduledTask.TaskTrigger.Kind?
            switch triggerKind {
            case "folder": kind = .folder
            case "deeplink": kind = .deeplink
            case "feed": kind = .feed
            case "webhook": kind = .webhook
            default: return nil
            }
            guard let kind else { return nil }
            let value = triggerValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if kind != .webhook, value.isEmpty { return nil }
            var step = AgentScheduler.ScheduledTask.TaskTrigger(kind: kind, value: value)
            if kind == .webhook {
                let sameWebhook = editing?.trigger?.kind == .webhook
                if sameWebhook, let token = editing?.trigger?.token, !token.isEmpty {
                    step.token = token
                } else {
                    step.token = WebhookTriggerCore.newToken()
                }
                if triggerRequireSignature {
                    if !trimmedSigningSecret.isEmpty,
                       let normalized = WebhookSignatureCore.normalizedSecret(trimmedSigningSecret) {
                        step.signingSecret = normalized
                    } else if sameWebhook, let existing = editing?.trigger?.signingSecret,
                              !existing.isEmpty {
                        step.signingSecret = existing
                    } else {
                        step.signingSecret = WebhookSignatureCore.newSecret()
                    }
                    if triggerRequireTimestamp { step.requireTimestamp = true }
                }
            }
            if kind == .feed {
                let keywords = triggerKeywords
                    .split(separator: ",")
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                step.keywords = keywords.isEmpty ? nil : keywords
                step.keywordMode = triggerKeywordMode
                step.excludeKeywords = excludes.isEmpty ? nil : excludes
            }
            if kind == .feed || kind == .webhook {
                step.conditions = cleanedConditions.isEmpty ? nil : cleanedConditions
            }
            return step
        }()
        if let editing {
            var edit = AgentScheduler.TaskEdit()
            edit.name = name
            edit.prompt = prompt
            edit.recurrence = recurrence
            edit.isEnabled = isEnabled
            edit.timeZone = .some(taskTimeZone.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                 ? nil : taskTimeZone)
            edit.deferInQuietHours = .some(deferQuiet)
            edit.chainTo = .some(chainTo.isEmpty ? nil : chainTo)
            edit.dependsOn = .some(Array(selectedDeps).sorted())
            edit.contextPackIDs = .some(Array(selectedPacks))
            let retryTrimmed = retryLimitText.trimmingCharacters(in: .whitespacesAndNewlines)
            if retryTrimmed.isEmpty {
                edit.retryLimit = .some(nil)
            } else if let retries = Int(retryTrimmed), (0...10).contains(retries) {
                edit.retryLimit = .some(retries == 0 ? nil : retries)
            } else {
                failureText = String(localized: "Retry limit must be 0–10.")
                return
            }
            let budgetTrimmed = dailyBudgetText.trimmingCharacters(in: .whitespacesAndNewlines)
            if budgetTrimmed.isEmpty {
                edit.dailyTokenBudget = .some(nil)
            } else if let budget = Int(budgetTrimmed), budget >= 0 {
                edit.dailyTokenBudget = .some(budget == 0 ? nil : budget)
            } else {
                failureText = String(localized: "Daily token budget must be a non-negative number.")
                return
            }
            // 只在编辑器里展示/改写触发器；新建 webhook 的签名/存续规则由 scheduler 合并。
            edit.trigger = .some(trigger)
            switch store.update(id: editing.id, edit: edit) {
            case .success:
                dismiss()
            case .failure(let failure):
                failureText = failure.message
            }
            return
        }
        if let task = store.add(name: name, prompt: prompt, recurrence: recurrence,
                                trigger: trigger) {
            if !selectedDeps.isEmpty {
                let result = store.setDependencies(from: task.name,
                                                   to: Array(selectedDeps).sorted())
                if result.hasPrefix("Error:") {
                    store.remove(task.id)
                    failureText = String(result.dropFirst("Error: ".count))
                    return
                }
            }
            store.setQuietDeferral(named: name, deferQuiet)
            store.setTimeZone(taskTimeZone, for: task.id)
            dismiss()
        }
    }
}

/// 单条任务卡：开关 + 名称 + 提示词预览 + 周期/目标/最近结果 + 立即执行 + 删除。
private struct AgentTaskCard: View {
    /// 应用强调色（见 AppAccent.swift：Color.accentColor 不可用）。
    @Environment(\.appAccent) private var appAccent: Color
    @ObservedObject private var store = AgentScheduler.shared
    @ObservedObject private var webhookServer = WebhookTriggerServer.shared
    let task: AgentScheduler.ScheduledTask
    /// 费用估算用（v0.9.1 件 2）；nil = 只显示 token。
    var preference: AgentPreferenceStore? = nil
    @State private var showRuns = false
    @State private var showConfigHistory = false
    @State private var showTimeZoneEdit = false
    @State private var showEditTask = false
    @State private var isHovered = false

    /// 最近一次失败（v0.8.82 批 4）：类别 + 指引，替代只有一行 lastResult。
    private var lastFailure: (category: TaskFailureClassify.Category, message: String)? {
        guard let run = store.runs.first(where: { $0.taskName == task.name }),
              run.success == false || run.status == "failed" || run.status == "missed" else {
            return nil
        }
        let message = run.error ?? task.lastResult ?? ""
        return (TaskFailureClassify.classify(message), message)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                Toggle("", isOn: Binding(
                    get: { task.isEnabled },
                    set: { store.setEnabled($0, for: task.id) }
                ))
                .labelsHidden()
                .scaleEffect(0.8, anchor: .leading)
                .accessibilityLabel(Text(task.name))
                Text(task.name)
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                if task.deferInQuietHours == true {
                    Image(systemName: "moon.zzz")
                        .font(.system(size: 9))
                        .foregroundStyle(.tertiary)
                        .help(String(localized: "Runs deferred to quiet-hours end"))
                }
                Spacer(minLength: 8)
                HoverIcon(systemName: "clock.arrow.circlepath",
                          action: { showRuns = true },
                          help: String(localized: "Run history"))
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("task.runs.open")
                HoverMenu(systemName: "ellipsis.circle",
                          help: String(localized: "Task options")) {
                    if task.builtin == nil {
                        Button(String(localized: "Edit…")) { showEditTask = true }
                            .accessibilityIdentifier("task.edit.open")
                        Divider()
                    }
                    Button(String(localized: "Config History…")) {
                        showConfigHistory = true
                    }
                }
                .accessibilityIdentifier("task.config.history.open")
                if let upstream = store.chainPredecessor(of: task.name) {
                    Button {
                        _ = store.continueChain(from: task.name)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.uturn.forward")
                                .font(.system(size: 9, weight: .bold))
                            Text("Continue")
                                .font(.system(size: 10.5, weight: .medium))
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4.5)
                        .background(Capsule().fill(Color.primary.opacity(0.055)))
                        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5))
                        .foregroundStyle(.primary)
                    }
                    .buttonStyle(.plain)
                    .disabled(!task.isEnabled || store.latestSuccessfulOutput(for: upstream) == nil)
                    .opacity(task.isEnabled ? 1 : 0.4)
                    .help("Run this step with \(upstream)'s latest successful output")
                }
                Button {
                    _ = store.fireNow(named: task.name)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 9, weight: .bold))
                        Text("Run now")
                            .font(.system(size: 10.5, weight: .medium))
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4.5)
                    .background(Capsule().fill(appAccent.opacity(0.12)))
                    .overlay(Capsule().strokeBorder(appAccent.opacity(0.18), lineWidth: 0.5))
                    .foregroundStyle(appAccent)
                }
                .buttonStyle(.plain)
                .disabled(!task.isEnabled)
                .opacity(task.isEnabled ? 1 : 0.4)
                .help("Run now")
                HoverIcon(systemName: "trash",
                          action: { store.remove(task.id) },
                          help: String(localized: "Delete task"))
                    .foregroundStyle(.red.opacity(0.85))
            }

            Text(task.prompt)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .truncationMode(.tail)

            let chain = store.chainStatus(startingAt: task.name)
            if chain.path.count > 1 {
                HStack(spacing: 5) {
                    Text(verbatim: chain.path.joined(separator: " → "))
                        .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if let failed = chain.failedStep {
                        Label(String(format: String(localized: "failed at %@"), failed),
                              systemImage: "exclamationmark.triangle.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(.red)
                    }
                }
                .help("Full chain from this step")
            }

            if let trigger = task.trigger {
                if let conditions = trigger.conditions, !conditions.isEmpty {
                    Text(String(localized: "Conditions: ") + conditions.map { rule in
                        let suffix = rule.value.map { " \($0)" } ?? ""
                        return "\(rule.path) \(rule.op)\(suffix)"
                    }.joined(separator: " AND "))
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                if let exclude = trigger.excludeKeywords, !exclude.isEmpty {
                    Text(String(localized: "Exclude: ") + exclude.joined(separator: ", "))
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if let skip = trigger.lastSkipReason, !skip.isEmpty {
                    Text(String(localized: "Last skip: ") + skip)
                        .font(.system(size: 9.5))
                        .foregroundStyle(.orange)
                        .lineLimit(2)
                        .accessibilityIdentifier("task.trigger.lastSkip")
                }
            }
            if let trigger = task.trigger, trigger.kind == .webhook,
               let token = trigger.token, let url = webhookServer.url(for: token) {
                HStack(spacing: 5) {
                    Image(systemName: "link")
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                    Text(url)
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                    Button(String(localized: "Copy")) {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(url, forType: .string)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 9.5))
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(Text(String(localized: "Copy webhook URL")))
                    if let secret = trigger.signingSecret, !secret.isEmpty {
                        Text(String(localized: "Signed"))
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.green)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Color.green.opacity(0.12)))
                            .accessibilityIdentifier("task.webhook.signed")
                        Button(String(localized: "Copy signing key")) {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(secret, forType: .string)
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("task.webhook.copySecret")
                        Toggle(String(localized: "Require timestamp"), isOn: Binding(
                            get: { trigger.requireTimestamp == true },
                            set: { enabled in
                                var updated = trigger
                                updated.requireTimestamp = enabled ? true : nil
                                store.setTrigger(updated, for: task.id)
                            }))
                        .toggleStyle(.checkbox)
                        .controlSize(.mini)
                        .font(.system(size: 9.5))
                        .accessibilityIdentifier("task.webhook.requireTimestamp")
                        Button(String(localized: "Rotate signing key")) {
                            var updated = trigger
                            if let old = updated.signingSecret,
                               let normalized = WebhookSignatureCore.normalizedSecret(old) {
                                updated.previousSigningSecret = normalized
                                updated.previousSecretExpiresAt = Date().addingTimeInterval(24 * 3600)
                            }
                            updated.signingSecret = WebhookSignatureCore.newSecret()
                            store.setTrigger(updated, for: task.id)
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("task.webhook.rotateSecret")
                    }
                    if let previous = trigger.previousSigningSecret, !previous.isEmpty {
                        HStack(spacing: 5) {
                            Text(String(format: String(localized: "Old key %@ accepted until grace expires"), "••••" + WebhookSignatureCore.secretHint(previous)))
                                .font(.system(size: 9))
                                .foregroundStyle(.secondary)
                            if let expires = trigger.previousSecretExpiresAt {
                                Text(expires, format: .dateTime.hour().minute())
                                    .font(.system(size: 9, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                            Button(String(localized: "Retire old key")) {
                                var updated = trigger
                                updated.previousSigningSecret = nil
                                updated.previousSecretExpiresAt = nil
                                store.setTrigger(updated, for: task.id)
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 9.5))
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("task.webhook.retireSecret")
                        }
                    }
                }
            }
            if let failure = lastFailure, !failure.message.isEmpty {
                HStack(alignment: .top, spacing: 5) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 9))
                        .foregroundStyle(.red)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(failure.category.title)
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.red)
                        Text(failure.category.hint)
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
            }

            HStack(spacing: 6) {
                Label(task.recurrenceText, systemImage: "repeat")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color.secondary.opacity(0.10)))
                if let deps = task.dependsOn, !deps.isEmpty {
                    Label(deps.joined(separator: ", "), systemImage: "arrow.triangle.merge")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(task.pendingSince != nil ? AnyShapeStyle(.orange)
                                                                  : AnyShapeStyle(.secondary))
                        .help(String(localized: "Fires only after every dependency succeeded in this cycle"))
                    if task.pendingSince != nil {
                        Text(String(localized: "Waiting for dependencies"))
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(.orange)
                    }
                }
                Button {
                    showTimeZoneEdit = true
                } label: {
                    let zone = task.timeZone ?? ""
                    let resolved = TaskCalendar.resolvedTimeZone(zone)
                    Label(zone.isEmpty ? String(localized: "This Mac")
                            : (resolved.valid ? resolved.identifier
                              : String(localized: "Local time (unknown zone \(zone))")),
                          systemImage: "globe")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help(String(localized: "Daily / weekly times are read in this time zone — click to edit"))
                .accessibilityIdentifier("task.timezone.edit.\(task.id.uuidString)")
                if let dropped = store.feedDropCounts[task.id], dropped > 0 {
                    Label(String(localized: "Filtered out \(dropped) article(s)"),
                          systemImage: "line.3.horizontal.decrease.circle")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                targetMenu
                retryMenu
                budgetMenu
                if let chain = task.chainTo {
                    Label(chain, systemImage: "arrow.right.circle")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                        .help("After a successful run, fire \(chain) — its prompt can use {{prev.output}}")
                        .lineLimit(1)
                }
                if let result = task.lastResult {
                    Text(result)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(result == "delivered" ? .green : .orange)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                if let usage = usageText {
                    Text(verbatim: usage)
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
                if let forecast {
                    Label(forecastText(forecast), systemImage: "chart.line.uptrend.xyaxis")
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(forecast.willExceedDailyBudget
                                         ? AnyShapeStyle(.orange) : AnyShapeStyle(.tertiary))
                        .lineLimit(1)
                        .help(String(localized: "Based on the median of recent successful runs; not a guarantee."))
                }
                Spacer(minLength: 0)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(isHovered
                      ? Color.primary.opacity(0.055)
                      : Color(nsColor: .controlBackgroundColor).opacity(0.45))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(isHovered ? 0.11 : 0.06), lineWidth: 0.5)
        )
        .onHover { hovering in isHovered = hovering }
        .sheet(isPresented: $showTimeZoneEdit) {
            ScheduleTimeZoneEditSheet(task: task)
        }
        .sheet(isPresented: $showEditTask) {
            AgentTaskEditorSheet(editing: task)
        }
        .sheet(isPresented: $showConfigHistory) {
            TaskConfigHistorySheet(taskID: task.id)
        }
    }

    /// 用量账本（v0.9.1 件 2）：今日 / 近 30 天 token 与估算费用。
    /// 费用只在所有有 token 的 run 都有模型单价时显示（否则只显示 token）。
    private var usageText: String? {
        let today = store.spendToday(for: task.name)
        let month = store.spend(for: task.name)
        guard month.totalTokens > 0 else { return nil }
        var text = "\(String(localized: "Today")) \(AgentUsage.formatTokens(today.totalTokens))"
            + " · 30d \(AgentUsage.formatTokens(month.totalTokens))"
        if let preference,
           let cost = TaskSpend.cost(rows: store.spendRows, taskName: task.name,
                                     since: Date().addingTimeInterval(-30 * 86_400),
                                     prices: preference.modelPrices) {
            text += " · \(AgentUsage.formatUSD(cost))"
        }
        return text
    }

    /// 单次成本预报（v0.9.10 ④-1）：最近成功运行中位数；无历史不显示。
    private var forecast: TaskCostForecastCore.Forecast? {
        guard let preference else { return nil }
        return store.forecast(for: task.name, prices: preference.modelPrices,
                              budget: task.dailyTokenBudget)
    }

    private func forecastText(_ forecast: TaskCostForecastCore.Forecast) -> String {
        var text = String(format: String(localized: "≈ %@/run"),
                          AgentUsage.formatTokens(forecast.medianTokens))
        if let usd = forecast.estimatedUSDPerRun {
            text += " · \(AgentUsage.formatUSD(usd))"
        }
        if forecast.willExceedDailyBudget {
            text += " · " + String(localized: "budget risk")
        }
        return text
    }

    /// 日预算选择（v0.9.1 件 2）：Off 或常用档位；当前值直接显示在 chip 上。
    private var budgetMenu: some View {
        Menu {
            Button(String(localized: "Off")) {
                store.setDailyTokenBudget(nil, for: task.id)
            }
            .disabled(task.dailyTokenBudget == nil)
            Divider()
            ForEach([50_000, 100_000, 250_000, 500_000, 1_000_000], id: \.self) { value in
                Button(AgentUsage.formatTokens(value)) {
                    store.setDailyTokenBudget(value, for: task.id)
                }
                .disabled(task.dailyTokenBudget == value)
            }
        } label: {
            HStack(spacing: 3) {
                Image(systemName: "gauge.with.dots.needle.33percent")
                    .font(.system(size: 9, weight: .medium))
                Text(task.dailyTokenBudget.map { AgentUsage.formatTokens($0) }
                     ?? String(localized: "Budget"))
                    .font(.system(size: 9.5, weight: .medium).monospacedDigit())
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Capsule().fill(Color.secondary.opacity(0.10)))
            .foregroundStyle(.secondary)
        }
        .menuIndicator(.hidden)
        .fixedSize()
        .help(String(localized: "Budget"))
    }

    /// 任务级重试覆盖（v0.8.81 批 6）：nil = 跟随设置页的全局次数。
    private var retryMenu: some View {
        Menu {
            Button(String(localized: "Follow global setting")) {
                store.setRetryLimit(nil, for: task.id)
            }
            .disabled(task.retryLimit == nil)
            Divider()
            ForEach(0...TaskRetryPolicy.maxRetries, id: \.self) { count in
                Button(count == 0
                       ? String(localized: "No retries")
                       : String(format: String(localized: "%lld retries"), count)) {
                    store.setRetryLimit(count, for: task.id)
                }
                .disabled(task.retryLimit == count)
            }
        } label: {
            HStack(spacing: 3) {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 9, weight: .medium))
                Text(task.retryLimit.map { "\($0)" } ?? String(localized: "auto"))
                    .font(.system(size: 9.5, weight: .medium).monospacedDigit())
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Capsule().fill(Color.secondary.opacity(0.10)))
            .foregroundStyle(.secondary)
        }
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel(String(localized: "Retry limit"))
        .help(String(localized: "Per-task retry limit (global setting is used when auto)"))
    }

    /// 目标选择器（与设置页 ScheduledTaskRow 同语义）：胶囊 chip 显示当前
    /// 目标，点开列全部活会话 + "跟随最新窗口"。
    private var targetMenu: some View {
        Menu {
            Button(String(localized: "Newest Window")) {
                store.setTarget(nil, for: task.id)
            }
            .disabled(task.targetSessionID == nil)
            Divider()
            ForEach(AgentScheduler.shared.liveSessions()) { entry in
                Button(entry.displayLabel) {
                    store.setTarget(entry.id, for: task.id)
                }
                .disabled(task.targetSessionID == entry.id)
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "rectangle.landscape.rotate")
                    .font(.system(size: 9, weight: .medium))
                Text(targetChipLabel)
                    .font(.system(size: 10, weight: .medium))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(Color.secondary.opacity(0.10)))
            .foregroundStyle(.primary)
        }
        .menuIndicator(.visible)
        .fixedSize()
        .help(String(localized: "Which window's agent receives this task"))
    }

    private var targetChipLabel: String {
        if task.targetSessionID != nil {
            return store.targetLabel(for: task.id) ?? String(localized: "Closed Window")
        }
        return String(localized: "Newest Window")
    }
}


/// 单任务运行历史 2.0（v0.9.25 ④-1）：失败分类、提示词回看、指定历史重放。
private struct AgentTaskRunsSheet: View {
    @ObservedObject private var store = AgentScheduler.shared
    let task: AgentScheduler.ScheduledTask
    @Environment(\.dismiss) private var dismiss

    @State private var expandedPrompts = Set<UUID>()
    @State private var replayTarget: AgentScheduler.RunRecord?
    @State private var note: String?
    @State private var tracePresentation: RunTraceSheet.Presentation?
    @State private var showExportSheet = false
    @State private var showCleanupSheet = false

    private var runs: [AgentScheduler.RunRecord] {
        store.runs.filter { $0.taskName == task.name }.prefix(20).map { $0 }
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "clock.arrow.circlepath",
            title: String(localized: "Run history · \(task.name)"),
            subtitle: task.recurrenceText,
            width: 620,
            height: 600,
            actions: {
                Button(String(localized: "Done")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    if let note {
                        DesireSheetNotice(kind: .info, message: note)
                    }
                    if runs.isEmpty {
                        DesireSheetEmptyState(
                            symbol: "clock",
                            title: String(localized: "No runs yet."))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 18)
                    } else {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(runs) { run in
                                runRow(run)
                            }
                        }
                    }
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Button(String(localized: "Export History…")) { showExportSheet = true }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .accessibilityIdentifier("task.runs.export")
                    Button(String(localized: "Clean Up…")) { showCleanupSheet = true }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .accessibilityIdentifier("task.runs.cleanup")
                    Spacer()
                }
            })
        .alert(String(localized: "Replay Run"), isPresented: Binding(
            get: { replayTarget != nil },
            set: { if !$0 { replayTarget = nil } }
        )) {
            Button(String(localized: "Replay"), role: .destructive) {
                if let target = replayTarget {
                    switch store.rerun(recordID: target.id) {
                    case .success(let id):
                        let shortID = String(id.uuidString.prefix(8))
                        note = String(localized: "Replayed as run \(shortID).")
                    case .failure(let failure):
                        note = String(localized: "Replay failed: \(failure.rawValue)")
                    }
                }
                replayTarget = nil
            }
            Button(String(localized: "Cancel"), role: .cancel) { replayTarget = nil }
        } message: {
            Text(String(localized: "Replay will run this task again with the saved prompt and context. It may repeat side effects such as sending mail or submitting forms."))
        }
        .sheet(item: $tracePresentation) { presentation in
            RunTraceSheet(presentation: presentation)
        }
        .sheet(isPresented: $showExportSheet) {
            TaskRunExportSheet(taskName: task.name)
        }
        .sheet(isPresented: $showCleanupSheet) {
            TaskRunCleanupSheet(defaultTaskName: task.name)
        }
        .accessibilityIdentifier("task.runs.sheet")
    }

    @ViewBuilder
    private func runRow(_ run: AgentScheduler.RunRecord) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: icon(run))
                    .font(.system(size: 10))
                    .foregroundStyle(color(run))
                Text(run.status)
                    .font(.system(size: 10.5, weight: .semibold))
                if let origin = run.origin, !origin.isEmpty {
                    Text(origin)
                        .font(.system(size: 9))
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.secondary.opacity(0.12)))
                        .foregroundStyle(.secondary)
                }
                if run.catchUp == true {
                    Text(String(localized: "caught up"))
                        .font(.system(size: 9))
                        .foregroundStyle(.orange)
                }
                if let category = TaskRunHistoryCore.category(
                    status: run.status, success: run.success, error: run.error) {
                    Text(category.title)
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(.orange)
                        .help(category.hint)
                        .accessibilityIdentifier("task.run.category.\(run.id.uuidString)")
                }
                Spacer()
                Button(String(localized: "Trace")) {
                    tracePresentation = RunTraceSheet.presentation(
                        title: String(localized: "Run Trace"),
                        result: RunTraceService.shared.trace(runID: run.id))
                }
                .controlSize(.mini)
                .accessibilityIdentifier("task.run.trace.\(run.id.uuidString)")
                Text(Self.format(run.firedAt))
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
            if let error = run.error, !error.isEmpty {
                Text(error)
                    .font(.system(size: 10))
                    .foregroundStyle(.red)
                    .lineLimit(3)
            }
            if let output = run.output, !output.isEmpty {
                Text(output)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(6)
                    .textSelection(.enabled)
            }
            if expandedPrompts.contains(run.id) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(String(localized: "Prompt"))
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Text(TaskRunHistoryCore.preview(run.prompt ?? String(localized: "(none saved)")))
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.primary)
                        .textSelection(.enabled)
                    if let context = run.context, !context.isEmpty {
                        Text(String(localized: "Trigger context"))
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Text(TaskRunHistoryCore.preview(context))
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }
                .padding(6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 5)
                    .fill(Color(nsColor: .textBackgroundColor).opacity(0.45)))
            }
            HStack(spacing: 8) {
                if run.attempts > 1 {
                    Text(String(format: String(localized: "%lld attempts"), run.attempts))
                        .font(.system(size: 9))
                        .foregroundStyle(.tertiary)
                }
                Spacer()
                Button(expandedPrompts.contains(run.id)
                       ? String(localized: "Hide Prompt")
                       : String(localized: "Show Prompt")) {
                    if expandedPrompts.contains(run.id) {
                        expandedPrompts.remove(run.id)
                    } else {
                        expandedPrompts.insert(run.id)
                    }
                }
                .buttonStyle(.plain)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("task.run.prompt.\(run.id.uuidString)")
                Button(String(localized: "Replay")) {
                    replayTarget = run
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .disabled(!TaskRunHistoryCore.canReplay(recordPrompt: run.prompt,
                                                        taskPrompt: task.prompt))
                .help(TaskRunHistoryCore.canReplay(recordPrompt: run.prompt, taskPrompt: task.prompt)
                      ? String(localized: "Run this task again with this run's prompt")
                      : String(localized: "No saved prompt to replay"))
                .accessibilityIdentifier("task.run.replay.\(run.id.uuidString)")
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.45))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5)
        )
    }

    private func icon(_ run: AgentScheduler.RunRecord) -> String {
        if run.success == true { return "checkmark.circle.fill" }
        if run.success == false || run.status == "failed" || run.status == "missed" {
            return "xmark.circle.fill"
        }
        return "clock"
    }

    private func color(_ run: AgentScheduler.RunRecord) -> Color {
        if run.success == true { return .green }
        if run.success == false || run.status == "failed" || run.status == "missed" {
            return .red
        }
        return .secondary
    }

    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        return f
    }()

    private static func format(_ date: Date) -> String { formatter.string(from: date) }
}
