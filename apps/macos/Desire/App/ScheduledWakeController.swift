import AppKit
import Combine
import Foundation
import os

/// 定时唤醒控制器（v0.9.9 ④-1）。
///
/// 把「下一次有任务/页面监视到期」写成用户级 LaunchAgent；到点由 launchd
/// 执行 `/usr/bin/open -gj -a Desire --args --background --wake-due`，应用
/// 隐藏启动后跑 due 任务。**不是独立后台进程**：任务仍在 Desire 进程里跑。
/// 睡眠/关机期间不保证执行；失败保留应用内调度与启动补跑。
@MainActor
final class ScheduledWakeController: ObservableObject {
    static let shared = ScheduledWakeController()

    @Published private(set) var enabled: Bool
    @Published private(set) var eligible = false
    @Published private(set) var nextFire: Date?
    @Published private(set) var lastWakeAt: Date?
    @Published private(set) var lastWakeReason: String?
    @Published private(set) var lastError: String?
    @Published private(set) var agentLoaded = false

    private let enabledKey = "app.wakeAgentEnabled"
    private var observation: AnyCancellable?
    private var refreshing = false
    private var wakeRequestTimer: Timer?

    private init() {
        enabled = AppPrefs.defaults.object(forKey: enabledKey) as? Bool ?? false
        // 任务/监视变更后重算（不依赖 UI 手动刷新）。
        observation = Publishers.Merge(
            AgentScheduler.shared.$tasks.map { _ in () }.eraseToAnyPublisher(),
            PageWatchStore.shared.$watches.map { _ in () }.eraseToAnyPublisher()
        )
        .debounce(for: .milliseconds(400), scheduler: RunLoop.main)
        .sink { [weak self] _ in self?.refresh() }
    }

    var plistURL: URL {
        let root: URL
        if StorageRoot.isOverridden {
            root = StorageRoot.directory.appendingPathComponent("LaunchAgents", isDirectory: true)
        } else {
            root = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/LaunchAgents", isDirectory: true)
        }
        return root.appendingPathComponent("\(WakeScheduleCore.label).plist")
    }

    var wakeRequestURL: URL {
        StorageRoot.directory.appendingPathComponent("wake-request")
    }

