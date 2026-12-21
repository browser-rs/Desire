import Foundation

/// DPP 生效声明来源/优先级只读检查（v0.9.47 F-17，Foundation-only 进 harness）。
///
/// 不改 `DesireProtocol.merged` 的运行语义；按同一优先级重放候选并记录 winner /
/// shadowed：页面原生（L3>L2>L1>L0）> 适配包 > 跨源 frame（登记顺序）> 站点
/// well-known > 站点 pageMap profile 兜底。`verified` 仅表示重放结果与当前
/// effectiveProtocol 完全一致；不一致时仍展示但标 false，不伪造。
nonisolated enum DPPProvenanceCore {
    struct AdapterCandidate: Equatable, Sendable {
        var name: String
        var enabled: Bool
        var autoDisabled: Bool
        var selected: Bool
        var version: Int?
    }

    struct FrameInput: Equatable, Sendable {
        var url: String
        var layer: String?
        var declaration: DesireProtocol
    }

    struct Shadow: Equatable, Sendable {
        var collection: String
        var key: String
        var winner: String
        var loser: String
        var sameValue: Bool
    }

    struct FrameReport: Equatable, Sendable {
        var url: String
        var layer: String?
    }

    struct Report: Equatable, Sendable {
        var verified: Bool = false
        var pageLayer: String? = nil
        var adapterApplied: String? = nil
        var adapterVersion: Int? = nil
        var adapterCurrent: String? = nil
        var adapterCandidates: [AdapterCandidate] = []
        var frames: [FrameReport] = []
        var fields: [String: String] = [:]
        var collections: [String: [String: String]] = [:]
        var ignoreSources: [String: String] = [:]
        var shadowed: [Shadow] = []
        var shadowedTruncated: Bool = false
        var warnings: [String] = []
    }

    private struct TaggedCandidate {
        var source: String
        var layer: String?
        var body: DesireProtocol
    }

    static let maxShadowed = 200
    static let maxFrames = 64
    static let maxAdapters = 50

    static func extractLayer(from rawJSON: Data) -> String? {
        guard let obj = try? JSONSerialization.jsonObject(with: rawJSON) as? [String: Any],
              let raw = obj["__declaredSource"] as? String else { return nil }
        let value = raw.uppercased()
        return ["L3", "L2", "L1", "L0"].contains(value) ? value : nil
    }

    static func sanitizedFrameURL(_ raw: String) -> String {
        guard let url = URL(string: raw) else { return String(raw.prefix(120)) }
        var out = "\(url.scheme ?? "frame")://\(url.host ?? "")"
        if !url.path.isEmpty { out += url.path }
        return out
    }

    private static func canonical<T: Encodable>(_ value: T) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try? encoder.encode(value)
    }

    private static func same<T: Encodable>(_ a: T, _ b: T) -> Bool {
        guard let x = canonical(a), let y = canonical(b) else { return false }
        return x == y
    }

    static func report(pageNative: DesireProtocol?, pageLayer: String?,
                       adapterName: String?, adapterVersion: Int?,
                       adapterProtocol: DesireProtocol?,
                       adapterCandidates: [AdapterCandidate],
                       adapterCurrent: String?,
                       frames: [FrameInput],
                       siteProtocol: DesireProtocol?,
                       pageMapProfile: String?,
                       effective: DesireProtocol?) -> Report {
        var report = Report()
        report.pageLayer = pageNative == nil ? nil : pageLayer
        report.adapterApplied = adapterName
        report.adapterVersion = adapterVersion
        report.adapterCurrent = adapterCurrent
        report.adapterCandidates = Array(adapterCandidates.prefix(maxAdapters))
        report.frames = frames.prefix(maxFrames).map {
            FrameReport(url: sanitizedFrameURL($0.url), layer: $0.layer)
        }
        report.warnings = (effective?.warnings ?? []).filter { !$0.hasPrefix("adapter: ") }

        var candidates: [TaggedCandidate] = []
        if let pageNative {
            candidates.append(TaggedCandidate(
                source: "page:\(pageLayer ?? "unknown")", layer: pageLayer, body: pageNative))
        }
        if let adapterName, let adapterProtocol {
            candidates.append(TaggedCandidate(
                source: "adapter:\(adapterName)", layer: nil, body: adapterProtocol))
        }
        for frame in frames.prefix(maxFrames) {
            candidates.append(TaggedCandidate(
                source: "frame:\(URL(string: frame.url)?.host ?? sanitizedFrameURL(frame.url))",
                layer: frame.layer, body: frame.declaration))
        }
        if let siteProtocol {
            candidates.append(TaggedCandidate(
                source: "site:well-known", layer: nil, body: siteProtocol))
        }
        if candidates.isEmpty, let effective, !effective.isEmpty {
            candidates.append(TaggedCandidate(source: "unknown", layer: nil, body: effective))
        }

        func addShadow(_ collection: String, _ key: String, winner: String,
                       loser: String, sameValue: Bool) {
            guard winner != loser else { return }
            if report.shadowed.count >= maxShadowed {
                report.shadowedTruncated = true
                return
            }
            report.shadowed.append(Shadow(collection: collection, key: key,
                                          winner: winner, loser: loser,
                                          sameValue: sameValue))
        }

        // Top-level scalar fields
        func resolveField(_ name: String, page: (DesireProtocol) -> String?) {
            var winner: String?
            var winnerValue: String?
            for candidate in candidates {
                guard let value = page(candidate.body), !value.isEmpty else { continue }
                if let existing = winner {
                    addShadow("field", name, winner: existing, loser: candidate.source,
                              sameValue: winnerValue == value)
                } else {
                    winner = candidate.source
                    winnerValue = value
                }
            }
            if winner == nil, name == "profile", let pageMapProfile, !pageMapProfile.isEmpty {
                winner = "site:pageMap"
                winnerValue = pageMapProfile
            }
            if let winner { report.fields[name] = winner }
        }
        resolveField("profile") { $0.profile }
        resolveField("pageType") { $0.pageType }
        resolveField("contentMain") { $0.contentMain }

        // Dictionary collections: first candidate wins per key.
        func resolveDict<T: Encodable>(_ collection: String, _ extract: (DesireProtocol) -> [String: T]) {
            var winners: [String: (source: String, value: T)] = [:]
            var result: [String: String] = [:]
            for candidate in candidates {
                let dict = extract(candidate.body)
                for key in dict.keys.sorted() {
                    guard let value = dict[key] else { continue }
                    if let existing = winners[key] {
                        addShadow(collection, key, winner: existing.source,
                                  loser: candidate.source, sameValue: same(value, existing.value))
                    } else {
                        winners[key] = (candidate.source, value)
                        result[key] = candidate.source
                    }
                }
            }
            report.collections[collection] = result
        }
        resolveDict("views") { $0.views }
        resolveDict("signals") { $0.signals }
        resolveDict("events") { $0.events }
        resolveDict("sections") { $0.sections }
        resolveDict("context") { $0.context }

        // Actions dedupe by name (first candidate wins; page order preserved).
        var actionWinners: [String: (source: String, action: DesireProtocol.ProtocolAction)] = [:]
        var actionSources: [String: String] = [:]
        for candidate in candidates {
            for action in candidate.body.actions {
                if let existing = actionWinners[action.name] {
                    addShadow("actions", action.name, winner: existing.source,
                              loser: candidate.source, sameValue: same(action, existing.action))
                } else {
                    actionWinners[action.name] = (candidate.source, action)
                    actionSources[action.name] = candidate.source
                }
            }
        }
        report.collections["actions"] = actionSources

        // Ignore is a union: record source per selector/combined list.
        for candidate in candidates {
            for selector in candidate.body.ignore where report.ignoreSources[selector] == nil {
                report.ignoreSources[selector] = candidate.source
            }
        }

        // Replay effective merge for verification (never mutates runtime state).
        var replayed: DesireProtocol?
        if let pageNative {
            if let adapterProtocol {
                replayed = DesireProtocol.merged(site: adapterProtocol, page: pageNative)
            } else {
                replayed = pageNative
            }
        } else if let adapterProtocol {
            replayed = adapterProtocol
        } else {
            replayed = effective
        }
        if let base = replayed {
            replayed = DesireProtocol.merged(
                site: siteProtocol, page: base,
                frames: frames.prefix(maxFrames).map { ($0.url, $0.declaration) })
        } else if let siteProtocol {
            replayed = siteProtocol
        }
        if var merged = replayed, merged.profile == nil, let pageMapProfile, !pageMapProfile.isEmpty {
            merged.profile = pageMapProfile
            replayed = merged
        }
        if var effective, let replayed {
            var lhs = replayed
            lhs.revisedAt = nil
            effective.revisedAt = nil
            report.verified = lhs == effective
        } else if effective == nil && replayed == nil {
            report.verified = true
        } else {
            report.verified = false
        }
        return report
    }

    static func bridgeJSON(_ report: Report) -> [String: Any] {
        var fields: [String: String] = [:]
        for (key, value) in report.fields { fields[key] = value }
        var collections: [String: [String: String]] = [:]
        for (name, map) in report.collections {
            var out: [String: String] = [:]
            for (key, value) in map { out[key] = value }
            collections[name] = out
        }
        let shadows: [[String: Any]] = report.shadowed.map { shadow in
            ["collection": shadow.collection, "key": shadow.key,
             "winner": shadow.winner, "loser": shadow.loser,
             "sameValue": shadow.sameValue]
        }
        let adapters: [[String: Any]] = report.adapterCandidates.map { candidate in
            var row: [String: Any] = [
                "name": candidate.name, "enabled": candidate.enabled,
                "autoDisabled": candidate.autoDisabled, "selected": candidate.selected,
            ]
            if let version = candidate.version { row["version"] = version }
            return row
        }
        let frames: [[String: Any]] = report.frames.map { frame in
            var row: [String: Any] = ["url": frame.url]
            if let layer = frame.layer { row["layer"] = layer }
            return row
        }
        var out: [String: Any] = [
            "verified": report.verified,
            "adapterCandidates": adapters,
            "frames": frames,
            "fields": fields,
            "collections": collections,
            "ignore": report.ignoreSources,
            "shadowed": shadows,
            "shadowedTruncated": report.shadowedTruncated,
            "warnings": report.warnings,
        ]
        if let layer = report.pageLayer { out["pageLayer"] = layer }
        if let applied = report.adapterApplied { out["adapterApplied"] = applied }
        if let version = report.adapterVersion { out["adapterVersion"] = version }
        if let current = report.adapterCurrent { out["adapterCurrent"] = current }
        return out
    }
}
