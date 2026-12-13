import AppKit
import SwiftUI

/// 编辑器句柄：视图层用它下需要 NSTextView 本体的指令（整体替换、查找高亮、选中）。
/// weak 持有，视图销毁后自动失效；句柄比编辑器活得久（源码/预览切换会重建编辑器），
/// 所以高亮范围记在这里，新编辑器建好后按当前正文重铺。
final class MarkdownEditorHandle {
    private static let matchColor = NSColor.systemYellow.withAlphaComponent(0.45)
    private static let currentColor = NSColor.systemOrange.withAlphaComponent(0.7)

    private weak var textView: NSTextView?
    private weak var layoutManager: NSLayoutManager?
    /// 查找高亮（正文的 UTF-16 单位）。nil 表示不画高亮。
    private var findRanges: [NSRange] = []
    private var findCurrent: NSRange?

    fileprivate func attach(to textView: NSTextView, layoutManager: NSLayoutManager) {
        self.textView = textView
        self.layoutManager = layoutManager
        refreshHighlights()
    }

    /// 整体替换正文并记为**一步撤销**；随后走与手输相同的变更通知。
    func replaceText(with newText: String) {
        guard let textView, let storage = textView.textStorage else { return }
        let range = NSRange(location: 0, length: storage.length)
        textView.shouldChangeText(in: range, replacementString: newText)
        storage.replaceCharacters(in: range, with: newText)
        storage.addAttribute(.font, value: Self.font, range: NSRange(location: 0, length: storage.length))
        textView.didChangeText()
    }

    /// 选中一段并滚动到可见处（越界范围由 NSTextView 钳住）。
    func select(_ range: NSRange?) {
        guard let range, let textView else { return }
        textView.setSelectedRange(range)
        textView.scrollRangeToVisible(range)
    }

    /// 把键盘焦点交回编辑器（关掉查找条时用）。推到下一轮：不在更新事务里改第一响应者。
    func focus() {
        DispatchQueue.main.async { [weak textView] in
            guard let textView, let window = textView.window else { return }
            window.makeFirstResponder(textView)
        }
    }

    /// 查找高亮：`ranges` 全部铺底色，`current` 用更深的一层；传 nil 关掉。
    func setFindHighlights(_ ranges: [NSRange]?, current: NSRange?) {
        findRanges = ranges ?? []
        findCurrent = current
        refreshHighlights()
    }

    /// 重铺高亮。临时属性不进撤销、也不随输入扩散；正文整体换过之后要调一次
    ///（旧的临时属性已随旧文本作废）。超出当前正文长度的范围跳过——查找结果是按
    /// SwiftUI 里的 `text` 算的，可能比编辑器里的正文新一步。
    func refreshHighlights() {
        guard let textView, let layoutManager else { return }
        let length = textView.textStorage?.length ?? 0
        layoutManager.removeTemporaryAttribute(
            .backgroundColor, forCharacterRange: NSRange(location: 0, length: length))
        func fits(_ range: NSRange) -> Bool {
            range.location != NSNotFound && range.location >= 0
                && range.location + range.length <= length
        }
        for range in findRanges where fits(range) {
            layoutManager.addTemporaryAttribute(.backgroundColor, value: Self.matchColor,
                                                forCharacterRange: range)
        }
        if let findCurrent, fits(findCurrent) {
            layoutManager.addTemporaryAttribute(.backgroundColor, value: Self.currentColor,
                                                forCharacterRange: findCurrent)
        }
    }

    fileprivate static let font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
}

/// Markdown 工作台的源码编辑器（v0.9.21 ⑦-1c）：NSScrollView + NSTextView。
/// 换掉裸 `TextEditor` 是因为查找要能**高亮、选中并滚动到**匹配处、替换要是
/// **一个撤销组**——SwiftUI 的 TextEditor 在 macOS 上拿不到选区。只做等宽纯文本；
/// 智能引号 / 破折号 / 文本替换关掉（Markdown 源码里 `--`、直引号都是内容），
/// 拼写检查保留。文本栈显式用 TextKit 1：查找高亮靠 layout manager 的临时属性。
struct MarkdownSourceEditor: NSViewRepresentable {
    @Binding var text: String
    let handle: MarkdownEditorHandle

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = true
        scroll.backgroundColor = .textBackgroundColor

        let storage = NSTextStorage()
        let manager = NSLayoutManager()
        storage.addLayoutManager(manager)
        let container = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        container.lineFragmentPadding = 0
        manager.addTextContainer(container)

        let textView = NSTextView(frame: .zero, textContainer: container)
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = true
        textView.font = MarkdownEditorHandle.font
        textView.textColor = .labelColor
        textView.backgroundColor = .textBackgroundColor
        textView.textContainerInset = NSSize(width: 8, height: 6)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude,
                                  height: CGFloat.greatestFiniteMagnitude)
        textView.setAccessibilityIdentifier("markdown-editor")
        textView.delegate = context.coordinator
        textView.string = text
        scroll.documentView = textView
        handle.attach(to: textView, layoutManager: manager)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.binding = $text
        guard let textView = scroll.documentView as? NSTextView else { return }
        // 只有外部改动（载入）才回写；手输、替换、撤销都经 textDidChange 先更新绑定。
        if textView.string != text {
            textView.string = text
            handle.refreshHighlights()
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var binding: Binding<String>?

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            binding?.wrappedValue = textView.string
        }
    }
}
