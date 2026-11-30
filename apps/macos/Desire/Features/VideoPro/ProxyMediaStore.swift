import AVFoundation
import Combine
import Foundation

/// 代理媒体（v0.8.89）：>1080p 素材在后台生成 960×540 H.264 代理——**预览用代理、
/// 导出用原片**，代理缺失/源变更自动回退原片。manifest 落盘（源路径+mtime+大小 →
/// 代理文件），源变了下次自动重生成；生成走 JobStore 台账（完成/失败可见、可清理）。
@MainActor
final class ProxyMediaStore: ObservableObject {
    static let shared = ProxyMediaStore()

    struct Entry: Codable, Equatable {
        var sourcePath: String
        var proxyPath: String
        var sourceModified: Double
        var sourceSize: Int64
    }

    enum State: Equatable {
        case none
        case generating
        case ready
        case failed(String)
    }

    @Published private(set) var entries: [String: Entry] = [:]
    @Published private(set) var states: [String: State] = [:]

    private init() {
        load()
    }

    /// 自动生成开关（默认开；偏好走 AppPrefs，封闭实例自动隔离）。
    nonisolated static var autoEnabled: Bool {
        AppPrefs.defaults.object(forKey: "videopro.autoProxy") as? Bool ?? true
    }

    @discardableResult
    static func setAutoEnabled(_ enabled: Bool) -> Bool {
        AppPrefs.defaults.set(enabled, forKey: "videopro.autoProxy")
        return enabled
    }

    func state(for source: URL) -> State {
        if let state = states[source.path], state != State.none { return state }
        return proxyURL(for: source) != nil ? State.ready : State.none
    }

    /// 有效代理：manifest 有、文件在、源没变（mtime+大小）。
    func proxyURL(for source: URL) -> URL? {
        guard let entry = entries[source.path] else { return nil }
        guard isValid(entry: entry, source: source) else { return nil }
        return URL(fileURLWithPath: entry.proxyPath)
    }

    private func isValid(entry: Entry, source: URL) -> Bool {
        let attrs = try? FileManager.default.attributesOfItem(atPath: source.path)
        let modified = (attrs?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        guard abs(modified - entry.sourceModified) < 0.5, size == entry.sourceSize else { return false }
        return FileManager.default.fileExists(atPath: entry.proxyPath)
    }

    /// 需要代理：长边 > 1920（4K/8K 与高码率 HEVC 都算）。
    nonisolated static func needsProxy(resolution: CGSize?) -> Bool {
        guard let resolution, resolution.width > 0, resolution.height > 0 else { return false }
        return max(resolution.width, resolution.height) > 1920
    }

    /// 生成（或复用）代理：立刻返回；后台任务 + JobStore 台账。
    func ensureProxy(for source: URL) {
        let key = source.path
        if proxyURL(for: source) != nil { return }
        if states[key] == .generating { return }
        states[key] = .generating
        Task { await self.generate(source: source) }
    }

    private func generate(source: URL) async {
        let key = source.path
        let dir = Self.directory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let proxyURL = dir.appendingPathComponent(Self.proxyName(for: source))
        let job = JobStore.shared.start(
            title: String(localized: "Proxy: \(source.lastPathComponent)"),
            kind: .media, detail: "960×540", source: "videopro")
        let asset = AVURLAsset(url: source)
        guard let session = AVAssetExportSession(asset: asset,
                                                 presetName: AVAssetExportPreset960x540) else {
            states[key] = .failed("export engine unavailable")
            JobStore.shared.finish(job, state: .failed, error: "export engine unavailable")
            return
        }
        try? FileManager.default.removeItem(at: proxyURL)
        do {
            try await session.export(to: proxyURL, as: .mp4)
            let attrs = try? FileManager.default.attributesOfItem(atPath: key)
            let modified = (attrs?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
            let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
            entries[key] = Entry(sourcePath: key, proxyPath: proxyURL.path,
                                 sourceModified: modified, sourceSize: size)
            states[key] = .ready
            save()
            // 预览若已用原片建过合成，代理就绪后要重建一次才会切到代理。
            NotificationCenter.default.post(name: .videoProProxyChanged, object: key)
            JobStore.shared.finish(job, state: .done,
                                   detail: proxyURL.lastPathComponent,
                                   artifactURL: proxyURL.path)
        } catch {
            states[key] = .failed(error.localizedDescription)
            try? FileManager.default.removeItem(at: proxyURL)
            JobStore.shared.finish(job,
                                   state: error is CancellationError ? .cancelled : .failed,
                                   error: error.localizedDescription)
        }
    }

    func removeProxy(for source: URL) {
        if let entry = entries.removeValue(forKey: source.path) {
            try? FileManager.default.removeItem(atPath: entry.proxyPath)
        }
        states[source.path] = State.none
        save()
        // 预览回退原片：通知编辑器重建合成。
        NotificationCenter.default.post(name: .videoProProxyChanged, object: source.path)
    }

    func clearAll() {
        for entry in entries.values {
            try? FileManager.default.removeItem(atPath: entry.proxyPath)
        }
        entries.removeAll()
        states.removeAll()
        save()
        NotificationCenter.default.post(name: .videoProProxyChanged, object: nil)
    }

    /// 代理占用磁盘字节数。
    var diskUsage: Int64 {
        entries.values.reduce(Int64(0)) { total, entry in
            let attrs = try? FileManager.default.attributesOfItem(atPath: entry.proxyPath)
            return total + ((attrs?[.size] as? NSNumber)?.int64Value ?? 0)
        }
    }

    // MARK: - 落盘

    private static var directory: URL {
        StorageRoot.directory.appendingPathComponent("VideoProProxies", isDirectory: true)
    }

    private static var manifestURL: URL {
        directory.appendingPathComponent("manifest.json")
    }

    private static func proxyName(for source: URL) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in source.path.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100_0000_01b3
        }
        return String(hash, radix: 16) + "-"
            + source.deletingPathExtension().lastPathComponent + ".mp4"
    }

    private func load() {
        guard let data = try? Data(contentsOf: Self.manifestURL),
              let decoded = try? JSONDecoder().decode([String: Entry].self, from: data) else {
            return
        }
        entries = decoded
    }

    private func save() {
        try? FileManager.default.createDirectory(at: Self.directory, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(entries) {
            try? data.write(to: Self.manifestURL, options: .atomic)
        }
    }
}


extension Notification.Name {
    /// 某个素材的代理集合变了（就绪/移除/清空；object = 源路径字符串或 nil）：
    /// 视频编辑器据此重建预览（切到代理或回退原片）。导出始终用原片。
    static let videoProProxyChanged = Notification.Name("me.siwi.Desire.videoPro.proxyChanged")
}
