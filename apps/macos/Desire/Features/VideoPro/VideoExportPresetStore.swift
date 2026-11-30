import Combine
import Foundation

/// 导出预设库（v0.8.89）：内置 4 个 + 用户自定义；JSON 导入导出。
@MainActor
final class VideoExportPresetStore: ObservableObject {
    static let shared = VideoExportPresetStore()

    @Published private(set) var presets: [VideoExportPreset] = VideoExportPreset.builtins {
        didSet { save() }
    }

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

    private func save() {
        try? FileManager.default.createDirectory(at: Self.storeURL.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        if let data = try? SyncJSON.makeEncoder().encode(presets) {
            try? data.write(to: Self.storeURL)
        }
    }

    private static var storeURL: URL {
        StorageRoot.directory.appendingPathComponent("VideoExportPresets.json")
    }
}
