import Foundation

/// VideoPro 全局调色 Look 库纯逻辑（v0.9.50 V-22，Foundation-only 进 harness）。
nonisolated enum VideoLookLibraryCore {
    static let schema = "desire-video-look-library/1"
    static let maxLooks = 100
    static let maxNameChars = 40

    enum Failure: Error, Equatable, Sendable {
        case invalidName
        case duplicateName
        case lookLimit
        case neutralGrade
        case lookNotFound
        case lutMissing
        case lutInvalid
        case lutTooLarge
        case projectLookLimit
        case invalidInput
        case writeFailed

        var code: String {
            switch self {
            case .invalidName: return "invalid-name"
            case .duplicateName: return "duplicate-name"
            case .lookLimit: return "look-limit"
            case .neutralGrade: return "neutral-grade"
            case .lookNotFound: return "look-not-found"
            case .lutMissing: return "lut-missing"
            case .lutInvalid: return "lut-invalid"
            case .lutTooLarge: return "lut-too-large"
            case .projectLookLimit: return "project-look-limit"
            case .invalidInput: return "invalid-input"
            case .writeFailed: return "write-failed"
            }
        }

        var message: String {
            switch self {
            case .invalidName: return String(localized: "Look names must be 1–40 characters.")
            case .duplicateName: return String(localized: "A global Look already uses that name.")
            case .lookLimit: return String(localized: "The global Look library can hold at most 100 Looks.")
            case .neutralGrade: return String(localized: "Save a non-neutral color grade as a Look.")
            case .lookNotFound: return String(localized: "The Look no longer exists in the global library.")
            case .lutMissing: return String(localized: "A referenced LUT file is missing.")
            case .lutInvalid: return String(localized: "A LUT file is not a valid .cube.")
            case .lutTooLarge: return String(localized: "A LUT file is larger than 4 MB.")
            case .projectLookLimit: return String(localized: "The current project already has 50 Looks.")
            case .invalidInput: return String(localized: "The Look input is invalid.")
            case .writeFailed: return String(localized: "Could not save the global Look library.")
            }
        }
    }

    static func cleanName(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func validName(_ raw: String) -> String? {
        let name = cleanName(raw)
        guard !name.isEmpty, name.count <= maxNameChars else { return nil }
        return name
    }

    static func uniqueName(_ base: String, existing: [String]) -> String {
        let lower = Set(existing.map { $0.lowercased() })
        let clean = validName(base) ?? "Look"
        if !lower.contains(clean.lowercased()) { return clean }
        var n = 2
        while true {
            let suffix = " (\(n))"
            let room = max(1, maxNameChars - suffix.count)
            let candidate = String(clean.prefix(room)) + suffix
            if !lower.contains(candidate.lowercased()) { return candidate }
            n += 1
        }
    }

    static func sanitized(_ raw: [TimelineCore.ColorLook]?) -> [TimelineCore.ColorLook]? {
        guard let raw, !raw.isEmpty else { return nil }
        var seenIDs = Set<UUID>()
        var seenNames = Set<String>()
        var out: [TimelineCore.ColorLook] = []
        for var look in raw {
            guard let name = validName(look.name) else { continue }
            let key = name.lowercased()
            guard seenNames.insert(key).inserted, seenIDs.insert(look.id).inserted else { continue }
            let grade = look.grade.clamped()
            guard !grade.isNeutral else { continue }
            look.name = name
            look.grade = grade
            out.append(look)
            if out.count >= maxLooks { break }
        }
        return out.isEmpty ? nil : out
    }

    static func save(existing raw: [TimelineCore.ColorLook], name rawName: String,
                     grade rawGrade: TimelineCore.ColorGrade, now: Date = Date())
        -> Result<(looks: [TimelineCore.ColorLook], look: TimelineCore.ColorLook), Failure> {
        guard let name = validName(rawName) else { return .failure(.invalidName) }
        let grade = rawGrade.clamped()
        guard !grade.isNeutral else { return .failure(.neutralGrade) }
        var looks = sanitized(raw) ?? []
        guard looks.count < maxLooks else { return .failure(.lookLimit) }
        guard !looks.contains(where: { $0.name.lowercased() == name.lowercased() }) else {
            return .failure(.duplicateName)
        }
        let look = TimelineCore.ColorLook(id: UUID(), name: name, grade: grade,
                                          createdAt: now, updatedAt: now)
        looks.append(look)
        return .success((looks, look))
    }

    static func rename(_ raw: [TimelineCore.ColorLook], id: UUID, newName rawName: String,
                       now: Date = Date()) -> Result<[TimelineCore.ColorLook], Failure> {
        guard var looks = sanitized(raw), let index = looks.firstIndex(where: { $0.id == id }) else {
            return .failure(.lookNotFound)
        }
        guard let name = validName(rawName) else { return .failure(.invalidName) }
        let key = name.lowercased()
        guard !looks.contains(where: { $0.id != id && $0.name.lowercased() == key }) else {
            return .failure(.duplicateName)
        }
        looks[index].name = name
        looks[index].updatedAt = now
        return .success(looks)
    }

    static func remove(_ raw: [TimelineCore.ColorLook], id: UUID) -> Result<[TimelineCore.ColorLook], Failure> {
        guard let looks = sanitized(raw), looks.contains(where: { $0.id == id }) else {
            return .failure(.lookNotFound)
        }
        return .success(sanitized(looks.filter { $0.id != id }) ?? [])
    }

    static func copyToProject(_ look: TimelineCore.ColorLook, project: TimelineCore.Project,
                              now: Date = Date())
        -> Result<(project: TimelineCore.Project, look: TimelineCore.ColorLook), Failure> {
        var looks = TimelineCore.ColorLookCore.sanitized(project.colorLooks) ?? []
        guard looks.count < TimelineCore.ColorLookCore.maxLooks else {
            return .failure(.projectLookLimit)
        }
        guard let valid = validName(look.name) else { return .failure(.invalidName) }
        let finalName = TimelineCore.ColorLookCore.sanitized([
            TimelineCore.ColorLook(id: UUID(), name: valid, grade: look.grade)
        ])?.first?.name ?? uniqueName(valid, existing: looks.map(\.name))
        let finalName2 = looks.contains(where: { $0.name.lowercased() == finalName.lowercased() })
            ? uniqueName(valid, existing: looks.map(\.name))
            : finalName
        let copy = TimelineCore.ColorLook(id: UUID(), name: finalName2, grade: look.grade.clamped(),
                                          createdAt: now, updatedAt: now)
        looks.append(copy)
        var updated = project
        updated.colorLooks = TimelineCore.ColorLookCore.sanitized(looks)
        return .success((updated, copy))
    }
}
