import Foundation

/// Agent 目标档案解析（v0.9.9 ②-1，Foundation-only）。
///
/// 只做“名字/ID → 档案”解析与错误文案；数据 store/窗口创建在宿主侧。
nonisolated enum ProfileTargetCore {
    struct Entry: Equatable, Sendable {
        let id: UUID
        let name: String

        init(id: UUID, name: String) {
            self.id = id
            self.name = name
        }
    }

    enum Target: Equatable, Sendable {
        case defaultProfile
        case profile(Entry)
    }

    enum Resolution: Equatable, Sendable {
        case target(Target)
        case failure(String)
    }

    /// `raw` nil/空 = 调用方未指定（不是 Default）；"default" 显式默认档案。
    /// 名字大小写不敏感；也接受 UUID 字符串。
    static func resolve(_ raw: String?, entries: [Entry]) -> Resolution {
        guard let raw else { return .failure("missing profile") }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .failure("missing profile") }
        if trimmed.lowercased() == "default" || trimmed.lowercased() == "(default)" {
            return .target(.defaultProfile)
        }
        if let id = UUID(uuidString: trimmed),
           let exact = entries.first(where: { $0.id == id }) {
            return .target(.profile(exact))
        }
        if let byName = entries.first(where: { $0.name.lowercased() == trimmed.lowercased() }) {
            return .target(.profile(byName))
        }
        let names = entries.map(\.name).sorted().joined(separator: ", ")
        return .failure("No profile named \(trimmed). Available: \(names.isEmpty ? "Default" : "Default, " + names)")
    }

    static func id(of target: Target) -> UUID? {
        switch target {
        case .defaultProfile: return nil
        case .profile(let entry): return entry.id
        }
    }

    static func name(of target: Target) -> String {
        switch target {
        case .defaultProfile: return "Default"
        case .profile(let entry): return entry.name
        }
    }
}
