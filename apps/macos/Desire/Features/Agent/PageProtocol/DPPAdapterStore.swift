import Combine
import Foundation
import os

/// DPP 第三方适配包仓库（2026-10-10）：`Application Support/Desire/
/// DPPAdapters/*.json`。每包一个文件，启停状态独立持久化（UserDefaults
/// `dpp.adapter.disabled`——包文件本体保持"作者原样"，启停不污染文件）。
/// 适配器清单变化的通知：打开中的页面据此重新解析协议（`WebView.Coordinator` 观察）。
extension Notification.Name {
    static let dppAdaptersChanged = Notification.Name("dppAdaptersChanged")
}

/// 解析接入点：`WebView.Coordinator.parsePageProtocol` 页面无原生声明时
/// 按本 store 的索引查适配。
@MainActor
final class DPPAdapterStore: ObservableObject {
    static let shared = DPPAdapterStore()

    @Published private(set) var adapters: [DPPAdapter] = []
    /// 加载失败的文件（文件名 → 原因），设置页透出。
    @Published private(set) var loadErrors: [String: String] = [:]
    /// 装载来源目录里的 adapter name → 文件名（启停/删除要定位文件）。
    private var fileNames: [String: String] = [:]

    private static let disabledKey = "dpp.adapter.disabled"
    private var disabled: Set<String> = []

