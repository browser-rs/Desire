import AppKit
import SwiftUI
import os

struct URLBarField: NSViewRepresentable {
    /// Posted (object: nil) to make the focused URL field select its whole
    /// text. The old ⌘L path called `selectText:` on whatever NSTextField
    /// happened to be first responder — including unrelated text fields.
    static let selectAllNotification = Notification.Name("URLBarField.selectAll")

    @Binding var text: String
    /// 由 NSTextField 的**真实编辑事件**维护（见 Coordinator 的
    /// controlTextDidBegin/EndEditing）。此前这里是 `FocusState<Bool>.Binding`，
    /// 但地址栏是 NSViewRepresentable、自己调 `becomeFirstResponder()`——
    /// SwiftUI 的 FocusState 不认这种焦点，于是它**永远是 false**：
    /// 候补下拉不显示、聚焦高亮不亮、聚焦时播种 URL/失焦重置也都失效。
    @Binding var isFocused: Bool
    /// App accent used to highlight the special `desire://` scheme prefix.
    var accent: NSColor = .controlAccentColor
    var onSubmit: () -> Void
    var onPasteAndGo: () -> Void
    /// Consumes a suggestion-list arrow move. Return `true` when handled
    /// (the field then leaves the caret alone); `false` lets up/down move
    /// the caret as usual — e.g. when the suggestion list is empty.
    var onMoveSelection: (Int) -> Bool
    var onTabCompletion: (Bool) -> Bool
    var onEscape: () -> Void
    var onTextChange: (String) -> Void

    func makeNSView(context: Context) -> NSTextField {
        let field = URLTextField(frame: .zero)
        field.isBezeled = false
        field.isBordered = false
        field.drawsBackground = false
        field.font = NSFont.systemFont(ofSize: 13)
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.lineBreakMode = .byClipping
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.setAccessibilityIdentifier("addressBarInput")
        field.setAccessibilityLabel(String(localized: "Search or enter address"))
        field.textColor = NSColor.labelColor
        field.placeholderString = String(localized: "Search or enter address")
        field.delegate = context.coordinator
        field.target = context.coordinator
        field.action = #selector(Coordinator.submit)
        field.menu = context.coordinator.menu
        context.coordinator.textField = field
        context.coordinator.observer = NotificationCenter.default.addObserver(
            forName: Self.selectAllNotification, object: nil, queue: .main
        ) { [weak field] _ in
            field?.selectText(nil)
        }
        return field
    }

    func updateNSView(_ nsView: NSTextField, context: Context) {
        // 第三轮 P0-2：Coordinator 在首次创建时捕获了当时的 parent 闭包——切
        // 标签后结构身份不变、不重建，submit/pasteAndGo/Esc 全部作用于**旧标
        // 签**。每次更新刷新引用（Coordinator 持引用、闭包闭捕获 self）。
        context.coordinator.parent = self
        // The field editor is always an NSTextView; typed as such because
        // `hasMarkedText()` (IME state) lives on NSTextInputClient, not NSText.
        let editor = nsView.currentEditor() as? NSTextView
        // Never rewrite the text while an IME composition is in flight —
        // that would destroy the marked pinyin range mid-typing.
        let composing = editor?.hasMarkedText() ?? false
        if !composing, nsView.stringValue != text {
            context.coordinator.isSyncingFromSwiftUI = true
            nsView.stringValue = text
            context.coordinator.isSyncingFromSwiftUI = false
        }
        context.coordinator.applyHighlight(to: nsView)
        // Focus only on the false→true transition — and **跳一帧再做**（见
        // `Coordinator.focusField()`）：`becomeFirstResponder()` 会同步进输入法 IPC 并同步
        // 发出 editing 通知，在更新事务里做这两件事正是那三条运行时警告的来源。
        if isFocused, !context.coordinator.wasFocused {
            context.coordinator.wasFocused = true
            context.coordinator.focusField()
        }
        if !isFocused, context.coordinator.wasFocused {
            // P1-8：Esc 置 isUrlFocused=false 后字段仍是真实 first responder
            //（controlTextDidBeginEditing 不会再发）——不 resign 就是"半聚焦
            // 僵尸态"：继续打字无下拉无高亮。这里补真正的失焦。
            context.coordinator.wasFocused = false
            // 跳一帧：与 focusField 同理，避免在更新事务里动 first responder。
            Task { @MainActor in
                if let window = nsView.window, window.firstResponder === nsView
                    || window.firstResponder === nsView.currentEditor() {
                    window.makeFirstResponder(nil)
                }
            }
        }
    }

