import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WebKit

/// AI 设置页里的「DPP 协议」区块：Agent 智能接管的统一开关面。
/// 此前事件三档只有桥端点（`/dpp/mode`）可改、协议解析与提示注入
/// 完全没有配置——用户看不见也关不掉。
struct DPPSettingsSection: View {
    @ObservedObject private var config = DPPConfigStore.shared
    @ObservedObject private var hub = PageEventHub.shared
    /// 第三方适配包（2026-10-10）。
    @ObservedObject private var adapters = DPPAdapterStore.shared
    @ObservedObject private var updateMonitor = DPPAdapterUpdateMonitor.shared
    @Environment(\.appAccent) private var appAccent: Color
    @State private var importError: String?
    @State private var exportError: String?
    @State private var showStudio = false
    /// 适配器体检（v0.9.0 件 9）。
    @State private var verifyReports: [String: DPPAdapterVerifier.Report] = [:]
    @State private var verifyShown: String?
    @State private var verifying: String?
    /// 适配器更新检查（v0.9.3 可选轨道 ①）。
    @State private var updateReports: [String: DPPAdapterUpdateChecker.Result] = [:]
    @State private var updateShown: String?
    @State private var updating: String?
    @State private var updatePreviewRequest: DPPAdapterUpdatePreviewRequest?
    @State private var historyAdapter: String?
    @State private var selectorHealthAdapter: String?
    /// 逐动作放行清单（v0.9.2 件 13）：设置页可查/可吊销。
    @State private var actionApprovalRules: [DPPActionApprovals.Rule] = []
    @State private var showTrustSheet = false
    @ObservedObject private var updatePrefs = DPPAdapterUpdatePrefsStore.shared

