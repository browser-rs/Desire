import Combine
import Foundation
import os

/// 运营回复模板库本地存储（v0.9.44 P-16）。
///
/// 只落本地偏好域：`promotion.replyTemplates`（自定义模板数组，≤40）与
/// `promotion.replyTemplateHistory`（版本条目数组，≤200；每模板 5 版）。
/// 不进同步域、不写 tombstone。坏 JSON 回退空列表并给出 `loadWarning`，
/// 不静默覆盖旧字节（直到用户显式保存/恢复/删除才重写）。
@MainActor
final class PromotionReplyTemplateStore: ObservableObject {
    static let shared = PromotionReplyTemplateStore()
    static let templatesKey = "promotion.replyTemplates"
    static let historyKey = "promotion.replyTemplateHistory"
    static let corruptTemplatesWarning = "corrupt-templates"
    static let corruptHistoryWarning = "corrupt-history"

    @Published private(set) var templates: [PromotionReplyTemplateCore.Template] = []
    @Published private(set) var history: [PromotionReplyTemplateCore.Version] = []
    @Published private(set) var loadWarning: String?

    private var templatesCorrupt = false
    private var historyCorrupt = false

    private static let log = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "me.siwi.Desire",
        category: "promotion-reply-templates")

    private init() {
        load()
    }

    // MARK: - Loading

    private func load() {
        templatesCorrupt = false
        historyCorrupt = false
        loadTemplates()
        loadHistory()
        updateWarning()
    }

    private func loadTemplates() {
        guard let raw = AppPrefs.defaults.object(forKey: Self.templatesKey) else {
            templates = []
            return
        }
        guard let data = raw as? Data,
              let decoded = try? JSONDecoder().decode(
                [PromotionReplyTemplateCore.Template].self, from: data),
              decoded.count <= PromotionReplyTemplateCore.maxTemplates else {
            templates = []
            templatesCorrupt = true
            Self.log.warning("reply templates unreadable; starting empty")
            return
        }
        var ids = Set<UUID>()
        var names = Set<String>()
        for template in decoded {
            guard case .success = PromotionReplyTemplateCore.validateTemplate(
                name: template.name, body: template.body,
                kind: template.kind, channel: template.channel) else {
                templates = []
                templatesCorrupt = true
                Self.log.warning("reply templates invalid; starting empty")
                return
            }
            let normalizedName = template.name
                .trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !ids.contains(template.id), !names.contains(normalizedName) else {
                templates = []
                templatesCorrupt = true
                Self.log.warning("reply templates duplicated; starting empty")
                return
            }
            ids.insert(template.id)
            names.insert(normalizedName)
        }
        templates = decoded
    }

    private func loadHistory() {
        guard let raw = AppPrefs.defaults.object(forKey: Self.historyKey) else {
            history = []
            return
        }
        guard let data = raw as? Data,
              let decoded = try? JSONDecoder().decode(
                [PromotionReplyTemplateCore.Version].self, from: data) else {
            history = []
            historyCorrupt = true
            Self.log.warning("reply template history unreadable; starting empty")
            return
        }
        var ids = Set<UUID>()
        for entry in decoded {
            guard PromotionReplyTemplateCore.validate(entry) == nil,
                  !ids.contains(entry.id) else {
                history = []
                historyCorrupt = true
                Self.log.warning("reply template history invalid; starting empty")
                return
            }
            ids.insert(entry.id)
        }
        let knownTemplateIDs: Set<UUID>
        if templatesCorrupt {
            knownTemplateIDs = Set(decoded.map(\.templateID))
        } else {
            knownTemplateIDs = Set(templates.map(\.id))
        }
        let filtered = decoded.filter { knownTemplateIDs.contains($0.templateID) }
        history = PromotionReplyTemplateCore.pruneHistory(entries: filtered)
    }

    private func updateWarning() {
        if templatesCorrupt {
            loadWarning = Self.corruptTemplatesWarning
        } else if historyCorrupt {
            loadWarning = Self.corruptHistoryWarning
        } else {
            loadWarning = nil
        }
    }

    // MARK: - Queries

    func template(id: UUID) -> PromotionReplyTemplateCore.Template? {
        templates.first { $0.id == id }
    }

    func versionCount(for templateID: UUID) -> Int {
        history(for: templateID).count
    }

    func history(for templateID: UUID) -> [PromotionReplyTemplateCore.Version] {
        PromotionReplyTemplateCore.versions(for: templateID, in: history)
    }

    func render(templateID: UUID,
                context: PromotionReplyTemplateCore.KnownContext)
        -> Result<PromotionReplyTemplateCore.RenderResult, PromotionReplyTemplateCore.Failure> {
        guard let template = template(id: templateID) else {
            return .failure(.templateNotFound)
        }
        return .success(PromotionReplyTemplateCore.render(body: template.body, context: context))
    }

    func render(body: String,
                context: PromotionReplyTemplateCore.KnownContext)
        -> PromotionReplyTemplateCore.RenderResult {
        PromotionReplyTemplateCore.render(body: body, context: context)
    }

    // MARK: - Mutations

    @discardableResult
    func saveTemplate(id: UUID? = nil, name: String, body: String,
                      kind: PromotionInteraction.Kind? = nil,
                      channel: String? = nil,
                      now: Date = Date())
        -> Result<PromotionReplyTemplateCore.Template, PromotionReplyTemplateCore.Failure> {
        let input: PromotionReplyTemplateCore.TemplateInput
        switch PromotionReplyTemplateCore.validateTemplate(
            name: name, body: body, kind: kind, channel: channel) {
        case .failure(let failure):
            return .failure(failure)
        case .success(let value):
            input = value
        }

        var nextTemplates = templates
        var nextHistory = history
        let saved: PromotionReplyTemplateCore.Template

        if let id {
            guard let index = nextTemplates.firstIndex(where: { $0.id == id }) else {
                return .failure(.templateNotFound)
            }
            if hasNameConflict(input.name, excluding: id, in: nextTemplates) {
                return .failure(.nameConflict)
            }
            let old = nextTemplates[index]
            let oldHash = PromotionReplyTemplateCore.contentHash(
                name: old.name, kind: old.kind, channel: old.channel, body: old.body)
            let newHash = PromotionReplyTemplateCore.contentHash(
                name: input.name, kind: input.kind, channel: input.channel, body: input.body)
            if oldHash != newHash {
                let version = PromotionReplyTemplateCore.historyVersion(
                    template: old, reason: .edit, now: now)
                nextHistory = PromotionReplyTemplateCore.pruneHistory(
                    entries: PromotionReplyTemplateCore.record(version, into: nextHistory))
            }
            var updated = old
            updated.name = input.name
            updated.kind = input.kind
            updated.channel = input.channel
            updated.body = input.body
            updated.updatedAt = now
            nextTemplates[index] = updated
            saved = updated
        } else {
            if hasNameConflict(input.name, excluding: nil, in: nextTemplates) {
                return .failure(.nameConflict)
            }
            guard nextTemplates.count < PromotionReplyTemplateCore.maxTemplates else {
                return .failure(.templateLimit)
            }
            let created = PromotionReplyTemplateCore.Template(
                name: input.name, kind: input.kind, channel: input.channel,
                body: input.body, createdAt: now, updatedAt: now)
            nextTemplates.append(created)
            saved = created
        }

        guard commit(templates: nextTemplates, history: nextHistory) else {
            return .failure(.writeFailed)
        }
        return .success(saved)
    }

    @discardableResult
    func deleteTemplate(id: UUID)
        -> Result<PromotionReplyTemplateCore.Template, PromotionReplyTemplateCore.Failure> {
        guard let index = templates.firstIndex(where: { $0.id == id }) else {
            return .failure(.templateNotFound)
        }
        let removed = templates[index]
        let nextTemplates = templates.filter { $0.id != id }
        let nextHistory = history.filter { $0.templateID != id }
        guard commit(templates: nextTemplates, history: nextHistory) else {
            return .failure(.writeFailed)
        }
        return .success(removed)
    }

    @discardableResult
    func restoreVersion(templateID: UUID, versionID: UUID, confirm: Bool,
                        now: Date = Date())
        -> Result<PromotionReplyTemplateCore.Template, PromotionReplyTemplateCore.Failure> {
        guard confirm else { return .failure(.confirmRequired) }
        guard let index = templates.firstIndex(where: { $0.id == templateID }) else {
            return .failure(.templateNotFound)
        }
        guard let version = history.first(where: {
            $0.id == versionID && $0.templateID == templateID
        }) else {
            return .failure(.historyNotFound)
        }
        guard PromotionReplyTemplateCore.validate(version) == nil else {
            return .failure(.restoreFailed)
        }
        if hasNameConflict(version.name, excluding: templateID, in: templates) {
            return .failure(.nameConflict)
        }

        let current = templates[index]
        var nextHistory = history
        let before = PromotionReplyTemplateCore.historyVersion(
            template: current, reason: .beforeRestore, now: now)
        nextHistory = PromotionReplyTemplateCore.record(before, into: nextHistory)
        nextHistory = PromotionReplyTemplateCore.pruneHistory(entries: nextHistory)

        var updated = current
        updated.name = version.name
        updated.kind = version.kind
        updated.channel = version.channel
        updated.body = version.body
        updated.updatedAt = now
        var nextTemplates = templates
        nextTemplates[index] = updated

        guard commit(templates: nextTemplates, history: nextHistory) else {
            return .failure(.restoreFailed)
        }
        return .success(updated)
    }

    @discardableResult
    func clearHistory(templateID: UUID, confirm: Bool)
        -> Result<Int, PromotionReplyTemplateCore.Failure> {
        guard confirm else { return .failure(.confirmRequired) }
        guard templates.contains(where: { $0.id == templateID }) else {
            return .failure(.templateNotFound)
        }
        let matching = history.filter { $0.templateID == templateID }
        if matching.isEmpty && !historyCorrupt {
            return .failure(.historyEmpty)
        }
        let nextHistory = history.filter { $0.templateID != templateID }
        guard commit(templates: templates, history: nextHistory) else {
            return .failure(.writeFailed)
        }
        return .success(matching.count)
    }

    func reload() {
        load()
    }

    // MARK: - Persistence

    private func hasNameConflict(_ name: String,
                                 excluding templateID: UUID?,
                                 in list: [PromotionReplyTemplateCore.Template]) -> Bool {
        let target = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return list.contains { template in
            guard template.id != templateID else { return false }
            let existing = template.name.trimmingCharacters(in: .whitespacesAndNewlines)
            return existing.compare(target, options: .caseInsensitive) == .orderedSame
        }
    }

    private func commit(templates newTemplates: [PromotionReplyTemplateCore.Template],
                        history newHistory: [PromotionReplyTemplateCore.Version]) -> Bool {
        let validTemplateIDs = Set(newTemplates.map(\.id))
        let cleanedHistory = newHistory.filter { validTemplateIDs.contains($0.templateID) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let templatesData = try? encoder.encode(newTemplates),
              let historyData = try? encoder.encode(cleanedHistory) else {
            Self.log.error("reply template encoding failed")
            return false
        }
        let defaults = AppPrefs.defaults
        defaults.set(templatesData, forKey: Self.templatesKey)
        defaults.set(historyData, forKey: Self.historyKey)
        templates = newTemplates
        history = cleanedHistory
        templatesCorrupt = false
        historyCorrupt = false
        updateWarning()
        return true
    }
}
