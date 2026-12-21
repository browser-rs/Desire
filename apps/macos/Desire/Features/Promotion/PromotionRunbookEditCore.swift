import Foundation

/// 发布日 Runbook 编辑校验纯逻辑（v0.9.46 P-19，Foundation-only）。
///
/// 只编辑既有的 `PromotionRunbookStep` 字段（不加字段/不改模板生成/自动满足派生）；
/// 每次成功操作由 Store 一次持久化，失败零修改。
nonisolated enum PromotionRunbookEditCore {
    static let maxSteps = 40
    static let titleMax = 120
    static let noteMax = 2000
    static let platformMax = 40
    static let capabilityMax = 32
    static let offsetDaysRange = -30...365

    enum Failure: String, Error, Equatable, Sendable, LocalizedError {
        case invalidInput = "invalid-input"
        case invalidTitle = "invalid-title"
        case invalidOffset = "invalid-offset"
        case invalidKind = "invalid-kind"
        case invalidPlatform = "invalid-platform"
        case invalidCapability = "invalid-capability"
        case invalidNote = "invalid-note"
        case tooManySteps = "too-many-steps"
        case duplicateStep = "duplicate-step"
        case stepNotFound = "step-not-found"
        case cannotMove = "cannot-move"

        var errorDescription: String? { rawValue }
    }

    enum MoveDirection: String, Equatable, Sendable {
        case up
        case down
    }

    /// nil 字段 = 不改；platform/capability/note 传空串清除。
    struct Patch: Equatable, Sendable {
        var title: String?
        var offsetDays: Int?
        var kind: PromotionRunbookStep.Kind?
        var platform: String?
        var capability: String?
        var note: String?

        init(title: String? = nil, offsetDays: Int? = nil,
             kind: PromotionRunbookStep.Kind? = nil, platform: String? = nil,
             capability: String? = nil, note: String? = nil) {
            self.title = title
            self.offsetDays = offsetDays
            self.kind = kind
            self.platform = platform
            self.capability = capability
            self.note = note
        }
    }

    struct Draft: Equatable, Sendable {
        var title: String
        var offsetDays: Int = 0
        var kind: PromotionRunbookStep.Kind = .prepare
        var platform: String = ""
        var capability: String?
        var note: String = ""
    }

    private static func cleanTitle(_ raw: String) throws -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= titleMax else {
            throw Failure.invalidTitle
        }
        guard !trimmed.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7F }) else {
            throw Failure.invalidTitle
        }
        return trimmed
    }

    private static func checkOffset(_ value: Int) throws {
        guard offsetDaysRange.contains(value) else { throw Failure.invalidOffset }
    }

    private static func cleanPlatform(_ raw: String) throws -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count <= platformMax else { throw Failure.invalidPlatform }
        guard !trimmed.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7F }) else {
            throw Failure.invalidPlatform
        }
        return trimmed
    }

    private static func cleanCapability(_ raw: String?) throws -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return nil }
        guard trimmed.count <= capabilityMax else { throw Failure.invalidCapability }
        let scalars = Array(trimmed.unicodeScalars)
        guard let first = scalars.first else { throw Failure.invalidCapability }
        let firstValue = first.value
        let firstIsLetter = (firstValue >= 0x41 && firstValue <= 0x5A)
            || (firstValue >= 0x61 && firstValue <= 0x7A)
        guard firstIsLetter else { throw Failure.invalidCapability }
        for scalar in scalars {
            let value = scalar.value
            let isLetter = (value >= 0x41 && value <= 0x5A) || (value >= 0x61 && value <= 0x7A)
            let isDigit = value >= 0x30 && value <= 0x39
            let isPunct = value == 0x5F || value == 0x2D
            guard isLetter || isDigit || isPunct else { throw Failure.invalidCapability }
        }
        return trimmed
    }

    private static func cleanNote(_ raw: String) throws -> String {
        var filtered = ""
        for scalar in raw.unicodeScalars {
            if scalar.value == 0x0D { continue }
            if scalar.value == 0x09 { filtered.append(" "); continue }
            if scalar.value == 0x0A { filtered.unicodeScalars.append(scalar); continue }
            if scalar.value < 0x20 || scalar.value == 0x7F { continue }
            filtered.unicodeScalars.append(scalar)
        }
        let trimmed = filtered.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count <= noteMax else { throw Failure.invalidNote }
        return trimmed
    }

    private static func validateAll(_ step: PromotionRunbookStep) throws {
        _ = try cleanTitle(step.title)
        try checkOffset(step.offsetDays)
        _ = try cleanPlatform(step.platform)
        _ = try cleanCapability(step.capability)
        _ = try cleanNote(step.note)
    }

    static func addStep(to steps: [PromotionRunbookStep], draft: Draft,
                        now: Date = Date(), newID: UUID = UUID())
        -> Result<[PromotionRunbookStep], Failure> {
        guard steps.count < maxSteps else { return .failure(.tooManySteps) }
        do {
            let step = PromotionRunbookStep(
                id: newID,
                offsetDays: draft.offsetDays,
                title: try cleanTitle(draft.title),
                kind: draft.kind,
                platform: try cleanPlatform(draft.platform),
                capability: try cleanCapability(draft.capability),
                isDone: false,
                doneAt: nil,
                note: try cleanNote(draft.note))
            try checkOffset(step.offsetDays)
            guard !steps.contains(where: { $0.id == newID }) else {
                return .failure(.duplicateStep)
            }
            var updated = steps
            updated.append(step)
            return .success(updated)
        } catch let failure as Failure {
            return .failure(failure)
        } catch {
            return .failure(.invalidInput)
        }
    }

    static func updateStep(in steps: [PromotionRunbookStep], id: UUID, patch: Patch)
        -> Result<[PromotionRunbookStep], Failure> {
        guard let index = steps.firstIndex(where: { $0.id == id }) else {
            return .failure(.stepNotFound)
        }
        var step = steps[index]
        do {
            if let title = patch.title { step.title = try cleanTitle(title) }
            if let offset = patch.offsetDays {
                try checkOffset(offset)
                step.offsetDays = offset
            }
            if let kind = patch.kind { step.kind = kind }
            if let platform = patch.platform { step.platform = try cleanPlatform(platform) }
            if let capability = patch.capability {
                step.capability = try cleanCapability(capability)
            }
            if let note = patch.note { step.note = try cleanNote(note) }
            try validateAll(step)
            var updated = steps
            updated[index] = step
            return .success(updated)
        } catch let failure as Failure {
            return .failure(failure)
        } catch {
            return .failure(.invalidInput)
        }
    }

    static func removeStep(in steps: [PromotionRunbookStep], id: UUID)
        -> Result<[PromotionRunbookStep], Failure> {
        guard let index = steps.firstIndex(where: { $0.id == id }) else {
            return .failure(.stepNotFound)
        }
        var updated = steps
        updated.remove(at: index)
        return .success(updated)
    }

    static func moveStep(in steps: [PromotionRunbookStep], id: UUID,
                         direction: MoveDirection) -> Result<[PromotionRunbookStep], Failure> {
        guard let index = steps.firstIndex(where: { $0.id == id }) else {
            return .failure(.stepNotFound)
        }
        let target: Int
        switch direction {
        case .up:
            guard index > 0 else { return .failure(.cannotMove) }
            target = index - 1
        case .down:
            guard index + 1 < steps.count else { return .failure(.cannotMove) }
            target = index + 1
        }
        var updated = steps
        updated.swapAt(index, target)
        return .success(updated)
    }

    static func markStep(in steps: [PromotionRunbookStep], id: UUID,
                         done: Bool, now: Date = Date())
        -> Result<[PromotionRunbookStep], Failure> {
        guard let index = steps.firstIndex(where: { $0.id == id }) else {
            return .failure(.stepNotFound)
        }
        var step = steps[index]
        step.isDone = done
        if done {
            if step.doneAt == nil { step.doneAt = now }
        } else {
            step.doneAt = nil
        }
        var updated = steps
        updated[index] = step
        return .success(updated)
    }

    static func progress(steps: [PromotionRunbookStep], campaignID: UUID,
                         posts: [PromotionPost]) -> (done: Int, total: Int) {
        PromotionRunbook.progress(steps: steps, campaignID: campaignID, posts: posts)
    }
}