    static var directory: URL {
        let base = StorageRoot.directory
        let dir = base.appendingPathComponent("DPPAdapters", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private init() {
        disabled = Set(AppPrefs.defaults.stringArray(forKey: Self.disabledKey) ?? [])
        autoDisabled = Set(AppPrefs.defaults.stringArray(forKey: Self.autoDisabledKey) ?? [])
        health = Self.loadHealth()
        reload()
    }

    func isEnabled(_ adapter: DPPAdapter) -> Bool {
        !disabled.contains(adapter.name)
    }

    func setEnabled(_ enabled: Bool, for name: String) {
        if enabled {
            disabled.remove(name)
            // v0.9.2 件 5：手动开启 = 再给一次机会——清自动停用与失败计数，
            // 否则开关显示"开"而适配器永远不生效（只能删包重导）。
            clearAutoDisabled(name)
        } else {
            disabled.insert(name)
        }
        AppPrefs.defaults.set(Array(disabled).sorted(), forKey: Self.disabledKey)
        objectWillChange.send()
    }

    /// host+url 命中的**第一个启用**适配器（文件名排序决定优先级——
    /// 稳定、可预期；同名场景极少，先不做包内优先级配置）。
    func adapter(for url: URL) -> DPPAdapter? {
        adapters
            .filter { isEnabled($0) && !autoDisabled.contains($0.name) && $0.matches(url: url) }
            .min { $0.name < $1.name }
    }

    // MARK: - 存活度（设计评审 #8）：适配包会随站点改版静默失效——
    // 记录每个包的抽取/动作失败次数，连续失败达到阈值在 inspect/设置页
    // 亮"疑似失效"，达到硬阈值自动禁用（用户可重新启用）。
    //
    // v0.8.3：健康记录**持久化**（此前只在内存里，重启即忘），并补上
    // 最近成功/失败时间与最近错误——运营页"这个渠道还能不能用"直接读它。

    struct Health: Codable, Equatable {
        var lastSuccessAt: Date?
        var lastFailureAt: Date?
        var successCount: Int = 0
        var failureCount: Int = 0
        var lastError: String?
        /// v0.9.33 F-03：失败类别与自动停用时刻。Optional + decodeIfPresent 兼容旧偏好。
        var lastFailureKind: String? = nil
        var failureKinds: [String: Int]? = nil
        var autoDisabledAt: Date? = nil

        enum CodingKeys: String, CodingKey {
            case lastSuccessAt, lastFailureAt, successCount, failureCount, lastError
            case lastFailureKind, failureKinds, autoDisabledAt
        }

        init() {}

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            lastSuccessAt = try c.decodeIfPresent(Date.self, forKey: .lastSuccessAt)
            lastFailureAt = try c.decodeIfPresent(Date.self, forKey: .lastFailureAt)
            successCount = try c.decodeIfPresent(Int.self, forKey: .successCount) ?? 0
            failureCount = try c.decodeIfPresent(Int.self, forKey: .failureCount) ?? 0
            lastError = try c.decodeIfPresent(String.self, forKey: .lastError)
            lastFailureKind = try c.decodeIfPresent(String.self, forKey: .lastFailureKind)
            failureKinds = try c.decodeIfPresent([String: Int].self, forKey: .failureKinds)
            autoDisabledAt = try c.decodeIfPresent(Date.self, forKey: .autoDisabledAt)
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encodeIfPresent(lastSuccessAt, forKey: .lastSuccessAt)
            try c.encodeIfPresent(lastFailureAt, forKey: .lastFailureAt)
            try c.encode(successCount, forKey: .successCount)
            try c.encode(failureCount, forKey: .failureCount)
            try c.encodeIfPresent(lastError, forKey: .lastError)
            try c.encodeIfPresent(lastFailureKind, forKey: .lastFailureKind)
            try c.encodeIfPresent(failureKinds, forKey: .failureKinds)
            try c.encodeIfPresent(autoDisabledAt, forKey: .autoDisabledAt)
        }
    }

    @Published private(set) var health: [String: Health] = [:]

    private var failureCounts: [String: Int] = [:]
    private let softThreshold = 3
    private let hardThreshold = 8
    private static let autoDisabledKey = "dpp.adapter.autodisabled"
    private static let healthKey = "dpp.adapter.health"

    private(set) var autoDisabled: Set<String> = []

    /// 适配包参与的抽取/动作失败时上报（名字来自 warnings 戳）。
    /// 默认保持旧行为（site-layout）；v0.9.33 F-03 起非结构失败只记录原因/计数，
    /// 不计入连续失败和自动停用。
    func reportFailure(adapterName: String, error: String? = nil,
                       kind: DPPAdapterHealthCore.FailureKind = .siteLayout) {
        var record = health[adapterName] ?? Health()
        var kinds = record.failureKinds ?? [:]
        kinds[kind.rawValue, default: 0] += 1
        record.failureKinds = kinds
        record.lastFailureKind = kind.rawValue
        record.lastFailureAt = Date()
        if let error, !error.isEmpty { record.lastError = error }
        let next = DPPAdapterHealthCore.nextConsecutive(record.failureCount, kind: kind)
        record.failureCount = next
        failureCounts[adapterName] = next
        if next >= hardThreshold,
           DPPAdapterHealthCore.shouldCountTowardAutoDisable(kind),
           !autoDisabled.contains(adapterName) {
            var updated = record
            let now = Date()
            updated.autoDisabledAt = now
            record = updated
            autoDisabled.insert(adapterName)
            AppPrefs.defaults.set(Array(autoDisabled), forKey: Self.autoDisabledKey)
            Log.agent.warning("adapter '\(adapterName, privacy: .public)' auto-disabled after \(self.hardThreshold) consecutive failures")
        }
        health[adapterName] = record
        persistHealth()
    }

    func reportSuccess(adapterName: String) {
        var record = health[adapterName] ?? Health()
        record.successCount += 1
        record.lastSuccessAt = Date()
        record.failureCount = 0
        record.lastError = nil
        record.lastFailureKind = nil
        record.autoDisabledAt = nil
        health[adapterName] = record
        persistHealth()
        clearAutoDisabled(adapterName)
    }

    /// 清自动停用 + 连续失败计数（手动开启/体检成功共用；v0.9.2 件 5）。
    func clearAutoDisabled(_ adapterName: String) {
        failureCounts[adapterName] = 0
        if var record = health[adapterName] {
            record.failureCount = 0
            record.lastError = nil
            record.lastFailureKind = nil
            record.autoDisabledAt = nil
            health[adapterName] = record
            persistHealth()
        }
        if autoDisabled.remove(adapterName) != nil {
            AppPrefs.defaults.set(Array(autoDisabled).sorted(), forKey: Self.autoDisabledKey)
            Log.agent.info("adapter '\(adapterName, privacy: .public)' re-enabled by user")
        }
    }

    /// 存活度状态（设置页/inspect 透出）：ok / suspect / autoDisabled。
    func health(of name: String) -> String {
        if autoDisabled.contains(name) { return "autoDisabled" }
        let n = health[name]?.failureCount ?? failureCounts[name] ?? 0
        if n >= softThreshold { return "suspect" }
        return "ok"
    }

    func healthRecord(for name: String) -> Health? { health[name] }

    /// 健康详情（v0.9.33 F-03）：状态之外给出原因/恢复指引/分类计数，
    /// 旧记录没有 kind 时显示 legacy-unknown，不追溯改写。
    func healthDetail(of name: String) -> DPPAdapterHealthCore.Detail {
        let status = health(of: name)
        let record = health[name]
        let kinds = record?.failureKinds ?? [:]
        let reason: String
        if let raw = record?.lastFailureKind, !raw.isEmpty {
            reason = raw
        } else if status != "ok" {
            reason = DPPAdapterHealthCore.FailureKind.legacyUnknown.rawValue
        } else {
            reason = ""
        }
        let guidance: String
        if let kind = DPPAdapterHealthCore.FailureKind(rawValue: reason) {
            guidance = DPPAdapterHealthCore.guidance(for: kind, status: status).rawValue
        } else {
            guidance = ""
        }
        return DPPAdapterHealthCore.Detail(
            status: status, reason: reason, guidance: guidance,
            consecutiveFailures: record?.failureCount ?? failureCounts[name] ?? 0,
            autoDisabled: autoDisabled.contains(name),
            autoDisabledAt: record?.autoDisabledAt,
            failureKinds: kinds,
            totalFailures: kinds.values.reduce(0, +),
            totalSuccess: record?.successCount ?? 0)
    }

    private func persistHealth() {
        guard let data = try? JSONEncoder().encode(health) else { return }
        AppPrefs.defaults.set(data, forKey: Self.healthKey)
    }

    private static func loadHealth() -> [String: Health] {
        guard let data = AppPrefs.defaults.data(forKey: healthKey),
              let decoded = try? JSONDecoder().decode([String: Health].self, from: data) else {
            return [:]
        }
        return decoded
    }

    // MARK: - 加载

    func reload() {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(
            at: Self.directory, includingPropertiesForKeys: nil
        ) else { return }
        var loaded: [DPPAdapter] = []
        var errors: [String: String] = [:]
        var filesByName: [String: String] = [:]
        for url in files where url.pathExtension.lowercased() == "json" {
            guard let data = try? Data(contentsOf: url) else {
                errors[url.lastPathComponent] = "unreadable"
                continue
            }
            let (adapter, error) = DPPAdapter.decode(data)
            if let adapter {
                // 同名包后加载的覆盖（目录名即身份，与 SkillStore 同语义）。
                loaded.removeAll { $0.name == adapter.name }
                loaded.append(adapter)
                filesByName[adapter.name] = url.lastPathComponent
            } else {
                errors[url.lastPathComponent] = error ?? "invalid"
            }
        }
        adapters = loaded.sorted { $0.name < $1.name }
        loadErrors = errors
        fileNames = filesByName
        // 带下载段的适配器 → 同步一段说明性技能（指纹变了才写；v0.8.77 批 2）。
        SiteDownloadSkillSync.reconcile(with: adapters)
        // 清单变了（导入 / 删除 / 启用 / 编辑）：让**打开中的页面**重新解析——
        // 否则"导入了没反应、刷新一下才有"（2026-11-26 实测就这么以为没打通）。
        NotificationCenter.default.post(name: .dppAdaptersChanged, object: nil)
    }

    // MARK: - 站点下载规则（v0.8.77 批 2）

    /// 这个地址命中的、**已启用**适配器的下载规则；没命中 / 适配器不管下载 = nil。
    func downloadRules(for url: URL) -> (adapter: DPPAdapter, rules: DPPDownloadRules)? {
        guard let adapter = adapter(for: url), let rules = adapter.download else { return nil }
        return (adapter, rules)
    }

    /// 回写前的旧版备份目录。放在适配器目录**之外**：适配器目录会被重扫，
    /// 备份待在里面会被当成适配包。
    static var downloadBackupDirectory: URL {
        let dir = StorageRoot.directory.appendingPathComponent("dpp-adapter-backups", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// 按一次下载任务的结果回写规则（"不停打磨"）。只动 download 段：
    /// - **不走 `saveDraft`**——它会把适配器打回禁用草稿，参数微调不该要求用户重新启用；
    /// - 覆盖前把旧文件备份一份；
    /// - 规则没变（健康规则、参数已触底）不写盘。
    /// 返回是否落盘。
    @discardableResult
    func refineDownloadRules(adapterName: String,
                             signal: DPPDownloadRules.AdaptationSignal) -> Bool {
        guard let adapter = adapters.first(where: { $0.name == adapterName }),
              var rules = adapter.download, rules.needsWrite(for: signal) else { return false }
        rules = rules.adapting(to: signal)
        var updated = adapter
        updated.download = rules
        guard let file = fileNames[adapterName] else { return false }
        let target = Self.directory.appendingPathComponent(file)
        let fm = FileManager.default
        let backup = Self.downloadBackupDirectory.appendingPathComponent(
            "\(FilePathing.sanitizeFileName(adapterName))-\(Self.backupStamp()).json")
        do {
            try fm.createDirectory(at: Self.downloadBackupDirectory, withIntermediateDirectories: true)
            if fm.fileExists(atPath: target.path) { try fm.copyItem(at: target, to: backup) }
            try JSONEncoder().encode(updated).write(to: target, options: .atomic)
        } catch {
            Log.agent.error("download rule refinement failed for '\(adapterName, privacy: .public)': \(error.localizedDescription, privacy: .public)")
            return false
        }
        reload()
        return true
    }

    /// 把一次实测并入适配器的下载画像（v0.8.79）。**遥测字段**：不产修订、不备份
    /// （否则每次下载都落一份备份）；变化不到 5%、样本没增加、连接数没变时跳过写盘。
    func recordMeasured(adapterName: String, evidence: ParallelTuning.Evidence) {
        guard let index = adapters.firstIndex(where: { $0.name == adapterName }),
              let rules = adapters[index].download else { return }
        let updatedRules = rules.recording(evidence)
        guard let after = updatedRules.measured else { return }
        if let before = rules.measured {
            let delta = abs(after.parallelBytesPerSecond - before.parallelBytesPerSecond)
                / max(before.parallelBytesPerSecond, 1)
            // 只有**样本已封顶**时才允许按"变化小"跳过：否则样本数会被一起冻住，
            // 永远到不了门槛（2），画像就永远不可用。
            let atCap = before.samples >= DPPDownloadRules.measuredSampleCap
            if delta < 0.05, atCap, after.connections == before.connections { return }
        }
        var updated = adapters[index]
        updated.download = updatedRules
        guard let file = fileNames[adapterName] else { return }
        let target = Self.directory.appendingPathComponent(file)
        do {
            try JSONEncoder().encode(updated).write(to: target, options: .atomic)
        } catch {
            Log.agent.error("record measured speed failed for '\(adapterName, privacy: .public)': \(error.localizedDescription, privacy: .public)")
            return
        }
        reload()
    }

    /// 体检时间戳（v0.9.0 件 9）：真实抽取命中后写回；设置页据此算"多少天未核对"。
    /// 遥测字段：不备份、不产修订。
    func markVerified(adapterName: String, at date: Date = Date()) {
        guard let index = adapters.firstIndex(where: { $0.name == adapterName }),
              let file = fileNames[adapterName] else { return }
        var updated = adapters[index]
        updated.verifiedAt = date
        let target = Self.directory.appendingPathComponent(file)
        do {
            try JSONEncoder().encode(updated).write(to: target, options: .atomic)
        } catch {
            Log.agent.error("mark verified failed for '\(adapterName, privacy: .public)': \(error.localizedDescription, privacy: .public)")
            return
        }
        // 体检成功 = 再给一次机会（v0.9.2 件 5）：清自动停用/失败计数。
        clearAutoDisabled(adapterName)
        reload()
    }

    private static func backupStamp() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter.string(from: Date())
    }

    // MARK: - 导入 / 删除

    /// 导入预检（v0.9.7 可选轨道 ⑩）：只解码与算差异，不写库。
    struct ImportPreview {
        var adapter: DPPAdapter
        var packageHash: String
        var isUpdate: Bool
        var needsConfirmation: Bool
        var diff: DPPAdapterSupplyCore.Diff
    }

    func inspect(_ data: Data) throws -> ImportPreview {
        let (adapter, error) = DPPAdapter.decode(data)
        guard let adapter else {
            throw ImportError.invalid(error ?? "invalid")
        }
        let existing = adapters.first { $0.name == adapter.name }
        let needsConfirmation = existing.map {
            DPPAdapterSupplyCore.contentChanged(local: $0, remote: adapter)
        } ?? false
        return ImportPreview(
            adapter: adapter,
            packageHash: DPPAdapterSupplyCore.rawDigest(data),
            isUpdate: existing != nil,
            needsConfirmation: needsConfirmation,
            diff: existing.map { DPPAdapterSupplyCore.diff(local: $0, remote: adapter) }
                ?? DPPAdapterSupplyCore.Diff())
    }

    private func persist(_ preview: ImportPreview, source: String,
                         disableIfNew: Bool) throws -> DPPAdapter {
        var adapter = preview.adapter
        adapter.sourceURL = source
        adapter.installedAt = Date()
        adapter.packageHash = preview.packageHash
        let enriched = try JSONEncoder().encode(adapter)
        let target = Self.directory.appendingPathComponent("\(adapter.name).json")
        if preview.isUpdate, FileManager.default.fileExists(atPath: target.path) {
            if case .failure(let error) = DPPAdapterHistoryStore.snapshotBeforeReplace(
                adapterName: adapter.name, target: target, reason: .update) {
                throw ImportError.backupFailed(error.rawValue)
            }
        }
        try enriched.write(to: target, options: .atomic)
        if preview.isUpdate {
            DPPSelectorHealthStore.shared.invalidate(adapterName: adapter.name)
        }
        if disableIfNew && !preview.isUpdate {
            // URL 导入默认禁用（v0.9.7 ⑩）：远程包先过用户目，显式启用才参与解析。
            disabled.insert(adapter.name)
            AppPrefs.defaults.set(Array(disabled).sorted(), forKey: Self.disabledKey)
        }
        reload()
        return adapter
    }

    /// 导入一个适配包文件（拷进目录；同名 = 覆盖更新）。
    /// 来源标记：URL 导入记 http(s) 链接，文件导入记 file 路径（供应链审计）。
    /// 同名且内容变化时必须 `confirmUpdate: true`（v0.9.7 ⑩），否则抛
    /// `.needsConfirmation` 带差异预览。
    func importFile(at source: URL, confirmUpdate: Bool = false,
                    expectedSHA256: String? = nil) throws -> DPPAdapter {
        let data = try Data(contentsOf: source)
        let actualHash = DPPAdapterSupplyCore.rawDigest(data)
        if let expected = expectedSHA256?.trimmingCharacters(in: .whitespaces).lowercased(),
           !expected.isEmpty, expected != actualHash {
            throw ImportError.checksumMismatch(expected: expected, actual: actualHash)
        }
        let payload = try Self.verifiedPayload(data, remote: false)
        let preview = try inspect(payload)
        try Self.enforcePin(preview)
        if preview.needsConfirmation && !confirmUpdate {
            throw ImportError.needsConfirmation(preview)
        }
        return try persist(preview, source: source.absoluteString, disableIfNew: false)
    }

    /// 从 URL 安装社区适配包（http(s) 直链 JSON；同名 = 覆盖更新）。
    /// 社区分发的最小闭环：仓库 docs/dpp-adapters/ 的 GitHub raw 链接、
    /// 任何静态托管都能当包源。http 不落地（协议降级拒收）。
    /// 校验和（v0.9.7 ⑩）：URL 可带 `?sha256=` / `#sha256=`，或显式传
    /// `expectedSHA256`；给了就必须与原始字节一致。新包默认禁用。
    /// 更新预检（v0.9.48 F-19）：只下载/校验/解析，不写盘；与安装共享同一份 payload。
    struct PreparedRemoteUpdate {
        var preview: ImportPreview
        var rawSHA256: String
        var signatureState: String
        var signerFingerprint: String?
        var pinState: String
        var sourceURL: String
    }

    func prepareRemoteUpdate(_ urlString: String) async throws -> PreparedRemoteUpdate {
        guard let url = URL(string: urlString), url.scheme == "https" else {
            throw ImportError.invalid("URL must be https (http is rejected — adapter packages control selectors and actions for a host)")
        }
        let (data, response) = try await ProxyEnvironment.session.data(from: url)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw ImportError.invalid("server returned \((response as? HTTPURLResponse)?.statusCode ?? -1)")
        }
        guard data.count < 2_000_000 else {
            throw ImportError.invalid("package over 2MB — not a declaration")
        }
        let actualHash = DPPAdapterSupplyCore.rawDigest(data)
        if let expected = DPPAdapterSupplyCore.expectedChecksum(in: urlString)?
            .trimmingCharacters(in: .whitespaces).lowercased(),
           expected != actualHash {
            throw ImportError.checksumMismatch(expected: expected, actual: actualHash)
        }
        return try prepareUpdatePayload(data, sourceURL: urlString)
    }

    /// 预检与安装共用的同一份 payload（v0.9.48 F-19）：验证签名/信任/固定版本并生成
    /// diff 输入；DEBUG 本地签名夹具也走这一函数，保证与远程下载同路径。
    func prepareUpdatePayload(_ data: Data, sourceURL: String) throws -> PreparedRemoteUpdate {
        let payload = try Self.verifiedPayload(data, remote: true)
        let preview = try inspect(payload)
        try Self.enforcePin(preview)
        let actualHash = DPPAdapterSupplyCore.rawDigest(data)
        var signatureState = "unsigned-local-only"
        var fingerprint: String? = nil
        if let envelope = DPPAdapterSigningCore.parseEnvelope(data) {
            let trusted = Set(DPPAdapterTrustStore.shared.keys.keys)
            switch DPPAdapterSigningCore.verify(envelope, trustedFingerprints: trusted) {
            case .signed(let fp):
                signatureState = "signed-trusted"
                fingerprint = fp
            case .unknownKey(let fp):
                signatureState = "signed-untrusted"
                fingerprint = fp
            case .invalidSignature:
                signatureState = "invalid-signature"
            case .malformed:
                signatureState = "malformed"
            }
        }
        var pinState = "none"
        if let pinned = DPPAdapterTrustStore.shared.pinnedVersion(adapter: preview.adapter.name) {
            if let version = preview.adapter.version {
                pinState = version > pinned ? "upgrade" : (version == pinned ? "same" : "downgrade")
            } else {
                pinState = "same"
            }
        }
        return PreparedRemoteUpdate(preview: preview, rawSHA256: actualHash,
                                    signatureState: signatureState,
                                    signerFingerprint: fingerprint,
                                    pinState: pinState, sourceURL: sourceURL)
    }

    /// 使用预检时校验过的同一份 payload 安装（不二次下载；仍需用户 confirm）。
    func installPreparedRemoteUpdate(_ prepared: PreparedRemoteUpdate,
                                     confirmUpdate: Bool) throws -> DPPAdapter {
        if prepared.preview.needsConfirmation && !confirmUpdate {
            throw ImportError.needsConfirmation(prepared.preview)
        }
        return try persist(prepared.preview, source: prepared.sourceURL, disableIfNew: true)
    }

    @discardableResult
    func installFromURL(_ urlString: String, confirmUpdate: Bool = false,
                        expectedSHA256: String? = nil) async throws -> DPPAdapter {
        guard let url = URL(string: urlString), url.scheme == "https" else {
            throw ImportError.invalid("URL must be https (http is rejected — adapter packages control selectors and actions for a host)")
        }
        let (data, response) = try await ProxyEnvironment.session.data(from: url)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw ImportError.invalid("server returned \((response as? HTTPURLResponse)?.statusCode ?? -1)")
        }
        guard data.count < 2_000_000 else {
            throw ImportError.invalid("package over 2MB — not a declaration")
        }
        let actualHash = DPPAdapterSupplyCore.rawDigest(data)
        if let expected = (expectedSHA256 ?? DPPAdapterSupplyCore.expectedChecksum(in: urlString))?
            .trimmingCharacters(in: .whitespaces).lowercased(),
           expected != actualHash {
            throw ImportError.checksumMismatch(expected: expected, actual: actualHash)
        }
        let payload = try Self.verifiedPayload(data, remote: true)
        let preview = try inspect(payload)
        try Self.enforcePin(preview)
        if preview.needsConfirmation && !confirmUpdate {
            throw ImportError.needsConfirmation(preview)
        }
        return try persist(preview, source: urlString, disableIfNew: true)
    }

