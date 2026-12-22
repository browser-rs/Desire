import SwiftUI

/// Inline approval prompt shown above the input bar when the agent wants to
/// run a tool that isn't read-only (and isn't whitelisted).
///
/// Renders the tool name, a risk-tier badge (color-coded), a short summary
/// of the arguments, and three buttons:
/// - **Allow Once** — run this call only.
/// - **Always Allow** — whitelist the tool for future calls in this session
///   and beyond. Disabled for `.dangerous` tools (those always prompt).
/// - **Deny** — refuse; the agent is told the user declined.
///
/// See `docs/ARCHITECTURE.md` (AgentRuntime v2, roadmap L3 stage 2).
struct ToolApprovalBar: View {
    let approval: PendingToolApproval
    let onAllowOnce: () -> Void
    let onAlwaysAllow: () -> Void
    let onDeny: () -> Void
    /// 站点级放行（0.8.1）：通用工具的审批卡——「本工具 + 本网站」持久允许。
    /// DPP pageAction 时由 store 落成「站点 × 动作」授权（0.6.7）。
    var onAlwaysAllowOnSite: ((String) -> Void)? = nil
    /// 站点级拒绝（0.8.1）：持久拒绝该工具在此站点上执行（可吊销）。
    var onDenyOnSite: ((String) -> Void)? = nil
    /// 审批时记录的页面 host（供按钮文案）。
    var siteHost: String? = nil
    /// 跨源标注（0.7.2）：动作声明自跨源子框架时的框架 host——nil = 主框架声明。
    var sourceFrameHost: String? = nil
    /// 看现场（v0.8.23）：专注模式展开 Agent 的浏览面板再决定是否放行。
    var onShowLivePage: (() -> Void)? = nil
    /// 批准本轮剩余同类调用（v0.8.80 批 3）：同工具 + 同站点 + 同参数键集合。
    var onAllowRestOfTurn: (() -> Void)? = nil
    /// 购买审批摘要（v0.9.11）：金额/商户/币种来自页面声明的 orderSummary。
    var purchase: PurchaseCore.Intent? = nil
    var purchaseNotes: [String] = []
    /// 出站审批摘要（v0.9.12）：邮件/DPP send-message/submit/reply。
    var outbound: OutboundCore.Request? = nil
    var outboundNotes: [String] = []
    /// 破坏性动作提示（v0.9.17 ③-2）：非空时隐藏 Always Allow / 站点放行 / 批量放行。
    var actionNotes: [String] = []
    /// 本次审批的真实 gate 决定依据（v0.9.31 A-01）。
    var explanation: ApprovalDecisionCore.Explanation? = nil
    /// 高风险写操作变更预览（v0.9.50 A-21）。
    var actionPlan: ActionPlanPreviewCore.Snapshot? = nil

    private var isPurchase: Bool { purchase != nil }
    private var isOutbound: Bool { outbound != nil }
    private var isDestructive: Bool { !actionNotes.isEmpty }
    private var isRestrictedSend: Bool { isPurchase || isOutbound || isDestructive || actionPlan != nil }