    static func dismantleNSView(_ nsView: NSTextField, coordinator: Coordinator) {
        (nsView as? URLTextField)?.restoreEditorOptions()
        if let observer = coordinator.observer {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: URLBarField
        let menu: NSMenu
        weak var textField: NSTextField?
        /// Last SwiftUI-side focus state, to detect transitions.
        var wasFocused = false

        /// 跳一帧再聚焦。`becomeFirstResponder()` 会在**当前这一帧里同步**做两件在 SwiftUI
        /// 更新事务中不该发生的事：
        /// ① 进输入法/文本系统做同步 IPC —— Xcode 的 Performance Diagnostics 报
        ///    "Hang Risk: User-interactive QoS 线程等待 Default QoS 线程"（URLBarField.swift:208）；
        /// ② 装好 field editor、把控件内容灌进去时会**同步**发 `controlTextDidChange` ——
        ///    于是 `parent.text = newValue`（:175）与随之而来的候选重建（`AddressSuggestions
        ///    Model.build` 里的两次 publish，:125/:126）都落在更新事务内部，报
        ///    "Modifying state during view update" / "Publishing changes from within view updates"。
        /// 延后一帧后这些都发生在事务之外，顺带修掉那三条警告（用户 2026-09-23 贴出）。
        func focusField() {
            Task { @MainActor [weak textField] in
                guard let field = textField, field.window != nil else { return }
                // 已经有 field editor 就说明正在编辑，别重复夺焦（重复调用会打断输入）。
                if field.currentEditor() == nil {
                    field.becomeFirstResponder()
                }
            }
        }
        /// 我们在 `updateNSView` 里同步 `stringValue` 时，AppKit 会**同步**回调
        /// `controlTextDidChange`——那是在 SwiftUI 的更新事务内部，写 @State / 发布
        /// @Published 会报 "Modifying state during view update" /
        /// "Publishing changes from within view updates"（实测一次聚焦三条）。
        /// 用这个标志把"自己引发的变化"挡掉：它不需要重建候选。
        var isSyncingFromSwiftUI = false
        var isApplyingHighlight = false
        var observer: NSObjectProtocol?

        required init(_ parent: URLBarField) {
            self.parent = parent
            self.menu = NSMenu(title: "URL Bar")
            super.init()
            let pasteAndGo = NSMenuItem(title: String(localized: "Paste and Go"), action: #selector(pasteAndGoAction), keyEquivalent: "")
            pasteAndGo.target = self
            menu.addItem(pasteAndGo)

            menu.addItem(NSMenuItem.separator())

            let paste = NSMenuItem(title: String(localized: "Paste"), action: #selector(pasteAction), keyEquivalent: "v")
            paste.target = self
            menu.addItem(paste)

            let copy = NSMenuItem(title: String(localized: "Copy"), action: #selector(copyAction), keyEquivalent: "c")
            copy.target = self
            menu.addItem(copy)

            let cut = NSMenuItem(title: String(localized: "Cut"), action: #selector(cutAction), keyEquivalent: "x")
            cut.target = self
            menu.addItem(cut)

            let selectAll = NSMenuItem(title: String(localized: "Select All"), action: #selector(selectAllAction), keyEquivalent: "a")
            selectAll.target = self
            menu.addItem(selectAll)
        }

        func controlTextDidBeginEditing(_ obj: Notification) {
            (obj.object as? URLTextField)?.configureEditor()
            if let field = obj.object as? NSTextField {
                applyHighlight(to: field)
            }
            // 这个通知是 `updateNSView` 里 `becomeFirstResponder()` **同步**发出来的，
            // 所以在 SwiftUI 更新事务里 → 跳一帧再改状态。
            Task { @MainActor in if !parent.isFocused { parent.isFocused = true } }
        }

        func controlTextDidEndEditing(_ obj: Notification) {
            (obj.object as? URLTextField)?.restoreEditorOptions()
            if let field = obj.object as? NSTextField, field.currentEditor() == nil {
                applyHighlight(to: field)
            }
            Task { @MainActor [weak self] in
                // 跳一帧之后**再看一眼真实状态**：这个通知可能是瞬态（下拉出现、重新聚焦）
                // 带来的余波，等到这一帧时用户往往已经在打字了 —— 那时误报"失焦"会把输入
                // 重置回 URL（用户实测："输入马上被清空"）。还有 field editor 就说明
                // 仍在编辑中，别报失焦。
                guard let self else { return }
                let field = obj.object as? NSTextField
                let stillEditing = field?.currentEditor() != nil
                if !stillEditing, self.parent.isFocused { self.parent.isFocused = false }
                if let field, !stillEditing { self.applyHighlight(to: field) }
            }
        }

        @objc func submit() {
            // Sync the field's current value to the binding before
            // navigating — IME / autocorrect can commit the final text
            // between the last controlTextDidChange and the submit action.
            if let field = textField, field.stringValue != parent.text {
                parent.text = field.stringValue
            }
            parent.onSubmit()
        }

        @objc func pasteAndGoAction() {
            parent.onPasteAndGo()
        }

        @objc func pasteAction() {
            guard let field = textField, let editor = field.currentEditor() else { return }
            editor.paste(nil)
        }

        @objc func copyAction() {
            guard let field = textField, let editor = field.currentEditor() else { return }
            editor.copy(nil)
        }

        @objc func cutAction() {
            guard let field = textField, let editor = field.currentEditor() else { return }
            editor.cut(nil)
        }

        @objc func selectAllAction() {
            guard let field = textField, let editor = field.currentEditor() else { return }
            editor.selectAll(nil)
        }

        func controlTextDidChange(_ obj: Notification) {
            // 自己同步 stringValue 引发的变化：忽略（见 isSyncingFromSwiftUI）
            guard !isSyncingFromSwiftUI, !isApplyingHighlight else { return }
            guard let field = obj.object as? NSTextField else { return }
            let newValue = field.stringValue
            parent.text = newValue
            // Skip suggestion rebuilds while an IME composition is active:
            // marked pinyin fragments would churn the dropdown on every
            // keystroke. The committed text fires its own change event.
            guard (field.currentEditor() as? NSTextView)?.hasMarkedText() != true else { return }
            applyHighlight(to: field)
            parent.onTextChange(newValue)
        }

        // MARK: - desire:// scheme highlight

        private func baseAttributes() -> [NSAttributedString.Key: Any] {
            [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.labelColor]
        }

        private func attributedText(_ text: String) -> NSAttributedString {
            let attributes = baseAttributes()
            let result = NSMutableAttributedString(string: text, attributes: attributes)
            if let range = URLBarSchemeCore.desireSchemePrefixRange(in: text) {
                result.addAttributes([
                    .font: NSFont.systemFont(ofSize: 13, weight: .semibold),
                    .foregroundColor: parent.accent,
                ], range: NSRange(range, in: text))
            }
            return result
        }

        func applyHighlight(to field: NSTextField) {
            guard let editor = field.currentEditor() as? NSTextView else {
                if field.stringValue.isEmpty {
                    field.stringValue = ""
                } else {
                    field.attributedStringValue = attributedText(field.stringValue)
                }
                return
            }
            applyHighlight(to: editor, text: editor.string)
        }

        private func applyHighlight(to editor: NSTextView, text: String) {
            guard !editor.hasMarkedText(), let storage = editor.textStorage else { return }
            let length = text.utf16.count
            guard storage.length == length else { return }
            let full = NSRange(location: 0, length: length)
            let base = baseAttributes()
            isApplyingHighlight = true
            defer { isApplyingHighlight = false }
            storage.beginEditing()
            storage.addAttributes(base, range: full)
            if let range = URLBarSchemeCore.desireSchemePrefixRange(in: text) {
                let nsRange = NSRange(range, in: text)
                if NSMaxRange(nsRange) <= length {
                    storage.addAttributes([
                        .font: NSFont.systemFont(ofSize: 13, weight: .semibold),
                        .foregroundColor: parent.accent,
                    ], range: nsRange)
                }
            }
            storage.endEditing()
            editor.typingAttributes = base
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if commandSelector == #selector(NSResponder.moveUp(_:)) {
                return parent.onMoveSelection(-1)
            }
            if commandSelector == #selector(NSResponder.moveDown(_:)) {
                return parent.onMoveSelection(1)
            }
            if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
                parent.onEscape()
                return true
            }
            if commandSelector == #selector(NSResponder.insertTab(_:)) {
                return parent.onTabCompletion(false)
            }
            if commandSelector == #selector(NSResponder.insertBacktab(_:)) {
                return parent.onTabCompletion(true)
            }
            return false
        }
    }
}

/// NSTextField that draws no focus ring and keeps its field editor transparent,
/// so it can sit inside a SwiftUI Capsule without producing a nested "blue box + black box" look.
final class URLTextField: NSTextField {
    private weak var configuredEditor: NSTextView?
    private var editorOptions: (quotes: Bool, dashes: Bool, replacement: Bool,
                                correction: Bool, spelling: Bool, grammar: Bool)?

