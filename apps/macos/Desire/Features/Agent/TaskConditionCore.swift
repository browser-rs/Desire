import CoreFoundation
import Foundation

/// 任务触发条件纯逻辑（v0.9.26 ④-1，Foundation-only，进 harness）：
/// 路径解析、字段取值、操作符求值、feed 过滤与 webhook JSON 条件判断。
nonisolated enum TaskConditionCore {
    static let maxConditions = 8
    static let maxPathLength = 120
    static let maxSegments = 8
    static let maxValueLength = 300
    static let maxExcludeKeywords = 20
    static let maxExcludeLength = 100
    static let maxRegexLength = 200
    static let maxFailureLength = 80

    enum Op: String, CaseIterable, Equatable, Sendable {
        case equals, notEquals, contains, notContains
        case exists, notExists
        case gt, lt, gte, lte
        case matchesRegex
    }

    enum Failure: String, Error, Equatable, Sendable {
        case tooManyConditions = "at most 8 conditions are allowed"
        case invalidPath = "condition path is invalid"
        case invalidOperator = "condition operator is invalid"
        case missingValue = "condition value is required"
        case invalidValue = "condition value is invalid"
        case valueTooLong = "condition value is too long"
        case invalidRegex = "condition regular expression is invalid"
        case tooManyExcludes = "at most 20 exclude keywords are allowed"
        case invalidExcludeKeyword = "exclude keyword is too long"
    }

    enum Segment: Equatable, Sendable {
        case key(String)
        case index(Int)
    }

    enum MatchValue: Equatable, Sendable {
        case missing
        case null
        case string(String)
        case number(Double)
        case bool(Bool)
        case array
        case object
    }

    struct Evaluation: Equatable, Sendable {
        let matched: Bool
        let failures: [String]
    }

    struct FeedItemInput: Equatable, Sendable {
        var title: String
        var link: String?
        var summary: String?
        var author: String?
        var publishedAt: String?

        init(title: String, link: String? = nil, summary: String? = nil,
             author: String? = nil, publishedAt: String? = nil) {
            self.title = title
            self.link = link
            self.summary = summary
            self.author = author
            self.publishedAt = publishedAt
        }
    }

    struct FeedEvaluation: Equatable, Sendable {
        var kept: [FeedItemInput]
        var dropped: Int
        var reasons: [String]
    }

    // MARK: - 路径

    static func parse(path raw: String) -> [Segment]? {
        let path = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty, path.count <= maxPathLength else { return nil }
        let chars = Array(path)
        var segments: [Segment] = []
        var current = ""
        var i = 0
        while i < chars.count {
            let ch = chars[i]
            if ch == "." {
                guard !current.isEmpty else { return nil }
                segments.append(.key(current))
                current = ""
                i += 1
                guard i < chars.count else { return nil }
            } else if ch == "[" {
                if !current.isEmpty {
                    segments.append(.key(current))
                    current = ""
                }
                i += 1
                var digits = ""
                while i < chars.count, chars[i] != "]" {
                    guard chars[i].isNumber else { return nil }
                    digits.append(chars[i])
                    i += 1
                }
                guard i < chars.count, chars[i] == "]", let index = Int(digits) else {
                    return nil
                }
                segments.append(.index(index))
                i += 1
                if i < chars.count {
                    if chars[i] == "." {
                        i += 1
                        guard i < chars.count else { return nil }
                    } else if chars[i] != "[" {
                        return nil
                    }
                }
            } else if ch == "]" {
                return nil
            } else {
                if ch.isWhitespace { return nil }
                current.append(ch)
                i += 1
            }
        }
        if !current.isEmpty { segments.append(.key(current)) }
        guard !segments.isEmpty, segments.count <= maxSegments else { return nil }
        return segments
    }

    static func value(in payload: Any, path: String) -> MatchValue {
        guard let segments = parse(path: path) else { return .missing }
        var current: Any = payload
        for segment in segments {
            switch segment {
            case .key(let key):
                guard let dict = current as? [String: Any], let next = dict[key] else {
                    return .missing
                }
                current = next
            case .index(let index):
                guard let array = current as? [Any], array.indices.contains(index) else {
                    return .missing
                }
                current = array[index]
            }
        }
        return classify(current)
    }

    static func classify(_ raw: Any) -> MatchValue {
        if raw is NSNull { return .null }
        if let number = raw as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                return .bool(number.boolValue)
            }
            return .number(number.doubleValue)
        }
        if let text = raw as? String { return .string(text) }
        if let flag = raw as? Bool { return .bool(flag) }
        if raw is [Any] { return .array }
        if raw is [String: Any] { return .object }
        return .missing
    }

    static func numberValue(_ text: String) -> Double? {
        Double(text.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    static func stringForm(_ value: MatchValue) -> String? {
        switch value {
        case .string(let text): return text
        case .bool(let flag): return flag ? "true" : "false"
        case .number(let number):
            if number.isFinite, number.rounded() == number, abs(number) < 1e15 {
                return String(Int64(number))
            }
            return String(number)
        default:
            return nil
        }
    }

    static func hasUnsafeNesting(_ pattern: String) -> Bool {
        var stack: [Bool] = []
        let chars = Array(pattern)
        var i = 0
        var inClass = false
        while i < chars.count {
            let ch = chars[i]
            if ch == "\\" {
                i += 2
                continue
            }
            if inClass {
                if ch == "]" { inClass = false }
                i += 1
                continue
            }
            if ch == "[" {
                inClass = true
                i += 1
                continue
            }
            if ch == "(" {
                stack.append(false)
                i += 1
                continue
            }
            if ch == ")" {
                let had = stack.popLast() ?? false
                i += 1
                if had, i < chars.count,
                   chars[i] == "+" || chars[i] == "*" || chars[i] == "{" {
                    return true
                }
                continue
            }
            if ch == "+" || ch == "*" {
                if !stack.isEmpty { stack[stack.count - 1] = true }
                i += 1
                continue
            }
            if ch == "{" {
                if let close = chars[i...].firstIndex(of: "}") {
                    let body = String(chars[(i + 1)..<close])
                    if body.contains(",") || body.allSatisfy({ $0.isNumber }) {
                        if !stack.isEmpty { stack[stack.count - 1] = true }
                    }
                    i = close + 1
                    continue
                }
            }
            i += 1
        }
        return false
    }

    // MARK: - 校验

    static func validate(conditions: [TaskTriggerCondition]? = nil,
                         exclude: [String]? = nil) -> Failure? {
        let rules = conditions ?? []
        guard rules.count <= maxConditions else { return .tooManyConditions }
        for rule in rules {
            guard parse(path: rule.path) != nil else { return .invalidPath }
            guard let op = Op(rawValue: rule.op) else { return .invalidOperator }
            let value = (rule.value ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if op == .exists || op == .notExists {
                if !value.isEmpty { return .invalidValue }
                continue
            }
            guard !value.isEmpty else { return .missingValue }
            guard value.count <= maxValueLength else { return .valueTooLong }
            switch op {
            case .matchesRegex:
                guard value.count <= maxRegexLength, !hasUnsafeNesting(value) else {
                    return .invalidRegex
                }
                guard (try? NSRegularExpression(pattern: value)) != nil else {
                    return .invalidRegex
                }
            case .gt, .lt, .gte, .lte:
                guard numberValue(value) != nil else { return .invalidValue }
            default:
                break
            }
        }
        let excludes = (exclude ?? [])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard excludes.count <= maxExcludeKeywords else { return .tooManyExcludes }
        if excludes.contains(where: { $0.count > maxExcludeLength }) {
            return .invalidExcludeKeyword
        }
        return nil
    }

    // MARK: - 求值

    static func evaluate(conditions: [TaskTriggerCondition]?,
                         payload: Any) -> Evaluation {
        let rules = conditions ?? []
        guard !rules.isEmpty else { return Evaluation(matched: true, failures: []) }
        var failures: [String] = []
        for (index, rule) in rules.enumerated() {
            let matched = evaluateRule(rule, payload: payload)
            if !matched {
                failures.append(failureReason(index: index, rule: rule))
            }
        }
        return Evaluation(matched: failures.isEmpty, failures: failures)
    }

    static func failureReason(index: Int, rule: TaskTriggerCondition) -> String {
        let raw = "rule \(index + 1) \(rule.path) \(rule.op): not matched"
        return String(raw.prefix(maxFailureLength))
    }

    static func evaluateRule(_ rule: TaskTriggerCondition,
                             payload: Any) -> Bool {
        guard let op = Op(rawValue: rule.op) else { return false }
        let actual = value(in: payload, path: rule.path)
        let sensitive = rule.caseSensitive ?? false
        let expected = rule.value ?? ""
        let trimmedExpected = expected.trimmingCharacters(in: .whitespacesAndNewlines)

        func text(_ value: MatchValue) -> String? {
            guard let raw = stringForm(value) else { return nil }
            return sensitive ? raw : raw.lowercased()
        }
        func expectedText() -> String {
            sensitive ? trimmedExpected : trimmedExpected.lowercased()
        }

        switch op {
        case .exists:
            return actual != .missing && actual != .null
        case .notExists:
            return actual == .missing || actual == .null
        case .equals, .notEquals:
            guard let left = text(actual) else { return false }
            let right = expectedText()
            var equal: Bool
            if case .number(let number) = actual, let wanted = numberValue(trimmedExpected) {
                equal = number == wanted
            } else {
                equal = left == right
            }
            return op == .equals ? equal : !equal
        case .contains, .notContains:
            guard actual != .missing, actual != .null, let left = text(actual) else {
                return false
            }
            let needle = expectedText()
            guard !needle.isEmpty else { return false }
            let found = left.contains(needle)
            return op == .contains ? found : !found
        case .gt, .lt, .gte, .lte:
            guard let leftNumber = numeric(actual),
                  let rightNumber = numberValue(trimmedExpected) else { return false }
            switch op {
            case .gt: return leftNumber > rightNumber
            case .lt: return leftNumber < rightNumber
            case .gte: return leftNumber >= rightNumber
            case .lte: return leftNumber <= rightNumber
            default: return false
            }
        case .matchesRegex:
            guard let left = text(actual) else { return false }
            let pattern = sensitive ? trimmedExpected : trimmedExpected
            guard left.count <= 100_000, pattern.count <= maxRegexLength,
                  !hasUnsafeNesting(pattern) else { return false }
            let options: NSRegularExpression.Options = sensitive ? [] : [.caseInsensitive]
            guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else {
                return false
            }
            let range = NSRange(location: 0, length: (left as NSString).length)
            return regex.firstMatch(in: left, options: [], range: range) != nil
        }
    }

    static func numeric(_ value: MatchValue) -> Double? {
        switch value {
        case .number(let number): return number
        case .string(let text): return numberValue(text)
        default: return nil
        }
    }

    // MARK: - Feed / Webhook

    static func feedPayload(_ item: FeedItemInput) -> [String: Any] {
        var payload: [String: Any] = ["title": item.title]
        payload["summary"] = item.summary ?? NSNull()
        payload["link"] = item.link ?? NSNull()
        payload["author"] = item.author ?? NSNull()
        payload["publishedAt"] = item.publishedAt ?? NSNull()
        return payload
    }

    static func evaluateFeed(items: [FeedItemInput],
                             keywords rawKeywords: [String]?,
                             keywordMode: EventTriggerCore.KeywordMode,
                             excludeKeywords: [String]?,
                             conditions: [TaskTriggerCondition]?) -> FeedEvaluation {
        let keywords = (rawKeywords ?? [])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let excludes = (excludeKeywords ?? [])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        var kept: [FeedItemInput] = []
        var reasons: [String] = []
        var dropped = 0
        for item in items {
            let haystack = (item.title + " " + (item.summary ?? "")).lowercased()
            if !keywords.isEmpty {
                let matched = keywords.map { haystack.contains($0.lowercased()) }
                let passes = keywordMode == .all ? matched.allSatisfy { $0 } : matched.contains(true)
                if !passes {
                    dropped += 1
                    reasons.append("keyword filter")
                    continue
                }
            }
            if excludes.contains(where: { haystack.contains($0.lowercased()) }) {
                dropped += 1
                reasons.append("exclude keyword matched")
                continue
            }
            if let conditions, !conditions.isEmpty {
                let evaluation = evaluate(conditions: conditions, payload: feedPayload(item))
                if !evaluation.matched {
                    dropped += 1
                    reasons.append(contentsOf: evaluation.failures)
                    continue
                }
            }
            kept.append(item)
        }
        return FeedEvaluation(kept: kept, dropped: dropped, reasons: reasons)
    }

    static func evaluateWebhook(conditions: [TaskTriggerCondition]?,
                                body: String,
                                contentType: String? = nil) -> Evaluation {
        let rules = conditions ?? []
        guard !rules.isEmpty else { return Evaluation(matched: true, failures: []) }
        guard let data = body.data(using: .utf8), !data.isEmpty else {
            return Evaluation(matched: false, failures: ["body is not JSON"])
        }
        let parsed: Any
        do {
            parsed = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        } catch {
            return Evaluation(matched: false, failures: ["body is not JSON"])
        }
        return evaluate(conditions: rules, payload: parsed)
    }
}
