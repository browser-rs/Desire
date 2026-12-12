import Combine
import Foundation
import os
import LocalAuthentication
import Security

/// A save/update-password prompt awaiting a decision. The prompt presents as
/// a non-modal bar (a blocking runModal here froze the whole app — and the
/// automation bridge — on every login submit); `respond` is single-fire.
/// `isUpdate` marks the password-change case: the username already has a
/// stored credential whose password differs from the submitted one.
@MainActor
final class PendingPasswordSave {
    let domain: String
    let username: String
    let isUpdate: Bool
    var programmaticDismiss: (() -> Void)?

    private let completion: (Bool) -> Void
    private var resolved = false

    init(domain: String, username: String, isUpdate: Bool = false, completion: @escaping (Bool) -> Void) {
        self.isUpdate = isUpdate
        self.domain = domain
        self.username = username
        self.completion = completion
    }

    func respond(_ save: Bool) {
        guard !resolved else { return }
        resolved = true
        programmaticDismiss?()
        completion(save)
    }
}

@MainActor
class PasswordStore: ObservableObject {
    @Published var entries: [PasswordEntry] = []
    /// 健康提示静音/已处理（v0.8.82）。随 DiskStore 持久化，过期项在读取时 prune。
    @Published private(set) var healthMutes: [PasswordHealth.Mute] = []
    /// A save-password sheet awaiting the user's (or the automation bridge's)
    /// decision. nil when nothing is pending.
    @Published var pendingSave: PendingPasswordSave?
    /// 页面检出登录表单、且有存档凭据时的非模态填充提示（元数据-only）。
    @Published var fillSuggestion: PasswordFillSuggestion?
    /// 同域全部候选（v0.8.8 多账号）：chip 展开账号列表用。首条与
    /// fillSuggestion 同步；用户选中某条时把 fillSuggestion 切到它。
    @Published var fillCandidates: [PasswordFillSuggestion] = []

    private let serviceName = "me.siwi.Desire"
    private static let suppressedKey = "passwordSaveSuppressedDomains"
    private static let healthMutesKey = "passwordHealthMutes"
    private static let digestStateKey = "passwordDigestState"
    private static let pepperKey = "passwordDigestPepper"

    /// 待删墓碑：同步身份 → 删除时间（push 被服务端采纳后由 SyncStore 清掉）。
    @Published private(set) var pendingDeletions: [String: Date] = [:]
    /// 每条凭据的修改戳（同步身份 → 时间），同步 LWW 的依据。钥匙串条目没有这个
    /// 属性，单独存一份；这个版本之前存的凭据第一次参与同步时补戳。
    private var syncStamps: [String: Date] = [:]
    private static let syncStateKey = "passwordSyncState"

    private struct SyncState: Codable {
        var stamps: [String: Date] = [:]
        var deletions: [String: Date] = [:]
    }

    /// 改密检测状态（v0.9.19 F1）：按同步身份存"密码摘要 / 最近改密 / 首次记录"。
    /// 钥匙串条目没有这些属性；摘要带本地 pepper，不含明文。
    private struct DigestState: Codable {
        var digests: [String: String] = [:]
        var changedAt: [String: Date] = [:]
        var firstSeen: [String: Date] = [:]
    }
    private var digestState = DigestState()

    /// 页面加载时调用：只查内存里的域名/用户名元数据，**绝不读密码**。
    /// 同一域名/条目重复调用不重复发布（passwordDetect 会多次触发）。
    func suggestFill(domain: String) {
        // 同域/父子域全部匹配（v0.8.8 多账号：多条凭据时 chip 可展开选账号）。
        let matches = entries.filter {
            $0.domain == domain || $0.domain.hasSuffix("." + domain) || domain.hasSuffix("." + $0.domain)
        }
        guard !matches.isEmpty else {
            if fillSuggestion?.domain == domain { fillSuggestion = nil }
            fillCandidates = []
            return
        }
        let all = matches.map {
            PasswordFillSuggestion(id: UUID(), domain: domain, entryID: $0.id, username: $0.username)
        }
        if let current = fillSuggestion, current.domain == domain,
           matches.contains(where: { $0.id == current.entryID }),
           all.map(\.entryID) == fillCandidates.map(\.entryID) {
            return
        }
        fillCandidates = all
        fillSuggestion = all.first
    }

