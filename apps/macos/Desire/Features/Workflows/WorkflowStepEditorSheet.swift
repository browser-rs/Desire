import SwiftUI

/// 工作流步骤编辑器（v0.9.21 ③-1）：步骤列表 + 上下移 / 删除 / 插入，下方改选中步的
/// 字段。所有改动先落在局部草稿上，保存时整份交给 `WorkflowStore.replaceSteps`——
/// 校验不过整份不落盘（不会出现"改了一半"的工作流）。
struct WorkflowStepEditorSheet: View {
    @Environment(\.appAccent) private var appAccent: Color
    let workflow: Workflow
    /// 保存成功回新值；取消回 nil。
    var onClose: (Workflow?) -> Void

    @ObservedObject private var store = WorkflowStore.shared
    @State private var steps: [Workflow.Step]
    @State private var inputs: [Workflow.Input]
    @State private var selected: UUID?
    @State private var errorMessage: String?
    @State private var insertKind: Workflow.Step.Kind = .navigate
    /// 列表内容实际高度（量出来的）：行高随字号 / 备注行数变，估常数会留空档。
    @State private var listContentHeight: CGFloat = 0

    init(workflow: Workflow, onClose: @escaping (Workflow?) -> Void) {
        self.workflow = workflow
        self.onClose = onClose
        _steps = State(initialValue: workflow.steps)
        _inputs = State(initialValue: workflow.inputs ?? [])
        _selected = State(initialValue: workflow.steps.first?.id)
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "list.bullet.rectangle",
            title: workflow.name,
            subtitle: "\(workflow.host) · \(String(localized: "\(steps.count) step(s)"))",
            width: 720,
            height: 720,
            scrollsContent: false,
            actions: {},
            content: {
                VStack(alignment: .leading, spacing: 0) {
                    inputsSection
                    Divider().opacity(0.5)
                    stepList
                    Divider().opacity(0.5)
                    detailEditor
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            },
            footer: { footer })
        .accessibilityIdentifier("workflow.edit.sheet")
    }

