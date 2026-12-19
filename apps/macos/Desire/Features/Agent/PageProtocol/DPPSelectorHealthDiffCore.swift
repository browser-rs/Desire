import CryptoKit
import Foundation

/// DPP 选择器健康回归对比纯逻辑（v0.9.42 F-13，Foundation-only）。
///
/// 比较两份脱敏健康快照：按 target path 对齐，输出状态方向/严重度/摘要；
/// 不包含页面文本、输入值、rect、URL query 或原始错误文本。
nonisolated enum DPPSelectorHealthDiffCore {
    static let maxChanges = 200

    struct Summary: Codable, Equatable, Sendable {
        var appeared: Int
        var disappeared: Int
        var regressed: Int
        var improved: Int
        var changed: Int
        var newMissing: Int
        var newInvalid: Int
        var newAmbiguous: Int
        var recovered: Int
        var visibleDelta: Int
        var truncated: Bool
    }

    struct Change: Codable, Equatable, Sendable {
        var path: String
        var role: String
        var selector: String
        var fromState: String?
        var toState: String?
        var fromCount: Int?
        var toCount: Int?
        var fromVisible: Int?
        var toVisible: Int?
        var direction: String      // appeared | disappeared | regressed | improved | changed
        var severity: String       // info | warning | error
    }

    struct Report: Codable, Equatable, Sendable {
        var adapterName: String
        var baselineID: UUID
        var currentID: UUID
        var baselineCapturedAt: Date
        var currentCapturedAt: Date
        var baselineFingerprint: String
        var currentFingerprint: String
        var fingerprintChanged: Bool
        var summary: Summary
        var changes: [Change]

        var bridgeJSON: [String: Any] {
            let iso = ISO8601DateFormatter()
            iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return [
                "adapterName": adapterName,
                "baselineID": baselineID.uuidString,
                "currentID": currentID.uuidString,
                "baselineCapturedAt": baselineCapturedAt.timeIntervalSince1970,
                "baselineCapturedAtISO": iso.string(from: baselineCapturedAt),
                "currentCapturedAt": currentCapturedAt.timeIntervalSince1970,
                "currentCapturedAtISO": iso.string(from: currentCapturedAt),
                "baselineFingerprint": baselineFingerprint,
                "currentFingerprint": currentFingerprint,
                "fingerprintChanged": fingerprintChanged,
                "summary": [
                    "appeared": summary.appeared,
                    "disappeared": summary.disappeared,
                    "regressed": summary.regressed,
                    "improved": summary.improved,
                    "changed": summary.changed,
                    "newMissing": summary.newMissing,
                    "newInvalid": summary.newInvalid,
                    "newAmbiguous": summary.newAmbiguous,
                    "recovered": summary.recovered,
                    "visibleDelta": summary.visibleDelta,
                    "truncated": summary.truncated,
                ],
                "changes": changes.map { change -> [String: Any] in
                    var out: [String: Any] = [
                        "path": change.path, "role": change.role,
                        "selector": change.selector,
                        "direction": change.direction, "severity": change.severity,
                    ]
                    if let value = change.fromState { out["fromState"] = value }
                    if let value = change.toState { out["toState"] = value }
                    if let value = change.fromCount { out["fromCount"] = value }
                    if let value = change.toCount { out["toCount"] = value }
                    if let value = change.fromVisible { out["fromVisible"] = value }
                    if let value = change.toVisible { out["toVisible"] = value }
                    return out
                },
            ]
        }
    }

    static func severity(of state: String?) -> Int {
        switch state {
        case "visible": return 0
        case "hidden": return 1
        case "ambiguous": return 2
        case "missing": return 3
        case "invalid": return 4
        default: return -1
        }
    }

    private static func isBad(_ state: String?) -> Bool {
        state == "missing" || state == "invalid" || state == "ambiguous"
    }

    static func compare(adapterName: String,
                        baseline: DPPSelectorHealthCore.Snapshot,
                        current: DPPSelectorHealthCore.Snapshot) -> Report {
        var baseByPath: [String: DPPSelectorHealthCore.TargetEvidence] = [:]
        for target in baseline.targets where baseByPath[target.path] == nil {
            baseByPath[target.path] = target
        }
        var curByPath: [String: DPPSelectorHealthCore.TargetEvidence] = [:]
        for target in current.targets where curByPath[target.path] == nil {
            curByPath[target.path] = target
        }
        let allPaths = Set(baseByPath.keys).union(curByPath.keys).sorted()
        var changes: [Change] = []
        var appeared = 0
        var disappeared = 0
        var regressed = 0
        var improved = 0
        var changed = 0
        var newMissing = 0
        var newInvalid = 0
        var newAmbiguous = 0
        var recovered = 0
        for path in allPaths {
            let old = baseByPath[path]
            let new = curByPath[path]
            switch (old, new) {
            case let (nil, new?):
                appeared += 1
                if new.state == "missing" { newMissing += 1 }
                if new.state == "invalid" { newInvalid += 1 }
                if new.state == "ambiguous" { newAmbiguous += 1 }
                let severity = isBad(new.state) ? "error" : (new.state == "visible" ? "info" : "warning")
                changes.append(Change(
                    path: path, role: new.role, selector: new.selector,
                    fromState: nil, toState: new.state,
                    fromCount: nil, toCount: new.count,
                    fromVisible: nil, toVisible: new.visibleCount,
                    direction: "appeared", severity: severity))
            case let (old?, nil):
                disappeared += 1
                changes.append(Change(
                    path: path, role: old.role, selector: old.selector,
                    fromState: old.state, toState: nil,
                    fromCount: old.count, toCount: nil,
                    fromVisible: old.visibleCount, toVisible: nil,
                    direction: "disappeared", severity: "info"))
            case let (old?, new?):
                let oldSeverity = severity(of: old.state)
                let newSeverity = severity(of: new.state)
                if newSeverity > oldSeverity {
                    regressed += 1
                    if new.state == "missing" { newMissing += 1 }
                    if new.state == "invalid" { newInvalid += 1 }
                    if new.state == "ambiguous" { newAmbiguous += 1 }
                    let severity = isBad(new.state) ? "error" : "warning"
                    changes.append(Change(
                        path: path, role: new.role, selector: new.selector,
                        fromState: old.state, toState: new.state,
                        fromCount: old.count, toCount: new.count,
                        fromVisible: old.visibleCount, toVisible: new.visibleCount,
                        direction: "regressed", severity: severity))
                } else if newSeverity < oldSeverity {
                    improved += 1
                    recovered += 1
                    changes.append(Change(
                        path: path, role: new.role, selector: new.selector,
                        fromState: old.state, toState: new.state,
                        fromCount: old.count, toCount: new.count,
                        fromVisible: old.visibleCount, toVisible: new.visibleCount,
                        direction: "improved", severity: "info"))
                } else if old.count != new.count || old.visibleCount != new.visibleCount {
                    changed += 1
                    changes.append(Change(
                        path: path, role: new.role, selector: new.selector,
                        fromState: old.state, toState: new.state,
                        fromCount: old.count, toCount: new.count,
                        fromVisible: old.visibleCount, toVisible: new.visibleCount,
                        direction: "changed", severity: "info"))
                }
            case (nil, nil):
                break
            }
        }
        let truncated = changes.count > maxChanges
        let summary = Summary(
            appeared: appeared, disappeared: disappeared,
            regressed: regressed, improved: improved, changed: changed,
            newMissing: newMissing, newInvalid: newInvalid, newAmbiguous: newAmbiguous,
            recovered: recovered,
            visibleDelta: current.counts.visible - baseline.counts.visible,
            truncated: truncated)
        return Report(
            adapterName: adapterName,
            baselineID: baseline.id, currentID: current.id,
            baselineCapturedAt: baseline.capturedAt, currentCapturedAt: current.capturedAt,
            baselineFingerprint: baseline.fingerprint, currentFingerprint: current.fingerprint,
            fingerprintChanged: baseline.fingerprint != current.fingerprint,
            summary: summary, changes: Array(changes.prefix(maxChanges)))
    }
}
