import SwiftUI
import WebKit // MemberImportVisibility：FrameProtocolEntry.url 定义面

/// DevTools「DPP」页签（0.6.7）：当前页 Desire 协议声明的只读检查器——
/// 声明树（views 逐字段选择器 / actions 的 effects·danger 标注 / events /
/// warnings）+ 已派发事件流（PageEventHub 环形历史）。
struct DPPInspectorPanel: View {
    @ObservedObject var tab: Tab
    /// 试跑用（v0.7.19）：该窗口的 Agent 会话；nil = 纯只读（离屏快照）。
    var aiSession: AgentSessionStore? = nil
    @ObservedObject private var eventHub = PageEventHub.shared
    @Environment(\.appAccent) private var appAccent
    /// 试跑中的动作名（行内转圈）与逐动作结果（只进检查器，不进对话）。
    @State private var runningActionName: String?
    @State private var runResults: [String: String] = [:]

    var body: some View {
        if let dpp = tab.browser.effectiveProtocol {
            content(dpp)
        } else {
            undeclared
        }
    }

    private var undeclared: some View {
        VStack(spacing: 8) {
            Image(systemName: "doc.text.magnifyingglass")
                .font(.system(size: 22))
                .foregroundStyle(.secondary)
            Text("No DPP declaration on this page")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("Pages declare views/actions/events via DPP (L1-L3). See desire.mankong.icu — demo hall has live examples.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 280)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func content(_ dpp: DesireProtocol) -> some View {
        let provenance = DPPProvenanceService.report(for: tab)
        return List {
            declarationSection(dpp)
            provenanceSection(provenance)
            if !tab.browser.frameProtocols.isEmpty { framesSection }
            if !dpp.views.isEmpty { viewsSection(dpp.views, provenance: provenance) }
            if !dpp.actions.isEmpty { actionsSection(dpp.actions, provenance: provenance) }
            if !dpp.events.isEmpty { eventsSection(dpp.events) }
            firedEventsSection
            decisionsSection
            if !dpp.warnings.isEmpty { warningsSection(dpp.warnings) }
        }
        .listStyle(.inset)
    }

    // MARK: - Sources & priority (v0.9.47 F-17)

    private func provenanceSection(_ report: DPPProvenanceCore.Report) -> some View {
        Section("Sources & priority") {
            let page = report.pageLayer.map { "L" + $0 } ?? "—"
            let adapter = report.adapterApplied ?? "none"
            let frameCount = report.frames.count
            let site = report.fields["contentMain"] == "site:well-known"
                || report.collections.values.contains { $0.values.contains("site:well-known") }
            Text("Page \(page) · Adapter: \(adapter) · \(frameCount) frame(s) · Site \(site ? "well-known" : "none")")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("dpp.provenance.summary")
            if !report.verified {
                Text("Provenance could not be verified against the effective protocol.")
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }
            if !report.adapterCandidates.isEmpty {
                DisclosureGroup("Adapter candidates (\(report.adapterCandidates.count))") {
                    ForEach(Array(report.adapterCandidates.enumerated()), id: \.offset) { _, candidate in
                        HStack(spacing: 6) {
                            Text(candidate.name).font(.system(size: 11, design: .monospaced))
                            if candidate.selected {
                                tag("selected", appAccent)
                            }
                            if candidate.autoDisabled {
                                tag("auto-disabled", .orange)
                            } else if !candidate.enabled {
                                tag("disabled", .secondary)
                            }
                            Spacer()
                            if let version = candidate.version {
                                Text("v\(version)").font(.caption2).foregroundStyle(.tertiary)
                            }
                        }
                    }
                }
                .accessibilityIdentifier("dpp.provenance.adapters")
            }
            if !report.shadowed.isEmpty {
                DisclosureGroup("Shadowed declarations (\(report.shadowed.count)\(report.shadowedTruncated ? "+" : ""))") {
                    ForEach(Array(report.shadowed.prefix(100).enumerated()), id: \.offset) { _, shadow in
                        Text("\(shadow.collection).\(shadow.key) ← \(shadow.loser) (winner \(shadow.winner)\(shadow.sameValue ? ", same value" : ""))")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
                .accessibilityIdentifier("dpp.provenance.shadowed")
            }
        }
    }

    private func sourceTag(_ collection: String, _ key: String,
                           _ report: DPPProvenanceCore.Report) -> String? {
        guard let source = report.collections[collection]?[key],
              source != "unknown" else { return nil }
        return source
    }

    // MARK: - 声明段

    private func declarationSection(_ dpp: DesireProtocol) -> some View {
        Section("Declaration") {
            // 适配包来源徽标（warnings 里的 "adapter: <name>" 戳——b32a84f 引入）。
            // 有适配包参与时一眼看出"这份协议不是页面自己写的"。
            let adapterNames = dpp.warnings.compactMap { w -> String? in
                w.hasPrefix("adapter: ") ? String(w.dropFirst("adapter: ".count)) : nil
            }
            if !adapterNames.isEmpty {
                HStack(spacing: 6) {
                    Text("Adapter")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    ForEach(adapterNames, id: \.self) { name in
                        HStack(spacing: 4) {
                            Image(systemName: "puzzlepiece.extension.fill")
                                .font(.system(size: 9, weight: .medium))
                            Text(name)
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .foregroundStyle(appAccent)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(appAccent.opacity(0.12)))
                        .help(String(localized: "Third-party adapter package contributes to this declaration"))
                    }
                }
            }
            row("Profile", dpp.profile)
            row("Page type", dpp.pageType)
            row("Content main", dpp.contentMain)
            ForEach(Array(dpp.sections.keys).sorted(), id: \.self) { key in
                row("Section: \(key)", dpp.sections[key])
            }
            ForEach(Array(dpp.ignore).sorted(), id: \.self) { sel in
                row("Ignore", sel)
            }
        }
    }

    /// 跨源标注（0.7.2）：声明聚合自哪些框架（含跨源 iframe）——每框架
    /// 一行，跨源框架用朱色标签亮出，视图/动作条目里的 frame 标签对应这里。
    private var framesSection: some View {
        Section("Declaration frames (\(tab.browser.frameProtocols.count))") {
            ForEach(tab.browser.frameProtocols, id: \.url.absoluteString) { fp in
                HStack {
                    Text(fp.url.absoluteString)
                        .font(.system(size: 11, design: .monospaced))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                    Spacer()
                    if isCrossOrigin(fp.url) {
                        tag("cross-origin", .red)
                    } else {
                        tag("frame", .secondary)
                    }
                }
            }
        }
    }

    /// sourceFrame 与页面主框架不同源时返回 true（检查器/审批卡标注口径）。
    private func isCrossOrigin(_ frameURL: URL) -> Bool {
        frameURL.host != tab.browser.webView.url?.host
    }

    /// sourceFrame URL 字符串 → 检查器标签用的 host（解析失败给截断原文）。
    private func frameTag(_ sourceFrame: String?) -> String? {
        guard let sourceFrame,
              let host = URL(string: sourceFrame)?.host, !host.isEmpty else {
            return sourceFrame.map { String($0.prefix(24)) }
        }
        return host
    }

    // MARK: - Views

    private func viewsSection(_ views: [String: DesireProtocol.ProtocolView],
                              provenance: DPPProvenanceCore.Report) -> some View {
        // 显式中间数组：Dictionary.sorted 的元组 + 条件解包在 List 内会触发
        // ForEach 推断爆炸（Binding<C> 误选），先物化成具名元组数组。
        let rows: [(name: String, view: DesireProtocol.ProtocolView)] =
            views.keys.sorted().compactMap { name in views[name].map { (name, $0) } }
        return Section("Views (\(rows.count))") {
            ForEach(rows, id: \.name) { row in
                DisclosureGroup {
                    ForEach(fieldRows(row.view.fields), id: \.key) { fr in
                        row2(fr.key, fr.value)
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text(row.name).font(.system(size: 12, weight: .medium))
                        if let source = sourceTag("views", row.name, provenance) {
                            tag(source, .secondary)
                        }
                        if let host = frameTag(row.view.sourceFrame) {
                            tag("frame: \(host)", .red)
                        }
                    }
                }
            }
        }
    }

    /// 字段行物化（ViewBuilder 内 for 循环在此 WebKit/Swift 组合下受限时的
    /// 规避——数据先成具名元组数组再 ForEach）。
    private func fieldRows(_ fields: [String: DesireProtocol.FieldSpec]) -> [(key: String, value: String)] {
        fields.keys.sorted().compactMap { key in
            fields[key].map { (key, fieldText($0)) }
        }
    }

    private func row2(_ title: String, _ value: String?) -> some View {
        HStack {
            Text(title).font(.caption)
            Spacer()
            if let value, !value.isEmpty {
                Text(value)
                    .font(.system(size: 11, design: .monospaced))
                    .lineLimit(2)
                    .textSelection(.enabled)
            }
        }
    }

    // MARK: - Actions

    private func actionsSection(_ actions: [DesireProtocol.ProtocolAction],
                                provenance: DPPProvenanceCore.Report) -> some View {
        Section("Actions (\(actions.count))") {
            ForEach(actions, id: \.name) { action in
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(action.name)
                            .font(.system(size: 12, weight: .medium, design: .monospaced))
                        if let source = sourceTag("actions", action.name, provenance) {
                            tag(source, .secondary)
                        }
                        if action.danger == true {
                            tag("danger", .red)
                        }
                        if action.effects == "outbound" {
                            tag("outbound", .orange)
                        }
                        if let host = frameTag(action.sourceFrame) {
                            tag("frame: \(host)", .red)
                        }
                        Spacer(minLength: 8)
                        // 试跑（v0.7.19）：走**与回合同一**的闸门——内部动作
                        // 直跑；persist/outbound/danger 会弹审批卡（审批规则、
                        // 白名单、DPP 站点放行全部照常生效，不是绕过审批的侧门）。
                        if let aiSession {
                            if runningActionName == action.name {
                                ProgressView().controlSize(.mini)
                            } else {
                                Button(String(localized: "Run")) {
                                    runAction(action, session: aiSession)
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(appAccent)
                                .help(String(localized: "Run this declared action through the same approval gate the agent uses"))
                            }
                        }
                    }
                    if let run = action.run, !run.isEmpty {
                        Text(run)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(3)
                    }
                    if let result = runResults[action.name] {
                        Text(result)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(result.hasPrefix("Error:") ? .red : .secondary)
                            .lineLimit(4)
                            .textSelection(.enabled)
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    /// 试跑一个声明动作：审批卡会落在 Agent 面板——先把**本窗口**的面板亮
    /// 出来（显式点名会话；无审批时也无害）。结果只显示在检查器里。
    private func runAction(_ action: DesireProtocol.ProtocolAction, session: AgentSessionStore) {
        runningActionName = action.name
        runResults[action.name] = nil
        if let sessionID = AgentScheduler.shared.liveSessions()
            .first(where: { $0.store === session })?.id.uuidString {
            NotificationCenter.default.post(name: .desireShowAgentPanel,
                                            object: nil,
                                            userInfo: ["session": sessionID])
        }
        Task { @MainActor in
            let result = await session.runInspectorToolCall(name: "pageAction",
                                                            arguments: ["name": action.name, "args": [:]])
            runResults[action.name] = String(result.prefix(600))
            runningActionName = nil
        }
    }

    // MARK: - Events

    private func eventsSection(_ events: [String: DesireProtocol.ProtocolEvent]) -> some View {
        Section("Events (\(events.count))") {
            ForEach(events.keys.sorted(), id: \.self) { name in
                HStack(spacing: 6) {
                    row(name, Self.eventSummary(events[name]))
                    Button {
                        simulate(name)
                    } label: {
                        Image(systemName: "play.circle")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Simulate")
                }
            }
        }
    }

    /// 手动触发一次事件（v0.9.1 件 4）：走与页面完全相同的模式/防抖/限频/
    /// 审批入口，用来验证站点的 draft/auto 配置，不需要等页面真的变化。
    private func simulate(_ name: String) {
        guard let host = URL(string: tab.urlString)?.host
                ?? tab.browser.webView.url?.host else { return }
        PageEventHub.shared.handleEvent(host: host, eventName: name,
                                        detail: ["simulated": "1"])
    }

    /// 事件行摘要：watch + on/debounce/compare（非 ViewBuilder，可自由用 var）。
    private static func eventSummary(_ event: DesireProtocol.ProtocolEvent?) -> String {
        var summary = event?.watch ?? ""
        if let on = event?.on, on != DPPEventCore.onAppear { summary += " · on:\(on)" }
        if let debounce = event?.debounce { summary += " · \(debounce)s" }
        if let compare = event?.compare {
            let op = compare.gt != nil ? ">" : (compare.lt != nil ? "<" : "=")
            if let threshold = compare.threshold { summary += " · \(op)\(threshold)" }
        }
        return summary
    }

    // MARK: - 已派发事件流

    private var firedEventsSection: some View {
        Section("Fired events (latest \(eventHub.firedEvents.count))") {
            if eventHub.firedEvents.isEmpty {
                Text("No events yet.")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            } else {
                ForEach(eventHub.firedEvents) { ev in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(ev.host).font(.caption2).foregroundStyle(.tertiary)
                            Spacer()
                            Text(ev.at, style: .time).font(.caption2).foregroundStyle(.tertiary)
                        }
                        Text(ev.name)
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                        if !ev.detail.isEmpty {
                            Text(ev.detail.map { "\($0.key)=\($0.value)" }.sorted().joined(separator: " "))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    // MARK: - 决策流（v0.9.1 件 4）

    /// 每次事件到达的结局：fired / 被 off 抑制 / 防抖 / 限频 / 无投递目标。
    /// 这是"为什么没触发"的答案，和上面只显示已派发事件的流互补。
    private var decisionsSection: some View {
        Section("Event history") {
            if eventHub.decisions.isEmpty {
                Text("No events yet.")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            } else {
                ForEach(Array(eventHub.decisions.prefix(50))) { decision in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(verbatim: decision.outcome)
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .foregroundStyle(outcomeColor(decision.outcome))
                            Text(decision.name)
                                .font(.system(size: 11, weight: .medium, design: .monospaced))
                            Spacer()
                            Text(decision.at, style: .time)
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                        Text(decision.host)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                        if let wait = decision.nextAllowedIn {
                            Text(verbatim: "retry in \(Int(wait.rounded()))s")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        if !decision.detail.isEmpty {
                            Text(decision.detail.map { "\($0.key)=\($0.value)" }
                                .sorted().joined(separator: " "))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    private func outcomeColor(_ outcome: String) -> Color {
        switch outcome {
        case "fired": return .green
        case "suppressedOff", "disabled": return .secondary
        case "debounced", "rateLimited": return .orange
        case "noDeliveryTarget": return .red
        default: return .secondary
        }
    }

    // MARK: - Warnings

    private func warningsSection(_ warnings: [String]) -> some View {
        // "adapter: <name>" 是来源戳不是警告（Declaration 段已有专属徽标）。
        let parseWarnings = warnings.filter { !$0.hasPrefix("adapter: ") }
        return Section("Parse warnings") {
            ForEach(parseWarnings, id: \.self) { w in
                Text(w).font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Helpers

    private func row(_ title: String, _ value: String?) -> some View {
        HStack {
            Text(title).font(.caption)
            Spacer()
            if let value, !value.isEmpty {
                Text(value)
                    .font(.system(size: 11, design: .monospaced))
                    .lineLimit(2)
                    .textSelection(.enabled)
            }
        }
    }

    private func fieldText(_ spec: DesireProtocol.FieldSpec?) -> String {
        guard let spec else { return "" }
        if let type = spec.type { return "\(spec.expression) (\(type))" }
        return spec.expression
    }

    private func tag(_ text: String, _ color: Color) -> some View {
        Text(text)
            .font(.system(size: 9, weight: .semibold))
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(color.opacity(0.15), in: Capsule())
            .foregroundStyle(color)
    }
}
