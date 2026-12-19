import Foundation

/// VideoPro 代理缓存清理策略与安全清理计划纯逻辑（v0.9.43 V-15，Foundation-only）。
///
/// 只处理 `VideoProProxies` 目录中的普通代理文件与 `ProxyMediaStore` manifest：
/// 保护当前打开编辑器引用的素材代理与生成中代理；按预算/年龄/孤儿/失效分类。
/// 不读取媒体内容（只 stat 源文件），不跟随或删除符号链接，不触碰源媒体/工程/导出。
nonisolated enum ProxyCacheCleanupCore {
    static let minMaxBytes: Int64 = 64 * 1024 * 1024          // 64 MB
    static let maxMaxBytes: Int64 = 64 * 1024 * 1024 * 1024   // 64 GB
    static let defaultMaxBytes: Int64 = 2 * 1024 * 1024 * 1024 // 2 GB
    static let defaultMaxAgeDays = 30
    static let maxAgeDaysRange = 1...365
    static let maxScanFiles = 5000
    static let maxPlanItems = 5000

    struct CleanupPolicy: Codable, Equatable, Sendable {
        var maxBytes: Int64 = ProxyCacheCleanupCore.defaultMaxBytes
        var maxAgeDays: Int = ProxyCacheCleanupCore.defaultMaxAgeDays   // 0 = 关闭年龄淘汰
        var removeOrphans: Bool = true
        var removeStale: Bool = true

        init(maxBytes: Int64 = ProxyCacheCleanupCore.defaultMaxBytes,
             maxAgeDays: Int = ProxyCacheCleanupCore.defaultMaxAgeDays,
             removeOrphans: Bool = true, removeStale: Bool = true) {
            self.maxBytes = maxBytes
            self.maxAgeDays = maxAgeDays
            self.removeOrphans = removeOrphans
            self.removeStale = removeStale
        }

        private enum CodingKeys: String, CodingKey {
            case maxBytes, maxAgeDays, removeOrphans, removeStale
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            maxBytes = try container.decodeIfPresent(Int64.self, forKey: .maxBytes)
                ?? ProxyCacheCleanupCore.defaultMaxBytes
            maxAgeDays = try container.decodeIfPresent(Int.self, forKey: .maxAgeDays)
                ?? ProxyCacheCleanupCore.defaultMaxAgeDays
            removeOrphans = try container.decodeIfPresent(Bool.self, forKey: .removeOrphans) ?? true
            removeStale = try container.decodeIfPresent(Bool.self, forKey: .removeStale) ?? true
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(maxBytes, forKey: .maxBytes)
            try container.encode(maxAgeDays, forKey: .maxAgeDays)
            try container.encode(removeOrphans, forKey: .removeOrphans)
            try container.encode(removeStale, forKey: .removeStale)
        }
    }

    struct EntryInput: Equatable, Sendable {
        var sourcePath: String
        var proxyPath: String
        var sourceModified: Double
        var sourceSize: Int64
    }

    struct ProxyFile: Equatable, Sendable {
        var path: String
        var bytes: Int64
        var modifiedAt: Date
        var isRegularFile: Bool
        var isSymlink: Bool
    }

    struct PlanItem: Equatable, Sendable {
        var proxyPath: String
        var sourcePath: String?
        var bytes: Int64
        var reason: Reason
        var lastModifiedAt: Date
    }

    enum Reason: String, Codable, Equatable, Sendable {
        case stale = "stale"
        case orphan = "orphan"
        case overAge = "over-age"
        case overBudget = "over-budget"
    }

    struct Plan: Equatable, Sendable {
        var policy: CleanupPolicy
        var scannedBytes: Int64
        var reclaimBytes: Int64
        var projectedBytes: Int64
        var items: [PlanItem]
        var protectedPaths: [String]
        var skippedSymlinks: [String]
        var warnings: [String]
        var truncated: Bool
    }

    enum Failure: String, Error, Equatable, Sendable {
        case invalidPolicy = "invalid-policy"
        case invalidPath = "invalid-path"
        case scanFailed = "scan-failed"
        case confirmRequired = "confirm-required"
        case applyBusy = "apply-busy"
        case deleteFailed = "delete-failed"
    }

    // MARK: - Policy

    static func normalizePolicy(_ policy: CleanupPolicy) -> Result<CleanupPolicy, Failure> {
        guard policy.maxBytes >= minMaxBytes, policy.maxBytes <= maxMaxBytes else {
            return .failure(.invalidPolicy)
        }
        guard policy.maxAgeDays == 0 || maxAgeDaysRange.contains(policy.maxAgeDays) else {
            return .failure(.invalidPolicy)
        }
        return .success(CleanupPolicy(
            maxBytes: policy.maxBytes, maxAgeDays: policy.maxAgeDays,
            removeOrphans: policy.removeOrphans, removeStale: policy.removeStale))
    }

    // MARK: - Paths

    /// 路径标准化（展开 `~`、合并 `.`/`..`）；仅接受绝对路径。
    static func normalizedPath(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("\0") else { return nil }
        let expanded = (trimmed as NSString).expandingTildeInPath
        guard expanded.hasPrefix("/") else { return nil }
        let path = URL(fileURLWithPath: expanded).standardizedFileURL.path
        guard !path.isEmpty else { return nil }
        return path
    }

    /// 标准化后必须严格位于 `root` 目录内（拒绝 `..` 越界与 root 自身）。
    static func validateProxyPath(_ path: String, root: String) -> Bool {
        guard let normalizedTarget = normalizedPath(path),
              let normalizedRoot = normalizedPath(root),
              normalizedRoot != "/" else { return false }
        guard normalizedTarget != normalizedRoot else { return false }
        let rootComponents = URL(fileURLWithPath: normalizedRoot).pathComponents
        let pathComponents = URL(fileURLWithPath: normalizedTarget).pathComponents
        guard pathComponents.count > rootComponents.count else { return false }
        return Array(pathComponents.prefix(rootComponents.count)) == rootComponents
    }

    // MARK: - Planning

    private struct ManifestInfo {
        var sourcePath: String
        var sourceModified: Double
        var sourceSize: Int64
    }

    private struct SelectedItem {
        var file: ProxyFile
        var reason: Reason
        var sourcePath: String?
    }

    /// 只读 stat 源文件（不读取媒体内容），判断 manifest 快照是否失效。
    private static func sourceIsStale(_ info: ManifestInfo) -> Bool {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: info.sourcePath) else {
            return true
        }
        let modified = (attrs[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        let size = (attrs[.size] as? NSNumber)?.int64Value ?? 0
        return abs(modified - info.sourceModified) >= 0.5 || size != info.sourceSize
    }

    private static let reasonRank: [Reason: Int] = [
        .stale: 0, .orphan: 1, .overAge: 2, .overBudget: 3,
    ]

    static func plan(entries: [EntryInput], files: [ProxyFile],
                     protectedProxyPaths: Set<String>, generatingProxyPaths: Set<String>,
                     policy: CleanupPolicy, now: Date) -> Result<Plan, Failure> {
        let normalizedPolicy: CleanupPolicy
        switch normalizePolicy(policy) {
        case .failure(let failure): return .failure(failure)
        case .success(let value): normalizedPolicy = value
        }

        var warnings = Set<String>()
        var skippedSymlinks = Set<String>()
        var normalizedFiles: [(path: String, file: ProxyFile)] = []

        for file in files {
            guard let path = normalizedPath(file.path) else {
                warnings.insert("invalid-path")
                continue
            }
            if file.isSymlink {
                skippedSymlinks.insert(path)
                warnings.insert("skipped-symlink: \(path)")
                continue
            }
            if !file.isRegularFile {
                warnings.insert("skipped-non-regular: \(path)")
                continue
            }
            if (path as NSString).lastPathComponent == "manifest.json" {
                // manifest 是元数据，不是代理文件。
                continue
            }
            normalizedFiles.append((path, file))
        }

        normalizedFiles.sort { lhs, rhs in
            if lhs.path != rhs.path { return lhs.path < rhs.path }
            if lhs.file.modifiedAt != rhs.file.modifiedAt {
                return lhs.file.modifiedAt < rhs.file.modifiedAt
            }
            return lhs.file.bytes < rhs.file.bytes
        }
        var uniqueFiles: [(path: String, file: ProxyFile)] = []
        var seenPaths = Set<String>()
        for item in normalizedFiles where seenPaths.insert(item.path).inserted {
            uniqueFiles.append(item)
        }

        var truncated = false
        if uniqueFiles.count > maxScanFiles {
            uniqueFiles = Array(uniqueFiles.prefix(maxScanFiles))
            truncated = true
            warnings.insert("scan-truncated")
        }

        var manifestByProxy: [String: [ManifestInfo]] = [:]
        for entry in entries {
            guard let proxyPath = normalizedPath(entry.proxyPath), !proxyPath.isEmpty else {
                warnings.insert("invalid-entry")
                continue
            }
            manifestByProxy[proxyPath, default: []].append(ManifestInfo(
                sourcePath: entry.sourcePath,
                sourceModified: entry.sourceModified,
                sourceSize: entry.sourceSize))
        }
        for key in manifestByProxy.keys {
            manifestByProxy[key]?.sort { $0.sourcePath < $1.sourcePath }
        }

        let protectedSet = Set(protectedProxyPaths.compactMap { normalizedPath($0) })
            .union(Set(generatingProxyPaths.compactMap { normalizedPath($0) }))
        let ageSeconds: TimeInterval? = normalizedPolicy.maxAgeDays > 0
            ? Double(normalizedPolicy.maxAgeDays) * 86_400 : nil

        var scannedBytes: Int64 = 0
        var protectedPaths = Set<String>()
        var selected: [SelectedItem] = []
        var budgetCandidates: [(path: String, file: ProxyFile, sourcePath: String)] = []

        for item in uniqueFiles {
            let path = item.path
            let file = item.file
            let bytes = max(0, file.bytes)
            scannedBytes += bytes

            if protectedSet.contains(path) {
                protectedPaths.insert(path)
                continue
            }

            let infos = manifestByProxy[path] ?? []
            if infos.isEmpty {
                if normalizedPolicy.removeOrphans {
                    selected.append(SelectedItem(
                        file: file, reason: .orphan, sourcePath: nil))
                }
                continue
            }

            let staleFlags = infos.map { sourceIsStale($0) }
            if staleFlags.allSatisfy({ $0 }) {
                if normalizedPolicy.removeStale {
                    selected.append(SelectedItem(
                        file: file, reason: .stale, sourcePath: infos.first?.sourcePath))
                }
                continue
            }
            guard let validIndex = staleFlags.firstIndex(where: { !$0 }) else { continue }
            let validInfo = infos[validIndex]
            if let ageSeconds, now.timeIntervalSince(file.modifiedAt) > ageSeconds {
                selected.append(SelectedItem(
                    file: file, reason: .overAge, sourcePath: validInfo.sourcePath))
            } else {
                budgetCandidates.append((path, file, validInfo.sourcePath))
            }
        }

        // 非 stale/orphan/over-age 的候选按代理文件 mtime 最旧优先淘汰到预算内。
        budgetCandidates.sort { lhs, rhs in
            if lhs.file.modifiedAt != rhs.file.modifiedAt {
                return lhs.file.modifiedAt < rhs.file.modifiedAt
            }
            return lhs.path < rhs.path
        }
        var reclaim = selected.reduce(Int64(0)) { $0 + max(0, $1.file.bytes) }
        for candidate in budgetCandidates {
            if scannedBytes - reclaim <= normalizedPolicy.maxBytes { break }
            selected.append(SelectedItem(
                file: candidate.file, reason: .overBudget, sourcePath: candidate.sourcePath))
            reclaim += max(0, candidate.file.bytes)
        }

        // 排序：原因 stale → orphan → over-age → over-budget，再按 mtime 最旧优先。
        var items: [PlanItem] = selected.map { item in
            let normalized = normalizedPath(item.file.path) ?? item.file.path
            return PlanItem(
                proxyPath: normalized,
                sourcePath: item.sourcePath,
                bytes: max(0, item.file.bytes),
                reason: item.reason,
                lastModifiedAt: item.file.modifiedAt)
        }
        items.sort { lhs, rhs in
            let leftRank = reasonRank[lhs.reason] ?? Int.max
            let rightRank = reasonRank[rhs.reason] ?? Int.max
            if leftRank != rightRank { return leftRank < rightRank }
            if lhs.lastModifiedAt != rhs.lastModifiedAt {
                return lhs.lastModifiedAt < rhs.lastModifiedAt
            }
            return lhs.proxyPath < rhs.proxyPath
        }
        var deduped: [PlanItem] = []
        var seenItemPaths = Set<String>()
        for item in items where seenItemPaths.insert(item.proxyPath).inserted {
            deduped.append(item)
        }
        items = deduped
        if items.count > maxPlanItems {
            items = Array(items.prefix(maxPlanItems))
            truncated = true
            warnings.insert("plan-truncated")
        }

        let finalReclaim = items.reduce(Int64(0)) { $0 + max(0, $1.bytes) }
        let projected = max(0, scannedBytes - finalReclaim)
        let plan = Plan(
            policy: normalizedPolicy,
            scannedBytes: scannedBytes,
            reclaimBytes: finalReclaim,
            projectedBytes: projected,
            items: items,
            protectedPaths: protectedPaths.sorted(),
            skippedSymlinks: skippedSymlinks.sorted(),
            warnings: warnings.sorted(),
            truncated: truncated)
        return .success(plan)
    }

    // MARK: - Bridge JSON

    private static func policyJSON(_ policy: CleanupPolicy) -> [String: Any] {
        [
            "maxBytes": policy.maxBytes,
            "maxAgeDays": policy.maxAgeDays,
            "removeOrphans": policy.removeOrphans,
            "removeStale": policy.removeStale,
        ]
    }

    private static func itemJSON(_ item: PlanItem) -> [String: Any] {
        var row: [String: Any] = [
            "proxyPath": item.proxyPath,
            "bytes": item.bytes,
            "reason": item.reason.rawValue,
            "modifiedAt": item.lastModifiedAt.timeIntervalSince1970,
        ]
        if let sourcePath = item.sourcePath {
            row["sourcePath"] = sourcePath
        }
        return row
    }

    /// 只返回路径/字节/mtime/原因/计数；绝不包含源文件内容。
    static func planBridgeJSON(_ plan: Plan) -> [String: Any] {
        [
            "ok": true,
            "policy": policyJSON(plan.policy),
            "scannedBytes": plan.scannedBytes,
            "reclaimBytes": plan.reclaimBytes,
            "projectedBytes": plan.projectedBytes,
            "items": plan.items.map(itemJSON),
            "protectedCount": plan.protectedPaths.count,
            "skippedSymlinks": plan.skippedSymlinks,
            "warnings": plan.warnings,
            "truncated": plan.truncated,
        ]
    }
}
