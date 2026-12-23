import AppKit
import SwiftUI

/// Header strip for the AI panel. Shows a brand mark, an animated status
/// dot when streaming, and trailing
/// actions (history / clear).
struct AgentHeaderView: View {
    /// 应用强调色（见 AppAccent.swift：Color.accentColor 不可用）。
    @Environment(\.appAccent) private var appAccent: Color
    @ObservedObject var store: AgentSessionStore
    /// 单价表的**独立观察**：状态行的成本是从 `preference.modelPrices` 算出来的，
    /// 而 `store.preference` 只是 store 的一个 `let` —— SwiftUI 不会因此建立依赖，
    /// 改价（或在设置里填价）后头部不会重绘，chip 会一直不出现（实测踩到）。
    @ObservedObject var preference: AgentPreferenceStore
    let hasHistory: Bool
    var hasArchive: Bool = false
    /// 归档回合入口（v0.9.27 ②-1）：当前会话有归档时可用。
    var onShowArchive: (() -> Void)?
    /// 历史入口（独立窗口里上移到侧栏会话区 → 传 nil 隐藏头部按钮）。
    var onShowHistory: (() -> Void)?
    var onShowCapabilities: (() -> Void)?
    /// 「从会话提炼技能」（v0.7.22 旗舰）：当前会话 → 技能草稿 → 编辑器预填。
    var onDistillSkill: (() -> Void)?
    var onShowTrace: (() -> Void)?
    var onShowStats: (() -> Void)?
    var onShowMemory: (() -> Void)?
    var onShowWhiteboard: (() -> Void)?
    var onToggleBall: (() -> Void)?
    var onNewChat: (() -> Void)?

    @Environment(\.openWindow) private var openWindow
    /// 多 Agent roster：人设名册观察 + 本窗口绑定切换。
    @ObservedObject var roster = AgentRosterStore.shared

    /// 会话接力（v0.8.1）：其它活窗口（排除本窗口与没有会话的壳）。
    private var handoffTargets: [AgentScheduler.RegisteredSession] {
        AgentScheduler.shared.liveSessions().filter {
            $0.store !== nil && $0.store !== store && $0.store?.conversationId != nil
        }
    }

    var body: some View {
        HStack(spacing: 8) {
            brandMark

            VStack(alignment: .leading, spacing: 0) {
                // 多窗口 Agent：>1 窗口时显示本窗口名（面板归属一目了然，
                // "在窗口 2 执行"这类指令的锚点）。
                if let windowName = store.windowTitle,
                   AgentScheduler.shared.liveSessions().count > 1 {
                    Text(windowName)
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .help("This panel is bound to this window")
                }
                personaTitle
                statusLine
            }

            Spacer(minLength: 4)

            // 跨窗口 Agent 会话指示器（v0.9.0）：其他窗口有活跃会话时显示。
            CrossWindowSessionsIndicator(currentStore: store)

            // 后台任务 chip（v0.8.59 自输入框上方移来）：运行中任务常驻可见。
            AgentJobsChip(conversationID: store.conversationId)
            AgentTaskPagesChip(sessionStore: store)

            if store.fullAccess {
                fullAccessBadge
            }

            if store.isProcessing {
                if store.isPaused {
                    Button {
                        store.resume()
                    } label: {
                        Image(systemName: "play.fill")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.green)
                            .frame(width: 22, height: 22)
                    }
                    .buttonStyle(.plain)
                    .help("Resume (paused between steps)")
                } else {
                    Button {
                        store.pause()
                    } label: {
                        Image(systemName: "pause.fill")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.orange)
                            .frame(width: 22, height: 22)
                    }
                    .buttonStyle(.plain)
                    .help("Pause (stops before the next step)")
                }
                stopButton
            }

            if let onShowCapabilities {
                HoverIcon(
                    systemName: "sparkles.rectangle.stack",
                    action: onShowCapabilities,
                    help: "Agent capabilities & tools"
                )
            }

            if let onShowTrace {
                HoverIcon(
                    systemName: "point.topleft.down.to.point.bottomright.curvepath",
                    action: onShowTrace,
                    help: "Trace — what the agent actually did, with timings"
                )
            }
            if let onShowStats {
                HoverIcon(
                    systemName: "chart.bar.xaxis",
                    action: onShowStats,
                    help: "Usage"
                )
            }
            if let onShowMemory {
                HoverIcon(
                    systemName: "brain.head.profile",
                    action: onShowMemory,
                    help: "Memory"
                )
            }

