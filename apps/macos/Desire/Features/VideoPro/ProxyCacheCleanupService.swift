import Foundation

/// VideoPro 代理缓存清理策略与安全清理计划服务（v0.9.43 V-15）。
///
/// 只读预览在后台 detached 扫描 `StorageRoot/VideoProProxies`（只 stat、不读媒体、
/// 不跟随符号链接）；应用必须确认、防并发、重新计算新鲜计划并逐项删除/回执，
/// 只移除成功清理项对应的 manifest 条目，绝不触碰源媒体/工程/导出/代理生成开关。
@MainActor
enum ProxyCacheCleanupService {
    static let policyKey = "videopro.proxyCleanupPolicy"
    private static var applying = false

    nonisolated private struct ScanResult: Sendable {
        var files: [ProxyCacheCleanupCore.ProxyFile]
        var truncated: Bool
        var warnings: [String]
        var failed: Bool
    }

    // MARK: - Messages / failure payloads

    static func message(for code: String) -> String {
        switch code {
        case "invalid-policy":
            return String(localized: "The cleanup policy is outside the allowed range.")
        case "invalid-path":
            return String(localized: "A proxy path was outside the proxy storage folder or was not a regular file.")
        case "scan-failed":
            return String(localized: "The proxy storage folder could not be scanned.")
        case "confirm-required":
            return String(localized: "Confirmation is required before cleaning up proxies.")
        case "apply-busy":
            return String(localized: "A proxy cleanup is already running.")
        case "delete-failed":
            return String(localized: "The proxy file could not be deleted.")
        default:
            return code
        }
    }

    static func failurePayload(_ failure: ProxyCacheCleanupCore.Failure) -> [String: Any] {
        ["ok": false, "code": failure.rawValue, "error": "Error: \(failure.rawValue)"]
    }

    // MARK: - Policy persistence (local only)

    static func loadPolicy() -> ProxyCacheCleanupCore.CleanupPolicy {
        let defaults = AppPrefs.defaults
        guard let data = defaults.data(forKey: policyKey),
              let decoded = try? JSONDecoder().decode(
                  ProxyCacheCleanupCore.CleanupPolicy.self, from: data),
              case .success(let normalized) = ProxyCacheCleanupCore.normalizePolicy(decoded) else {
            return ProxyCacheCleanupCore.CleanupPolicy()
        }
        return normalized
    }

    @discardableResult
    static func savePolicy(_ policy: ProxyCacheCleanupCore.CleanupPolicy) -> Bool {
        guard case .success(let normalized) = ProxyCacheCleanupCore.normalizePolicy(policy),
              let data = try? JSONEncoder().encode(normalized) else {
            return false
        }
        AppPrefs.defaults.set(data, forKey: policyKey)
        return true
    }

    // MARK: - Protection sets

    /// 当前所有打开/活动编辑器会话源素材对应的代理路径（与 ProxyMediaStore 同命名/同条目）。
    static func protectedProxyPaths() -> Set<String> {
        let store = ProxyMediaStore.shared
        let openSources = VideoEditorStore.openedSourcePaths()
        var out = Set<String>()
        for sourcePath in openSources {
            let derived = ProxyMediaStore.proxyLocation(
                for: URL(fileURLWithPath: sourcePath)).standardizedFileURL.path
            out.insert(derived)
            if let entry = store.entries[sourcePath] {
                out.insert(URL(fileURLWithPath: entry.proxyPath).standardizedFileURL.path)
            }
        }
        let normalizedOpen = Set(openSources.map {
            URL(fileURLWithPath: $0).standardizedFileURL.path
        })
        for entry in store.entries.values {
            let sourceNorm = URL(fileURLWithPath: entry.sourcePath).standardizedFileURL.path
            if normalizedOpen.contains(sourceNorm) {
                out.insert(URL(fileURLWithPath: entry.proxyPath).standardizedFileURL.path)
            }
        }
        return out
    }

    /// `ProxyMediaStore.states == .generating` 的源对应代理路径。
    static func generatingProxyPaths() -> Set<String> {
        let store = ProxyMediaStore.shared
        var out = Set<String>()
        for (sourcePath, state) in store.states where state == .generating {
            let derived = ProxyMediaStore.proxyLocation(
                for: URL(fileURLWithPath: sourcePath)).standardizedFileURL.path
            out.insert(derived)
            if let entry = store.entries[sourcePath] {
                out.insert(URL(fileURLWithPath: entry.proxyPath).standardizedFileURL.path)
            }
        }
        return out
    }

    // MARK: - Directory scanning (no symlink following, stat only)

    nonisolated static func isSymlink(_ path: String) -> Bool {
        if (try? FileManager.default.destinationOfSymbolicLink(atPath: path)) != nil {
            return true
        }
        return (try? URL(fileURLWithPath: path).resourceValues(forKeys: [.isSymbolicLinkKey]))?
            .isSymbolicLink == true
    }