    /// URL 包必须带签名信封；本地文件允许未签名，但签名有效时同样校验。
    private static func verifiedPayload(_ data: Data, remote: Bool) throws -> Data {
        guard let envelope = DPPAdapterSigningCore.parseEnvelope(data) else {
            if remote { throw ImportError.unsignedRemote }
            return data
        }
        let trusted = Set(DPPAdapterTrustStore.shared.keys.keys)
        switch DPPAdapterSigningCore.verify(envelope, trustedFingerprints: trusted) {
        case .signed:
            return envelope.payload
        case .invalidSignature:
            throw ImportError.invalidSignature
        case .unknownKey(let fingerprint):
            if remote { throw ImportError.untrustedKey(fingerprint) }
            return envelope.payload
        case .malformed(let reason):
            throw ImportError.invalid("signed envelope: \(reason)")
        }
    }

    private static func enforcePin(_ preview: ImportPreview) throws {
        let pinned = DPPAdapterTrustStore.shared.pinnedVersion(adapter: preview.adapter.name)
        guard let pinned else { return }
        guard let version = preview.adapter.version, version > pinned else {
            throw ImportError.versionPinned(name: preview.adapter.name,
                                            pinned: pinned,
                                            incoming: preview.adapter.version)
        }
    }

    /// Studio / Agent 草稿落盘（v0.8.3）：写入后**默认禁用**——适配包会真实
    /// 参与页面解析与动作，未经用户过目不得生效。同名覆盖同样回到禁用态，
    /// 逼一次显式启用（避免"悄悄换了选择器"）。
    func saveDraft(_ adapter: DPPAdapter) throws {
        let name = adapter.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !name.contains("/") else {
            throw ImportError.invalid("adapter name is required and cannot contain /")
        }
        let data = try JSONEncoder().encode(adapter)
        let target = Self.directory.appendingPathComponent("\(name).json")
        if FileManager.default.fileExists(atPath: target.path) {
            if case .failure(let error) = DPPAdapterHistoryStore.snapshotBeforeReplace(
                adapterName: name, target: target, reason: .draftReplace) {
                throw ImportError.backupFailed(error.rawValue)
            }
        }
        try data.write(to: target, options: .atomic)
        DPPSelectorHealthStore.shared.invalidate(adapterName: name)
        disabled.insert(name)
        AppPrefs.defaults.set(Array(disabled).sorted(), forKey: Self.disabledKey)
        reload()
    }

