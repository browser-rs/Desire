import AppKit
import Foundation
import os

/// 前台的借用与归还（v0.8.92 件 7）。测试实例默认在后台跑，只有真需要前台的步骤才借
/// （新窗口要成为 key 窗口、屏上像素）；用完归还，用户回到自己原来的应用。
///
/// "还给谁"有两处来源：借用那一刻直接读当前前台应用（桥启动时用户的应用往往已经在最前，
/// 之后不会再有"别的应用被激活"的通知——只靠观察者会一直空着，首跑抓到）；以及之后
/// 应用自己的二十多处 `NSApp.activate`（开面板、弹窗口），它们不经过借用，靠观察者持续
/// 记住**上一个不是自己的前台应用**。观察者只在 `--automation` 启动时装
/// （`AutomationServer.start`），正常使用零行为变化。
///
/// 后台启动的实例还有一条硬规矩（v0.9.21）：**不借用就拿不住前台**——成了活动应用而没有
/// 借用，立刻还回去（`startGuardingForeground`）。
@MainActor
enum FocusLoan {
    /// 上一个不是自己的前台应用：存 **PID** 而不是对象（v0.9.19 F2）——
    /// 通知/定时器回调要跨 actor 传递，NSRunningApplication 不是 Sendable；
    /// 用 PID 现取也顺带避免长期持有已退出的对象。包名单独缓存供状态查询。
    private static var lastForeignPID: pid_t?
    private static var lastForeignBundleID: String?
    private static var lastForeignApp: NSRunningApplication? {
        lastForeignPID.flatMap(NSRunningApplication.init(processIdentifier:))
    }
    private static var borrowedAt: Date?
    private static var loanCount = 0
    private(set) static var lastLoanMilliseconds: Int?
    private static var observer: (any NSObjectProtocol)?
    private static var sampler: Timer?
    // 没借却被激活的记录（"/state.focus" 报出来，检查据此自证没占住用户的前台）。
    private static let foregroundAllowed = CommandLine.arguments.contains("--foreground-allowed")
    private static var strayObserver: (any NSObjectProtocol)?
    /// 后台"我是不是最前"的探针（v0.9.22 ⑧-5）：主线程通知要等 AppKit 收完事件，
    /// 实测占住 50–135ms；后台 20ms 轮询能把探测提前，归还动作仍跳主线程。
    private static var strayTimer: DispatchSourceTimer?
    private static var strayCount = 0
    private static var strayUnreturned = 0
    private static var strayMillisecondsMax = 0
    private static var returningStray = false

    /// 记住"上一个不是自己的前台应用"，两条路并用：别的应用被激活的通知（即时），以及
    /// 每 2 秒采样一次当前前台（启动时已经在最前的那个应用不会再发通知；启动器
    /// `--activate` 把实例拉到前台也不经过借用）。只在自动化模式下调用。
    static func startObserving() {
        guard observer == nil else { return }
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { note in
            // v0.9.19 F2：通知/Timer 回调一律用 Task 跳主 actor——`assumeIsolated`
            // 在非隔离线程/特殊执行器上是代码库认定的崩溃形态（12-11 有崩溃报告）。
            // 只让 PID/包名这类 Sendable 值跨过去（Notification 与
            // NSRunningApplication 都不是 Sendable）。
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let pid = app?.processIdentifier
            let bundleID = app?.bundleIdentifier
            Task { @MainActor in
                if let pid { remember(pid: pid, bundleID: bundleID) }
            }
        }
        let timer = Timer(timeInterval: 2, repeats: true) { _ in
            Task { @MainActor in noteFrontmost() }
        }
        RunLoop.main.add(timer, forMode: .common)
        sampler = timer
        // 先立刻采一次：启动器 `--activate` 会在桥起来后马上把实例拉到前台，等第一个
        // tick 就只看得到自己了。
        noteFrontmost()
        startGuardingForeground()
    }

    /// 后台启动的实例不借用就拿不住前台。2026-12-13 实测：经无障碍按下按钮、弹出对话框 /
    /// 查找条时，AppKit 会**偶发**地从实例进程自己发激活请求（WindowServer 日志里
    /// `SetFrontProcessWithInfo` 来自实例的连接，应用代码没有一处调 activate）；用户点了弹在
    /// 屏幕上的实例窗口也算。两种都不是借用——成了活动应用就立刻还给上一个外部前台应用，
    /// 并记下这次占住了多久。启动器 `--activate` 会带 `--foreground-allowed`（那些检查本来就
    /// 要前台），那种实例不装。
    private static func startGuardingForeground() {
        guard !foregroundAllowed, strayObserver == nil, strayTimer == nil else { return }
        // 兜底：主线程通知（AppKit 收完事件后到）。
        strayObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { _ in
            Task { @MainActor in await returnStrayForeground() }
        }
        // 主探针：后台轮询前台 PID，抢在通知之前发现"自己成了最前"。
        let timer = DispatchSource.makeTimerSource(
            queue: DispatchQueue(label: "me.siwi.Desire.foreground-stray"))
        timer.schedule(deadline: .now() + .milliseconds(20),
                       repeating: .milliseconds(20), leeway: .milliseconds(5))
        var wasSelf = false
        timer.setEventHandler {
            // NSWorkspace.shared 的 frontmostApplication 是文档化的线程安全读法。
            let isSelf = NSWorkspace.shared.frontmostApplication?.processIdentifier
                == ProcessInfo.processInfo.processIdentifier
            guard isSelf != wasSelf else { return }
            wasSelf = isSelf
            if isSelf {
                Task { @MainActor in await returnStrayForeground() }
            }
        }
        timer.resume()
        strayTimer = timer
    }

