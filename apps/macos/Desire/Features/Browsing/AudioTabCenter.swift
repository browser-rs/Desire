//
//  AudioTabCenter.swift
//  Desire
//
//  出声标签中心（v0.8.91 件 6）：跟着一个 TabManager，把它里面**正在出声**的标签
//  维护成一张按最近访问排序的表——工具栏的扬声器菜单按它出现/消失，媒体键按它选目标。
//  出声状态在各个标签的 BrowserState 上（嵌套对象不会自动转发），所以这里逐个订阅。
//

import Combine
import Foundation

@MainActor
final class AudioTabCenter: ObservableObject {

    /// 在出声的标签，最近访问的在前。
    @Published private(set) var audible: [Tab] = []

    private unowned let tabManager: TabManager
    private var playingSubscriptions: [UUID: AnyCancellable] = [:]
    private var tabsSubscription: AnyCancellable?

    init(tabManager: TabManager) {
        self.tabManager = tabManager
        // 跳一拍再重绑：`tabs` 的发布可能发生在视图更新事务里（关标签的按钮回调），
        // 同步在这里再发 `audible` 就是"更新中发布变更"。
        tabsSubscription = tabManager.$tabs
            .sink { [weak self] _ in
                DispatchQueue.main.async { self?.rebind() }
            }
        rebind()
    }

    private func rebind() {
        let tabs = tabManager.tabs
        let alive = Set(tabs.map(\.id))
        playingSubscriptions = playingSubscriptions.filter { alive.contains($0.key) }
        for tab in tabs where playingSubscriptions[tab.id] == nil {
            playingSubscriptions[tab.id] = tab.browser.$isPlayingAudio
                .sink { [weak self] _ in
                    DispatchQueue.main.async { self?.refresh() }
                }
        }
        refresh()
    }

    private func refresh() {
        let tabs = tabManager.tabs
        let rows = tabs.map {
            AudioTabCenterCore.Row(id: $0.id.uuidString, title: $0.displayTitle,
                                   lastAccessed: $0.lastAccessed, isPlaying: $0.isPlayingAudio,
                                   isMuted: $0.audioMuted)
        }
        let order = AudioTabCenterCore.audible(rows).map(\.id)
        audible = order.compactMap { id in tabs.first { $0.id.uuidString == id } }
    }
}
