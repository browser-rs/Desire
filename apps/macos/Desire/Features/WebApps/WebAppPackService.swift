import Foundation

/// Web Apps 配置迁移包服务（v0.9.51 B-24）。导出/预览/应用/一步撤销；
/// 只搬运配置与 manifest 安全快照，零网络、不触碰站点数据仓与启动器。
@MainActor
enum WebAppPackService {
    struct ExportReceipt {
        var path: String
        var count: Int
        var bytes: Int
        var sha256: String
    }

    struct ApplyReceipt {
        var added: Int
        var replaced: Int
        var skipped: Int
        var unchanged: Int
        var invalid: Int
        var undoAvailable: Bool
    }

    struct UndoReceipt {
        var restored: Int
        var count: Int
    }

    private struct PendingPlan {
        var plan: WebAppPackCore.Plan
        var pack: WebAppPackCore.Pack
        var packURL: URL
        var packHash: String
        var expiresAt: Date
    }

    private struct LastReceipt {
        var beforeApps: [WebApp]
        var beforeOrderedIDs: [UUID]
        var addedIDs: [UUID]
        var replacedIDs: [UUID]
    }

    private static var pendingPlan: PendingPlan?
    private static var lastReceipt: LastReceipt?
    private static let planTTL: TimeInterval = 600

    static var undoAvailable: Bool { lastReceipt != nil }

    static func resetForTesting() {
        pendingPlan = nil
        lastReceipt = nil
    }

    // MARK: - Conversion