    // MARK: - Header / footer

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "list.bullet.rectangle")
                .foregroundStyle(appAccent)
            VStack(alignment: .leading, spacing: 1) {
                Text(workflow.name)
                    .font(.system(size: 13, weight: .semibold))
                Text("\(workflow.host) · \(String(localized: "\(steps.count) step(s)"))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let errorMessage {
                DesireSheetNotice(kind: .warning, message: errorMessage)
            }
            HStack(spacing: 8) {
                Menu {
                    ForEach(Workflow.Step.Kind.allCases, id: \.rawValue) { kind in
                        if [.navigate, .waitFor, .key, .assert, .ifCondition, .elseBranch,
                            .endIf, .repeatBlock, .endRepeat, .openTab, .switchTab,
                            .closeTab, .extract].contains(kind) {
                            Button(kind.label) {
                                insert(kind)
                            }
                        }
                    }
                } label: {
                    Label(String(localized: "Insert step"), systemImage: "plus")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help(String(localized: "Only navigate / wait / key / assert / extract / tab and control-flow marker steps can be added by hand — clicks and typing come from recording"))
                Spacer()
                Button(String(localized: "Cancel")) {
                    onClose(nil)
                }
                .keyboardShortcut(.cancelAction)
                Button(String(localized: "Save")) {
                    save()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
            }
        }
    }

    // MARK: - Inputs

    private var inputsSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text("Workflow inputs")
                    .font(.system(size: 11, weight: .semibold))
                Text("passed as {{name}} at run time")
                    .font(.system(size: 9.5))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Add Input") { addInput() }
                    .controlSize(.small)
                    .disabled(inputs.count >= WorkflowInputsCore.maxInputs)
            }
            if inputs.isEmpty {
                Text("No inputs. Add one to ask for values before replay.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(Array(inputs.enumerated()), id: \.offset) { index, _ in
                            inputRow(index)
                        }
                    }
                }
                .frame(maxHeight: 168)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .accessibilityIdentifier("workflow.edit.inputs")
    }

    private func addInput() {
        guard inputs.count < WorkflowInputsCore.maxInputs else { return }
        let base = "input\(inputs.count + 1)"
        var name = base
        var suffix = 2
        while inputs.contains(where: { $0.name == name }) {
            name = "\(base)_\(suffix)"
            suffix += 1
        }
        inputs.append(Workflow.Input(name: name))
        errorMessage = nil
    }

    private func inputRow(_ index: Int) -> some View {
        let input = inputs[index]
        let type = WorkflowInputsCore.effectiveType(of: input)
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                TextField("Name", text: Binding(
                    get: { inputs.indices.contains(index) ? inputs[index].name : "" },
                    set: { value in
                        guard inputs.indices.contains(index) else { return }
                        inputs[index].name = value
                        errorMessage = nil
                    }))
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 10.5, design: .monospaced))
                    .frame(width: 84)
                    .accessibilityIdentifier("workflow.edit.input.\(index).name")
                Picker("", selection: Binding(
                    get: { inputs.indices.contains(index)
                        ? WorkflowInputsCore.effectiveType(of: inputs[index]) : "string" },
                    set: { newType in
                        guard inputs.indices.contains(index) else { return }
                        inputs[index].type = newType == "string" ? nil : newType
                        if newType != "enum" { inputs[index].choices = nil }
                        if newType != "number" {
                            inputs[index].minimum = nil
                            inputs[index].maximum = nil
                        }
                        if newType == "enum", inputs[index].choices == nil { inputs[index].choices = [] }
                        errorMessage = nil
                    })) {
                    ForEach(WorkflowInputsCore.inputTypes, id: \.self) { raw in
                        Text(typeLabel(raw)).tag(raw)
                    }
                }
                .pickerStyle(.menu)
                .controlSize(.mini)
                .labelsHidden()
                .frame(width: 78)
                .accessibilityIdentifier("workflow.edit.input.\(index).type")
                TextField("Default", text: Binding(
                    get: { inputs.indices.contains(index) ? (inputs[index].defaultValue ?? "") : "" },
                    set: { value in
                        guard inputs.indices.contains(index) else { return }
                        inputs[index].defaultValue = value.isEmpty ? nil : value
                        errorMessage = nil
                    }))
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 10.5))
                    .disabled(input.sensitive)
                    .accessibilityIdentifier("workflow.edit.input.\(index).default")
                Toggle("Req", isOn: Binding(
                    get: { inputs.indices.contains(index) ? inputs[index].required : false },
                    set: { value in
                        guard inputs.indices.contains(index) else { return }
                        inputs[index].required = value
                        errorMessage = nil
                    }))
                    .toggleStyle(.checkbox)
                    .controlSize(.mini)
                    .font(.system(size: 9.5))
                    .help("Required before replay")
                Toggle("Secret", isOn: Binding(
                    get: { inputs.indices.contains(index) ? inputs[index].sensitive : false },
                    set: { value in
                        guard inputs.indices.contains(index) else { return }
                        inputs[index].sensitive = value
                        if value { inputs[index].defaultValue = nil }
                        errorMessage = nil
                    }))
                    .toggleStyle(.checkbox)
                    .controlSize(.mini)
                    .font(.system(size: 9.5))
                    .help("Sensitive inputs never store a default value and are not passable through tools")
                Button {
                    guard inputs.indices.contains(index) else { return }
                    inputs.remove(at: index)
                    errorMessage = nil
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 10))
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .help("Remove input")
            }
            if type == "enum" {
                TextField(String(localized: "Choices (comma-separated)"), text: Binding(
                    get: {
                        inputs.indices.contains(index)
                            ? (inputs[index].choices ?? []).joined(separator: ", ") : ""
                    },
                    set: { value in
                        guard inputs.indices.contains(index) else { return }
                        let items = value.split(separator: ",").map {
                            $0.trimmingCharacters(in: .whitespacesAndNewlines)
                        }.filter { !$0.isEmpty }
                        inputs[index].choices = items
                        errorMessage = nil
                    }))
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 10))
                    .accessibilityIdentifier("workflow.edit.input.\(index).choices")
            } else if type == "number" {
                HStack(spacing: 4) {
                    TextField(String(localized: "Minimum"), text: Binding(
                        get: {
                            inputs.indices.contains(index)
                                ? (inputs[index].minimum.map { String($0) } ?? "") : ""
                        },
                        set: { value in
                            guard inputs.indices.contains(index) else { return }
                            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                            inputs[index].minimum = trimmed.isEmpty ? nil : Double(trimmed)
                            errorMessage = nil
                        }))
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 10))
                        .frame(width: 84)
                        .accessibilityIdentifier("workflow.edit.input.\(index).min")
                    TextField(String(localized: "Maximum"), text: Binding(
                        get: {
                            inputs.indices.contains(index)
                                ? (inputs[index].maximum.map { String($0) } ?? "") : ""
                        },
                        set: { value in
                            guard inputs.indices.contains(index) else { return }
                            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                            inputs[index].maximum = trimmed.isEmpty ? nil : Double(trimmed)
                            errorMessage = nil
                        }))
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 10))
                        .frame(width: 84)
                        .accessibilityIdentifier("workflow.edit.input.\(index).max")
                    Spacer(minLength: 0)
                }
            }
        }
    }

    private func typeLabel(_ raw: String) -> String {
        switch raw {
        case "number": String(localized: "Number")
        case "boolean": String(localized: "Boolean")
        case "enum": String(localized: "Enum")
        case "url": String(localized: "URL")
        default: String(localized: "String")
        }
    }

    // MARK: - Steps list

    private var stepList: some View {
        // 用 ScrollView + VStack 而不是 List：离屏快照（/panel/snapshot）里 List 画不出来
        // （NSTableView 系依赖窗口，截图实踩成整块空白）。
        let depths = WorkflowFlowCore.depths(of: steps)
        return ScrollView {
            VStack(spacing: 0) {
                ForEach(Array(steps.enumerated()), id: \.element.id) { index, step in
                    row(index, step, depth: depths.indices.contains(index) ? depths[index] : 0)
                        .padding(.horizontal, 10)
                        .background(selectionHighlight(step))
                        .contentShape(Rectangle())
                        .onTapGesture { selected = step.id }
                    if index < steps.count - 1 {
                        Divider().opacity(0.5)
                    }
                }
            }
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.height
            } action: { height in
                listContentHeight = height
            }
        }
        // 贴着内容长（最多 240）：短工作流不留下半屏空盒子。
        .frame(height: min(max(listContentHeight, 40), 240))
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.35))
        )
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .accessibilityIdentifier("workflow.edit.steps")
    }

    private func selectionHighlight(_ step: Workflow.Step) -> Color {
        selected == step.id ? appAccent.opacity(0.12) : .clear
    }

    private func row(_ index: Int, _ step: Workflow.Step, depth: Int = 0) -> some View {
        HStack(spacing: 8) {
            if depth > 0 {
                Color.clear.frame(width: CGFloat(depth) * 12, height: 1)
            }
            Image(systemName: icon(step.kind))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text("#\(index + 1) \(step.kind.label)")
                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                    if step.sensitive {
                        Text(String(localized: "Sensitive"))
                            .font(.system(size: 9, weight: .medium))
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Color.orange.opacity(0.18)))
                            .foregroundStyle(.orange)
                    }
                }
                Text(summary(step))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Button { move(index, by: -1) } label: {
                Image(systemName: "chevron.up")
            }
            .buttonStyle(.borderless)
            .disabled(index == 0)
            .help(String(localized: "Move up"))
            Button { move(index, by: 1) } label: {
                Image(systemName: "chevron.down")
            }
            .buttonStyle(.borderless)
            .disabled(index == steps.count - 1)
            .help(String(localized: "Move down"))
            Button { delete(index) } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .disabled(steps.count <= 1)
            .help(String(localized: "Delete this step"))
        }
        .padding(.vertical, 1)
        .accessibilityIdentifier("workflow.edit.step.\(index)")
    }

    private func summary(_ step: Workflow.Step) -> String {
        if let note = step.note, !note.isEmpty { return note }
        switch step.kind {
        case .navigate: return step.url ?? ""
        case .key: return step.value ?? ""
        case .assert, .ifCondition:
            guard let assertion = step.assertion else { return String(localized: "No assertion") }
            if let expected = assertion.expected, !expected.isEmpty {
                return "\(assertion.type.rawValue) \(expected)"
            }
            return "\(assertion.type.rawValue) \(step.selectors.first ?? "")"
        case .repeatBlock:
            return String(localized: "Repeat \(step.repeatCount ?? 2) times")
        case .elseBranch: return String(localized: "Otherwise")
        case .endIf: return String(localized: "End if")
        case .endRepeat: return String(localized: "End repeat")
        case .openTab:
            let handle = step.variableName.map { " → \($0)" } ?? ""
            return (step.url ?? "") + handle
        case .switchTab: return step.value ?? ""
        case .closeTab: return String(localized: "Close the current tab")
        case .extract:
            let name = step.variableName ?? "value"
            let mode = WorkflowVarsCore.mode(step.extractMode)
            let target = mode == "title" || mode == "url"
                ? mode : (step.selectors.first ?? mode)
            return "\(name) ← \(mode) \(target)"
        default: return step.selectors.first ?? ""
        }
    }

    private func icon(_ kind: Workflow.Step.Kind) -> String {
        switch kind {
        case .navigate: "arrow.right.circle"
        case .click: "cursorarrow.click"
        case .input: "character.cursor.ibeam"
        case .select: "list.bullet"
        case .key: "keyboard"
        case .waitFor: "hourglass"
        case .assert: "checkmark.seal"
        case .ifCondition: "arrow.triangle.branch"
        case .elseBranch: "arrow.triangle.branch"
        case .endIf: "arrow.triangle.merge"
        case .repeatBlock: "repeat"
        case .endRepeat: "repeat.1"
        case .openTab: "plus.rectangle.on.rectangle"
        case .switchTab: "rectangle.2.swap"
        case .closeTab: "xmark.rectangle"
        case .extract: "text.badge.plus"
        }
    }

    // MARK: - Detail editor

    @ViewBuilder
    private var detailEditor: some View {
        if let index = selectedIndex {
            let step = steps[index]
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Text("#\(index + 1) \(step.kind.label)")
                        .font(.system(size: 12, weight: .semibold))
                    Spacer()
                    if ![.assert, .ifCondition, .openTab, .switchTab, .closeTab, .extract].contains(step.kind) {
                        Toggle(String(localized: "Sensitive"), isOn: sensitiveBinding())
                            .toggleStyle(.switch)
                            .controlSize(.mini)
                            .help(String(localized: "Sensitive steps never store a value — the user types it before replay"))
                    }
                }
                if step.kind == .navigate || step.kind == .openTab {
                    field(String(localized: "URL"), text: textBinding(\.url, fallback: ""))
                        .disabled(false)
                        .accessibilityIdentifier("workflow.edit.url")
                }
                if step.kind == .switchTab {
                    field(String(localized: "Tab target (main or a handle name)"),
                          text: textBinding(\.value, fallback: ""))
                        .accessibilityIdentifier("workflow.edit.tabTarget")
                }
                if step.kind == .extract {
                    extractEditor
                }
                if step.kind == .assert || step.kind == .ifCondition {
                    assertionEditor
                }
                if step.kind == .repeatBlock {
                    repeatCountEditor
                }
                if [.click, .input, .select, .waitFor].contains(step.kind)
                    || (step.kind == .extract && extractNeedsSelectors)
                    || ((step.kind == .assert || step.kind == .ifCondition)
                        && selectorsNeededForAssertion) {
                    selectorsField
                }
                if [.input, .select, .key].contains(step.kind) {
                    field(String(localized: "Value"), text: textBinding(\.value, fallback: ""))
                        .disabled(step.sensitive)
                }
                field(String(localized: "Note"), text: textBinding(\.note, fallback: ""))
                if !WorkflowInputsCore.isControlFlowMarker(step.kind) {
                    timingEditor
                }
            }
            .padding(12)
            // 贴内容高：VStack 有多余空间时会把子块居中，详情区会被拉开半屏空档。
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("workflow.edit.detail")
        } else {
            Text(String(localized: "Select a step to edit it."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(12)
        }
    }

    private var timingEditor: some View {
        HStack(spacing: 12) {
            HStack(spacing: 4) {
                Text("Retries")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                Picker("", selection: retryBinding()) {
                    Text("Default").tag(Optional<Int>.none)
                    ForEach(0...WorkflowInputsCore.maxRetryCount, id: \.self) { count in
                        Text("\(count)").tag(Optional(count))
                    }
                }
                .labelsHidden()
                .frame(width: 78)
                .accessibilityIdentifier("workflow.edit.retryCount")
            }
            if WorkflowInputsCore.timeoutAllowed(stepKindForEditor) {
                HStack(spacing: 4) {
                    Text("Timeout")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                    Picker("", selection: timeoutBinding()) {
                        Text("Default").tag(Optional<Int>.none)
                        ForEach([1, 2, 3, 5, 10, 15, 20, 30, 60], id: \.self) { seconds in
                            Text("\(seconds)s").tag(Optional(seconds))
                        }
                    }
                    .labelsHidden()
                    .frame(width: 88)
                    .accessibilityIdentifier("workflow.edit.timeoutSeconds")
                }
            }
        }
    }

    private var stepKindForEditor: Workflow.Step.Kind {
        selectedIndex.map { steps[$0].kind } ?? .navigate
    }

    private func retryBinding() -> Binding<Int?> {
        Binding(
            get: { selectedIndex.flatMap { steps[$0].retryCount } },
            set: { value in
                guard let index = selectedIndex else { return }
                steps[index].retryCount = value
                errorMessage = nil
            })
    }

    private func timeoutBinding() -> Binding<Int?> {
        Binding(
            get: { selectedIndex.flatMap { steps[$0].timeoutSeconds } },
            set: { value in
                guard let index = selectedIndex else { return }
                steps[index].timeoutSeconds = value
                errorMessage = nil
            })
    }

    private var extractNeedsSelectors: Bool {
        guard let idx = selectedIndex else { return true }
        let mode = WorkflowVarsCore.mode(steps[idx].extractMode)
        return mode != "title" && mode != "url"
    }

    private var extractEditor: some View {
        VStack(alignment: .leading, spacing: 6) {
            field(String(localized: "Variable name"),
                  text: textBinding(\.variableName, fallback: ""))
                .accessibilityIdentifier("workflow.edit.variableName")
            HStack(spacing: 8) {
                Text(String(localized: "Extract"))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                Picker("", selection: extractModeBinding()) {
                    ForEach(["text", "value", "attribute", "title", "url"], id: \.self) { mode in
                        Text(mode).tag(mode)
                    }
                }
                .labelsHidden()
                .frame(width: 110)
                .accessibilityIdentifier("workflow.edit.extractMode")
            }
            if let idx = selectedIndex,
               WorkflowVarsCore.mode(steps[idx].extractMode) == "attribute" {
                field(String(localized: "Attribute"),
                      text: textBinding(\.extractAttribute, fallback: ""))
                    .accessibilityIdentifier("workflow.edit.extractAttribute")
            }
        }
    }

    private func extractModeBinding() -> Binding<String> {
        Binding(
            get: {
                guard let idx = selectedIndex else { return "text" }
                return WorkflowVarsCore.mode(steps[idx].extractMode)
            },
            set: { value in
                guard let idx = selectedIndex else { return }
                steps[idx].extractMode = value
                errorMessage = nil
            })
    }

    private var repeatCountEditor: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(String(localized: "Repeat count"))
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
            Stepper(value: repeatCountBinding(), in: 1...50) {
                Text(String(localized: "\(steps[selectedIndex ?? 0].repeatCount ?? 2) time(s)"))
                    .font(.system(size: 11.5))
            }
            .accessibilityIdentifier("workflow.edit.repeatCount")
        }
    }

    private func repeatCountBinding() -> Binding<Int> {
        Binding(
            get: { selectedIndex.map { steps[$0].repeatCount ?? 2 } ?? 2 },
            set: { value in
                guard let index = selectedIndex else { return }
                steps[index].repeatCount = min(max(value, 1), 50)
                errorMessage = nil
            })
    }

    private var selectorsNeededForAssertion: Bool {
        guard let idx = selectedIndex, let type = steps[idx].assertion?.type else { return false }
        return [.selectorExists, .selectorAbsent, .valueEquals].contains(type)
    }

    private var assertionEditor: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(String(localized: "Assertion"))
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
            Picker(String(localized: "Assertion"), selection: assertionTypeBinding()) {
                ForEach(Workflow.Assertion.Kind.allCases, id: \.self) { kind in
                    Text(kind.label).tag(kind)
                }
            }
            .labelsHidden()
            .accessibilityIdentifier("workflow.edit.assertion.type")
            if assertionNeedsExpected {
                field(String(localized: "Expected"), text: assertionExpectedBinding())
                    .accessibilityIdentifier("workflow.edit.assertion.expected")
            }
            if assertionNeedsCaseToggle {
                Toggle(String(localized: "Case sensitive"), isOn: assertionCaseSensitiveBinding())
                    .toggleStyle(.switch)
                    .controlSize(.mini)
            }
        }
    }

    private var assertionNeedsExpected: Bool {
        guard let idx = selectedIndex, let type = steps[idx].assertion?.type else { return true }
        return [.textPresent, .textAbsent, .titleContains, .urlContains, .valueEquals].contains(type)
    }

    private var assertionNeedsCaseToggle: Bool {
        guard let idx = selectedIndex, let type = steps[idx].assertion?.type else { return false }
        return [.textPresent, .textAbsent, .titleContains, .urlContains, .valueEquals].contains(type)
    }

    private func assertionTypeBinding() -> Binding<Workflow.Assertion.Kind> {
        Binding(
            get: { selectedIndex.flatMap { steps[$0].assertion?.type } ?? .textPresent },
            set: { value in
                guard let index = selectedIndex else { return }
                var assertion = steps[index].assertion ?? Workflow.Assertion(type: value, expected: "")
                assertion.type = value
                steps[index].assertion = assertion
                errorMessage = nil
            })
    }

    private func assertionExpectedBinding() -> Binding<String> {
        Binding(
            get: { selectedIndex.flatMap { steps[$0].assertion?.expected } ?? "" },
            set: { value in
                guard let index = selectedIndex else { return }
                var assertion = steps[index].assertion ?? Workflow.Assertion(type: .textPresent, expected: "")
                assertion.expected = value.isEmpty ? nil : value
                steps[index].assertion = assertion
                errorMessage = nil
            })
    }

    private func assertionCaseSensitiveBinding() -> Binding<Bool> {
        Binding(
            get: { selectedIndex.flatMap { steps[$0].assertion?.caseSensitive } ?? false },
            set: { value in
                guard let index = selectedIndex else { return }
                var assertion = steps[index].assertion ?? Workflow.Assertion(type: .textPresent, expected: "")
                assertion.caseSensitive = value ? true : nil
                steps[index].assertion = assertion
                errorMessage = nil
            })
    }

    private var selectorsField: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(String(localized: "Selectors (one per line, tried in order)"))
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
            TextEditor(text: selectorsBinding())
                .font(.system(size: 11, design: .monospaced))
                .scrollContentBackground(.hidden)
                .padding(4)
                .frame(height: 60)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color(nsColor: .textBackgroundColor).opacity(0.5))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 0.5)
                )
                .accessibilityIdentifier("workflow.edit.selectors")
        }
    }

    private func field(_ title: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
            TextField("", text: text)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 11.5))
        }
    }

    // MARK: - Bindings（按 id 定位，数组变动不会越界）

    private var selectedIndex: Int? {
        guard let selected else { return nil }
        return steps.firstIndex { $0.id == selected }
    }

    private func textBinding(_ keyPath: WritableKeyPath<Workflow.Step, String?>,
                             fallback: String) -> Binding<String> {
        Binding(
            get: { selectedIndex.map { steps[$0][keyPath: keyPath] ?? fallback } ?? fallback },
            set: { value in
                guard let index = selectedIndex else { return }
                steps[index][keyPath: keyPath] = value.isEmpty ? nil : value
                errorMessage = nil
            })
    }

    private func selectorsBinding() -> Binding<String> {
        Binding(
            get: { selectedIndex.map { steps[$0].selectors.joined(separator: "\n") } ?? "" },
            set: { value in
                guard let index = selectedIndex else { return }
                steps[index].selectors = value
                    .split(separator: "\n")
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }
                errorMessage = nil
            })
    }

    private func sensitiveBinding() -> Binding<Bool> {
        Binding(
            get: { selectedIndex.map { steps[$0].sensitive } ?? false },
            set: { value in
                guard let index = selectedIndex else { return }
                switch WorkflowEditCore.updated(steps[index], sensitive: value) {
                case .success(let step):
                    steps[index] = step
                    errorMessage = nil
                case .failure(let failure):
                    errorMessage = message(failure)
                }
            })
    }

    // MARK: - Actions

    private func move(_ index: Int, by delta: Int) {
        switch WorkflowEditCore.moved(steps, from: index, to: index + delta) {
        case .success(let next):
            steps = next
            errorMessage = nil
        case .failure(let failure):
            errorMessage = message(failure)
        }
    }

    private func delete(_ index: Int) {
        switch WorkflowEditCore.deleted(steps, at: index) {
        case .success(let next):
            steps = next
            if let selected, !next.contains(where: { $0.id == selected }) {
                self.selected = next.indices.contains(index - 1) ? next[index - 1].id : next.first?.id
            }
            errorMessage = nil
        case .failure(let failure):
            errorMessage = message(failure)
        }
    }

    private func insert(_ kind: Workflow.Step.Kind) {
        let step: Workflow.Step
        switch kind {
        case .navigate:
            step = Workflow.Step(kind: .navigate, url: workflow.startURL,
                                 note: String(localized: "Navigate"))
        case .waitFor:
            step = Workflow.Step(kind: .waitFor, note: String(localized: "Wait for the page"))
        case .assert:
            step = Workflow.Step(kind: .assert, selectors: ["body"],
                                 note: String(localized: "Assert something on the page"),
                                 assertion: Workflow.Assertion(type: .selectorExists, expected: nil))
        case .ifCondition:
            step = Workflow.Step(kind: .ifCondition, selectors: ["body"],
                                 note: String(localized: "If the condition holds"),
                                 assertion: Workflow.Assertion(type: .selectorExists, expected: nil))
        case .elseBranch:
            step = Workflow.Step(kind: .elseBranch, note: String(localized: "Otherwise"))
        case .endIf:
            step = Workflow.Step(kind: .endIf, note: String(localized: "End if"))
        case .repeatBlock:
            step = Workflow.Step(kind: .repeatBlock,
                                 note: String(localized: "Repeat the steps below"),
                                 repeatCount: 2)
        case .endRepeat:
            step = Workflow.Step(kind: .endRepeat, note: String(localized: "End repeat"))
        case .openTab:
            step = Workflow.Step(kind: .openTab, url: workflow.startURL,
                                 note: String(localized: "Open a new tab"))
        case .switchTab:
            step = Workflow.Step(kind: .switchTab, value: "main",
                                 note: String(localized: "Switch tab"))
        case .closeTab:
            step = Workflow.Step(kind: .closeTab, note: String(localized: "Close the current tab"))
        case .extract:
            step = Workflow.Step(kind: .extract, selectors: ["body"],
                                 note: String(localized: "Extract into a variable"),
                                 variableName: "value", extractMode: "text")
        default:
            step = Workflow.Step(kind: .key, value: "Enter",
                                 note: String(localized: "Press a key"))
        }
        let index = selectedIndex.map { $0 + 1 } ?? steps.count
        switch WorkflowEditCore.inserted(steps, at: index, step: step) {
        case .success(let next):
            steps = next
            selected = step.id
            errorMessage = nil
        case .failure(let failure):
            errorMessage = message(failure)
        }
    }

    private func save() {
        let prepared = steps.map { step -> Workflow.Step in
            var copy = step
            if copy.kind != .key {
                copy.selectors = WorkflowEditCore.validSelectors(copy.selectors)
            }
            return copy
        }
        if let failure = store.replaceDraft(workflow.id, steps: prepared, inputs: inputs) {
            errorMessage = message(failure)
            return
        }
        onClose(store.workflows.first { $0.id == workflow.id })
    }

    private func message(_ failure: WorkflowEditCore.Failure) -> String {
        switch failure {
        case .indexOutOfRange: String(localized: "That position is out of range.")
        case .invalidSelector: String(localized: "Every click / input / select step needs at least one valid selector.")
        case .missingURL: String(localized: "A navigate step needs a URL.")
        case .invalidURL: String(localized: "A navigate step needs an http(s) URL.")
        case .invalidOpenURL: String(localized: "Open tab step needs an http(s) URL.")
        case .invalidTab: String(localized: "Switch tab needs main or a valid handle name.")
        case .invalidExtract: String(localized: "Extract needs a valid variable name, mode and selector.")
        case .sensitiveValue: String(localized: "Sensitive steps never store a value — the user types it before replay")
        case .kindNotInsertable: String(localized: "You can only insert navigate / wait / key / assert steps by hand.")
        case .invalidAssertion: String(localized: "An assertion step needs a complete assertion.")
        case .invalidRepeatCount: String(localized: "Repeat count must be between 1 and 50.")
        case .invalidFlow: String(localized: "Control-flow blocks are unbalanced or nest too deeply.")
        case .tooManySteps: String(localized: "A workflow holds at most 200 steps.")
        case .lastStep: String(localized: "A workflow needs at least one step.")
        case .tooManyInputs: String(localized: "A workflow holds at most 16 inputs.")
        case .invalidInputName: String(localized: "Input names must start with a letter or underscore and use only letters, digits or underscores (not main).")
        case .duplicateInputName: String(localized: "Input names must be unique.")
        case .sensitiveInputDefault: String(localized: "Sensitive inputs cannot store a default value.")
        case .invalidInputValue: String(localized: "An input value is too long.")
        case .invalidInputDescription: String(localized: "An input description is too long.")
        case .unsupportedInputType: String(localized: "Unsupported input type.")
        case .invalidInputDefault: String(localized: "The default value does not match the input type.")
        case .invalidInputChoices: String(localized: "Enum inputs need 1–32 unique non-empty choices.")
        case .invalidInputRange: String(localized: "Number inputs need a valid minimum/maximum range.")
        case .inputVariableConflict: String(localized: "Input names cannot reuse a step variable name.")
        case .invalidRetryCount: String(localized: "Retry count must be between 0 and 3.")
        case .invalidTimeout: String(localized: "Timeout must be between 1 and 60 seconds.")
        case .timeoutNotAllowed: String(localized: "Timeout is only supported for navigate, open tab and wait steps.")
        case .controlFlowTiming: String(localized: "Control-flow steps cannot have retries or a timeout.")
        }
    }
}