    /// 多账号切换（chip 里选了非首条）：把当前建议切到该候选。
    func selectFillCandidate(_ candidate: PasswordFillSuggestion) {
        guard fillCandidates.contains(where: { $0.entryID == candidate.entryID }) else { return }
        fillSuggestion = candidate
    }

    func dismissFillSuggestion() {
        fillSuggestion = nil
        fillCandidates = []
    }

    /// 用户点 “Fill” 后才读这一条 Keychain（一次授权）。失败（拒绝/超时）返回 nil。
    func resolveFillSuggestion(_ fill: Bool) -> (username: String, password: String)? {
        guard let suggestion = fillSuggestion else { return nil }
        fillSuggestion = nil
        guard fill,
              let entry = entries.first(where: { $0.id == suggestion.entryID }),
              let password = password(for: entry) else { return nil }
        return (entry.username, password)
    }

    /// Resolves the pending save-password prompt (bar button or bridge).
    func resolvePendingSave(_ save: Bool) {
        pendingSave?.respond(save)
    }

    /// Domains the user chose "Never for This Site" on.
    func isSuppressed(domain: String) -> Bool {
        (AppPrefs.defaults.stringArray(forKey: Self.suppressedKey) ?? []).contains(domain)
    }

    func suppress(domain: String) {
        var list = AppPrefs.defaults.stringArray(forKey: Self.suppressedKey) ?? []
        if !list.contains(domain) {
            list.append(domain)
            AppPrefs.defaults.set(list, forKey: Self.suppressedKey)
        }
    }

    init() {
        // 摘要状态要在列元数据之前就位（loadMetadata 用它补"最近改密"）。
        digestState = DiskStore.load(DigestState.self, key: Self.digestStateKey) ?? DigestState()
        // **只列元数据，不读密码**（2026-10-22）：读 data 会为每条条目弹一次
        // 钥匙串授权；旧实现启动时 readAll 把 service 下 26 条（含 AI Key/
        // 同步令牌/网站密码）全读一遍，用户看到"每条不同的 key 各弹一次"。
        // 密码在显示/复制/填入/导出时按需读（一次一条）。
        loadMetadata()
        if let state = DiskStore.load(SyncState.self, key: Self.syncStateKey) {
            syncStamps = state.stamps
            pendingDeletions = SyncRetention.prune(state.deletions, domain: SyncDomain.passwords.rawValue).kept
        }
        healthMutes = PasswordHealth.prune(
            DiskStore.load([PasswordHealth.Mute].self, key: Self.healthMutesKey) ?? [])
    }

    func save(domain: String, username: String, password: String) {
        // 同站点同账号已经存在 → 原地更新（v0.8.80）。此前会再插一条元数据：
        // 钥匙串按键（server+account）覆盖成一条，列表里却多出一行"幽灵条目"。
        if let existing = entries.first(where: { $0.domain == domain && $0.username == username }) {
            update(existing, domain: domain, username: username, password: password)
            return
        }
        let entry = PasswordEntry(id: UUID(), domain: domain, username: username, password: password, createdAt: Date())
        addToKeychain(domain: domain, username: username, password: password)
        entries.insert(entry, at: 0)
        recordPasswordDigest(domain: domain, username: username, password: password, changed: true)
        touchSync(domain: domain, username: username)
    }

    /// Rewrites a stored credential in place (password-change flow). The
    /// keychain path deletes then re-adds, so this is safe to call on an
    /// entry that is already persisted.
    func updatePassword(_ entry: PasswordEntry, to newPassword: String) {
        guard let index = entries.firstIndex(where: { $0.id == entry.id }) else { return }
        entries[index].password = newPassword
        entries[index].lastChangedAt = Date()
        addToKeychain(domain: entry.domain, username: entry.username, password: newPassword)
        recordPasswordDigest(domain: entry.domain, username: entry.username,
                             password: newPassword, changed: true)
        touchSync(domain: entry.domain, username: entry.username)
    }

