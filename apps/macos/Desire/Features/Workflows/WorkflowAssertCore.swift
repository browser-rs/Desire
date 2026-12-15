import Foundation

/// 工作流断言与运行留痕的纯逻辑（v0.9.25 ③-1，Foundation-only，进 harness）。
/// 页面快照由回放器 JS 取（text/title/url/elementExists/value），判定与摘要在这里，
/// 面板/桥/测试共用同一口径。
nonisolated enum WorkflowAssertCore {
    static let maxTextChars = 200_000
    static let historyCap = 20
    static let globalHistoryCap = 200
    static let failureScreenshotKeep = 10

    struct PageSnapshot: Equatable, Sendable {
        var text: String
        var title: String
        var url: String
        var elementExists: Bool? = nil
        var value: String? = nil
    }

    struct Result: Equatable, Sendable {
        let ok: Bool
        let detail: String
    }

    /// 折叠连续空白（含换行/制表）为单个空格并去首尾；用于文本/标题比较。
    static func normalized(_ text: String, caseSensitive: Bool) -> String {
        let collapsed = text
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return caseSensitive ? collapsed : collapsed.lowercased()
    }

    /// 只做判定，不抛错：不合法断言返回 ok=false + 原因（调用方也会先校验）。
    static func evaluate(assertion: Workflow.Assertion,
                         selectors: [String],
                         page: PageSnapshot) -> Result {
        let sensitive = assertion.caseSensitive ?? false
        let expectedRaw = assertion.expected ?? ""
        let expected = normalized(expectedRaw, caseSensitive: sensitive)
        switch assertion.type {
        case .textPresent, .textAbsent:
            guard !expected.isEmpty else {
                return Result(ok: false, detail: "assertion needs expected text")
            }
            let text = normalized(String(page.text.prefix(maxTextChars)), caseSensitive: sensitive)
            let found = text.contains(expected)
            let ok = assertion.type == .textPresent ? found : !found
            let verb = assertion.type == .textPresent ? "text-present" : "text-absent"
            return Result(ok: ok, detail: "assert: \(verb) “\(expectedRaw)” — \(found ? "found" : "not found")")
        case .selectorExists, .selectorAbsent:
            guard !selectors.isEmpty else {
                return Result(ok: false, detail: "assertion needs a selector")
            }
            let exists = page.elementExists == true
            let ok = assertion.type == .selectorExists ? exists : !exists
            let verb = assertion.type == .selectorExists ? "selector-exists" : "selector-absent"
            return Result(ok: ok, detail: "assert: \(verb) \(selectors.first ?? "") — \(exists ? "found" : "not found")")
        case .titleContains:
            guard !expected.isEmpty else {
                return Result(ok: false, detail: "assertion needs expected title text")
            }
            let has = normalized(page.title, caseSensitive: sensitive).contains(expected)
            return Result(ok: has, detail: "assert: title-contains “\(expectedRaw)” — \(has ? "found" : "not found")")
        case .urlContains:
            guard !expected.isEmpty else {
                return Result(ok: false, detail: "assertion needs expected url text")
            }
            let has = normalized(page.url, caseSensitive: sensitive).contains(expected)
            return Result(ok: has, detail: "assert: url-contains “\(expectedRaw)” — \(has ? "found" : "not found")")
        case .valueEquals:
            guard let wanted = assertion.expected else {
                return Result(ok: false, detail: "assertion needs expected value")
            }
            guard !selectors.isEmpty else {
                return Result(ok: false, detail: "assertion needs a selector")
            }
            let actual = page.value ?? ""
            let match = sensitive ? actual == wanted
                : actual.caseInsensitiveCompare(wanted) == .orderedSame
            // 不回显期望/实际值：值断言可能针对敏感输入，运行历史会持久化 detail。
            return Result(ok: match, detail: match
                ? "assert: value-equals — match"
                : "assert: value-equals — mismatch")
        }
    }

    struct Summary: Equatable, Sendable {
        let total: Int
        let passed: Int
        let failed: Int
        let failedIndex: Int?
        let failedKind: String?
        let failedMessage: String?
        let screenshotPath: String?
    }

    static func summarize(results: [WorkflowRunStep], screenshotPath: String?) -> Summary {
        let passed = results.filter(\.ok).count
        let firstFailure = results.first(where: { !$0.ok })
        return Summary(total: results.count, passed: passed,
                       failed: results.count - passed,
                       failedIndex: firstFailure?.index,
                       failedKind: firstFailure?.kind,
                       failedMessage: firstFailure?.message,
                       screenshotPath: screenshotPath)
    }

    /// 只保留最近 `limit` 条运行记录（新→旧或旧→新均由调用方决定；这里保留数组尾部）。
    static func trimmedRuns(_ runs: [WorkflowRunRecord], limit: Int = globalHistoryCap) -> [WorkflowRunRecord] {
        guard runs.count > limit else { return runs }
        return Array(runs.suffix(limit))
    }

    /// 某工作流的失败截图清理：只保留最近 keep 个失败记录对应的文件路径。
    static func staleScreenshots(in runs: [WorkflowRunRecord],
                                 keep: Int = failureScreenshotKeep) -> [String] {
        let failures = runs.filter { $0.screenshotPath != nil && !$0.ok }
        let keepers = Set(failures.suffix(keep).compactMap(\.screenshotPath))
        return failures.compactMap(\.screenshotPath).filter { !keepers.contains($0) }
    }
}

extension Workflow.Step.Kind {
    /// 断言步骤没有可执行的旧逻辑（回放器/校验器显式处理），给出默认 false。
    var isAssert: Bool { self == .assert }
}
