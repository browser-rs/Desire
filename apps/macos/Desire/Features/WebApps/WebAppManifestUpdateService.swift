import AppKit
import CryptoKit
import Foundation

/// Web App manifest 更新检查、差异预览、应用与历史恢复（v0.9.41 B-12）。
///
/// 检查只走无 Cookie ephemeral 抓取；更新仅改 manifest 相关字段与图标，
/// 保留 id/shareSession/data store/窗口与启动器配置。
@MainActor
enum WebAppManifestUpdateService {
    enum UpdateError: String, Error, Equatable {
        case webappNotFound = "webapp-not-found"
        case manifestUnavailable = "manifest-unavailable"
        case checkInProgress = "check-in-progress"
        case planNotFound = "plan-not-found"
        case planExpired = "plan-expired"
        case planStale = "plan-stale"
        case confirmRequired = "confirm-required"
        case historyWriteFailed = "history-write-failed"
        case writeFailed = "write-failed"
        case invalidHistory = "invalid-history"
        case restoreFailed = "restore-failed"
        case invalidInput = "invalid-input"
    }

    struct CheckResult {
        var updateAvailable: Bool
        var planID: UUID?
        var changes: [WebAppManifestUpdateCore.Change]
        var warnings: [String]
        var current: WebAppManifestUpdateCore.Snapshot
        var proposed: WebAppManifestUpdateCore.Snapshot?
        var breaking: Bool
    }

    struct ApplyResult {
        var app: WebApp
        var changes: [WebAppManifestUpdateCore.Change]
        var warnings: [String]
    }

    struct HistoryListResult {
        var entries: [WebAppManifestUpdateCore.HistoryEntry]
        var invalidCount: Int
        var cap: Int
    }

    struct RestoreResult {
        var app: WebApp
        var warnings: [String]
    }

    private static var plans: [UUID: WebAppManifestUpdateCore.Plan] = [:]
    private static var checking: Set<UUID> = []

    static func message(for error: UpdateError) -> String {
        switch error {
        case .webappNotFound: return String(localized: "Web app not found.")
        case .manifestUnavailable: return String(localized: "The site manifest is unavailable or invalid.")
        case .checkInProgress: return String(localized: "A manifest update check is already running.")
        case .planNotFound: return String(localized: "The manifest update plan was not found. Check again.")
        case .planExpired: return String(localized: "The manifest update plan expired. Check again.")
        case .planStale: return String(localized: "The web app changed after checking. Check again before updating.")
        case .confirmRequired: return String(localized: "Confirmation is required.")
        case .historyWriteFailed: return String(localized: "Could not save manifest history. Nothing was changed.")
        case .writeFailed: return String(localized: "Could not save the web app.")
        case .invalidHistory: return String(localized: "The history snapshot is invalid or missing.")
        case .restoreFailed: return String(localized: "Could not restore the manifest snapshot.")
        case .invalidInput: return String(localized: "Invalid manifest update input.")
        }
    }