    private static func appVersion() -> String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.9.51"
    }

    private static func manifestSnapshot(for app: WebApp) -> WebAppPackCore.ManifestSnapshot? {
        let snap = WebAppPackCore.ManifestSnapshot(
            name: app.manifestName, scope: app.manifestScope, display: app.manifestDisplay,
            sourceURL: app.manifestSourceURL, themeColor: app.themeColor,
            backgroundColor: app.backgroundColor)
        let cleaned = WebAppPackCore.sanitizeManifest(snap, startURL: app.startURL).0
        return cleaned
    }

    private static func packEntries(from apps: [WebApp]) -> [WebAppPackCore.Entry] {
        apps.enumerated().map { index, app in
            WebAppPackCore.Entry(name: app.name, startURL: app.startURL,
                                 shareSession: app.shareSession, manualOrder: index,
                                 manifest: manifestSnapshot(for: app))
        }
    }

    private static func existingApps(from apps: [WebApp]) -> [WebAppPackCore.ExistingApp] {
        apps.map { app in
            WebAppPackCore.ExistingApp(id: app.id, name: app.name, startURL: app.startURL,
                                       shareSession: app.shareSession,
                                       manifest: manifestSnapshot(for: app),
                                       manualOrder: app.manualOrder)
        }
    }

    private static func host(of rawURL: String) -> String {
        URLComponents(string: rawURL)?.host?.lowercased() ?? URL(string: rawURL)?.host?.lowercased() ?? ""
    }

    private static func makeWebApp(from entry: WebAppPackCore.Entry, id: UUID,
                                   createdAt: Date, manualOrder: Int?) -> WebApp {
        let snap = entry.manifest
        return WebApp(id: id, name: entry.name, startURL: entry.startURL,
                      host: host(of: entry.startURL), shareSession: entry.shareSession,
                      createdAt: createdAt,
                      manifestName: snap?.name, manifestScope: snap?.scope,
                      manifestDisplay: snap?.display, manifestSourceURL: snap?.sourceURL,
                      themeColor: snap?.themeColor, backgroundColor: snap?.backgroundColor,
                      iconPath: nil, manualOrder: manualOrder)
    }

    private static func applyEntry(_ entry: WebAppPackCore.Entry, to existing: WebApp) -> WebApp {
        var app = existing
        app.name = entry.name
        app.startURL = entry.startURL
        app.host = host(of: entry.startURL)
        app.shareSession = entry.shareSession
        if let snap = entry.manifest {
            app.manifestName = snap.name
            app.manifestScope = snap.scope
            app.manifestDisplay = snap.display
            app.manifestSourceURL = snap.sourceURL
            app.themeColor = snap.themeColor
            app.backgroundColor = snap.backgroundColor
        } else {
            app.manifestName = nil
            app.manifestScope = nil
            app.manifestDisplay = nil
            app.manifestSourceURL = nil
            app.themeColor = nil
            app.backgroundColor = nil
        }
        return app
    }

    // MARK: - Path safety

    private static func isSymlink(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) ?? false
    }

    private static func normalizedPackPath(_ raw: URL) -> URL? {
        var url = raw
        if url.pathExtension.isEmpty {
            url = url.appendingPathExtension(WebAppPackCore.fileExtension)
        }
        guard url.pathExtension.lowercased() == WebAppPackCore.fileExtension else { return nil }
        return url
    }

    // MARK: - Export

    static func export(to rawURL: URL, overwrite: Bool = false) -> Result<ExportReceipt, WebAppPackCore.Failure> {
        guard let url = normalizedPackPath(rawURL), !isSymlink(url) else {
            return .failure(.pathInvalid)
        }
        let fm = FileManager.default
        if fm.fileExists(atPath: url.path), !overwrite {
            return .failure(.fileExists)
        }
        let store = WebAppStore.shared
        let ordered = store.orderedApps()
        guard !ordered.isEmpty else { return .failure(.emptyPack) }
        let entries = packEntries(from: ordered)
        let built: WebAppPackCore.Pack
        switch WebAppPackCore.makePack(apps: entries, appVersion: appVersion()) {
        case .success(let pack): built = pack
        case .failure(let failure): return .failure(failure)
        }
        guard let data = WebAppPackCore.encode(built), data.count <= WebAppPackCore.maxBytes else {
            return .failure(.packTooLarge)
        }
        do {
            let dir = url.deletingLastPathComponent()
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let temp = dir.appendingPathComponent(".webapppack-\(UUID().uuidString).tmp")
            try data.write(to: temp, options: .atomic)
            guard let readBack = try? Data(contentsOf: temp), readBack == data else {
                try? fm.removeItem(at: temp)
                return .failure(.writeFailed)
            }
            if fm.fileExists(atPath: url.path) {
                _ = try fm.replaceItemAt(url, withItemAt: temp)
            } else {
                try fm.moveItem(at: temp, to: url)
            }
            return .success(ExportReceipt(path: url.path, count: built.appCount,
                                          bytes: data.count, sha256: WebAppPackCore.sha256Hex(data)))
        } catch {
            return .failure(.writeFailed)
        }
    }

    // MARK: - Preview

    static func preview(packURL rawURL: URL, now: Date = Date()) -> Result<WebAppPackCore.Plan, WebAppPackCore.Failure> {
        guard let url = normalizedPackPath(rawURL), !isSymlink(url),
              FileManager.default.fileExists(atPath: url.path) else {
            return .failure(.pathInvalid)
        }
        guard let data = try? Data(contentsOf: url) else { return .failure(.readFailed) }
        guard data.count <= WebAppPackCore.maxBytes else { return .failure(.packTooLarge) }
        let pack: WebAppPackCore.Pack
        switch WebAppPackCore.decode(data: data) {
        case .success(let value): pack = value
        case .failure(let failure): return .failure(failure)
        }
        let packHash = WebAppPackCore.sha256Hex(data)
        let existing = existingApps(from: WebAppStore.shared.orderedApps())
        let plan = WebAppPackCore.makePlan(pack: pack, packHash: packHash,
                                           existing: existing, now: now)
        pendingPlan = PendingPlan(plan: plan, pack: pack, packURL: url, packHash: packHash,
                                  expiresAt: now.addingTimeInterval(planTTL))
        return .success(plan)
    }

    // MARK: - Apply

    static func apply(planID: UUID, confirm: Bool,
                      resolutions: [Int: String] = [:],
                      expectedPackHash: String? = nil,
                      now: Date = Date()) -> Result<ApplyReceipt, WebAppPackCore.Failure> {
        guard confirm else { return .failure(.confirmRequired) }
        guard let pending = pendingPlan, pending.plan.planID == planID else {
            return .failure(.planNotFound)
        }
        guard now <= pending.expiresAt else {
            pendingPlan = nil
            return .failure(.stalePlan)
        }
        guard expectedPackHash == nil || expectedPackHash == pending.packHash else {
            return .failure(.stalePlan)
        }
        guard !isSymlink(pending.packURL), let data = try? Data(contentsOf: pending.packURL) else {
            pendingPlan = nil
            return .failure(.stalePlan)
        }
        guard WebAppPackCore.sha256Hex(data) == pending.packHash,
              case .success(let pack) = WebAppPackCore.decode(data: data) else {
            pendingPlan = nil
            return .failure(.stalePlan)
        }
        let store = WebAppStore.shared
        let currentOrdered = store.orderedApps()
        let existing = existingApps(from: currentOrdered)
        guard WebAppPackCore.storeFingerprint(existing) == pending.plan.storeFingerprint else {
            pendingPlan = nil
            return .failure(.stalePlan)
        }
        // Recompute plan against current store and ensure entry decisions still line up.
        let fresh = WebAppPackCore.makePlan(pack: pack, packHash: pending.packHash,
                                            existing: existing, now: now)
        guard fresh.entries.map({ "\($0.index)|\($0.status.rawValue)|\($0.code ?? "")|\($0.existingAppID?.uuidString ?? "")" })
            == pending.plan.entries.map({ "\($0.index)|\($0.status.rawValue)|\($0.code ?? "")|\($0.existingAppID?.uuidString ?? "")" }) else {
            pendingPlan = nil
            return .failure(.stalePlan)
        }
        let parsed: [Int: WebAppPackCore.Resolution]
        switch WebAppPackCore.parseResolutions(resolutions, plan: pending.plan) {
        case .success(let value): parsed = value
        case .failure(let failure): return .failure(failure)
        }
        let updates: [WebAppPackCore.Update]
        switch WebAppPackCore.updates(plan: pending.plan, pack: pack, resolutions: parsed) {
        case .success(let value): updates = value
        case .failure(let failure): return .failure(failure)
        }

        let beforeApps = store.apps
        var byID: [UUID: WebApp] = Dictionary(uniqueKeysWithValues: store.apps.map { ($0.id, $0) })
        var packOrderedIDs: [UUID] = []
        var addedIDs: [UUID] = []
        var replacedIDs: [UUID] = []
        var replacementEntries: [UUID: WebAppPackCore.Entry] = [:]
        var resolvedNewIDs: [Int: UUID] = [:]
        for update in updates {
            switch update.action {
            case "add":
                let newID = UUID()
                let app = makeWebApp(from: update.entry, id: newID, createdAt: now, manualOrder: nil)
                byID[newID] = app
                packOrderedIDs.append(newID)
                resolvedNewIDs[update.index] = newID
                addedIDs.append(newID)
            case "replace":
                if let existingID = update.existingID, let current = byID[existingID] {
                    byID[existingID] = applyEntry(update.entry, to: current)
                    replacementEntries[existingID] = update.entry
                    replacedIDs.append(existingID)
                }
            default:
                break
            }
        }
        // Pack order: entries in pack order (new/replaced/unchanged), then existing non-pack apps.
        for entry in pending.plan.entries {
            if let existingID = entry.existingAppID {
                if entry.status == .unchanged || replacedIDs.contains(existingID) {
                    packOrderedIDs.append(existingID)
                }
            } else if entry.status == .new, let id = resolvedNewIDs[entry.index] {
                packOrderedIDs.append(id)
            }
        }
        // Deduplicate while preserving order.
        var seen = Set<UUID>()
        var orderedIDs: [UUID] = []
        for id in packOrderedIDs where seen.insert(id).inserted { orderedIDs.append(id) }
        for app in currentOrdered where seen.insert(app.id).inserted { orderedIDs.append(app.id) }
        let hasPackOrder = pack.apps.contains(where: { $0.manualOrder != nil })
        let needsOrder = hasPackOrder || store.apps.contains(where: { $0.manualOrder != nil })
        var finalApps: [WebApp] = []
        for (index, id) in orderedIDs.enumerated() {
            guard var app = byID[id] else { continue }
            if needsOrder {
                if let entry = replacementEntries[id] {
                    // Replacement keeps pack entry order (use entry.manualOrder if present? order is derived)
                    app.manualOrder = index
                    _ = entry
                } else if addedIDs.contains(id) {
                    app.manualOrder = index
                } else if store.apps.first(where: { $0.id == id })?.manualOrder != nil || hasPackOrder {
                    app.manualOrder = index
                }
            }
            finalApps.append(app)
        }
        guard !finalApps.isEmpty else { return .failure(.applyFailed) }
        store.replaceAllForPackApply(finalApps)
        lastReceipt = LastReceipt(beforeApps: beforeApps,
                                  beforeOrderedIDs: currentOrdered.map(\.id),
                                  addedIDs: addedIDs, replacedIDs: replacedIDs)
        pendingPlan = nil
        var skipped = 0, unchanged = 0, invalid = 0
        for entry in pending.plan.entries {
            switch entry.status {
            case .conflict: if parsed[entry.index] == nil || parsed[entry.index] == .skip { skipped += 1 }
            case .unchanged: unchanged += 1
            case .invalid: invalid += 1
            case .new: break
            }
        }
        return .success(ApplyReceipt(added: addedIDs.count, replaced: replacedIDs.count,
                                     skipped: skipped, unchanged: unchanged, invalid: invalid,
                                     undoAvailable: lastReceipt != nil))
    }

    // MARK: - Undo

    static func undo() -> Result<UndoReceipt, WebAppPackCore.Failure> {
        guard let receipt = lastReceipt else { return .failure(.undoUnavailable) }
        WebAppStore.shared.replaceAllForPackApply(receipt.beforeApps)
        lastReceipt = nil
        return .success(UndoReceipt(restored: receipt.addedIDs.count + receipt.replacedIDs.count,
                                    count: receipt.beforeApps.count))
    }
}
