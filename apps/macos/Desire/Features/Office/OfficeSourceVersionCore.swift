import Foundation

/// 办公源文件版本快照与保存闸门（v0.9.32 O-03，Foundation-only，进 harness）。
///
/// 保存前比较打开时的 `Stamp` 与当前文件：SHA-256 相同即视为内容未变（允许保存
/// 并刷新 mtime/size）；摘要不同则冲突，必须拒绝写入或基于打开快照另存。
nonisolated enum OfficeSourceVersionCore {
    struct Stamp: Codable, Equatable, Sendable {
        var size: Int64
        var modifiedMillis: Int64
        var sha256: String
    }

    enum SourceState: Equatable, Sendable {
        case present(Stamp)
        case missing
        case unreadable
    }

    enum ChangeReason: String, Codable, Equatable, Sendable, CaseIterable {
        case size
        case modified
        case digest
    }

    enum Check: Equatable, Sendable {
        case match(stamp: Stamp)
        case changed(reasons: [ChangeReason], current: Stamp)
        case missing
        case unreadable

        var isMatch: Bool {
            if case .match = self { return true }
            return false
        }

        var currentStamp: Stamp? {
            switch self {
            case .match(let stamp): stamp
            case .changed(_, let stamp): stamp
            case .missing, .unreadable: nil
            }
        }
    }

    enum PatchOutcome: Equatable, Sendable {
        case applied(count: Int, source: Stamp)
        case noChanges(source: Stamp)
        case conflict(current: Stamp)
        case failed(code: String, message: String)
    }

    /// 归一化 64 位十六进制摘要；非法返回 nil。
    static func normalizedDigest(_ raw: String) -> String? {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard value.count == 64,
              value.unicodeScalars.allSatisfy({ scalar in
                  (scalar.value >= 48 && scalar.value <= 57)
                      || (scalar.value >= 97 && scalar.value <= 102)
              }) else { return nil }
        return value
    }

    static func classify(expected: Stamp?, current: SourceState) -> Check {
        switch current {
        case .missing:
            return .missing
        case .unreadable:
            return .unreadable
        case .present(let stamp):
            guard let expected else { return .match(stamp: stamp) }
            guard stamp.sha256 == expected.sha256 else {
                var reasons: [ChangeReason] = []
                if stamp.size != expected.size { reasons.append(.size) }
                if stamp.modifiedMillis != expected.modifiedMillis { reasons.append(.modified) }
                reasons.append(.digest)
                return .changed(reasons: reasons, current: stamp)
            }
            return .match(stamp: stamp)
        }
    }

    /// 便捷入口：expected 为空 = legacy 放行（仍返回当前 stamp）。
    static func check(expected: Stamp?, current: Stamp?) -> Check {
        classify(expected: expected, current: current.map { .present($0) } ?? .unreadable)
    }
}
