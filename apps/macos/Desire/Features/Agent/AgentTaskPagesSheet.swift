import SwiftUI

/// 原生 toolbar / 浏览器侧栏 header 的页面账本 chip（v0.9.51 F-21）。
/// 只展示当前会话已记录的页面数量；无条目时不占位。
struct AgentTaskPagesChip: View {
    @ObservedObject var sessionStore: AgentSessionStore
    @ObservedObject private var service = TaskPageLedgerService.shared
    @State private var showSheet = false

    private var ledger: TaskPageLedgerCore.Ledger? {
        guard let cid = sessionStore.conversationId else { return nil }
        return sessionStore.conversationStore.conversation(for: cid)?.taskPageLedger
    }

    private var activeEntries: [TaskPageLedgerCore.Entry] {
        (ledger?.entries ?? []).filter { $0.state != .finished && $0.state != .orphaned }
    }

    var body: some View {
        if !activeEntries.isEmpty {
            Button {
                showSheet = true
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "rectangle.stack")
                        .font(.system(size: 10, weight: .medium))
                    Text("\(activeEntries.count)")
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    if activeEntries.contains(where: { $0.state == .userTakeover || $0.needsReobserve }) {
                        Circle().fill(Color.orange).frame(width: 5, height: 5)
                    }
                }
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .padding(.horizontal, 8)
                .fixedSize()
            }
            .buttonStyle(.plain)
            .help(String(localized: "Task Pages"))
            .accessibilityIdentifier("agent.taskPages.chip")
            .sheet(isPresented: $showSheet) {
                AgentTaskPagesSheet(sessionStore: sessionStore)
            }
        }
    }
}

/// 任务页归属与收尾 Sheet（v0.9.51 F-21）：显式接管/交还/保留/收尾计划。
struct AgentTaskPagesSheet: View {
    @ObservedObject var sessionStore: AgentSessionStore
    @ObservedObject private var service = TaskPageLedgerService.shared
    @Environment(\.dismiss) private var dismiss
    @State private var ledger: TaskPageLedgerCore.Ledger?
    @State private var titles: [UUID: String] = [:]
    @State private var plan: TaskPageLedgerCore.FinishPlan?
    @State private var message: String?
    @State private var errorText: String?
    @State private var keepSelection: Set<UUID> = []

