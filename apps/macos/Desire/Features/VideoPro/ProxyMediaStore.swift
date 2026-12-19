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
        let proxyURL = Self.proxyLocation(for: source)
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

    /// 批量按代理路径/源路径移除 manifest 条目与状态（v0.9.43 V-15）。
    /// 原子更新内存与 manifest 一次并只发一次 `.videoProProxyChanged`；不删除文件
    ///（清理服务只对已成功删除的代理文件调用；失败项保留条目以便重试）。
    @discardableResult
    func removeEntries(for paths: Set<String>) -> Int {
        guard !paths.isEmpty else { return 0 }
        func normalized(_ path: String) -> String {
            let expanded = (path as NSString).expandingTildeInPath
            return URL(fileURLWithPath: expanded).standardizedFileURL.path
        }
        var lookup = Set<String>()
        for path in paths {
            lookup.insert(path)
            lookup.insert(normalized(path))
        }
        var updatedEntries = entries
        var updatedStates = states
        var removed = 0
        var stateChanged = false
        for key in entries.keys.sorted() {
            guard let entry = entries[key] else { continue }
            let derivedProxy = Self.proxyLocation(for: URL(fileURLWithPath: entry.sourcePath)).path
            let candidates = [
                key, entry.proxyPath, entry.sourcePath, derivedProxy,
                normalized(key), normalized(entry.proxyPath),
                normalized(entry.sourcePath), normalized(derivedProxy),
            ]
            guard candidates.contains(where: { lookup.contains($0) }) else { continue }
            updatedEntries.removeValue(forKey: key)
            updatedStates[key] = State.none
            removed += 1
        }
        for key in states.keys {
            guard lookup.contains(key) || lookup.contains(normalized(key)) else { continue }
            if let current = updatedStates[key], current != State.none {
                updatedStates[key] = State.none
                stateChanged = true
            }
        }
        guard removed > 0 || stateChanged else { return 0 }
        entries = updatedEntries
        states = updatedStates
        save()
        NotificationCenter.default.post(name: .videoProProxyChanged, object: nil)
        return removed
    }

    /// 代理占用磁盘字节数。
    var diskUsage: Int64 {
        entries.values.reduce(Int64(0)) { total, entry in
            let attrs = try? FileManager.default.attributesOfItem(atPath: entry.proxyPath)
            return total + ((attrs?[.size] as? NSNumber)?.int64Value ?? 0)
        }
    }

    // MARK: - 落盘

    /// 代理存储根（`StorageRoot/VideoProProxies`；纯静态，清理扫描复用）。
    nonisolated static var proxyDirectoryURL: URL {
        StorageRoot.directory.appendingPathComponent("VideoProProxies", isDirectory: true)
    }

    private static var directory: URL { proxyDirectoryURL }

    private static var manifestURL: URL {
        directory.appendingPathComponent("manifest.json")
    }

    /// 代理命名纯函数（FNV-1a 64 + 源基名；生成/清理扫描/保护集合共用同一实现）。
    nonisolated static func proxyName(for source: URL) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in source.path.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100_0000_01b3
        }
        return String(hash, radix: 16) + "-"
            + source.deletingPathExtension().lastPathComponent + ".mp4"
    }

    /// 某个源文件对应的代理路径（与 `generate`/manifest 同一命名）。
    nonisolated static func proxyLocation(for source: URL) -> URL {
        proxyDirectoryURL.appendingPathComponent(proxyName(for: source))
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