    func restoreEditorOptions() {
        guard let editor = configuredEditor, let options = editorOptions else { return }
        editor.isAutomaticQuoteSubstitutionEnabled = options.quotes
        editor.isAutomaticDashSubstitutionEnabled = options.dashes
        editor.isAutomaticTextReplacementEnabled = options.replacement
        editor.isAutomaticSpellingCorrectionEnabled = options.correction
        editor.isContinuousSpellCheckingEnabled = options.spelling
        editor.isGrammarCheckingEnabled = options.grammar
        configuredEditor = nil
        editorOptions = nil
    }

    override var focusRingType: NSFocusRingType {
        get { .none }
        set { }
    }

    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        configureEditor()
        return ok
    }

    override func resignFirstResponder() -> Bool {
        return super.resignFirstResponder()
    }

    fileprivate func configureEditor() {
        guard let editor = currentEditor() as? NSTextView else { return }
        // 同一窗口共享 field editor，离开地址栏时恢复原来的文本选项。
        if configuredEditor !== editor {
            restoreEditorOptions()
            configuredEditor = editor
            editorOptions = (editor.isAutomaticQuoteSubstitutionEnabled,
                             editor.isAutomaticDashSubstitutionEnabled,
                             editor.isAutomaticTextReplacementEnabled,
                             editor.isAutomaticSpellingCorrectionEnabled,
                             editor.isContinuousSpellCheckingEnabled,
                             editor.isGrammarCheckingEnabled)
        }
        // URL/查询词必须保留用户原始输入，不能套用正文编辑的智能替换。
        editor.isAutomaticQuoteSubstitutionEnabled = false
        editor.isAutomaticDashSubstitutionEnabled = false
        editor.isAutomaticTextReplacementEnabled = false
        editor.isAutomaticSpellingCorrectionEnabled = false
        editor.isContinuousSpellCheckingEnabled = false
        editor.isGrammarCheckingEnabled = false
        editor.backgroundColor = .clear
        editor.drawsBackground = true
        editor.textColor = NSColor.labelColor
        editor.perform(#selector(setter: NSTextView.insertionPointColor), with: NSColor.labelColor)
    }
}
