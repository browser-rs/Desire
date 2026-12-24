import CryptoKit
import Foundation

/// DPP Studio 本地草稿纯逻辑（v0.9.45 F-16，Foundation-only 进 harness）。
///
/// 草稿只保存编辑态字段（name/hosts/pathPrefixes/notes/protocol/download），
/// 键由 `baseName|initialHost` 规范化后 SHA-256；不读写存储、不联网、不执行
/// 任何适配器保存/安装/启用，也不恢复验证时间戳。
nonisolated enum DPPStudioDraftCore {
    static let schema = "dpp-studio-draft/1"
    static let maxDrafts = 20
    static let maxDraftBytes = 1_048_576
    static let maxNotesBytes = 8_192
    static let maxTextBytes = 409_600
    static let maxRawFieldBytes = 8_192
    static let maxNameLength = 80
    static let loadWarning = "partial-draft-store"

    // MARK: - Draft

    struct Draft: Codable, Equatable, Sendable {
        var schema: String
        var key: String
        var baseName: String
        var initialHost: String
        var baseFingerprint: String?
        var name: String
        var hostsRaw: String
        var pathPrefixesRaw: String
        var notes: String
        var protocolText: String
        var downloadEnabled: Bool
        var downloadText: String
        var updatedAt: Date
        var contentHash: String

        init(schema: String = DPPStudioDraftCore.schema,
             key: String,
             baseName: String,
             initialHost: String,
             baseFingerprint: String?,
             name: String,
             hostsRaw: String,
             pathPrefixesRaw: String,
             notes: String,
             protocolText: String,
             downloadEnabled: Bool,
             downloadText: String,
             updatedAt: Date,
             contentHash: String) {
            self.schema = schema
            self.key = key
            self.baseName = baseName
            self.initialHost = initialHost
            self.baseFingerprint = baseFingerprint
            self.name = name
            self.hostsRaw = hostsRaw
            self.pathPrefixesRaw = pathPrefixesRaw
            self.notes = notes
            self.protocolText = protocolText
            self.downloadEnabled = downloadEnabled
            self.downloadText = downloadText
            self.updatedAt = updatedAt
            self.contentHash = contentHash
        }

        private enum CodingKeys: String, CodingKey {
            case schema, key, baseName, initialHost, baseFingerprint, name, hostsRaw,
                 pathPrefixesRaw, notes, protocolText, downloadEnabled, downloadText,
                 updatedAt, contentHash
        }

        /// 手写解码：所有键 `decodeIfPresent`，旧/未来字段缺键不整份失败；是否
        /// 有效由 `validate` 判定（损坏草稿由 Store 跳过而不是崩溃）。
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            schema = try c.decodeIfPresent(String.self, forKey: .schema) ?? ""
            key = try c.decodeIfPresent(String.self, forKey: .key) ?? ""
            baseName = try c.decodeIfPresent(String.self, forKey: .baseName) ?? ""
            initialHost = try c.decodeIfPresent(String.self, forKey: .initialHost) ?? ""
            baseFingerprint = try c.decodeIfPresent(String.self, forKey: .baseFingerprint)
            name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
            hostsRaw = try c.decodeIfPresent(String.self, forKey: .hostsRaw) ?? ""
            pathPrefixesRaw = try c.decodeIfPresent(String.self, forKey: .pathPrefixesRaw) ?? ""
            notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
            protocolText = try c.decodeIfPresent(String.self, forKey: .protocolText) ?? ""
            downloadEnabled = try c.decodeIfPresent(Bool.self, forKey: .downloadEnabled) ?? false
            downloadText = try c.decodeIfPresent(String.self, forKey: .downloadText) ?? ""
            let rawDate = try c.decodeIfPresent(String.self, forKey: .updatedAt) ?? ""
            updatedAt = DPPStudioDraftCore.date(fromISO: rawDate) ?? Date.distantPast
            contentHash = try c.decodeIfPresent(String.self, forKey: .contentHash) ?? ""
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(schema, forKey: .schema)
            try c.encode(key, forKey: .key)
            try c.encode(baseName, forKey: .baseName)
            try c.encode(initialHost, forKey: .initialHost)
            try c.encodeIfPresent(baseFingerprint, forKey: .baseFingerprint)
            try c.encode(name, forKey: .name)
            try c.encode(hostsRaw, forKey: .hostsRaw)
            try c.encode(pathPrefixesRaw, forKey: .pathPrefixesRaw)
            try c.encode(notes, forKey: .notes)
            try c.encode(protocolText, forKey: .protocolText)
            try c.encode(downloadEnabled, forKey: .downloadEnabled)
            try c.encode(downloadText, forKey: .downloadText)
            try c.encode(DPPStudioDraftCore.isoString(from: updatedAt), forKey: .updatedAt)
            try c.encode(contentHash, forKey: .contentHash)
        }
    }

    struct DraftMeta: Equatable, Sendable {
        var key: String
        var baseName: String
        var initialHost: String
        var baseFingerprint: String?
        var name: String
        var hosts: [String]
        var updatedAt: Date
        var bytes: Int
        var contentHash: String
    }

    struct DraftDiffResult: Equatable, Sendable {
        var key: String
        var adapterName: String
        var baseChanged: Bool
        var newAdapter: Bool
        var installedName: String?
        var protocolUnreadable: Bool
        var protocolIssues: [String]
        var diagnostics: [DPPStudioValidationCore.Diagnostic]
        var validation: DPPStudioValidationCore.Report?
        var report: DPPAdapterHistoryDiffCore.Report?
        var riskFlags: [DPPAdapterHistoryDiffCore.RiskFlag]
        var downloadUnreadable: Bool
    }

    // MARK: - Dates / hashing

    private static func fractionalFormatter() -> ISO8601DateFormatter {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        return formatter
    }

    private static func plainFormatter() -> ISO8601DateFormatter {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        return formatter
    }

    static func normalizeDate(_ date: Date) -> Date {
        Date(timeIntervalSince1970: (date.timeIntervalSince1970 * 1000).rounded() / 1000)
    }

    static func isoString(from date: Date) -> String {
        fractionalFormatter().string(from: normalizeDate(date))
    }

    static func date(fromISO text: String) -> Date? {
        guard !text.isEmpty else { return nil }
        if let date = fractionalFormatter().date(from: text) {
            return normalizeDate(date)
        }
        if let date = plainFormatter().date(from: text) {
            return normalizeDate(date)
        }
        return nil
    }

    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func validKey(_ key: String) -> Bool {
        guard key.count == 64 else { return false }
        return key.unicodeScalars.allSatisfy {
            ($0.value >= 48 && $0.value <= 57) || ($0.value >= 97 && $0.value <= 102)
        }
    }

    static func normalizedLineEndings(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
    }

    // MARK: - Key

    /// 归一化草稿键：`lowercased(trim(baseName)) + "|" + lowercased(trim(initialHost))`
    /// 的 SHA-256；两者都空时哈希 `"new"`。
    static func draftKey(baseName: String, initialHost: String) -> String {
        let base = baseName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let host = initialHost.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let input = (base.isEmpty && host.isEmpty) ? "new" : "\(base)|\(host)"
        return sha256Hex(Data(input.utf8))
    }

    // MARK: - Content hash / make / codec

    private struct CanonicalContent: Encodable {
        var baseName: String
        var initialHost: String
        var name: String
        var hostsRaw: String
        var pathPrefixesRaw: String
        var notes: String
        var protocolText: String
        var downloadEnabled: Bool
        var downloadText: String
    }

    /// 可编辑内容哈希：换行统一 `\n`，排除 `updatedAt`/`baseFingerprint`（底稿
    /// 变化由 `baseChanged` 单独表达）。
    static func contentHash(baseName: String, initialHost: String, name: String,
                            hostsRaw: String, pathPrefixesRaw: String, notes: String,
                            protocolText: String, downloadEnabled: Bool,
                            downloadText: String) -> String {
        let content = CanonicalContent(
            baseName: normalizedLineEndings(baseName)
                .trimmingCharacters(in: .whitespacesAndNewlines),
            initialHost: normalizedLineEndings(initialHost)
                .trimmingCharacters(in: .whitespacesAndNewlines),
            name: normalizedLineEndings(name)
                .trimmingCharacters(in: .whitespacesAndNewlines),
            hostsRaw: normalizedLineEndings(hostsRaw),
            pathPrefixesRaw: normalizedLineEndings(pathPrefixesRaw),
            notes: normalizedLineEndings(notes),
            protocolText: normalizedLineEndings(protocolText),
            downloadEnabled: downloadEnabled,
            downloadText: normalizedLineEndings(downloadText))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(content) else { return "" }
        return sha256Hex(data)
    }

    static func make(baseName: String, initialHost: String, baseFingerprint: String?,
                     name: String, hostsRaw: String, pathPrefixesRaw: String,
                     notes: String, protocolText: String, downloadEnabled: Bool,
                     downloadText: String, now: Date = Date()) -> Draft {
        let base = baseName.trimmingCharacters(in: .whitespacesAndNewlines)
        let host = initialHost.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let hosts = normalizedLineEndings(hostsRaw)
        let paths = normalizedLineEndings(pathPrefixesRaw)
        let cleanNotes = normalizedLineEndings(notes)
        let proto = normalizedLineEndings(protocolText)
        let download = normalizedLineEndings(downloadText)
        let key = draftKey(baseName: base, initialHost: host)
        let hash = contentHash(
            baseName: base, initialHost: host, name: cleanName, hostsRaw: hosts,
            pathPrefixesRaw: paths, notes: cleanNotes, protocolText: proto,
            downloadEnabled: downloadEnabled, downloadText: download)
        return Draft(
            key: key, baseName: base, initialHost: host,
            baseFingerprint: baseFingerprint, name: cleanName, hostsRaw: hosts,
            pathPrefixesRaw: paths, notes: cleanNotes, protocolText: proto,
            downloadEnabled: downloadEnabled, downloadText: download,
            updatedAt: normalizeDate(now), contentHash: hash)
    }

    static func encode(_ draft: Draft) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try? encoder.encode(draft)
    }

    static func decode(_ data: Data) -> Draft? {
        try? JSONDecoder().decode(Draft.self, from: data)
    }

    // MARK: - Validation / limits

    /// 返回错误码（`draft-too-large` / `draft-invalid`）或 nil。协议/下载文本允许
    /// 半截编辑（可解析性由 diff 报 `protocol-unreadable`），只卡结构与大小。
    static func validationFailure(_ draft: Draft) -> String? {
        guard draft.schema == schema else { return "draft-invalid" }
        guard validKey(draft.key),
              draft.key == draftKey(baseName: draft.baseName, initialHost: draft.initialHost) else {
            return "draft-invalid"
        }
        let trimmedName = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedName.count <= maxNameLength else { return "draft-invalid" }
        guard draft.baseName.count <= 256, draft.initialHost.count <= 256 else {
            return "draft-invalid"
        }
        guard draft.hostsRaw.utf8.count <= maxRawFieldBytes,
              draft.pathPrefixesRaw.utf8.count <= maxRawFieldBytes else {
            return "draft-too-large"
        }
        guard draft.notes.utf8.count <= maxNotesBytes,
              draft.protocolText.utf8.count <= maxTextBytes,
              draft.downloadText.utf8.count <= maxTextBytes else {
            return "draft-too-large"
        }
        let expected = contentHash(
            baseName: draft.baseName, initialHost: draft.initialHost, name: draft.name,
            hostsRaw: draft.hostsRaw, pathPrefixesRaw: draft.pathPrefixesRaw,
            notes: draft.notes, protocolText: draft.protocolText,
            downloadEnabled: draft.downloadEnabled, downloadText: draft.downloadText)
        guard draft.contentHash == expected else { return "draft-invalid" }
        return nil
    }

    static func meta(for draft: Draft, bytes: Int) -> DraftMeta {
        DraftMeta(
            key: draft.key, baseName: draft.baseName, initialHost: draft.initialHost,
            baseFingerprint: draft.baseFingerprint, name: draft.name,
            hosts: hostList(draft.hostsRaw), updatedAt: draft.updatedAt,
            bytes: bytes, contentHash: draft.contentHash)
    }

    // MARK: - Field lists

    static func hostList(_ raw: String) -> [String] {
        raw.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }
    }

    static func pathList(_ raw: String) -> [String] {
        raw.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    // MARK: - Installed fingerprint / comparison

    private struct InstalledFingerprintInput: Encodable {
        var name: String
        var hosts: [String]
        var pathPrefixes: [String]
        var notes: String
        var protocolBody: DesireProtocol
        var download: DPPDownloadRules?
    }

    /// 已安装适配器稳定指纹：name/hosts/pathPrefixes/notes/protocol JSON/download
    /// JSON（不含 verifiedAt/installedAt/packageHash 与执行期临时态）。
    static func canonicalFingerprint(adapter: DPPAdapter) -> String {
        let input = InstalledFingerprintInput(
            name: adapter.name.trimmingCharacters(in: .whitespacesAndNewlines),
            hosts: hostList(adapter.hosts.joined(separator: ",")),
            pathPrefixes: pathList(adapter.pathPrefixes.joined(separator: ",")),
            notes: adapter.notes.trimmingCharacters(in: .whitespacesAndNewlines),
            protocolBody: adapter.protocolBody,
            download: adapter.download)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(input) else { return "" }
        return sha256Hex(data)
    }

    static func baseChanged(baseFingerprint: String?, installed: DPPAdapter?) -> Bool {
        guard let installed else { return baseFingerprint != nil }
        return baseFingerprint != canonicalFingerprint(adapter: installed)
    }

    static func baseChanged(draft: Draft, installed: DPPAdapter?) -> Bool {
        baseChanged(baseFingerprint: draft.baseFingerprint, installed: installed)
    }

    // MARK: - Draft <-> adapter

    struct ParsedDraft: Equatable {
        var adapter: DPPAdapter?
        var protocolError: String?
        var downloadError: String?
        var downloadUnreadable: Bool
    }

    static func decodeProtocolText(_ text: String) -> (proto: DesireProtocol?, error: String?) {
        guard let data = text.data(using: .utf8) else {
            return (nil, "Protocol JSON is not valid text.")
        }
        do {
            return (try JSONDecoder().decode(DesireProtocol.self, from: data), nil)
        } catch {
            return (nil, "Protocol JSON is invalid: \(error.localizedDescription)")
        }
    }

    static func parseDownloadText(enabled: Bool, text: String) -> (rules: DPPDownloadRules?, error: String?) {
        guard enabled else { return (nil, nil) }
        let parsed = DPPDownloadRulesEditing.parse(json: text)
        if let error = parsed.error { return (nil, error) }
        return (parsed.rules, nil)
    }

    static func draftAdapter(from draft: Draft) -> ParsedDraft {
        let decoded = decodeProtocolText(draft.protocolText)
        let download = parseDownloadText(enabled: draft.downloadEnabled, text: draft.downloadText)
        guard let proto = decoded.proto else {
            return ParsedDraft(adapter: nil,
                               protocolError: decoded.error ?? "Protocol JSON is invalid.",
                               downloadError: download.error,
                               downloadUnreadable: download.error != nil)
        }
        let trimmedName = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let opsVersion = DPPOpsContract.report(for: proto).isOps ? DPPOpsContract.version : nil
        let adapter = DPPAdapter(
            name: trimmedName.isEmpty ? "studio-draft" : trimmedName,
            hosts: hostList(draft.hostsRaw),
            pathPrefixes: pathList(draft.pathPrefixesRaw),
            protocolBody: proto,
            notes: draft.notes.trimmingCharacters(in: .whitespacesAndNewlines),
            opsVersion: opsVersion,
            download: download.rules)
        return ParsedDraft(adapter: adapter, protocolError: nil,
                           downloadError: download.error,
                           downloadUnreadable: download.error != nil)
    }

    /// 草稿可编辑内容是否与已安装适配器一致（解析协议/下载 JSON 做语义比较）。
    static func sameContentAsInstalled(draft: Draft, installed: DPPAdapter) -> Bool {
        let trimmedName = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedName == installed.name else { return false }
        guard hostList(draft.hostsRaw) == hostList(installed.hosts.joined(separator: ",")) else {
            return false
        }
        guard pathList(draft.pathPrefixesRaw)
                == pathList(installed.pathPrefixes.joined(separator: ",")) else {
            return false
        }
        let notes = draft.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        let installedNotes = normalizedLineEndings(installed.notes)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard notes == installedNotes else { return false }
        let decoded = decodeProtocolText(draft.protocolText)
        guard let proto = decoded.proto else { return false }
        guard DPPAdapterHistoryDiffCore.canonicalData(proto)
                == DPPAdapterHistoryDiffCore.canonicalData(installed.protocolBody) else {
            return false
        }
        let download = parseDownloadText(enabled: draft.downloadEnabled, text: draft.downloadText)
        if let error = download.error, !error.isEmpty { return false }
        switch (download.rules, installed.download) {
        case (nil, nil): return true
        case (let a?, let b?):
            return DPPAdapterHistoryDiffCore.canonicalData(a)
                == DPPAdapterHistoryDiffCore.canonicalData(b)
        default: return false
        }
    }

    // MARK: - Diff (reuse DPPAdapterHistoryDiffCore)

    static func diff(draft: Draft, installed: DPPAdapter?,
                     installedName: String? = nil) -> DraftDiffResult {
        let changedBase = baseChanged(draft: draft, installed: installed)
        let resolvedInstalledName = installed?.name ?? installedName
        let parsed = draftAdapter(from: draft)
        guard let adapter = parsed.adapter else {
            let message = parsed.protocolError ?? "Protocol JSON is invalid."
            let diagnostics = [DPPStudioValidationCore.Diagnostic(
                severity: .error, code: "protocol-unreadable", path: "protocol",
                message: message)]
            return DraftDiffResult(
                key: draft.key, adapterName: draft.name, baseChanged: changedBase,
                newAdapter: installed == nil, installedName: resolvedInstalledName,
                protocolUnreadable: true, protocolIssues: [message],
                diagnostics: diagnostics, validation: nil, report: nil,
                riskFlags: [], downloadUnreadable: parsed.downloadUnreadable)
        }
        var riskFlags: [DPPAdapterHistoryDiffCore.RiskFlag] = []
        var reportOut: DPPAdapterHistoryDiffCore.Report?
        var validationOut: DPPStudioValidationCore.Report?
        if let installed {
            var report = DPPAdapterHistoryDiffCore.diff(
                base: installed, baseKey: "installed",
                baseLabel: "Installed", target: adapter,
                targetID: "draft", targetLabel: "Draft")
            riskFlags = report.riskFlags
            if changedBase {
                riskFlags.append(DPPAdapterHistoryDiffCore.RiskFlag(
                    code: "base-changed", severity: "warning",
                    detail: "Installed adapter changed since this draft was saved."))
            }
            if parsed.downloadUnreadable {
                riskFlags.append(DPPAdapterHistoryDiffCore.RiskFlag(
                    code: "download-unreadable", severity: "warning",
                    detail: parsed.downloadError ?? "Download rules JSON is invalid."))
            }
            report.riskFlags = riskFlags
            reportOut = report
        } else {
            let downloadErrors = parsed.downloadError.map { [$0] } ?? []
            let validation = DPPStudioValidationCore.validate(
                protocol: adapter.protocolBody, rawJSONError: nil,
                name: draft.name, hosts: hostList(draft.hostsRaw),
                pathPrefixes: pathList(draft.pathPrefixesRaw),
                downloadErrors: downloadErrors, downloadWarnings: [],
                includeDecodeWarnings: false)
            validationOut = validation
            for diagnostic in validation.diagnostics where diagnostic.severity != .info {
                riskFlags.append(DPPAdapterHistoryDiffCore.RiskFlag(
                    code: diagnostic.code, severity: diagnostic.severity.rawValue,
                    detail: diagnostic.message))
            }
            if parsed.downloadUnreadable {
                riskFlags.append(DPPAdapterHistoryDiffCore.RiskFlag(
                    code: "download-unreadable", severity: "warning",
                    detail: parsed.downloadError ?? "Download rules JSON is invalid."))
            }
            if changedBase {
                riskFlags.append(DPPAdapterHistoryDiffCore.RiskFlag(
                    code: "base-changed", severity: "warning",
                    detail: "Installed adapter changed since this draft was saved."))
            }
        }
        return DraftDiffResult(
            key: draft.key, adapterName: adapter.name, baseChanged: changedBase,
            newAdapter: installed == nil, installedName: resolvedInstalledName,
            protocolUnreadable: false, protocolIssues: [], diagnostics: [],
            validation: validationOut, report: reportOut, riskFlags: riskFlags,
            downloadUnreadable: parsed.downloadUnreadable)
    }

    // MARK: - Draft ↔ draft diff (v0.9.52 F-23)

    struct DraftToDraftResult: Equatable, Sendable {
        var aKey: String
        var bKey: String
        var aName: String
        var bName: String
        var protocolUnreadable: Bool
        var protocolIssues: [String]
        var report: DPPAdapterHistoryDiffCore.Report?
        var riskFlags: [DPPAdapterHistoryDiffCore.RiskFlag]
        var changeSummary: [String]
        var truncated: Bool
    }

    /// 两份本地草稿的只读差异/风险对比：解析两侧协议后复用历史 diff
    /// （base = 草稿 A，target = 草稿 B）。任一侧协议不可解析时返回错误说明，
    /// 不抛错、不读写存储、不执行任何适配器动作。
    static func draftToDraftDiff(a: Draft, b: Draft) -> DraftToDraftResult {
        let parsedA = draftAdapter(from: a)
        let parsedB = draftAdapter(from: b)
        var issues: [String] = []
        if let err = parsedA.protocolError { issues.append("A: \(err)") }
        if let err = parsedB.protocolError { issues.append("B: \(err)") }
        let nameA = a.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let nameB = b.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let adapterA = parsedA.adapter, let adapterB = parsedB.adapter else {
            return DraftToDraftResult(
                aKey: a.key, bKey: b.key,
                aName: nameA.isEmpty ? "studio-draft" : nameA,
                bName: nameB.isEmpty ? "studio-draft" : nameB,
                protocolUnreadable: true, protocolIssues: issues,
                report: nil, riskFlags: [], changeSummary: [], truncated: false)
        }
        var report = DPPAdapterHistoryDiffCore.diff(
            base: adapterA, baseKey: a.key,
            baseLabel: nameA.isEmpty ? "Draft A" : nameA,
            target: adapterB, targetID: b.key,
            targetLabel: nameB.isEmpty ? "Draft B" : nameB)
        // 草稿对比只给结构差异：自由文本 notes 不把原文带进对比载荷（只标已变更）。
        report.metadata = report.metadata.map { change in
            guard change.field == "notes", change.before != change.after else { return change }
            return DPPAdapterHistoryDiffCore.FieldChange(
                field: change.field, before: "(changed)", after: "(changed)")
        }
        if parsedA.downloadUnreadable {
            report.riskFlags.append(DPPAdapterHistoryDiffCore.RiskFlag(
                code: "download-unreadable", severity: "warning",
                detail: "Draft A download rules JSON is invalid."))
        }
        if parsedB.downloadUnreadable {
            report.riskFlags.append(DPPAdapterHistoryDiffCore.RiskFlag(
                code: "download-unreadable", severity: "warning",
                detail: "Draft B download rules JSON is invalid."))
        }
        return DraftToDraftResult(
            aKey: a.key, bKey: b.key,
            aName: adapterA.name, bName: adapterB.name,
            protocolUnreadable: false, protocolIssues: [],
            report: report, riskFlags: report.riskFlags,
            changeSummary: changeSummary(report), truncated: report.truncated)
    }

    static func hasChanges(_ report: DPPAdapterHistoryDiffCore.Report) -> Bool {
        if !report.metadata.isEmpty || report.sourceURLChanged
            || !report.protocolScalars.isEmpty || report.downloadChanged
            || !report.downloadFields.isEmpty { return true }
        let diffs = [report.hosts, report.pathPrefixes, report.views, report.pages,
                     report.sections, report.signals, report.events, report.auth,
                     report.context, report.actions, report.ignore]
        return diffs.contains { !$0.added.isEmpty || !$0.removed.isEmpty || !$0.changed.isEmpty }
    }

    /// 保存前审查/页脚的轻量差异摘要（符号化 token，不含正文）。
    static func changeSummary(_ report: DPPAdapterHistoryDiffCore.Report) -> [String] {
        var tokens: [String] = []
        if !report.hosts.added.isEmpty { tokens.append("+\(report.hosts.added.count) host") }
        if !report.hosts.removed.isEmpty { tokens.append("-\(report.hosts.removed.count) host") }
        if !report.pathPrefixes.added.isEmpty { tokens.append("+\(report.pathPrefixes.added.count) path") }
        if !report.pathPrefixes.removed.isEmpty { tokens.append("-\(report.pathPrefixes.removed.count) path") }
        if !report.actions.added.isEmpty { tokens.append("+\(report.actions.added.count) action") }
        if !report.actions.changed.isEmpty { tokens.append("~\(report.actions.changed.count) action") }
        if !report.actions.removed.isEmpty { tokens.append("-\(report.actions.removed.count) action") }
        if !report.metadata.isEmpty { tokens.append("~\(report.metadata.count) field") }
        if !report.protocolScalars.isEmpty { tokens.append("~\(report.protocolScalars.count) protocol field") }
        if report.downloadChanged { tokens.append("download changed") }
        let riskCodes = report.riskFlags.map(\.code).filter { $0 != "base-changed" }
        if !riskCodes.isEmpty { tokens.append("risk: \(riskCodes.joined(separator: ","))") }
        if report.riskFlags.contains(where: { $0.code == "base-changed" }) {
            tokens.append("base-changed")
        }
        if report.truncated { tokens.append("truncated") }
        return tokens
    }
}
