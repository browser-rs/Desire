import SwiftUI

/// DPP Studio 目标预览区与校验展示（v0.9.34 F-04；v0.9.44 F-15 选择器候选）。
/// 纯渲染：数据由 Studio / 桥的只读预览与候选扫描提供，按钮只回调。
struct DPPStudioPreviewSection: View {
    /// 单个失败目标的候选推荐状态（只读扫描结果；Use 只由 Sheet 写回草稿）。
    struct CandidateState: Equatable {
        var suggestions: [DPPSelectorCandidateCore.Suggestion] = []
        var reason: String?
        var message: String?
        var busy: Bool = false
        var loaded: Bool = false
    }

    /// 回调聚合（构造参数超过 8 个，遵循 Props in / Callbacks out）。
    struct Actions {
        var onRefresh: () -> Void = {}
        var onHighlight: () -> Void = {}
        var onPick: () -> Void = {}
        var onCopyPicked: () -> Void = {}
        var onSuggestCandidates: (String) -> Void = { _ in }
        var onCopyCandidate: (String) -> Void = { _ in }
        var onUseCandidate: (String, String) -> Void = { _, _ in }
    }

    let result: DPPStudioPreviewService.PreviewResult?
    let busy: Bool
    let message: String?
    let pickedSelector: String?
    let candidateStates: [String: CandidateState]
    let actions: Actions

