//
//  CreativeHandoffMenuItems.swift
//  Desire
//
//  素材互通去向条目的 AppKit 版（v0.8.91 件 10）：给 NSMenu 追加与 SwiftUI
//  `CreativeHandoffMenu` 同一份条目（贴图右键用）。
//

import AppKit

@MainActor
enum CreativeHandoffMenuItems {
    /// 追加去向条目；`handler` 在主线程收到被点中的去向。没有可用去向时什么都不加。
    static func append(to menu: NSMenu, source: CreativeHandoff.Source, hasRemoteURL: Bool = false,
                       excluding: Set<CreativeHandoff.Destination> = [],
                       handler: @escaping (CreativeHandoff.Destination) -> Void) {
        for destination in CreativeHandoff.menu(for: source, hasRemoteURL: hasRemoteURL, excluding: excluding) {
            let item = NSMenuItem(title: CreativeHandoff.title(for: destination),
                                  action: #selector(Target.run(_:)), keyEquivalent: "")
            item.target = Target.shared
            item.representedObject = { handler(destination) }
            item.isEnabled = true
            menu.addItem(item)
        }
    }

    /// NSMenuItem action 蹩脚桥：representedObject 挂闭包，单 target 统一执行。
    final class Target: NSObject {
        static let shared = Target()
        @objc func run(_ sender: NSMenuItem) {
            (sender.representedObject as? (() -> Void))?()
        }
    }
}
