import Foundation

extension TimelineCore {
    /// 工程内自定义调色 Look（v0.9.47 V-19）。
    nonisolated struct ColorLook: Codable, Equatable, Identifiable, Sendable {
        var id: UUID
        var name: String
        var grade: ColorGrade
        var createdAt: Date
        var updatedAt: Date

        init(id: UUID = UUID(), name: String, grade: ColorGrade,
             createdAt: Date = Date(), updatedAt: Date = Date()) {
            self.id = id
            self.name = name
            self.grade = grade
            self.createdAt = createdAt
            self.updatedAt = updatedAt
        }

        private enum CodingKeys: String, CodingKey {
            case id, name, grade, createdAt, updatedAt
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = (try? c.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID()
            name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? ""
            grade = (try? c.decodeIfPresent(ColorGrade.self, forKey: .grade)) ?? ColorGrade()
            createdAt = (try? c.decodeIfPresent(Date.self, forKey: .createdAt)) ?? Date()
            updatedAt = (try? c.decodeIfPresent(Date.self, forKey: .updatedAt)) ?? createdAt
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(id, forKey: .id)
            try c.encode(name, forKey: .name)
            try c.encode(grade, forKey: .grade)
            try c.encode(createdAt, forKey: .createdAt)
            try c.encode(updatedAt, forKey: .updatedAt)
        }
    }

    nonisolated enum ColorLookCore {
        static let maxLooks = 50
        static let maxNameChars = 40

        enum Failure: String, Error, Equatable, Sendable {
            case invalidName = "invalid-name"
            case duplicateName = "duplicate-name"
            case lookLimit = "look-limit"
            case neutralGrade = "neutral-grade"
            case lookNotFound = "look-not-found"
            case clipNotFound = "clip-not-found"
        }

        static func cleanName(_ raw: String) -> String {
            raw.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        static func sanitized(_ raw: [ColorLook]?) -> [ColorLook]? {
            guard let raw, !raw.isEmpty else { return nil }
            var seenIDs = Set<UUID>()
            var seenNames = Set<String>()
            var out: [ColorLook] = []
            for var look in raw {
                let name = cleanName(look.name)
                guard !name.isEmpty, name.count <= maxNameChars else { continue }
                let key = name.lowercased()
                guard !seenNames.contains(key), !seenIDs.contains(look.id) else { continue }
                let grade = look.grade.clamped()
                guard !grade.isNeutral else { continue }
                look.name = name
                look.grade = grade
                seenIDs.insert(look.id)
                seenNames.insert(key)
                out.append(look)
                if out.count >= maxLooks { break }
            }
            return out.isEmpty ? nil : out
        }

        static func save(project: TimelineCore.Project, name raw: String,
                         grade: TimelineCore.ColorGrade,
                         now: Date = Date()) -> Result<(TimelineCore.Project, ColorLook), Failure> {
            let name = cleanName(raw)
            guard !name.isEmpty, name.count <= maxNameChars else { return .failure(.invalidName) }
            let clamped = grade.clamped()
            guard !clamped.isNeutral else { return .failure(.neutralGrade) }
            var looks = sanitized(project.colorLooks) ?? []
            guard looks.count < maxLooks else { return .failure(.lookLimit) }
            let key = name.lowercased()
            guard !looks.contains(where: { $0.name.lowercased() == key }) else {
                return .failure(.duplicateName)
            }
            var look = ColorLook(name: name, grade: clamped, createdAt: now, updatedAt: now)
            look.grade.preset = clamped.preset
            looks.append(look)
            var updated = project
            updated.colorLooks = looks
            return .success((updated, look))
        }

        static func rename(project: TimelineCore.Project, id: UUID,
                           newName raw: String, now: Date = Date()) -> Result<TimelineCore.Project, Failure> {
            guard var looks = sanitized(project.colorLooks),
                  let index = looks.firstIndex(where: { $0.id == id }) else {
                return .failure(.lookNotFound)
            }
            let name = cleanName(raw)
            guard !name.isEmpty, name.count <= maxNameChars else { return .failure(.invalidName) }
            let key = name.lowercased()
            guard !looks.contains(where: { $0.id != id && $0.name.lowercased() == key }) else {
                return .failure(.duplicateName)
            }
            looks[index].name = name
            looks[index].updatedAt = now
            var updated = project
            updated.colorLooks = looks
            return .success(updated)
        }

        static func remove(project: TimelineCore.Project, id: UUID) -> Result<TimelineCore.Project, Failure> {
            guard let looks = sanitized(project.colorLooks),
                  looks.contains(where: { $0.id == id }) else {
                return .failure(.lookNotFound)
            }
            var updated = project
            updated.colorLooks = sanitized(looks.filter { $0.id != id })
            return .success(updated)
        }

        static func apply(project: TimelineCore.Project, lookID: UUID,
                          clipID: UUID) -> Result<TimelineCore.Project, Failure> {
            guard let looks = sanitized(project.colorLooks),
                  let look = looks.first(where: { $0.id == lookID }) else {
                return .failure(.lookNotFound)
            }
            guard TimelineCore.clip(project, withID: clipID) != nil else {
                return .failure(.clipNotFound)
            }
            guard let next = TimelineCore.setColorGrade(project, clipID: clipID, grade: look.grade) else {
                return .failure(.clipNotFound)
            }
            return .success(next)
        }
    }
}
