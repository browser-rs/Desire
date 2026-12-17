import Foundation
import os

/// 运营周报冻结与可交付证据包服务（v0.9.37 P-09）。
///
/// 快照只写本地 `StorageRoot/promotion/reportSnapshots/<uuid>.json`，不进入
/// promotion 同步域；导出只在新目录创建 `report.md` / `report.json` /
/// `manifest.json`，逐文件回读校验后才原子改名，不覆盖已有目录。
@MainActor
enum PromotionReportArchiveService {
    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "me.siwi.Desire",
                                    category: "promotion-report")

    static var rootDirectory: URL {
        StorageRoot.directory
            .appendingPathComponent("promotion", isDirectory: true)
            .appendingPathComponent("reportSnapshots", isDirectory: true)
    }

    private static func failure(_ code: String, _ message: String) -> [String: Any] {
        ["ok": false, "code": code, "error": "Error: \(code)", "message": message]
    }

    private static func snapshotURL(_ id: UUID) -> URL {
        rootDirectory.appendingPathComponent("\(id.uuidString).json")
    }

    static func loadSnapshot(id: UUID) -> Result<PromotionReportArchiveCore.Snapshot,
                                                    PromotionReportArchiveCore.ArchiveError> {
        let url = snapshotURL(id)
        guard FileManager.default.fileExists(atPath: url.path) else {
            return .failure(.init(code: "report-not-found", message: "No frozen report with that id"))
        }
        guard let data = try? Data(contentsOf: url),
              let snapshot = PromotionReportArchiveCore.decode(data) else {
            return .failure(.init(code: "invalid-snapshot", message: "Snapshot is unreadable"))
        }
        guard PromotionReportArchiveCore.verify(snapshot) else {
            return .failure(.init(code: "invalid-snapshot", message: "Snapshot failed verification"))
        }
        return .success(snapshot)
    }

    private static func writeSnapshot(_ snapshot: PromotionReportArchiveCore.Snapshot) -> Result<URL, PromotionReportArchiveCore.ArchiveError> {
        let fm = FileManager.default
        let url = snapshotURL(snapshot.id)
        guard !fm.fileExists(atPath: url.path) else {
            return .failure(.init(code: "report-exists", message: "Snapshot id already exists"))
        }
        guard let data = PromotionReportArchiveCore.encode(snapshot) else {
            return .failure(.init(code: "write-failed", message: "Could not encode snapshot"))
        }
        do {
            try fm.createDirectory(at: rootDirectory, withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
        } catch {
            return .failure(.init(code: "write-failed", message: error.localizedDescription))
        }
        guard let read = try? Data(contentsOf: url),
              let decoded = PromotionReportArchiveCore.decode(read),
              PromotionReportArchiveCore.verify(decoded),
              PromotionReportArchiveCore.sha256Hex(read) == PromotionReportArchiveCore.sha256Hex(data) else {
            try? fm.removeItem(at: url)
            return .failure(.init(code: "verification-failed", message: "Written snapshot did not verify"))
        }
        return .success(url)
    }

    static func freeze(periodDays: Int = 7, includeMarkdown: Bool = false) -> [String: Any] {
        let store = PromotionStore.shared
        let result = PromotionReportArchiveCore.makeSnapshot(
            goals: store.goals, posts: store.posts,
            accounts: store.accounts, lessons: store.lessons,
            interactions: store.interactions, experiments: store.experiments,
            now: Date(), periodDays: periodDays)
        let snapshot: PromotionReportArchiveCore.Snapshot
        switch result {
        case .success(let value): snapshot = value
        case .failure(let error): return failure(error.code, error.message)
        }
        switch writeSnapshot(snapshot) {
        case .failure(let error):
            return failure(error.code, error.message)
        case .success:
            var out: [String: Any] = [
                "ok": true,
                "snapshot": PromotionReportArchiveCore.meta(snapshot).bridgeJSON,
                "contentSHA256": snapshot.contentSHA256,
                "markdownSHA256": snapshot.markdownSHA256,
            ]
            if includeMarkdown { out["markdown"] = snapshot.markdown }
            log.info("report snapshot frozen: \(snapshot.id.uuidString, privacy: .public)")
            return out
        }
    }

    static func listSnapshots() -> (metas: [PromotionReportArchiveCore.Meta], invalid: Int) {
        let fm = FileManager.default
        let names = (try? fm.contentsOfDirectory(atPath: rootDirectory.path)) ?? []
        var metas: [PromotionReportArchiveCore.Meta] = []
        var invalid = 0
        for name in names where name.lowercased().hasSuffix(".json") {
            let url = rootDirectory.appendingPathComponent(name)
            guard let data = try? Data(contentsOf: url),
                  let snapshot = PromotionReportArchiveCore.decode(data),
                  PromotionReportArchiveCore.verify(snapshot) else {
                invalid += 1
                continue
            }
            metas.append(PromotionReportArchiveCore.meta(snapshot))
        }
        metas.sort { $0.createdAt > $1.createdAt }
        return (metas, invalid)
    }

    static func listPayload() -> [String: Any] {
        let result = listSnapshots()
        return ["ok": true,
                "snapshots": result.metas.map(\.bridgeJSON),
                "count": result.metas.count,
                "invalidCount": result.invalid]
    }

    static func detail(id rawID: String, includeMarkdown: Bool = true) -> [String: Any] {
        guard let id = UUID(uuidString: rawID) else {
            return failure("invalid-input", "id must be a UUID")
        }
        switch loadSnapshot(id: id) {
        case .failure(let error):
            return failure(error.code, error.message)
        case .success(let snapshot):
            return ["ok": true,
                    "snapshot": PromotionReportArchiveCore.bridgeJSON(
                        snapshot, includeMarkdown: includeMarkdown)]
        }
    }

    static func export(id rawID: String, directory rawDirectory: String) -> [String: Any] {
        guard let id = UUID(uuidString: rawID) else {
            return failure("invalid-input", "id must be a UUID")
        }
        let directory = (rawDirectory as NSString).expandingTildeInPath
        guard !directory.isEmpty else {
            return failure("invalid-input", "directory is required")
        }
        let directoryURL = URL(fileURLWithPath: directory, isDirectory: true)
            .standardizedFileURL
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: directoryURL.path, isDirectory: &isDir),
              isDir.boolValue else {
            return failure("invalid-input", "destination directory does not exist")
        }
        let snapshot: PromotionReportArchiveCore.Snapshot
        switch loadSnapshot(id: id) {
        case .failure(let error): return failure(error.code, error.message)
        case .success(let value): snapshot = value
        }
        let fm = FileManager.default
        let timestamp = timestampUTC(Date())
        let folderName = "PromotionReport-\(id.uuidString.prefix(8))-\(timestamp)"
        let folderURL = directoryURL.appendingPathComponent(folderName, isDirectory: true)
        guard !fm.fileExists(atPath: folderURL.path) else {
            return failure("output-exists", "Export folder already exists: \(folderName)")
        }
        let tempURL = directoryURL.appendingPathComponent(
            ".\(folderName).tmp-\(UUID().uuidString)", isDirectory: true)
        do {
            try fm.createDirectory(at: tempURL, withIntermediateDirectories: true)
            guard let reportData = PromotionReportArchiveCore.encode(snapshot) else {
                throw NSError(domain: "promotionReport", code: 1, userInfo: [
                    NSLocalizedDescriptionKey: "Could not encode report.json"])
            }
            let markdownData = Data(snapshot.markdown.utf8)
            let reportURL = tempURL.appendingPathComponent("report.json")
            let markdownURL = tempURL.appendingPathComponent("report.md")
            try reportData.write(to: reportURL, options: .atomic)
            try markdownData.write(to: markdownURL, options: .atomic)

            let files: [[String: Any]] = [
                ["path": "report.md", "bytes": markdownData.count,
                 "sha256": PromotionReportArchiveCore.sha256Hex(markdownData)],
                ["path": "report.json", "bytes": reportData.count,
                 "sha256": PromotionReportArchiveCore.sha256Hex(reportData)],
            ]
            let manifest: [String: Any] = [
                "schema": "promotion-report-pack/1",
                "snapshotID": snapshot.id.uuidString,
                "createdAt": PromotionReportArchiveCore.isoString(snapshot.createdAt),
                "periodStart": PromotionReportArchiveCore.isoString(snapshot.periodStart),
                "periodEnd": PromotionReportArchiveCore.isoString(snapshot.periodEnd),
                "periodDays": snapshot.periodDays,
                "snapshotContentSHA256": snapshot.contentSHA256,
                "files": files,
            ]
            let manifestData = try JSONSerialization.data(
                withJSONObject: manifest, options: [.prettyPrinted, .sortedKeys])
            let manifestURL = tempURL.appendingPathComponent("manifest.json")
            try manifestData.write(to: manifestURL, options: .atomic)

            // 独立回读校验后才改名到最终目录。
            let readMD = try Data(contentsOf: markdownURL)
            let readJSON = try Data(contentsOf: reportURL)
            let readManifest = try Data(contentsOf: manifestURL)
            guard readMD == markdownData,
                  PromotionReportArchiveCore.sha256Hex(readMD) == (files[0]["sha256"] as? String),
                  readJSON == reportData,
                  PromotionReportArchiveCore.sha256Hex(readJSON) == (files[1]["sha256"] as? String),
                  let decoded = PromotionReportArchiveCore.decode(readJSON),
                  PromotionReportArchiveCore.verify(decoded),
                  decoded.id == snapshot.id,
                  (try? JSONSerialization.jsonObject(with: readManifest)) != nil else {
                throw NSError(domain: "promotionReport", code: 2, userInfo: [
                    NSLocalizedDescriptionKey: "verification-failed"])
            }
            guard !fm.fileExists(atPath: folderURL.path) else {
                throw NSError(domain: "promotionReport", code: 3, userInfo: [
                    NSLocalizedDescriptionKey: "output-exists"])
            }
            try fm.moveItem(at: tempURL, to: folderURL)
            return ["ok": true,
                    "folderPath": folderURL.path,
                    "manifestPath": folderURL.appendingPathComponent("manifest.json").path,
                    "snapshotID": snapshot.id.uuidString,
                    "files": files]
        } catch {
            try? fm.removeItem(at: tempURL)
            let ns = error as NSError
            if let code = ns.userInfo[NSLocalizedDescriptionKey] as? String,
               ["verification-failed", "output-exists"].contains(code) {
                return failure(code, "Could not export report pack")
            }
            return failure("write-failed", error.localizedDescription)
        }
    }

    static func delete(id rawID: String) -> [String: Any] {
        guard let id = UUID(uuidString: rawID) else {
            return failure("invalid-input", "id must be a UUID")
        }
        let url = snapshotURL(id)
        guard FileManager.default.fileExists(atPath: url.path) else {
            return failure("report-not-found", "No frozen report with that id")
        }
        do {
            try FileManager.default.removeItem(at: url)
            return ["ok": true, "deleted": id.uuidString]
        } catch {
            return failure("snapshot-delete-failed", error.localizedDescription)
        }
    }

    private static func timestampUTC(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter.string(from: date)
    }
}
