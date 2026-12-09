import Foundation

/// 更新渠道（v0.9.9 件 R1）：stable 只看正式版，beta 可看预发布版。
nonisolated enum UpdateChannel: String, Codable, CaseIterable, Sendable {
    case stable
    case beta
}

/// semver + prerelease 排序（Foundation-only，进 harness）。
///
/// 口径：`v0.9.10-beta.2` 的 prerelease 是 `["beta", "2"]`；同一核心版本下
/// **预发布 < 正式版**，`beta.2 > beta.1`，数字标识按数值比较、文字标识按字典序。
/// build 后缀（`+12`）忽略。解析失败一律视为"不更新"。
nonisolated enum UpdateChannelCore {
    static let prefKey = "update.channel"

    struct Version: Equatable, Comparable, Sendable {
        var major: Int
        var minor: Int
        var patch: Int
        /// nil/空 = 正式版；每段是数字或文字标识。
        var prerelease: [Prerelease]

        enum Prerelease: Equatable, Sendable {
            case numeric(Int)
            case text(String)
        }

        static func < (lhs: Version, rhs: Version) -> Bool {
            for (a, b) in [(lhs.major, rhs.major), (lhs.minor, rhs.minor),
                           (lhs.patch, rhs.patch)] where a != b {
                return a < b
            }
            if lhs.prerelease.isEmpty { return false }
            if rhs.prerelease.isEmpty { return true }
            let count = min(lhs.prerelease.count, rhs.prerelease.count)
            for index in 0..<count {
                let a = lhs.prerelease[index]
                let b = rhs.prerelease[index]
                if a == b { continue }
                switch (a, b) {
                case (.numeric(let x), .numeric(let y)):
                    return x < y
                case (.numeric, .text):
                    return true
                case (.text, .numeric):
                    return false
                case (.text(let x), .text(let y)):
                    return x < y
                }
            }
            return lhs.prerelease.count < rhs.prerelease.count
        }
    }

    static func channel(_ raw: String?) -> UpdateChannel {
        UpdateChannel(rawValue: (raw ?? "").lowercased()) ?? .stable
    }

    static func parse(_ tag: String) -> Version? {
        var text = tag.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("v") || text.hasPrefix("V") { text.removeFirst() }
        if let plus = text.firstIndex(of: "+") {
            text = String(text[..<plus])
        }
        var prerelease: [Version.Prerelease] = []
        if let dash = text.firstIndex(of: "-") {
            let suffix = String(text[text.index(after: dash)...])
            text = String(text[..<dash])
            prerelease = suffix.split(separator: ".", omittingEmptySubsequences: false)
                .map { part in
                    Int(part).map(Version.Prerelease.numeric)
                        ?? .text(String(part).lowercased())
                }
        }
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard !parts.isEmpty, parts.count <= 3 else { return nil }
        var numbers: [Int] = []
        for part in parts {
            guard let value = Int(part) else { return nil }
            numbers.append(value)
        }
        while numbers.count < 3 { numbers.append(0) }
        return Version(major: numbers[0], minor: numbers[1], patch: numbers[2],
                       prerelease: prerelease)
    }

    static func isPrerelease(_ tag: String) -> Bool {
        guard let version = parse(tag) else { return false }
        return !version.prerelease.isEmpty
    }

    static func isNewer(_ candidate: String, than installed: String) -> Bool {
        guard let a = parse(candidate), let b = parse(installed) else { return false }
        return a > b
    }
}
