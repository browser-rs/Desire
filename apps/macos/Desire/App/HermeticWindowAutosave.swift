//
//  HermeticWindowAutosave.swift
//  Desire
//
//  封闭实例（--data-dir）掐断「窗口位置保存」——它是绕过 AppPrefs 隔离域、直写用户
//  真实偏好的最后一类写入。SwiftUI 的 Window 场景（"NSWindow Frame main-AppWindow-1"、
//  "settings-AppWindow-1"）落盘走 UserDefaults.standard：**实测它根本不给窗口挂
//  autosave 名，而是直接 `saveFrame(usingName:)`**（封闭实例日志：两次
//  "dropped saveFrame(usingName:) 'main-AppWindow-1'"，从未出现挂名）。面板自己挂的
//  frameAutosaveName（AgentFloatingPanel / WhiteboardPanel）同属这条旁路。
//
//  2026-11-30 的第一版靠 KVO 听 frameAutosaveName、变了再清——**从未生效**，两头都
// 不成立：Foundation 明写 "KVO autonotifying only supports -set<Key>: methods that
//  return void"，setFrameAutosaveName: 返回 Bool，观察者永不触发；而且写入走的不是
//  挂名那条路。2026-12-04 E71 那次运行把封闭实例居中的 900×632 写进了用户的主窗口
//  记忆（值留了快照才恢复得了）。
//
//  现在直接替换两个入口（NSWindow 本体 + 窗口自己的类，后者可能覆写了它们）：
//  挂名一律拒绝；显式存帧（saveFrame(usingName:)）一律丢弃；清名（空串）放行给原实现。
//  只在封闭模式安装，正常启动零影响。/state.startup.windowFrames 报告结果
//  （blocked / leaking:<名字>），套件据此断言；被拦下的名字在日志里。
//

import AppKit
import ObjectiveC
import os

enum HermeticWindowAutosave {
    private static var installed = false

    static var isInstalled: Bool { installed }

    /// 幂等；非封闭模式不装，返回 false。
    @discardableResult
    static func installIfNeeded() -> Bool {
        guard AppPrefs.isIsolated, !installed else { return installed }
        HermeticAutosaveHooks.captureOriginal()
        installed = HermeticAutosaveHooks.replaceOn(NSWindow.self)
        if installed {
            Log.app.info("hermetic: window frame autosave blocked at NSWindow (setFrameAutosaveName: / saveFrameUsingName:)")
        }
        return installed
    }

    /// 某个窗口的类若自己覆写了这两个方法，NSWindow 上的替换体拦不到——单独再替换一份
    /// （幂等）。跳过 KVO 生成的中间类（NSKVONotifying_…），改真正的类。
    static func neutralize(_ window: NSWindow) {
        guard installed else { return }
        _ = HermeticAutosaveHooks.replaceOn(HermeticAutosaveHooks.nonKVOClass(window))
    }

    /// /state.startup.windowFrames：还有窗口挂着自动保存名就是泄漏（名字直接报出来）。
    static func status() -> String {
        guard installed else { return "uninstalled" }
        let names = NSApp.windows.map(\.frameAutosaveName).filter { !$0.isEmpty }
        return names.isEmpty ? "blocked" : "leaking:" + names.sorted().joined(separator: ",")
    }
}

/// 替换体是 C 函数指针（IMP），不能捕获上下文——原实现与日志计数放这里（AppKit 的
/// 窗口方法只在主线程被调用，不另加锁）。
nonisolated private enum HermeticAutosaveHooks {
    private static let log = Logger(subsystem: "me.siwi.Desire", category: "launch")
    /// NSWindow 原始的 setFrameAutosaveName:（清名要走它）。
    nonisolated(unsafe) private static var originalSetName: (@convention(c) (NSWindow, Selector, NSString) -> Bool)?
    nonisolated(unsafe) private static var loggedNames: Set<String> = []
    nonisolated(unsafe) private static var droppedSaves = 0

    static func setFrameAutosaveName(_ window: NSWindow, _ selector: Selector, _ name: NSString) -> Bool {
        let requested = name as String
        guard requested.isEmpty else {
            if loggedNames.insert(requested).inserted {
                log.info("hermetic: blocked window frame autosave name '\(requested, privacy: .public)'")
            }
            // NO = 没挂上（与"名字已被别的窗口占用"同一个返回值，调用方本来就要处理）。
            return false
        }
        guard let original = originalSetName else { return false }
        return original(window, selector, name)
    }

    static func saveFrame(_ window: NSWindow, _ selector: Selector, _ name: NSString) {
        droppedSaves += 1
        // 只记前三条：SwiftUI 可能一次拖动存多帧。
        if droppedSaves <= 3 {
            log.info("hermetic: dropped saveFrame(usingName:) '\(name as String, privacy: .public)'")
        }
    }

    /// 必须在替换 NSWindow 之前取到原实现。
    static func captureOriginal() {
        guard originalSetName == nil,
              let method = class_getInstanceMethod(NSWindow.self, #selector(NSWindow.setFrameAutosaveName(_:)))
        else { return }
        originalSetName = unsafeBitCast(
            method_getImplementation(method),
            to: (@convention(c) (NSWindow, Selector, NSString) -> Bool).self)
    }

    static func nonKVOClass(_ object: AnyObject) -> AnyClass {
        var cls: AnyClass = object_getClass(object) ?? type(of: object)
        while NSStringFromClass(cls).hasPrefix("NSKVONotifying_"), let parent = class_getSuperclass(cls) {
            cls = parent
        }
        return cls
    }

    /// 类自己没实现（继承来的）→ 加一个覆盖，父类实现留给 super；自己实现了 → 换实现。
    static func replaceOn(_ cls: AnyClass) -> Bool {
        // 字面闭包才能转成 C 函数指针（裸的方法引用不行）。
        // 必须写全限定名：不带类型名的静态调用会被当成捕获了 self。
        let name: @convention(c) (NSWindow, Selector, NSString) -> Bool = { HermeticAutosaveHooks.setFrameAutosaveName($0, $1, $2) }
        let save: @convention(c) (NSWindow, Selector, NSString) -> Void = { HermeticAutosaveHooks.saveFrame($0, $1, $2) }
        guard let method = class_getInstanceMethod(cls, #selector(NSWindow.setFrameAutosaveName(_:))),
              let encoding = method_getTypeEncoding(method) else { return false }
        if !class_addMethod(cls, #selector(NSWindow.setFrameAutosaveName(_:)), unsafeBitCast(name, to: IMP.self), encoding) {
            method_setImplementation(method, unsafeBitCast(name, to: IMP.self))
        }
        if let method = class_getInstanceMethod(cls, #selector(NSWindow.saveFrame(usingName:))),
           let encoding = method_getTypeEncoding(method) {
            if !class_addMethod(cls, #selector(NSWindow.saveFrame(usingName:)), unsafeBitCast(save, to: IMP.self), encoding) {
                method_setImplementation(method, unsafeBitCast(save, to: IMP.self))
            }
        }
        return true
    }
}
