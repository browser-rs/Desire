import Combine
import Foundation
import WebKit

/// 表单预览草稿的会话状态（v0.9.5 件 3-1）：工具/桥创建草稿，用户在 sheet 里
/// 逐项确认后应用；应用后可整体撤销一次。页面侧状态由 `form-fill-edit.js` 持有，
/// 这里只按 **tab id + 页面 URL** 找回 webview，绝不跨标签/跨页面误写。
@MainActor
final class FormFillPreviewStore: ObservableObject {
    static let shared = FormFillPreviewStore()

    struct Outcome {
        var ok: Bool
        var message: String
        var applied: Int = 0
        var rejected: Int = 0
    }

    @Published private(set) var draft: FormFillPreviewCore.Draft?
    @Published private(set) var isApplied = false
    /// sheet 的显隐（工具与桥的 preview 都打开它）。
    @Published var isPresented = false

    /// 多步表单记忆（v0.9.6 件 ③-1）：按 tab id 隔离，只存用户实际应用过的
    /// 非敏感值；新标签页不会继承，窗口会话内 30 分钟有效。
    private var memory: [UUID: [FormFillMemoryCore.Entry]] = [:]
    /// 每次草稿应用时记下的记忆键，撤销时按草稿 id 精确回滚。
    private var rememberedKeys: [UUID: Set<String>] = [:]

    private init() {}

    /// 用页面采集结果建草稿并打开 sheet。`captureJSON` = `__desireFormCapture()` 的返回。
    @discardableResult
    func begin(webView: WKWebView, captureJSON: String,
               suggestions: [FormFillPreviewCore.Suggestion]) -> Outcome {
        guard let fields = FormFillPreviewCore.captureFields(fromJSON: captureJSON),
              !fields.isEmpty else {
            return Outcome(ok: false,
                           message: String(localized: "No fillable fields found on this page."))
        }
        guard let tabID = (webView as? BrowserWKWebView)?.devToolsTabID else {
            return Outcome(ok: false, message: String(localized: "Form preview needs a browser tab."))
        }
        let baseRows = FormFillPreviewCore.rows(from: fields, suggestions: suggestions)
        let rows = FormFillMemoryCore.applyingMemory(
            baseRows, entries: memory[tabID] ?? [], now: Date())
        guard !rows.isEmpty else {
            return Outcome(ok: false,
                           message: String(localized: "No supported fields on this page (text, textarea, select, checkbox, radio)."))
        }
        let pageURL = webView.url?.absoluteString ?? ""
        draft = FormFillPreviewCore.draft(tabID: tabID, pageURL: pageURL, rows: rows)
        isApplied = false
        isPresented = true
        FormFillPreviewWindowController.shared.present(store: self)
        let sensitive = rows.filter { $0.issue == .sensitive }.count
        var message = String(format: String(localized: "Preview ready — %lld field(s) to review."),
                             rows.filter(\.enabled).count)
        let carried = rows.filter { $0.source == .memory }.count
        if carried > 0 {
            message += " " + String(format: String(localized: "%lld carried over from the previous step."),
                                    carried)
        }
        if sensitive > 0 {
            message += " " + String(format: String(localized: "%lld sensitive field(s) are locked."),
                                    sensitive)
        }
        return Outcome(ok: true, message: message)
    }

    /// 按草稿 + 逐行决定应用。返回的 rejected 数含"预览后页面已变"等拒绝项。
    func apply(edits: [FormFillPreviewCore.Edit],
               expectFingerprint: String? = nil) async -> Outcome {
        guard let draft else {
            return Outcome(ok: false, message: String(localized: "No form preview draft."))
        }
        if let expectFingerprint,
           !FormFillPreviewCore.fingerprintMatches(expectFingerprint, draft: draft) {
            return Outcome(ok: false, message: String(localized: "Draft fingerprint does not match."))
        }
        guard let webView = resolveWebView(draft.tabID) else {
            return Outcome(ok: false,
                           message: String(localized: "The tab that opened this preview is gone."))
        }
        guard (webView.url?.absoluteString ?? "") == draft.pageURL else {
            return Outcome(ok: false,
                           message: String(localized: "The page has navigated since the preview — fill again."))
        }
        let plan = FormFillPreviewCore.applyPlan(draft: draft, edits: edits)
        guard !plan.isEmpty else {
            if plan.rejected.isEmpty {
                return Outcome(ok: true, message: String(localized: "No changes to apply."))
            }
            return Outcome(ok: false,
                           message: String(format: String(localized: "%lld field(s) could not be applied."),
                                           plan.rejected.count),
                           rejected: plan.rejected.count)
        }
        let entries: [[String: Any]] = plan.changes.map { change in
            var entry: [String: Any] = [
                "id": change.id,
                "kind": change.kind.rawValue,
                "value": change.value,
                "fingerprint": change.fingerprint,
            ]
            if let checked = change.checked { entry["checked"] = checked }
            return entry
        }
        let raw: String
        do {
            raw = try await callPageFunction(
                webView, body: "return await __desireFormApply(entries);",
                arguments: ["entries": entries])
        } catch {
            return Outcome(ok: false,
                           message: String(localized: "The page changed while applying — fill again."))
        }
        guard let data = raw.data(using: .utf8),
              let result = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              (result["status"] as? String) == "applied" else {
            return Outcome(ok: false, message: String(localized: "The page rejected the fill."))
        }
        let applied = result["applied"] as? Int ?? 0
        let jsRejectedIDs = Set((result["rejected"] as? [[String: Any]] ?? [])
            .compactMap { $0["id"] as? String })
        let jsRejected = jsRejectedIDs.count
        isApplied = applied > 0

        // 受控输入可能同步回滚：180ms 后复核，把回滚字段单独列出来。
        try? await Task.sleep(for: .milliseconds(180))
        var rolledBackIDs: Set<String> = []
        if applied > 0,
           let rawValues = try? await callPageFunction(
                webView, body: "return await __desireFormValues(ids);",
                arguments: ["ids": plan.changes.map(\.id)]),
           let valueData = rawValues.data(using: .utf8),
           let values = (try? JSONSerialization.jsonObject(with: valueData)) as? [String: String] {
            for change in plan.changes {
                guard let actual = values[change.id] else { continue }
                let expected = change.checked.map { $0 ? "true" : "false" } ?? change.value
                if actual != expected { rolledBackIDs.insert(change.id) }
            }
        }
        let rolledBack = rolledBackIDs.count
        rememberAppliedChanges(plan.changes, draft: draft,
                               skipped: jsRejectedIDs.union(rolledBackIDs))
        var message = String(format: String(localized: "Applied %lld field(s)."), applied)
        let rejected = plan.rejected.count + jsRejected
        if rejected > 0 {
            message += " " + String(format: String(localized: "%lld skipped."), rejected)
        }
        if rolledBack > 0 {
            message += " " + String(format: String(localized: "%lld field(s) reverted by the page (framework-controlled input)."),
                                    rolledBack)
        }
        return Outcome(ok: true, message: message, applied: applied, rejected: rejected)
    }

