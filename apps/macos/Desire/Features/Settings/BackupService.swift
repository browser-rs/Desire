import CryptoKit
import Foundation

/// 统一备份/恢复（v0.7.28 旗舰）：把设置、书签树、历史、阅读列表、快拨与
/// Agent 记忆打包成一个**版本化 JSON**；导入支持 Merge（只补缺）与 Replace
/// （整体还原，调用方负责二次确认）。
///
/// 边界：**不碰 Keychain / API Key / 同步主密钥 / 对话正文**——备份文件可安全
/// 放在本地目录，仍建议用户自行保管（历史与记忆属于隐私）。
@MainActor
enum BackupService {
    enum Mode: String {
        case merge
        case replace
    }

    enum BackupError: LocalizedError {
        case appNotReady
        case invalidArchive
        case unsupportedVersion(Int)
        case passphraseRequired
        case wrongPassphrase
        case encryptionFailed

        var errorDescription: String? {
            switch self {
            case .appNotReady: return String(localized: "The browser is not ready yet.")
            case .invalidArchive: return String(localized: "This file is not a Desire backup.")
            case .unsupportedVersion(let v):
                return String(format: String(localized: "Backup format %lld is newer than this app supports."), v)
            case .passphraseRequired:
                return String(localized: "This backup is encrypted — enter its passphrase.")
            case .wrongPassphrase:
                return String(localized: "Wrong passphrase (or the file is damaged).")
            case .encryptionFailed:
                return String(localized: "Could not encrypt the backup.")
            }
        }
    }

    static func suggestedFileName(now: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return "desire-backup-\(formatter.string(from: now)).json"
    }

