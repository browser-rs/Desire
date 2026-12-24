import CryptoKit
import Foundation

/// 技能启用/停用纯逻辑（v0.9.52 A-23，Foundation-only 进 harness）。
///
/// 停用仅是本地偏好：不删除技能文件、不改技能同步载荷、不放宽任何审批/权限；
/// 只收窄 Agent 运行时可见面（提示词清单、useSkill/listSkills、重复指令直通、工具精简）。
nonisolated enum SkillGateCore {
    static let maxDisabled = 500
    static let maxNameChars = 120

    /// 归一化停用集合：trim、去空、去重（保留原写法，按名字精确匹配）。
    static func normalized(_ raw: [String]) -> Set<String> {
        var seen = Set<String>()
        var out = Set<String>()
        for value in raw {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, trimmed.count <= maxNameChars else { continue }
            guard seen.insert(trimmed).inserted else { continue }
            out.insert(trimmed)
            if out.count >= maxDisabled { break }
        }
        return out
    }

    /// 删除已不存在的技能名（技能被删/改名后调用）。
    static func prune(disabled: Set<String>, existing: [String]) -> Set<String> {
        let live = Set(existing)
        return disabled.filter { live.contains($0) }
    }

    /// 把技能名列表分成启用/停用两组（保持原顺序）。
    static func partition(names: [String], disabled: Set<String>) -> (enabled: [String], disabled: [String]) {
        var enabled: [String] = []
        var blocked: [String] = []
        for name in names {
            if disabled.contains(name) { blocked.append(name) } else { enabled.append(name) }
        }
        return (enabled, blocked)
    }

    static func isBlocked(_ name: String, disabled: Set<String>) -> Bool {
        disabled.contains(name)
    }

    /// 稳定指纹（排序后 SHA-256 前缀）：供提示词静态层缓存判断是否需要重建。
    static func fingerprint(disabled: Set<String>) -> String {
        let sorted = disabled.sorted().joined(separator: "\u{1F}")
        let digest = SHA256.hash(data: Data(sorted.utf8))
        return digest.prefix(8).map { String(format: "%02x", $0) }.joined()
    }
}