    init(result: DPPStudioPreviewService.PreviewResult?, busy: Bool, message: String?,
         pickedSelector: String?, candidateStates: [String: CandidateState] = [:],
         actions: Actions) {
        self.result = result
        self.busy = busy
        self.message = message
        self.pickedSelector = pickedSelector
        self.candidateStates = candidateStates
        self.actions = actions
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Text(String(localized: "Target preview (read-only)"))
                    .font(.system(size: 10.5, weight: .medium))
                Spacer()
                Button(String(localized: "Pick Selector")) { actions.onPick() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityIdentifier("dppstudio.pick")
                Button(String(localized: "Refresh Preview")) { actions.onRefresh() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(busy)
                    .accessibilityIdentifier("dppstudio.preview.refresh")
                Button(String(localized: "Highlight")) { actions.onHighlight() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(busy || result == nil)
                    .accessibilityIdentifier("dppstudio.preview.highlight")
            }
            Text(String(localized: "Read-only preview — does not fill, click, submit, or change page data."))
                .font(.system(size: 9.5))
                .foregroundStyle(.tertiary)
                .accessibilityIdentifier("dppstudio.preview.readonly")
            if let pickedSelector, !pickedSelector.isEmpty {
                HStack(spacing: 6) {
                    Text(pickedSelector)
                        .font(.system(size: 10, design: .monospaced))
                        .textSelection(.enabled)
                        .lineLimit(1)
                    Spacer()
                    Button(String(localized: "Copy")) { actions.onCopyPicked() }
                        .buttonStyle(.plain)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("dppstudio.pick.copy")
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(Color(nsColor: .textBackgroundColor).opacity(0.45))
                .clipShape(RoundedRectangle(cornerRadius: 5))
            }
            if let message, !message.isEmpty {
                Label(message, systemImage: "exclamationmark.triangle")
                    .font(.system(size: 10))
                    .foregroundStyle(.orange)
                    .accessibilityIdentifier("dppstudio.preview.message")
            }
            if let result {
                statusBar(result)
                if result.targets.isEmpty {
                    Text(result.pageState == "unsupported"
                         ? String(localized: "Open a regular web page to preview targets.")
                         : String(localized: "No selectors to preview yet."))
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                } else {
                    ScrollView {
                        VStack(spacing: 2) {
                            ForEach(Array(result.targets.enumerated()), id: \.offset) { _, target in
                                targetRow(target)
                            }
                        }
                    }
                    .frame(maxHeight: 120)
                    .padding(4)
                    .background(Color(nsColor: .textBackgroundColor).opacity(0.35))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                }
            } else if busy {
                Text(String(localized: "Checking targets…"))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("dppstudio.preview")
    }

    private func statusBar(_ result: DPPStudioPreviewService.PreviewResult) -> some View {
        let hostText: String = result.urlHost.isEmpty
            ? String(localized: "No active page host")
            : result.urlHost
        var matchText = String(localized: "Host does not match this adapter")
        if result.pageState == "unsupported" {
            matchText = String(localized: "Page not supported for preview")
        } else if result.hostMatched && result.pathMatched {
            matchText = String(localized: "Host and path match this adapter")
        } else if result.hostMatched {
            matchText = String(localized: "Host matches; path is outside this adapter's prefixes")
        }
        let loading = result.pageState == "loading"
            ? String(localized: " · page is still loading") : ""
        let valid = result.protocolValid
            ? "" : String(localized: " · protocol has errors")
        return Text("\(matchText) · \(hostText)\(loading)\(valid)")
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(result.hostMatched && result.pathMatched && result.protocolValid
                             ? Color.secondary : Color.orange)
            .lineLimit(2)
            .accessibilityIdentifier("dppstudio.preview.status")
    }

    @ViewBuilder
    private func targetRow(_ target: DPPStudioValidationCore.TargetResult) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(target.path)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .frame(width: 170, alignment: .leading)
                Text(target.selector)
                    .font(.system(size: 9.5, design: .monospaced))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(stateLabel(target))
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(stateColor(target))
                    .frame(width: 74, alignment: .trailing)
                if let rect = target.rect, target.count == 1 {
                    Text("\(Int(rect.x)),\(Int(rect.y)) \(Int(rect.width))×\(Int(rect.height))")
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(.tertiary)
                        .frame(width: 110, alignment: .trailing)
                }
                if needsSuggestions(target) {
                    let state = candidateStates[target.path]
                    Button(String(localized: "Suggest Selectors")) {
                        actions.onSuggestCandidates(target.path)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .disabled(state?.busy == true)
                    .accessibilityIdentifier("dpp.studio.selectorCandidates.\(target.path)")
                }
            }
            if needsSuggestions(target), let state = candidateStates[target.path] {
                candidateList(path: target.path, state: state)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("dppstudio.target.\(target.path)")
    }

    private func needsSuggestions(_ target: DPPStudioValidationCore.TargetResult) -> Bool {
        switch target.displayState {
        case .missing, .ambiguous, .invalid, .hidden: true
        case .visible: false
        }
    }

    @ViewBuilder
    private func candidateList(path: String,
                               state: CandidateState) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if state.busy {
                Text(String(localized: "Scanning…"))
                    .font(.system(size: 9.5))
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("dpp.studio.selectorCandidates.busy.\(path)")
            } else if let message = state.message, !message.isEmpty {
                Label(message, systemImage: "exclamationmark.triangle")
                    .font(.system(size: 9.5))
                    .foregroundStyle(.orange)
                    .accessibilityIdentifier("dpp.studio.selectorCandidates.message.\(path)")
            } else if state.loaded {
                if state.suggestions.isEmpty {
                    Text(String(localized: "No stable attributes found — refusing to guess nth-child."))
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("dpp.studio.selectorCandidates.empty.\(path)")
                } else {
                    Text(String(localized: "Suggestions"))
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    ForEach(Array(state.suggestions.prefix(DPPSelectorCandidateCore.maxCandidates).enumerated()),
                            id: \.offset) { index, suggestion in
                        candidateRow(path: path, index: index, suggestion: suggestion)
                    }
                }
            }
        }
        .padding(.leading, 8)
    }

    private func candidateRow(path: String, index: Int,
                              suggestion: DPPSelectorCandidateCore.Suggestion) -> some View {
        HStack(spacing: 5) {
            Text(suggestion.selector)
                .font(.system(size: 9.5, design: .monospaced))
                .textSelection(.enabled)
                .lineLimit(1)
                .truncationMode(.middle)
            Text(scoreAndReasons(suggestion))
                .font(.system(size: 9))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 2)
            Button(String(localized: "Copy")) {
                actions.onCopyCandidate(suggestion.selector)
            }
            .buttonStyle(.plain)
            .font(.system(size: 9.5))
            .foregroundStyle(.secondary)
            .accessibilityIdentifier("dpp.studio.selectorCandidate.copy.\(path).\(index)")
            Button(String(localized: "Use")) {
                actions.onUseCandidate(path, suggestion.selector)
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
            .accessibilityIdentifier("dpp.studio.selectorCandidate.use.\(path).\(index)")
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 2)
        .background(Color(nsColor: .textBackgroundColor).opacity(0.4))
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("dpp.studio.selectorCandidate.\(path).\(index)")
    }

    private func scoreAndReasons(_ suggestion: DPPSelectorCandidateCore.Suggestion) -> String {
        let score = String(format: String(localized: "Score %lld"), Int64(suggestion.score))
        let reasons = suggestion.reasons
            .filter { $0 != "visible" }
            .joined(separator: " · ")
        return reasons.isEmpty ? score : "\(score) · \(reasons)"
    }

    private func stateLabel(_ target: DPPStudioValidationCore.TargetResult) -> String {
        switch target.displayState {
        case .invalid: String(localized: "Invalid")
        case .missing: String(localized: "Missing")
        case .ambiguous: String(localized: "Multiple ×\(target.count)")
        case .visible: String(localized: "Visible ×\(target.count)")
        case .hidden: String(localized: "Hidden ×\(target.count)")
        }
    }

    private func stateColor(_ target: DPPStudioValidationCore.TargetResult) -> Color {
        switch target.displayState {
        case .visible: .green
        case .ambiguous, .hidden: .orange
        case .missing, .invalid: .red
        }
    }
}

/// 校验诊断 + 修复建议 + 只读动作计划的渲染（Studio 与快照共用）。
struct DPPStudioDiagnosticsView: View {
    let diagnostics: [DPPStudioValidationCore.Diagnostic]
    let actionPlans: [DPPStudioValidationCore.ActionPlan]
    let suggestions: [DPPStudioRepairCore.Suggestion]
    let repairMessage: String?
    let onApplySuggestion: ((DPPStudioRepairCore.Suggestion) -> Void)?

    init(diagnostics: [DPPStudioValidationCore.Diagnostic],
         actionPlans: [DPPStudioValidationCore.ActionPlan],
         suggestions: [DPPStudioRepairCore.Suggestion] = [],
         repairMessage: String? = nil,
         onApplySuggestion: ((DPPStudioRepairCore.Suggestion) -> Void)? = nil) {
        self.diagnostics = diagnostics
        self.actionPlans = actionPlans
        self.suggestions = suggestions
        self.repairMessage = repairMessage
        self.onApplySuggestion = onApplySuggestion
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            if !diagnostics.isEmpty {
                Text(String(localized: "Validation: \(errors) error(s) · \(warnings) warning(s)"))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(errors > 0 ? .red : .secondary)
                    .accessibilityIdentifier("dppstudio.diagnostics.summary")
                ForEach(Array(diagnostics.enumerated()), id: \.offset) { index, diagnostic in
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Image(systemName: icon(diagnostic.severity))
                            .font(.system(size: 9))
                            .foregroundStyle(color(diagnostic.severity))
                        Text(diagnostic.path)
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Text(diagnostic.message)
                            .font(.system(size: 10))
                            .lineLimit(2)
                        Spacer(minLength: 0)
                        Text(diagnostic.code)
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(.tertiary)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("dppstudio.diagnostic.\(index)")
                }
            }
            if !suggestions.isEmpty {
                Text(String(localized: "Repair suggestions"))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("dppstudio.repair.summary")
                ForEach(Array(suggestions.enumerated()), id: \.offset) { index, suggestion in
                    suggestionRow(suggestion, index: index)
                }
            }
            if let repairMessage, !repairMessage.isEmpty {
                Label(repairMessage, systemImage: "checkmark.circle")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("dppstudio.repair.message")
            }
            if !actionPlans.isEmpty {
                Text(String(localized: "Declared actions (preview only, never executed here)"))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                ForEach(Array(actionPlans.prefix(4).enumerated()), id: \.offset) { _, plan in
                    let risk = plan.danger ? String(localized: "danger") : (plan.effects ?? "local")
                    Text("\(plan.name) · \(risk) · \(plan.steps.count) step(s)")
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
    }

    @ViewBuilder
    private func suggestionRow(_ suggestion: DPPStudioRepairCore.Suggestion,
                               index: Int) -> some View {
        if suggestion.kind == .autoFix {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Image(systemName: "gearshape")
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text(suggestion.title)
                        .font(.system(size: 10))
                        .lineLimit(2)
                    Text(suggestion.detail)
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
                Button(String(localized: "Apply safe fix")) {
                    onApplySuggestion?(suggestion)
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .accessibilityIdentifier("dppstudio.repair.apply.\(index)")
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("dppstudio.repair.suggestion.\(index)")
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Image(systemName: "pencil")
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text(suggestion.title)
                        .font(.system(size: 10))
                        .lineLimit(2)
                    Text(suggestion.detail)
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(Text(verbatim: "\(suggestion.title). \(suggestion.detail)"))
            .accessibilityIdentifier("dppstudio.repair.suggestion.\(index)")
        }
    }

    private var errors: Int { diagnostics.filter { $0.severity == .error }.count }
    private var warnings: Int { diagnostics.filter { $0.severity == .warning }.count }

    private func icon(_ severity: DPPStudioValidationCore.Severity) -> String {
        switch severity {
        case .error: "xmark.octagon"
        case .warning: "exclamationmark.triangle"
        case .info: "info.circle"
        }
    }

    private func color(_ severity: DPPStudioValidationCore.Severity) -> Color {
        switch severity {
        case .error: .red
        case .warning: .orange
        case .info: .secondary
        }
    }
}

/// 离屏快照 fixture：固定诊断/目标行，数据在 init 备好，不访问页面/Store。
struct DPPStudioValidationFixtureView: View {
    private let diagnostics: [DPPStudioValidationCore.Diagnostic]
    private let plans: [DPPStudioValidationCore.ActionPlan]
    private let result: DPPStudioPreviewService.PreviewResult

    init() {
        diagnostics = [
            .init(severity: .error, code: "field-selector-empty",
                  path: "views.detail.salary", message: "Field selector is empty."),
            .init(severity: .warning, code: "decode-warning",
                  path: "protocol.warnings[0]", message: "Unknown field ignored."),
        ]
        plans = [.init(name: "opsRefresh", effects: "local", danger: false,
                       steps: [.init(index: 1, action: "click", target: ".refresh",
                                     value: nil, note: nil)])]
        let refs: [(String, DPPStudioValidationCore.TargetRole, String, Int, Int, DPPStudioValidationCore.Rect?)] = [
            ("views.list.item", .viewItem, ".job-card", 4, 4,
             .init(x: 12, y: 40, width: 320, height: 84)),
            ("views.list.title", .field, ".job-title", 4, 4,
             .init(x: 20, y: 48, width: 200, height: 18)),
            ("views.detail.salary", .field, ".salary", 0, 0, nil),
            ("views.detail.bad", .field, "[[bad", 0, 0, nil),
            ("signals.loading", .signal, ".spinner", 2, 0, nil),
        ]
        var targets: [DPPStudioValidationCore.TargetResult] = []
        for (index, item) in refs.enumerated() {
            let ref = DPPStudioValidationCore.SelectorRef(path: item.0, role: item.1, selector: item.2)
            let error: String? = index == 3 ? "invalid-selector" : nil
            targets.append(DPPStudioValidationCore.targetResult(
                ref: ref, count: item.3, visibleCount: item.4, rect: item.5, error: error))
        }
        result = DPPStudioPreviewService.PreviewResult(
            urlHost: "acme.example", hostMatched: true, pathMatched: true,
            pageState: "ready", protocolValid: false, targets: targets, truncated: false)
    }

    var body: some View {
        SettingsContainer {
            VStack(alignment: .leading, spacing: 12) {
                DPPStudioDiagnosticsView(diagnostics: diagnostics, actionPlans: plans)
                DPPStudioPreviewSection(
                    result: result, busy: false, message: nil, pickedSelector: ".job-title",
                    actions: .init())
            }
            .padding(14)
        }
        .frame(width: 660, height: 480)
    }
}
