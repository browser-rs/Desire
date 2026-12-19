import CryptoKit
import Foundation

/// 扩展更新前快照 / 差异 / 回滚纯逻辑（v0.9.43 B-14，Foundation + CryptoKit）。
///
/// 快照目录：`StorageRoot/plugin-history/<pluginID>/<entryID>/{meta.json,plugin.json,resources/}`。
/// 每插件最多 3 个有效版本、全局 120 条 / 256MB、单快照资源 + 配置 ≤ 50MB。
/// 回滚保留当前 id/createdAt/isEnabled/pinned，其余配置来自快照，可选授权按
/// `ExtensionCapabilityCore.sanitizeGranted` 重过滤。
nonisolated enum PluginHistoryCore {
    static let schema = "plugin-history/1"
    static let maxVersionsPerPlugin = 3
    static let maxSnapshotBytes = PluginResources.sizeCapBytes
    static let maxTotalBytes = 256 * 1024 * 1024
    static let maxTotalEntries = 120
    static let maxResourceFiles = 2_000

    enum Reason: String, Codable, Equatable, Sendable {
        case update
        case edit
        case beforeRestore = "before-restore"
        case restore
    }

    struct EntryMeta: Codable, Equatable, Sendable, Identifiable {
        var id: String
        var pluginID: UUID
        var capturedAt: Date
        var reason: Reason
        var name: String
        var version: String
        var packageHash: String?
        var signatureVerified: Bool?
        var resourcesBytes: Int
        var resourceFileCount: Int
        var contentHash: String
    }

    struct DiffSummary: Equatable, Sendable {
        var changedFields: [String]
        var addedPermissions: [String]
        var removedPermissions: [String]
        var addedHostPermissions: [String]
        var removedHostPermissions: [String]
        var addedOptionalPermissions: [String]
        var removedOptionalPermissions: [String]
        var codeChanged: Bool
        var popupChanged: Bool
        var backgroundChanged: Bool
        var resourcesChanged: Bool
        var resourceFilesAdded: Int
        var resourceFilesRemoved: Int
        var resourceFilesChanged: Int
        var resourceBytesDelta: Int
    }

    enum Failure: String, Error, Equatable, Sendable {
        case invalidInput = "invalid-input"
        case invalidID = "invalid-id"
        case pluginNotFound = "plugin-not-found"
        case historyNotFound = "history-not-found"
        case invalidHistory = "invalid-history"
        case resourcesTooLarge = "resources-too-large"
        case historyWriteFailed = "history-write-failed"
        case confirmRequired = "confirm-required"
        case restoreFailed = "restore-failed"
        case writeFailed = "write-failed"
    }

    // MARK: - IDs

    static func makeID(now: Date = Date(), uuid: UUID = UUID()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let stamp = formatter.string(from: now)
        let suffix = String(uuid.uuidString.lowercased().prefix(8))
        return "history-\(stamp)-\(suffix)"
    }

    static func validateID(_ raw: String) -> Bool {
        parseIDDate(raw) != nil
    }

    static func parseIDDate(_ raw: String) -> Date? {
        guard raw.count == 32, raw.hasPrefix("history-") else { return nil }
        let rest = raw.dropFirst("history-".count)
        let parts = rest.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3,
              parts[0].count == 8, parts[1].count == 6, parts[2].count == 8 else { return nil }
        func digits(_ text: Substring) -> Bool {
            text.unicodeScalars.allSatisfy { $0.value >= 48 && $0.value <= 57 }
        }
        guard digits(parts[0]), digits(parts[1]),
              parts[2].unicodeScalars.allSatisfy({
                  ($0.value >= 48 && $0.value <= 57) || ($0.value >= 97 && $0.value <= 102)
              }),
              let year = Int(parts[0].prefix(4)),
              let month = Int(parts[0].suffix(4).prefix(2)),
              let day = Int(parts[0].suffix(2)),
              let hour = Int(parts[1].prefix(2)),
              let minute = Int(parts[1].suffix(4).prefix(2)),
              let second = Int(parts[1].suffix(2)) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        var components = DateComponents()
        components.calendar = calendar
        components.timeZone = calendar.timeZone
        components.year = year
        components.month = month
        components.day = day
        components.hour = hour
        components.minute = minute
        components.second = second
        guard let date = calendar.date(from: components) else { return nil }
        let check = calendar.dateComponents(
            [.year, .month, .day, .hour, .minute, .second], from: date)
        guard check.year == year, check.month == month, check.day == day,
              check.hour == hour, check.minute == minute, check.second == second else {
            return nil
        }
        return date
    }

    // MARK: - Path / hashing helpers

    /// 快照资源相对路径：拒绝绝对路径、`..` / `.` 段、反斜杠、空段、
    /// `file:` 前缀与首尾空白（与 `PluginResources.sanitizedRelativePath`
    /// 同一安全口径；Core 不调用 MainActor 静态方法）。
    static func isValidResourcePath(_ raw: String) -> Bool {
        guard !raw.isEmpty, raw.count <= 1_024 else { return false }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed == raw,
              !raw.hasPrefix("/"),
              !raw.contains("\\"),
              !raw.contains("//"),
              !raw.lowercased().hasPrefix("file:") else { return false }
        let parts = raw.split(separator: "/", omittingEmptySubsequences: false)
        guard !parts.isEmpty else { return false }
        return parts.allSatisfy { !$0.isEmpty && $0 != "." && $0 != ".." }
    }

    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private struct CanonicalPlugin: Encodable {
        var id: String
        var name: String
        var description: String
        var version: String
        var author: String
        var urlPatterns: [String]
        var excludePatterns: [String]
        var runAt: String
        var jsCode: String
        var cssCode: String
        var isEnabled: Bool
        var createdAt: Double
        var pinned: Bool?
        var icon: String?
        var popupHTML: String?
        var iconPNG: Data?
        var popupBaseOrigin: String?
        var backgroundCode: String?
        var optionsPage: String?
        var optionsOpenInTab: Bool?
        var webAccessibleResources: [ExtensionManifestCore.WAREntry]?
        var contentScripts: [ExtensionManifestCore.ContentScript]?
        var permissions: [String]?
        var hostPermissions: [String]?
        var optionalPermissions: [String]?
        var grantedOptionalPermissions: [String]?
        var commands: [ExtensionCommandsCore.Command]?
        var packageHash: String?
        var signatureVerified: Bool?
        var sourceKind: String?
        var sourceURL: String?

        init(_ plugin: Plugin) {
            id = plugin.id.uuidString
            name = plugin.name
            description = plugin.description
            version = plugin.version
            author = plugin.author
            urlPatterns = plugin.urlPatterns
            excludePatterns = plugin.excludePatterns
            runAt = plugin.runAt.rawValue
            jsCode = plugin.jsCode
            cssCode = plugin.cssCode
            isEnabled = plugin.isEnabled
            createdAt = plugin.createdAt.timeIntervalSinceReferenceDate
            pinned = plugin.pinned
            icon = plugin.icon
            popupHTML = plugin.popupHTML
            iconPNG = plugin.iconPNG
            popupBaseOrigin = plugin.popupBaseOrigin
            backgroundCode = plugin.backgroundCode
            optionsPage = plugin.optionsPage
            optionsOpenInTab = plugin.optionsOpenInTab
            webAccessibleResources = plugin.webAccessibleResources
            contentScripts = plugin.contentScripts
            permissions = plugin.permissions
            hostPermissions = plugin.hostPermissions
            optionalPermissions = plugin.optionalPermissions
            grantedOptionalPermissions = plugin.grantedOptionalPermissions
            commands = plugin.commands
            packageHash = plugin.packageHash
            signatureVerified = plugin.signatureVerified
            sourceKind = plugin.sourceKind
            sourceURL = plugin.sourceURL
        }
    }

    private struct HashPayload: Encodable {
        var schema: String
        var plugin: CanonicalPlugin
        var resources: [String: String]
    }

    private static func canonicalEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return encoder
    }

    /// 配置 JSON 大小（不含资源路径；用于单快照 50MB 上限校验）。
    static func canonicalConfigBytes(_ plugin: Plugin) -> Int {
        guard let data = try? canonicalEncoder().encode(CanonicalPlugin(plugin)) else {
            return Int.max
        }
        return data.count
    }

    /// 配置 + 资源清单哈希（不含 `resourcesPath` 目录名，避免同内容不同路径漂移）。
    static func contentHash(plugin: Plugin, resourceManifest: [String: String]) -> String {
        let payload = HashPayload(
            schema: schema,
            plugin: CanonicalPlugin(plugin),
            resources: resourceManifest.mapValues { $0.lowercased() })
        guard let data = try? canonicalEncoder().encode(payload) else {
            return sha256Hex(Data())
        }
        return sha256Hex(data)
    }

    // MARK: - Validation / prune

    /// 校验 meta / plugin / 资源清单的一致性。返回 nil 表示通过。
    static func validate(meta: EntryMeta, plugin: Plugin, resourceFiles: [String: Int]) -> Failure? {
        guard validateID(meta.id) else { return .invalidHistory }
        guard meta.pluginID == plugin.id else { return .invalidHistory }
        guard meta.name == plugin.name, meta.version == plugin.version else { return .invalidHistory }
        guard meta.packageHash == plugin.packageHash,
              meta.signatureVerified == plugin.signatureVerified else { return .invalidHistory }
        guard !meta.contentHash.isEmpty else { return .invalidHistory }
        guard meta.resourcesBytes >= 0, meta.resourceFileCount >= 0 else { return .invalidHistory }
        if meta.resourceFileCount > maxResourceFiles || meta.resourcesBytes > maxSnapshotBytes {
            return .resourcesTooLarge
        }
        if resourceFiles.count > maxResourceFiles { return .resourcesTooLarge }
        var total = 0
        for (path, size) in resourceFiles {
            guard isValidResourcePath(path) else { return .invalidInput }
            guard size >= 0 else { return .invalidInput }
            if total > maxSnapshotBytes - size { return .resourcesTooLarge }
            total += size
        }
        if total > maxSnapshotBytes { return .resourcesTooLarge }
        guard resourceFiles.count == meta.resourceFileCount else { return .invalidHistory }
        guard total == meta.resourcesBytes else { return .invalidHistory }
        let configBytes = canonicalConfigBytes(plugin)
        if configBytes > maxSnapshotBytes - total { return .resourcesTooLarge }
        return nil
    }

    /// 返回需要删除的条目 ID（按最旧优先排序）。每插件保留最新 3 个有效条目；
    /// 全局按 `totalBytes`（当前总字节，扣减被删条目的 `resourcesBytes`）与
    /// 条目数上限淘汰最旧，但不淘汰每个插件的最新一条。
    static func prune(_ metas: [EntryMeta], totalBytes: Int) -> [String] {
        guard !metas.isEmpty else { return [] }
        func newestFirst(_ a: EntryMeta, _ b: EntryMeta) -> Bool {
            if a.capturedAt != b.capturedAt { return a.capturedAt > b.capturedAt }
            return a.id > b.id
        }
        func oldestFirst(_ a: EntryMeta, _ b: EntryMeta) -> Bool {
            if a.capturedAt != b.capturedAt { return a.capturedAt < b.capturedAt }
            return a.id < b.id
        }

        var removed = Set<String>()
        var byPlugin: [UUID: [EntryMeta]] = [:]
        for meta in metas { byPlugin[meta.pluginID, default: []].append(meta) }
        for (_, group) in byPlugin {
            let sorted = group.sorted(by: newestFirst)
            for meta in sorted.dropFirst(maxVersionsPerPlugin) {
                removed.insert(meta.id)
            }
        }

        var remaining = metas.filter { !removed.contains($0.id) }
        var remainingBytes = max(0, totalBytes)
        for meta in metas where removed.contains(meta.id) {
            remainingBytes = max(0, remainingBytes - max(0, meta.resourcesBytes))
        }

        var protected = Set<String>()
        for (_, group) in byPlugin {
            if let newest = group.filter({ !removed.contains($0.id) }).sorted(by: newestFirst).first {
                protected.insert(newest.id)
            }
        }
        let candidates = remaining
            .filter { !protected.contains($0.id) }
            .sorted(by: oldestFirst)
        var cursor = 0
        while remaining.count > maxTotalEntries || remainingBytes > maxTotalBytes {
            guard cursor < candidates.count else { break }
            let candidate = candidates[cursor]
            cursor += 1
            guard !removed.contains(candidate.id) else { continue }
            removed.insert(candidate.id)
            remaining.removeAll { $0.id == candidate.id }
            remainingBytes = max(0, remainingBytes - max(0, candidate.resourcesBytes))
        }
        return metas.filter { removed.contains($0.id) }.sorted(by: oldestFirst).map(\.id)
    }

    // MARK: - Diff

    private static func setAdded(_ lhs: [String], _ rhs: [String]) -> [String] {
        let rhsSet = Set(rhs)
        var seen = Set<String>()
        return lhs.filter { !rhsSet.contains($0) && seen.insert($0).inserted }.sorted()
    }

    private static func setRemoved(_ lhs: [String], _ rhs: [String]) -> [String] {
        let lhsSet = Set(lhs)
        var seen = Set<String>()
        return rhs.filter { !lhsSet.contains($0) && seen.insert($0).inserted }.sorted()
    }

    /// 当前（current）相对快照（snapshot）的变化：added = current 有而
    /// snapshot 没有；removed = snapshot 有而 current 没有；bytesDelta = current − snapshot。
    static func diff(current: Plugin, snapshot: Plugin,
                     currentResources: [String: Int], snapshotResources: [String: Int])
        -> DiffSummary {
        let curPerm = current.permissions ?? []
        let snapPerm = snapshot.permissions ?? []
        let curHosts = current.hostPermissions ?? []
        let snapHosts = snapshot.hostPermissions ?? []
        let curOptional = current.optionalPermissions ?? []
        let snapOptional = snapshot.optionalPermissions ?? []
        let curGranted = current.grantedOptionalPermissions ?? []
        let snapGranted = snapshot.grantedOptionalPermissions ?? []

        let curKeys = Set(currentResources.keys)
        let snapKeys = Set(snapshotResources.keys)
        let addedFiles = curKeys.subtracting(snapKeys).count
        let removedFiles = snapKeys.subtracting(curKeys).count
        let changedFiles = curKeys.intersection(snapKeys).filter {
            currentResources[$0] != snapshotResources[$0]
        }.count
        let curTotal = currentResources.values.reduce(0, +)
        let snapTotal = snapshotResources.values.reduce(0, +)
        let resourcesChanged = addedFiles > 0 || removedFiles > 0 || changedFiles > 0

        let codeChanged = current.jsCode != snapshot.jsCode || current.cssCode != snapshot.cssCode
        let popupChanged = current.popupHTML != snapshot.popupHTML
            || current.popupBaseOrigin != snapshot.popupBaseOrigin
        let backgroundChanged = current.backgroundCode != snapshot.backgroundCode

        var changed: [String] = []
        if current.name != snapshot.name { changed.append("name") }
        if current.version != snapshot.version { changed.append("version") }
        if current.description != snapshot.description { changed.append("description") }
        if current.author != snapshot.author { changed.append("author") }
        if current.urlPatterns != snapshot.urlPatterns
            || current.excludePatterns != snapshot.excludePatterns {
            changed.append("patterns")
        }
        if current.runAt != snapshot.runAt { changed.append("runAt") }
        if curPerm != snapPerm { changed.append("permissions") }
        if curHosts != snapHosts { changed.append("hostPermissions") }
        if curOptional != snapOptional { changed.append("optionalPermissions") }
        if curGranted != snapGranted { changed.append("grantedOptionalPermissions") }
        if codeChanged { changed.append("code") }
        if popupChanged { changed.append("popup") }
        if backgroundChanged { changed.append("background") }
        if current.icon != snapshot.icon || current.iconPNG != snapshot.iconPNG {
            changed.append("icon")
        }
        if current.optionsPage != snapshot.optionsPage
            || current.optionsOpenInTab != snapshot.optionsOpenInTab {
            changed.append("options")
        }
        if current.webAccessibleResources != snapshot.webAccessibleResources {
            changed.append("webAccessibleResources")
        }
        if current.contentScripts != snapshot.contentScripts {
            changed.append("contentScripts")
        }
        if current.commands != snapshot.commands { changed.append("commands") }
        if current.packageHash != snapshot.packageHash
            || current.signatureVerified != snapshot.signatureVerified
            || current.sourceKind != snapshot.sourceKind
            || current.sourceURL != snapshot.sourceURL {
            changed.append("signature")
        }
        if resourcesChanged { changed.append("resources") }

        return DiffSummary(
            changedFields: changed,
            addedPermissions: setAdded(curPerm, snapPerm),
            removedPermissions: setRemoved(curPerm, snapPerm),
            addedHostPermissions: setAdded(curHosts, snapHosts),
            removedHostPermissions: setRemoved(curHosts, snapHosts),
            addedOptionalPermissions: setAdded(curOptional, snapOptional),
            removedOptionalPermissions: setRemoved(curOptional, snapOptional),
            codeChanged: codeChanged,
            popupChanged: popupChanged,
            backgroundChanged: backgroundChanged,
            resourcesChanged: resourcesChanged,
            resourceFilesAdded: addedFiles,
            resourceFilesRemoved: removedFiles,
            resourceFilesChanged: changedFiles,
            resourceBytesDelta: curTotal - snapTotal)
    }

    // MARK: - Restore mapping

    /// 恢复其余配置字段，保留当前 id/createdAt/isEnabled/pinned；可选授权按
    /// 恢复后的 optional/declared 重过滤。`resourcesPath` 由 Service 按实际
    /// 恢复的资源目录重设（这里保留快照值作为独立调用时的安全默认）。
    static func restoredPlugin(snapshot: Plugin, current: Plugin) -> Plugin {
        let kept = ExtensionCapabilityCore.sanitizeGranted(
            snapshot.grantedOptionalPermissions,
            optional: snapshot.optionalPermissions ?? [],
            declared: snapshot.permissions ?? [])
        return MainActor.assumeIsolated {
            Plugin(
                id: current.id,
                name: snapshot.name,
                description: snapshot.description,
                version: snapshot.version,
                author: snapshot.author,
                urlPatterns: snapshot.urlPatterns,
                excludePatterns: snapshot.excludePatterns,
                runAt: snapshot.runAt,
                jsCode: snapshot.jsCode,
                cssCode: snapshot.cssCode,
                isEnabled: current.isEnabled,
                createdAt: current.createdAt,
                pinned: current.pinned,
                icon: snapshot.icon,
                popupHTML: snapshot.popupHTML,
                iconPNG: snapshot.iconPNG,
                popupBaseOrigin: snapshot.popupBaseOrigin,
                backgroundCode: snapshot.backgroundCode,
                resourcesPath: snapshot.resourcesPath,
                optionsPage: snapshot.optionsPage,
                optionsOpenInTab: snapshot.optionsOpenInTab,
                webAccessibleResources: snapshot.webAccessibleResources,
                contentScripts: snapshot.contentScripts,
                permissions: snapshot.permissions,
                hostPermissions: snapshot.hostPermissions,
                optionalPermissions: snapshot.optionalPermissions,
                grantedOptionalPermissions: kept.isEmpty ? nil : kept,
                commands: snapshot.commands,
                packageHash: snapshot.packageHash,
                signatureVerified: snapshot.signatureVerified,
                sourceKind: snapshot.sourceKind,
                sourceURL: snapshot.sourceURL)
        }
    }
}
