import Foundation

/// DPP 适配器健康回归 diff / 审核包导出与只读校验服务（v0.9.42 F-13）。
///
/// 只读现有适配器、健康快照与校验结果；新目录临时写+回读校验后原子改名；
/// 不安装/升级/执行适配器，不改历史/健康存储。
@MainActor
enum DPPAdapterCheckupService {
    struct ExportReceipt: Equatable, Sendable {
        var folderPath: String
        var manifestPath: String
        var adapterName: String
        var healthCount: Int
        var hasDiff: Bool
        var files: [DPPAdapterCheckupCore.FileDigest]

        var bridgeJSON: [String: Any] {
            [
                "ok": true,
                "folderPath": folderPath,
                "manifestPath": manifestPath,
                "adapterName": adapterName,
                "healthCount": healthCount,
                "hasDiff": hasDiff,
                "files": files.map { ["path": $0.path, "bytes": $0.bytes, "sha256": $0.sha256] },
            ]
        }
    }

    enum PairError: Error {
        case code(String)
    }

    private static func failure(_ code: String) -> [String: Any] {
        ["ok": false, "code": code, "error": "Error: \(code)"]
    }

    private static func timestampUTC(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = "yyyyMMdd-HHmmss"
        return f.string(from: date)
    }

    private static func safeName(_ raw: String) -> String {
        let allowed = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-")
        var out = ""
        for ch in raw where allowed.contains(ch) {
            out.append(ch)
            if out.count >= 40 { break }
        }
        return out.isEmpty ? "adapter" : out
    }

    static func selectPair(entries: [DPPSelectorHealthCore.Snapshot],
                           baselineID: UUID?, currentID: UUID?)
        -> Result<(baseline: DPPSelectorHealthCore.Snapshot, current: DPPSelectorHealthCore.Snapshot), PairError> {
        let sorted = entries.sorted { a, b in
            if a.capturedAt != b.capturedAt { return a.capturedAt > b.capturedAt }
            return a.id.uuidString < b.id.uuidString
        }
        let current: DPPSelectorHealthCore.Snapshot
        if let currentID {
            guard let found = sorted.first(where: { $0.id == currentID }) else {
                return .failure(.code("snapshot-not-found"))
            }
            current = found
        } else {
            guard let first = sorted.first else { return .failure(.code("no-baseline")) }
            current = first
        }
        let baseline: DPPSelectorHealthCore.Snapshot?
        if let baselineID {
            guard let found = sorted.first(where: { $0.id == baselineID }), found.id != current.id else {
                return .failure(.code("snapshot-not-found"))
            }
            baseline = found
        } else {
            let older = sorted.filter { $0.id != current.id && $0.capturedAt <= current.capturedAt }
            baseline = older.first(where: { $0.fingerprint == current.fingerprint }) ?? older.first
                ?? sorted.first(where: { $0.id != current.id })
        }
        guard let baseline else { return .failure(.code("no-baseline")) }
        return .success((baseline, current))
    }

    static func diffPayload(name rawName: String, baselineID: UUID?, currentID: UUID?,
                            store: DPPSelectorHealthStore,
                            adapters: DPPAdapterStore) -> [String: Any] {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let adapter = adapters.adapters.first(where: { $0.name == name }) else {
            return failure("adapter-not-found")
        }
        let entries = store.entries(for: adapter.name)
        switch selectPair(entries: entries, baselineID: baselineID, currentID: currentID) {
        case .failure(let error):
            switch error {
            case .code(let code): return failure(code)
            }
        case .success(let pair):
            let report = DPPSelectorHealthDiffCore.compare(
                adapterName: adapter.name, baseline: pair.baseline, current: pair.current)
            var out = report.bridgeJSON
            out["ok"] = true
            return out
        }
    }

    private static func validationReport(for adapter: DPPAdapter) -> DPPStudioValidationCore.Report {
        DPPStudioValidationCore.validate(
            protocol: adapter.protocolBody, name: adapter.name,
            hosts: adapter.hosts, pathPrefixes: adapter.pathPrefixes,
            includeDecodeWarnings: false)
    }

