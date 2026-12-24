import Foundation

/// DPP Studio 草稿服务（v0.9.45 F-16）：本地草稿 load/list/save/discard/diff。
///
/// 只读写 `StorageRoot/dpp-studio-drafts/` 与只读查询 `DPPAdapterStore.shared.adapters`
/// 做差异/底稿指纹比较；**绝不**调用 `adapters.saveDraft`、启用、安装或页面预览。
@MainActor
enum DPPStudioDraftService {
    struct ServiceError: Error, Equatable {
        var code: String
        var issues: [String] = []
        var diagnostics: [DPPStudioValidationCore.Diagnostic] = []
    }

    private static func invalidInput() -> ServiceError { ServiceError(code: "invalid-input") }
    private static func invalidKey() -> ServiceError { ServiceError(code: "invalid-key") }
    private static func map(_ error: DPPStudioDraftStore.StoreError) -> ServiceError {
        ServiceError(code: error.code)
    }

    // MARK: - Typed operations

    static func loadDraft(baseName: String, initialHost: String) -> DPPStudioDraftCore.Draft? {
        let key = DPPStudioDraftCore.draftKey(baseName: baseName, initialHost: initialHost)
        return try? loadDraft(key: key)
    }

    static func loadDraft(for baseAdapter: DPPAdapter?, initialHost: String?) -> DPPStudioDraftCore.Draft? {
        loadDraft(baseName: baseAdapter?.name ?? "", initialHost: initialHost ?? "")
    }

    static func loadDraft(key: String) throws -> DPPStudioDraftCore.Draft {
        try loadDetail(key: key).draft
    }

    static func loadDetail(key: String) throws -> DPPStudioDraftStore.LoadedDraft {
        guard DPPStudioDraftCore.validKey(key) else { throw invalidKey() }
        switch DPPStudioDraftStore.detail(key: key) {
        case .success(let loaded): return loaded
        case .failure(let error): throw map(error)
        }
    }

    @discardableResult
    static func saveDraft(baseName: String, initialHost: String,
                          baseFingerprint: String?, name: String, hostsRaw: String,
                          pathPrefixesRaw: String, notes: String, protocolText: String,
                          downloadEnabled: Bool, downloadText: String,
                          now: Date = Date()) throws -> DPPStudioDraftCore.Draft {
        let draft = DPPStudioDraftCore.make(
            baseName: baseName, initialHost: initialHost,
            baseFingerprint: baseFingerprint, name: name, hostsRaw: hostsRaw,
            pathPrefixesRaw: pathPrefixesRaw, notes: notes, protocolText: protocolText,
            downloadEnabled: downloadEnabled, downloadText: downloadText, now: now)
        _ = try saveDraft(draft)
        return draft
    }

    @discardableResult
    static func saveDraft(_ draft: DPPStudioDraftCore.Draft) throws -> DPPStudioDraftCore.DraftMeta {
        if let failure = DPPStudioDraftCore.validationFailure(draft) {
            throw ServiceError(code: failure)
        }
        switch DPPStudioDraftStore.save(draft) {
        case .success(let meta): return meta
        case .failure(let error): throw map(error)
        }
    }

    static func discard(key: String) throws {
        guard DPPStudioDraftCore.validKey(key) else { throw invalidKey() }
        switch DPPStudioDraftStore.remove(key: key) {
        case .success: return
        case .failure(let error): throw map(error)
        }
    }

