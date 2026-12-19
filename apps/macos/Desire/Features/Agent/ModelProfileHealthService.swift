import Foundation

/// 模型服务档案健康检查服务（v0.9.42 A-13）：只读诊断，不改档案/active/fallback/bypass/Keychain。
@MainActor
enum ModelProfileHealthService {
    private struct ProbeTask: Sendable {
        var profileID: UUID
        var fingerprint: String
        var endpoint: String
        var model: String
        var apiKey: String
        var headers: [String: String]
        var anthropic: Bool
        var timeout: TimeInterval
    }

    private static var checking = false

    static var isChecking: Bool { checking }

    private static func failure(_ code: String) -> [String: Any] {
        ["ok": false, "code": code, "error": "Error: \(code)"]
    }

    static func payload(store: AgentPreferenceStore, now: Date = Date()) -> [String: Any] {
        let stored = Dictionary(
            uniqueKeysWithValues: ModelProfileHealthStore.shared.snapshots.map { ($0.profileID, $0) })
        let activeID = store.activeProfileID ?? store.profiles.first?.id
        var rows: [[String: Any]] = []
        var counts: [String: Int] = [:]
        for profile in store.profiles {
            let hasKey = store.hasKeyByProfile[profile.id] ?? false
            if let snapshot = stored[profile.id] {
                let row = ModelProfileHealthCore.bridgeJSON(
                    snapshot: snapshot, profile: profile, hasKey: hasKey,
                    activeID: activeID, fallbackID: store.fallbackProfileID,
                    bypassID: store.bypassProfileID, now: now)
                rows.append(row)
                counts[snapshot.category.rawValue, default: 0] += 1
            } else {
                let fingerprint = ModelProfileHealthCore.fingerprint(profile: profile, hasKey: hasKey)
                let row: [String: Any] = [
                    "profileID": profile.id.uuidString,
                    "name": profile.name,
                    "host": profile.host,
                    "model": profile.model,
                    "format": profile.format.rawValue,
                    "hasKey": hasKey,
                    "active": activeID == profile.id,
                    "fallback": store.fallbackProfileID == profile.id,
                    "bypass": store.bypassProfileID == profile.id,
                    "fingerprint": fingerprint,
                    "category": ModelProfileHealthCore.Category.unchecked.rawValue,
                    "stale": false,
                ]
                rows.append(row)
                counts[ModelProfileHealthCore.Category.unchecked.rawValue, default: 0] += 1
            }
        }
        return [
            "ok": true,
            "results": rows,
            "summary": counts,
            "checking": checking,
            "loadWarning": ModelProfileHealthStore.shared.loadWarning ?? NSNull(),
        ]
    }

