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

    /// `/state.focus`：是否正持有、从谁那里借的、借过几次、上一次多久（毫秒）。
    static var status: [String: Any] {
        [
            "held": borrowedAt != nil,
            "since": borrowedAt.map { $0.timeIntervalSince1970 } as Any? ?? NSNull(),
            "from": lastForeignBundleID ?? "",
            "loans": loanCount,
            "lastLoanMs": lastLoanMilliseconds as Any? ?? NSNull(),
        ]
    }
}
