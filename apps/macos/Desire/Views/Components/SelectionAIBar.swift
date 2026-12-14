import SwiftUI

/// Floating bar shown next to a text selection, offering one-tap AI actions
/// on the selected text (explain / translate / bring into the AI panel).
/// v0.9.23 ③-1: buttons come from `SelectionActionStore` (enabled + ordered;
/// extra actions fold into a "More" menu). Built-in ids route to the existing
/// callbacks; custom actions call `onCustomAction` with their prompt template.
struct SelectionAIBar: View {
    let onExplain: () -> Void
    let onTranslate: () -> Void
    let onAsk: () -> Void
    /// 存为摘录（v0.8.17 摘录库）：本地收录，不烧模型。
    var onExcerpt: (() -> Void)? = nil
    /// 复制选中文本（0.6.5 划词工具条补全）。
    var onCopy: (() -> Void)? = nil
    /// 默认搜索引擎搜选中文本（0.6.5）。
    var onSearch: (() -> Void)? = nil
    /// 划选高亮（0.3.7）：色板下标回调（AnnotationStore.palette）。
    var onHighlight: ((Int) -> Void)? = nil
    /// 就地改写（v0.9.4 件 3-1）：仅当选区落在可编辑元素里时出现。
    var onRewrite: (() -> Void)? = nil
    /// 可见动作列表（v0.9.23 ③-1）：由调用方传入启用+排序后的动作。
    var actions: [SelectionActionCore.Action] = SelectionActionCore.defaultActions()
    /// 自定义动作（或改过提示词的内置动作）的执行回调。
    var onCustomAction: ((SelectionActionCore.Action) -> Void)? = nil
    private let highlightColors = ["#ffe066", "#b2f2bb", "#a5d8ff", "#fcc2d7"]

    private var effectiveActions: [SelectionActionCore.Action] {
        actions.isEmpty ? SelectionActionCore.defaultActions() : actions
    }

    private var inlineActions: [SelectionActionCore.Action] {
        Array(effectiveActions.prefix(SelectionActionCore.inlineButtonLimit))
    }

    private var overflowActions: [SelectionActionCore.Action] {
        Array(effectiveActions.dropFirst(SelectionActionCore.inlineButtonLimit))
    }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(inlineActions) { action in
                actionButton(action)
            }
            if !overflowActions.isEmpty {
                Menu {
                    ForEach(overflowActions) { action in
                        Button {
                            perform(action)
                        } label: {
                            Label(action.title, systemImage: action.symbol)
                        }
                    }
                } label: {
                    Text(String(localized: "More"))
                        .font(.system(size: 11, weight: .medium))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .contentShape(Capsule())
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help(String(localized: "More selection actions"))
            }
        }
        .padding(3)
        .background(.bar)
        .clipShape(Capsule())
        .shadow(color: .black.opacity(0.18), radius: 5, y: 2)
        .overlay(
            Capsule().stroke(Color.secondary.opacity(0.2), lineWidth: 0.5)
        )
    }

    @ViewBuilder
    private func actionButton(_ action: SelectionActionCore.Action) -> some View {
        switch action.id {
        case "search":
            if let onSearch { barButton(action.title, icon: action.symbol, action: onSearch) }
        case "copy":
            if let onCopy { barButton(action.title, icon: action.symbol, action: onCopy) }
        case "excerpt":
            if let onExcerpt { barButton(action.title, icon: action.symbol, action: onExcerpt) }
        case "explain":
            barButton(action.title, icon: action.symbol, action: onExplain)
        case "translate":
            barButton(action.title, icon: action.symbol, action: onTranslate)
        case "rewrite":
            if let onRewrite {
                barButton(action.title, icon: action.symbol, action: onRewrite)
            }
        case "ask":
            barButton(action.title, icon: action.symbol, action: onAsk)
        case "highlight":
            if let onHighlight { highlightPalette(onHighlight) }
        default:
            barButton(action.title, icon: action.symbol, action: { onCustomAction?(action) })
        }
    }

    private func perform(_ action: SelectionActionCore.Action) {
        switch action.id {
        case "search": onSearch?()
        case "copy": onCopy?()
        case "excerpt": onExcerpt?()
        case "explain": onExplain()
        case "translate": onTranslate()
        case "rewrite": onRewrite?()
        case "ask": onAsk()
        case "highlight": onHighlight?(0)
        default: onCustomAction?(action)
        }
    }

    @ViewBuilder
    private func highlightPalette(_ onHighlight: @escaping (Int) -> Void) -> some View {
        Divider().frame(height: 14)
        ForEach(0..<4, id: \.self) { i in
            Button {
                onHighlight(i)
            } label: {
                Circle()
                    .fill(Color(hex: highlightColors[i]))
                    .frame(width: 12, height: 12)
                    .overlay(Circle().stroke(Color.black.opacity(0.15), lineWidth: 0.5))
                    .padding(2)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Highlight")
        }
    }

    private func barButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Image(systemName: icon)
                    .imageScale(.small)
                Text(title)
                    .font(.system(size: 11, weight: .medium))
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
    }
}