    var body: some View {
        DesireSheetScaffold(
            icon: "rectangle.stack",
            title: String(localized: "Task Pages"),
            subtitle: String(localized: "Only pages opened by the Agent and untouched by you are closed at finish."),
            width: 620,
            height: 540,
            actions: {
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            },
            content: {
                VStack(alignment: .leading, spacing: 8) {
                    if let errorText {
                        Text(errorText).font(.system(size: 11)).foregroundStyle(.red)
                    }
                    if let message {
                        Text(message).font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    if let plan {
                        planView(plan)
                    } else if let ledger {
                        if ledger.entries.isEmpty {
                            Text(String(localized: "This conversation has no tracked task pages yet."))
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .padding(.top, 18)
                        } else {
                            ScrollView {
                                LazyVStack(alignment: .leading, spacing: 6) {
                                    ForEach(Array(ledger.entries.enumerated()), id: \.element.tabID) { index, entry in
                                        entryRow(entry, index: index)
                                    }
                                }
                                .padding(.vertical, 2)
                            }
                            .frame(maxHeight: .infinity)
                            HStack {
                                Spacer()
                                Button(String(localized: "Finish Task Pages…")) {
                                    beginFinish()
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                                .disabled(ledger.entries.isEmpty)
                                .accessibilityIdentifier("agent.taskPages.finish")
                            }
                        }
                    } else {
                        ProgressView().controlSize(.small).padding(.top, 18)
                    }
                }
                .padding(.horizontal, 4)
                .onAppear { reload() }
                .onChange(of: service.revision) { _, _ in reload() }
            },
            footer: { EmptyView() }
        )
        .accessibilityIdentifier("agent.taskPages.sheet")
    }

    private func reload() {
        guard let cid = sessionStore.conversationId else { ledger = nil; return }
        let store = sessionStore.conversationStore
        let snap = service.snapshot(conversationID: cid, store: store)
        ledger = snap
        titles = Dictionary(uniqueKeysWithValues: service.allLiveTabRefs().map { ($0.id, $0.title) })
        keepSelection = Set(snap.entries.filter(\.keepOnFinish).map(\.tabID))
    }

    private func ownerLabel(_ owner: TaskPageLedgerCore.PageOwner) -> String {
        owner == .agent ? String(localized: "Agent") : String(localized: "You")
    }

    private func stateLabel(_ entry: TaskPageLedgerCore.Entry) -> String {
        switch entry.state {
        case .active: return entry.needsReobserve ? String(localized: "Needs re-observation") : String(localized: "Active")
        case .userTakeover: return String(localized: "You took over")
        case .finished: return String(localized: "Finished")
        case .orphaned: return String(localized: "Orphaned")
        }
    }

    @ViewBuilder
    private func entryRow(_ entry: TaskPageLedgerCore.Entry, index: Int) -> some View {
        let title = titles[entry.tabID].flatMap { $0.isEmpty ? nil : $0 } ?? String(localized: "Page")
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(title)
                        .font(.system(size: 11.5, weight: .medium))
                        .lineLimit(1)
                    Text(ownerLabel(entry.owner))
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(entry.owner == .agent ? .blue : .secondary)
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(Capsule().fill((entry.owner == .agent ? Color.blue : Color.secondary).opacity(0.12)))
                    Text(stateLabel(entry))
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(entry.state == .userTakeover ? .orange : .secondary)
                }
                if let url = entry.lastURL {
                    Text(url).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer()
            Toggle(String(localized: "Keep"), isOn: Binding(
                get: { keepSelection.contains(entry.tabID) || entry.keepOnFinish },
                set: { on in setKeep(entry.tabID, on) }))
                .toggleStyle(.checkbox)
                .controlSize(.small)
                .accessibilityIdentifier("agent.taskPages.keep.\(index)")
            if entry.state == .userTakeover {
                Button(String(localized: "Hand Back")) { handBack(entry.tabID) }
                    .controlSize(.small)
                    .accessibilityIdentifier("agent.taskPages.handBack.\(index)")
            } else if entry.state == .active {
                Button(String(localized: "Take Over")) { takeOver(entry.tabID) }
                    .controlSize(.small)
                    .accessibilityIdentifier("agent.taskPages.takeOver.\(index)")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
        .accessibilityIdentifier("agent.taskPages.row.\(index)")
    }

    @ViewBuilder
    private func planView(_ plan: TaskPageLedgerCore.FinishPlan) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(String(localized: "Review the finish plan"))
                .font(.system(size: 12, weight: .semibold))
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 5) {
                    ForEach(Array(plan.items.enumerated()), id: \.offset) { _, item in
                        HStack(spacing: 6) {
                            Image(systemName: item.action == .close ? "xmark.circle.fill" : "checkmark.circle")
                                .font(.system(size: 11))
                                .foregroundStyle(item.action == .close ? .red : .green)
                            Text(item.title.isEmpty ? String(localized: "Page") : item.title)
                                .font(.system(size: 11.5, weight: .medium))
                                .lineLimit(1)
                            Spacer()
                            Text(item.action.rawValue + " · " + item.reason)
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 8).padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.04)))
                    }
                }
            }
            .frame(maxHeight: .infinity)
            HStack {
                Button(String(localized: "Cancel")) { self.plan = nil }
                    .controlSize(.small)
                Spacer()
                Button(String(localized: "Keep All")) {
                    keepAll()
                }
                .controlSize(.small)
                Button(String(format: String(localized: "Close %lld Page(s)"), Int64(plan.closeIDs.count))) {
                    confirmFinish(plan)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .accessibilityIdentifier("agent.taskPages.confirmFinish")
            }
        }
        .accessibilityIdentifier("agent.taskPages.plan")
    }

    private func currentStore() -> ConversationStore { sessionStore.conversationStore }

    private func takeOver(_ tabID: UUID) {
        guard let cid = sessionStore.conversationId else { return }
        switch service.takeOver(conversationID: cid, store: currentStore(), tabID: tabID) {
        case .success: errorText = nil
        case .failure(let failure): errorText = failure.code
        }
        reload()
    }

    private func handBack(_ tabID: UUID) {
        guard let cid = sessionStore.conversationId else { return }
        switch service.handBack(conversationID: cid, store: currentStore(), tabID: tabID) {
        case .success:
            errorText = nil
            message = String(localized: "Handed back — the Agent must re-observe this page before using old refs.")
        case .failure(let failure):
            errorText = failure.code
        }
        reload()
    }

    private func setKeep(_ tabID: UUID, _ on: Bool) {
        guard let cid = sessionStore.conversationId else { return }
        if on { keepSelection.insert(tabID) } else { keepSelection.remove(tabID) }
        _ = service.markKept(conversationID: cid, store: currentStore(), tabID: tabID, keep: on)
        reload()
    }

    private func beginFinish() {
        guard let cid = sessionStore.conversationId else { return }
        plan = service.finishPlan(conversationID: cid, store: currentStore(), keep: keepSelection)
        message = nil
        errorText = nil
    }

    private func keepAll() {
        guard let cid = sessionStore.conversationId else { return }
        plan = service.finishPlan(conversationID: cid, store: currentStore(), keep: Set(ledger?.entries.map(\.tabID) ?? []))
    }

    private func confirmFinish(_ plan: TaskPageLedgerCore.FinishPlan) {
        guard let cid = sessionStore.conversationId else { return }
        switch service.executeFinish(conversationID: cid, store: currentStore(),
                                     planID: plan.planID, keep: keepSelection, confirm: true) {
        case .success(let receipt):
            self.plan = nil
            message = String(format: String(localized: "Closed %lld page(s); kept %lld."),
                             Int64(receipt.closedIDs.count), Int64(receipt.keptIDs.count))
            errorText = nil
        case .failure(let failure):
            errorText = failure.code
        }
        reload()
    }
}