    nonisolated private static func scanDirectory(rootPath: String) -> ScanResult {
        let fm = FileManager.default
        var result = ScanResult(files: [], truncated: false, warnings: [], failed: false)
        if isSymlink(rootPath) {
            result.warnings.append("root-symlink")
            return result
        }
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: rootPath, isDirectory: &isDirectory) else {
            return result
        }
        guard isDirectory.boolValue else {
            result.warnings.append("root-not-directory")
            return result
        }
        guard let names = try? fm.contentsOfDirectory(atPath: rootPath) else {
            result.failed = true
            return result
        }
        var count = 0
        for name in names.sorted() {
            if Task.isCancelled { break }
            if name.hasPrefix(".") || name == "manifest.json" { continue }
            if count >= ProxyCacheCleanupCore.maxScanFiles {
                result.truncated = true
                break
            }
            let full = (rootPath as NSString).appendingPathComponent(name)
            if isSymlink(full) {
                result.files.append(ProxyCacheCleanupCore.ProxyFile(
                    path: full, bytes: 0, modifiedAt: .distantPast,
                    isRegularFile: false, isSymlink: true))
                count += 1
                continue
            }
            guard let attrs = try? fm.attributesOfItem(atPath: full) else {
                result.warnings.append("unreadable-entry: \(full)")
                count += 1
                continue
            }
            let fileType = attrs[.type] as? FileAttributeType
            let isRegular = fileType == FileAttributeType.typeRegular
            let modified = (attrs[.modificationDate] as? Date) ?? .distantPast
            let size = (attrs[.size] as? NSNumber)?.int64Value ?? 0
            result.files.append(ProxyCacheCleanupCore.ProxyFile(
                path: full,
                bytes: isRegular ? max(0, size) : 0,
                modifiedAt: modified,
                isRegularFile: isRegular,
                isSymlink: false))
            count += 1
        }
        return result
    }

    /// 路径标准化且在 root 内，同时 root 与沿途组件均不是符号链接。
    nonisolated private static func isPathSafe(_ path: String, root: String) -> Bool {
        guard ProxyCacheCleanupCore.validateProxyPath(path, root: root),
              let normalizedPath = ProxyCacheCleanupCore.normalizedPath(path),
              let normalizedRoot = ProxyCacheCleanupCore.normalizedPath(root) else {
            return false
        }
        if isSymlink(normalizedRoot) { return false }
        let rootComponents = URL(fileURLWithPath: normalizedRoot).pathComponents
        let pathComponents = URL(fileURLWithPath: normalizedPath).pathComponents
        guard pathComponents.count > rootComponents.count else { return false }
        var current = normalizedRoot
        for component in pathComponents[rootComponents.count...] {
            current = (current as NSString).appendingPathComponent(component)
            if isSymlink(current) { return false }
        }
        return true
    }

    // MARK: - Planning

    private static func entryInputs() -> [ProxyCacheCleanupCore.EntryInput] {
        ProxyMediaStore.shared.entries.values.map { entry in
            ProxyCacheCleanupCore.EntryInput(
                sourcePath: entry.sourcePath,
                proxyPath: entry.proxyPath,
                sourceModified: entry.sourceModified,
                sourceSize: entry.sourceSize)
        }.sorted { lhs, rhs in
            if lhs.proxyPath != rhs.proxyPath { return lhs.proxyPath < rhs.proxyPath }
            return lhs.sourcePath < rhs.sourcePath
        }
    }

    private static func rootPath() -> String {
        ProxyMediaStore.proxyDirectoryURL.standardizedFileURL.path
    }

    private static func buildPlan(policy: ProxyCacheCleanupCore.CleanupPolicy,
                                  now: Date)
        async -> Result<ProxyCacheCleanupCore.Plan, ProxyCacheCleanupCore.Failure> {
        let entries = entryInputs()
        let protected = protectedProxyPaths()
        let generating = generatingProxyPaths()
        let root = rootPath()
        let task = Task.detached(priority: .utility) {
            () -> Result<ProxyCacheCleanupCore.Plan, ProxyCacheCleanupCore.Failure> in
            let scan = scanDirectory(rootPath: root)
            if scan.failed { return .failure(.scanFailed) }
            let planResult = ProxyCacheCleanupCore.plan(
                entries: entries,
                files: scan.files,
                protectedProxyPaths: protected,
                generatingProxyPaths: generating,
                policy: policy,
                now: now)
            switch planResult {
            case .failure(let failure):
                return .failure(failure)
            case .success(var plan):
                if scan.truncated {
                    plan.truncated = true
                    plan.warnings.append("scan-truncated")
                }
                if !scan.warnings.isEmpty {
                    plan.warnings.append(contentsOf: scan.warnings)
                }
                plan.warnings = Array(Set(plan.warnings)).sorted()
                return .success(plan)
            }
        }
        return await task.value
    }

    /// Sheet/服务内部使用的类型化预览。
    static func previewPlan(policyOverride: ProxyCacheCleanupCore.CleanupPolicy? = nil,
                            now: Date = Date())
        async -> Result<ProxyCacheCleanupCore.Plan, ProxyCacheCleanupCore.Failure> {
        let requested = policyOverride ?? loadPolicy()
        let policy: ProxyCacheCleanupCore.CleanupPolicy
        switch ProxyCacheCleanupCore.normalizePolicy(requested) {
        case .failure(let failure): return .failure(failure)
        case .success(let normalized): policy = normalized
        }
        return await buildPlan(policy: policy, now: now)
    }

    // MARK: - Preview / Apply

    static func preview(policyOverride: ProxyCacheCleanupCore.CleanupPolicy? = nil,
                        now: Date = Date()) async -> [String: Any] {
        switch await previewPlan(policyOverride: policyOverride, now: now) {
        case .failure(let failure):
            return failurePayload(failure)
        case .success(let plan):
            return ProxyCacheCleanupCore.planBridgeJSON(plan)
        }
    }

    private static func policyJSON(_ policy: ProxyCacheCleanupCore.CleanupPolicy) -> [String: Any] {
        [
            "maxBytes": policy.maxBytes,
            "maxAgeDays": policy.maxAgeDays,
            "removeOrphans": policy.removeOrphans,
            "removeStale": policy.removeStale,
        ]
    }

    static func apply(policyOverride: ProxyCacheCleanupCore.CleanupPolicy? = nil,
                      confirm: Bool, now: Date = Date()) async -> [String: Any] {
        guard confirm else { return failurePayload(.confirmRequired) }
        guard !applying else { return failurePayload(.applyBusy) }
        applying = true
        defer { applying = false }

        let requested = policyOverride ?? loadPolicy()
        let policy: ProxyCacheCleanupCore.CleanupPolicy
        switch ProxyCacheCleanupCore.normalizePolicy(requested) {
        case .failure(let failure): return failurePayload(failure)
        case .success(let normalized): policy = normalized
        }

        let plan: ProxyCacheCleanupCore.Plan
        switch await buildPlan(policy: policy, now: now) {
        case .failure(let failure): return failurePayload(failure)
        case .success(let fresh): plan = fresh
        }

        let fm = FileManager.default
        let root = rootPath()
        var failed: [[String: Any]] = []
        var deletedCount = 0
        var reclaimedBytes: Int64 = 0
        var skippedProtectedDuringApply = 0
        var successfulProxyPaths = Set<String>()

        // 保护集合在扫描返回后重取：扫描期间新打开/生成中的代理绝不删。
        let protectedNow = protectedProxyPaths().union(generatingProxyPaths())
        for item in plan.items {
            let normalized = ProxyCacheCleanupCore.normalizedPath(item.proxyPath)
                ?? item.proxyPath
            if protectedNow.contains(normalized) {
                skippedProtectedDuringApply += 1
                continue
            }
            guard ProxyCacheCleanupCore.validateProxyPath(normalized, root: root),
                  isPathSafe(normalized, root: root) else {
                failed.append(["path": normalized, "code": "invalid-path"])
                continue
            }
            if isSymlink(normalized) {
                failed.append(["path": normalized, "code": "invalid-path"])
                continue
            }
            var isDirectory: ObjCBool = false
            if fm.fileExists(atPath: normalized, isDirectory: &isDirectory) {
                guard !isDirectory.boolValue,
                      let attrs = try? fm.attributesOfItem(atPath: normalized),
                      let fileType = attrs[.type] as? FileAttributeType,
                      fileType == FileAttributeType.typeRegular else {
                    failed.append(["path": normalized, "code": "invalid-path"])
                    continue
                }
                do {
                    try fm.removeItem(atPath: normalized)
                } catch {
                    failed.append(["path": normalized, "code": "delete-failed"])
                    continue
                }
                deletedCount += 1
                reclaimedBytes += max(0, item.bytes)
                successfulProxyPaths.insert(normalized)
            } else {
                // 扫描后文件已不存在：按已清理处理，清理残留 manifest 条目。
                successfulProxyPaths.insert(normalized)
            }
        }

        if !successfulProxyPaths.isEmpty {
            ProxyMediaStore.shared.removeEntries(for: successfulProxyPaths)
        }

        var reasonCounts: [String: Int] = [
            ProxyCacheCleanupCore.Reason.stale.rawValue: 0,
            ProxyCacheCleanupCore.Reason.orphan.rawValue: 0,
            ProxyCacheCleanupCore.Reason.overAge.rawValue: 0,
            ProxyCacheCleanupCore.Reason.overBudget.rawValue: 0,
        ]
        for item in plan.items {
            reasonCounts[item.reason.rawValue, default: 0] += 1
        }
        let projected = max(0, plan.scannedBytes - reclaimedBytes)
        return [
            "ok": true,
            "deletedCount": deletedCount,
            "reclaimedBytes": reclaimedBytes,
            "failed": failed,
            "skippedProtected": plan.protectedPaths.count + skippedProtectedDuringApply,
            "projectedBytes": projected,
            "policy": policyJSON(policy),
            "planReasonCounts": reasonCounts,
        ]
    }
}
