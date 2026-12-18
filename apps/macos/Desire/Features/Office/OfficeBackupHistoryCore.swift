import Foundation

/// 办公文档多代保存备份历史纯逻辑（v0.9.39 O-12，Foundation-only 进 harness）。
///
/// 仅 `.docx/.pptx/.xlsx` 参与历史；`.<name>.history/backup-<UTC>-<uuid8>/<name>` 存旧 `.bak`。
/// `.bak` 始终为上一版本；历史最多保留最近 3 份；恢复由 Service 做 zip 校验/原子替换。
nonisolated enum OfficeBackupHistoryCore {
    static let maxHistory = 3
    static let supportedExtensions: Set<String> = ["docx", "pptx", "xlsx"]

    struct EntryInfo: Equatable, Sendable {
        var id: String
        var savedAt: Date
        var valid: Bool
        var bytes: Int64

        init(id: String, savedAt: Date, valid: Bool, bytes: Int64) {
            self.id = id
            self.savedAt = savedAt
            self.valid = valid
            self.bytes = bytes
        }

        var bridgeJSON: [String: Any] {
            let formatter = ISO8601DateFormatter()
            return [
                "id": id,
                "savedAt": savedAt.timeIntervalSince1970,
                "savedAtISO": formatter.string(from: savedAt),
                "valid": valid,
                "bytes": bytes,
            ]
        }
    }

    struct Summary: Equatable, Sendable {
        var validCount: Int
        var invalidCount: Int
        var totalBytes: Int64

        init(validCount: Int = 0, invalidCount: Int = 0, totalBytes: Int64 = 0) {
            self.validCount = validCount
            self.invalidCount = invalidCount
            self.totalBytes = totalBytes
        }
    }

    enum BackupState: String, Equatable, Sendable {
        case missing, valid, invalid, unsupported
    }

    static func isSupported(url: URL) -> Bool {
        supportedExtensions.contains(url.pathExtension.lowercased())
    }

    static func isSupported(path: String) -> Bool {
        isSupported(url: URL(fileURLWithPath: path))
    }

    /// `target` 同目录隐藏历史目录：`.report.docx.history`。
    static func historyDirectory(for target: URL) -> URL {
        target.deletingLastPathComponent()
            .appendingPathComponent(".\(target.lastPathComponent).history", isDirectory: true)
    }

    /// 固定 `.bak` 规则：`report.docx` → `report.docx.bak`；无扩展名 → `.office.bak`。
    static func backupURL(for target: URL) -> URL {
        let ext = target.pathExtension
        let suffix = (ext.isEmpty ? "office" : ext) + ".bak"
        return target.deletingPathExtension().appendingPathExtension(suffix)
    }

    private static func makeDateFormatter() -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd-HHmmss-SSS"
        return formatter
    }

    static func entryID(date: Date = Date(), uuid: UUID = UUID()) -> String {
        let stamp = makeDateFormatter().string(from: date)
        let suffix = uuid.uuidString.replacingOccurrences(of: "-", with: "")
            .prefix(8).lowercased()
        return "backup-\(stamp)-\(suffix)"
    }

    static func parseDate(_ id: String) -> Date? {
        let prefix = "backup-"
        guard id.hasPrefix(prefix) else { return nil }
        let rest = String(id.dropFirst(prefix.count))
        let parts = rest.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 4, parts[0].count == 8, parts[1].count == 6,
              parts[2].count == 3, parts[3].count == 8 else { return nil }
        let stamp = "\(parts[0])-\(parts[1])-\(parts[2])"
        return makeDateFormatter().date(from: stamp)
    }

    static func validateEntryID(_ id: String) -> Bool {
        let prefix = "backup-"
        guard id.hasPrefix(prefix) else { return false }
        let rest = String(id.dropFirst(prefix.count))
        let parts = rest.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return false }
        func digits(_ part: Substring, _ count: Int) -> Bool {
            part.count == count && part.unicodeScalars.allSatisfy {
                $0.value >= 48 && $0.value <= 57
            }
        }
        guard digits(parts[0], 8), digits(parts[1], 6), digits(parts[2], 3) else {
            return false
        }
        guard parts[3].count == 8 else { return false }
        let hex = CharacterSet(charactersIn: "0123456789abcdef")
        return parts[3].unicodeScalars.allSatisfy { hex.contains($0) }
    }

    static func entryDirectory(target: URL, id: String) -> URL? {
        guard validateEntryID(id) else { return nil }
        return historyDirectory(for: target).appendingPathComponent(id, isDirectory: true)
    }

    static func entryFileURL(target: URL, id: String) -> URL? {
        guard let dir = entryDirectory(target: target, id: id) else { return nil }
        return dir.appendingPathComponent(target.lastPathComponent)
    }

    /// 按 savedAt 选最旧应删条目；`protecting`（如当前恢复选中的条目）永不删除。
    static func pruned(_ entries: [(id: String, savedAt: Date)],
                       keep: Int = maxHistory,
                       protecting: Set<String> = []) -> [String] {
        let sorted = entries.sorted { a, b in
            if a.savedAt != b.savedAt { return a.savedAt > b.savedAt }
            return a.id > b.id
        }
        let protectedIDs = sorted.map(\.id).filter { protecting.contains($0) }
        var kept = Set(protectedIDs)
        let targetCount = max(max(0, keep), protectedIDs.count)
        for entry in sorted where !kept.contains(entry.id) {
            if kept.count >= targetCount { break }
            kept.insert(entry.id)
        }
        return sorted
            .filter { !kept.contains($0.id) }
            .sorted { a, b in
                if a.savedAt != b.savedAt { return a.savedAt < b.savedAt }
                return a.id < b.id
            }
            .map(\.id)
    }

    /// 有效条目数/无效条目数/有效条目总字节。
    static func summary(_ entries: [EntryInfo]) -> Summary {
        var valid = 0
        var invalid = 0
        var total: Int64 = 0
        for entry in entries {
            if entry.valid {
                valid += 1
                total += max(0, entry.bytes)
            } else {
                invalid += 1
            }
        }
        return Summary(validCount: valid, invalidCount: invalid, totalBytes: total)
    }

    static func classify(supported: Bool, backupExists: Bool,
                         backupValid: Bool) -> BackupState {
        guard supported else { return .unsupported }
        guard backupExists else { return .missing }
        return backupValid ? .valid : .invalid
    }

    // MARK: - History management (v0.9.40 O-13)

    enum OutputFailure: String, Error, Equatable, Sendable {
        case invalidOutput = "invalid-output"
        case outputExists = "output-exists"
    }

    /// 校验历史版本另存输出路径：必须是目标同扩展名的新普通文件路径，
    /// 不得等于当前文件/.bak、不得位于历史目录内、父目录必须存在且是目录；
    /// 已存在的目录/符号链接一律 invalid-output（普通文件是否允许覆盖由调用方判断）。
    static func validateOutputPath(_ raw: String, target: URL) -> Result<String, OutputFailure> {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("\0"), !trimmed.hasSuffix("/") else {
            return .failure(.invalidOutput)
        }
        let normalized = URL(fileURLWithPath: (trimmed as NSString).expandingTildeInPath)
            .standardizedFileURL.path
        let targetPath = target.standardizedFileURL.path
        let backupPath = backupURL(for: target).standardizedFileURL.path
        let historyPath = historyDirectory(for: target).standardizedFileURL.path
        if normalized == targetPath || normalized == backupPath { return .failure(.invalidOutput) }
        if normalized == historyPath || normalized.hasPrefix(historyPath + "/") {
            return .failure(.invalidOutput)
        }
        let targetExt = target.pathExtension.lowercased()
        let outputURL = URL(fileURLWithPath: normalized)
        guard !targetExt.isEmpty,
              outputURL.pathExtension.lowercased() == targetExt else {
            return .failure(.invalidOutput)
        }
        let fm = FileManager.default
        if let attrs = try? fm.attributesOfItem(atPath: normalized) {
            let type = attrs[.type] as? FileAttributeType
            if type == .typeDirectory || type == .typeSymbolicLink {
                return .failure(.invalidOutput)
            }
        }
        let parent = outputURL.deletingLastPathComponent()
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: parent.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            return .failure(.invalidOutput)
        }
        return .success(normalized)
    }

    /// 列出可按条目删除的无效历史 ID（仅合法 entryID 且 valid == false，按 ID 排序）。
    static func invalidIDs(_ entries: [EntryInfo]) -> [String] {
        entries.filter { !$0.valid && validateEntryID($0.id) }
            .map(\.id)
            .sorted()
    }
}