            if let onShowWhiteboard {
                HoverIcon(
                    systemName: "paintpalette",
                    action: onShowWhiteboard,
                    help: "Whiteboard — agent-drawn mind maps / flowcharts / charts"
                )
            }

            if let onToggleBall {
                HoverIcon(
                    systemName: "circle.circle",
                    action: onToggleBall,
                    help: "Agent floating ball"
                )
            }

            if let onShowArchive {
                HoverIcon(
                    systemName: "archivebox",
                    action: onShowArchive,
                    help: "Archived turns"
                )
                .opacity(hasArchive ? 1 : 0.35)
                .disabled(!hasArchive)
            }

            if let onShowHistory {
                HoverIcon(
                    systemName: "clock.arrow.circlepath",
                    action: onShowHistory,
                    help: "Conversation history"
                )
                .opacity(hasHistory ? 1 : 0.35)
                .disabled(!hasHistory)
            }

            if let onNewChat {
                HoverIcon(
                    systemName: "plus.bubble",
                    action: onNewChat,
                    help: "New chat"
                )
            }

            HoverIcon(
                systemName: "trash",
                action: { store.clear() },
                help: "Clear conversation"
            )
            .opacity(canClear ? 1 : 0.35)
            .disabled(!canClear)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(headerBackground)
        .overlay(alignment: .bottom) {
            Divider()
                .opacity(0.6)
        }
    }

    // MARK: - Sub-views

    /// 标题 = 本窗口绑定的人设名（绑定了人设时），点击弹人设切换菜单。
    /// 没有人设名册条目时保持纯文本 "Agent"。
    @ViewBuilder
    private var personaTitle: some View {
        let boundName = roster.displayName(for: store.registryID)
        if roster.personas.isEmpty && boundName == nil {
            Text("Agent")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.primary)
        } else {
            Menu {
                Button(String(localized: "Default persona")) {
                    store.personaID = nil
                }
                .disabled(store.personaID == nil)
                Divider()
                ForEach(roster.personas) { persona in
                    Button(persona.name) {
                        store.personaID = persona.id
                    }
                    .disabled(store.personaID == persona.id)
                }
                if !preference.profiles.isEmpty {
                    Divider()
                    Button(String(localized: "Model: follow global")) {
                        store.modelProfileID = nil
                    }
                    .disabled(store.modelProfileID == nil)
                    ForEach(preference.profiles) { profile in
                        Button(String(localized: "Model: \(profile.name)")) {
                            store.modelProfileID = profile.id
                        }
                        .disabled(store.modelProfileID == profile.id)
                    }
                }
                Divider()
                ForEach(AgentMode.allCases, id: \.self) { mode in
                    Button(String(localized: "Mode: \(mode.displayName)")) {
                        store.modeBinding = mode
                    }
                    .disabled(store.effectiveMode == mode)
                }
                if !handoffTargets.isEmpty {
                    Divider()
                    Menu(String(localized: "Hand off conversation to")) {
                        ForEach(handoffTargets) { entry in
                            if let target = entry.store {
                                Button(entry.windowTitle ?? entry.displayLabel) {
                                    store.handOffConversation(to: target)
                                }
                                .disabled(store.isProcessing || target.isProcessing)
                            }
                        }
                    }
                    .disabled(store.conversationId == nil || store.isProcessing)
                }
                if let onDistillSkill {
                    Divider()
                    Button(String(localized: "Distill Skill from This Conversation…")) {
                        onDistillSkill()
                    }
                    .disabled(store.messages.isEmpty)
                }
            } label: {
                Text(boundName ?? "Agent")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help(String(localized: "Switch persona for this window"))
        }
    }

    private var brandMark: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            appAccent,
                            appAccent.opacity(0.7),
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            Image(systemName: "sparkles")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
        }
        .frame(width: 22, height: 22)
        .shadow(color: appAccent.opacity(0.25), radius: 3, y: 1)
    }

    private var statusLine: some View {
        HStack(spacing: 4) {
            // 状态点：**只有真的在忙时才脉动**。此前 `onAppear` 无条件置 `isDotPulsing = true`，
            // 于是 Ready 状态下绿灯也在闪；而 `.animation(repeatForever, value:)` 在面板
            // 频繁重绘（打开面板时的布局/滚动/task）会不断重启动画，看起来就是"闪动"。
            // 脉动改成按**时间**算（TimelineView）：纯时间函数，重绘不会打断它，不忙时连
            // 这个分支都不存在。
            if store.isProcessing {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
                    let phase = context.date.timeIntervalSinceReferenceDate
                        .truncatingRemainder(dividingBy: 1.6) / 1.6
                    Circle()
                        .fill(statusColor)
                        .frame(width: 6, height: 6)
                        .scaleEffect(0.62 + 0.38 * (0.5 + 0.5 * cos(phase * 2 * .pi)))
                }
            } else {
                Circle()
                    .fill(statusColor)
                    .frame(width: 6, height: 6)
            }
            Text(statusText)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            // 回合进行中显示已用时：长工具跑起来时，"在动"和"卡住"的区别就在这。
            // TimelineView 只包裹这一小块文字，不会带动整块面板重绘。
            if store.isProcessing, let started = store.processingStartedAt {
                TimelineView(.periodic(from: started, by: 1)) { context in
                    let seconds = max(0, Int(context.date.timeIntervalSince(started)))
                    Text(verbatim: "· \(seconds)s")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.tertiary)
                }
            }
            // 上下文占用：口径与 `compactForContext` 相同，所以它变红时就是
            // "快要压缩 / 快要开始丢上下文"的时候（累计 token 数对用户没有行动意义）。
            if store.contextFraction >= 0.02 {
                HStack(spacing: 3) {
                    Image(systemName: contextSymbol)
                        .font(.system(size: 9))
                    Text(verbatim: "\(Int((store.contextFraction * 100).rounded()))%")
                        .font(.system(size: 10, design: .monospaced))
                }
                .foregroundStyle(contextColor)
                .help(contextHelp)
            }
            // 会话预算（v0.7.18）：开了预算且已用 ≥80% 当前档位额度时出现——
            // 橙 = 将到档位上限、红 = 已到（回合会停在步骤边界等你）。
            if let budgetChip {
                HStack(spacing: 3) {
                    Image(systemName: "target")
                        .font(.system(size: 9))
                    Text(verbatim: "\(budgetChip.percent)%")
                        .font(.system(size: 10, design: .monospaced))
                }
                .foregroundStyle(budgetChip.color)
                .help(budgetChip.help)
            }
            // 本对话累计成本：只在**填过单价**时出现（没填 = 显示不出来，不显示 $0）。
            // 金额小、要能一眼扫过，所以固定等宽 + tertiary。
            if let cost = costText {
                Text(verbatim: cost)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .help(usageHelp)
            }
        }
    }

    /// 本对话成本（nil = 还没有任何 token 记录）。已知/部分/未知三态都显式展示，
    /// 不把未定价隐藏成“没有成本”（v0.9.34 A-04）。
    private var costText: String? {
        let usage = store.conversationUsage
        guard !usage.isEmpty else { return nil }
        let summary = AgentCostPresentationCore.summary(for: usage)
        switch summary.state {
        case .known:
            return summary.formattedTotal
        case .partial:
            if let known = summary.formattedKnown { return "Partial \(known)" }
            return String(localized: "Partial pricing")
        case .unknown:
            return String(localized: "Price not set")
        }
    }

    /// 会话预算 chip（nil = 未启用预算，或还在当前档位的 80% 以下）。
    private var budgetChip: (percent: Int, color: Color, help: String)? {
        let budget = preference.tokenBudget
        guard budget > 0 else { return nil }
        let state = store.budgetState
        guard state == .warning || state == .stopped else { return nil }
        let used = store.conversationUsage.totalTokens
        return (
            percent: AgentBudget.percent(used: used, budget: budget, stopLevel: store.budgetStopLevel),
            color: state == .stopped ? .red : .orange,
            help: String(localized: "Session budget: \(AgentUsage.formatTokens(used)) / \(AgentUsage.formatTokens(budget)) tokens (tier \(store.budgetStopLevel))")
        )
    }

    /// 悬停说明：把"这个数是怎么来的"说清——哪来的 token、按谁的单价、有没有没算进去的。
    private var usageHelp: String {
        let usage = store.conversationUsage
        var text = String(localized: "This conversation")
            + String(format: " · %@ tokens", AgentUsage.formatTokens(usage.totalTokens))
            + String(format: " (%@ in / %@ out)",
                     AgentUsage.formatTokens(usage.promptTokens),
                     AgentUsage.formatTokens(usage.completionTokens))
        if let cost = usage.formattedUSD {
            text += String(format: " · %@", cost)
        }
        if usage.hasUnpriced {
            text += " · " + String(localized: "Some calls have no price set — the amount would be incomplete")
            if let known = usage.knownUSD {
                text += " · " + String(localized: "known part \(AgentUsage.formatUSD(known))")
            }
            if !usage.unpricedModels.isEmpty {
                text += " · " + usage.unpricedModels.joined(separator: ", ")
            }
        }
        return text
    }

    /// 上下文占用的颜色分级：60% 起提醒、85% 起警告。**不再引导 /new**——
    /// 落盘历史超预算时回合结束会自动持久化压缩（归档 + 摘要），用户无需
    /// 开新会话（2026-11-15 用户定案）。
    /// **压缩生效时只给橙色**：历史超预算、请求侧已把最老轮次裁进摘要，
    /// 这是设计内运转而不是错误（2026-11-15 前的口径把落盘全文/预算封顶
    /// 100% 永远显示红 ⚠️，看起来像"自动压缩没触发"）。只有 stuck（超
    /// 预算且没有可裁轮次）才是真红。
    private var contextColor: Color {
        if store.contextOverStuck { return .red }
        if store.contextCompacted { return .orange }
        if store.contextFraction >= 0.85 { return .red }
        if store.contextFraction >= 0.6 { return .orange }
        return .secondary
    }

    private var contextSymbol: String {
        if store.contextCompacted || store.contextOverStuck { return "arrow.triangle.2.circlepath" }
        return store.contextFraction >= 0.6 ? "exclamationmark.triangle.fill" : "gauge.medium"
    }

    /// 提示里带上"最近一次请求的 prompt token"，但主信号是百分比。
    private var contextHelp: String {
        var text = String(localized: "Context") + String(format: " %d%%", Int((store.contextFraction * 100).rounded()))
        if store.lastPromptTokens > 0 {
            text += String(format: " · ≈%.1fk tokens", Double(store.lastPromptTokens) / 1000)
        }
        if store.contextOverStuck {
            text += " · " + String(localized: "Will auto-compact into a summary when this turn ends")
        } else if store.contextCompacted {
            text += " · " + String(localized: "Oldest turns were compacted into a summary — the request stays within budget")
        } else if store.contextFraction >= 0.6 {
            text += " · " + String(localized: "Context is getting long — it will auto-compact when it exceeds the budget")
        }
        return text
    }

    private var fullAccessBadge: some View {
        HStack(spacing: 3) {
            Image(systemName: "bolt.shield.fill")
                .font(.system(size: 8, weight: .bold))
            Text("FULL ACCESS")
                .font(.system(size: 9, weight: .bold))
        }
        .foregroundStyle(.orange)
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(Capsule().fill(Color.orange.opacity(0.15)))
        .overlay(Capsule().stroke(Color.orange.opacity(0.5), lineWidth: 0.8))
        .help("All tools run without approval — including code execution. Toggle in the input bar.")
    }

    private var stopButton: some View {
        Button {
            store.cancel()
        } label: {
            HStack(spacing: 3) {
                Image(systemName: "stop.fill")
                    .font(.system(size: 8))
                Text("Stop")
                    .font(.system(size: 10, weight: .medium))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Capsule().fill(Color.red.opacity(0.85)))
        }
        .buttonStyle(.plain)
        .help("Stop generation")
        .transition(.scale.combined(with: .opacity))
    }

    private var headerBackground: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
            LinearGradient(
                colors: [
                    appAccent.opacity(0.04),
                    Color.clear,
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }

    // MARK: - Computed

    private var canClear: Bool {
        !store.messages.isEmpty
    }

    private var statusColor: Color {
        if store.isProcessing { return Color.orange }
        if !store.messages.isEmpty { return Color.green }
        return Color.secondary.opacity(0.5)
    }

    private var statusText: String {
        if store.isProcessing {
            if let action = store.currentAction {
                return "Running \(action)…"
            }
            return "Thinking…"
        }
        if !store.messages.isEmpty { return "Ready" }
        return "Idle"
    }
}