    /// 启动后调用一次（等任务/监视已加载）。
    func applicationDidLaunch() {
        refresh()
        if CommandLine.arguments.contains("--wake-due") {
            // launchd 已经通过 `--wake-due` 把 due 跑起来：消费掉请求文件，
            // 避免前台轮询再跑一遍。
            try? FileManager.default.removeItem(at: wakeRequestURL)
            return
        }
        // N4：已有实例（没有 `--wake-due` 参数）轮询 launchd 落下的请求文件。
        wakeRequestTimer?.invalidate()
        wakeRequestTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.consumeWakeRequestIfNeeded()
            }
        }
    }

    /// 只消费一次；删除成功的那一方负责跑 due（两个实例同时看到也不会双跑）。
    func consumeWakeRequestIfNeeded() {
        guard FileManager.default.fileExists(atPath: wakeRequestURL.path) else { return }
        do {
            try FileManager.default.removeItem(at: wakeRequestURL)
        } catch {
            return
        }
        runDueNow(reason: "wake-request")
    }

    func setEnabled(_ value: Bool) {
        enabled = value
        AppPrefs.defaults.set(value, forKey: enabledKey)
        refresh()
    }

    /// 重算下一次唤醒并写入/清理 LaunchAgent。任何失败只记录，不阻塞应用。
    func refresh() {
        guard !refreshing else { return }
        refreshing = true
        defer { refreshing = false }

        eligible = WakeScheduleCore.isEligibleBundlePath(Bundle.main.bundlePath)
        let tasks = AgentScheduler.shared.tasks.map { task in
            WakeScheduleCore.TaskSpec(
                rule: Self.rule(for: task.recurrence),
                createdAt: task.createdAt,
                lastFiredAt: task.lastFiredAt,
                enabled: task.isEnabled)
        }
        let watches = PageWatchStore.shared.watches.map { watch in
            WakeScheduleCore.WatchSpec(
                createdAt: watch.createdAt,
                lastCheckedAt: watch.lastCheckedAt,
                intervalMinutes: watch.intervalMinutes,
                enabled: watch.isEnabled)
        }
        let next = WakeScheduleCore.nextFire(
            tasks: tasks, watches: watches,
            resumeAt: ResidentJobStore.shared.nextResumeFire(), now: Date())
            .map { WakeScheduleCore.nextMinute(after: $0) }
        nextFire = next

        guard enabled, eligible, let next else {
            removeAgent()
            return
        }
        guard let data = WakeScheduleCore.plist(bundlePath: Bundle.main.bundlePath,
                                                fireAt: next,
                                                requestPath: wakeRequestURL.path) else {
            lastError = "Couldn't build the wake schedule."
            return
        }
        do {
            try FileManager.default.createDirectory(
                at: plistURL.deletingLastPathComponent(),
                withIntermediateDirectories: true)
            try data.write(to: plistURL, options: .atomic)
        } catch {
            lastError = "Couldn't write the wake schedule: \(error.localizedDescription)"
            Log.app.error("wake schedule write failed: \(error.localizedDescription, privacy: .public)")
            return
        }
        lastError = nil
        Log.app.info("wake scheduled for \(next.formatted(date: .abbreviated, time: .shortened), privacy: .public)")
        reloadAgent()
    }

    /// 跑 due 任务（`--wake-due` 启动分支、wake-request 与桥模拟共用）。
    func runDueNow(reason: String = "manual") {
        lastWakeAt = Date()
        lastWakeReason = reason
        AgentScheduler.shared.evaluate()
        PageWatchStore.shared.checkDueNow()
        Task { @MainActor in
            await ResidentJobCoordinator.shared.resumePending()
            refresh()
            guard CommandLine.arguments.contains("--exit-after-tasks") else { return }
            // N4：wake 启动的隐藏实例在队列空、无用户窗口时退出；用户一旦
            // 打开窗口或后台作业仍在跑就保留。
            for _ in 0..<3600 {
                try? await Task.sleep(for: .seconds(2))
                let visibleWindow = NSApp.windows.contains {
                    $0.isVisible && $0.styleMask.contains(.titled)
                }
                if visibleWindow { return }
                if !BackgroundAgentRunner.shared.isBusy,
                   !ResidentJobCoordinator.shared.isWorking {
                    AppDelegate.requestTerminate()
                    return
                }
            }
        }
    }

    func bridgeState() -> [String: Any] {
        [
            "enabled": enabled,
            "eligible": eligible,
            "nextFire": nextFire.map { $0.timeIntervalSince1970 } ?? NSNull(),
            "lastWakeAt": lastWakeAt.map { $0.timeIntervalSince1970 } ?? NSNull(),
            "lastWakeReason": lastWakeReason ?? "",
            "exitAfterTasks": CommandLine.arguments.contains("--exit-after-tasks"),
            "pendingWakeRequest": FileManager.default.fileExists(atPath: wakeRequestURL.path),
            "lastError": lastError ?? "",
            "agentLoaded": agentLoaded,
            "plistPath": plistURL.path,
            "bundlePath": Bundle.main.bundlePath,
        ]
    }

    // MARK: - launchctl

    private func reloadAgent() {
        // 测试/开发/封闭实例只生成 plist 文件（放在 dataDir），不碰系统
        // LaunchAgents/launchctl，避免污染用户环境。
        guard eligible, !StorageRoot.isOverridden,
              !CommandLine.arguments.contains("--automation") else {
            agentLoaded = false
            return
        }
        let uid = getuid()
        _ = runLaunchctl(["bootout", "gui/\(uid)/\(WakeScheduleCore.label)"])
        let result = runLaunchctl(["bootstrap", "gui/\(uid)", plistURL.path])
        agentLoaded = result == 0
        if !agentLoaded {
            lastError = "launchctl bootstrap failed (exit \(result)); in-app scheduling stays active."
            Log.app.error("wake launchctl bootstrap failed: \(result)")
        }
    }

    private func removeAgent() {
        agentLoaded = false
        try? FileManager.default.removeItem(at: plistURL)
        guard eligible, !StorageRoot.isOverridden,
              !CommandLine.arguments.contains("--automation") else { return }
        let uid = getuid()
        _ = runLaunchctl(["bootout", "gui/\(uid)/\(WakeScheduleCore.label)"])
    }

    private func runLaunchctl(_ args: [String]) -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = args
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus
        } catch {
            return -1
        }
    }

    private static func rule(for recurrence: AgentScheduler.ScheduledTask.Recurrence) -> ScheduleDue.Rule {
        switch recurrence {
        case .everyMinutes(let minutes): .everyMinutes(minutes)
        case .daily(let hour, let minute): .daily(hour: hour, minute: minute)
        case .weekly(let weekday, let hour, let minute):
            .weekly(weekday: weekday, hour: hour, minute: minute)
        case .monthly(let day, let hour, let minute):
            .monthly(day: day, hour: hour, minute: minute)
        case .once(let at):
            .once(at: at)
        }
    }
}