    static func resolveInstalled(name: String?) -> DPPAdapter? {
        let trimmed = (name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return DPPAdapterStore.shared.adapters.first { $0.name == trimmed }
    }

    static func diff(key: String, installedAdapter: DPPAdapter? = nil,
                     installedName: String? = nil) throws -> DPPStudioDraftCore.DraftDiffResult {
        let draft = try loadDraft(key: key)
        let lookupName: String? = {
            let explicit = (installedName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !explicit.isEmpty { return explicit }
            let base = draft.baseName.trimmingCharacters(in: .whitespacesAndNewlines)
            return base.isEmpty ? nil : base
        }()
        let installed = installedAdapter ?? resolveInstalled(name: lookupName)
        return DPPStudioDraftCore.diff(
            draft: draft, installed: installed, installedName: lookupName)
    }

    // MARK: - Bridge payloads

    static func failurePayload(_ error: ServiceError) -> [String: Any] {
        var out: [String: Any] = [
            "ok": false, "code": error.code, "error": "Error: \(error.code)",
        ]
        if !error.issues.isEmpty { out["issues"] = error.issues }
        if !error.diagnostics.isEmpty {
            out["diagnostics"] = error.diagnostics.map(\.bridgeJSON)
        }
        return out
    }

    static func failurePayload(_ code: String) -> [String: Any] {
        failurePayload(ServiceError(code: code))
    }

    private static func namedJSON(_ diff: DPPAdapterHistoryDiffCore.NamedDiff) -> [String: Any] {
        [
            "added": diff.added, "removed": diff.removed,
            "changed": diff.changed, "truncated": diff.truncated,
        ]
    }

    private static func fieldsJSON(_ fields: [DPPAdapterHistoryDiffCore.FieldChange]) -> [[String: Any]] {
        fields.map { ["field": $0.field, "before": $0.before, "after": $0.after] }
    }

    private static func riskJSON(_ flag: DPPAdapterHistoryDiffCore.RiskFlag) -> [String: Any] {
        ["code": flag.code, "severity": flag.severity, "detail": flag.detail]
    }

    private static func metaJSON(_ meta: DPPStudioDraftCore.DraftMeta,
                                 baseChanged: Bool) -> [String: Any] {
        var out: [String: Any] = [
            "key": meta.key,
            "baseName": meta.baseName,
            "initialHost": meta.initialHost,
            "name": meta.name,
            "hosts": meta.hosts,
            "updatedAt": meta.updatedAt.timeIntervalSince1970,
            "updatedAtISO": DPPStudioDraftCore.isoString(from: meta.updatedAt),
            "bytes": meta.bytes,
            "contentHash": meta.contentHash,
            "baseChanged": baseChanged,
        ]
        if let fingerprint = meta.baseFingerprint { out["baseFingerprint"] = fingerprint }
        return out
    }

    private static func draftJSON(_ draft: DPPStudioDraftCore.Draft, bytes: Int,
                                  baseChanged: Bool) -> [String: Any] {
        var out: [String: Any] = [
            "schema": draft.schema,
            "key": draft.key,
            "baseName": draft.baseName,
            "initialHost": draft.initialHost,
            "name": draft.name,
            "hostsRaw": draft.hostsRaw,
            "pathPrefixesRaw": draft.pathPrefixesRaw,
            "notes": draft.notes,
            "protocolText": draft.protocolText,
            "downloadEnabled": draft.downloadEnabled,
            "downloadText": draft.downloadText,
            "updatedAt": draft.updatedAt.timeIntervalSince1970,
            "updatedAtISO": DPPStudioDraftCore.isoString(from: draft.updatedAt),
            "contentHash": draft.contentHash,
            "bytes": bytes,
            "hosts": DPPStudioDraftCore.hostList(draft.hostsRaw),
            "baseChanged": baseChanged,
        ]
        if let fingerprint = draft.baseFingerprint {
            out["baseFingerprint"] = fingerprint
        }
        return out
    }

    static func bridgeList() -> [String: Any] {
        let listed = DPPStudioDraftStore.list()
        let rows: [[String: Any]] = listed.metas.map { meta in
            let installed = resolveInstalled(name: meta.baseName)
            let changed = DPPStudioDraftCore.baseChanged(
                baseFingerprint: meta.baseFingerprint, installed: installed)
            return metaJSON(meta, baseChanged: changed)
        }
        var out: [String: Any] = [
            "ok": true, "count": rows.count, "drafts": rows,
        ]
        if let warning = listed.warning {
            out["loadWarning"] = warning
            out["skipped"] = listed.skipped
        }
        return out
    }

    static func bridgeDetail(key: String) -> [String: Any] {
        guard DPPStudioDraftCore.validKey(key) else {
            return failurePayload("invalid-key")
        }
        do {
            let loaded = try loadDetail(key: key)
            let installed = resolveInstalled(name: loaded.draft.baseName)
            let changed = DPPStudioDraftCore.baseChanged(
                baseFingerprint: loaded.draft.baseFingerprint, installed: installed)
            var out = draftJSON(loaded.draft, bytes: loaded.bytes, baseChanged: changed)
            out["ok"] = true
            return out
        } catch let error as ServiceError {
            return failurePayload(error)
        } catch {
            return failurePayload("store-failed")
        }
    }

    // MARK: - Bridge save / discard / diff

    private static func optionalString(_ body: [String: Any], _ key: String) throws -> String? {
        guard let raw = body[key], !(raw is NSNull) else { return nil }
        guard let value = raw as? String else { throw invalidInput() }
        return value
    }

    private static func requiredString(_ body: [String: Any], _ key: String,
                                       default fallback: String) throws -> String {
        guard let raw = body[key], !(raw is NSNull) else { return fallback }
        guard let value = raw as? String else { throw invalidInput() }
        return value
    }

    private static func optionalBool(_ body: [String: Any], _ key: String,
                                     default fallback: Bool) throws -> Bool {
        guard let raw = body[key], !(raw is NSNull) else { return fallback }
        guard let value = raw as? Bool else { throw invalidInput() }
        return value
    }

    private static func arrayString(_ body: [String: Any], _ key: String) throws -> String? {
        guard let raw = body[key], !(raw is NSNull) else { return nil }
        guard let values = raw as? [String] else { throw invalidInput() }
        return values.joined(separator: ", ")
    }

    private static func jsonObjectString(_ body: [String: Any], _ key: String) throws -> String? {
        guard let raw = body[key], !(raw is NSNull) else { return nil }
        guard JSONSerialization.isValidJSONObject(raw),
              let data = try? JSONSerialization.data(
                withJSONObject: raw, options: [.sortedKeys, .withoutEscapingSlashes]),
              let text = String(data: data, encoding: .utf8) else {
            throw invalidInput()
        }
        return text
    }

    static func bridgeSave(_ body: [String: Any]) -> [String: Any] {
        do {
            let rawKey: String?
            if let raw = body["key"], !(raw is NSNull) {
                guard let value = raw as? String else { throw invalidInput() }
                guard DPPStudioDraftCore.validKey(value) else {
                    throw ServiceError(code: "invalid-key")
                }
                rawKey = value
            } else {
                rawKey = nil
            }

            var existing: DPPStudioDraftCore.Draft?
            if let key = rawKey {
                switch DPPStudioDraftStore.detail(key: key) {
                case .success(let loaded):
                    existing = loaded.draft
                case .failure(let error):
                    if error == .storeFailed { throw ServiceError(code: "store-failed") }
                    existing = nil
                }
            }

            let bodyBaseName = try optionalString(body, "baseName")
            let bodyInitialHost = try optionalString(body, "initialHost")
            let baseName: String
            let initialHost: String
            let key: String
            if let rawKey {
                baseName = bodyBaseName ?? existing?.baseName ?? ""
                initialHost = bodyInitialHost ?? existing?.initialHost ?? ""
                guard DPPStudioDraftCore.draftKey(
                    baseName: baseName, initialHost: initialHost) == rawKey else {
                    throw ServiceError(code: "invalid-key")
                }
                key = rawKey
            } else {
                baseName = bodyBaseName ?? ""
                initialHost = bodyInitialHost ?? ""
                key = DPPStudioDraftCore.draftKey(
                    baseName: baseName, initialHost: initialHost)
                if existing == nil {
                    switch DPPStudioDraftStore.detail(key: key) {
                    case .success(let loaded): existing = loaded.draft
                    case .failure(let error):
                        if error == .storeFailed { throw ServiceError(code: "store-failed") }
                        existing = nil
                    }
                }
            }

            let baseFingerprint: String?
            if body.keys.contains("baseFingerprint") {
                if body["baseFingerprint"] is NSNull {
                    baseFingerprint = nil
                } else if let raw = body["baseFingerprint"] as? String {
                    baseFingerprint = raw.isEmpty ? nil : raw
                } else {
                    throw invalidInput()
                }
            } else if let existing, existing.key == key {
                baseFingerprint = existing.baseFingerprint
            } else if let installed = resolveInstalled(name: baseName) {
                baseFingerprint = DPPStudioDraftCore.canonicalFingerprint(adapter: installed)
            } else {
                baseFingerprint = nil
            }

            let current = (existing?.key == key) ? existing : nil
            let name = try requiredString(body, "name", default: current?.name ?? "")
            let hostsRaw: String
            if body.keys.contains("hostsRaw") {
                hostsRaw = try requiredString(body, "hostsRaw", default: "")
            } else if body.keys.contains("hosts") {
                hostsRaw = try arrayString(body, "hosts") ?? ""
            } else {
                hostsRaw = current?.hostsRaw ?? ""
            }
            let pathPrefixesRaw: String
            if body.keys.contains("pathPrefixesRaw") {
                pathPrefixesRaw = try requiredString(body, "pathPrefixesRaw", default: "")
            } else if body.keys.contains("pathPrefixes") {
                pathPrefixesRaw = try arrayString(body, "pathPrefixes") ?? ""
            } else {
                pathPrefixesRaw = current?.pathPrefixesRaw ?? ""
            }
            let notes = try requiredString(body, "notes", default: current?.notes ?? "")

            let protocolText: String
            if body.keys.contains("protocolText") {
                protocolText = try requiredString(body, "protocolText", default: "")
            } else if body.keys.contains("protocol") {
                protocolText = try jsonObjectString(body, "protocol") ?? ""
            } else {
                protocolText = current?.protocolText ?? ""
            }

            let downloadEnabled = try optionalBool(
                body, "downloadEnabled", default: current?.downloadEnabled ?? false)
            let downloadText: String
            if body.keys.contains("downloadText") {
                downloadText = try requiredString(body, "downloadText", default: "")
            } else if body.keys.contains("downloadRules") {
                downloadText = try jsonObjectString(body, "downloadRules") ?? "{}"
            } else {
                downloadText = current?.downloadText ?? "{}"
            }

            let draft = DPPStudioDraftCore.make(
                baseName: baseName, initialHost: initialHost,
                baseFingerprint: baseFingerprint, name: name, hostsRaw: hostsRaw,
                pathPrefixesRaw: pathPrefixesRaw, notes: notes,
                protocolText: protocolText, downloadEnabled: downloadEnabled,
                downloadText: downloadText)
            let meta = try saveDraft(draft)
            let installed = resolveInstalled(name: baseName)
            let changed = DPPStudioDraftCore.baseChanged(
                baseFingerprint: draft.baseFingerprint, installed: installed)
            var out = metaJSON(meta, baseChanged: changed)
            out["ok"] = true
            return out
        } catch let error as ServiceError {
            return failurePayload(error)
        } catch {
            return failurePayload("store-failed")
        }
    }

    // MARK: - Draft library: compare + corrupt cleanup (v0.9.52 F-23)

    private static func serviceCode(_ error: DPPStudioDraftStore.StoreError) -> String {
        switch error {
        case .invalidKey: return "invalid-key"
        case .draftNotFound: return "draft-not-found"
        case .draftInvalid: return "draft-invalid"
        case .draftTooLarge: return "draft-too-large"
        case .tooManyDrafts: return "too-many-drafts"
        case .storeFailed: return "store-failed"
        }
    }

    /// Read-only diff between two local drafts (reuses adapter history diff; zero writes).
    static func compare(aKey: String, bKey: String) -> Result<[String: Any], ServiceError> {
        guard DPPStudioDraftCore.validKey(aKey), DPPStudioDraftCore.validKey(bKey) else {
            return .failure(ServiceError(code: "invalid-key"))
        }
        let a: DPPStudioDraftCore.Draft
        switch DPPStudioDraftStore.detail(key: aKey) {
        case .success(let loaded): a = loaded.draft
        case .failure(let error): return .failure(ServiceError(code: serviceCode(error)))
        }
        let b: DPPStudioDraftCore.Draft
        switch DPPStudioDraftStore.detail(key: bKey) {
        case .success(let loaded): b = loaded.draft
        case .failure(let error): return .failure(ServiceError(code: serviceCode(error)))
        }
        let result = DPPStudioDraftCore.draftToDraftDiff(a: a, b: b)
        var out: [String: Any] = [
            "ok": true,
            "aKey": result.aKey, "bKey": result.bKey,
            "aName": result.aName, "bName": result.bName,
            "protocolUnreadable": result.protocolUnreadable,
            "issues": result.protocolIssues,
            "riskFlags": result.riskFlags.map(riskJSON),
            "summary": result.changeSummary,
            "truncated": result.truncated,
        ]
        if let report = result.report {
            out["hosts"] = namedJSON(report.hosts)
            out["pathPrefixes"] = namedJSON(report.pathPrefixes)
            out["protocol"] = [
                "scalars": fieldsJSON(report.protocolScalars),
                "views": namedJSON(report.views),
                "pages": namedJSON(report.pages),
                "sections": namedJSON(report.sections),
                "signals": namedJSON(report.signals),
                "events": namedJSON(report.events),
                "auth": namedJSON(report.auth),
                "context": namedJSON(report.context),
                "actions": namedJSON(report.actions),
                "ignore": namedJSON(report.ignore),
            ]
            out["metadata"] = fieldsJSON(report.metadata)
            out["download"] = [
                "changed": report.downloadChanged,
                "fields": fieldsJSON(report.downloadFields),
            ]
        }
        return .success(out)
    }

    /// Remove only corrupt/invalid draft files under the draft store directory.
    /// Valid drafts and adapters are untouched (v0.9.52 F-23).
    static func cleanupCorrupt() -> Result<Int, ServiceError> {
        let fm = FileManager.default
        let dir = DPPStudioDraftStore.root
        guard let names = try? fm.contentsOfDirectory(atPath: dir.path) else { return .success(0) }
        var removed = 0
        for name in names.sorted() {
            guard name.hasSuffix(".json") else { continue }
            let key = String(name.dropLast(5))
            let url = dir.appendingPathComponent(name)
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue else { continue }
            var valid = false
            if DPPStudioDraftCore.validKey(key) {
                switch DPPStudioDraftStore.detail(key: key) {
                case .success: valid = true
                case .failure: valid = false
                }
            }
            if !valid {
                try? fm.removeItem(at: url)
                removed += 1
            }
        }
        return .success(removed)
    }

    static func bridgeDiscard(_ body: [String: Any]) -> [String: Any] {
        guard let raw = body["key"], !(raw is NSNull), let key = raw as? String else {
            return failurePayload("invalid-input")
        }
        guard DPPStudioDraftCore.validKey(key) else {
            return failurePayload("invalid-key")
        }
        guard (body["confirm"] as? Bool) == true else {
            return failurePayload("invalid-input")
        }
        do {
            try discard(key: key)
            return ["ok": true, "discarded": true, "key": key]
        } catch let error as ServiceError {
            return failurePayload(error)
        } catch {
            return failurePayload("store-failed")
        }
    }

    static func bridgeDiff(_ body: [String: Any]) -> [String: Any] {
        do {
            guard let rawKey = body["key"], !(rawKey is NSNull),
                  let key = rawKey as? String else {
                throw invalidInput()
            }
            guard DPPStudioDraftCore.validKey(key) else {
                throw ServiceError(code: "invalid-key")
            }
            let installedName = try optionalString(body, "installedName")
            let draft = try loadDraft(key: key)
            let explicitName = (installedName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let lookupName: String? = {
                if !explicitName.isEmpty { return explicitName }
                let base = draft.baseName.trimmingCharacters(in: .whitespacesAndNewlines)
                return base.isEmpty ? nil : base
            }()
            let installed = resolveInstalled(name: lookupName)
            let result = DPPStudioDraftCore.diff(
                draft: draft, installed: installed, installedName: lookupName)
            if result.protocolUnreadable {
                var payload: [String: Any] = [
                    "ok": false, "code": "protocol-unreadable",
                    "error": "Error: protocol-unreadable",
                    "key": key, "baseChanged": result.baseChanged,
                    "newAdapter": result.newAdapter, "protocolUnreadable": true,
                    "issues": result.protocolIssues,
                    "diagnostics": result.diagnostics.map(\.bridgeJSON),
                ]
                if let name = result.installedName { payload["installedName"] = name }
                return payload
            }
            var out: [String: Any] = [
                "ok": true,
                "key": result.key,
                "adapterName": result.adapterName,
                "baseChanged": result.baseChanged,
                "newAdapter": result.newAdapter,
                "protocolUnreadable": false,
                "downloadUnreadable": result.downloadUnreadable,
                "riskFlags": result.riskFlags.map(riskJSON),
                "truncated": result.report?.truncated ?? false,
            ]
            if let name = result.installedName { out["installedName"] = name }
            if let report = result.report {
                out["name"] = report.adapterName
                out["base"] = report.base
                out["baseLabel"] = report.baseLabel
                out["targetID"] = report.targetID
                out["targetLabel"] = report.targetLabel
                out["metadata"] = fieldsJSON(report.metadata)
                out["sourceURLChanged"] = report.sourceURLChanged
                out["hosts"] = namedJSON(report.hosts)
                out["pathPrefixes"] = namedJSON(report.pathPrefixes)
                out["protocol"] = [
                    "scalars": fieldsJSON(report.protocolScalars),
                    "views": namedJSON(report.views),
                    "pages": namedJSON(report.pages),
                    "sections": namedJSON(report.sections),
                    "signals": namedJSON(report.signals),
                    "events": namedJSON(report.events),
                    "auth": namedJSON(report.auth),
                    "context": namedJSON(report.context),
                    "actions": namedJSON(report.actions),
                    "ignore": namedJSON(report.ignore),
                ]
                out["download"] = [
                    "changed": report.downloadChanged,
                    "fields": fieldsJSON(report.downloadFields),
                ]
                out["summary"] = DPPStudioDraftCore.changeSummary(report)
                if let version = report.baseVersion { out["baseVersion"] = version }
                if let version = report.targetVersion { out["targetVersion"] = version }
            } else if let validation = result.validation {
                out["validation"] = validation.bridgeJSON
            }
            return out
        } catch let error as ServiceError {
            return failurePayload(error)
        } catch {
            return failurePayload("store-failed")
        }
    }
}