    /// 编辑已有条目（v0.8.80 密码面板）：域名 / 用户名 / 密码都可能改。钥匙串的
    /// 身份键是 (server, account)——任一变了就先删旧项再按新值写；条目 id 与
    /// createdAt 保持不变（行不跳位）。
    func update(_ entry: PasswordEntry, domain: String, username: String, password: String) {
        guard let index = entries.firstIndex(where: { $0.id == entry.id }) else { return }
        let oldIdentity = PasswordSyncCore.identity(domain: entry.domain, username: entry.username)
        if entry.domain != domain || entry.username != username {
            deleteFromKeychain(domain: entry.domain, username: entry.username)
        }
        addToKeychain(domain: domain, username: username, password: password)
        entries[index].domain = domain
        entries[index].username = username
        entries[index].password = password
        entries[index].lastChangedAt = Date()
        recordPasswordDigest(domain: domain, username: username, password: password, changed: true)
        if oldIdentity != PasswordSyncCore.identity(domain: domain, username: username) {
            // 同步身份 = (域名, 用户名)：任一改了，在别的设备眼里就是"旧条目没了、
            // 新条目出现"。旧身份必须留墓碑，否则那边的旧条目永远删不掉。
            pendingDeletions[oldIdentity] = Date()
            syncStamps.removeValue(forKey: oldIdentity)
        }
        touchSync(domain: domain, username: username)
    }

    /// 某域名下的存档凭据。
    /// `loadSecrets`：true 时对命中条目按需读取密码（一次一条；用于登录提交
    /// / Agent fillLogin 这类用户动作）。**页面加载中的自动填充必须传 false**
    /// ——读 data 会弹授权，不能因为打开一个登录页就打扰用户。
    func find(domain: String, loadSecrets: Bool = true, interactive: Bool = true) -> [PasswordEntry] {
        var matches = entries.filter {
            $0.domain == domain || $0.domain.hasSuffix("." + domain) || domain.hasSuffix("." + $0.domain)
        }
        guard loadSecrets else { return matches }
        for i in matches.indices where matches[i].password.isEmpty {
            if let p = readPassword(domain: matches[i].domain,
                                    username: matches[i].username,
                                    interactive: interactive) {
                matches[i].password = p
                if let index = entries.firstIndex(where: { $0.id == matches[i].id }) {
                    entries[index].password = p
                }
                // 读到明文就顺手补基线摘要（不刷新 changedAt：这不是改密）。
                if matchesStoredPassword(domain: matches[i].domain, username: matches[i].username,
                                         password: p) == nil {
                    recordPasswordDigest(domain: matches[i].domain, username: matches[i].username,
                                         password: p, changed: false)
                }
            }
        }
        return matches
    }

    // MARK: - 改密检测（v0.9.19 F1）

    /// 本地 pepper：首次使用时生成、只存在应用偏好里（不进钥匙串）。
    private static var pepper: String {
        if let existing = AppPrefs.defaults.string(forKey: pepperKey), !existing.isEmpty {
            return existing
        }
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        let value = bytes.map { String(format: "%02x", $0) }.joined()
        AppPrefs.defaults.set(value, forKey: pepperKey)
        return value
    }

    /// 提交的密码与已存的一致吗？nil = 还没有摘要（旧条目，不读钥匙串无法判断）。
    func matchesStoredPassword(domain: String, username: String, password: String) -> Bool? {
        let identity = PasswordSyncCore.identity(domain: domain, username: username)
        guard let stored = digestState.digests[identity] else { return nil }
        return stored == PasswordDigestCore.digest(domain: domain, username: username,
                                                   password: password, pepper: Self.pepper)
    }

    /// 记下（或刷新）摘要；`changed` = 这次是真正的改密（刷新 changedAt）。
    func recordPasswordDigest(domain: String, username: String, password: String,
                              changed: Bool) {
        let identity = PasswordSyncCore.identity(domain: domain, username: username)
        digestState.digests[identity] = PasswordDigestCore.digest(
            domain: domain, username: username, password: password, pepper: Self.pepper)
        if digestState.firstSeen[identity] == nil { digestState.firstSeen[identity] = Date() }
        if changed { digestState.changedAt[identity] = Date() }
        saveDigestState()
    }

