import AppKit
import SwiftUI
import WebKit

/// 打开 DPP Studio 的请求（运营页/设置页共用）。
struct DPPStudioRequest: Identifiable {
    let id = UUID()
    var host: String?
    var platform: String?
}

/// v0.9.46 F-18：Studio 校验区的只读 Action 参数契约行。
private struct ActionContractRow: Identifiable, Equatable {
    let id: String
    let name: String
    let params: [String]

    init(name: String, params: [String]) {
        self.id = name
        self.name = name
        self.params = params
    }
}

/// DPP Studio（v0.8.3）：自定义运营适配包的创作台。
///
/// 流程：模板/已装包 → 编辑协议 JSON → 校验（结构 + `ops/1` 安全契约）→
/// 在当前标签页上**试抽取**（只读）→ 保存为**禁用草稿**（默认）→ 用户显式启用。
///
/// 边界：
/// - 测试只做只读抽取，**不执行任何动作**（compose/publish/reply 都不试跑）；
/// - 保存默认禁用：适配包会真实参与解析与动作，启用必须是用户的显式动作；
/// - 页面原生声明优先——这里做的是"站点没接入时的补空白"。
struct DPPStudioSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var adapters = DPPAdapterStore.shared
    @ObservedObject private var selectorHealth = DPPSelectorHealthStore.shared

    let initialHost: String?
    let initialPlatform: String?
    private let draftDisabled: Bool

    @State private var name = ""
    @State private var hosts = ""
    @State private var pathPrefixes = ""
    @State private var notes = ""
    @State private var bodyText = ""
    @State private var errors: [String] = []
    @State private var warnings: [String] = []
    // v0.9.34 F-04：结构化诊断/只读预览/验证指纹（verifiedAt 只在预览通过后写）
    @State private var diagnostics: [DPPStudioValidationCore.Diagnostic] = []
    @State private var actionPlans: [DPPStudioValidationCore.ActionPlan] = []
    @State private var actionContractRows: [ActionContractRow] = []
    @State private var trialPlans: [String: DPPStudioActionPlanCore.Plan] = [:]
    @State private var trialReceipt: DPPStudioActionPlanCore.Receipt?
    @State private var trialMessage: String?
    @State private var trialRunning: String?
    // v0.9.36 F-07：一次审批的受控本地执行（prepare → 确认 sheet → execute）
    @State private var executionPlan: DPPStudioExecutionCore.Plan?
    @State private var executionSheetAction = ""
    @State private var showExecutionSheet = false
    @State private var executionMessage: String?
    @State private var executionReceipt: DPPStudioExecutionCore.Receipt?
    @State private var executionBusy = false
    @State private var showExecutionHistory = false
    @State private var showSelectorHealth = false
    @State private var validationReport = DPPStudioValidationCore.Report()
    // v0.9.43 F-14：只读校验建议 + 内存草稿安全补丁（不保存/不安装）
    @State private var repairSuggestions: [DPPStudioRepairCore.Suggestion] = []
    @State private var repairMessage: String?
    @State private var previewResult: DPPStudioPreviewService.PreviewResult?
    @State private var previewBusy = false
    @State private var previewMessage: String?
    @State private var pickedSelector: String?
    // v0.9.44 F-15：失败目标的只读候选推荐（不自动改草稿/Store/页面）
    @State private var candidateStates: [String: DPPStudioPreviewSection.CandidateState] = [:]
    @State private var verifiedFingerprint: String?
    @State private var verifiedAtStamp: Date?
    @State private var testView = ""
    @State private var testOutput: String?
    @State private var captureRows: [DPPFormsCaptureCore.Row] = []
    @State private var captureStatus: String?
    @State private var saveNote: String?
    @State private var enableAfterSave = false
    // 下载规则（v0.8.79 批 3）：JSON 是唯一真相，表单是受控字段的投影；
    // 编辑前的规则另存一份——改一个连接数不该清掉站点学到的实测画像。
    @State private var downloadEnabled = false
    @State private var downloadDraft = DPPDownloadRulesDraft()
    @State private var downloadEditingJSON = false
    @State private var downloadJSON = "{}"
    @State private var downloadMeasured: String?
    @State private var loadedDownload: DPPDownloadRules?
    @State private var downloadErrors: [String] = []
    // v0.9.45 F-16：本地草稿恢复/自动保存/保存前审查（previewAdapter 模式禁用）
    @State private var draftBaseName = ""
    @State private var draftInitialHost = ""
    @State private var draftBaseFingerprint: String?
    @State private var draftReady = false
    @State private var lastSavedDraftHash: String?
    @State private var draftDirty = false
    @State private var draftSavedAt: Date?
    @State private var draftSaveError: String?
    @State private var draftRestored = false
    @State private var draftSummaryText: String?
    @State private var resumeDraftCandidate: DPPStudioDraftCore.Draft?
    @State private var autosaveTask: Task<Void, Never>?
    @State private var showDraftReview = false
    @State private var pendingDraftReview: DPPStudioDraftReviewSheet.Context?
    @State private var showDraftLibrary = false
    @Environment(\.scenePhase) private var scenePhase

    init(initialHost: String? = nil, initialPlatform: String? = nil) {
        self.initialHost = initialHost
        self.initialPlatform = initialPlatform
        self.draftDisabled = false
    }

    /// 快照/预览入口（v0.8.79 批 3）：离屏 `NSHostingView` 不触发 `onAppear`，
    /// prefill 不会跑——把一份适配器直接播种进表单，快照里才看得见下载规则区。
    init(previewAdapter: DPPAdapter, initialHost: String? = nil) {
        self.initialHost = initialHost
        self.initialPlatform = nil
        self.draftDisabled = true
        _draftInitialHost = State(initialValue: initialHost ?? "")
        _name = State(initialValue: previewAdapter.name)
        _hosts = State(initialValue: previewAdapter.hosts.joined(separator: ", "))
        _pathPrefixes = State(initialValue: previewAdapter.pathPrefixes.joined(separator: ", "))
        _notes = State(initialValue: previewAdapter.notes)
        _bodyText = State(initialValue: Self.prettyJSON(previewAdapter.protocolBody))
        _downloadEnabled = State(initialValue: previewAdapter.download != nil)
        _downloadDraft = State(initialValue: DPPDownloadRulesEditing.draft(from: previewAdapter.download))
        _downloadJSON = State(initialValue: previewAdapter.download.map(DPPDownloadRulesEditing.json) ?? "{}")
        _downloadMeasured = State(initialValue: DPPDownloadRulesEditing.measuredSummary(previewAdapter.download?.measured))
        _loadedDownload = State(initialValue: previewAdapter.download)
        _testView = State(initialValue: previewAdapter.protocolBody.views.keys.sorted().first ?? "")
        _verifiedAtStamp = State(initialValue: previewAdapter.verifiedAt)
        _verifiedFingerprint = State(initialValue: previewAdapter.verifiedAt == nil ? nil :
            DPPStudioValidationCore.fingerprint(
                protocol: previewAdapter.protocolBody, name: previewAdapter.name,
                hosts: previewAdapter.hosts, pathPrefixes: previewAdapter.pathPrefixes))
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "hammer",
            title: String(localized: "DPP Studio"),
            subtitle: String(localized: "Author a custom adapter for a site that doesn't declare DPP. Saved disabled — enable it yourself after review."),
            width: 660,
            height: 780,
            actions: {
                if let host = initialHost, !host.isEmpty {
                    Text(host)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.tertiary)
                }
                if !draftDisabled {
                    Button(String(localized: "Drafts…")) { showDraftLibrary = true }
                        .controlSize(.small)
                        .accessibilityIdentifier("dppstudio.drafts.open")
                }
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    draftBanner
                    form
                    HStack(spacing: 8) {
                        Button(String(localized: "Load Ops Template")) { loadTemplate() }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        Button(String(localized: "Load Installed Adapter")) { loadInstalled() }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(adapters.adapters.isEmpty)
                        Button(String(localized: "Format JSON")) { formatJSON() }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        Spacer()
                        Button(String(localized: "Validate")) { validateNow() }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }
                    TextEditor(text: $bodyText)
                        .font(.system(size: 11, design: .monospaced))
                        .frame(minHeight: 180)
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(Color(nsColor: .separatorColor).opacity(0.5), lineWidth: 0.5)
                        )
                    validationBlock
                    previewBlock
                    testBlock
                    formsCaptureBlock
                    downloadBlock
                    draftStatusBlock
                }
            },
            footer: { footerContent }
        )
        .onAppear(perform: prefill)
        .sheet(isPresented: $showExecutionHistory) {
            DPPStudioReceiptHistorySheet()
        }
        .sheet(isPresented: $showSelectorHealth) {
            DPPSelectorHealthSheet(adapterName: name)
        }
        .sheet(isPresented: $showExecutionSheet) {
            if let executionPlan {
                DPPStudioExecutionSheet(
                    actionName: executionSheetAction,
                    plan: executionPlan,
                    onApprove: { approveAndExecuteExecution() },
                    onCancel: {
                        executionMessage = String(localized: "One-time local run cancelled")
                        showExecutionSheet = false
                    })
            }
        }
        .sheet(isPresented: $showDraftReview) {
            if let context = pendingDraftReview {
                DPPStudioDraftReviewSheet(
                    context: context,
                    onCancel: {
                        showDraftReview = false
                        pendingDraftReview = nil
                    },
                    onConfirm: {
                        showDraftReview = false
                        pendingDraftReview = nil
                        saveDraft()
                    })
            }
        }
        .sheet(isPresented: $showDraftLibrary) {
            DPPStudioDraftLibrarySheet(
                currentKey: draftKeyIfTracked(),
                onOpen: { key in
                    showDraftLibrary = false
                    openDraftFromLibrary(key: key)
                },
                onDeleted: { deletedKey in
                    if deletedKey == draftKeyIfTracked() { clearDraftTrackingAfterDelete() }
                })
        }
        .onChange(of: name) { _, _ in draftFieldsChanged() }
        .onChange(of: hosts) { _, _ in draftFieldsChanged() }
        .onChange(of: pathPrefixes) { _, _ in draftFieldsChanged() }
        .onChange(of: notes) { _, _ in draftFieldsChanged() }
        .onChange(of: bodyText) { _, _ in draftFieldsChanged() }
        .onChange(of: downloadEnabled) { _, _ in draftFieldsChanged() }
        .onChange(of: downloadDraft) { _, _ in draftFieldsChanged() }
        .onChange(of: downloadJSON) { _, _ in draftFieldsChanged() }
        .onChange(of: downloadEditingJSON) { _, _ in draftFieldsChanged() }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { flushDraftNow() }
        }
        .onDisappear {
            autosaveTask?.cancel()
            autosaveTask = nil
            flushDraftNow()
            if let tab = TabSessionCoordinator.shared.activeTabManager?.selectedTab {
                tab.browser.onDPPStudioPick = nil
                if tab.browser.elementPickIntent == .dppStudio {
                    tab.browser.elementPickIntent = .block
                    tab.browser.webView.evaluateJavaScript(
                        "if (window.__desirePickerTeardown) window.__desirePickerTeardown();",
                        completionHandler: nil)
                }
            }
        }
    }

    // MARK: - Sections


    private var form: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                labeledField(String(localized: "Name"), text: $name, width: 170)
                labeledField(String(localized: "Hosts (comma separated)"), text: $hosts, width: 250)
                labeledField(String(localized: "Path prefixes"), text: $pathPrefixes, width: 180)
            }
            labeledField(String(localized: "Notes"), text: $notes, width: 640)
        }
    }

    private func labeledField(_ title: String, text: Binding<String>, width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 9.5))
                .foregroundStyle(.secondary)
            TextField("", text: text)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 11))
                .frame(width: width)
        }
    }

    @ViewBuilder
    private var validationBlock: some View {
        if !diagnostics.isEmpty || !actionPlans.isEmpty || !actionContractRows.isEmpty
            || !repairSuggestions.isEmpty || repairMessage != nil {
            VStack(alignment: .leading, spacing: 6) {
                DPPStudioDiagnosticsView(
                    diagnostics: diagnostics, actionPlans: actionPlans,
                    suggestions: repairSuggestions, repairMessage: repairMessage,
                    onApplySuggestion: { applyRepair($0) })
                if !actionPlans.isEmpty {
                    DPPStudioActionPlanSection(
                        plans: actionPlans, trialPlans: trialPlans,
                        receipt: trialReceipt, message: trialMessage,
                        runningAction: trialRunning,
                        onTrial: { action in runTrial(action) },
                        onExecute: { action in prepareExecution(action) })
                }
                if let executionMessage {
                    Text(executionMessage)
                        .font(.system(size: 9.5))
                        .foregroundStyle(executionReceipt?.ok == true ? Color.secondary : Color.orange)
                        .accessibilityIdentifier("dppstudio.execute.message")
                }
                if let receipt = executionReceipt {
                    Text(String(localized: "Local run: \(receipt.ok ? "ok" : "blocked") · \(receipt.code ?? "none") · postcondition \(receipt.postcondition)"))
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(receipt.ok ? Color.secondary : Color.orange)
                        .accessibilityIdentifier("dppstudio.execute.receipt")
                }
                Button(String(localized: "Execution History…")) {
                    showExecutionHistory = true
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .accessibilityIdentifier("dppstudio.history.open")
                if !actionContractRows.isEmpty {
                    // v0.9.46 F-18：只读参数契约摘要，供作者对照 required/typed 参数。
                    VStack(alignment: .leading, spacing: 2) {
                        Text(String(localized: "Action Contract"))
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                        ForEach(actionContractRows) { row in
                            HStack(alignment: .top, spacing: 6) {
                                Text(row.name)
                                    .font(.system(size: 9.5, design: .monospaced))
                                Text(row.params.isEmpty
                                     ? String(localized: "no parameters")
                                     : row.params.joined(separator: "  "))
                                    .font(.system(size: 9.5, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .accessibilityIdentifier("dppstudio.actionContract")
                }
            }
        } else if !errors.isEmpty || !warnings.isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                ForEach(errors, id: \.self) { error in
                    Label(error, systemImage: "xmark.octagon")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.red)
                }
                ForEach(warnings.prefix(6), id: \.self) { warning in
                    Label(warning, systemImage: "exclamationmark.triangle")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.orange)
                }
            }
        }
    }

    private var latestSavedHealth: DPPSelectorHealthCore.Snapshot? {
        selectorHealth.entries(for: name).first
    }

    private func healthCountsText(_ counts: DPPSelectorHealthCore.Counts) -> String {
        String(format: String(localized: "%lld visible · %lld hidden · %lld ambiguous · %lld missing · %lld invalid"),
               Int64(counts.visible), Int64(counts.hidden), Int64(counts.ambiguous),
               Int64(counts.missing), Int64(counts.invalid))
    }

    private var previewBlock: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                if let latest = latestSavedHealth {
                    Image(systemName: "waveform.path.ecg")
                        .font(.system(size: 10)).foregroundStyle(.tint)
                    Text(String(format: String(localized: "Last saved health: %@ · %@"),
                                latest.capturedAt.formatted(.dateTime.month().day().hour().minute()),
                                healthCountsText(latest.counts)))
                        .font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
                        .accessibilityIdentifier("dpp.selectorHealth.summary")
                }
                Spacer()
                Button(String(localized: "View Selector Health…")) {
                    showSelectorHealth = true
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityIdentifier("dpp.selectorHealth.open")
            }
            DPPStudioPreviewSection(
                result: previewResult, busy: previewBusy, message: previewMessage,
                pickedSelector: pickedSelector,
                candidateStates: candidateStates,
                actions: .init(
                    onRefresh: { refreshPreview(highlight: false) },
                    onHighlight: { refreshPreview(highlight: true) },
                    onPick: { startSelectorPick() },
                    onCopyPicked: { copyPickedSelector() },
                    onSuggestCandidates: { suggestSelectors(for: $0) },
                    onCopyCandidate: { copySelectorText($0) },
                    onUseCandidate: { path, selector in
                        useCandidate(path: path, selector: selector)
                    }))
        }
    }

    private var testBlock: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Text(String(localized: "Test extraction (read-only)"))
                    .font(.system(size: 10.5, weight: .medium))
                if !viewNames.isEmpty {
                    Picker("", selection: $testView) {
                        ForEach(viewNames, id: \.self) { Text($0).tag($0) }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(width: 180)
                }
                Button(String(localized: "Run on Current Tab")) { runTest() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(viewNames.isEmpty)
                Spacer()
            }
            if let testOutput {
                ScrollView {
                    Text(testOutput)
                        .font(.system(size: 10.5, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: 110)
                .padding(6)
                .background(Color(nsColor: .textBackgroundColor).opacity(0.6))
                .clipShape(RoundedRectangle(cornerRadius: 6))
            } else {
                Text(String(localized: "Read-only: the studio never runs compose/publish/reply actions. It only counts items and prints the first few field values."))
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
            }
        }
    }

    /// 表单字段采集（v0.9.6 件 ⑩）：把页面可见表单控件收成 `formFields` 视图，
    /// 敏感/禁用默认不选；JSON 仍是唯一真相（这里只改写 bodyText）。
    private var formsCaptureBlock: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Text(String(localized: "Form fields"))
                    .font(.system(size: 10.5, weight: .medium))
                Button(String(localized: "Capture This Page's Form")) { captureForm() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                Spacer()
                if let captureStatus {
                    Text(captureStatus)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            if captureRows.isEmpty {
                Text(String(localized: "Reads visible inputs, selects and checkboxes into a “formFields” view. Sensitive and read-only fields stay off; values are read live by pageExtract."))
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
            } else {
                ScrollView {
                    VStack(spacing: 3) {
                        ForEach($captureRows) { $row in
                            HStack(spacing: 6) {
                                Toggle("", isOn: $row.include)
                                    .toggleStyle(.checkbox)
                                    .labelsHidden()
                                TextField("key", text: $row.key)
                                    .textFieldStyle(.roundedBorder)
                                    .frame(width: 110)
                                TextField("selector", text: $row.selector)
                                    .textFieldStyle(.roundedBorder)
                                Text(row.kind)
                                    .font(.system(size: 9.5, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 58, alignment: .leading)
                                if let reason = row.excludedReason {
                                    Text(reason)
                                        .font(.system(size: 9))
                                        .foregroundStyle(.orange)
                                }
                            }
                            .font(.system(size: 10))
                        }
                    }
                }
                .frame(height: 108)
                HStack {
                    Spacer()
                    Button(String(localized: "Add to Protocol")) { addCapturedFields() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
            }
        }
        .padding(8)
        .background(Color(nsColor: .textBackgroundColor).opacity(0.35))
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }

    private func captureForm() {
        guard let webView = TabSessionCoordinator.shared.activeTabManager?
            .selectedTab?.browser.webView else {
            captureStatus = String(localized: "No active browser tab.")
            return
        }
        captureStatus = String(localized: "Capturing…")
        webView.evaluateJavaScript(Self.captureScript) { value, error in
            Task { @MainActor in
                if let error {
                    captureStatus = "JS error: \(error.localizedDescription)"
                    return
                }
                guard let text = value as? String else {
                    captureStatus = String(localized: "The page returned no fields.")
                    return
                }
                let captured = DPPFormsCaptureCore.parse(text)
                captureRows = DPPFormsCaptureCore.rows(from: captured)
                let selectable = captureRows.filter(\.include).count
                captureStatus = captureRows.isEmpty
                    ? String(localized: "No fillable fields found.")
                    : String(format: String(localized: "%lld field(s), %lld selectable."),
                             captureRows.count, selectable)
            }
        }
    }

    private func addCapturedFields() {
        guard let proto = tryDecode() else { return }
        let entries = DPPFormsCaptureCore.fieldEntries(from: captureRows)
        guard !entries.isEmpty else {
            captureStatus = String(localized: "Select at least one field first.")
            return
        }
        var fields: [String: DesireProtocol.FieldSpec] = [:]
        for (key, entry) in entries {
            fields[key] = DesireProtocol.FieldSpec(
                expression: entry.selector, type: entry.type, prop: entry.prop)
        }
        var updated = proto
        updated.views["formFields"] = DesireProtocol.ProtocolView(item: "form", fields: fields)
        bodyText = prettyProtocol(updated)
        testView = "formFields"
        captureStatus = String(format: String(localized: "Added %lld field(s) to “formFields”."),
                               entries.count)
        validateNow()
    }

    /// 只读采集脚本：可见性/敏感词与 form-fill-edit.js 同口径；selector 优先 #id，
    /// 否则从最近的 #id 祖先往下用 nth-of-type 拼。
    private static let captureScript = """
    (function(){
      var WORDS = ['password','passwd','pwd','credit','card','cvv','cvc','otp',
                   'one-time','verification','secret','token','captcha','pin'];
      function sensitive(el){
        var type=(el.getAttribute('type')||'text').toLowerCase();
        if(type==='password'||type==='hidden'||type==='file'||type==='submit'
           ||type==='button'||type==='reset'||type==='image') return true;
        var auto=(el.getAttribute('autocomplete')||'').toLowerCase();
        var tokens=auto.split(/[\\s,]+/);
        for(var i=0;i<tokens.length;i++){
          var t=tokens[i];
          if(t==='cc-number'||t==='cc-csc'||t==='current-password'
             ||t==='new-password'||t==='one-time-code') return true;
        }
        var hints=[el.name,el.id,el.getAttribute('placeholder')||'',
                   el.getAttribute('aria-label')||''].join(' ').toLowerCase();
        for(var w=0;w<WORDS.length;w++){ if(hints.indexOf(WORDS[w])>=0) return true; }
        return false;
      }
      function labelOf(el){
        var label='';
        if(el.labels&&el.labels.length>0){label=el.labels[0].innerText||'';}
        if(!label&&el.closest){var host=el.closest('label');if(host){label=host.innerText||'';}}
        if(!label){label=el.getAttribute('aria-label')||el.getAttribute('placeholder')||'';}
        return label.trim().replace(/\\s+/g,' ').substring(0,80);
      }
      function selectorOf(el){
        if(el.id) return '#'+CSS.escape(el.id);
        var parts=[]; var node=el;
        while(node&&node.nodeType===1&&node!==document.body){
          if(node.id){parts.unshift('#'+CSS.escape(node.id));break;}
          var tag=node.tagName.toLowerCase();
          var idx=1,sib=node;
          while((sib=sib.previousElementSibling)){if(sib.tagName===node.tagName)idx++;}
          parts.unshift(tag+':nth-of-type('+idx+')');
          node=node.parentElement;
        }
        return parts.join(' > ');
      }
      var out=[];
      var all=document.querySelectorAll('input,textarea,select');
      for(var i=0;i<all.length&&out.length<60;i++){
        var el=all[i];
        var type=(el.getAttribute('type')||'text').toLowerCase();
        if(['hidden','file','submit','button','reset','image'].indexOf(type)>=0) continue;
        var rect=el.getBoundingClientRect();
        if(rect.width<2||rect.height<2) continue;
        var kind=el.tagName==='SELECT'?'select':
          (el.tagName==='TEXTAREA'?'textarea':
          (type==='checkbox'?'checkbox':(type==='radio'?'radio':'text')));
        out.push({selector:selectorOf(el), name:(el.name||el.id||'').trim(),
                  label:labelOf(el), kind:kind, sensitive:sensitive(el),
                  disabled:!!el.disabled||!!el.readOnly});
      }
      return JSON.stringify({fields:out});
    })()
    """

    /// 下载规则（v0.8.79 批 3）：字段表单与 JSON 两个入口，JSON 为唯一真相。
    /// 只有"这个适配器管下载"时才展示；实测画像是只读的（引擎回写，不在这里改）。
    @ViewBuilder
    private var downloadBlock: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Toggle(String(localized: "Download rules for this site"), isOn: $downloadEnabled)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11, weight: .medium))
                Spacer()
                if downloadEnabled {
                    Toggle(String(localized: "Edit as JSON"), isOn: downloadJSONModeBinding)
                        .toggleStyle(.checkbox)
                        .font(.system(size: 10.5))
                }
            }
            if downloadEnabled {
                if downloadEditingJSON {
                    TextEditor(text: $downloadJSON)
                        .font(.system(size: 10.5, design: .monospaced))
                        .frame(height: 104)
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(Color(nsColor: .separatorColor).opacity(0.5), lineWidth: 0.5)
                        )
                } else {
                    downloadFields
                }
                if !downloadErrors.isEmpty {
                    ForEach(downloadErrors, id: \.self) { error in
                        Label(error, systemImage: "xmark.octagon")
                            .font(.system(size: 10))
                            .foregroundStyle(.red)
                    }
                }
                if let downloadMeasured {
                    Text(downloadMeasured)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(8)
        .background(Color(nsColor: .textBackgroundColor).opacity(0.35))
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }

    private var downloadFields: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                labeledField(String(localized: "Extract (regex or selector)"), text: $downloadDraft.detail, width: 360)
                pickerField(String(localized: "Per page"), selection: $downloadDraft.perPage, width: 92, options: [
                    ("", String(localized: "Automatic")),
                    ("one", String(localized: "One")),
                    ("many", String(localized: "Many")),
                ])
                pickerField(String(localized: "Method"), selection: $downloadDraft.engine, width: 110, options: [
                    ("", String(localized: "Automatic")),
                    ("parallel", String(localized: "Parallel")),
                    ("ffmpeg", "FFmpeg"),
                    ("builtin", String(localized: "Built-in")),
                ])
            }
            HStack(spacing: 8) {
                labeledField(String(localized: "Connections"), text: $downloadDraft.connections, width: 70)
                labeledField(String(localized: "Token minutes"), text: $downloadDraft.tokenMinutes, width: 70)
                Spacer()
                Button(String(localized: "Add exclude")) { downloadDraft.exclude.append("") }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
            ForEach(Array(downloadDraft.exclude.enumerated()), id: \.offset) { index, _ in
                HStack(spacing: 6) {
                    TextField("", text: Binding(
                        get: { index < downloadDraft.exclude.count ? downloadDraft.exclude[index] : "" },
                        set: { if index < downloadDraft.exclude.count { downloadDraft.exclude[index] = $0 } }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 10.5, design: .monospaced))
                    Button {
                        if index < downloadDraft.exclude.count { downloadDraft.exclude.remove(at: index) }
                    } label: {
                        Image(systemName: "minus.circle")
                            .font(.system(size: 11))
                            .foregroundStyle(.red.opacity(0.7))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func pickerField(_ title: String, selection: Binding<String>, width: CGFloat,
                             options: [(String, String)]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 9.5))
                .foregroundStyle(.secondary)
            Picker("", selection: selection) {
                ForEach(options, id: \.0) { option in
                    Text(option.1).tag(option.0)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .frame(width: width)
        }
    }

    /// JSON 模式切换：进 JSON 先由表单渲染（JSON 是它的序列化形态）；回表单要能
    /// 解析——解析失败就留在 JSON 模式并把错误亮出来，不吞掉用户刚写的文本。
    private var downloadJSONModeBinding: Binding<Bool> {
        Binding(
            get: { downloadEditingJSON },
            set: { wantsJSON in
                if wantsJSON {
                    let built = DPPDownloadRulesEditing.rules(from: downloadDraft, preserving: loadedDownload)
                    downloadErrors = built.errors
                    downloadJSON = DPPDownloadRulesEditing.json(built.rules)
                    downloadEditingJSON = true
                } else {
                    let parsed = DPPDownloadRulesEditing.parse(json: downloadJSON)
                    if let rules = parsed.rules {
                        downloadDraft = DPPDownloadRulesEditing.draft(from: rules)
                        downloadErrors = DPPDownloadRulesEditing.validate(rules)
                        downloadEditingJSON = false
                    } else if let error = parsed.error {
                        downloadErrors = [error]
                    } else {
                        downloadDraft = DPPDownloadRulesDraft()
                        downloadErrors = []
                        downloadEditingJSON = false
                    }
                }
            }
        )
    }

    // MARK: - Draft UI (v0.9.45 F-16)

    @ViewBuilder
    private var draftBanner: some View {
        if !draftDisabled, let candidate = resumeDraftCandidate {
            let stamp = candidate.updatedAt.formatted(.dateTime.month().day().hour().minute())
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(.orange)
                Text(String(localized: "Unsaved draft from \(stamp)"))
                    .font(.system(size: 10.5, weight: .medium))
                    .lineLimit(1)
                Spacer(minLength: 4)
                Button(String(localized: "Resume Draft")) { resumeDraft() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .accessibilityIdentifier("dppstudio.draft.resume")
                Button(String(localized: "Discard")) { discardResumeDraft() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityIdentifier("dppstudio.draft.discard")
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color.orange.opacity(0.1)))
            .accessibilityIdentifier("dppstudio.draft.banner")
        }
    }

    private var draftStatusText: String? {
        if let draftSaveError {
            return String(localized: "Draft not saved: \(draftSaveError)")
        }
        if draftDirty, draftSavedAt == nil {
            return String(localized: "Saving draft…")
        }
        if let savedAt = draftSavedAt {
            let time = savedAt.formatted(.dateTime.hour().minute())
            var text = draftRestored
                ? String(localized: "Draft restored — verify again before saving.")
                : String(localized: "Draft saved \(time)")
            if let summary = draftSummaryText, !summary.isEmpty {
                text += " · " + String(localized: "Changes vs installed: \(summary)")
            }
            return text
        }
        return draftDirty ? String(localized: "Saving draft…") : nil
    }

    @ViewBuilder
    private var draftStatusBlock: some View {
        if !draftDisabled, let text = draftStatusText {
            Text(text)
                .font(.system(size: 9.5))
                .foregroundStyle(draftSaveError != nil ? Color.orange : Color.secondary)
                .lineLimit(2)
                .accessibilityIdentifier("dppstudio.draft.status")
        }
    }

    private var footerContent: some View {
        HStack(spacing: 10) {
            Toggle(String(localized: "Enable immediately"), isOn: $enableAfterSave)
                .toggleStyle(.checkbox)
                .font(.system(size: 11))
            Spacer()
            if let saveNote {
                Text(saveNote)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Button(String(localized: "Save Draft")) { requestSaveDraft() }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(draftDisabled)
            Button(String(localized: "Close")) { dismiss() }
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
    }

    // MARK: - State helpers

    private var viewNames: [String] {
        guard let proto = tryDecode(reportErrors: false) else { return [] }
        let ops = proto.views.keys.filter { $0.hasPrefix("ops") }.sorted()
        return ops.isEmpty ? proto.views.keys.sorted() : ops
    }

    private func prefill() {
        guard bodyText.isEmpty else { return }
        if draftInitialHost.isEmpty { draftInitialHost = initialHost ?? "" }
        let host = (initialHost ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let installed = adapters.adapters.first(where: { !host.isEmpty && $0.matchesHost(host) }) {
            fill(from: installed)
        } else {
            loadTemplate()
        }
    }

    private func fill(from adapter: DPPAdapter) {
        if draftReady { flushDraftNow() }
        autosaveTask?.cancel()
        autosaveTask = nil
        draftReady = false
        name = adapter.name
        hosts = adapter.hosts.joined(separator: ", ")
        pathPrefixes = adapter.pathPrefixes.joined(separator: ", ")
        notes = adapter.notes
        bodyText = prettyProtocol(adapter.protocolBody)
        loadDownloadState(from: adapter)
        testView = viewNames.first ?? ""
        diagnostics = []
        actionPlans = []
        actionContractRows = []
        trialPlans = [:]
        trialReceipt = nil
        trialMessage = nil
        trialRunning = nil
        executionPlan = nil
        executionMessage = nil
        executionReceipt = nil
        showExecutionSheet = false
        validationReport = DPPStudioValidationCore.Report()
        repairSuggestions = []
        repairMessage = nil
        previewResult = nil
        previewMessage = nil
        candidateStates = [:]
        if let verifiedAt = adapter.verifiedAt {
            verifiedFingerprint = currentFingerprint(adapter.protocolBody)
            verifiedAtStamp = verifiedAt
        } else {
            verifiedFingerprint = nil
            verifiedAtStamp = nil
        }
        draftBaseName = adapter.name
        if draftInitialHost.isEmpty { draftInitialHost = initialHost ?? "" }
        draftBaseFingerprint = DPPStudioDraftCore.canonicalFingerprint(adapter: adapter)
        startDraftContext()
    }

    private func loadDownloadState(from adapter: DPPAdapter) {
        loadedDownload = adapter.download
        downloadEnabled = adapter.download != nil
        downloadDraft = DPPDownloadRulesEditing.draft(from: adapter.download)
        downloadJSON = adapter.download.map(DPPDownloadRulesEditing.json) ?? "{}"
        downloadMeasured = DPPDownloadRulesEditing.measuredSummary(adapter.download?.measured)
        downloadEditingJSON = false
        downloadErrors = []
    }

    private func resetDownloadState() {
        loadedDownload = nil
        downloadEnabled = false
        downloadDraft = DPPDownloadRulesDraft()
        downloadJSON = "{}"
        downloadMeasured = nil
        downloadEditingJSON = false
        downloadErrors = []
    }

    private func loadTemplate() {
        if draftReady { flushDraftNow() }
        autosaveTask?.cancel()
        autosaveTask = nil
        draftReady = false
        name = DPPOpsContract.suggestedName(host: initialHost ?? "", platform: initialPlatform ?? "")
        if hosts.isEmpty, let host = initialHost, !host.isEmpty { hosts = host }
        notes = "ops adapter — replace placeholder selectors, test on the page, then enable."
        bodyText = DPPOpsContract.templateProtocolJSON(channelSlug: (initialPlatform ?? "").lowercased())
        errors = []
        warnings = []
        diagnostics = []
        actionPlans = []
        actionContractRows = []
        trialPlans = [:]
        trialReceipt = nil
        trialMessage = nil
        trialRunning = nil
        executionPlan = nil
        executionMessage = nil
        executionReceipt = nil
        showExecutionSheet = false
        validationReport = DPPStudioValidationCore.Report()
        repairSuggestions = []
        repairMessage = nil
        previewResult = nil
        previewMessage = nil
        candidateStates = [:]
        verifiedFingerprint = nil
        verifiedAtStamp = nil
        testOutput = nil
        resetDownloadState()
        testView = viewNames.first ?? ""
        draftBaseName = ""
        if draftInitialHost.isEmpty { draftInitialHost = initialHost ?? "" }
        draftBaseFingerprint = nil
        startDraftContext()
    }

    private func loadInstalled() {
        guard let adapter = adapters.adapters.first(where: { !hosts.isEmpty && $0.matchesHost(hosts.split(separator: ",").first.map(String.init) ?? "") })
            ?? adapters.adapters.first else { return }
        fill(from: adapter)
        saveNote = nil
    }

    private func formatJSON() {
        guard let proto = tryDecode() else { return }
        bodyText = prettyProtocol(proto)
    }

    private func validateNow() {
        repairMessage = nil
        let decoded = decodeProtocolSilently()
        let download = resolveDownloadRules()
        downloadErrors = download.errors
        let report = DPPStudioValidationCore.validate(
            protocol: decoded.proto, rawJSONError: decoded.error,
            name: name, hosts: hostList, pathPrefixes: pathList,
            downloadErrors: download.errors, downloadWarnings: [])
        validationReport = report
        diagnostics = report.diagnostics
        actionPlans = report.actionPlans
        actionContractRows = (decoded.proto?.actions ?? []).map { action in
            let params = DPPActionArgumentCore.describeParams(action.params).map { row -> String in
                let paramName = row["name"] as? String ?? ""
                let type = row["type"] as? String ?? "string"
                let required = (row["required"] as? Bool) == true ? "*" : ""
                return "\(paramName):\(type)\(required)"
            }
            return ActionContractRow(name: action.name, params: params)
        }
        let draft = DPPStudioRepairCore.DraftInput(
            name: name, hosts: hostList, pathPrefixes: pathList)
        repairSuggestions = DPPStudioRepairCore.suggestions(report: report, draft: draft)
        errors = report.diagnostics.filter { $0.severity == .error }.map(\.message)
        warnings = report.diagnostics.filter { $0.severity == .warning }.map(\.message)
        refreshTrialPlans()
    }

    /// 应用一条安全修复：只改 Studio 内存表单字段并重新校验，保持协议 JSON 不动，
    /// 不触发保存/安装/页面动作。
    private func applyRepair(_ suggestion: DPPStudioRepairCore.Suggestion) {
        let draft = DPPStudioRepairCore.DraftInput(
            name: name, hosts: hostList, pathPrefixes: pathList)
        switch DPPStudioRepairCore.apply(
            suggestionID: suggestion.id, draft: draft, report: validationReport) {
        case .failure(let failure):
            repairMessage = String(localized: "Could not apply safe fix: \(failure.rawValue)")
        case .success(let patched):
            switch suggestion.action {
            case "trimName":
                name = patched.name
            case "normalizeHosts":
                hosts = patched.hosts.joined(separator: ", ")
            case "normalizePathPrefixes", "removeEmptyPathPrefixes":
                pathPrefixes = patched.pathPrefixes.joined(separator: ", ")
            default:
                break
            }
            validateNow()
            repairMessage = String(localized: "Safe fix applied")
        }
    }

    /// 计算 Studio 动作计划（只读；供行内审批/可试跑提示与 Trial 按钮门禁）。
    private func refreshTrialPlans() {
        guard let proto = decodeProtocolSilently().proto else {
            trialPlans = [:]
            return
        }
        let page = DPPStudioTrialService.activePage()
        let host = previewResult?.urlHost ?? page?.host ?? ""
        let pageURL = page?.url ?? ""
        let pageState = previewResult?.pageState ?? page?.state ?? "ready"
        var targetStates: [String: DPPStudioActionPlanCore.TargetStatus] = [:]
        for target in previewResult?.targets ?? [] {
            targetStates[target.selector] = DPPStudioActionPlanCore.TargetStatus(
                displayState: target.displayState.rawValue)
        }
        var out: [String: DPPStudioActionPlanCore.Plan] = [:]
        for plan in actionPlans {
            out[plan.name] = DPPStudioTrialService.plan(
                proto: proto, actionName: plan.name, host: host, pageURL: pageURL,
                adapterHosts: hostList, pageState: pageState, targetStates: targetStates)
        }
        trialPlans = out
    }

    private func runTrial(_ actionName: String) {
        guard trialRunning == nil, let proto = decodeProtocolSilently().proto else { return }
        trialRunning = actionName
        trialMessage = nil
        trialReceipt = nil
        let hosts = hostList
        Task { @MainActor in
            let result = await DPPStudioTrialService.trial(
                proto: proto, actionName: actionName, adapterHosts: hosts)
            trialRunning = nil
            let ok = (result["ok"] as? Bool) ?? false
            let planHash = (result["planHash"] as? String) ?? ""
            let host = (result["host"] as? String) ?? ""
            let pageURL = (result["pageURL"] as? String) ?? ""
            let filled = (result["filledSelectors"] as? [String]) ?? []
            let blocked = (result["blockedCode"] as? String) ?? (result["code"] as? String)
            let started = Date(timeIntervalSince1970: (result["startedAt"] as? NSNumber)?.doubleValue ?? Date().timeIntervalSince1970)
            let finished = Date(timeIntervalSince1970: (result["finishedAt"] as? NSNumber)?.doubleValue ?? Date().timeIntervalSince1970)
            trialReceipt = DPPStudioActionPlanCore.Receipt(
                planHash: planHash, actionName: actionName, host: host, pageURL: pageURL,
                startedAt: started, finishedAt: finished, filledSelectors: filled,
                blockedCode: blocked, ok: ok)
            if ok {
                trialMessage = String(localized: "Trial filled \(filled.count) field(s) locally — nothing was clicked or submitted.")
            } else {
                let blockedCode = blocked ?? "failed"
                trialMessage = (result["error"] as? String) ?? String(localized: "Trial blocked: \(blockedCode)")
            }
            refreshTrialPlans()
        }
    }

    /// F-07：准备受控本地执行（只校验当前页目标和计划；不写页面）。
    private func prepareExecution(_ actionName: String) {
        guard !executionBusy, let proto = decodeProtocolSilently().proto else { return }
        executionBusy = true
        executionMessage = nil
        executionReceipt = nil
        let hosts = hostList
        Task { @MainActor in
            let result = await DPPStudioExecutionService.prepare(
                proto: proto, actionName: actionName, adapterHosts: hosts)
            executionBusy = false
            guard (result["ok"] as? Bool) == true,
                  let hash = result["planHash"] as? String else {
                let code = (result["code"] as? String) ?? "plan-blocked"
                executionMessage = String(localized: "Local run blocked: \(code)")
                return
            }
            let rows = (result["steps"] as? [[String: Any]]) ?? []
            let steps = rows.compactMap { row -> DPPStudioExecutionCore.Step? in
                guard let rawIndex = row["index"] as? Int,
                      let rawOp = row["op"] as? String,
                      let op = DPPStudioExecutionCore.Op(rawValue: rawOp),
                      let selector = row["selector"] as? String else { return nil }
                return DPPStudioExecutionCore.Step(index: rawIndex, op: op,
                                                   selector: selector, value: nil)
            }
            let plan = DPPStudioExecutionCore.Plan(
                actionName: (result["actionName"] as? String) ?? actionName,
                effectsClass: (result["effectsClass"] as? String) ?? "unknown",
                host: (result["host"] as? String) ?? "",
                pageURL: (result["pageURL"] as? String) ?? "",
                steps: steps,
                blockers: (result["blockers"] as? [String]) ?? [],
                warnings: (result["warnings"] as? [String]) ?? [],
                planHash: hash)
            executionPlan = plan
            executionSheetAction = actionName
            showExecutionSheet = true
        }
    }

    private func approveAndExecuteExecution() {
        guard !executionBusy, let plan = executionPlan,
              let proto = decodeProtocolSilently().proto else { return }
        executionBusy = true
        showExecutionSheet = false
        let hosts = hostList
        let actionName = executionSheetAction
        Task { @MainActor in
            let approved = await DPPStudioExecutionService.approve(
                proto: proto, actionName: actionName, adapterHosts: hosts,
                expectedPlanHash: plan.planHash, confirm: true)
            guard (approved["ok"] as? Bool) == true,
                  let ticket = approved["ticket"] as? [String: Any],
                  let rawID = ticket["id"] as? String,
                  let ticketID = UUID(uuidString: rawID) else {
                executionBusy = false
                let code = (approved["code"] as? String) ?? "approve-failed"
                executionMessage = String(localized: "Local run blocked: \(code)")
                return
            }
            let receipt = await DPPStudioExecutionService.execute(ticketID: ticketID)
            executionBusy = false
            executionReceipt = receipt
            if receipt.ok {
                executionMessage = String(localized: "Local run completed (\(receipt.steps.filter { $0.status == "ok" }.count) step(s))")
            } else {
                executionMessage = String(localized: "Local run blocked: \(receipt.code ?? "failed")")
            }
            refreshTrialPlans()
        }
    }

    private func decodeProtocolSilently() -> (proto: DesireProtocol?, error: String?) {
        guard let data = bodyText.data(using: .utf8) else {
            return (nil, String(localized: "Protocol JSON is invalid."))
        }
        do {
            return (try JSONDecoder().decode(DesireProtocol.self, from: data), nil)
        } catch {
            return (nil, String(localized: "Protocol JSON is invalid: \(error.localizedDescription)"))
        }
    }

    private func currentFingerprint(_ proto: DesireProtocol) -> String {
        DPPStudioValidationCore.fingerprint(
            protocol: proto, name: name, hosts: hostList, pathPrefixes: pathList)
    }

    private func refreshPreview(highlight: Bool) {
        validateNow()
        guard previewBusy == false else { return }
        candidateStates = [:]
        guard let proto = decodeProtocolSilently().proto else {
            previewResult = nil
            previewMessage = decodeProtocolSilently().error
            return
        }
        previewBusy = true
        previewMessage = nil
        let hosts = hostList
        let paths = pathList
        let currentName = name
        Task { @MainActor in
            defer { previewBusy = false }
            do {
                let result = try await DPPStudioPreviewService.preview(
                    proto: proto, name: currentName, hosts: hosts,
                    pathPrefixes: paths, highlight: highlight)
                previewResult = result
                refreshTrialPlans()
                if !highlight {
                    let report = DPPStudioValidationCore.validate(
                        protocol: proto, name: currentName, hosts: hosts,
                        pathPrefixes: paths, downloadErrors: resolveDownloadRules().errors,
                        includeDecodeWarnings: false)
                    if DPPStudioValidationCore.previewPassed(
                        report: report, hostMatched: result.hostMatched,
                        pathMatched: result.pathMatched, targets: result.targets) {
                        let fp = DPPStudioValidationCore.fingerprint(
                            protocol: proto, name: currentName,
                            hosts: hosts, pathPrefixes: paths)
                        verifiedFingerprint = fp
                        verifiedAtStamp = Date()
                    }
                }
            } catch let error as DPPStudioPreviewService.PreviewError {
                previewResult = nil
                previewMessage = error.message
            } catch {
                previewResult = nil
                previewMessage = error.localizedDescription
            }
        }
    }

    private func startSelectorPick() {
        previewMessage = nil
        guard let tab = TabSessionCoordinator.shared.activeTabManager?.selectedTab else {
            previewMessage = String(localized: "No active browser tab.")
            return
        }
        let browser = tab.browser
        browser.onDPPStudioPick = { [weak browser] selector, _ in
            Task { @MainActor in
                pickedSelector = selector
                browser?.onDPPStudioPick = nil
            }
        }
        browser.elementPickIntent = .dppStudio
        browser.webView.evaluateJavaScript(WebView.pickerJS, completionHandler: nil)
    }

    private func copyPickedSelector() {
        guard let pickedSelector, !pickedSelector.isEmpty else { return }
        copySelectorText(pickedSelector)
    }

    private func copySelectorText(_ selector: String) {
        guard !selector.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(selector, forType: .string)
    }

    /// F-15：只读扫描当前页稳定属性，为失败目标生成候选（不写 Store/页面/草稿）。
    private func suggestSelectors(for path: String) {
        guard let target = previewResult?.targets.first(where: { $0.path == path }) else {
            return
        }
        let hint = target.displayState.rawValue
        candidateStates[path] = DPPStudioPreviewSection.CandidateState(
            suggestions: [], reason: nil, message: nil, busy: true, loaded: false)
        Task { @MainActor in
            do {
                let result = try await DPPSelectorCandidateService.scan(
                    hint: hint, role: target.role.rawValue)
                guard previewResult?.targets.contains(where: { $0.path == path }) == true else {
                    return
                }
                candidateStates[path] = DPPStudioPreviewSection.CandidateState(
                    suggestions: result.candidates, reason: result.reason,
                    message: nil, busy: false, loaded: true)
            } catch let error as DPPSelectorCandidateService.ServiceError {
                guard previewResult?.targets.contains(where: { $0.path == path }) == true else {
                    return
                }
                candidateStates[path] = DPPStudioPreviewSection.CandidateState(
                    suggestions: [], reason: nil, message: error.message,
                    busy: false, loaded: true)
            } catch {
                guard previewResult?.targets.contains(where: { $0.path == path }) == true else {
                    return
                }
                candidateStates[path] = DPPStudioPreviewSection.CandidateState(
                    suggestions: [], reason: nil, message: error.localizedDescription,
                    busy: false, loaded: true)
            }
        }
    }

    /// F-15：Use 只把候选 selector 写入对应草稿 target 的 selector 字段（内存
    /// bodyText），随后只读重新校验；不保存/不安装/不执行页面动作。
    private func useCandidate(path: String, selector: String) {
        guard let updated = DPPSelectorCandidateCore.applying(
            selector: selector, toDraftJSON: bodyText, path: path) else {
            previewMessage = String(localized: "Could not write selector into draft.")
            return
        }
        bodyText = updated
        candidateStates.removeValue(forKey: path)
        validateNow()
        previewMessage = String(localized: "Selector inserted into draft. Refresh preview to verify.")
    }

    /// 下载段：开关关 → nil；JSON 模式以 JSON 为真相；表单模式保留实测/修订/未暴露字段。
    private func resolveDownloadRules() -> (rules: DPPDownloadRules?, errors: [String]) {
        guard downloadEnabled else { return (nil, []) }
        if downloadEditingJSON {
            let parsed = DPPDownloadRulesEditing.parse(json: downloadJSON)
            if let error = parsed.error { return (nil, [error]) }
            let rules = parsed.rules ?? DPPDownloadRules()
            return (rules, DPPDownloadRulesEditing.validate(rules))
        }
        let built = DPPDownloadRulesEditing.rules(from: downloadDraft, preserving: loadedDownload)
        return (built.rules, built.errors)
    }

    // MARK: - Draft lifecycle (v0.9.45 F-16)

    private func currentDraftSnapshot(now: Date = Date()) -> DPPStudioDraftCore.Draft {
        DPPStudioDraftCore.make(
            baseName: draftBaseName, initialHost: draftInitialHost,
            baseFingerprint: draftBaseFingerprint, name: name, hostsRaw: hosts,
            pathPrefixesRaw: pathPrefixes, notes: notes, protocolText: bodyText,
            downloadEnabled: downloadEnabled, downloadText: currentDraftDownloadText(),
            now: now)
    }

    private func currentDraftDownloadText() -> String {
        if downloadEditingJSON { return downloadJSON }
        let built = DPPDownloadRulesEditing.rules(from: downloadDraft, preserving: loadedDownload)
        return DPPDownloadRulesEditing.json(built.rules)
    }

    private func startDraftContext() {
        autosaveTask?.cancel()
        autosaveTask = nil
        resumeDraftCandidate = nil
        draftRestored = false
        draftDirty = false
        draftSavedAt = nil
        draftSaveError = nil
        draftSummaryText = nil
        guard !draftDisabled else {
            draftReady = false
            return
        }
        draftReady = false
        let snapshot = currentDraftSnapshot()
        lastSavedDraftHash = snapshot.contentHash
        if let existing = DPPStudioDraftService.loadDraft(
            baseName: draftBaseName, initialHost: draftInitialHost) {
            if existing.contentHash != snapshot.contentHash {
                resumeDraftCandidate = existing
            } else {
                lastSavedDraftHash = existing.contentHash
            }
        }
        draftReady = true
    }

    private func draftFieldsChanged() {
        guard draftReady, !draftDisabled else { return }
        let snapshot = currentDraftSnapshot()
        guard snapshot.contentHash != lastSavedDraftHash else {
            if !draftRestored { draftDirty = false }
            return
        }
        if resumeDraftCandidate != nil { resumeDraftCandidate = nil }
        draftDirty = true
        draftSaveError = nil
        scheduleDraftAutosave()
    }

    private func scheduleDraftAutosave() {
        autosaveTask?.cancel()
        autosaveTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            flushDraftNow()
        }
    }

    private func flushDraftNow() {
        autosaveTask?.cancel()
        autosaveTask = nil
        guard draftReady, !draftDisabled else { return }
        let snapshot = currentDraftSnapshot()
        guard snapshot.contentHash != lastSavedDraftHash else { return }
        do {
            let saved = try DPPStudioDraftService.saveDraft(snapshot)
            lastSavedDraftHash = saved.contentHash
            draftSavedAt = saved.updatedAt
            draftDirty = false
            draftSaveError = nil
            resumeDraftCandidate = nil
            draftSummaryText = draftSummary(for: snapshot)
        } catch let error as DPPStudioDraftService.ServiceError {
            draftSaveError = error.code
        } catch {
            draftSaveError = "store-failed"
        }
    }

    private func draftSummary(for draft: DPPStudioDraftCore.Draft) -> String? {
        let trimmedName = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let installed = adapters.adapters.first { $0.name == trimmedName }
        let result = DPPStudioDraftCore.diff(draft: draft, installed: installed)
        if result.protocolUnreadable { return "protocol-unreadable" }
        if let report = result.report {
            let tokens = DPPStudioDraftCore.changeSummary(report)
            return tokens.isEmpty ? nil : tokens.joined(separator: ", ")
        }
        if let validation = result.validation, !validation.diagnostics.isEmpty {
            return validation.diagnostics.prefix(3).map(\.code).joined(separator: ", ")
        }
        return nil
    }

    private func resumeDraft() {
        guard let draft = resumeDraftCandidate, !draftDisabled else { return }
        applyDraft(draft)
        resumeDraftCandidate = nil
        draftRestored = true
        draftDirty = true
        draftSaveError = nil
        draftSavedAt = draft.updatedAt
        draftSummaryText = nil
        draftReady = true
    }

    /// 装填一份草稿到 Studio 表单（resumeDraft 与草稿库 Open 共用，v0.9.52 F-23）。
    private func applyDraft(_ draft: DPPStudioDraftCore.Draft) {
        autosaveTask?.cancel()
        autosaveTask = nil
        draftReady = false
        draftBaseName = draft.baseName
        draftInitialHost = draft.initialHost
        draftBaseFingerprint = draft.baseFingerprint
        name = draft.name
        hosts = draft.hostsRaw
        pathPrefixes = draft.pathPrefixesRaw
        notes = draft.notes
        bodyText = draft.protocolText
        downloadEnabled = draft.downloadEnabled
        downloadJSON = draft.downloadText
        let parsed = DPPDownloadRulesEditing.parse(json: draft.downloadText)
        if let rules = parsed.rules {
            downloadDraft = DPPDownloadRulesEditing.draft(from: rules)
            loadedDownload = rules
            downloadMeasured = DPPDownloadRulesEditing.measuredSummary(rules.measured)
            downloadEditingJSON = false
            downloadErrors = DPPDownloadRulesEditing.validate(rules)
        } else if let error = parsed.error {
            downloadDraft = DPPDownloadRulesEditing.draft(from: nil)
            downloadEditingJSON = true
            downloadErrors = [error]
        } else {
            downloadDraft = DPPDownloadRulesEditing.draft(from: nil)
            downloadEditingJSON = false
            downloadErrors = []
        }
        verifiedFingerprint = nil
        verifiedAtStamp = nil
        diagnostics = []
        actionPlans = []
        actionContractRows = []
        errors = []
        warnings = []
        validationReport = DPPStudioValidationCore.Report()
        repairSuggestions = []
        repairMessage = nil
        previewResult = nil
        previewMessage = nil
        candidateStates = [:]
        lastSavedDraftHash = currentDraftSnapshot().contentHash
    }

    /// 当前 Studio 正在跟踪的草稿 key（未初始化跟踪时为 nil）。
    private func draftKeyIfTracked() -> String? {
        guard !draftDisabled, draftBaseName.isEmpty == false || draftInitialHost.isEmpty == false else {
            return nil
        }
        return DPPStudioDraftCore.draftKey(baseName: draftBaseName, initialHost: draftInitialHost)
    }

    /// 从草稿库打开某条草稿：先把当前改动 flush（已有 700ms autosave 逻辑），再装填。
    private func openDraftFromLibrary(key: String) {
        guard !draftDisabled else { return }
        flushDraftNow()
        guard let draft = try? DPPStudioDraftService.loadDraft(key: key) else {
            draftSaveError = "draft-not-found"
            return
        }
        applyDraft(draft)
        resumeDraftCandidate = nil
        draftRestored = true
        draftDirty = false
        draftSaveError = nil
        draftSavedAt = draft.updatedAt
        draftSummaryText = nil
        lastSavedDraftHash = draft.contentHash
        draftReady = true
    }

    /// 当前草稿被从库里删除后，清掉 Studio 的草稿跟踪状态（表单保留但不关联草稿）。
    private func clearDraftTrackingAfterDelete() {
        autosaveTask?.cancel()
        autosaveTask = nil
        resumeDraftCandidate = nil
        draftRestored = false
        draftDirty = false
        draftSaveError = nil
        draftSavedAt = nil
        draftSummaryText = nil
        lastSavedDraftHash = currentDraftSnapshot().contentHash
        draftReady = true
    }

    private func discardResumeDraft() {
        guard let draft = resumeDraftCandidate, !draftDisabled else { return }
        autosaveTask?.cancel()
        autosaveTask = nil
        try? DPPStudioDraftService.discard(key: draft.key)
        resumeDraftCandidate = nil
        draftRestored = false
        draftDirty = false
        draftSaveError = nil
        draftSavedAt = nil
        draftSummaryText = nil
        lastSavedDraftHash = currentDraftSnapshot().contentHash
    }

    private func clearDraftAfterAdapterSave() {
        autosaveTask?.cancel()
        autosaveTask = nil
        resumeDraftCandidate = nil
        draftRestored = false
        draftDirty = false
        draftSavedAt = nil
        draftSaveError = nil
        draftSummaryText = nil
        guard !draftDisabled, draftReady else { return }
        let key = DPPStudioDraftCore.draftKey(baseName: draftBaseName, initialHost: draftInitialHost)
        try? DPPStudioDraftService.discard(key: key)
        lastSavedDraftHash = currentDraftSnapshot().contentHash
    }

    /// 覆盖已安装适配器前先审查：有差异或风险时打开 Review Sheet，确认才走
    /// 既有 `saveDraft()`（保留历史快照 + 默认禁用语义）；新适配器或无差异直接保存。
    private func requestSaveDraft() {
        guard !draftDisabled else { return }
        validateNow()
        guard errors.isEmpty, tryDecode() != nil else { return }
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let installed = adapters.adapters.first(where: { $0.name == trimmedName }) {
            let snapshot = currentDraftSnapshot()
            let result = DPPStudioDraftCore.diff(draft: snapshot, installed: installed)
            let changed = result.protocolUnreadable
                || (result.report.map(DPPStudioDraftCore.hasChanges) ?? false)
            if changed || !result.riskFlags.isEmpty {
                pendingDraftReview = DPPStudioDraftReviewSheet.Context(
                    targetName: trimmedName, installedName: installed.name,
                    baseChanged: result.baseChanged, newAdapter: false,
                    report: result.report, validation: result.validation,
                    riskFlags: result.riskFlags, enableAfterSave: enableAfterSave)
                showDraftReview = true
                return
            }
        }
        saveDraft()
    }

    private func saveDraft() {
        validateNow()
        guard errors.isEmpty, let proto = tryDecode() else { return }
        let downloadRules = resolveDownloadRules().rules
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let fp = currentFingerprint(proto)
        let stamp: Date? = verifiedFingerprint == fp ? (verifiedAtStamp ?? Date()) : nil
        var adapter = DPPAdapter(
            name: trimmedName,
            hosts: hostList,
            pathPrefixes: pathList,
            protocolBody: proto,
            notes: notes.trimmingCharacters(in: .whitespacesAndNewlines),
            opsVersion: DPPOpsContract.report(for: proto).isOps ? DPPOpsContract.version : nil,
            verifiedAt: stamp,
            download: downloadRules)
        adapter.protocolBody.warnings.append("adapter: \(trimmedName)")
        do {
            try adapters.saveDraft(adapter)
            loadedDownload = downloadRules
            downloadMeasured = DPPDownloadRulesEditing.measuredSummary(downloadRules?.measured)
            clearDraftAfterAdapterSave()
            if enableAfterSave {
                adapters.setEnabled(true, for: trimmedName)
                saveNote = String(localized: "Saved and enabled: \(trimmedName)")
            } else {
                saveNote = String(localized: "Saved disabled: \(trimmedName). Enable it in Settings › AI › DPP Protocol › Third-Party Adapters.")
            }
        } catch {
            errors = [error.localizedDescription]
        }
    }

    private func runTest() {
        guard let proto = tryDecode() else { return }
        let viewName = testView.isEmpty ? (viewNames.first ?? "") : testView
        guard let view = proto.views[viewName] else {
            testOutput = String(localized: "No view named \(viewName).")
            return
        }
        guard let webView = TabSessionCoordinator.shared.activeTabManager?.selectedTab?.browser.webView else {
            testOutput = String(localized: "No active browser tab.")
            return
        }
        testOutput = String(localized: "Running…")
        webView.evaluateJavaScript(testScript(view: view)) { value, error in
            Task { @MainActor in
                if let error {
                    testOutput = "JS error: \(error.localizedDescription)"
                } else if let text = value as? String {
                    let native = TabSessionCoordinator.shared.activeTabManager?.selectedTab?.browser.pageProtocol != nil
                    testOutput = (native ? String(localized: "Note: this page already declares DPP — native declarations win over adapters.\n\n") : "")
                        + text
                } else {
                    testOutput = "nil"
                }
            }
        }
    }

    // MARK: - Parsing

    private var hostList: [String] {
        hosts.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }
    }

    private var pathList: [String] {
        pathPrefixes.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private func tryDecode(reportErrors: Bool = true) -> DesireProtocol? {
        guard let data = bodyText.data(using: .utf8) else { return nil }
        do {
            return try JSONDecoder().decode(DesireProtocol.self, from: data)
        } catch {
            if reportErrors {
                errors = [String(localized: "Protocol JSON is invalid: \(error.localizedDescription)")]
            }
            return nil
        }
    }

    private func prettyProtocol(_ proto: DesireProtocol) -> String {
        Self.prettyJSON(proto)
    }

    private static func prettyJSON(_ proto: DesireProtocol) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(proto),
              let text = String(data: data, encoding: .utf8) else { return "{}" }
        return text
    }

    /// 只读抽取脚本（item + 字段文本/属性；表单控件读实时值，见 `prop`）。
    /// 不支持 shadow DOM `>>>` 与类型强转——完整语义在启用后由 pageExtract 执行。
    private func testScript(view: DesireProtocol.ProtocolView) -> String {
        var fields: [String: [String: String]] = [:]
        for (key, spec) in view.fields {
            fields[key] = ["e": spec.expression, "p": spec.prop ?? ""]
        }
        let payload: [String: Any] = ["item": view.item, "fields": fields]
        let json = (try? JSONSerialization.data(withJSONObject: payload))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        return """
        (function(){
          var v = \(json);
          var items = document.querySelectorAll(v.item);
          var rows = [];
          function read(el, attr, prop){
            if(!el) return '';
            if(prop){ try { return String(el[prop] == null ? '' : el[prop]); } catch(e) { return ''; } }
            var tag = el.tagName;
            if(tag==='INPUT'||tag==='TEXTAREA'||tag==='SELECT'){
              if(el.type==='checkbox'||el.type==='radio') return el.checked ? 'true' : 'false';
              return String(el.value == null ? '' : el.value);
            }
            if(tag==='OPTION') return el.selected ? 'true' : 'false';
            return attr ? (el.getAttribute(attr) || '') : (el.textContent || '');
          }
          for (var i = 0; i < items.length && i < 5; i++) {
            var item = items[i];
            var row = {};
            for (var key in v.fields) {
              var spec = v.fields[key] || {};
              var expr = spec.e || '';
              var sel = expr, attr = '';
              var at = expr.lastIndexOf('@');
              if (at > 0) { sel = expr.slice(0, at); attr = expr.slice(at + 1); }
              else if (expr.charAt(0) === '@') { sel = ''; attr = expr.slice(1); }
              var el = sel ? item.querySelector(sel) : item;
              var val = '';
              try { val = read(el, attr, spec.p || ''); } catch (e) {}
              row[key] = String(val == null ? '' : val).replace(/\\s+/g, ' ').trim().slice(0, 140);
            }
            rows.push(row);
          }
          return JSON.stringify({ count: items.length, rows: rows }, null, 2);
        })()
        """
    }
}