    /// 仅内存的计划：新检查替换旧计划，过期/应用/恢复释放。
    static func forget(appID: UUID) {
        plans.removeValue(forKey: appID)
        checking.remove(appID)
    }

    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func unique(_ values: [String]) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for value in values where seen.insert(value).inserted { out.append(value) }
        return out
    }

    private static func iconStorageURL(_ appID: UUID) -> URL {
        StorageRoot.directory
            .appendingPathComponent("WebApps/icons", isDirectory: true)
            .appendingPathComponent("\(appID.uuidString).png")
    }

    private static func currentIconData(_ app: WebApp) -> Data? {
        guard let path = app.iconPath, !path.isEmpty else { return nil }
        let url = URL(fileURLWithPath: path)
        guard let values = try? url.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey]),
              values.isSymbolicLink != true, values.isRegularFile == true,
              let data = try? Data(contentsOf: url),
              !data.isEmpty, data.count <= WebAppManifestUpdateCore.maxIconBytes,
              data.starts(with: [0x89, 0x50, 0x4E, 0x47]) else { return nil }
        return data
    }

    private static func currentState(_ app: WebApp) -> (snapshot: WebAppManifestUpdateCore.Snapshot, iconData: Data?) {
        let icon = currentIconData(app)
        let snapshot = WebAppManifestUpdateCore.snapshot(app: app,
                                                        iconSHA256: icon.map(sha256Hex))
        return (snapshot, icon)
    }

    private static func normalizeIconPNG(_ data: Data) -> Data? {
        guard !data.isEmpty, data.count <= WebAppManifestUpdateCore.maxIconBytes else { return nil }
        if data.starts(with: [0x89, 0x50, 0x4E, 0x47]) {
            return NSBitmapImageRep(data: data) != nil ? data : nil
        }
        let bitmap = NSBitmapImageRep(data: data)
            ?? NSImage(data: data).flatMap { $0.tiffRepresentation }.flatMap { NSBitmapImageRep(data: $0) }
        guard let bitmap,
              let png = bitmap.representation(using: .png, properties: [:]),
              png.count <= WebAppManifestUpdateCore.maxIconBytes else { return nil }
        return png
    }

    private static func writeAppIcon(_ data: Data, appID: UUID) -> Bool {
        let fm = FileManager.default
        let target = iconStorageURL(appID)
        let dir = target.deletingLastPathComponent()
        let temp = dir.appendingPathComponent(".icon-\(UUID().uuidString).tmp")
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            if let values = try? target.resourceValues(forKeys: [.isSymbolicLinkKey]),
               values.isSymbolicLink == true {
                return false
            }
            try data.write(to: temp, options: .atomic)
            guard let verify = try? Data(contentsOf: temp), verify == data else {
                try? fm.removeItem(at: temp)
                return false
            }
            if fm.fileExists(atPath: target.path) {
                _ = try fm.replaceItemAt(target, withItemAt: temp)
            } else {
                try fm.moveItem(at: temp, to: target)
            }
            return true
        } catch {
            try? fm.removeItem(at: temp)
            return false
        }
    }

    static func check(appID: UUID, now: Date = Date()) async throws -> CheckResult {
        guard WebAppStore.shared.app(id: appID) != nil else { throw UpdateError.webappNotFound }
        guard checking.insert(appID).inserted else { throw UpdateError.checkInProgress }
        defer { checking.remove(appID) }

        let initial = WebAppStore.shared.app(id: appID)!
        guard let startURL = URL(string: initial.startURL),
              let scheme = startURL.scheme?.lowercased(),
              scheme == "http" || scheme == "https", startURL.host != nil else {
            throw UpdateError.manifestUnavailable
        }
        let manifest: WebAppManifestCore.Manifest?
        if let rawSource = initial.manifestSourceURL,
           let sourceURL = URL(string: rawSource),
           let sourceScheme = sourceURL.scheme?.lowercased(),
           sourceScheme == "http" || sourceScheme == "https",
           WebAppManifestCore.isSameOrigin(sourceURL, startURL) {
            manifest = await WebAppManifestService.fetchManifest(at: sourceURL, pageURL: startURL)
        } else {
            manifest = await WebAppManifestService.fetch(pageURL: startURL, webView: nil)
        }
        guard let manifest else { throw UpdateError.manifestUnavailable }

        // 重新读取 app：检查期间可能被其它安装/恢复改动。
        guard let latest = WebAppStore.shared.app(id: appID) else { throw UpdateError.webappNotFound }
        let state = currentState(latest)
        var proposed = WebAppManifestUpdateCore.proposed(app: latest, manifest: manifest)
        var warnings = manifest.warnings
        var newIconData: Data?
        var newIconSHA: String?

        if let iconURL = WebAppManifestUpdateCore.iconURL(in: manifest) {
            if let raw = await WebAppManifestService.fetchIcon(iconURL),
               let png = normalizeIconPNG(raw) {
                let hash = sha256Hex(png)
                proposed.iconSHA256 = hash
                if hash != state.snapshot.iconSHA256 {
                    newIconData = png
                    newIconSHA = hash
                }
            } else {
                warnings.append("icon-fetch-failed")
                proposed.iconSHA256 = state.snapshot.iconSHA256
            }
        } else {
            proposed.iconSHA256 = state.snapshot.iconSHA256
        }

        // 图标下载后再次确认 app 未变；若已变则按最新基线计算计划。
        guard let finalApp = WebAppStore.shared.app(id: appID) else { throw UpdateError.webappNotFound }
        if finalApp != latest {
            let refreshed = currentState(finalApp)
            proposed = WebAppManifestUpdateCore.proposed(app: finalApp, manifest: manifest)
            if let iconHash = newIconSHA {
                proposed.iconSHA256 = iconHash
                if iconHash == refreshed.snapshot.iconSHA256 {
                    newIconData = nil
                    newIconSHA = nil
                    proposed.iconSHA256 = refreshed.snapshot.iconSHA256
                }
            } else {
                proposed.iconSHA256 = refreshed.snapshot.iconSHA256
            }
            let changes = WebAppManifestUpdateCore.diff(current: refreshed.snapshot,
                                                        proposed: proposed)
            return finishCheck(appID: appID, now: now, current: refreshed.snapshot,
                               proposed: proposed, changes: changes,
                               warnings: warnings, newIconData: newIconData,
                               newIconSHA: newIconSHA)
        }
        let changes = WebAppManifestUpdateCore.diff(current: state.snapshot, proposed: proposed)
        return finishCheck(appID: appID, now: now, current: state.snapshot,
                           proposed: proposed, changes: changes, warnings: warnings,
                           newIconData: newIconData, newIconSHA: newIconSHA)
    }

    private static func finishCheck(appID: UUID, now: Date,
                                    current: WebAppManifestUpdateCore.Snapshot,
                                    proposed: WebAppManifestUpdateCore.Snapshot,
                                    changes: [WebAppManifestUpdateCore.Change],
                                    warnings: [String], newIconData: Data?,
                                    newIconSHA: String?) -> CheckResult {
        let warningList = unique(warnings)
        guard !changes.isEmpty else {
            plans.removeValue(forKey: appID)
            return CheckResult(updateAvailable: false, planID: nil, changes: [],
                               warnings: warningList, current: current,
                               proposed: nil, breaking: false)
        }
        let plan = WebAppManifestUpdateCore.Plan(
            id: UUID(), appID: appID, createdAt: now,
            expiresAt: now.addingTimeInterval(WebAppManifestUpdateCore.planLifetime),
            baseSnapshot: current, proposed: proposed, changes: changes,
            newIconData: newIconData, newIconSHA256: newIconSHA,
            warnings: warningList)
        plans[appID] = plan
        return CheckResult(updateAvailable: true, planID: plan.id, changes: changes,
                           warnings: warningList, current: current,
                           proposed: proposed, breaking: WebAppManifestUpdateCore.blockingRisk(changes))
    }

    static func apply(appID: UUID, planID: UUID, confirm: Bool,
                      now: Date = Date()) async throws -> ApplyResult {
        guard confirm else { throw UpdateError.confirmRequired }
        guard let app = WebAppStore.shared.app(id: appID) else { throw UpdateError.webappNotFound }
        guard let plan = plans[appID], plan.id == planID else { throw UpdateError.planNotFound }
        guard now < plan.expiresAt else {
            plans.removeValue(forKey: appID)
            throw UpdateError.planExpired
        }
        let state = currentState(app)
        guard state.snapshot == plan.baseSnapshot else {
            plans.removeValue(forKey: appID)
            throw UpdateError.planStale
        }
        guard WebAppManifestUpdateCore.validateSnapshot(plan.proposed) == nil else {
            throw UpdateError.invalidInput
        }
        let history = WebAppManifestHistoryStore.shared.append(
            appID: appID, snapshot: plan.baseSnapshot, reason: "update",
            iconData: state.iconData, savedAt: now)
        guard case .success = history else { throw UpdateError.historyWriteFailed }

        var warnings = plan.warnings
        var iconPathForApp: String?
        if let data = plan.newIconData, let sha = plan.newIconSHA256,
           sha != state.snapshot.iconSHA256 {
            if writeAppIcon(data, appID: appID) {
                iconPathForApp = iconStorageURL(appID).path
            } else {
                warnings.append("icon-kept-old")
            }
        } else {
            warnings.append("icon-kept-old")
        }
        guard let updated = WebAppStore.shared.applyManifestSnapshot(
            appID: appID, snapshot: plan.proposed, iconPath: iconPathForApp) else {
            throw UpdateError.webappNotFound
        }
        plans.removeValue(forKey: appID)
        if updated.launcherPath != nil {
            let refreshed = await WebAppStore.shared.installLauncher(for: appID, name: updated.name)
            if refreshed == nil { warnings.append("launcher-refresh-failed") }
        }
        return ApplyResult(app: updated, changes: plan.changes, warnings: unique(warnings))
    }

    static func history(appID: UUID) throws -> HistoryListResult {
        guard WebAppStore.shared.app(id: appID) != nil else { throw UpdateError.webappNotFound }
        let loaded = WebAppManifestHistoryStore.shared.load(appID: appID)
        let sorted = WebAppManifestUpdateCore.prunedHistory(
            loaded.entries, keep: max(loaded.entries.count, WebAppManifestUpdateCore.historyCap))
        return HistoryListResult(entries: sorted, invalidCount: loaded.invalidCount,
                                 cap: WebAppManifestUpdateCore.historyCap)
    }

    static func restore(appID: UUID, entryID: UUID, confirm: Bool,
                        now: Date = Date()) async throws -> RestoreResult {
        guard confirm else { throw UpdateError.confirmRequired }
        guard let app = WebAppStore.shared.app(id: appID) else { throw UpdateError.webappNotFound }
        let loaded = WebAppManifestHistoryStore.shared.load(appID: appID)
        guard let entry = loaded.entries.first(where: { $0.id == entryID }),
              WebAppManifestUpdateCore.validateSnapshot(entry.snapshot) == nil else {
            throw UpdateError.invalidHistory
        }
        let current = currentState(app)
        let history = WebAppManifestHistoryStore.shared.append(
            appID: appID, snapshot: current.snapshot, reason: "pre-restore",
            iconData: current.iconData, savedAt: now)
        guard case .success = history else { throw UpdateError.historyWriteFailed }

        var warnings: [String] = []
        var iconPathForApp: String?
        if let data = WebAppManifestHistoryStore.shared.iconData(appID: appID, entry: entry),
           let png = normalizeIconPNG(data), writeAppIcon(png, appID: appID) {
            iconPathForApp = iconStorageURL(appID).path
        } else {
            warnings.append("icon-kept-old")
        }
        guard let updated = WebAppStore.shared.applyManifestSnapshot(
            appID: appID, snapshot: entry.snapshot, iconPath: iconPathForApp) else {
            throw UpdateError.restoreFailed
        }
        plans.removeValue(forKey: appID)
        if updated.launcherPath != nil {
            let refreshed = await WebAppStore.shared.installLauncher(for: appID, name: updated.name)
            if refreshed == nil { warnings.append("launcher-refresh-failed") }
        }
        return RestoreResult(app: updated, warnings: unique(warnings))
    }
}
