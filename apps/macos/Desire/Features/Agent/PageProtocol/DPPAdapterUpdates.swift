import Foundation

/// DPP 适配包更新检查（v0.9.3 可选轨道 ①）：按适配器记录的 `sourceURL` 重新下载，
/// 与本地包做**规范化比较**（忽略安装/核对时间与来源字段本身）。远程包没有
/// 版本号，所以比较的是协议体/hosts/pathPrefixes/notes/download 等实际内容；
/// 来源缺失或网络失败如实返回 failed，不猜"最新"。
@MainActor
enum DPPAdapterUpdateChecker {
    struct Result: Equatable {
        enum Status: String { case upToDate, updateAvailable, failed }
        var name: String
        var status: Status
        var message: String
        var remoteDigest: String? = nil
        var remoteVersion: Int? = nil
    }

    static func check(_ adapter: DPPAdapter) async -> Result {
        guard let raw = adapter.sourceURL?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty, let url = URL(string: raw),
              ["http", "https"].contains(url.scheme?.lowercased() ?? "") else {
            return Result(name: adapter.name, status: .failed,
                          message: String(localized: "No http(s) source URL was recorded for this adapter"))
        }
        do {
            var request = URLRequest(url: url)
            request.timeoutInterval = 15
            request.setValue("Desire DPP adapter update check", forHTTPHeaderField: "User-Agent")
            let (data, response) = try await URLSession.shared.data(for: request)
            let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard statusCode == 200 else {
                return Result(name: adapter.name, status: .failed,
                              message: String(localized: "Update check failed (HTTP \(statusCode))"))
            }
            let payload = DPPAdapterSigningCore.parseEnvelope(data)?.payload ?? data
            let remote = try JSONDecoder().decode(DPPAdapter.self, from: payload)
            guard !remote.name.isEmpty else {
                return Result(name: adapter.name, status: .failed,
                              message: String(localized: "Remote package has no name"))
            }
            // SHA-256（规范化后排序 JSON）：远端没有版本号也能判断内容是否变化。
            let remoteDigest = DPPAdapterUpdateCore.digest(remote)
            if DPPAdapterUpdateCore.hasUpdate(local: adapter, remote: remote) {
                return Result(name: adapter.name, status: .updateAvailable,
                              message: String(localized: "A newer package is available at the recorded source"),
                              remoteDigest: remoteDigest, remoteVersion: remote.version)
            }
            return Result(name: adapter.name, status: .upToDate,
                          message: String(localized: "Up to date"),
                          remoteDigest: remoteDigest, remoteVersion: remote.version)
        } catch {
            return Result(name: adapter.name, status: .failed,
                          message: String(localized: "Update check failed: \(error.localizedDescription)"))
        }
    }

    /// 当前安装的包（设置页/桥共用同一份判定）。
    static func checkAll() async -> [Result] {
        var results: [Result] = []
        for adapter in DPPAdapterStore.shared.adapters {
            results.append(await check(adapter))
        }
        return results
    }
}
