import Foundation

/// DPP 适配包历史差异与回滚预检纯逻辑（v0.9.40 F-11，Foundation-only 进 harness）。
///
/// 只比较两份已解码适配包声明，不执行、不联网、不读写盘。
nonisolated enum DPPAdapterHistoryDiffCore {
    static let maxEntriesPerSection = 50
    static let maxTotalEntries = 200

    struct NamedDiff: Equatable, Sendable {
        var added: [String] = []
        var removed: [String] = []
        var changed: [String] = []
        var truncated: Bool = false
    }

    struct FieldChange: Equatable, Sendable {
        var field: String
        var before: String
        var after: String
    }

    struct RiskFlag: Equatable, Sendable {
        var code: String
        var severity: String
        var detail: String
    }

    struct Report: Equatable, Sendable {
        var adapterName: String
        var base: String
        var baseLabel: String
        var targetID: String
        var targetLabel: String
        var baseVersion: Int?
        var targetVersion: Int?
        var metadata: [FieldChange]
        var sourceURLChanged: Bool
        var hosts: NamedDiff
        var pathPrefixes: NamedDiff
        var protocolScalars: [FieldChange]
        var views: NamedDiff
        var pages: NamedDiff
        var sections: NamedDiff
        var signals: NamedDiff
        var events: NamedDiff
        var auth: NamedDiff
        var context: NamedDiff
        var actions: NamedDiff
        var ignore: NamedDiff
        var downloadChanged: Bool
        var downloadFields: [FieldChange]
        var riskFlags: [RiskFlag]
        var truncated: Bool
    }

    static func canonicalData<T: Encodable>(_ value: T) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try? encoder.encode(value)
    }

    static func canonicalString<T: Encodable>(_ value: T) -> String {
        guard let data = canonicalData(value) else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }

    private static func clipped(_ raw: String, _ limit: Int = 200) -> String {
        raw.count > limit ? String(raw.prefix(limit)) + "…" : raw
    }

    private static func fieldChanges(_ pairs: [(String, String, String)]) -> [FieldChange] {
        pairs.compactMap { field, before, after in
            guard before != after else { return nil }
            return FieldChange(field: field, before: clipped(before), after: clipped(after))
        }
    }

    private static func stringDiff(base: [String], target: [String]) -> NamedDiff {
        let old = Set(base)
        let new = Set(target)
        let added = new.subtracting(old).sorted()
        let removed = old.subtracting(new).sorted()
        let truncated = added.count > maxEntriesPerSection || removed.count > maxEntriesPerSection
        return NamedDiff(
            added: Array(added.prefix(maxEntriesPerSection)),
            removed: Array(removed.prefix(maxEntriesPerSection)),
            changed: [], truncated: truncated)
    }

    private static func dictionaryDiff<T: Encodable>(base: [String: T], target: [String: T]) -> NamedDiff {
        let oldKeys = Set(base.keys)
        let newKeys = Set(target.keys)
        let added = newKeys.subtracting(oldKeys).sorted()
        let removed = oldKeys.subtracting(newKeys).sorted()
        var changed: [String] = []
        for key in oldKeys.intersection(newKeys).sorted() {
            guard let b = base[key], let t = target[key] else { continue }
            if canonicalData(b) != canonicalData(t) { changed.append(key) }
        }
        var diff = NamedDiff(added: added, removed: removed, changed: changed, truncated: false)
        diff = cap(diff)
        return diff
    }

    private static func actionsDiff(base: [DesireProtocol.ProtocolAction],
                                    target: [DesireProtocol.ProtocolAction]) -> NamedDiff {
        var old: [String: DesireProtocol.ProtocolAction] = [:]
        for action in base where old[action.name] == nil { old[action.name] = action }
        var new: [String: DesireProtocol.ProtocolAction] = [:]
        for action in target where new[action.name] == nil { new[action.name] = action }
        return dictionaryDiff(base: old, target: new)
    }

    private static func cap(_ diff: NamedDiff) -> NamedDiff {
        var out = diff
        out.truncated = diff.truncated
            || out.added.count > maxEntriesPerSection
            || out.removed.count > maxEntriesPerSection
            || out.changed.count > maxEntriesPerSection
        out.added = Array(out.added.prefix(maxEntriesPerSection))
        out.removed = Array(out.removed.prefix(maxEntriesPerSection))
        out.changed = Array(out.changed.prefix(maxEntriesPerSection))
        return out
    }

    private static func downloadTopLevel<T: Encodable>(_ value: T?) -> [String: String] {
        guard let value, let data = canonicalData(value),
              let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]),
              let dict = object as? [String: Any] else { return [:] }
        var out: [String: String] = [:]
        for (key, raw) in dict {
            if let sub = try? JSONSerialization.data(
                withJSONObject: raw, options: [.sortedKeys, .fragmentsAllowed]),
               let text = String(data: sub, encoding: .utf8) {
                out[key] = text
            } else {
                out[key] = String(describing: raw)
            }
        }
        return out
    }

    static func diff(base: DPPAdapter, baseKey: String, baseLabel: String,
                     target: DPPAdapter, targetID: String, targetLabel: String) -> Report {
        let baseVersion = base.version
        let targetVersion = target.version
        let metadata = fieldChanges([
            ("format", base.format, target.format),
            ("version", baseVersion.map(String.init) ?? "—",
             targetVersion.map(String.init) ?? "—"),
            ("opsVersion", base.opsVersion.map(String.init) ?? "—",
             target.opsVersion.map(String.init) ?? "—"),
            ("loginURL", base.loginURL ?? "—", target.loginURL ?? "—"),
            ("notes", base.notes, target.notes),
            ("packageHash", base.packageHash ?? "—", target.packageHash ?? "—"),
        ])
        let sourceURLChanged = base.sourceURL != target.sourceURL

        let hosts = stringDiff(base: base.hosts, target: target.hosts)
        let pathPrefixes = stringDiff(base: base.pathPrefixes, target: target.pathPrefixes)
        let bp = base.protocolBody
        let tp = target.protocolBody
        let protocolScalars = fieldChanges([
            ("protocolVersion", bp.protocolVersion, tp.protocolVersion),
            ("profile", bp.profile ?? "—", tp.profile ?? "—"),
            ("pageType", bp.pageType ?? "—", tp.pageType ?? "—"),
            ("contentMain", bp.contentMain ?? "—", tp.contentMain ?? "—"),
        ])
        let views = dictionaryDiff(base: bp.views, target: tp.views)
        let pages = dictionaryDiff(base: bp.pages, target: tp.pages)
        let sections = dictionaryDiff(base: bp.sections, target: tp.sections)
        let signals = dictionaryDiff(base: bp.signals, target: tp.signals)
        let events = dictionaryDiff(base: bp.events, target: tp.events)
        let auth = dictionaryDiff(base: bp.auth, target: tp.auth)
        let context = dictionaryDiff(base: bp.context, target: tp.context)
        let actions = actionsDiff(base: bp.actions, target: tp.actions)
        let ignore = stringDiff(base: bp.ignore, target: tp.ignore)

        let downloadChanged: Bool = {
            switch (base.download, target.download) {
            case (nil, nil): return false
            case (let b?, let t?): return canonicalData(b) != canonicalData(t)
            default: return true
            }
        }()
        let downloadFields: [FieldChange] = {
            let old = downloadTopLevel(base.download)
            let new = downloadTopLevel(target.download)
            let keys = Set(old.keys).union(new.keys).sorted()
            return keys.compactMap { key in
                guard old[key] != new[key] else { return nil }
                return FieldChange(field: key,
                                   before: clipped(old[key] ?? "—"),
                                   after: clipped(new[key] ?? "—"))
            }
        }()

        var riskFlags: [RiskFlag] = []
        if !hosts.added.isEmpty {
            riskFlags.append(RiskFlag(code: "hosts-expanded", severity: "warning",
                                      detail: clipped(hosts.added.joined(separator: ", "))))
        }
        if !pathPrefixes.removed.isEmpty {
            riskFlags.append(RiskFlag(code: "path-prefix-removed", severity: "warning",
                                      detail: clipped(pathPrefixes.removed.joined(separator: ", "))))
        }
        if !actions.added.isEmpty {
            riskFlags.append(RiskFlag(code: "new-actions", severity: "warning",
                                      detail: clipped(actions.added.joined(separator: ", "))))
        }
        if !actions.changed.isEmpty {
            riskFlags.append(RiskFlag(code: "actions-changed", severity: "warning",
                                      detail: clipped(actions.changed.joined(separator: ", "))))
        }
        if !ignore.removed.isEmpty {
            riskFlags.append(RiskFlag(code: "ignore-removed", severity: "warning",
                                      detail: clipped(ignore.removed.joined(separator: ", "))))
        }
        if downloadChanged {
            riskFlags.append(RiskFlag(code: "download-rules-changed", severity: "warning",
                                      detail: clipped(downloadFields.map(\.field).joined(separator: ", "))))
        }
        if base.opsVersion != target.opsVersion {
            riskFlags.append(RiskFlag(code: "ops-version-changed", severity: "info",
                                      detail: "\(base.opsVersion.map(String.init) ?? "—") → \(target.opsVersion.map(String.init) ?? "—")"))
        }
        if sourceURLChanged {
            riskFlags.append(RiskFlag(code: "source-url-changed", severity: "info",
                                      detail: "changed"))
        }
        if baseVersion != targetVersion {
            riskFlags.append(RiskFlag(code: "version-changed", severity: "info",
                                      detail: "\(baseVersion.map(String.init) ?? "—") → \(targetVersion.map(String.init) ?? "—")"))
        }

        var report = Report(
            adapterName: target.name, base: baseKey, baseLabel: baseLabel,
            targetID: targetID, targetLabel: targetLabel,
            baseVersion: baseVersion, targetVersion: targetVersion,
            metadata: metadata, sourceURLChanged: sourceURLChanged,
            hosts: cap(hosts), pathPrefixes: cap(pathPrefixes),
            protocolScalars: protocolScalars, views: cap(views), pages: cap(pages),
            sections: cap(sections), signals: cap(signals), events: cap(events),
            auth: cap(auth), context: cap(context), actions: cap(actions),
            ignore: cap(ignore), downloadChanged: downloadChanged,
            downloadFields: downloadFields, riskFlags: riskFlags,
            truncated: false)
        report = enforceTotal(report)
        return report
    }

    private static func enforceTotal(_ input: Report) -> Report {
        var report = input
        var total = count(report.views) + count(report.pages) + count(report.sections)
            + count(report.signals) + count(report.events) + count(report.auth)
            + count(report.context) + count(report.actions)
            + count(report.hosts) + count(report.pathPrefixes) + count(report.ignore)
        var truncated = report.truncated
            || report.views.truncated || report.pages.truncated || report.sections.truncated
            || report.signals.truncated || report.events.truncated || report.auth.truncated
            || report.context.truncated || report.actions.truncated
            || report.hosts.truncated || report.pathPrefixes.truncated || report.ignore.truncated
        if total > maxTotalEntries {
            truncated = true
            var budget = maxTotalEntries
            func trim(_ diff: inout NamedDiff) {
                let before = count(diff)
                let allowed = min(before, max(0, budget))
                if allowed < before { diff.truncated = true }
                let added = Array(diff.added.prefix(allowed))
                let leftAfterAdded = max(0, allowed - added.count)
                let removed = Array(diff.removed.prefix(leftAfterAdded))
                let left = max(0, leftAfterAdded - removed.count)
                let changed = Array(diff.changed.prefix(left))
                diff.added = added
                diff.removed = removed
                diff.changed = changed
                budget -= (added.count + removed.count + changed.count)
            }
            trim(&report.views)
            trim(&report.pages)
            trim(&report.sections)
            trim(&report.signals)
            trim(&report.events)
            trim(&report.auth)
            trim(&report.context)
            trim(&report.actions)
            trim(&report.hosts)
            trim(&report.pathPrefixes)
            trim(&report.ignore)
            total = maxTotalEntries
        }
        report.truncated = truncated
        return report
    }

    private static func count(_ diff: NamedDiff) -> Int {
        diff.added.count + diff.removed.count + diff.changed.count
    }
}
