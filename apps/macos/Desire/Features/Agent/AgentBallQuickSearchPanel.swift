import SwiftUI

/// 悬浮球「快捷搜索」打开形式：聚焦输入框，回车搜索当前标签，⌘回车问智能体，
/// ⌥回车在新标签搜索。沿用地址栏的 URLResolution 语义（问智能体仍走 Agent 会话）。
struct AgentBallQuickSearchPanel: View {
    @ObservedObject var state: AgentBallPanel
    @Environment(\.appAccent) private var appAccent: Color
    @FocusState private var focused: Bool

    private var canSubmit: Bool {
        BallOpenModeCore.canSubmitQuickSearch(state.quickSearchDraft)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(appAccent)
                TextField(String(localized: "Search or type a URL…"), text: $state.quickSearchDraft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13.5))
                    .focused($focused)
                    .onKeyPress(.escape) {
                        Task { @MainActor in state.isExpanded = false }
                        return .handled
                    }
                    .onKeyPress(keys: [.return]) { press in
                        // 提交会写 @Published：onKeyPress 在 SwiftUI 更新事务里执行，
                        // 必须跳到下一个主线程回合再提交（现有输入栏同一教训）。
                        Task { @MainActor in
                            if press.modifiers.contains(.command) {
                                state.submitQuickSearch(askAgent: true)
                            } else if press.modifiers.contains(.option) {
                                state.submitQuickSearch(askAgent: false, newTab: true)
                            } else {
                                state.submitQuickSearch(askAgent: false)
                            }
                        }
                        return .handled
                    }
                    .accessibilityIdentifier("ball.quickSearch.field")
                if !state.quickSearchDraft.isEmpty {
                    Button {
                        state.quickSearchDraft = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("ball.quickSearch.clear")
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.06)))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(appAccent.opacity(0.28), lineWidth: 0.8)
            )

            HStack(spacing: 8) {
                Button {
                    state.submitQuickSearch(askAgent: false)
                } label: {
                    Label(String(localized: "Search"), systemImage: "magnifyingglass")
                        .font(.system(size: 11.5, weight: .semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(appAccent)
                .controlSize(.small)
                .disabled(!canSubmit)
                .accessibilityIdentifier("ball.quickSearch.search")

                Button {
                    state.submitQuickSearch(askAgent: true)
                } label: {
                    Label(String(localized: "Ask Agent"), systemImage: "wand.and.stars")
                        .font(.system(size: 11.5, weight: .semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(appAccent)
                .controlSize(.small)
                .disabled(!canSubmit)
                .accessibilityIdentifier("ball.quickSearch.ask")
            }

            HStack(spacing: 4) {
                Text(String(localized: "↵ Search · ⌘↵ Ask Agent · ⌥↵ New Tab"))
                    .font(.system(size: 9.5))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Spacer(minLength: 0)
                Button {
                    state.submitQuickSearch(askAgent: false, newTab: true)
                } label: {
                    Image(systemName: "plus.rectangle.on.rectangle")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(canSubmit ? AnyShapeStyle(appAccent) : AnyShapeStyle(.tertiary))
                }
                .buttonStyle(.plain)
                .disabled(!canSubmit)
                .help(String(localized: "Search in a New Tab"))
                .accessibilityLabel(Text(String(localized: "Search in a New Tab")))
                .accessibilityIdentifier("ball.quickSearch.newTab")
            }
        }
        .padding(14)
        .onAppear { focused = true }
        .task {
            try? await Task.sleep(for: .milliseconds(80))
            guard !Task.isCancelled else { return }
            focused = true
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ball.mode.quickSearch")
    }
}