    static var defaultDirectory: URL {
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory())
        return base.appendingPathComponent("DesireAgent/backups", isDirectory: true)
    }

    // MARK: - Export

    /// 写到调用方指定的**文件 URL**（UI 用保存面板，桥直接给路径）。
    @discardableResult
    static func export(to url: URL, passphrase: String? = nil) throws -> (url: URL, counts: [String: Int]) {
        guard let app = AppState.live else { throw BackupError.appNotReady }

        var payloads: [String: Data] = [:]
        var counts: [String: Int] = [:]

        if let data = BackupArchive.encodePayload(app.bookmarkStore.bookmarks) {
            payloads[BackupArchive.Domain.bookmarks.rawValue] = data
            counts[BackupArchive.Domain.bookmarks.rawValue] = totalBookmarks(app.bookmarkStore.bookmarks)
        }
        if let data = BackupArchive.encodePayload(app.historyStore.entries) {
            payloads[BackupArchive.Domain.history.rawValue] = data
            counts[BackupArchive.Domain.history.rawValue] = app.historyStore.entries.count
        }
        if let data = BackupArchive.encodePayload(app.readingListStore.items) {
            payloads[BackupArchive.Domain.readingList.rawValue] = data
            counts[BackupArchive.Domain.readingList.rawValue] = app.readingListStore.items.count
        }
        if let data = BackupArchive.encodePayload(app.quickDialStore.dials) {
            payloads[BackupArchive.Domain.quickDials.rawValue] = data
            counts[BackupArchive.Domain.quickDials.rawValue] = app.quickDialStore.dials.count
        }

        var settings: [String: BackupSettingValue] = [:]
        for entry in SettingsSync.catalog {
            guard let value = entry.read(app.settings) else { continue }
            settings[entry.key] = backupValue(value)
        }
        if let data = BackupArchive.encodePayload(settings) {
            payloads[BackupArchive.Domain.settings.rawValue] = data
            counts[BackupArchive.Domain.settings.rawValue] = settings.count
        }

        let memory = AgentMemoryStore.shared.archive
        if let data = BackupArchive.encodePayload(memory) {
            payloads[BackupArchive.Domain.agentMemory.rawValue] = data
            counts[BackupArchive.Domain.agentMemory.rawValue] = memory.facts.count + memory.summaries.count
        }

        let highlights = ReaderHighlightStore.shared.highlights
        if let data = BackupArchive.encodePayload(highlights) {
            payloads[BackupArchive.Domain.readerHighlights.rawValue] = data
            counts[BackupArchive.Domain.readerHighlights.rawValue] = highlights.count
        }

        // v0.9.30 ④-1：工作流 webhook token/secretRef 不进备份（只留非秘密签名
        // 标记）；导入入口会重新生成本机 token 并关闭监听。
        let workflows = WorkflowStore.shared.workflows.map {
            WorkflowWebhookSigningCore.sanitizedForExport($0)
        }
        if let data = BackupArchive.encodePayload(workflows) {
            payloads[BackupArchive.Domain.workflows.rawValue] = data
            counts[BackupArchive.Domain.workflows.rawValue] = workflows.count
        }

        // 摘录库（v0.8.21）：条目 + 墓碑一起存，恢复后同步语义不倒退。
        let excerptStore = ExcerptStore.shared
        if let data = BackupArchive.encodePayload(ExcerptBackupPayload(
                excerpts: excerptStore.excerpts,
                pendingDeletions: excerptStore.pendingDeletions)) {
            payloads[BackupArchive.Domain.excerpts.rawValue] = data
            counts[BackupArchive.Domain.excerpts.rawValue] = excerptStore.excerpts.count
        }
        // 剪贴板历史（v0.8.21）：同样条目 + 墓碑。
        let clipboardStore = ClipboardHistoryStore.shared
        if let data = BackupArchive.encodePayload(ClipboardBackupPayload(
                entries: clipboardStore.entries,
                pendingDeletions: clipboardStore.pendingDeletions)) {
            payloads[BackupArchive.Domain.clipboard.rawValue] = data
            counts[BackupArchive.Domain.clipboard.rawValue] = clipboardStore.entries.count
        }

        // v0.8.96 件 6：v0.8.21 之后新增的本机数据。
        let whiteboards = WhiteboardStore.shared.boardsByConversation
        if let data = BackupArchive.encodePayload(whiteboards) {
            payloads[BackupArchive.Domain.whiteboards.rawValue] = data
            counts[BackupArchive.Domain.whiteboards.rawValue] = whiteboards.count
        }
        let schedules = ScheduleBackupPayload(tasks: AgentScheduler.shared.tasks,
                                              templates: JobTemplateStore.shared.templates)
        if let data = BackupArchive.encodePayload(schedules) {
            payloads[BackupArchive.Domain.schedules.rawValue] = data
            counts[BackupArchive.Domain.schedules.rawValue] =
                schedules.tasks.count + schedules.templates.count
        }
        let skillEntries = backupSkills()
        if let data = BackupArchive.encodePayload(skillEntries) {
            payloads[BackupArchive.Domain.skills.rawValue] = data
            counts[BackupArchive.Domain.skills.rawValue] = skillEntries.count
        }
        let library = FeedLibrary(feeds: FeedStore.shared.feeds, items: FeedStore.shared.items)
        if let data = BackupArchive.encodePayload(library) {
            payloads[BackupArchive.Domain.feeds.rawValue] = data
            counts[BackupArchive.Domain.feeds.rawValue] = library.feeds.count
        }
        let profiles = app.formAutofillStore.savedProfiles
        if let data = BackupArchive.encodePayload(profiles) {
            payloads[BackupArchive.Domain.formProfiles.rawValue] = data
            counts[BackupArchive.Domain.formProfiles.rawValue] = profiles.count
        }
        let siteSettings = app.siteSettingsStore.allSettings
        if let data = BackupArchive.encodePayload(siteSettings) {
            payloads[BackupArchive.Domain.siteSettings.rawValue] = data
            counts[BackupArchive.Domain.siteSettings.rawValue] = siteSettings.count
        }
        let permissionRules = app.privacy.permissionStore.allRules
        if let data = BackupArchive.encodePayload(permissionRules) {
            payloads[BackupArchive.Domain.permissions.rawValue] = data
            counts[BackupArchive.Domain.permissions.rawValue] = permissionRules.count
        }
        let tabGroups = app.tabGroupStore.groups
        if let data = BackupArchive.encodePayload(tabGroups) {
            payloads[BackupArchive.Domain.tabGroups.rawValue] = data
            counts[BackupArchive.Domain.tabGroups.rawValue] = tabGroups.count
        }

        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let archive = BackupArchive(version: BackupArchive.currentVersion,
                                    exportedAt: Date(),
                                    appVersion: version,
                                    payloads: payloads,
                                    counts: counts)
        guard let plaintext = BackupArchive.encode(archive) else {
            throw CocoaError(.fileWriteUnknown)
        }
        let data: Data
        if let passphrase, !passphrase.isEmpty {
            let salt = SyncCrypto.generateSalt()
            let key = try SyncCrypto.deriveKEK(password: passphrase, saltBase64: salt)
            let sealed = try AES.GCM.seal(plaintext, using: key)
            guard let combined = sealed.combined else { throw BackupError.encryptionFailed }
            let envelope = EncryptedBackupEnvelope(
                format: EncryptedBackupEnvelope.format,
                version: EncryptedBackupEnvelope.currentVersion,
                kdf: EncryptedBackupEnvelope.kdfName,
                iterations: SyncCrypto.kdfIterations,
                salt: salt,
                ct: combined.base64EncodedString(),
                exportedAt: Date(),
                appVersion: version)
            guard let encoded = EncryptedBackupEnvelope.encode(envelope) else {
                throw BackupError.encryptionFailed
            }
            data = encoded
        } else {
            data = plaintext
        }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
        return (url, counts)
    }

    /// 桥的便捷形式：给目录就自动取默认文件名。
    @discardableResult
    static func export(toDirectory directory: URL,
                       passphrase: String? = nil) throws -> (url: URL, counts: [String: Int]) {
        try export(to: directory.appendingPathComponent(suggestedFileName()),
                   passphrase: passphrase)
    }

    // MARK: - Import

    /// 导入前预览（v0.7.28）：只读文件头，不碰任何 store。
    struct Preview {
        var version: Int
        var exportedAt: Date
        var appVersion: String
        var counts: [String: Int]
        var supported: Bool
        var encrypted: Bool
    }

    static func preview(from url: URL) throws -> Preview {
        let data = try Data(contentsOf: url)
        if let archive = BackupArchive.decode(data), !archive.payloads.isEmpty {
            return Preview(version: archive.version,
                           exportedAt: archive.exportedAt,
                           appVersion: archive.appVersion,
                           counts: archive.counts,
                           supported: archive.isSupported,
                           encrypted: false)
        }
        if let envelope = EncryptedBackupEnvelope.decode(data), envelope.isSupported {
            return Preview(version: envelope.version,
                           exportedAt: envelope.exportedAt,
                           appVersion: envelope.appVersion,
                           counts: [:],
                           supported: true,
                           encrypted: true)
        }
        throw BackupError.invalidArchive
    }

    @discardableResult
    static func importArchive(from url: URL, mode: Mode,
                              domains: Set<BackupArchive.Domain>? = nil,
                              passphrase: String? = nil) throws -> [String: Int] {
        guard let app = AppState.live else { throw BackupError.appNotReady }
        let data = try Data(contentsOf: url)
        let archive = try decodeArchive(from: data, passphrase: passphrase)
        guard archive.isSupported else {
            throw BackupError.unsupportedVersion(archive.version)
        }
        let wanted: (BackupArchive.Domain) -> Bool = { domains?.contains($0) ?? true }

        var applied: [String: Int] = [:]
        let decoder = JSONDecoder()

        if wanted(.bookmarks), let payload = archive.payloads[BackupArchive.Domain.bookmarks.rawValue],
           let tree = try? decoder.decode([Bookmark].self, from: payload) {
            switch mode {
            case .replace:
                app.bookmarkStore.replaceForSync(tree)
                applied[BackupArchive.Domain.bookmarks.rawValue] = totalBookmarks(tree)
            case .merge:
                let title = String(format: String(localized: "Imported %@"),
                                   DateFormatter.localizedString(from: Date(),
                                                                 dateStyle: .short,
                                                                 timeStyle: .none))
                applied[BackupArchive.Domain.bookmarks.rawValue] =
                    app.bookmarkStore.mergeImported(tree, folderTitle: title)
            }
        }

        if wanted(.history), let payload = archive.payloads[BackupArchive.Domain.history.rawValue],
           let entries = try? decoder.decode([HistoryEntry].self, from: payload) {
            switch mode {
            case .replace:
                app.historyStore.replaceForSync(entries)
                applied[BackupArchive.Domain.history.rawValue] = entries.count
            case .merge:
                let existing = Set(app.historyStore.entries.map(\.url))
                let missing = entries.filter { !existing.contains($0.url) }
                for entry in missing {
                    app.historyStore.addEntry(url: entry.url, title: entry.title)
                }
                applied[BackupArchive.Domain.history.rawValue] = missing.count
            }
        }

        if wanted(.readingList), let payload = archive.payloads[BackupArchive.Domain.readingList.rawValue],
           let items = try? decoder.decode([ReadingListItem].self, from: payload) {
            switch mode {
            case .replace:
                app.readingListStore.replaceForSync(items)
                applied[BackupArchive.Domain.readingList.rawValue] = items.count
            case .merge:
                let existing = Set(app.readingListStore.items.map(\.url))
                let missing = items.filter { !existing.contains($0.url) }
                for item in missing {
                    app.readingListStore.add(title: item.title, url: item.url)
                }
                applied[BackupArchive.Domain.readingList.rawValue] = missing.count
            }
        }

        if wanted(.quickDials), let payload = archive.payloads[BackupArchive.Domain.quickDials.rawValue],
           let dials = try? decoder.decode([QuickDial].self, from: payload) {
            switch mode {
            case .replace:
                app.quickDialStore.replaceForSync(dials)
                applied[BackupArchive.Domain.quickDials.rawValue] = dials.count
            case .merge:
                let existing = Set(app.quickDialStore.dials.map(\.url))
                let missing = dials.filter { !existing.contains($0.url) }
                for dial in missing {
                    app.quickDialStore.add(title: dial.title, url: dial.url)
                }
                applied[BackupArchive.Domain.quickDials.rawValue] = missing.count
            }
        }

        if wanted(.settings), let payload = archive.payloads[BackupArchive.Domain.settings.rawValue],
           let values = try? decoder.decode([String: BackupSettingValue].self, from: payload) {
            switch mode {
            case .replace:
                var count = 0
                for (key, value) in values {
                    guard let entry = SettingsSync.entry(forKey: key),
                          entry.apply(app.settings, syncValue(value)) else { continue }
                    count += 1
                }
                applied[BackupArchive.Domain.settings.rawValue] = count
            case .merge:
                // 设置没有"缺省"概念（false 也是值）：合并时不动设置，避免
                // 用旧备份覆盖用户当前偏好。UI/文档明确说明。
                applied[BackupArchive.Domain.settings.rawValue] = 0
            }
        }

        if wanted(.agentMemory), let payload = archive.payloads[BackupArchive.Domain.agentMemory.rawValue],
           let memory = try? decoder.decode(MemoryArchive.self, from: payload) {
            let result = AgentMemoryStore.shared.importArchive(
                memory, mode: mode == .replace ? .replace : .merge)
            applied[BackupArchive.Domain.agentMemory.rawValue] = result.facts + result.summaries
        }

        if wanted(.readerHighlights),
           let payload = archive.payloads[BackupArchive.Domain.readerHighlights.rawValue],
           let items = try? decoder.decode([ReaderHighlight].self, from: payload) {
            switch mode {
            case .replace:
                ReaderHighlightStore.shared.replaceAll(items)
                applied[BackupArchive.Domain.readerHighlights.rawValue] = items.count
            case .merge:
                applied[BackupArchive.Domain.readerHighlights.rawValue] =
                    ReaderHighlightStore.shared.merge(items)
            }
        }

        if wanted(.workflows),
           let payload = archive.payloads[BackupArchive.Domain.workflows.rawValue],
           let items = try? decoder.decode([Workflow].self, from: payload) {
            switch mode {
            case .replace:
                WorkflowStore.shared.replaceAll(items)
                applied[BackupArchive.Domain.workflows.rawValue] = items.count
            case .merge:
                applied[BackupArchive.Domain.workflows.rawValue] =
                    WorkflowStore.shared.merge(items)
            }
        }

        if wanted(.excerpts),
           let payload = archive.payloads[BackupArchive.Domain.excerpts.rawValue],
           let bundle = try? decoder.decode(ExcerptBackupPayload.self, from: payload) {
            switch mode {
            case .replace:
                ExcerptStore.shared.replaceAllForBackup(bundle.excerpts,
                                                        pendingDeletions: bundle.pendingDeletions)
                applied[BackupArchive.Domain.excerpts.rawValue] = bundle.excerpts.count
            case .merge:
                applied[BackupArchive.Domain.excerpts.rawValue] =
                    ExcerptStore.shared.mergeForBackup(bundle.excerpts)
            }
        }

        if wanted(.clipboard),
           let payload = archive.payloads[BackupArchive.Domain.clipboard.rawValue],
           let bundle = try? decoder.decode(ClipboardBackupPayload.self, from: payload) {
            switch mode {
            case .replace:
                ClipboardHistoryStore.shared.replaceAllForBackup(
                    bundle.entries, pendingDeletions: bundle.pendingDeletions)
                applied[BackupArchive.Domain.clipboard.rawValue] = bundle.entries.count
            case .merge:
                applied[BackupArchive.Domain.clipboard.rawValue] =
                    ClipboardHistoryStore.shared.mergeForBackup(bundle.entries)
            }
        }

        // v0.8.96 件 6：v0.8.21 之后新增的本机数据。
        if wanted(.tabGroups),
           let payload = archive.payloads[BackupArchive.Domain.tabGroups.rawValue],
           let groups = try? decoder.decode([TabGroup].self, from: payload) {
            guard let store = AppState.live?.tabGroupStore else { return applied }
            switch mode {
            case .replace:
                store.replaceAll(groups)
                applied[BackupArchive.Domain.tabGroups.rawValue] = groups.count
            case .merge:
                let existing = Set(store.groups.map(\.id))
                let merged = store.groups + groups.filter { !existing.contains($0.id) }
                store.replaceAll(merged)
                applied[BackupArchive.Domain.tabGroups.rawValue] = merged.count
            }
        }
        if wanted(.permissions),
           let payload = archive.payloads[BackupArchive.Domain.permissions.rawValue],
           let rules = try? decoder.decode([PermissionRule].self, from: payload),
           let store = AppState.live?.privacy.permissionStore {
            switch mode {
            case .replace:
                store.replaceAll(rules)
            case .merge:
                for rule in rules {
                    store.set(host: rule.host, type: rule.type, decision: rule.decision)
                }
            }
            applied[BackupArchive.Domain.permissions.rawValue] = rules.count
        }
        if wanted(.siteSettings),
           let payload = archive.payloads[BackupArchive.Domain.siteSettings.rawValue],
           let settings = try? decoder.decode([String: SiteSettings].self, from: payload) {
            guard let store = AppState.live?.siteSettingsStore else { return applied }
            let merged = mode == .merge
                ? store.allSettings.merging(settings) { _, new in new }
                : settings
            store.replaceAll(merged)
            applied[BackupArchive.Domain.siteSettings.rawValue] = merged.count
        }
        if wanted(.formProfiles),
           let payload = archive.payloads[BackupArchive.Domain.formProfiles.rawValue],
           let profiles = try? decoder.decode([FormAutofillProfile].self, from: payload) {
            guard let store = AppState.live?.formAutofillStore else { return applied }
            var merged = store.savedProfiles
            for profile in profiles {
                if let index = merged.firstIndex(where: { $0.id == profile.id }) {
                    merged[index] = profile
                } else {
                    merged.append(profile)
                }
            }
            store.replaceProfiles(merged)
            applied[BackupArchive.Domain.formProfiles.rawValue] = merged.count
        }
        if wanted(.feeds),
           let payload = archive.payloads[BackupArchive.Domain.feeds.rawValue],
           let library = try? decoder.decode(FeedLibrary.self, from: payload) {
            let store = FeedStore.shared
            var merged = FeedLibrary(feeds: store.feeds, items: store.items)
            if mode == .merge {
                for feed in library.feeds where !merged.feeds.contains(where: { $0.url == feed.url }) {
                    merged.feeds.append(feed)
                }
                for item in library.items where !merged.items.contains(where: { $0.id == item.id }) {
                    merged.items.append(item)
                }
            } else {
                merged = library
            }
            store.restore(merged)
            applied[BackupArchive.Domain.feeds.rawValue] = merged.feeds.count
        }
        if wanted(.schedules),
           let payload = archive.payloads[BackupArchive.Domain.schedules.rawValue],
           let bundle = try? decoder.decode(ScheduleBackupPayload.self, from: payload) {
            let scheduler = AgentScheduler.shared
            let tasks: [AgentScheduler.ScheduledTask]
            if mode == .merge {
                let existing = Set(scheduler.tasks.map(\.id))
                tasks = scheduler.tasks + bundle.tasks.filter { !existing.contains($0.id) }
            } else {
                tasks = bundle.tasks
            }
            scheduler.restoreTasks(tasks)
            let templateStore = JobTemplateStore.shared
            let templates: [JobTemplate]
            if mode == .merge {
                let existing = Set(templateStore.templates.map(\.id))
                templates = templateStore.templates
                    + bundle.templates.filter { !existing.contains($0.id) }
            } else {
                templates = bundle.templates
            }
            templateStore.restore(templates)
            applied[BackupArchive.Domain.schedules.rawValue] = tasks.count + templates.count
        }
        if wanted(.whiteboards),
           let payload = archive.payloads[BackupArchive.Domain.whiteboards.rawValue],
           let boards = try? decoder.decode([String: WhiteboardSpec].self, from: payload) {
            let store = WhiteboardStore.shared
            var merged = store.boardsByConversation
            for (key, spec) in boards { merged[key] = spec }
            if mode == .replace { merged = boards }
            store.restoreBoards(merged)
            applied[BackupArchive.Domain.whiteboards.rawValue] = merged.count
        }
        if wanted(.skills),
           let payload = archive.payloads[BackupArchive.Domain.skills.rawValue],
           let entries = try? decoder.decode([SkillBackupEntry].self, from: payload) {
            importSkills(entries, applied: &applied)
        }

        return applied
    }

    // MARK: - Helpers

    /// 技能导出（v0.8.96 件 6）：每个技能的文本文件（SKILL.md + 附属）按相对路径收。
    private static func backupSkills() -> [SkillBackupEntry] {
        SkillStore.shared.skills.compactMap { skill in
            var files: [String: String] = [:]
            if let dir = skill.directory {
                if let text = try? String(contentsOf: dir.appendingPathComponent("SKILL.md"),
                                          encoding: .utf8) {
                    files["SKILL.md"] = text
                }
                for (relative, absolute) in SkillStore.companionFiles(in: dir) {
                    if let text = try? String(contentsOfFile: absolute, encoding: .utf8) {
                        files[relative] = text
                    }
                }
            } else if let text = try? String(contentsOf: skill.url, encoding: .utf8) {
                files[skill.url.lastPathComponent] = text
            }
            return files.isEmpty ? nil : SkillBackupEntry(name: skill.name, files: files)
        }
    }

    /// 技能导入（v0.8.96 件 6）：落到临时目录再走 `SkillStore.importArchive`，
    /// 元数据与内容哈希由 store 重算（同名已存在时 store 的规则说了算）。
    private static func importSkills(_ entries: [SkillBackupEntry],
                                     applied: inout [String: Int]) {
        let fm = FileManager.default
        var imported = 0
        for entry in entries {
            let dir = fm.temporaryDirectory
                .appendingPathComponent("desire-skill-\(UUID().uuidString)", isDirectory: true)
            defer { try? fm.removeItem(at: dir) }
            guard (try? fm.createDirectory(at: dir, withIntermediateDirectories: true)) != nil else {
                continue
            }
            var wrote = false
            for (relative, text) in entry.files {
                guard !relative.isEmpty, !relative.contains("..") else { continue }
                let dest = dir.appendingPathComponent(relative)
                try? fm.createDirectory(at: dest.deletingLastPathComponent(),
                                        withIntermediateDirectories: true)
                if (try? text.write(to: dest, atomically: true, encoding: .utf8)) != nil {
                    wrote = true
                }
            }
            guard wrote else { continue }
            if (try? SkillStore.shared.importArchive(at: dir)) != nil { imported += 1 }
        }
        applied[BackupArchive.Domain.skills.rawValue] = imported
    }

    /// 明文 v1 直接读；v2 信封必须给对口令（错误口令与损坏文件同报）。
    private static func decodeArchive(from data: Data, passphrase: String?) throws -> BackupArchive {
        if let archive = BackupArchive.decode(data), !archive.payloads.isEmpty {
            return archive
        }
        guard let envelope = EncryptedBackupEnvelope.decode(data) else {
            throw BackupError.invalidArchive
        }
        guard envelope.isSupported else {
            throw BackupError.unsupportedVersion(envelope.version)
        }
        guard let passphrase, !passphrase.isEmpty else {
            throw BackupError.passphraseRequired
        }
        let key = try SyncCrypto.deriveKEK(password: passphrase,
                                           saltBase64: envelope.salt,
                                           iterations: UInt32(envelope.iterations))
        guard let combined = Data(base64Encoded: envelope.ct),
              let box = try? AES.GCM.SealedBox(combined: combined),
              let plaintext = try? AES.GCM.open(box, using: key),
              let archive = BackupArchive.decode(plaintext),
              !archive.payloads.isEmpty else {
            throw BackupError.wrongPassphrase
        }
        return archive
    }

    private static func backupValue(_ value: SettingsSyncValue) -> BackupSettingValue {
        switch value {
        case .string(let s): return .string(s)
        case .bool(let b): return .bool(b)
        case .number(let n): return .number(n)
        }
    }

    private static func syncValue(_ value: BackupSettingValue) -> SettingsSyncValue {
        switch value {
        case .string(let s): return .string(s)
        case .bool(let b): return .bool(b)
        case .number(let n): return .number(n)
        }
    }

    private static func flatBookmarks(_ nodes: [Bookmark]) -> [Bookmark] {
        nodes.flatMap { [$0] + flatBookmarks($0.children) }
    }

    private static func totalBookmarks(_ nodes: [Bookmark]) -> Int {
        flatBookmarks(nodes).count
    }
}

/// 备份载荷（v0.8.21）：摘录/剪贴板条目 + 墓碑。
private struct ExcerptBackupPayload: Codable {
    var excerpts: [Excerpt]
    var pendingDeletions: [String: Date]
}

private struct ClipboardBackupPayload: Codable {
    var entries: [ClipboardHistoryStore.Entry]
    var pendingDeletions: [String: Date]
}
