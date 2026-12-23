import Combine
import Foundation

/// 本机全局调色 Look 库（v0.9.50 V-22）：跨工程复用，不参与同步/云备份。
/// 写前 `.bak`、临时写 + 读回；损坏时回退 `.bak` 并保留 corrupt 副本。
@MainActor
final class VideoLookLibraryStore: ObservableObject {
    static let shared = VideoLookLibraryStore()

    @Published private(set) var looks: [TimelineCore.ColorLook] = []

    private struct LibraryFile: Codable {
        var schema: String
        var looks: [TimelineCore.ColorLook]
    }

    private let fm = FileManager.default
    private let directory: URL
    private let fileURL: URL
    private let backupURL: URL
    private let managedLUTDirectory: URL

    private init() {
        let base = StorageRoot.directory.appendingPathComponent("VideoLookLibrary", isDirectory: true)
        directory = base
        fileURL = base.appendingPathComponent("library.json", isDirectory: false)
        backupURL = base.appendingPathComponent("library.json.bak", isDirectory: false)
        managedLUTDirectory = StorageRoot.directory.appendingPathComponent("VideoProLUTs", isDirectory: true)
        load()
    }

    static func maxLutBytes() -> Int { 4_000_000 }

    var lutDirectory: URL { managedLUTDirectory }
    var snapshotForPack: [TimelineCore.ColorLook] { looks }

    /// 配置迁移包应用/撤销（v0.9.51 V-23）：整库原子替换，沿用 persist 的
    /// `.bak` + 临时写 + 读回；不触碰工程/时间线。
    @discardableResult
    func replaceAllForPackApply(_ next: [TimelineCore.ColorLook]) -> Result<Void, VideoLookLibraryCore.Failure> {
        let sanitized: [TimelineCore.ColorLook]
        if next.isEmpty {
            sanitized = []
        } else if let value = VideoLookLibraryCore.sanitized(next) {
            sanitized = value
        } else {
            return .failure(.invalidInput)
        }
        guard persist(sanitized) else { return .failure(.writeFailed) }
        looks = sanitized
        return .success(())
    }

    // MARK: - Persistence

    private func load() {
        if let decoded = decodeFile(at: fileURL) {
            looks = decoded
            return
        }
        if let backup = decodeFile(at: backupURL) {
            looks = backup
            return
        }
        if fm.fileExists(atPath: fileURL.path) {
            let stamp = Int(Date().timeIntervalSince1970)
            let corrupt = directory.appendingPathComponent("library.json.corrupt-\(stamp)", isDirectory: false)
            try? fm.moveItem(at: fileURL, to: corrupt)
        }
        looks = []
    }

    private func decodeFile(at url: URL) -> [TimelineCore.ColorLook]? {
        guard let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(LibraryFile.self, from: data),
              file.schema == VideoLookLibraryCore.schema else { return nil }
        return VideoLookLibraryCore.sanitized(file.looks) ?? []
    }

