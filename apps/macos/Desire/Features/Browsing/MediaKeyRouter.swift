//
//  MediaKeyRouter.swift
//  Desire
//
//  媒体键（v0.8.91 件 6）：Desire 在前台时，播放/暂停键转发给最近一个出声标签——
//  有在出声的 → 暂停它；没有 → 恢复上次由这里暂停的那个。两边都没有就不拦，
//  交给系统（比如控制音乐 App）。上一首/下一首不拦：网页没有统一的"曲目"概念。
//  事件来自本应用的本地事件监视器（系统定义事件，subtype 8 = 辅助控制键）。
//

import AppKit
import Foundation
import WebKit

extension Tab {

    /// 暂停页面里在播的媒体。出声状态（`isPlayingAudio`）来自页面脚本上报，
    /// **后台标签的消息不上报**——它被暂停后"出声"标记会一直停在旧值，把菜单和
    /// 媒体键带偏（v0.8.91 件 6 的 E2E 抓到）。所以凡是宿主自己发起的暂停/恢复，
    /// 原生侧按脚本结果同步改写这个标记；页面里自然发生的变化（播完）仍是旧行为。
    func pausePlayingMedia() {
        browser.webView.evaluateJavaScript(AudioTabCenterCore.pauseScript) { [weak self] result, _ in
            if let count = result as? Int, count > 0 {
                self?.browser.isPlayingAudio = false
            }
        }
    }

    /// 播放/暂停切换（媒体键）；按脚本结果同步出声标记。
    func togglePlayingMedia() {
        browser.webView.evaluateJavaScript(AudioTabCenterCore.toggleScript) { [weak self] result, _ in
            guard let self else { return }
            switch result as? String {
            case "paused": self.browser.isPlayingAudio = false
            case "played": self.browser.isPlayingAudio = true
            default: break
            }
        }
    }
}

@MainActor
enum MediaKeyRouter {

    private static var monitor: Any?

    /// 上次由播放/暂停暂停的标签——再按一次要在**它**身上恢复。
    private static var lastPausedTabID: UUID?

    static func install() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .systemDefined) { event in
            MediaKeyRouter.handle(event) ? nil : event
        }
    }

    /// 返回 true = 本应用消费了这次事件（不再交给系统/别的应用）。
    @discardableResult
    static func handle(_ event: NSEvent) -> Bool {
        guard event.type == .systemDefined,
              AudioTabCenterCore.mediaKey(data1: event.data1, subtype: Int(event.subtype.rawValue)) == .playPause
        else { return false }
        return togglePlayPause()
    }

    /// 返回 true = 有出声标签可暂停，或上次暂停的标签可恢复。
    @discardableResult
    static func togglePlayPause() -> Bool {
        guard let manager = TabSessionCoordinator.shared.activeTabManager else { return false }
        let tabs = manager.tabs
        let rows = tabs.map {
            AudioTabCenterCore.Row(id: $0.id.uuidString, title: "", lastAccessed: $0.lastAccessed,
                                   isPlaying: $0.isPlayingAudio, isMuted: $0.audioMuted)
        }
        if let target = AudioTabCenterCore.mediaTarget(rows),
           let tab = tabs.first(where: { $0.id.uuidString == target.id }) {
            lastPausedTabID = tab.id
            tab.togglePlayingMedia()
            return true
        }
        if let id = lastPausedTabID, let tab = tabs.first(where: { $0.id == id }), !tab.isSuspended {
            tab.togglePlayingMedia()
            return true
        }
        return false
    }

    /// 桥/E2E：按同一判定合成一次媒体键事件（走 `handle`，与监视器同一条路径）。
    static func synthesizedPlayPause() -> NSEvent? {
        NSEvent.otherEvent(with: .systemDefined, location: .zero,
                           modifierFlags: NSEvent.ModifierFlags(rawValue: 0xA00),
                           timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0,
                           context: nil, subtype: 8,
                           data1: 0xA << 8 | 16 << 16, data2: -1)
    }
}
