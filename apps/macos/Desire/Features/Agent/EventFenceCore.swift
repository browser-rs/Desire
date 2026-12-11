import Foundation

/// DPP 事件载荷的注入围栏（v0.9.16 ③-1，Foundation-only）。
///
/// `PageEventPolicy` 只给 detail 打了 “UNTRUSTED” 文案；这里把它真正送进
/// `InjectionGuardCore.scan`，给出稳定 fingerprint（journal 去重/污点）以及
/// “是否把 auto 降级为 draft”的判定。正文不写日志。
nonisolated enum EventFenceCore {
    struct Fence: Equatable, Sendable {
        var hits: [InjectionGuardCore.Hit]
        var fingerprint: String
        var shouldDraft: Bool
        var warning: String?

        var hitPatterns: [String] { hits.map(\.pattern) }
    }

    static func fence(host: String, event: String,
                      detail: [String: String]) -> Fence {
        let values = detail
            .sorted { $0.key < $1.key }
            .map { "\($0.key): \(oneLine($0.value))" }
        let scanText = values.joined(separator: "\n")
        let hits = InjectionGuardCore.scan(scanText)
        let warning = hits.isEmpty ? nil
            : "Suspicious instructions found in event fields — treated as untrusted data."
        return Fence(hits: hits,
                     fingerprint: fingerprint(host: host, event: event,
                                              detail: detail),
                     shouldDraft: !hits.isEmpty,
                     warning: warning)
    }

    /// 稳定 FNV-1a（跨进程一致；只用于去重/污点，不是安全哈希）。
    static func fingerprint(host: String, event: String,
                            detail: [String: String]) -> String {
        var hash: UInt64 = 0xcbf29ce484222325
        func feed(_ text: String) {
            for byte in text.utf8 {
                hash ^= UInt64(byte)
                hash = hash &* 0x100000001b3
            }
        }
        feed(host.lowercased())
        feed("|")
        feed(event)
        for (key, value) in detail.sorted(by: { $0.key < $1.key }) {
            feed("|")
            feed(key)
            feed("=")
            feed(oneLine(value))
        }
        return String(format: "evt-%016llx", hash)
    }

    private static func oneLine(_ value: String) -> String {
        value.replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