    var body: some View {
        SettingsSection(
            title: String(localized: "DPP Protocol"),
            subtitle: String(localized: "Declared pages (Desire Page Protocol) let the agent read structured data, run declared actions, and wake on page events."),
            icon: "doc.text.magnifyingglass"
        ) {
            VStack(spacing: 0) {
                SettingsRow(
                    String(localized: "Protocol Parsing"),
                    subtitle: String(localized: "Off disables DPP entirely: no parsing, no hints, no page events.")
                ) {
                    Toggle("", isOn: Binding(
                        get: { config.enabled },
                        set: { config.setEnabled($0) }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                }
                SettingsRowDivider()
                SettingsRow(
                    String(localized: "Hints in Tool Results"),
                    subtitle: String(localized: "Attach declaration summaries (views/actions) to page tool results and page context.")
                ) {
                    Toggle("", isOn: Binding(
                        get: { config.promptHints },
                        set: { config.setPromptHints($0) }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                }
                SettingsRowDivider()
                SettingsRow(
                    String(localized: "New Sites' Events"),
                    subtitle: String(localized: "Default automation level for sites you haven't configured. Auto = the agent wakes on page events and acts (sensitive actions still ask).")
                ) {
                    Picker("", selection: Binding(
                        get: { config.defaultEventMode },
                        set: { config.setDefaultEventMode($0) }
                    )) {
                        Text(String(localized: "Off")).tag(PageEventPolicy.modeOff)
                        Text(String(localized: "Draft")).tag(PageEventPolicy.modeDraft)
                        Text(String(localized: "Auto")).tag(PageEventPolicy.modeAuto)
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(width: 90)
                }
            }
            if !hub.siteModes.isEmpty {
                SettingsRowDivider()
                VStack(spacing: 0) {
                    ForEach(hub.siteModes.keys.sorted(), id: \.self) { host in
                        siteModeRow(host: host)
                        if host != hub.siteModes.keys.sorted().last {
                            SettingsRowDivider()
                        }
                    }
                }
            }
            adaptersBlock
            actionApprovalsBlock
        }
        .sheet(item: $updatePreviewRequest) { request in
            DPPAdapterUpdatePreviewSheet(plan: request.plan) { name in
                updateReports[name] = .init(name: name, status: .upToDate,
                                            message: String(localized: "Installed the latest package"))
            }
        }
        .onAppear { actionApprovalRules = DPPActionApprovals.shared.all() }
        .alert(
            String(localized: "Import failed"),
            isPresented: Binding(
                get: { importError != nil },
                set: { if !$0 { importError = nil } }
            )
        ) {
            Button(String(localized: "OK")) { importError = nil }
        } message: {
            Text(importError ?? "")
        }
        .alert(
            String(localized: "Export failed"),
            isPresented: Binding(
                get: { exportError != nil },
                set: { if !$0 { exportError = nil } }
            )
        ) {
            Button(String(localized: "OK")) { exportError = nil }
        } message: {
            Text(exportError ?? "")
        }
        .sheet(isPresented: $showTrustSheet) {
            DPPPublisherTrustSheet()
        }
        .sheet(isPresented: $showStudio) {
            DPPStudioSheet(initialHost: TabSessionCoordinator.shared.activeTabManager?
                .selectedTab?.browser.webView.url?.host)
        }
        .sheet(isPresented: Binding(
            get: { historyAdapter != nil },
            set: { if !$0 { historyAdapter = nil } }
        )) {
            if let name = historyAdapter { DPPAdapterHistorySheet(adapterName: name) }
        }
        .sheet(isPresented: Binding(
            get: { selectorHealthAdapter != nil },
            set: { if !$0 { selectorHealthAdapter = nil } }
        )) {
            if let name = selectorHealthAdapter {
                DPPSelectorHealthSheet(adapterName: name)
            }
        }
    }

    private var autoUpdateSubtitle: String {
        guard updateMonitor.enabled else {
            return String(localized: "Off. Manual checks still work.")
        }
        guard let last = updateMonitor.lastCheck else {
            return String(localized: "Runs about once a day for adapters with an https source URL; updates are marked, never installed automatically.")
        }
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        return String(format: String(localized: "Last checked %@. Updates are marked, never installed automatically."),
                      formatter.string(from: last))
    }

    /// 第三方适配包：站点没接入 DPP 时由社区声明（页面声明优先，适配器
    /// 只补空白）。导入 JSON / 逐包启停 / 删除。
    @ViewBuilder
    private var adaptersBlock: some View {
        SettingsRowDivider()
        SettingsRow(
            String(localized: "Automatic Update Checks"),
            subtitle: autoUpdateSubtitle
        ) {
            HStack(spacing: 8) {
                Toggle("", isOn: Binding(
                    get: { updateMonitor.enabled },
                    set: { updateMonitor.setEnabled($0) }))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                if updateMonitor.checking {
                    ProgressView().controlSize(.small)
                } else {
                    SettingsCapsuleButton("Check Now", style: .secondary) {
                        Task { await updateMonitor.checkNow() }
                    }
                }
            }
            .help(String(localized: "Check adapter source URLs daily; updates are marked but never installed automatically"))
        }
        SettingsRowDivider()
        SettingsRow(
            String(localized: "Third-Party Adapters"),
            subtitle: String(localized: "Community-written DPP declarations for popular sites (applied only when the page has no native declaration). Drop JSON files or import below.")
        ) {
            HStack(spacing: 8) {
                Button {
                    showStudio = true
                } label: {
                    Text(String(localized: "Author…"))
                        .font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help(String(localized: "Open DPP Studio and author a custom adapter for the current site (saved disabled)"))
                Button {
                    pickAndImport()
                } label: {
                    Text(String(localized: "Import"))
                        .font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                Button {
                    installFromURLPrompt()
                } label: {
                    Text("URL")
                        .font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help(String(localized: "Install an adapter package from an http(s) URL"))
                Button {
                    showTrustSheet = true
                } label: {
                    Text(String(localized: "Trust & Pins…"))
                        .font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help(String(localized: "Manage trusted publisher fingerprints, minimum versions and ignored updates"))
                .accessibilityIdentifier("dpp.trust.open")
            }
        }
        if !adapters.adapters.isEmpty || !adapters.loadErrors.isEmpty {
            SettingsRowDivider()
            VStack(spacing: 0) {
                ForEach(adapters.adapters) { adapter in
                    adapterRow(adapter)
                    SettingsRowDivider()
                }
                ForEach(adapters.loadErrors.keys.sorted(), id: \.self) { file in
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.system(size: 11))
                            .foregroundStyle(.orange)
                        Text(file)
                            .font(.system(size: 12, weight: .medium))
                        Spacer()
                        Text(adapters.loadErrors[file] ?? "")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    .padding(.vertical, 6)
                    if file != adapters.loadErrors.keys.sorted().last {
                        SettingsRowDivider()
                    }
                }
            }
        }
    }

    /// 逐动作放行清单（v0.9.2 件 13）：用户点过「本站始终允许」的动作，
    /// 在这里能看见并吊销（吊销后下次重新弹审批）。
    @ViewBuilder
    private var actionApprovalsBlock: some View {
        if !actionApprovalRules.isEmpty {
            SettingsRowDivider()
            VStack(spacing: 0) {
                SettingsRow(
                    String(localized: "Action Approvals"),
                    subtitle: String(localized: "Actions you chose to always allow on a site. Revoke one to ask again next time.")
                ) {
                    EmptyView()
                }
                ForEach(actionApprovalRules) { rule in
                    SettingsRowDivider()
                    SettingsRow(
                        "\(rule.host) · \(rule.actionName)",
                        subtitle: rule.frameHost.map { String(localized: "Declared by frame: \($0)") } ?? ""
                    ) {
                        Button(String(localized: "Revoke")) {
                            DPPActionApprovals.shared.revoke(ruleID: rule.id)
                            actionApprovalRules = DPPActionApprovals.shared.all()
                        }
                        .controlSize(.small)
                    }
                }
            }
        }
    }

    /// 陈旧提示（设计评审 #8 存活度展示面）：installedAt 超 90 天未核对 → 标注。
    private func stalenessSuffix(_ adapter: DPPAdapter) -> String {
        guard let at = adapter.verifiedAt ?? adapter.installedAt else { return "" }
        let days = Calendar.current.dateComponents([.day], from: at, to: Date()).day ?? 0
        return days >= 90 ? "（\(days) 天未核对，站点改版可能失效）" : ""
    }

    /// 运营包/健康度的紧凑副标题（v0.8.3）：ops/1 · 能力 · 最近成功/失败。
    private func adapterHealthSuffix(_ adapter: DPPAdapter) -> String {
        var parts: [String] = []
        let report = DPPOpsContract.report(for: adapter.protocolBody)
        if report.isOps {
            parts.append("ops/\(adapter.opsVersion ?? DPPOpsContract.version)")
            if !report.capabilities.isEmpty {
                parts.append(report.orderedCapabilities.map(\.shortLabel).joined(separator: "/"))
            }
        }
        let state = adapters.health(of: adapter.name)
        let detail = adapters.healthDetail(of: adapter.name)
        if state != "ok" {
            let summary = DPPAdapterHealthText.summary(detail)
            if !summary.isEmpty {
                parts.append(summary)
                let guidance = DPPAdapterHealthText.guidance(detail)
                if !guidance.isEmpty { parts.append(guidance) }
            } else {
                parts.append(state)
            }
        }
        if let record = adapters.healthRecord(for: adapter.name) {
            if let success = record.lastSuccessAt {
                parts.append("last ok \(Self.shortDate(success))")
            } else if let failure = record.lastFailureAt {
                parts.append("last fail \(Self.shortDate(failure))")
            }
            if let error = record.lastError, !error.isEmpty, state != "ok" {
                parts.append(error.prefix(60).description)
            }
        }
        return parts.isEmpty ? "" : " · " + parts.joined(separator: " · ")
    }

    private static func shortDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MM-dd HH:mm"
        return formatter.string(from: date)
    }

    /// 下载规则摘要（v0.8.77 修 7）：适配器行上直接看出"这个站点的下载由它管、怎么管"。
    private func downloadSuffix(_ adapter: DPPAdapter) -> String {
        guard let rules = adapter.download else { return "" }
        var parts: [String] = []
        switch rules.perPageRule {
        case .one: parts.append("每页 1 部")
        case .many: parts.append("每页多部")
        case nil: break
        }
        parts.append("每路 \(rules.connections ?? DPPDownloadRules.defaultConnections) 连接")
        parts.append("有效期 \(rules.tokenMinutes ?? DPPDownloadRules.defaultTokenMinutes) 分钟")
        if let engine = rules.enginePreference { parts.append("方式 \(engine.rawValue)") }
        if let measured = rules.measured, measured.samples >= DPPDownloadRules.measuredMinSamples {
            parts.append(String(format: "实测 %.2f MB/s", measured.parallelBytesPerSecond / 1_048_576))
        }
        if let exclude = rules.exclude, !exclude.isEmpty { parts.append("排除 \(exclude.count) 条") }
        if (rules.consecutiveFailures ?? 0) >= DPPDownloadRules.staleAfterFailures { parts.append("规则待重学") }
        return " · 下载规则：" + parts.joined(separator: " / ")
    }

    private func adapterRow(_ adapter: DPPAdapter) -> some View {
        let pinnedSuffix = DPPAdapterTrustStore.shared.pinnedVersion(adapter: adapter.name).map { " · min v\($0)" } ?? ""
        return SettingsRow(
            adapter.name,
            subtitle: "\(adapter.hosts.joined(separator: ", "))\(pinnedSuffix)\(stalenessSuffix(adapter))\(adapterHealthSuffix(adapter))\(downloadSuffix(adapter))\(adapter.notes.isEmpty ? "" : " — \(adapter.notes)")",
            systemImage: "puzzlepiece.extension"
        ) {
            HStack(spacing: 8) {
                Toggle("", isOn: Binding(
                    // 自动停用行显示为关：拨开即走 setEnabled(true)，同时清
                    // autoDisabled（v0.9.2 件 5）。
                    get: { adapters.isEnabled(adapter) && !adapters.autoDisabled.contains(adapter.name) },
                    set: { adapters.setEnabled($0, for: adapter.name) }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                Button {
                    Task { @MainActor in
                        verifying = adapter.name
                        let report = await DPPAdapterVerifier.verify(adapter)
                        if report.status == "alive" {
                            adapters.markVerified(adapterName: adapter.name)
                        }
                        verifyReports[adapter.name] = report
                        verifying = nil
                        verifyShown = adapter.name
                    }
                } label: {
                    Image(systemName: verifying == adapter.name ? "hourglass" : "stethoscope")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .disabled(verifying != nil)
                .help(String(localized: "Verify this adapter against an open matching tab"))
                .popover(isPresented: Binding(
                    get: { verifyShown == adapter.name },
                    set: { if !$0 { verifyShown = nil } }
                )) {
                    adapterVerifyReport(adapter.name)
                }
                Button {
                    Task { @MainActor in
                        updating = adapter.name
                        let report = await DPPAdapterUpdateChecker.check(adapter)
                        updateReports[adapter.name] = report
                        updating = nil
                        updateShown = adapter.name
                    }
                } label: {
                    Image(systemName: updating == adapter.name
                          ? "hourglass" : "arrow.triangle.2.circlepath")
                        .font(.system(size: 12))
                        .foregroundStyle((updateReports[adapter.name]?.status == .updateAvailable
                                          || updateMonitor.reports[adapter.name]?.status == .updateAvailable)
                                         ? Color.orange : Color.secondary)
                }
                .buttonStyle(.plain)
                .disabled(updating != nil || adapter.sourceURL == nil)
                .help(String(localized: "Check the recorded source URL for a newer package"))
                .popover(isPresented: Binding(
                    get: { updateShown == adapter.name },
                    set: { if !$0 { updateShown = nil } }
                )) {
                    adapterUpdateReport(adapter)
                }
                Menu {
                    Button(String(localized: "Export JSON (Unsigned)…")) { exportAdapter(adapter) }
                    Button(String(localized: "Export Signed Package…")) { exportSignedAdapter(adapter) }
                } label: {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help(String(localized: "Export this adapter (unsigned JSON or a signed package using this Mac's signing key)"))
                .accessibilityIdentifier("dpp.adapter.export.\(adapter.name)")
                Button {
                    historyAdapter = adapter.name
                } label: {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help(String(localized: "Version History…"))
                .accessibilityIdentifier("dpp.adapter.history.\(adapter.name)")
                Button {
                    selectorHealthAdapter = adapter.name
                } label: {
                    Image(systemName: "waveform.path.ecg")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help(String(localized: "Selector Health…"))
                .accessibilityIdentifier("dpp.selectorHealth.open.\(adapter.name)")
                Button {
                    adapters.remove(adapter.name)
                } label: {
                    Image(systemName: "minus.circle")
                        .font(.system(size: 12))
                        .foregroundStyle(.red.opacity(0.7))
                }
                .buttonStyle(.plain)
                .help(String(localized: "Delete"))
            }
        }
    }

    /// 体检结果弹层（v0.9.0 件 9）：状态 + 每视图元素计数（-1 = 选择器抛错）。
    @ViewBuilder
    private func adapterVerifyReport(_ name: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let report = verifyReports[name] {
                Text(report.status == "alive"
                     ? String(localized: "Adapter is alive")
                     : (report.status == "rotten"
                        ? String(localized: "No views matched — the site may have changed")
                        : String(localized: "Open a matching tab first")))
                    .font(.system(size: 11, weight: .semibold))
                if !report.tabURL.isEmpty {
                    Text(report.tabURL)
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                ForEach(report.views, id: \.view) { view in
                    HStack(spacing: 6) {
                        Text(view.view)
                            .font(.system(size: 10, design: .monospaced))
                        Text(view.item)
                            .font(.system(size: 9))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Text(view.elements >= 0 ? "\(view.elements)" : "err")
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .foregroundStyle(view.elements > 0 ? Color.green : Color.orange)
                    }
                }
                if report.status == "alive" {
                    Text("Freshness timestamp updated")
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("Verifying…").font(.system(size: 11))
            }
        }
        .padding(10)
        .frame(width: 280)
    }

    private func adapterUpdateReport(_ adapter: DPPAdapter) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let report = updateReports[adapter.name]
                ?? updateMonitor.reports[adapter.name] {
                Text(report.status == .upToDate
                     ? String(localized: "Up to date")
                     : (report.status == .updateAvailable
                        ? String(localized: "Update available")
                        : String(localized: "Check failed")))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(report.status == .updateAvailable ? Color.orange : Color.secondary)
                Text(report.message)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if report.status == .updateAvailable, let source = adapter.sourceURL,
                   !source.isEmpty {
                    let ignored = updatePrefs.isIgnored(name: adapter.name, remoteDigest: report.remoteDigest)
                    if ignored {
                        Text(String(localized: "Ignored until the package content changes."))
                            .font(.system(size: 10))
                            .foregroundStyle(.orange)
                        Button(String(localized: "Show Again")) {
                            updatePrefs.clear(name: adapter.name)
                        }
                        .controlSize(.small)
                        .accessibilityIdentifier("dpp.ignore.clear")
                    } else if let digest = report.remoteDigest {
                        Button(String(localized: "Ignore This Update")) {
                            _ = updatePrefs.ignore(name: adapter.name, digest: digest, version: report.remoteVersion)
                        }
                        .controlSize(.small)
                        .accessibilityIdentifier("dpp.ignore.set")
                    }
                    Button(String(localized: "Review Update…")) {
                        Task { @MainActor in
                            updating = adapter.name
                            switch await DPPAdapterUpdatePreviewService.preview(name: adapter.name) {
                            case .success(let plan):
                                updatePreviewRequest = DPPAdapterUpdatePreviewRequest(plan: plan)
                            case .failure(let error):
                                updateReports[adapter.name] = .init(
                                    name: adapter.name, status: .failed,
                                    message: error.localizedDescription)
                            }
                            updating = nil
                        }
                    }
                    .controlSize(.small)
                    .disabled(updating != nil)
                    .accessibilityIdentifier("dpp.adapterUpdate.review")
                    Button(String(localized: "Install Update")) {
                        Task { @MainActor in
                            updating = adapter.name
                            do {
                                let installed = try await DPPAdapterStore.shared.installFromURL(
                                    source, confirmUpdate: true)
                                updateReports[adapter.name] = .init(
                                    name: installed.name, status: .upToDate,
                                    message: String(localized: "Installed the latest package"))
                            } catch {
                                updateReports[adapter.name] = .init(
                                    name: adapter.name, status: .failed,
                                    message: error.localizedDescription)
                            }
                            updating = nil
                        }
                    }
                    .controlSize(.small)
                    .disabled(updating != nil)
                }
            } else {
                Text("Checking…").font(.system(size: 11))
            }
            if let source = adapter.sourceURL, !source.isEmpty {
                Text(source)
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .padding(10)
        .frame(width: 300)
    }

    /// 导出可分享的包（v0.8.79 批 3）：实测画像与修订史留在本机，包里只有
    /// 规则与协议体——换台机器导入后行为一致，但速度证据要重新学。
    private func exportAdapter(_ adapter: DPPAdapter) {
        let panel = NSSavePanel()
        panel.title = String(localized: "Export Adapter")
        panel.nameFieldStringValue = FilePathing.sanitizeFileName(adapter.name) + ".json"
        panel.allowedContentTypes = [.json]
        panel.canCreateDirectories = true
        panel.directoryURL = StorageRoot.downloadsDirectory
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                _ = try adapters.exportPackage(named: adapter.name, to: url)
            } catch {
                exportError = error.localizedDescription
            }
        }
    }

    /// v0.9.53 F-24：用本机签名密钥导出标准 Ed25519 签名信封（无密钥时先生成）。
    private func exportSignedAdapter(_ adapter: DPPAdapter) {
        let panel = NSSavePanel()
        panel.title = String(localized: "Export Signed Adapter")
        panel.nameFieldStringValue = FilePathing.sanitizeFileName(adapter.name) + ".json"
        panel.allowedContentTypes = [.json]
        panel.canCreateDirectories = true
        panel.directoryURL = StorageRoot.downloadsDirectory
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in
                guard let info = await AppSecretsVault.shared.ensureDPPSigningKey() else {
                    exportError = String(localized: "Could not create the signing key.")
                    return
                }
                _ = info
                guard await AppSecretsVault.shared.ensureLoadedForUse(),
                      let key = AppSecretsVault.shared.dppSigningKeySnapshot(),
                      !key.isEmpty else {
                    exportError = String(localized: "Could not create the signing key.")
                    return
                }
                do {
                    _ = try adapters.exportSignedPackage(named: adapter.name, to: url,
                                                         privateKeyBase64: key)
                } catch {
                    exportError = error.localizedDescription
                }
            }
        }
    }

    private func pickAndImport() {
        let panel = NSOpenPanel()
        panel.title = String(localized: "Import")
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.json]
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                _ = try adapters.importFile(at: url)
            } catch let error as DPPAdapterStore.ImportError {
                guard let preview = error.confirmationPreview,
                      confirmAdapterUpdate(preview) else {
                    importError = error.localizedDescription
                    return
                }
                do {
                    _ = try adapters.importFile(at: url, confirmUpdate: true)
                } catch {
                    importError = error.localizedDescription
                }
            } catch {
                importError = error.localizedDescription
            }
        }
    }

    /// 同名包内容变化时的确认（v0.9.7 可选轨道 ⑩）：把 hosts/actions 差异
    /// 摆给用户看，确认后才覆盖。
    private func confirmAdapterUpdate(_ preview: DPPAdapterStore.ImportPreview) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = String(localized: "Update Adapter Package?")
        let version = preview.adapter.version.map { "v\($0)" } ?? String(localized: "unversioned")
        alert.informativeText = "\(preview.adapter.name) (\(version)) — \(preview.diff.summary)"
        alert.addButton(withTitle: String(localized: "Update"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        return alert.runModal() == .alertFirstButtonReturn
    }

    /// URL 安装：系统弹窗输入直链（仓库 docs/dpp-adapters/ 的 GitHub raw
    /// 链接、任何静态托管），拉取校验后落盘。
    private func installFromURLPrompt() {
        let alert = NSAlert()
        alert.messageText = String(localized: "Install Adapter from URL")
        alert.informativeText = String(localized: "Paste an http(s) URL to an adapter JSON (e.g. from docs/dpp-adapters).")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 360, height: 24))
        field.placeholderString = "https://…/juejin.json"
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        alert.addButton(withTitle: String(localized: "Install"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        if alert.runModal() == .alertFirstButtonReturn {
            let trimmed = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            Task { @MainActor in
                do {
                    _ = try await adapters.installFromURL(trimmed)
                } catch let error as DPPAdapterStore.ImportError {
                    guard let preview = error.confirmationPreview,
                          confirmAdapterUpdate(preview) else {
                        importError = error.localizedDescription
                        return
                    }
                    do {
                        _ = try await adapters.installFromURL(trimmed, confirmUpdate: true)
                    } catch {
                        importError = error.localizedDescription
                    }
                } catch {
                    importError = error.localizedDescription
                }
            }
        }
    }

    /// 已显式配置过的站点行：三档 Menu + 移除（回到默认档）。
    private func siteModeRow(host: String) -> some View {
        SettingsRow(host, subtitle: nil, systemImage: "globe") {
            HStack(spacing: 8) {
                Picker("", selection: Binding(
                    get: { hub.siteModes[host] ?? config.defaultEventMode },
                    set: { hub.setMode($0, for: host) }
                )) {
                    Text(String(localized: "Off")).tag(PageEventPolicy.modeOff)
                    Text(String(localized: "Draft")).tag(PageEventPolicy.modeDraft)
                    Text(String(localized: "Auto")).tag(PageEventPolicy.modeAuto)
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(width: 90)
                Button {
                    hub.setMode(PageEventPolicy.modeOff, for: host)
                    // 移除显式配置 = 回落到默认档（siteModes 删除该键）
                    hub.removeMode(for: host)
                } label: {
                    Image(systemName: "minus.circle")
                        .font(.system(size: 12))
                        .foregroundStyle(.red.opacity(0.7))
                }
                .buttonStyle(.plain)
                .help(String(localized: "Remove — fall back to the default level"))
            }
        }
    }
}