    /// 把确实写进页面的非敏感值记进本标签页记忆（供下一步 preview 携带）。
    private func rememberAppliedChanges(_ changes: [FormFillPreviewCore.Change],
                                        draft: FormFillPreviewCore.Draft,
                                        skipped: Set<String>) {
        let kept = changes.filter { !skipped.contains($0.id) }
        guard !kept.isEmpty else { return }
        memory[draft.tabID] = FormFillMemoryCore.remember(
            entries: memory[draft.tabID] ?? [], rows: draft.rows,
            changes: kept, now: Date())
        rememberedKeys[draft.id] = Set(kept.compactMap { change in
            guard let row = draft.rows.first(where: { $0.id == change.id }) else { return nil }
            let key = FormFillMemoryCore.key(name: row.field.name, label: row.field.label,
                                             kind: row.field.kind)
            return key.isEmpty ? nil : key
        })
    }

    /// 恢复最近一次应用前的整批值；页面/字段已被改动时拒绝。
    func undo() async -> Outcome {
        guard let draft else {
            return Outcome(ok: false, message: String(localized: "No form preview draft."))
        }
        guard let webView = resolveWebView(draft.tabID) else {
            return Outcome(ok: false,
                           message: String(localized: "The tab that opened this preview is gone."))
        }
        guard (webView.url?.absoluteString ?? "") == draft.pageURL else {
            return Outcome(ok: false,
                           message: String(localized: "The page has navigated since the fill — nothing to undo."))
        }
        let raw: String
        do {
            raw = try await callPageFunction(
                webView, body: "return await __desireFormUndo();", arguments: [:])
        } catch {
            return Outcome(ok: false,
                           message: String(localized: "The page changed since the fill — nothing to undo."))
        }
        guard let data = raw.data(using: .utf8),
              let result = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return Outcome(ok: false, message: String(localized: "The page did not confirm the undo."))
        }
        switch result["status"] as? String {
        case "undone":
            isApplied = false
            // 撤销后这一步记下的值也不该再带去下一步。
            let keys = rememberedKeys.removeValue(forKey: draft.id) ?? []
            if !keys.isEmpty {
                memory[draft.tabID] = FormFillMemoryCore.forgetting(
                    keys, from: memory[draft.tabID] ?? [])
            }
            return Outcome(ok: true,
                           message: String(format: String(localized: "Restored %lld field(s)."),
                                           result["restored"] as? Int ?? 0))
        case "rejected":
            let reason = result["reason"] as? String ?? ""
            if reason == "changed-since-apply" {
                return Outcome(ok: false,
                               message: String(localized: "A field was edited after the fill — undo is no longer safe."))
            }
            return Outcome(ok: false, message: String(localized: "Nothing to undo."))
        default:
            return Outcome(ok: false, message: String(localized: "The page did not confirm the undo."))
        }
    }

    func dismiss() {
        isPresented = false
        FormFillPreviewWindowController.shared.close()
        draft = nil
        isApplied = false
    }

    /// 窗口被用户点红叉关闭：只结束"展示中"状态，草稿保留给桥的 undo/apply
    /// （旧 sheet 行为一致；下一次 preview 会整体替换草稿）。
    func windowDidClose() {
        isPresented = false
    }

    // MARK: - 页面侧调用

    private func resolveWebView(_ tabID: UUID) -> WKWebView? {
        guard let manager = TabSessionCoordinator.shared.activeTabManager,
              let tab = manager.tabs.first(where: { $0.id == tabID }) else { return nil }
        return tab.browser.webView
    }

    /// 页面世界函数调用：调用体与实参分开传（JS 的形参是数组/无参，不能包成对象）。
    /// 异常文本从 `WKJavaScriptExceptionMessage` 取出——evaluateJavaScript 拿不到它。
    private func callPageFunction(_ webView: WKWebView, body: String,
                                  arguments: [String: Any]) async throws -> String {
        let result = try await webView.callAsyncJavaScript(
            body, arguments: arguments, in: nil, contentWorld: .page)
        if let text = result as? String { return text }
        if let number = result as? NSNumber { return number.stringValue }
        return result.map { "\($0)" } ?? ""
    }
}