    private func saveDigestState() {
        DiskStore.save(digestState, key: Self.digestStateKey)
    }

    /// 单条密码的按需读取（面板显示/复制用）。读到的值回填内存，之后不再读。
    func password(for entry: PasswordEntry, interactive: Bool = true) -> String? {
        if !entry.password.isEmpty { return entry.password }
        guard let index = entries.firstIndex(where: { $0.id == entry.id }) else { return nil }
        if !entries[index].password.isEmpty { return entries[index].password }
        guard let p = readPassword(domain: entries[index].domain,
                                   username: entries[index].username,
                                   interactive: interactive) else { return nil }
        entries[index].password = p
        if matchesStoredPassword(domain: entries[index].domain, username: entries[index].username,
                                 password: p) == nil {
            recordPasswordDigest(domain: entries[index].domain, username: entries[index].username,
                                 password: p, changed: false)
        }
        return p
    }

    private func readPassword(domain: String, username: String, interactive: Bool) -> String? {
        KeychainService.readString(account: username, service: serviceName,
                                   server: domain, httpsOnly: true, interactive: interactive)
    }

    /// 显式动作（CSV 导出）前把所有密码读进内存——会逐条触发授权，**绝不能
    /// 放在启动/自动路径**。
    func loadAllSecrets() {
        for index in entries.indices where entries[index].password.isEmpty {
            if let p = readPassword(domain: entries[index].domain,
                                    username: entries[index].username,
                                    interactive: true) {
                entries[index].password = p
            }
        }
    }

    func delete(_ entry: PasswordEntry) {
        deleteFromKeychain(domain: entry.domain, username: entry.username)
        entries.removeAll { $0.id == entry.id }
        if fillSuggestion?.entryID == entry.id { fillSuggestion = nil }
        let identity = PasswordSyncCore.identity(domain: entry.domain, username: entry.username)
        pendingDeletions[identity] = Date()
        syncStamps.removeValue(forKey: identity)
        saveSyncState()
    }

    func clearAll() {
        let now = Date()
        for entry in entries {
            deleteFromKeychain(domain: entry.domain, username: entry.username)
            pendingDeletions[PasswordSyncCore.identity(domain: entry.domain, username: entry.username)] = now
        }
        entries.removeAll()
        fillSuggestion = nil
        syncStamps.removeAll()
        saveSyncState()
    }

    // MARK: - Password Center (0.2.6)

    /// Generates a cryptographically secure password.
    static func generatePassword(length: Int = 16, includeSymbols: Bool = true) -> String {
        let length = max(8, min(128, length))
        var chars = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
        if includeSymbols { chars += Array("!@#$%^&*") }
        var result = ""
        var buffer = [UInt8](repeating: 0, count: length * 2)
        for _ in stride(from: 0, to: length * 2, by: buffer.count) {
            _ = SecRandomCopyBytes(kSecRandomDefault, buffer.count, &buffer)
            for byte in buffer where result.count < length {
                result.append(chars[Int(byte) % chars.count])
            }
        }
        return result
    }

    // MARK: - Health mute (v0.8.82)

    func mutedHealthIDs(now: Date = Date()) -> Set<UUID> {
        PasswordHealth.activeMutes(healthMutes, now: now)
    }

    func muteHealth(entryID: UUID, days: Int?) {
        healthMutes.removeAll { $0.entryID == entryID }
        let mute: PasswordHealth.Mute
        if let days {
            mute = .init(entryID: entryID, handled: false,
                         until: Date().addingTimeInterval(Double(max(1, days)) * 86_400))
        } else {
            mute = .init(entryID: entryID, handled: true, until: nil)
        }
        healthMutes.append(mute)
        saveHealthMutes()
    }

    func unmuteHealth(entryID: UUID) {
        guard healthMutes.contains(where: { $0.entryID == entryID }) else { return }
        healthMutes.removeAll { $0.entryID == entryID }
        saveHealthMutes()
    }

    private func saveHealthMutes() {
        healthMutes = PasswordHealth.prune(healthMutes)
        DiskStore.save(healthMutes, key: Self.healthMutesKey)
    }

    // MARK: - Encrypted archive (v0.8.82)