    func remove(_ name: String) {
        if let file = fileNames[name] {
            try? FileManager.default.removeItem(at: Self.directory.appendingPathComponent(file))
        }
        disabled.remove(name)
        AppPrefs.defaults.set(Array(disabled).sorted(), forKey: Self.disabledKey)
        DPPAdapterHistoryStore.removeAll(adapterName: name)
        DPPSelectorHealthStore.shared.invalidate(adapterName: name)
        reload()
    }

    func fileNameForAdapter(_ name: String) -> String? {
        fileNames[name]
    }

    /// 用历史快照字节恢复适配器：写入原文件名、默认禁用、清自动停用/失败计数后重载。
    func replaceWithRestoredAdapter(data: Data, adapterName: String) throws {
        let file = fileNames[adapterName] ?? "\(adapterName).json"
        let target = Self.directory.appendingPathComponent(file)
        try data.write(to: target, options: .atomic)
        DPPSelectorHealthStore.shared.invalidate(adapterName: adapterName)
        disabled.insert(adapterName)
        AppPrefs.defaults.set(Array(disabled).sorted(), forKey: Self.disabledKey)
        clearAutoDisabled(adapterName)
        reload()
    }

    // MARK: - 导出（v0.8.79 批 3）

    /// 导出一个**可分享的包**：保留规则与协议体，剥离本地溯源与遥测
    /// （`DPPAdapter.exportedCopy()`）。目标为空时落到下载目录；返回实际路径。
    @discardableResult
    func exportPackage(named name: String, to destination: URL? = nil) throws -> URL {
        guard let adapter = adapters.first(where: { $0.name == name }) else {
            throw ImportError.notFound(name)
        }
        let data = try Self.exportData(for: adapter)
        let target = destination ?? Self.defaultExportURL(for: adapter)
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try data.write(to: target, options: .atomic)
        return target
    }

