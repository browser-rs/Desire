import Foundation

/// 运营指标来源/观测窗口/缺失值口径（v0.9.36 P-07，Foundation-only 进 harness）。
///
/// 核心诚实规则：
/// - `nil` 表示未测（missing），绝不等于 0；0 是真实的 measuredZero；
/// - 旧记录缺 provenance = `legacy`，不伪造来源或观测窗口；
/// - 跨来源、跨窗口、时间倒序的观测不可比较（返回稳定 reason）；
/// - 只有 all-legacy 对或同源同窗才允许 delta；legacy/window-unknown 作为 warnings 显式暴露。
nonisolated enum MetricProvenanceCore {
    enum Field: String, CaseIterable, Equatable, Sendable {
        case views, likes, comments

        var label: String {
            switch self {
            case .views: return "views"
            case .likes: return "likes"
            case .comments: return "comments"
            }
        }
    }

    enum SourceClass: String, Equatable, Sendable {
        case manual, csv, dpp, api, legacy, unknown
    }

    enum MetricState: Equatable, Sendable {
        case missing
        case measured(Int)
        case measuredZero
    }

    enum CompareResult: Equatable, Sendable {
        case comparable(delta: Int, warnings: [String])
        case notComparable(reason: String)

        var isComparable: Bool {
            if case .comparable = self { return true }
            return false
        }

        var delta: Int? {
            if case .comparable(let delta, _) = self { return delta }
            return nil
        }

        var warnings: [String] {
            if case .comparable(_, let warnings) = self { return warnings }
            return []
        }

        var reason: String? {
            if case .notComparable(let reason) = self { return reason }
            return nil
        }

        var bridgeJSON: [String: Any] {
            switch self {
            case .comparable(let delta, let warnings):
                return ["comparable": true, "delta": delta, "warnings": warnings]
            case .notComparable(let reason):
                return ["comparable": false, "reason": reason]
            }
        }
    }

    struct Observation: Equatable, Sendable {
        var at: Date
        var views: Int?
        var likes: Int?
        var comments: Int?
        var provenance: PromotionPost.MetricProvenance?

        init(at: Date, views: Int? = nil, likes: Int? = nil, comments: Int? = nil,
             provenance: PromotionPost.MetricProvenance? = nil) {
            self.at = at
            self.views = views
            self.likes = likes
            self.comments = comments
            self.provenance = provenance
        }

        init(snapshot: PromotionPost.MetricSnapshot,
             fallbackProvenance: PromotionPost.MetricProvenance? = nil) {
            at = snapshot.at
            views = snapshot.views
            likes = snapshot.likes
            comments = snapshot.comments
            provenance = snapshot.provenance ?? fallbackProvenance
        }

        func value(_ field: Field) -> Int? {
            switch field {
            case .views: return views
            case .likes: return likes
            case .comments: return comments
            }
        }

        var observedAt: Date { provenance?.observedAt ?? at }
    }

    struct FieldCoverage: Equatable, Sendable {
        var measured: Int = 0
        var missing: Int = 0
        var zero: Int = 0
        var legacy: Int = 0
        var unknownSource: Int = 0
        var windowed: Int = 0
        var sources: [String: Int] = [:]

        var bridgeJSON: [String: Any] {
            [
                "measured": measured, "missing": missing, "zero": zero,
                "legacy": legacy, "unknownSource": unknownSource,
                "windowed": windowed, "sources": sources,
            ]
        }
    }

    struct Coverage: Equatable, Sendable {
        var total: Int = 0
        var views = FieldCoverage()
        var likes = FieldCoverage()
        var comments = FieldCoverage()

        func field(_ field: Field) -> FieldCoverage {
            switch field {
            case .views: return views
            case .likes: return likes
            case .comments: return comments
            }
        }

        var bridgeJSON: [String: Any] {
            [
                "total": total,
                "views": views.bridgeJSON,
                "likes": likes.bridgeJSON,
                "comments": comments.bridgeJSON,
            ]
        }
    }

    static let knownSourceKinds: [String] = ["manual", "csv", "dpp", "api"]

    static func canonicalSource(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !cleaned.isEmpty else { return nil }
        return knownSourceKinds.contains(cleaned) ? cleaned : nil
    }

    static func sourceClass(_ raw: String?) -> SourceClass {
        guard let raw else { return .legacy }
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if cleaned.isEmpty { return .legacy }
        switch cleaned {
        case "manual": return .manual
        case "csv": return .csv
        case "dpp": return .dpp
        case "api": return .api
        default: return .unknown
        }
    }

    static func sourceClass(_ provenance: PromotionPost.MetricProvenance?) -> SourceClass {
        sourceClass(provenance?.sourceKind)
    }

    /// 展示用规范来源名（legacy/未知都明确标出，不猜成 manual）。
    static func sourceDisplay(_ provenance: PromotionPost.MetricProvenance?) -> String {
        switch sourceClass(provenance) {
        case .manual: return "manual"
        case .csv: return "csv"
        case .dpp: return "dpp"
        case .api: return "api"
        case .legacy: return "legacy"
        case .unknown:
            let raw = provenance?.sourceKind?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return raw.isEmpty ? "unknown" : "unknown:\(raw)"
        }
    }

    static func state(_ value: Int?) -> MetricState {
        guard let value else { return .missing }
        return value == 0 ? .measuredZero : .measured(value)
    }

    /// 用于同日导入去重：只有来源与窗口等价才替换，不把不同口径静默合并。
    static func sameProvenance(_ lhs: PromotionPost.MetricProvenance?,
                               _ rhs: PromotionPost.MetricProvenance?) -> Bool {
        let left = sourceClass(lhs), right = sourceClass(rhs)
        guard left == right else { return false }
        if left == .unknown {
            let rawL = lhs?.sourceKind?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let rawR = rhs?.sourceKind?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard rawL == rawR else { return false }
        }
        return lhs?.windowStart == rhs?.windowStart && lhs?.windowEnd == rhs?.windowEnd
    }

    static func parseDate(_ raw: Any?) -> Date? {
        guard let raw else { return nil }
        if let date = raw as? Date { return date }
        if let number = raw as? NSNumber { return Date(timeIntervalSince1970: number.doubleValue) }
        guard let text = raw as? String else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let epoch = Double(trimmed) { return Date(timeIntervalSince1970: epoch) }
        let iso = ISO8601DateFormatter()
        if let date = iso.date(from: trimmed) { return date }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        for format in ["yyyy-MM-dd HH:mm", "yyyy/MM/dd HH:mm", "yyyy-MM-dd", "yyyy/MM/dd",
                       "MM/dd/yyyy", "dd/MM/yyyy"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: trimmed) { return date }
        }
        return nil
    }

    static func observation(for post: PromotionPost) -> Observation {
        let metrics = post.latestMetrics
        let fallback = post.metricHistory.last
        return Observation(
            at: metrics?.collectedAt ?? fallback?.at ?? post.updatedAt,
            views: metrics?.views, likes: metrics?.likes, comments: metrics?.comments,
            provenance: post.latestProvenance)
    }

    static func observation(snapshot: PromotionPost.MetricSnapshot,
                            fallbackProvenance: PromotionPost.MetricProvenance? = nil) -> Observation {
        Observation(snapshot: snapshot, fallbackProvenance: fallbackProvenance)
    }

    private static func window(of observation: Observation) -> (start: Date, end: Date?)? {
        guard let start = observation.provenance?.windowStart else { return nil }
        return (start, observation.provenance?.windowEnd)
    }

    static func compare(before: Observation, after: Observation, field: Field) -> CompareResult {
        guard let first = before.value(field), let second = after.value(field) else {
            return .notComparable(reason: "missing-value")
        }
        var warnings: [String] = []

        let beforeSource = sourceClass(before.provenance)
        let afterSource = sourceClass(after.provenance)
        switch (beforeSource, afterSource) {
        case (.legacy, .legacy):
            warnings.append("legacy-source")
        case (.legacy, _), (_, .legacy), (.unknown, _), (_, .unknown):
            return .notComparable(reason: "source-mismatch")
        default:
            if beforeSource != afterSource {
                return .notComparable(reason: "source-mismatch")
            }
        }

        let beforeWindow = window(of: before)
        let afterWindow = window(of: after)
        switch (beforeWindow, afterWindow) {
        case (nil, nil):
            warnings.append("window-unknown")
        case let (lhs?, rhs?):
            guard let lhsEnd = lhs.end, let rhsEnd = rhs.end else {
                return .notComparable(reason: "window-missing")
            }
            if lhs.start > lhsEnd || rhs.start > rhsEnd {
                return .notComparable(reason: "window-inverted")
            }
            if lhs.start != rhs.start || lhsEnd != rhsEnd {
                return .notComparable(reason: "window-mismatch")
            }
        default:
            return .notComparable(reason: "window-missing")
        }

        if after.observedAt < before.observedAt {
            return .notComparable(reason: "time-order-invalid")
        }
        return .comparable(delta: second - first, warnings: warnings)
    }

    static func growth(for post: PromotionPost, field: Field = .views) -> CompareResult? {
        guard post.metricHistory.count >= 2,
              let first = post.metricHistory.first,
              let last = post.metricHistory.last else { return nil }
        return compare(before: observation(snapshot: first),
                       after: observation(snapshot: last), field: field)
    }

    static func coverage(posts: [PromotionPost], from: Date? = nil, to: Date? = nil,
                         publishedOnly: Bool = true) -> Coverage {
        var result = Coverage()
        let filtered = posts.filter { post in
            if publishedOnly, post.status != .published { return false }
            let anchor = post.publishedAt ?? post.createdAt
            if let from, anchor < from { return false }
            if let to, anchor > to { return false }
            return true
        }
        result.total = filtered.count
        for post in filtered {
            let metrics = post.latestMetrics
            let provenance = post.latestProvenance
            for field in Field.allCases {
                let value: Int?
                switch field {
                case .views: value = metrics?.views
                case .likes: value = metrics?.likes
                case .comments: value = metrics?.comments
                }
                var row = result.field(field)
                if let value {
                    row.measured += 1
                    if value == 0 { row.zero += 1 }
                } else {
                    row.missing += 1
                }
                switch sourceClass(provenance) {
                case .legacy:
                    row.legacy += 1
                    row.sources["legacy", default: 0] += 1
                case .unknown:
                    row.unknownSource += 1
                    let key = sourceDisplay(provenance)
                    row.sources[key, default: 0] += 1
                case .manual, .csv, .dpp, .api:
                    row.sources[sourceDisplay(provenance), default: 0] += 1
                }
                if provenance?.windowStart != nil, provenance?.windowEnd != nil {
                    row.windowed += 1
                }
                switch field {
                case .views: result.views = row
                case .likes: result.likes = row
                case .comments: result.comments = row
                }
            }
        }
        return result
    }

    /// 跨样本（如 A/B 变体）是否可比较：来源与窗口必须一致；legacy 全部一致时仅警告。
    static func areComparable(_ observations: [Observation], field: Field)
        -> (ok: Bool, warnings: [String], reason: String?) {
        let valid = observations.filter { $0.value(field) != nil }
        guard !valid.isEmpty else { return (false, [], "missing-value") }
        let classes = valid.map { sourceClass($0.provenance) }
        var warnings: [String] = []
        if classes.contains(.unknown) { return (false, [], "source-mismatch") }
        if classes.contains(.legacy) {
            if classes.allSatisfy({ $0 == .legacy }) {
                warnings.append("legacy-source")
            } else {
                return (false, [], "source-mismatch")
            }
        } else if Set(classes).count > 1 {
            return (false, [], "source-mismatch")
        }
        let windows = valid.map { window(of: $0) }
        if windows.allSatisfy({ $0 == nil }) {
            warnings.append("window-unknown")
        } else {
            var first: (start: Date, end: Date)? = nil
            for item in windows {
                guard let item, let end = item.end else {
                    return (false, [], "window-missing")
                }
                if item.start > end { return (false, [], "window-inverted") }
                if let first {
                    if first.start != item.start || first.end != end {
                        return (false, [], "window-mismatch")
                    }
                } else {
                    first = (item.start, end)
                }
            }
        }
        return (true, warnings, nil)
    }
}