    /// 显式导出：先按需读齐全部密码，再加密。读不到任何一条就取消整个导出，
    /// 不生成“缺条目”的包。
    func exportArchive(password: String) throws -> Data {
        loadAllSecrets()
        guard entries.allSatisfy({ !$0.password.isEmpty }) else {
            throw PasswordArchive.ArchiveError.missingSecret
        }
        let items = entries.map {
            PasswordArchive.Entry(domain: $0.domain, username: $0.username,
                                  password: $0.password, createdAt: $0.createdAt)
        }
        return try PasswordArchive.encrypt(entries: items, password: password)
    }

    /// 导入加密包：只补新条目，同域名+用户名已存在的不覆盖（避免旧备份盖掉新密码）。
    func importArchive(_ data: Data, password: String) throws -> (imported: Int, skipped: Int) {
        let items = try PasswordArchive.decrypt(data: data, password: password)
        var imported = 0
        var skipped = 0
        for item in items {
            let domain = item.domain.trimmingCharacters(in: .whitespacesAndNewlines)
            let username = item.username.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !domain.isEmpty, !username.isEmpty, !item.password.isEmpty else {
                skipped += 1
                continue
            }
            if entries.contains(where: { $0.domain == domain && $0.username == username }) {
                skipped += 1
                continue
            }
            save(domain: domain, username: username, password: item.password)
            imported += 1
        }
        return (imported, skipped)
    }

    /// Exports all entries as CSV (Chrome-compatible column order).
    /// 显式导出：先把密码按需读齐（会逐条触发授权，仅此路径允许）。
    func exportCSV() -> String {
        loadAllSecrets()
        var out = "name,url,username,password\n"
        for entry in entries {
            out += Self.csvLine([entry.domain, "https://" + entry.domain, entry.username, entry.password])
        }
        return out
    }

    /// Imports passwords from CSV (Chrome format: name,url,username,password).
    /// The header is skipped only when actually present.
    @discardableResult
    func importCSV(_ csv: String) -> Int {
        var imported = 0
        let csv = csv.hasPrefix("\u{FEFF}") ? String(csv.dropFirst()) : csv
        var lines = csv.components(separatedBy: .newlines).filter { !$0.isEmpty }

        // P1-11：按**表头**映射列——此前写死 Chrome 列序（url/name/username/
        // password），Firefox 导出（url,username,password,…）会把 username 当
        // domain、时间戳当 password 真实写进 Keychain。
        var col: (url: Int, username: Int, password: Int) = (1, 2, 3)  // Chrome 缺省
        if let first = lines.first,
           let header = parseCSVLine(first).map({ $0.lowercased() }) as [String]? {
            func idx(_ keys: [String]) -> Int? {
                header.firstIndex { h in keys.contains { h.contains($0) } }
            }
            if let u = idx(["url"]), let un = idx(["username", "login", "user"]),
               let p = idx(["password"]) {
                col = (u, un, p)
            }
            if header.contains("username") && header.contains("password") {
                lines.removeFirst()
            }
        }

        for line in lines {
            let fields = parseCSVLine(line)
            guard fields.count > max(col.url, col.username, col.password) else { continue }
            let rawURL = fields[col.url]
            let username = fields[col.username]
            let password = fields[col.password]
            guard !username.isEmpty, !password.isEmpty else { continue }
            // Extract host from the URL column (may be full URL or bare domain).
            let host: String
            if let url = URL(string: rawURL), let h = url.host {
                host = h
            } else {
                host = rawURL
            }
            guard !host.isEmpty else { continue }
            save(domain: host, username: username, password: password)
            imported += 1
        }
        return imported
    }

    /// RFC-4180-style single-line parser: double quotes toggle quoting,
    /// `""` inside quotes is a literal quote, commas only split when unquoted.
    /// (The previous version only looked for single quotes and never
    /// toggled; an iterator-peek rewrite then ate the character following a
    /// closing quote — index-based walk keeps the lookahead side-effect free.)
    private func parseCSVLine(_ line: String) -> [String] {
        let chars = Array(line)
        var fields: [String] = []
        var current = ""
        var inQuotes = false
        var i = 0
        while i < chars.count {
            let char = chars[i]
            if inQuotes {
                if char == "\"", i + 1 < chars.count, chars[i + 1] == "\"" {
                    current.append("\"")
                    i += 2
                    continue
                }
                if char == "\"" { inQuotes = false } else { current.append(char) }
            } else if char == "\"" {
                inQuotes = true
            } else if char == "," {
                fields.append(current)
                current = ""
            } else {
                current.append(char)
            }
            i += 1
        }
        fields.append(current)
        return fields
    }