    static func export(name rawName: String, directory rawDirectory: String,
                       baselineID: UUID? = nil, currentID: UUID? = nil,
                       now: Date = Date(),
                       store: DPPSelectorHealthStore,
                       adapters: DPPAdapterStore)
        -> Result<ExportReceipt, DPPAdapterCheckupCore.Failure> {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return .failure(.invalidInput) }
        guard let adapter = adapters.adapters.first(where: { $0.name == name }) else {
            return .failure(.adapterNotFound)
        }
        let raw = (rawDirectory as NSString).expandingTildeInPath
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return .failure(.invalidInput) }
        let directory = URL(fileURLWithPath: raw, isDirectory: true).standardizedFileURL
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: directory.path, isDirectory: &isDir), isDir.boolValue,
              (try? directory.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink != true else {
            return .failure(.invalidInput)
        }
        let entries = store.entries(for: adapter.name)
        let health = DPPAdapterCheckupCore.healthForExport(entries)
        var diff: DPPSelectorHealthDiffCore.Report?
        switch selectPair(entries: entries, baselineID: baselineID, currentID: currentID) {
        case .success(let pair):
            diff = DPPSelectorHealthDiffCore.compare(
                adapterName: adapter.name, baseline: pair.baseline, current: pair.current)
        case .failure(let error):
            switch error {
            case .code(let code):
                if code == "snapshot-not-found" {
                    return .failure(.snapshotNotFound)
                }
                if baselineID != nil || currentID != nil || code != "no-baseline" {
                    return .failure(.invalidInput)
                }
            }
            diff = nil
        }
        let checkup = DPPAdapterCheckupCore.makeCheckup(
            adapter: adapter, validation: validationReport(for: adapter),
            health: health, diff: diff, now: now)
        guard let adapterData = DPPAdapterCheckupCore.adapterJSON(checkup.adapter),
              let checkupData = DPPAdapterCheckupCore.checkupJSON(checkup),
              let markdownData = DPPAdapterCheckupCore.markdown(checkup),
              adapterData.count <= DPPAdapterCheckupCore.maxAdapterBytes,
              checkupData.count <= DPPAdapterCheckupCore.maxCheckupBytes,
              markdownData.count <= DPPAdapterCheckupCore.maxMarkdownBytes,
              let manifest = DPPAdapterCheckupCore.makeManifest(
                adapterData: adapterData, checkupData: checkupData,
                markdownData: markdownData, checkup: checkup, now: now),
              let manifestData = DPPAdapterCheckupCore.manifestJSON(manifest) else {
            return .failure(.checkupTooLarge)
        }
        let folderName = "DPPAdapterCheckup-\(safeName(adapter.name))-\(timestampUTC(now))"
        let finalURL = directory.appendingPathComponent(folderName, isDirectory: true)
        guard !fm.fileExists(atPath: finalURL.path) else { return .failure(.outputExists) }
        let tempURL = directory.appendingPathComponent(
            ".\(folderName).tmp-\(UUID().uuidString)", isDirectory: true)
        do {
            try fm.createDirectory(at: tempURL, withIntermediateDirectories: true)
            let adapterURL = tempURL.appendingPathComponent("adapter.json")
            let checkupURL = tempURL.appendingPathComponent("checkup.json")
            let markdownURL = tempURL.appendingPathComponent("checkup.md")
            let manifestURL = tempURL.appendingPathComponent("manifest.json")
            try adapterData.write(to: adapterURL, options: .atomic)
            try checkupData.write(to: checkupURL, options: .atomic)
            try markdownData.write(to: markdownURL, options: .atomic)
            try manifestData.write(to: manifestURL, options: .atomic)
            let readAdapter = try Data(contentsOf: adapterURL)
            let readCheckup = try Data(contentsOf: checkupURL)
            let readMarkdown = try Data(contentsOf: markdownURL)
            let readManifest = try Data(contentsOf: manifestURL)
            let report = DPPAdapterCheckupCore.verify(
                manifestData: readManifest, adapterData: readAdapter,
                checkupData: readCheckup, markdownData: readMarkdown, extraFiles: [])
            guard report.ok,
                  readAdapter == adapterData, readCheckup == checkupData,
                  readMarkdown == markdownData, readManifest == manifestData else {
                throw NSError(domain: "dppCheckup", code: 2,
                              userInfo: [NSLocalizedDescriptionKey: "verification-failed"])
            }
            guard !fm.fileExists(atPath: finalURL.path) else {
                throw NSError(domain: "dppCheckup", code: 3,
                              userInfo: [NSLocalizedDescriptionKey: "output-exists"])
            }
            try fm.moveItem(at: tempURL, to: finalURL)
            let files = [
                DPPAdapterCheckupCore.FileDigest(
                    path: "adapter.json", bytes: adapterData.count,
                    sha256: DPPAdapterCheckupCore.sha256Hex(adapterData)),
                DPPAdapterCheckupCore.FileDigest(
                    path: "checkup.json", bytes: checkupData.count,
                    sha256: DPPAdapterCheckupCore.sha256Hex(checkupData)),
                DPPAdapterCheckupCore.FileDigest(
                    path: "checkup.md", bytes: markdownData.count,
                    sha256: DPPAdapterCheckupCore.sha256Hex(markdownData)),
                DPPAdapterCheckupCore.FileDigest(
                    path: "manifest.json", bytes: manifestData.count,
                    sha256: DPPAdapterCheckupCore.sha256Hex(manifestData)),
            ]
            return .success(ExportReceipt(
                folderPath: finalURL.path,
                manifestPath: finalURL.appendingPathComponent("manifest.json").path,
                adapterName: adapter.name, healthCount: health.count,
                hasDiff: diff != nil, files: files))
        } catch {
            try? fm.removeItem(at: tempURL)
            let ns = error as NSError
            if let code = ns.userInfo[NSLocalizedDescriptionKey] as? String {
                if code == "output-exists" { return .failure(.outputExists) }
                if code == "verification-failed" { return .failure(.verificationFailed) }
            }
            return .failure(.writeFailed)
        }
    }

    static func verifyPayload(path rawPath: String) -> [String: Any] {
        let raw = (rawPath as NSString).expandingTildeInPath
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return failure("invalid-input") }
        let dir = URL(fileURLWithPath: raw, isDirectory: true).standardizedFileURL
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: dir.path, isDirectory: &isDir), isDir.boolValue else {
            let report = DPPAdapterCheckupCore.VerifyReport(
                ok: false, adapterName: nil, generatedAt: nil, healthCount: nil,
                hasDiff: nil, warnings: 0,
                issues: [.init(severity: "error", code: "missing-file",
                               path: dir.path, detail: "Checkup directory is missing")])
            return report.bridgeJSON
        }
        if (try? dir.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true {
            let report = DPPAdapterCheckupCore.VerifyReport(
                ok: false, adapterName: nil, generatedAt: nil, healthCount: nil,
                hasDiff: nil, warnings: 0,
                issues: [.init(severity: "error", code: "missing-file",
                               path: dir.path, detail: "Checkup directory is a symlink")])
            return report.bridgeJSON
        }
        let names = (try? fm.contentsOfDirectory(atPath: dir.path)) ?? []
        let expected: Set<String> = ["manifest.json", "adapter.json", "checkup.json", "checkup.md"]
        let extra = names.filter { !expected.contains($0) }.sorted()
        func readRegular(_ name: String) -> Data? {
            let url = dir.appendingPathComponent(name)
            guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
                  values.isRegularFile == true, values.isSymbolicLink != true else { return nil }
            return try? Data(contentsOf: url)
        }
        guard let manifestData = readRegular("manifest.json") else {
            let report = DPPAdapterCheckupCore.VerifyReport(
                ok: false, adapterName: nil, generatedAt: nil, healthCount: nil,
                hasDiff: nil, warnings: 0,
                issues: [.init(severity: "error", code: "missing-file",
                               path: "manifest.json", detail: "Manifest is missing")])
            return report.bridgeJSON
        }
        let report = DPPAdapterCheckupCore.verify(
            manifestData: manifestData,
            adapterData: readRegular("adapter.json"),
            checkupData: readRegular("checkup.json"),
            markdownData: readRegular("checkup.md"),
            extraFiles: extra)
        return report.bridgeJSON
    }
}
