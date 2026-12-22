import Combine
import Foundation

/// DPP 适配包每日自动检查（v0.9.10 ③-1）。
///
/// 只检查用户已记录 `sourceURL` 的 https 适配包；`checkAll` 的失败/无源结果
/// 不参与（避免启动时一串无意义失败）。发现更新只发 routine 通知并标记，不下载、
/// 不安装、不改包；安装仍走设置页/桥的显式动作。
@MainActor
final class DPPAdapterUpdateMonitor: ObservableObject {
    static let shared = DPPAdapterUpdateMonitor()
    static let enabledKey = "dpp.autoUpdateCheck"
    static let lastCheckKey = "dpp.lastAutoUpdateCheck"
    static let notifiedKey = "dpp.lastNotifiedUpdateDay"

    @Published private(set) var enabled: Bool
    @Published private(set) var lastCheck: Date?
    @Published private(set) var checking = false
    @Published private(set) var reports: [String: DPPAdapterUpdateChecker.Result] = [:]

    private var loop: Task<Void, Never>?
    private var notifiedDays: [String: String] = [:]

    private init() {
        enabled = AppPrefs.defaults.bool(forKey: Self.enabledKey)
        let stamp = AppPrefs.defaults.double(forKey: Self.lastCheckKey)
        lastCheck = stamp > 0 ? Date(timeIntervalSince1970: stamp) : nil
        if let data = AppPrefs.defaults.data(forKey: Self.notifiedKey),
           let decoded = try? JSONDecoder().decode([String: String].self, from: data) {
            notifiedDays = decoded
        }
    }

    func startIfNeeded() {
        guard enabled else { return }
        startLoop()
        if DPPUpdateScheduleCore.due(lastCheck: lastCheck) {
            Task { await checkNow() }
        }
    }

    func setEnabled(_ value: Bool) {
        guard value != enabled else { return }
        enabled = value
        AppPrefs.defaults.set(value, forKey: Self.enabledKey)
        if value {
            startIfNeeded()
        } else {
            loop?.cancel()
            loop = nil
        }
    }

    /// 手动/每日检查；不自动安装。可重复调用，进行中直接返回。
    func checkNow() async {
        guard !checking else { return }
        checking = true
        defer { checking = false }
        let adapters = DPPAdapterStore.shared.adapters.filter { adapter in
            guard let raw = adapter.sourceURL?.trimmingCharacters(in: .whitespacesAndNewlines),
                  let url = URL(string: raw) else { return false }
            return url.scheme?.lowercased() == "https"
        }
        var next: [String: DPPAdapterUpdateChecker.Result] = [:]
        for adapter in adapters {
            next[adapter.name] = await DPPAdapterUpdateChecker.check(adapter)
        }
        reports = next
        lastCheck = Date()
        AppPrefs.defaults.set(lastCheck!.timeIntervalSince1970, forKey: Self.lastCheckKey)
        notifyUpdates(next, adapters: adapters)
    }

    func payload() -> [String: Any] {
        let formatter = ISO8601DateFormatter()
        return [
            "enabled": enabled,
            "checking": checking,
            "lastCheck": lastCheck.map { formatter.string(from: $0) } ?? NSNull(),
            "reports": reports.values.sorted { $0.name < $1.name }.map { result in
                var row: [String: Any] = ["name": result.name, "status": result.status.rawValue,
                                          "message": result.message]
                if let digest = result.remoteDigest {
                    row["remoteDigestPrefix"] = String(digest.prefix(12))
                    row["ignored"] = DPPAdapterUpdatePrefsCore.shouldIgnore(
                        DPPAdapterUpdatePrefsStore.shared.prefs,
                        name: result.name, remoteDigest: digest)
                } else {
                    row["ignored"] = false
                }
                if let version = result.remoteVersion { row["remoteVersion"] = version }
                return row
            },
        ]
    }

    private func startLoop() {
        guard loop == nil else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3600))
                guard let self, !Task.isCancelled, self.enabled,
                      DPPUpdateScheduleCore.due(lastCheck: self.lastCheck) else { continue }
                await self.checkNow()
            }
        }
    }

    private func notifyUpdates(_ results: [String: DPPAdapterUpdateChecker.Result],
                               adapters: [DPPAdapter]) {
        let sources = Dictionary(uniqueKeysWithValues:
            adapters.map { ($0.name, $0.sourceURL ?? "") })
        let day = DPPUpdateScheduleCore.dayKey()
        for result in results.values where result.status == .updateAvailable {
            if DPPAdapterUpdatePrefsCore.shouldIgnore(DPPAdapterUpdatePrefsStore.shared.prefs,
                                                       name: result.name,
                                                       remoteDigest: result.remoteDigest) { continue }
            let key = DPPUpdateScheduleCore.notificationKey(
                name: result.name, sourceURL: sources[result.name] ?? "")
            if !DPPUpdateScheduleCore.shouldNotify(notified: notifiedDays,
                                                   key: key, day: day) { continue }
            notifiedDays[key] = day
            // 自动化实例只记录不弹系统通知（与站点通知同口径，避免 TCC 弹窗
            // 打断无人值守测试）；真实用户仍走 ProactiveNotificationStore。
            if !CommandLine.arguments.contains("--automation") {
                ProactiveNotificationStore.shared.deliver(
                    title: String(localized: "DPP adapter update"),
                    body: String(format: String(localized: "%@: a newer package is available at its source."),
                                 result.name),
                    tier: .routine)
            }
        }
        if let data = try? JSONEncoder().encode(notifiedDays) {
            AppPrefs.defaults.set(data, forKey: Self.notifiedKey)
        }
    }

}