    private var actionTitle: String {
        if actionPlan != nil { return String(localized: "Approve Change") }
        if isPurchase { return String(localized: "Place Order") }
        if let outbound {
            return outbound.channel == .email
                ? String(localized: "Send Email")
                : String(localized: "Allow Send")
        }
        return "Allow Once"
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            riskBadge
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(approval.toolCall.function.name)
                        .font(.system(.callout, design: .monospaced).weight(.semibold))
                    Text(approval.risk.displayName)
                        .font(.caption2)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(riskColor.opacity(0.15), in: Capsule())
                        .foregroundStyle(riskColor)
                }
                if !approval.argumentsSummary.isEmpty {
                    Text(approval.argumentsSummary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                if let purchase {
                    purchaseCard(purchase)
                }
                if let outbound {
                    outboundCard(outbound)
                }
                if isDestructive {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(actionNotes.prefix(3)), id: \.self) { note in
                            Label(note, systemImage: "exclamationmark.triangle")
                                .font(.caption2)
                                .foregroundStyle(.orange)
                        }
                    }
                }
                if let mcpServer = MCPToolRiskRegistry.serverName(
                    for: approval.toolCall.function.name) {
                    HStack(spacing: 4) {
                        Image(systemName: "server.rack")
                        Text("MCP · \(mcpServer)")
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
                if let sourceFrameHost {
                    Label("声明来自嵌入框架 \(sourceFrameHost)（跨源）——步骤将在该框架内执行",
                          systemImage: "square.stack.3d.forward.filled")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                if let explanation {
                    ApprovalDecisionReasonsView(explanation: explanation)
                }
                if let actionPlan {
                    actionPlanCard(actionPlan.preview)
                }
                // 批量放行预览（v0.8.81 批 3）：批之前先看到会放行几条/什么形状。
                if onAllowRestOfTurn != nil, approval.risk != .dangerous, !isRestrictedSend {
                    batchPreview
                }
                HStack(spacing: 8) {
                    Button(actionTitle, action: onAllowOnce)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    if !isRestrictedSend {
                        Button("Always Allow", action: onAlwaysAllow)
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(approval.risk == .dangerous)
                        if let onAllowRestOfTurn {
                            Button(String(localized: "Allow Rest of Turn"), action: onAllowRestOfTurn)
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .disabled(approval.risk == .dangerous)
                                .help("Approve the same tool with the same argument shape for the rest of this turn")
                        }
                        if let onAlwaysAllowOnSite {
                            Button("Always on \(siteHost ?? "this site")", action: { onAlwaysAllowOnSite(siteHost ?? "") })
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                        }
                    }
                    if let onShowLivePage {
                        Button(String(localized: "Show Page"), action: onShowLivePage)
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }
                    Button(isRestrictedSend ? String(localized: "Cancel") : "Deny",
                           role: .destructive, action: onDeny)
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    if let onDenyOnSite, let siteHost, !siteHost.isEmpty {
                        Menu {
                            Button(role: .destructive) {
                                onDenyOnSite(siteHost)
                            } label: {
                                Label("Never allow \(approval.toolCall.function.name) on \(siteHost)",
                                      systemImage: "hand.raised.slash")
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                        .menuStyle(.borderlessButton)
                        .controlSize(.small)
                        .fixedSize()
                        .help("More site-scoped decisions")
                    }
                }
                .padding(.top, 2)
                // 站点维度的语义说明：授权/拒绝都只作用于「本工具 × 该站点」，
                // 与 Always Allow（按工具名全局生效）是不同层。DPP 动作更细一层
                // （站点 × 动作名）。
                if !isRestrictedSend, onAlwaysAllowOnSite != nil, let siteHost, !siteHost.isEmpty {
                    Text("Site scope: these decisions apply only to \(approval.toolCall.function.name) on \(siteHost), not to other sites or tools. Revocable under Agent settings / the bridge.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(riskColor.opacity(0.06), in: RoundedRectangle(cornerRadius: .radiusCard))
        .overlay(
            RoundedRectangle(cornerRadius: .radiusCard)
                .strokeBorder(riskColor.opacity(0.3), lineWidth: 1)
        )
        .padding(.horizontal)
        .padding(.bottom, 8)
    }

    private func actionPlanCard(_ preview: ActionPlanPreviewCore.Preview) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: "doc.text.magnifyingglass")
                    .font(.system(size: 10))
                Text(String(localized: "Change preview"))
                    .font(.system(size: 11, weight: .semibold))
                Spacer(minLength: 0)
                Text(String(preview.planHash.prefix(12)))
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
            Text(preview.target)
                .font(.system(size: 11, weight: .medium))
                .lineLimit(2)
            Text(preview.summary)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .lineLimit(2)
            ForEach(Array(preview.changes.prefix(8).enumerated()), id: \.offset) { _, item in
                HStack(alignment: .top, spacing: 6) {
                    Text(item.kind.uppercased())
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                        .foregroundStyle(item.kind == "add" ? AnyShapeStyle(.green)
                                         : item.kind == "remove" ? AnyShapeStyle(.red)
                                         : item.kind == "unchanged" ? AnyShapeStyle(.secondary)
                                         : AnyShapeStyle(.orange))
                        .frame(width: 62, alignment: .leading)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.field)
                            .font(.system(size: 10.5, weight: .medium))
                        if let before = item.before, let after = item.after {
                            Text("\(before) → \(after)")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                                .lineLimit(3)
                        } else if let after = item.after {
                            Text(after)
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                                .lineLimit(3)
                        } else if let before = item.before {
                            Text(before)
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                    }
                }
            }
            ForEach(Array(preview.warnings.prefix(3).enumerated()), id: \.offset) { _, warning in
                Label(warning, systemImage: "exclamationmark.triangle")
                    .font(.system(size: 10))
                    .foregroundStyle(.orange)
            }
            Text(String(localized: "Only this call; state is rechecked before execution (120 s)."))
                .font(.system(size: 9.5))
                .foregroundStyle(.secondary)
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.07)))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.secondary.opacity(0.16), lineWidth: 0.5))
        .accessibilityIdentifier("approval.plan.card")
    }

    // MARK: - Purchase card

    /// 购买卡：金额/商户来自页面声明；没有金额就明确写“未声明”，不当 0。
    private func purchaseCard(_ purchase: PurchaseCore.Intent) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Image(systemName: "cart.fill")
                    .font(.system(size: 10))
                Text(String(localized: "Purchase authorization"))
                    .font(.system(size: 11, weight: .semibold))
                Spacer(minLength: 0)
                if let amount = purchase.amount, let currency = purchase.currency {
                    Text(PurchaseCore.formatted(amount, currency: currency))
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                } else {
                    Text(String(localized: "Amount not declared"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.orange)
                }
            }
            Text(purchase.merchant == purchase.host
                 ? String(localized: "Merchant: \(purchase.host)")
                 : String(localized: "Merchant: \(purchase.merchant) (\(purchase.host))"))
                .font(.caption)
            if let orderID = purchase.orderID, !orderID.isEmpty {
                Text(String(localized: "Order: \(orderID)"))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            ForEach(Array(purchaseNotes.prefix(3)), id: \.self) { note in
                Text("• " + note)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Text(String(localized: "Amount and merchant come from this page's declared order summary — verify them on the page before approving."))
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(8)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 6))
    }

    // MARK: - Outbound card

    /// 出站卡：收件人/主题/正文预览；正文不写账本。
    private func outboundCard(_ request: OutboundCore.Request) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Image(systemName: request.channel == .email ? "paperplane.fill" : "arrow.up.right.square")
                    .font(.system(size: 10))
                Text(String(localized: "Outbound action"))
                    .font(.system(size: 11, weight: .semibold))
                Spacer(minLength: 0)
                if let host = request.host, !host.isEmpty {
                    Text(host)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }
            if request.recipients.isEmpty {
                Text(String(localized: "Recipient not declared"))
                    .font(.caption)
                    .foregroundStyle(.orange)
            } else {
                Text(String(localized: "To: \(request.recipients.prefix(5).joined(separator: ", "))"))
                    .font(.caption)
                    .lineLimit(2)
                if request.recipients.count > 5 {
                    Text(String(localized: "+\(request.recipients.count - 5) more recipient(s)"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            if let subject = request.subject, !subject.isEmpty {
                Text(String(localized: "Subject: \(subject)"))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            if let body = request.bodyPreview, !body.isEmpty {
                Text(body)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(4)
            }
            if !request.attachmentNames.isEmpty {
                Text(String(localized: "Attachments: \(request.attachmentNames.prefix(4).joined(separator: ", "))"))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            ForEach(Array(outboundNotes.prefix(3)), id: \.self) { note in
                Text("• " + note)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Text(String(localized: "Desire asks before every outbound action; nothing is sent automatically."))
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(8)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 6))
    }

    // MARK: - Batch preview

    /// "批准本轮剩余"会放行什么：当前批次里同工具 + 同站点 + 同参数键的后续
    /// 调用数；单次上限固定，超出部分会重新逐条问。
    private var batchPreview: some View {
        let count = approval.batchCandidateCount
        let limit = ApprovalBatchPattern.maxBatch
        let willApprove = min(count, limit)
        let keys = approval.batchArgumentKeys.isEmpty
            ? String(localized: "no arguments")
            : approval.batchArgumentKeys.joined(separator: ", ")
        return HStack(alignment: .firstTextBaseline, spacing: 5) {
            Image(systemName: count > 0 ? "square.stack.3d.up.fill" : "info.circle")
                .font(.system(size: 9))
            if count > 0 {
                Text(verbatim: "\(willApprove)/\(count)")
                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                Text(String(localized: count > limit
                            ? "same-shape calls queued; this approval covers up to the batch limit, the rest will ask again."
                            : "same-shape calls queued for rest-of-turn approval."))
            } else {
                Text(String(localized: "No other same-shape calls are queued; later matches this turn still apply."))
            }
            Text(verbatim: "· \(keys)")
                .foregroundStyle(.tertiary)
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .lineLimit(2)
    }

    // MARK: - Risk visual

    private var riskBadge: some View {
        Image(systemName: riskIcon)
            .font(.title3)
            .foregroundStyle(riskColor)
            .frame(width: 24)
    }

    private var riskIcon: String {
        switch approval.risk {
        case .readonly:   "checkmark.circle.fill"
        case .sideEffect: "exclamationmark.triangle.fill"
        case .dangerous:  "exclamationmark.shield.fill"
        }
    }

    private var riskColor: Color {
        switch approval.risk {
        case .readonly:   .green
        case .sideEffect: .orange
        case .dangerous:  .red
        }
    }
}
