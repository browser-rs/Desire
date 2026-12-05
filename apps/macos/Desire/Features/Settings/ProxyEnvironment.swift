import Foundation

/// 代理设置的读取/落盘与 URLSession 入口（v0.8.95 件 9）。
///
/// **应用内所有 URLSession 请求统一走 `ProxyEnvironment.session`**（此前是
/// `ProxyEnvironment.session`）：代理设置变化时丢弃缓存，下一次请求用新配置。
/// 两处刻意直连保持不动：局域网远程控制（`RemoteControlStore`）与媒体导出
/// （`MediaExporter` 的旁路配置）——它们连的是本机/局域网目标。
nonisolated enum ProxyEnvironment {
    static let defaultsKey = "proxy.settings"

    static var current: ProxySettings {
        guard let raw = AppPrefs.defaults.string(forKey: defaultsKey),
              let data = raw.data(using: .utf8),
              let settings = try? JSONDecoder().decode(ProxySettings.self, from: data) else {
            return ProxySettings()
        }
        return settings
    }

    static func save(_ settings: ProxySettings) {
        let data = (try? JSONEncoder().encode(settings)) ?? Data()
        AppPrefs.defaults.set(String(data: data, encoding: .utf8) ?? "", forKey: defaultsKey)
        sessionLock.lock()
        cachedSession = nil
        sessionLock.unlock()
        Task { @MainActor in ProxyWebStores.applyAll() }
    }

    /// 给显式创建的 `URLSessionConfiguration` 套代理（更新检查、媒体导出等）。
    static func apply(to config: URLSessionConfiguration) {
        let settings = current
        config.connectionProxyDictionary = settings.isValid
            ? settings.sessionProxyDictionary : nil
    }

    nonisolated(unsafe) private static var cachedSession: URLSession?
    private static let sessionLock = NSLock()

    /// 应用侧网络入口（替换 `ProxyEnvironment.session`）。
    static var session: URLSession {
        sessionLock.lock()
        defer { sessionLock.unlock() }
        if let cachedSession { return cachedSession }
        let config = URLSessionConfiguration.default
        apply(to: config)
        let session = URLSession(configuration: config)
        cachedSession = session
        return session
    }

    /// ffmpeg 子进程的环境变量（没有代理时返回空，调用方不要覆盖继承环境）。
    static func ffmpegEnvironment() -> [String: String] {
        current.ffmpegEnvironment
    }
}