    private func persist(_ next: [TimelineCore.ColorLook]) -> Bool {
        do {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true,
                                   attributes: [.posixPermissions: 0o700])
            try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(LibraryFile(schema: VideoLookLibraryCore.schema, looks: next))
            let temp = directory.appendingPathComponent(".library-\(UUID().uuidString).tmp")
            try data.write(to: temp, options: .atomic)
            let readBack = try Data(contentsOf: temp)
            guard let decoded = try? JSONDecoder().decode(LibraryFile.self, from: readBack),
                  decoded.schema == VideoLookLibraryCore.schema else {
                try? fm.removeItem(at: temp)
                return false
            }
            if fm.fileExists(atPath: fileURL.path) {
                if fm.fileExists(atPath: backupURL.path) { try? fm.removeItem(at: backupURL) }
                try? fm.copyItem(at: fileURL, to: backupURL)
                _ = try fm.replaceItemAt(fileURL, withItemAt: temp)
            } else {
                try fm.moveItem(at: temp, to: fileURL)
            }
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
            return true
        } catch {
            return false
        }
    }

    // MARK: - LUT validation

    private func isSymlink(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) ?? false
    }

    private func validateAndManageLUT(_ grade: inout TimelineCore.ColorGrade) -> VideoLookLibraryCore.Failure? {
        let raw = grade.lutPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return nil }
        let source = URL(fileURLWithPath: (raw as NSString).expandingTildeInPath).standardizedFileURL
        guard !isSymlink(source),
              let values = try? source.resourceValues(forKeys: [.isRegularFileKey]),
              values.isRegularFile == true else { return .lutMissing }
        guard let data = try? Data(contentsOf: source), !data.isEmpty else { return .lutMissing }
        guard data.count <= Self.maxLutBytes() else { return .lutTooLarge }
        guard let text = String(data: data, encoding: .utf8),
              case .success = TimelineCore.ColorLUT.parse(text) else { return .lutInvalid }
        let managedPrefix = managedLUTDirectory.standardizedFileURL.path + "/"
        if source.path.hasPrefix(managedPrefix) {
            grade.lutPath = source.path
            return nil
        }
        do {
            let managed = try ColorGrading.importLUT(from: source)
            grade.lutPath = managed.path
            return nil
        } catch {
            return .lutInvalid
        }
    }

    func lutStatus(for look: TimelineCore.ColorLook) -> String {
        let raw = look.grade.lutPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return "none" }
        let url = URL(fileURLWithPath: (raw as NSString).expandingTildeInPath).standardizedFileURL
        guard !isSymlink(url),
              let values = try? url.resourceValues(forKeys: [.isRegularFileKey]),
              values.isRegularFile == true,
              let data = try? Data(contentsOf: url) else { return "missing" }
        guard data.count <= Self.maxLutBytes() else { return "invalid" }
        guard let text = String(data: data, encoding: .utf8),
              case .success = TimelineCore.ColorLUT.parse(text) else { return "invalid" }
        return "ok"
    }

    private func healthyGrade(for look: TimelineCore.ColorLook) -> Result<TimelineCore.ColorGrade, VideoLookLibraryCore.Failure> {
        let status = lutStatus(for: look)
        if status == "missing" { return .failure(.lutMissing) }
        if status == "invalid" { return .failure(.lutInvalid) }
        return .success(look.grade)
    }

    // MARK: - CRUD / apply / copy

    @discardableResult
    func save(name: String, grade: TimelineCore.ColorGrade, now: Date = Date())
        -> Result<TimelineCore.ColorLook, VideoLookLibraryCore.Failure> {
        var prepared = grade.clamped()
        if let failure = validateAndManageLUT(&prepared) { return .failure(failure) }
        switch VideoLookLibraryCore.save(existing: looks, name: name, grade: prepared, now: now) {
        case .failure(let failure):
            return .failure(failure)
        case .success(let result):
            guard persist(result.looks) else { return .failure(.writeFailed) }
            looks = VideoLookLibraryCore.sanitized(result.looks) ?? result.looks
            return .success(result.look)
        }
    }

    @discardableResult
    func saveFromProjectLook(_ id: UUID, in store: VideoEditorStore, name: String? = nil,
                             now: Date = Date()) -> Result<TimelineCore.ColorLook, VideoLookLibraryCore.Failure> {
        guard let look = (store.project.colorLooks ?? []).first(where: { $0.id == id }) else {
            return .failure(.lookNotFound)
        }
        return save(name: name ?? look.name, grade: look.grade, now: now)
    }

    @discardableResult
    func rename(id: UUID, newName: String, now: Date = Date())
        -> Result<TimelineCore.ColorLook, VideoLookLibraryCore.Failure> {
        switch VideoLookLibraryCore.rename(looks, id: id, newName: newName, now: now) {
        case .failure(let failure):
            return .failure(failure)
        case .success(let next):
            guard persist(next) else { return .failure(.writeFailed) }
            looks = next
            guard let updated = looks.first(where: { $0.id == id }) else { return .failure(.lookNotFound) }
            return .success(updated)
        }
    }

    @discardableResult
    func remove(id: UUID) -> Result<Void, VideoLookLibraryCore.Failure> {
        switch VideoLookLibraryCore.remove(looks, id: id) {
        case .failure(let failure):
            return .failure(failure)
        case .success(let next):
            guard persist(next) else { return .failure(.writeFailed) }
            looks = next
            return .success(())
        }
    }

    @discardableResult
    func apply(id: UUID, to store: VideoEditorStore, clipIDs: [UUID]? = nil)
        -> Result<ColorLookBatchCore.Outcome, VideoLookLibraryCore.Failure> {
        guard let look = looks.first(where: { $0.id == id }) else { return .failure(.lookNotFound) }
        let grade: TimelineCore.ColorGrade
        switch healthyGrade(for: look) {
        case .failure(let failure): return .failure(failure)
        case .success(let value): grade = value
        }
        return store.applyGlobalColorLookGrade(grade, clipIDs: clipIDs)
    }

    @discardableResult
    func copyToProject(id: UUID, into store: VideoEditorStore, now: Date = Date())
        -> Result<TimelineCore.ColorLook, VideoLookLibraryCore.Failure> {
        guard let look = looks.first(where: { $0.id == id }) else { return .failure(.lookNotFound) }
        switch healthyGrade(for: look) {
        case .failure(let failure): return .failure(failure)
        case .success(let grade):
            var copy = look
            copy.grade = grade
            return store.copyGlobalColorLookToProject(copy)
        }
    }

    #if DEBUG
    func resetForTesting() {
        looks = []
        try? fm.removeItem(at: fileURL)
        try? fm.removeItem(at: backupURL)
    }

    func replaceForTesting(_ values: [TimelineCore.ColorLook]) {
        let sanitized = VideoLookLibraryCore.sanitized(values) ?? []
        if persist(sanitized) { looks = sanitized }
    }
    #endif
}