    static func exportData(for adapter: DPPAdapter) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(adapter.exportedCopy())
    }

    static func defaultExportURL(for adapter: DPPAdapter) -> URL {
        let base = StorageRoot.downloadsDirectory
            ?? FileManager.default.homeDirectoryForCurrentUser
        return base.appendingPathComponent(FilePathing.sanitizeFileName(adapter.name) + ".json")
    }

    // MARK: - Signed export (v0.9.53 F-24)

    /// 导出标准 Ed25519 签名信封（与 `DPPAdapterSigningCore.verify` / 远程安装同口径）。
    /// 内容仍是 `exportedCopy()`（无本地溯源/遥测），仅外层加签名信封。返回路径与签名指纹。
    @discardableResult
    func exportSignedPackage(named name: String, to destination: URL? = nil,
                             privateKeyBase64: String) throws -> (url: URL, fingerprint: String) {
        guard let adapter = adapters.first(where: { $0.name == name }) else {
            throw ImportError.notFound(name)
        }
        let signed = try Self.signedExportData(for: adapter, privateKeyBase64: privateKeyBase64)
        let target = destination ?? Self.defaultExportURL(for: adapter)
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try signed.data.write(to: target, options: .atomic)
        return (target, signed.fingerprint)
    }

    static func signedExportData(for adapter: DPPAdapter,
                                 privateKeyBase64: String) throws -> (data: Data, fingerprint: String) {
        let plain = try exportData(for: adapter)
        guard let object = try? JSONSerialization.jsonObject(with: plain) as? [String: Any],
              let canonical = DPPAdapterSigningCore.canonicalJSON(object),
              let signed = DPPAdapterSigningCore.signPayload(canonical, privateKeyBase64: privateKeyBase64) else {
            throw ImportError.invalid("could not sign adapter package")
        }
        guard let envelope = DPPAdapterSigningCore.signedEnvelope(payloadObject: object,
                                                                   privateKeyBase64: privateKeyBase64) else {
            throw ImportError.invalid("could not sign adapter package")
        }
        return (envelope, signed.fingerprint)
    }

    enum ImportError: LocalizedError {
        case invalid(String)
        case notFound(String)
        case checksumMismatch(expected: String, actual: String)
        case needsConfirmation(ImportPreview)
        case unsignedRemote
        case invalidSignature
        case untrustedKey(String)
        case versionPinned(name: String, pinned: Int, incoming: Int?)
        case backupFailed(String)

        var errorDescription: String? {
            switch self {
            case .invalid(let detail): "Invalid adapter package: \(detail)"
            case .notFound(let name): "No adapter named \(name)."
            case .checksumMismatch(let expected, let actual):
                "Package checksum mismatch (expected \(expected.prefix(12))…, got \(actual.prefix(12))…) — install rejected."
            case .needsConfirmation(let preview):
                "Adapter '\(preview.adapter.name)' is already installed and the new package changes \(preview.diff.summary). Confirm the update to replace it."
            case .unsignedRemote:
                "URL adapter packages must carry a signed envelope (Ed25519). Local files can still be imported with an explicit warning."
            case .invalidSignature:
                "Adapter signature is invalid — the package may have been tampered with."
            case .untrustedKey(let fingerprint):
                "Adapter is signed by an untrusted key (\(fingerprint)). Trust the publisher key first."
            case .versionPinned(let name, let pinned, let incoming):
                "Adapter '\(name)' is pinned at version \(pinned); incoming version \(incoming.map(String.init) ?? "unknown") would not update it."
            case .backupFailed(let detail):
                "Could not save adapter history before replacing: \(detail)"
            }
        }

        /// 同名更新待确认时的差异（设置页/桥用来展示；其余错误为 nil）。
        var confirmationPreview: ImportPreview? {
            if case .needsConfirmation(let preview) = self { return preview }
            return nil
        }
    }
}