    private static func returnStrayForeground() async {
        guard borrowedAt == nil, NSApp.isActive, !returningStray else { return }
        returningStray = true
        defer { returningStray = false }
        strayCount += 1
        let start = Date()
        let target = lastForeignApp
        let usable = target.map { !$0.isTerminated } ?? false
        // 激活是异步的，而"别的应用正接收输入时 activate 会被系统忽略"：隔 50ms 重试，最多 2 秒。
        var attempts = 0
        while NSApp.isActive, usable, attempts < 40 {
            target?.activate()
            attempts += 1
            try? await Task.sleep(for: .milliseconds(50))
        }
        let elapsed = Int(Date().timeIntervalSince(start) * 1000)
        strayMillisecondsMax = max(strayMillisecondsMax, elapsed)
        let returned = !NSApp.isActive
        if !returned { strayUnreturned += 1 }
        Log.focus.info("stray foreground \(returned ? "returned" : "unreturned", privacy: .public) after \(elapsed) ms; target: \(target?.bundleIdentifier ?? "none", privacy: .public)")
    }

    private static func noteFrontmost() {
        if let app = NSWorkspace.shared.frontmostApplication {
            remember(pid: app.processIdentifier, bundleID: app.bundleIdentifier)
        }
    }

    private static func remember(pid: pid_t, bundleID: String?) {
        guard pid != ProcessInfo.processInfo.processIdentifier else { return }
        lastForeignPID = pid
        if let bundleID, !bundleID.isEmpty { lastForeignBundleID = bundleID }
    }

    /// 桥 `POST /app/focus`：`borrow` 激活自己并开始计时（嵌套借用不重置起点）；
    /// `release` 归还给上一个外部前台应用，并记下这次借了多久。未知动作报错。
    static func handle(_ action: String) -> [String: Any] {
        switch action {
        case "borrow": borrow()
        case "release": release()
        default: ["ok": false, "error": "action must be borrow | release"]
        }
    }

    private static func borrow() -> [String: Any] {
        noteFrontmost()
        if borrowedAt == nil {
            borrowedAt = Date()
            loanCount += 1
            let from = lastForeignBundleID ?? "none"
            Log.focus.info("focus borrowed (loan #\(self.loanCount)); previously frontmost: \(from, privacy: .public)")
        }
        NSApp.activate(ignoringOtherApps: true)
        return ["ok": true, "action": "borrow", "held": true, "isActive": NSApp.isActive,
                "from": lastForeignBundleID ?? ""]
    }

    private static func release() -> [String: Any] {
        guard let since = borrowedAt else {
            // 没借就不还：别把用户从自己正在用的应用上拽走。
            return ["ok": true, "action": "release", "held": false, "returnedTo": "", "loanMs": NSNull()]
        }
        borrowedAt = nil
        let elapsed = Int(Date().timeIntervalSince(since) * 1000)
        lastLoanMilliseconds = elapsed
        let target = lastForeignApp
        let returned = target?.bundleIdentifier ?? "nobody"
        if let target, !target.isTerminated { target.activate() }
        Log.focus.info("focus returned after \(elapsed) ms to \(returned, privacy: .public)")
        return ["ok": true, "action": "release", "held": false, "returnedTo": returned, "loanMs": elapsed]
    }

    /// `/state.focus`：是否正持有、从谁那里借的、借过几次、上一次多久（毫秒）；以及没借却被
    /// 激活的次数 / 其中没还回去的次数 / 最长一次占了多久（毫秒）。
    static var status: [String: Any] {
        [
            "held": borrowedAt != nil,
            "since": borrowedAt.map { $0.timeIntervalSince1970 } as Any? ?? NSNull(),
            "from": lastForeignBundleID ?? "",
            "loans": loanCount,
            "lastLoanMs": lastLoanMilliseconds as Any? ?? NSNull(),
            "foregroundAllowed": foregroundAllowed,
            "strayActivations": strayCount,
            "strayUnreturned": strayUnreturned,
            "maxStrayMs": strayMillisecondsMax,
        ]
    }
}
