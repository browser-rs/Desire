import Foundation
import SwiftUI
import WebKit

/// 站点 × 工具三态（v0.9.29 ②-1）：按 host 单独放行/拒绝某个工具；
/// Ask 删除 host 覆盖、回落到该工具的全局模式。全局规则不在此处改动。
struct ToolSitePolicySheet: View {
    @ObservedObject private var store = ApprovalPolicyStore.shared
    let toolName: String
    /// 离屏快照夹具可注入覆盖清单，正常路径为 nil（读实时 store）。
    let previewOverrides: [ToolGateCore.SiteOverride]?
    @Environment(\.dismiss) private var dismiss
    @State private var host: String
    @State private var mode: ToolGateCore.Mode
    @State private var errorMessage: String?

    init(toolName: String,
         previewOverrides: [ToolGateCore.SiteOverride]? = nil,
         initialHost: String? = nil,
         initialMode: ToolGateCore.Mode = .allow) {
        self.toolName = toolName
        self.previewOverrides = previewOverrides
        _host = State(initialValue: initialHost ?? "")
        _mode = State(initialValue: initialMode)
    }

    private var overrides: [ToolGateCore.SiteOverride] {
        previewOverrides ?? store.siteOverrides(for: toolName)
    }

    private var globalMode: ToolGateCore.Mode {
        previewOverrides == nil
            ? ToolGateCore.mode(of: toolName, rules: store.rules)
            : .ask
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "globe",
            title: String(localized: "Site Rules"),
            subtitle: toolName,
            width: 480,
            height: 540,
            actions: {
                Button(String(localized: "Done")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    DesireSectionCard(padding: 10) {
                        HStack(spacing: 4) {
                            Text(String(localized: "Default for all sites:"))
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                            Text(globalModeLabel(globalMode))
                                .font(.system(size: 11, weight: .medium))
                            Spacer(minLength: 0)
                        }
                    }
                    if ToolRisk.classify(toolName) == .dangerous {
                        DesireSheetNotice(
                            kind: .warning,
                            message: String(localized: "Dangerous tools still require confirmation on every call; a site rule only scopes the approval policy."))
                    }
                    DesireSectionCard(padding: 10) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(String(localized: "Host or domain"))
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(.secondary)
                            TextField(String(localized: "example.com"), text: $host)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 12))
                                .accessibilityIdentifier("agent.sitePolicy.host")
                            Picker(String(localized: "Mode"), selection: $mode) {
                                Text(String(localized: "Always Allow")).tag(ToolGateCore.Mode.allow)
                                Text(String(localized: "Ask (follow global)")).tag(ToolGateCore.Mode.ask)
                                Text(String(localized: "Deny")).tag(ToolGateCore.Mode.deny)
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            .accessibilityIdentifier("agent.sitePolicy.mode")
                        }
                    }
                    if let errorMessage {
                        DesireSheetNotice(kind: .error, message: errorMessage)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text(String(localized: "Current site overrides"))
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.secondary)
                        if overrides.isEmpty {
                            Text(String(localized: "No site-specific rules yet."))
                                .font(.system(size: 10.5))
                                .foregroundStyle(.tertiary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 4)
                        } else {
                            VStack(spacing: 0) {
                                ForEach(Array(overrides.enumerated()), id: \.element.id) { index, item in
                                    HStack(spacing: 8) {
                                        Image(systemName: item.mode == .allow
                                              ? "checkmark.circle.fill" : "nosign")
                                            .font(.system(size: 10))
                                            .foregroundStyle(item.mode == .allow ? Color.green : Color.red)
                                        Text(item.host)
                                            .font(.system(size: 11, design: .monospaced))
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                        Spacer()
                                        Text(modeLabel(item.mode))
                                            .font(.system(size: 10.5))
                                            .foregroundStyle(.secondary)
                                        Button {
                                            removeOverride(item)
                                        } label: {
                                            Image(systemName: "trash")
                                                .font(.system(size: 10))
                                                .foregroundStyle(.secondary)
                                        }
                                        .buttonStyle(.plain)
                                        .help(String(localized: "Remove site override"))
                                        .accessibilityIdentifier("agent.sitePolicy.delete.\(item.host)")
                                    }
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 6)
                                    if index < overrides.count - 1 {
                                        Divider().opacity(0.5)
                                    }
                                }
                            }
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.45)))
                            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5))
                        }
                    }
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Text(String(localized: "Site rules apply only on that host and override the global mode. Ask removes the host override and falls back to the global mode."))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 12)
                    Button(String(localized: "Apply")) { apply() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .keyboardShortcut(.defaultAction)
                        .accessibilityIdentifier("agent.sitePolicy.apply")
                }
            }
        )
        .accessibilityIdentifier("agent.sitePolicy.sheet")
        .onAppear {
            guard host.isEmpty, previewOverrides == nil else { return }
            if let current = TabSessionCoordinator.shared.activeTabManager?
                .selectedTab?.browser.existingWebView?.url?.host, !current.isEmpty {
                host = current
            }
        }
    }

    private func globalModeLabel(_ mode: ToolGateCore.Mode) -> String {
        switch mode {
        case .allow: String(localized: "Always Allow")
        case .ask: String(localized: "Ask")
        case .deny: String(localized: "Disabled")
        }
    }

    private func modeLabel(_ mode: ToolGateCore.Mode) -> String {
        switch mode {
        case .allow: String(localized: "Always Allow")
        case .ask: String(localized: "Ask")
        case .deny: String(localized: "Deny")
        }
    }

    private func apply() {
        guard let site = ToolGateCore.normalizedSiteHost(host) else {
            errorMessage = String(localized: "Enter a host such as example.com.")
            return
        }
        errorMessage = nil
        if previewOverrides == nil {
            store.setSiteMode(toolName, host: site, mode: mode)
        }
        host = site
    }

    private func removeOverride(_ item: ToolGateCore.SiteOverride) {
        guard previewOverrides == nil else { return }
        store.setSiteMode(toolName, host: item.host, mode: .ask)
        errorMessage = nil
    }
}