    static func check(profileIDs: [UUID]? = nil, timeoutRaw: Double? = nil,
                      store: AgentPreferenceStore, now: Date = Date()) async -> [String: Any] {
        guard !checking else { return failure("check-in-progress") }
        guard !store.profiles.isEmpty else { return failure("profiles-empty") }
        let timeout: TimeInterval = min(
            max(timeoutRaw ?? ModelProfileHealthCore.defaultTimeout,
                ModelProfileHealthCore.timeoutRange.lowerBound),
            ModelProfileHealthCore.timeoutRange.upperBound)
        var selected = store.profiles
        if let profileIDs {
            guard !profileIDs.isEmpty else { return failure("profiles-empty") }
            let known = Set(store.profiles.map(\.id))
            guard profileIDs.allSatisfy({ known.contains($0) }) else {
                return failure("profile-not-found")
            }
            let wanted = Set(profileIDs)
            selected = store.profiles.filter { wanted.contains($0.id) }
        }
        selected = Array(selected.prefix(ModelProfileHealthCore.maxCheckProfiles))
        checking = true
        defer { checking = false }

        var results: [ModelProfileHealthCore.ProfileSnapshot] = []
        var tasks: [ProbeTask] = []
        for profile in selected {
            let key = store.loadAPIKey(profileID: profile.id, interactive: false) ?? ""
            let hasKey = !key.isEmpty || (store.hasKeyByProfile[profile.id] ?? false)
            let issues = ModelProfileHealthCore.configIssues(
                profile: profile, hasKey: hasKey, allProfiles: store.profiles)
            let fingerprint = ModelProfileHealthCore.fingerprint(profile: profile, hasKey: hasKey)
            if issues.contains(where: { $0.code == "missing-key" }) {
                results.append(.init(profileID: profile.id, fingerprint: fingerprint,
                                     hasKey: false, category: .missingKey,
                                     httpStatus: nil, latencyMs: nil, checkedAt: now))
                continue
            }
            if issues.contains(where: { $0.code == "invalid-endpoint" || $0.code == "missing-model" }) {
                results.append(.init(profileID: profile.id, fingerprint: fingerprint,
                                     hasKey: hasKey, category: .invalidConfig,
                                     httpStatus: nil, latencyMs: nil, checkedAt: now))
                continue
            }
            tasks.append(ProbeTask(
                profileID: profile.id, fingerprint: fingerprint,
                endpoint: profile.endpoint, model: profile.model,
                apiKey: key, headers: profile.headers,
                anthropic: profile.format == .anthropic, timeout: timeout))
        }

        var index = 0
        while index < tasks.count {
            let end = min(index + ModelProfileHealthCore.maxConcurrent, tasks.count)
            let chunk = Array(tasks[index..<end])
            await withTaskGroup(of: ModelProfileHealthCore.ProfileSnapshot.self) { group in
                for task in chunk {
                    group.addTask {
                        await Self.probe(task, checkedAt: now)
                    }
                }
                for await snapshot in group {
                    results.append(snapshot)
                }
            }
            index = end
        }

        let existingIDs = Set(store.profiles.map(\.id))
        var merged = Dictionary(
            uniqueKeysWithValues: ModelProfileHealthStore.shared.snapshots.map { ($0.profileID, $0) })
        for result in results { merged[result.profileID] = result }
        let snapshots = ModelProfileHealthCore.prune(Array(merged.values), existingIDs: existingIDs)
        guard ModelProfileHealthStore.shared.replace(snapshots, existingIDs: existingIDs) else {
            return failure("write-failed")
        }
        var out = payload(store: store, now: now)
        out["checked"] = results.count
        out["startedAt"] = now.timeIntervalSince1970
        out["finishedAt"] = now.timeIntervalSince1970
        return out
    }

    nonisolated private static func probe(_ task: ProbeTask,
                                          checkedAt: Date) async -> ModelProfileHealthCore.ProfileSnapshot {
        let outcome = await AIConnectivity.probeChatOutcome(
            endpoint: task.endpoint, model: task.model,
            apiKey: task.apiKey.isEmpty ? nil : task.apiKey,
            timeout: task.timeout,
            opencodeSessionHeader: task.endpoint.contains("opencode"),
            extraHeaders: task.headers, anthropic: task.anthropic)
        let category: ModelProfileHealthCore.Category
        if let failure = outcome.failure {
            switch failure {
            case .timeout: category = ModelProfileHealthCore.classify(failure: .timeout)
            case .network: category = ModelProfileHealthCore.classify(failure: .network)
            case .invalidResponse: category = ModelProfileHealthCore.classify(failure: .invalidResponse)
            case .invalidEndpoint: category = ModelProfileHealthCore.classify(failure: .invalidEndpoint)
            }
        } else if let status = outcome.httpStatus {
            category = ModelProfileHealthCore.classify(httpStatus: status)
        } else {
            category = .unknown
        }
        return ModelProfileHealthCore.ProfileSnapshot(
            profileID: task.profileID, fingerprint: task.fingerprint,
            hasKey: true, category: category,
            httpStatus: outcome.httpStatus, latencyMs: outcome.latencyMs,
            checkedAt: checkedAt)
    }
}
