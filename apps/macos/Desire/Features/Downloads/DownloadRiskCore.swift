import Foundation

/// 下载文件本地方案检查的纯逻辑（v0.9.17 ①-1，Foundation-only）。
///
/// 只做分类：扩展名/签名/公证/隔离标记/压缩包内容。**不联网**、不做云信誉；
/// 工具缺失/超时归 unknown，不把“查不到”伪造成 high。
nonisolated enum DownloadRiskCore {
    enum Level: String, Codable, Equatable, Sendable {
        case unknown
        case low
        case medium
        case high
    }

    struct Signature: Equatable, Sendable {
        var checked: Bool = false
        var signed: Bool = false
        var adHoc: Bool = false
        var notarized: Bool = false
        var authority: String?
        var identifier: String?
    }

    struct Verdict: Equatable, Sendable {
        var level: Level
        var reasons: [String]
        var flags: [String]
    }

    static func rank(_ level: Level) -> Int {
        switch level {
        case .unknown: return 0
        case .low: return 1
        case .medium: return 2
        case .high: return 3
        }
    }

    static let dangerousExtensions: Set<String> = [
        "dmg", "pkg", "mpkg", "app", "deb", "rpm", "iso", "img", "hdim",
        "sh", "zsh", "bash", "command", "tool", "terminal", "scpt",
        "applescript", "workflow", "jar", "exe", "msi", "bat", "cmd",
        "ps1", "vbs", "reg",
    ]

    static func isDangerousExtension(_ fileName: String) -> Bool {
        let ext = (fileName as NSString).pathExtension.lowercased()
        return dangerousExtensions.contains(ext)
    }

    static func dangerousEntries(_ entries: [String]) -> [String] {
        entries.filter { isDangerousExtension($0) }
    }

    /// 双扩展名（`invoice.pdf.app`）：最后一段已是危险类型，前面的安全后缀是伪装。
    static func looksDisguised(_ fileName: String) -> Bool {
        let parts = fileName.lowercased().split(separator: ".")
        guard parts.count >= 3 else { return false }
        let last = String(parts[parts.count - 1])
        let previous = String(parts[parts.count - 2])
        return dangerousExtensions.contains(last)
            && ["pdf", "jpg", "jpeg", "png", "txt", "doc", "docx", "zip"].contains(previous)
    }

    static func classify(fileName: String,
                         signature: Signature,
                         quarantine: String?,
                         archiveEntries: [String]) -> Verdict {
        var reasons: [String] = []
        var flags: [String] = []
        let dangerous = isDangerousExtension(fileName)
        let disguised = looksDisguised(fileName)
        let archiveDangerous = dangerousEntries(archiveEntries)
        if quarantine?.isEmpty == false {
            flags.append("quarantined")
        } else {
            flags.append("no-quarantine")
        }

        if !signature.checked {
            reasons.append("Code signature could not be inspected.")
            return Verdict(level: .unknown, reasons: reasons, flags: flags)
        }
        if signature.notarized {
            flags.append("notarized")
        }
        if signature.signed && !signature.adHoc {
            flags.append("signed")
        } else if signature.adHoc {
            flags.append("adhoc")
        } else {
            flags.append("unsigned")
        }

        var level: Level = .low
        if disguised {
            level = .high
            reasons.append("The file name disguises \(fileName) as a document.")
        }
        if dangerous {
            if !signature.signed || signature.adHoc {
                level = .high
                reasons.append("Executable or installer type without a trusted signature.")
            } else if rank(level) < rank(.medium) {
                level = .medium
                reasons.append("Executable or installer type — open only if you trust the source.")
            }
        }
        if !archiveDangerous.isEmpty {
            if !signature.signed || signature.adHoc {
                level = .high
            } else if rank(level) < rank(.medium) {
                level = .medium
            }
            reasons.append("The archive contains \(archiveDangerous.count) executable/installer item(s), including \(archiveDangerous.prefix(3).joined(separator: ", ")).")
        }
        if quarantine == nil || quarantine?.isEmpty == true {
            if dangerous || !archiveDangerous.isEmpty {
                reasons.append("The file is not marked as quarantined; it may not have come through a normal browser download.")
            }
        }
        if level == .low {
            reasons.append("No executable type or dangerous archive members found.")
        }
        return Verdict(level: level, reasons: reasons, flags: flags)
    }
}
