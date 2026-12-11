import Foundation

/// 记忆写入档案解析 + 站点遗忘计划（v0.9.16 ②-2，Foundation-only）。
///
/// 写入优先级：显式请求 > 会话 > 当前活动档案；都没有才落 Default（nil）。
/// 遗忘只删该 host/`.host` 的 scoped facts，global 永不参与。
nonisolated enum MemoryWriteCore {
    struct FactRef: Equatable, Sendable {
        var id: UUID
        var scope: String?
        var content: String

        init(id: UUID, scope: String?, content: String) {
            self.id = id
            self.scope = scope
            self.content = content
        }
    }

    struct ForgetPlan: Equatable, Sendable {
        var matchedIDs: [UUID]
        var globalCount: Int
        var samples: [String]

        var matchedCount: Int { matchedIDs.count }
    }

    /// 写入档案解析。`requested` 来自桥/工具参数，`session` 来自当前会话，
    /// `active` 来自设置里的活动档案；全 nil = Default。
    static func resolveProfileID(requested: UUID?,
                                 session: UUID?,
                                 active: UUID?) -> UUID? {
        requested ?? session ?? active
    }

    static func forgetPlan(facts: [FactRef], host: String,
                           sampleLimit: Int = 5) -> ForgetPlan {
        let normalizedHost = MemoryScopeCore.normalizedHost(host)
        guard !normalizedHost.isEmpty else {
            return ForgetPlan(matchedIDs: [], globalCount: 0, samples: [])
        }
        var matched: [UUID] = []
        var global = 0
        var samples: [String] = []
        for fact in facts {
            guard MemoryScopeCore.normalizedScope(fact.scope) != nil else {
                global += 1
                continue
            }
            guard MemoryScopeCore.forgetMatches(scope: fact.scope,
                                                host: normalizedHost) else {
                continue
            }
            matched.append(fact.id)
            if samples.count < sampleLimit {
                let oneLine = fact.content
                    .replacingOccurrences(of: "\n", with: " ")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                samples.append(String(oneLine.prefix(80)))
            }
        }
        return ForgetPlan(matchedIDs: matched, globalCount: global,
                          samples: samples)
    }
}
