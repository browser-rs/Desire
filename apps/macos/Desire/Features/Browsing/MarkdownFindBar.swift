import AppKit
import SwiftUI

/// Markdown 工作台的查找替换条（v0.9.21 ⑦-1c）：输入框同网页查找条
/// （`FindInPage/FindBar`，圆角边框），多了「区分大小写 / 整词」两个开关和替换区。
/// 两个输入框都带边框：替换框空着时只有占位文字，没边框会被读成一行标签。
/// 纯渲染——查找与替换由 `MarkdownDocumentView` 经 `MarkdownEditCore` 做，
/// 这里只收参数、发回调。
struct MarkdownFindBar: View {
    @Binding var query: String
    @Binding var replacement: String
    @Binding var matchCase: Bool
    @Binding var wholeWord: Bool
    /// "n/m"；查询为空时是空串，没有匹配时是一句提示。
    let counter: String
    let hasMatches: Bool
    let onPrevious: () -> Void
    let onNext: () -> Void
    let onReplace: () -> Void
    let onReplaceAll: () -> Void
    let onClose: () -> Void
    @FocusState.Binding var queryFocused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
            TextField(String(localized: "Find in Markdown"), text: $query)
                .textFieldStyle(.roundedBorder)
                .controlSize(.small)
                .frame(width: 180)
                .focused($queryFocused)
                .accessibilityIdentifier("md-find-query")
                .onSubmit(onNext)
            optionButton("Aa", isOn: $matchCase, help: String(localized: "Match Case"),
                         identifier: "md-find-case")
            optionButton("ab", isOn: $wholeWord, help: String(localized: "Whole Word"),
                         identifier: "md-find-word")
            Text(counter)
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(hasMatches || query.isEmpty ? AnyShapeStyle(.tertiary)
                                                             : AnyShapeStyle(.orange))
                .frame(width: 52, alignment: .trailing)
                .lineLimit(1)
                .accessibilityIdentifier("md-find-counter")
            iconButton("chevron.up", help: String(localized: "Find Previous"),
                       identifier: "md-find-previous", action: onPrevious)
            iconButton("chevron.down", help: String(localized: "Find Next"),
                       identifier: "md-find-next", action: onNext)
            Divider()
                .frame(height: 14)
            TextField(String(localized: "Replace with"), text: $replacement)
                .textFieldStyle(.roundedBorder)
                .controlSize(.small)
                .frame(width: 150)
                .accessibilityIdentifier("md-replace-text")
                .onSubmit(onReplace)
            Button(String(localized: "Replace"), action: onReplace)
                .controlSize(.small)
                .disabled(!hasMatches)
                .accessibilityIdentifier("md-replace")
            Button(String(localized: "Replace All"), action: onReplaceAll)
                .controlSize(.small)
                .disabled(!hasMatches)
                .accessibilityIdentifier("md-replace-all")
            Spacer(minLength: 0)
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help(String(localized: "Close Find Bar"))
            .accessibilityLabel(String(localized: "Close Find Bar"))
            .accessibilityIdentifier("md-find-close")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color(nsColor: .controlBackgroundColor))
        .onAppear { queryFocused = true }
    }

    /// "Aa" / "ab"：按下态 = 开关打开。
    private func optionButton(_ title: String, isOn: Binding<Bool>, help: String,
                              identifier: String) -> some View {
        Toggle(isOn: isOn) {
            Text(title)
                .font(.system(size: 10, weight: .medium))
        }
        .toggleStyle(.button)
        .controlSize(.small)
        .help(help)
        .accessibilityLabel(help)
        .accessibilityIdentifier(identifier)
    }

    private func iconButton(_ symbol: String, help: String, identifier: String,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 18, height: 16)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
        .accessibilityIdentifier(identifier)
    }
}
