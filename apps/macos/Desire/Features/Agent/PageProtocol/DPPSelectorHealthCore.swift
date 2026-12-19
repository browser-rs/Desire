import Foundation

/// DPP 选择器健康证据纯逻辑（v0.9.41 F-12，Foundation-only）。
///
/// 只记录显式只读预览允许字段：选择器/状态/计数；绝不保存页面文本、输入值、
/// rect、URL 查询或完整错误原文。存盘/清理在 Store。
nonisolated enum DPPSelectorHealthCore {
    static let maxSnapshotsPerAdapter = 10
    static let maxTargets = 200
    static let maxSelectorLength = 240
    static let snapshotLifetime: TimeInterval = 30 * 24 * 3600
    static let maxFileBytes = 256 * 1024

    struct TargetEvidence: Codable, Equatable, Sendable {
        var path: String
        var role: String
        var selector: String
        var state: String
        var count: Int
        var visibleCount: Int
        var errorCode: String?
    }

    struct Counts: Codable, Equatable, Sendable {
        var visible: Int = 0
        var hidden: Int = 0
        var ambiguous: Int = 0
        var missing: Int = 0
        var invalid: Int = 0
    }

    struct Snapshot: Identifiable, Codable, Equatable, Sendable {
        var id: UUID
        var adapterName: String
        var fingerprint: String
        var capturedAt: Date
        var pageHost: String
        var pageState: String
        var hostMatched: Bool
        var pathMatched: Bool
        var protocolValid: Bool
        var targets: [TargetEvidence]
        var counts: Counts
        var truncated: Bool
    }

    struct File: Codable, Equatable, Sendable {
        var version: Int
        var snapshots: [Snapshot]
    }

    private static let allowedStates: Set<String> = [
        "visible", "hidden", "ambiguous", "missing", "invalid",
    ]
    private static let allowedPageStates: Set<String> = ["ready", "loading", "unsupported"]

    static func cleaned(_ raw: String, limit: Int) -> String {
        let scalars = raw.unicodeScalars.filter { scalar in
            let v = scalar.value
            return v >= 0x20 && v != 0x7F && !(v >= 0x80 && v <= 0x9F)
        }
        let text = String(String.UnicodeScalarView(scalars))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return String(text.prefix(max(0, limit)))
    }

    static func normalizedPageState(_ raw: String) -> String {
        let value = cleaned(raw, limit: 32).lowercased()
        return allowedPageStates.contains(value) ? value : "unknown"
    }

    static func normalizedTarget(_ target: DPPStudioValidationCore.TargetResult) -> TargetEvidence {
        let stateRaw = target.displayState.rawValue
        let count = max(0, target.count)
        let visible = min(count, max(0, target.visibleCount))
        var code: String?
        if target.status == .invalid || target.error != nil {
            let raw = (target.error ?? "").lowercased()
            code = raw.contains("invalid") ? "invalid-selector" : "selector-error"
        }
        return TargetEvidence(
            path: cleaned(target.path, limit: 240),
            role: cleaned(target.role.rawValue, limit: 64),
            selector: cleaned(target.selector, limit: maxSelectorLength),
            state: allowedStates.contains(stateRaw) ? stateRaw : "invalid",
            count: count,
            visibleCount: visible,
            errorCode: code)
    }

    static func counts(_ targets: [TargetEvidence]) -> Counts {
        var result = Counts()
        for target in targets {
            switch target.state {
            case "visible": result.visible += 1
            case "hidden": result.hidden += 1
            case "ambiguous": result.ambiguous += 1
            case "missing": result.missing += 1
            default: result.invalid += 1
            }
        }
        return result
    }

    static func fromPreview(adapterName: String, fingerprint: String,
                            capturedAt: Date = Date(),
                            urlHost: String, hostMatched: Bool, pathMatched: Bool,
                            pageState: String, protocolValid: Bool,
                            targets: [DPPStudioValidationCore.TargetResult],
                            truncated: Bool) -> Snapshot {
        let normalized = targets.map(normalizedTarget)
        let kept = Array(normalized.prefix(maxTargets))
        return Snapshot(
            id: UUID(),
            adapterName: cleaned(adapterName, limit: 128),
            fingerprint: fingerprint,
            capturedAt: capturedAt,
            pageHost: cleaned(urlHost, limit: 253).lowercased(),
            pageState: normalizedPageState(pageState),
            hostMatched: hostMatched,
            pathMatched: pathMatched,
            protocolValid: protocolValid,
            targets: kept,
            counts: counts(kept),
            truncated: truncated || normalized.count > maxTargets)
    }

    private static func newestFirst(_ a: Snapshot, _ b: Snapshot) -> Bool {
        if a.capturedAt != b.capturedAt { return a.capturedAt > b.capturedAt }
        return a.id.uuidString < b.id.uuidString
    }

    /// 追加后同一适配器保留最新 10 条；其它适配器不动。
    static func append(_ snapshot: Snapshot, to existing: [Snapshot]) -> [Snapshot] {
        let others = existing.filter { $0.adapterName != snapshot.adapterName }
        var group = existing.filter { $0.adapterName == snapshot.adapterName }
        group.append(snapshot)
        group.sort(by: newestFirst)
        return others + Array(group.prefix(maxSnapshotsPerAdapter))
    }

    /// 删除超过 30 天的记录，并按适配器保留最新 10 条（适配器名排序保证确定性）。
    static func prune(_ snapshots: [Snapshot], now: Date) -> [Snapshot] {
        let names = Set(snapshots.map(\.adapterName)).sorted()
        var result: [Snapshot] = []
        for name in names {
            let fresh = snapshots.filter { snapshot in
                snapshot.adapterName == name
                    && now.timeIntervalSince(snapshot.capturedAt) <= snapshotLifetime
            }
            let sorted = fresh.sorted(by: newestFirst)
            result.append(contentsOf: sorted.prefix(maxSnapshotsPerAdapter))
        }
        return result
    }

    static func latestFresh(_ snapshots: [Snapshot], adapterName: String,
                            fingerprint: String) -> Snapshot? {
        snapshots.filter {
            $0.adapterName == adapterName && $0.fingerprint == fingerprint
        }.sorted(by: newestFirst).first
    }

    /// 证据指纹忽略适配器加载期自动附加的来源戳警告（`adapter: <name>`），
    /// 使桥里提交的原始协议体与已安装适配器（内存态带来源戳）可视为同一指纹。
    static func canonicalFingerprint(protocol proto: DesireProtocol, name: String,
                                     hosts: [String], pathPrefixes: [String]) -> String {
        var normalized = proto
        let tag = "adapter: \(name.trimmingCharacters(in: .whitespaces))"
        normalized.warnings.removeAll { $0 == tag }
        return DPPStudioValidationCore.fingerprint(
            protocol: normalized, name: name, hosts: hosts, pathPrefixes: pathPrefixes)
    }

    static func bridgeJSON(_ snapshot: Snapshot, freshFingerprint: String?) -> [String: Any] {
        let fresh = freshFingerprint == snapshot.fingerprint
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let targets: [[String: Any]] = snapshot.targets.map { target in
            var row: [String: Any] = [
                "path": target.path, "role": target.role, "selector": target.selector,
                "state": target.state, "count": target.count,
                "visibleCount": target.visibleCount,
            ]
            if let code = target.errorCode { row["errorCode"] = code }
            return row
        }
        return [
            "id": snapshot.id.uuidString,
            "adapterName": snapshot.adapterName,
            "fingerprint": snapshot.fingerprint,
            "capturedAt": snapshot.capturedAt.timeIntervalSince1970,
            "capturedAtISO": iso.string(from: snapshot.capturedAt),
            "pageHost": snapshot.pageHost,
            "pageState": snapshot.pageState,
            "hostMatched": snapshot.hostMatched,
            "pathMatched": snapshot.pathMatched,
            "protocolValid": snapshot.protocolValid,
            "counts": [
                "visible": snapshot.counts.visible, "hidden": snapshot.counts.hidden,
                "ambiguous": snapshot.counts.ambiguous, "missing": snapshot.counts.missing,
                "invalid": snapshot.counts.invalid,
            ],
            "targets": targets,
            "truncated": snapshot.truncated,
            "fresh": fresh,
            "stale": !fresh,
        ]
    }
}