extension Workflow.Step.Kind {
    /// 界面上的类型名（面板 / 编辑器 / 桥回执共用）。
    var label: String {
        switch self {
        case .navigate: String(localized: "navigate")
        case .click: String(localized: "click")
        case .input: String(localized: "input")
        case .select: String(localized: "select")
        case .key: String(localized: "key")
        case .waitFor: String(localized: "wait")
        case .assert: String(localized: "assert")
        case .ifCondition: String(localized: "If condition")
        case .elseBranch: String(localized: "Else")
        case .endIf: String(localized: "End if")
        case .repeatBlock: String(localized: "Repeat")
        case .endRepeat: String(localized: "End repeat")
        case .openTab: String(localized: "Open tab")
        case .switchTab: String(localized: "Switch tab")
        case .closeTab: String(localized: "Close tab")
        case .extract: String(localized: "Extract")
        }
    }
}

extension Workflow.Assertion.Kind {
    var label: String {
        switch self {
        case .textPresent: String(localized: "Text present")
        case .textAbsent: String(localized: "Text absent")
        case .selectorExists: String(localized: "Element exists")
        case .selectorAbsent: String(localized: "Element absent")
        case .titleContains: String(localized: "Title contains")
        case .urlContains: String(localized: "URL contains")
        case .valueEquals: String(localized: "Value equals")
        }
    }
}

#Preview {
    WorkflowStepEditorSheet(
        workflow: Workflow(name: "Sample flow", host: "example.com",
                           startURL: "https://example.com/",
                           steps: [
                               Workflow.Step(kind: .navigate, url: "https://example.com/login",
                                             note: "Open the login page"),
                               Workflow.Step(kind: .click, selectors: ["text:Sign in", "#login"],
                                             note: "Click sign in"),
                               Workflow.Step(kind: .input, selectors: ["#email"],
                                             value: "alice@example.com", note: "Type the email"),
                           ]),
        onClose: { _ in })
}
