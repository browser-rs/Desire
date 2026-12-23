import SwiftUI

/// 原生 NavigationSplitView 窗口的 toolbar 文案（独立工作台 / 浏览器 toolbar 窗口
/// 共用）：标题 = 当前人设名或 "Agent"；副标题 = 状态 + 上下文占用 + 成本。
enum AgentNativeToolbarText {
    static func title(store: AgentSessionStore, roster: AgentRosterStore) -> String {
        roster.displayName(for: store.registryID) ?? "Agent"
    }

    static func subtitle(store: AgentSessionStore) -> String {
        var parts: [String] = []
        if store.isProcessing {
            if let action = store.currentAction {
                parts.append(String(localized: "Running \(action)…"))
            } else {
                parts.append(String(localized: "Thinking…"))
            }
        } else if !store.messages.isEmpty {
            parts.append(String(localized: "Ready"))
        } else {
            parts.append(String(localized: "Idle"))
        }
        if store.contextFraction >= 0.02 {
            parts.append(String(localized: "Context")
                         + String(format: " %d%%", Int((store.contextFraction * 100).rounded())))
        }
        if !store.conversationUsage.isEmpty {
            let summary = AgentCostPresentationCore.summary(for: store.conversationUsage)
            switch summary.state {
            case .known:
                if let total = summary.formattedTotal { parts.append(total) }
            case .partial:
                if let known = summary.formattedKnown {
                    parts.append(String(localized: "Partial pricing") + " " + known)
                } else {
                    parts.append(String(localized: "Partial pricing"))
                }
            case .unknown:
                parts.append(String(localized: "Price not set"))
            }
        }
        return parts.joined(separator: " · ")
    }
}

/// 原生 toolbar 里的人设/模型/模式菜单（聊天页与目的地页共用）。
struct AgentPersonaMenuContent: View {
    @ObservedObject var store: AgentSessionStore
    @ObservedObject var preference: AgentPreferenceStore
    @ObservedObject var roster: AgentRosterStore
    var onDistillSkill: (() -> Void)? = nil

    private var handoffTargets: [AgentScheduler.RegisteredSession] {
        AgentScheduler.shared.liveSessions().filter {
            $0.store !== nil && $0.store !== store && $0.store?.conversationId != nil
        }
    }

    var body: some View {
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
    }
}
