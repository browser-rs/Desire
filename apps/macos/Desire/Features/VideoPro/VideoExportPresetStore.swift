import Combine
import Foundation

/// 导出预设库（v0.8.89）：内置 4 个 + 用户自定义；JSON 导入导出。
@MainActor
final class VideoExportPresetStore: ObservableObject {
    static let shared = VideoExportPresetStore()

    @Published private(set) var presets: [VideoExportPreset] = VideoExportPreset.builtins {
        didSet { if !isApplyingAtomically { save() } }
    }

    private var isApplyingAtomically = false

    private init() {
        if let data = try? Data(contentsOf: Self.storeURL),
           let decoded = try? SyncJSON.makeDecoder().decode([VideoExportPreset].self, from: data),
           !decoded.isEmpty {
            presets = decoded
        }
    }

    @discardableResult
    func upsert(_ preset: VideoExportPreset) -> VideoExportPreset {
        let value = preset.clamped()
        if let index = presets.firstIndex(where: { $0.id == value.id }) {
            presets[index] = value
        } else {
            presets.append(value)
        }
        return value
    }

    func remove(_ id: UUID) {
        presets.removeAll { $0.id == id }
    }

    func preset(named name: String) -> VideoExportPreset? {
        presets.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    func exportPresets(to url: URL) throws {
        let data = try SyncJSON.makeEncoder().encode(presets)
        try data.write(to: url)
    }

    @discardableResult
    func importPresets(from url: URL) throws -> Int {
        let data = try Data(contentsOf: url)
        let decoded = try SyncJSON.makeDecoder().decode([VideoExportPreset].self, from: data)
        var added = 0
        for preset in decoded {
            if presets.contains(where: { $0.name == preset.name }) { continue }
            presets.append(preset.clamped())
            added += 1
        }
        return added
    }

    /// 原子替换整库（v0.9.44 V-16 预设包 apply）：先备份 `.bak` 与写临时文件、
    /// 回读校验，再原子换入并回读；任何一步失败都恢复旧 JSON 且不改内存 `presets`。
    /// 旧 raw `exportPresets`/`importPresets` 行为保持不变。
    @discardableResult
    func replacePresetsAtomically(_ next: [VideoExportPreset]) -> Bool {
        let fm = FileManager.default
        let url = Self.storeURL
        guard let data = try? SyncJSON.makeEncoder().encode(next) else { return false }
        let dir = url.deletingLastPathComponent()
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        } catch {
            return false
        }
        let oldData = try? Data(contentsOf: url)
        if let oldData {
            do {
                try oldData.write(to: Self.backupURL, options: .atomic)
            } catch {
                return false
            }
        }
        let temp = dir.appendingPathComponent(".\(url.lastPathComponent).tmp-\(UUID().uuidString)")
        do {
            try data.write(to: temp, options: .atomic)
            let staged = try Data(contentsOf: temp)
            guard staged == data else {
                try? fm.removeItem(at: temp)
                return false
            }
            if fm.fileExists(atPath: url.path) {
                _ = try fm.replaceItemAt(url, withItemAt: temp)
            } else {
                try fm.moveItem(at: temp, to: url)
            }
            let readBack = try Data(contentsOf: url)
            guard readBack == data else {
                if let oldData {
                    try? oldData.write(to: url, options: .atomic)
                } else {
                    try? fm.removeItem(at: url)
                }
                return false
            }
        } catch {
            try? fm.removeItem(at: temp)
            if let oldData {
                try? oldData.write(to: url, options: .atomic)
            } else {
                try? fm.removeItem(at: url)
            }
            return false
        }
        isApplyingAtomically = true
        presets = next
        isApplyingAtomically = false
        return true
    }

    private func save() {
        try? FileManager.default.createDirectory(at: Self.storeURL.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        if let data = try? SyncJSON.makeEncoder().encode(presets) {
            try? data.write(to: Self.storeURL)
        }
    }

    static var storeURL: URL {
        StorageRoot.directory.appendingPathComponent("VideoExportPresets.json")
    }

    static var backupURL: URL {
        URL(fileURLWithPath: storeURL.path + ".bak")
    }
}
