import AppKit
import SwiftUI
import WebKit

/// 工作流面板（v0.7.29）：录制开关、已存工作流列表、回放（敏感步骤现填值）。
struct WorkflowPanel: View {
    @Environment(\.appAccent) private var appAccent: Color
    @ObservedObject private var store = WorkflowStore.shared
    @ObservedObject private var scheduler = AgentScheduler.shared
    var onClose: () -> Void

    @State private var newName = ""
    @State private var showAutomationPack = false
    @State private var runTarget: Workflow?
    @State private var editTarget: Workflow?
    @State private var webhookTarget: Workflow?
    @State private var historyTarget: Workflow?
    @State private var configHistoryTarget: Workflow?
    @State private var scheduleTarget: Workflow?
    @State private var results: [WorkflowPlayer.StepResult] = []
    @State private var note: String?

    private var activeTab: Tab? {
        TabSessionCoordinator.shared.activeTabManager?.selectedTab
    }
    private var activeURL: String? {
        activeTab.map { $0.browser.webView.url?.absoluteString ?? $0.urlString }
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "rectangle.stack.badge.play",
            title: String(localized: "Web Workflows"),
            subtitle: store.isRecording
                ? String(localized: "Recording clicks, typing and navigation on this page.")
                : String(localized: "Record, replay and schedule repeatable page actions."),
            width: 640,
            height: 660,
            scrollsContent: false,
            actions: {
                Button(String(localized: "Close"), action: onClose)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    recordingBar
                    if store.workflows.isEmpty {
                        empty
                    } else {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 8) {
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack(spacing: 6) {
                                        Text(String(localized: "Saved workflows"))
                                            .font(.system(size: 11.5, weight: .semibold))
                                            .foregroundStyle(.secondary)
                                        Text("\(store.workflows.count)")
                                            .font(.system(size: 10, weight: .semibold).monospacedDigit())
                                            .foregroundStyle(.secondary)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 1.5)
                                            .background(Capsule().fill(Color.primary.opacity(0.06)))
                                        Spacer()
                                    }
                                    .padding(.horizontal, 2)
                                    ForEach(store.workflows) { workflow in
                                        row(workflow)
                                    }
                                }
                                if !results.isEmpty {
                                    DesireSectionCard {
                                        VStack(alignment: .leading, spacing: 6) {
                                            Text(String(localized: "Last run"))
                                                .font(.system(size: 11.5, weight: .semibold))
                                                .foregroundStyle(.secondary)
                                            ForEach(Array(results.enumerated()), id: \.offset) { _, result in
                                                HStack(spacing: 6) {
                                                    Image(systemName: result.ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                                                        .foregroundStyle(result.ok ? Color.green : Color.red)
                                                    Text("#\(result.index + 1) \(result.kind.rawValue)")
                                                        .font(.system(size: 11, design: .monospaced))
                                                    Text(result.message)
                                                        .font(.system(size: 11))
                                                        .foregroundStyle(.secondary)
                                                        .lineLimit(1)
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                            .padding(.vertical, 2)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            },
            footer: {})
        .sheet(item: $runTarget) { workflow in
            WorkflowRunSheet(workflow: workflow) { stepResults in
                results = stepResults
            }
        }
        .sheet(isPresented: $showAutomationPack) { AutomationPackSheet() }
        .sheet(item: $editTarget) { workflow in
            // 编辑器只改步骤：关掉后刷新列表（name / 定时不变）。
            WorkflowStepEditorSheet(workflow: workflow) { _ in
                editTarget = nil
            }
        }
        .sheet(item: $webhookTarget) { workflow in
            WorkflowWebhookSheet(workflow: workflow)
        }
        .sheet(item: $historyTarget) { workflow in
            WorkflowHistorySheet(workflow: workflow)
        }
        .sheet(item: $configHistoryTarget) { workflow in
            WorkflowConfigHistorySheet(workflowID: workflow.id)
        }
        .sheet(item: $scheduleTarget) { workflow in
            WorkflowScheduleSheet(workflow: workflow) { note = String(localized: "Workflow schedule saved.") }
        }
    }

    private var header: some View {
        HStack(spacing: 6) {
            Image(systemName: "rectangle.stack.badge.play")
                .foregroundStyle(appAccent)
            Text("Web Workflows")
                .font(.system(size: 13, weight: .semibold))
            Spacer()
            Button("Close", action: onClose)
                .buttonStyle(.plain)
                .font(.caption)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private var recordingBar: some View {
        VStack(alignment: .leading, spacing: 6) {
            if store.isRecording {
                HStack(spacing: 8) {
                    Circle()
                        .fill(Color.red)
                        .frame(width: 7, height: 7)
                    Text(String(localized: "Recording on \(store.recordingHost ?? "?") · \(store.pendingSteps.count) step(s)"))
                        .font(.system(size: 11.5, weight: .medium))
                    Spacer()
                    TextField(String(localized: "Name"), text: $newName)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 140)
                    Button(String(localized: "Stop & Save")) { stopRecording() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    Button(String(localized: "Cancel")) { cancelRecording() }
                        .buttonStyle(.plain)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else {
                HStack(spacing: 8) {
                    Text(String(localized: "Record clicks, typing and navigation on this page."))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(String(localized: "Automation Pack…")) { showAutomationPack = true }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Menu(String(localized: "Templates")) {
                        ForEach(WorkflowTemplates.all) { template in
                            Button(template.name) { addTemplate(template) }
                                .help(template.detail)
                        }
                    }
                    .menuStyle(.borderlessButton)
                    .controlSize(.small)
                    .fixedSize()
                    .disabled(activeURL == nil)
                    .help("Create a generic workflow for this site")
                    Button(String(localized: "Start Recording")) { startRecording() }
                        .controlSize(.small)
                        .disabled(activeURL == nil)
                }
            }
            if let note {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
        .padding(.bottom, 2)
    }

    private func row(_ workflow: Workflow) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(workflow.name)
                    .font(.system(size: 12.5, weight: .medium))
                Text("\(workflow.host) · \(workflow.steps.count) step(s)"
                    + ((workflow.inputs ?? []).isEmpty ? "" : " · \(workflow.inputs?.count ?? 0) input(s)"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                OffscreenProfileBadge(profileID: workflow.profileID,
                                      containerID: workflow.containerID)
            }
            Spacer()
            Toggle("Offer", isOn: Binding(
                get: { workflow.offerOnVisit ?? false },
                set: { store.setOfferOnVisit(workflow.id, $0) }
            ))
            .toggleStyle(.switch)
            .controlSize(.mini)
            .font(.system(size: 10))
            .help("Suggest this workflow when you visit \(workflow.host)")
            Button(String(localized: "Run")) { beginRun(workflow) }
                .controlSize(.small)
            // 运行历史（v0.9.25 ③-1）：最近 20 条 + 失败截图。
            Button {
                historyTarget = workflow
            } label: {
                Image(systemName: "clock.arrow.circlepath")
            }
            .controlSize(.small)
            .help(String(localized: "Run history"))
            .accessibilityIdentifier("workflow.history.\(workflow.id.uuidString)")
            // 配置版本历史（v0.9.44 W-16）：版本时间线、diff 与确认恢复。
            Button {
                configHistoryTarget = workflow
            } label: {
                Image(systemName: "clock.arrow.2.circlepath")
            }
            .controlSize(.small)
            .help(String(localized: "Config History…"))
            .accessibilityLabel(String(localized: "Config History…"))
            .accessibilityIdentifier("workflow.configHistory.\(workflow.id.uuidString)")
            // 步骤编辑（v0.9.21 ③-1）：改选择器 / 值 / URL，移动、删除、插入。
            Button {
                editTarget = workflow
            } label: {
                Image(systemName: "pencil")
            }
            .controlSize(.small)
            .help(String(localized: "Edit steps"))
            .accessibilityIdentifier("workflow.edit.\(workflow.id.uuidString)")
            // 转为技能（v0.8.20 旗舰）：回放步骤序列转 SKILL.md（敏感字段转 vars）。
            Button {
                convertToSkill(workflow)
            } label: {
                Image(systemName: "doc.plaintext")
            }
            .controlSize(.small)
            .help(String(localized: "Convert to an editable skill"))
            Menu {
                if let scheduled = scheduler.workflowSchedule(for: workflow.id) {
                    Text(String(localized: "Scheduled: \(scheduled.recurrenceText)"))
                    Button(String(localized: "Remove schedule"), role: .destructive) {
                        scheduler.removeWorkflowSchedule(workflow.id)
                        note = nil
                    }
                    Divider()
                }
                Button(String(localized: "Every hour")) {
                    schedule(workflow, .everyMinutes(60))
                }
                Button(String(localized: "Daily at 09:00")) {
                    schedule(workflow, .daily(hour: 9, minute: 0))
                }
                Button(String(localized: "Daily at 18:00")) {
                    schedule(workflow, .daily(hour: 18, minute: 0))
                }
                Button(String(localized: "Schedule…")) {
                    scheduleTarget = workflow
                }
                .accessibilityIdentifier("workflow.schedule.open")
                Divider()
                Button(String(localized: "Webhook…")) {
                    webhookTarget = workflow
                }
                .accessibilityIdentifier("workflow.webhook.\(workflow.id.uuidString)")
            } label: {
                Image(systemName: "clock")
                    .font(.system(size: 11))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Run this workflow on a schedule (off-screen, no model)")
            Button {
                store.delete(workflow.id)
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 11))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.42))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.055), lineWidth: 0.5)
        )
    }

    private var empty: some View {
        DesireSheetEmptyState(
            symbol: "rectangle.stack.badge.play",
            title: String(localized: "No saved workflows"),
            message: String(localized: "Start recording, perform the steps once, then save."))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func addTemplate(_ template: WorkflowTemplates.Template) {
        guard let url = activeURL else {
            note = String(localized: "Open a page first.")
            return
        }
        if let workflow = store.addTemplate(template, url: url) {
            note = String(localized: "Added “\(workflow.name)” for \(workflow.host).")
        } else {
            note = String(localized: "Couldn't add the template on this page.")
        }
    }

    private func schedule(_ workflow: Workflow,
                          _ recurrence: AgentScheduler.ScheduledTask.Recurrence) {
        guard !workflow.steps.contains(where: { $0.sensitive }) else {
            note = String(localized: "This workflow has sensitive steps — scheduled runs can't fill values.")
            return
        }
        if let inputError = WorkflowInputsCore.preflightFailure(inputs: workflow.inputs) {
            note = inputError
            return
        }
        if let task = scheduler.scheduleWorkflow(workflow, recurrence: recurrence) {
            note = String(localized: "Scheduled “\(workflow.name)” \(task.recurrenceText).")
        }
    }

    private func startRecording() {        guard let url = activeURL, let tab = activeTab else {
            note = String(localized: "Open a page first.")
            return
        }
        store.startRecording(url: url)
        tab.browser.webView.evaluateJavaScript("window.__desireWorkflowRecording = true",
                                               completionHandler: nil)
        note = nil
    }

    private func stopRecording() {
        activeTab?.browser.webView.evaluateJavaScript("window.__desireWorkflowRecording = false",
                                                      completionHandler: nil)
        if store.stopRecording(name: newName) == nil {
            note = String(localized: "Nothing was recorded.")
        } else {
            note = nil
            newName = ""
        }
    }

    private func cancelRecording() {
        activeTab?.browser.webView.evaluateJavaScript("window.__desireWorkflowRecording = false",
                                                      completionHandler: nil)
        store.cancelRecording()
        note = nil
    }

    /// 转换 → SkillStore 目录落 .md → reload；同名覆盖 = 更新。
    private func convertToSkill(_ workflow: Workflow) {
        let result = WorkflowSkillExport.markdown(for: workflow)
        let dest = SkillStore.directory.appendingPathComponent(result.fileName)
        do {
            try result.markdown.write(to: dest, atomically: true, encoding: .utf8)
            SkillStore.shared.reload()
            let varsNote = result.varNames.isEmpty
                ? "" : " · vars: " + result.varNames.joined(separator: ", ")
            note = String(localized: "Skill created: \(result.fileName)") + varsNote
        } catch {
            note = String(localized: "Conversion failed: \(error.localizedDescription)")
        }
    }

    private func beginRun(_ workflow: Workflow) {
        results = []
        runTarget = workflow
    }
}

/// 回放前收集敏感步骤的值；值只在本次运行内存里，不写回工作流。
private struct WorkflowRunSheet: View {
    let workflow: Workflow
    let onFinish: ([WorkflowPlayer.StepResult]) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var values: [UUID: String] = [:]
    @State private var inputValues: [String: String] = [:]
    @State private var running = false
    @State private var error: String?
    @State private var result: WorkflowPlayer.RunResult?

    init(workflow: Workflow, onFinish: @escaping ([WorkflowPlayer.StepResult]) -> Void) {
        self.workflow = workflow
        self.onFinish = onFinish
        var initial: [String: String] = [:]
        for input in workflow.inputs ?? [] where !input.sensitive {
            initial[input.name] = input.defaultValue ?? ""
        }
        _inputValues = State(initialValue: initial)
    }

    private var inputDefinitions: [Workflow.Input] {
        workflow.inputs ?? []
    }

    private var sensitiveSteps: [Workflow.Step] {
        workflow.steps.filter(\.sensitive)
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "play.circle.fill",
            title: workflow.name,
            subtitle: "\(workflow.host) · \(workflow.steps.count) step(s)",
            width: 540,
            height: 620,
            actions: {},
            content: {
                VStack(alignment: .leading, spacing: 12) {
                    if let result {
                        resultView(result)
                    } else {
                        if !inputDefinitions.isEmpty {
                            DesireSectionCard {
                                VStack(alignment: .leading, spacing: 8) {
                                    Text(String(localized: "Workflow inputs — used for this run only, never saved:"))
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(.secondary)
                                    ForEach(inputDefinitions, id: \.name) { input in
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text("\(input.name)\(input.required ? " *" : "")")
                                                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                            if let description = input.description, !description.isEmpty {
                                                Text(description)
                                                    .font(.system(size: 10.5))
                                                    .foregroundStyle(.secondary)
                                            }
                                            inputControl(input)
                                        }
                                    }
                                }
                            }
                        }
                        if !sensitiveSteps.isEmpty {
                            DesireSectionCard {
                                VStack(alignment: .leading, spacing: 8) {
                                    Text(String(localized: "This recording never stored these values — enter them for this run:"))
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(.secondary)
                                    ForEach(sensitiveSteps) { step in
                                        TextField(step.note ?? step.selectors.first ?? "Value",
                                                  text: Binding(get: { values[step.id] ?? "" },
                                                                set: { values[step.id] = $0 }))
                                            .textFieldStyle(.roundedBorder)
                                    }
                                }
                            }
                        }
                    }
                    if let error {
                        DesireSheetNotice(kind: .error, message: error)
                    }
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Spacer()
                    if result != nil {
                        Button(String(localized: "Done")) { dismiss() }
                            .keyboardShortcut(.defaultAction)
                            .buttonStyle(.borderedProminent)
                    } else {
                        Button(String(localized: "Cancel")) { dismiss() }
                            .keyboardShortcut(.cancelAction)
                        Button(running ? String(localized: "Running…") : String(localized: "Run")) { run() }
                            .buttonStyle(.borderedProminent)
                            .disabled(running)
                    }
                }
            })
        .accessibilityIdentifier("workflow.run.sheet")
    }

    @ViewBuilder
    private func resultView(_ result: WorkflowPlayer.RunResult) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(result.results.enumerated()), id: \.offset) { _, step in
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: step.ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .foregroundStyle(step.ok ? Color.green : Color.red)
                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 4) {
                                Text("#\(step.index + 1) \(step.kind.label)")
                                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                                if step.attempts > 1 {
                                    Text("×\(step.attempts)")
                                        .font(.system(size: 9.5, weight: .medium))
                                        .foregroundStyle(.orange)
                                }
                            }
                            Text(step.message)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            if let failure = step.failure {
                                WorkflowFailureNote(
                                    code: failure.code,
                                    pageActionAttempted: failure.pageActionAttempted,
                                    outcomeKnown: failure.outcomeKnown,
                                    retryable: failure.retryable)
                                    .padding(.top, 2)
                            }
                        }
                    }
                }
                if let path = result.screenshotPath,
                   let image = NSImage(contentsOfFile: path) {
                    Text(String(localized: "Failure screenshot"))
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: 420, maxHeight: 240)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(Color(nsColor: .separatorColor), lineWidth: 0.5))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: 360)
    }

    @ViewBuilder
    private func inputControl(_ input: Workflow.Input) -> some View {
        let binding = Binding(
            get: { inputValues[input.name] ?? "" },
            set: { inputValues[input.name] = $0 })
        if input.sensitive {
            SecureField(input.name, text: binding)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("workflow.run.input.\(input.name)")
        } else {
            let type = WorkflowInputsCore.effectiveType(of: input)
            switch type {
            case "boolean":
                Picker("", selection: binding) {
                    Text(String(localized: "Not provided")).tag("")
                    Text(String(localized: "True")).tag("true")
                    Text(String(localized: "False")).tag("false")
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .accessibilityLabel(input.name)
                .accessibilityIdentifier("workflow.run.input.\(input.name)")
            case "enum":
                Picker("", selection: binding) {
                    Text(String(localized: "Choose…")).tag("")
                    ForEach(input.choices ?? [], id: \.self) { choice in
                        Text(choice).tag(choice)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .accessibilityLabel(input.name)
                .accessibilityIdentifier("workflow.run.input.\(input.name)")
            default:
                TextField(input.name, text: binding)
                    .textFieldStyle(.roundedBorder)
                    .font(type == "number" ? .system(size: 12, design: .monospaced) : .system(size: 12))
                    .accessibilityIdentifier("workflow.run.input.\(input.name)")
            }
        }
    }

    private func run() {
        let manager = TabSessionCoordinator.shared.activeTabManager
        guard let webView = manager?.selectedTab?.browser.webView else {
            error = String(localized: "No active tab.")
            return
        }
        switch WorkflowInputsCore.resolveInputs(inputs: workflow.inputs, provided: inputValues) {
        case .failure(let failure):
            error = failure.message
            return
        case .success:
            break
        }
        let missing = WorkflowLogic.missingSensitiveValues(workflow, values: values)
        guard missing.isEmpty else {
            error = String(localized: "Fill every value first.")
            return
        }
        running = true
        let host = manager.map { TabManagerWorkflowHost(manager: $0) }
        Task { @MainActor in
            let outcome = await WorkflowPlayer.run(workflow, values: values,
                                                   inputs: inputValues, in: webView,
                                                   trigger: "manual", host: host)
            running = false
            result = outcome
            onFinish(outcome.results)
        }
    }
}

/// 单工作流运行历史（v0.9.25 ③-1）：最近 20 条 + 失败截图缩略图 + 清空。
private struct WorkflowHistorySheet: View {
    let workflow: Workflow
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = WorkflowStore.shared
    @State private var tracePresentation: RunTraceSheet.Presentation?

    private var runs: [WorkflowRunRecord] {
        store.runs(for: workflow.id)
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "clock.arrow.circlepath",
            title: String(localized: "Run history · \(workflow.name)"),
            subtitle: "\(runs.count) recent run(s) · \(workflow.host)",
            width: 620,
            height: 620,
            actions: {
                Button(String(localized: "Clear History")) {
                    store.clearRuns(for: workflow.id)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(runs.isEmpty)
                Button(String(localized: "Done")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
            },
            content: {
                if runs.isEmpty {
                    DesireSheetEmptyState(symbol: "clock", title: String(localized: "No runs yet."))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(runs) { run in
                            runRow(run)
                        }
                    }
                }
            },
            footer: {})
        .sheet(item: $tracePresentation) { presentation in
            RunTraceSheet(presentation: presentation)
        }
        .accessibilityIdentifier("workflow.history.sheet")
    }

    private func runRow(_ run: WorkflowRunRecord) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: run.ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(run.ok ? Color.green : Color.red)
                Text(run.ok ? String(localized: "ok") : String(localized: "failed"))
                    .font(.system(size: 10.5, weight: .semibold))
                Text(run.trigger)
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
                if let failed = run.results.first(where: { !$0.ok }) {
                    Text("#\(failed.index + 1) \(failed.kind)"
                        + (failed.attempts.map { $0 > 1 ? " ×\($0)" : "" } ?? ""))
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.red)
                }
                Spacer()
                Button(String(localized: "Trace")) {
                    tracePresentation = RunTraceSheet.presentation(
                        title: String(localized: "Run Trace"),
                        result: RunTraceService.shared.trace(workflowRunID: run.id))
                }
                .controlSize(.mini)
                .accessibilityIdentifier("workflow.run.trace.\(run.id.uuidString)")
                Text(Self.format(run.startedAt))
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.tertiary)
                Text(verbatim: "\(run.durationMs)ms")
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
            }
            if let failed = run.results.first(where: { !$0.ok }) {
                Text(failed.message)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                if let classification = WorkflowFailureCore.classification(for: failed) {
                    WorkflowFailureNote(
                        code: classification.code,
                        pageActionAttempted: classification.pageActionAttempted,
                        outcomeKnown: classification.outcomeKnown,
                        retryable: classification.retryable)
                        .accessibilityIdentifier("workflow.history.failure.code")
                }
            }
            if let path = run.screenshotPath, let image = NSImage(contentsOfFile: path) {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: 260, maxHeight: 140)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .stroke(Color(nsColor: .separatorColor), lineWidth: 0.5))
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

    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm:ss"
        return f
    }()

    private static func format(_ date: Date) -> String { formatter.string(from: date) }
}