    private static func csvLine(_ fields: [String]) -> String {
        fields.map { field in
            if field.contains(",") || field.contains("\"") || field.contains("\n") {
                return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
            }
            return field
        }.joined(separator: ",")
    }

    // MARK: - 同步（v0.8.92：passwords 域，默认关）

    private func saveSyncState() {
        DiskStore.save(SyncState(stamps: syncStamps, deletions: pendingDeletions), key: Self.syncStateKey)
    }

    private func touchSync(domain: String, username: String, at date: Date = Date()) {
        syncStamps[PasswordSyncCore.identity(domain: domain, username: username)] = date
        saveSyncState()
    }

    /// 把还没读进内存的密码在**后台线程**上读进来（非交互）。不在主线程读钥匙串：
    /// 应用的签名身份一变，系统会对每条条目弹"允许访问"，读操作卡在主线程上就是
    /// 整个应用冻住（2026-10-22 的教训）。只在这个域被打开后由 SyncStore 调用。
    /// 返回 false = 超时：本轮不带这些条目上送，下轮再试；读线程不取消，读到后照常回填。
    func prefetchSecrets(timeout: TimeInterval = 20) async -> Bool {
        let missing = entries.filter { $0.password.isEmpty }.map { ($0.id, $0.domain, $0.username) }
        guard !missing.isEmpty else { return true }
        let serviceName = self.serviceName
        return await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            let gate = OnceGate()
            DispatchQueue.global(qos: .utility).async {
                var loaded: [UUID: String] = [:]
                for (id, domain, username) in missing {
                    if let secret = KeychainService.readString(
                        account: username, service: serviceName, server: domain,
                        httpsOnly: true, interactive: false), !secret.isEmpty {
                        loaded[id] = secret
                    }
                }
                let prefetched = loaded
                Task { @MainActor in
                    self.applyPrefetchedSecrets(prefetched)
                    gate.fire { continuation.resume(returning: true) }
                }
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                gate.fire { continuation.resume(returning: false) }
            }
        }
    }

    private func applyPrefetchedSecrets(_ loaded: [UUID: String]) {
        guard !loaded.isEmpty else { return }
        for index in entries.indices {
            if entries[index].password.isEmpty, let secret = loaded[entries[index].id] {
                entries[index].password = secret
            }
        }
    }

    /// 同步视图：全部条目 + 各自的修改戳。`password` 为空 = 秘密还没读进内存——
    /// 照常参与裁决（戳有效），但不上送。这个版本之前存的凭据在这里补戳。
    func syncRecords(now: Date = Date()) -> [PasswordSyncRecord] {
        var stamped = false
        let records = entries.map { entry -> PasswordSyncRecord in
            let identity = PasswordSyncCore.identity(domain: entry.domain, username: entry.username)
            if syncStamps[identity] == nil {
                syncStamps[identity] = now
                stamped = true
            }
            return PasswordSyncRecord(domain: entry.domain, username: entry.username,
                                      password: entry.password, updatedAt: syncStamps[identity] ?? now)
        }
        if stamped { saveSyncState() }
        return records
    }

    /// 墓碑认领用的候选集：本机条目的身份 + 待删清单（只算身份，不读钥匙串）。
    func syncIdentityCandidates() -> [String] {
        entries.map { PasswordSyncCore.identity(domain: $0.domain, username: $0.username) }
            + Array(pendingDeletions.keys)
    }

    /// 同步落地（pull / push 冲突的胜者）：合并结果与本机做差。多出来的删
    /// （钥匙串 + 列表），新增或变更的写钥匙串——写不进去就跳过这条，不留
    /// "列表里有、密码没有"的空壳。
    func applySyncMerge(_ remote: [SyncWireItem<PasswordSyncPayload>]) {
        guard !remote.isEmpty else { return }
        let local = syncRecords()
        let merged = CredentialSync.mergePasswords(base: local, remote: remote)
        let before = Dictionary(local.map { (PasswordSyncCore.identity(domain: $0.domain, username: $0.username), $0) },
                                uniquingKeysWith: { first, _ in first })
        let after = Dictionary(merged.map { (PasswordSyncCore.identity(domain: $0.domain, username: $0.username), $0) },
                               uniquingKeysWith: { first, _ in first })
        for (identity, record) in before where after[identity] == nil {
            deleteFromKeychain(domain: record.domain, username: record.username)
            entries.removeAll {
                PasswordSyncCore.identity(domain: $0.domain, username: $0.username) == identity
            }
            syncStamps.removeValue(forKey: identity)
        }
        if let suggestion = fillSuggestion, !entries.contains(where: { $0.id == suggestion.entryID }) {
            fillSuggestion = nil
            fillCandidates = []
        }
        for (identity, record) in after {
            let existing = before[identity]
            if let existing, existing == record { continue }
            if existing?.password != record.password {
                guard addToKeychain(domain: record.domain, username: record.username,
                                    password: record.password) else { continue }
            }
            if let index = entries.firstIndex(where: {
                PasswordSyncCore.identity(domain: $0.domain, username: $0.username) == identity
            }) {
                entries[index].password = record.password
            } else {
                entries.insert(PasswordEntry(id: UUID(), domain: record.domain, username: record.username,
                                             password: record.password, createdAt: Date()), at: 0)
            }
            syncStamps[identity] = record.updatedAt
            pendingDeletions.removeValue(forKey: identity)
        }
        saveSyncState()
    }

    /// push 被服务端采纳后清掉对应的待删墓碑。
    func clearPendingDeletions(identities: Set<String>) {
        let hits = pendingDeletions.keys.filter { identities.contains($0) }
        guard !hits.isEmpty else { return }
        for identity in hits { pendingDeletions.removeValue(forKey: identity) }
        saveSyncState()
    }

    // MARK: - Keychain

    @discardableResult
    private func addToKeychain(domain: String, username: String, password: String) -> Bool {
        guard let passwordData = password.data(using: .utf8) else { return false }

        // Remove existing entry first
        deleteFromKeychain(domain: domain, username: username)

        // P0-C：必须带 kSecAttrService——loadAll 按 service 过滤，缺了它写入的
        // 条目重启后永远读不回来（存得进读不出，实测类数据丢失）。
        let status = KeychainService.write(passwordData, account: username,
                                           service: serviceName, server: domain,
                                           httpsProtocol: true)
        if status != errSecSuccess {
            Log.app.error("password keychain add failed: \(status, privacy: .public)")
            return false
        }
        return true
    }

    private func findFromKeychain(domain: String, username: String) -> String? {
        // 旧语义保留：按 server+account 查找、不过滤 service（service: nil）。
        KeychainService.readString(account: username, service: nil, server: domain, interactive: true)
    }

    private func deleteFromKeychain(domain: String, username: String) {
        KeychainService.delete(account: username, service: nil, server: domain)
    }

    private func loadMetadata() {
        // 属性枚举：拿到域名/用户名用于列表，**不取密码**（无授权弹窗）。
        // httpsOnly 排除同一 service 下的 AI Key / 同步令牌条目。
        entries = KeychainService.listAttributes(service: serviceName, httpsOnly: true).map {
            PasswordEntry(id: UUID(), domain: $0.server, username: $0.account,
                          password: "", createdAt: Date())
        }
        // "过旧"的计时基准（v0.9.19 F1）：最近改密时间，没有就取首次记录时间。
        var seeded = false
        for index in entries.indices {
            let identity = PasswordSyncCore.identity(domain: entries[index].domain,
                                                     username: entries[index].username)
            if digestState.firstSeen[identity] == nil {
                digestState.firstSeen[identity] = Date()
                seeded = true
            }
            entries[index].lastChangedAt = digestState.changedAt[identity]
                ?? digestState.firstSeen[identity]
        }
        if seeded { saveDigestState() }
    }
}
