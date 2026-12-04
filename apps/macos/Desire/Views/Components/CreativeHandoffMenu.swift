//
//  CreativeHandoffMenu.swift
//  Desire
//
//  统一"去向"菜单（v0.8.91 件 10）：条目来自 `CreativeHandoff.menu(for:)`，宿主只给
//  素材类型与执行闭包（Props in, Callbacks out——不持有任何 store）。
//  AppKit 菜单（贴图右键、图片右键是 NSMenu）用 `CreativeHandoffMenuItems` 填同样的条目。
//

import SwiftUI

struct CreativeHandoffMenu: View {
    let source: CreativeHandoff.Source
    var hasRemoteURL = false
    /// 宿主已经做成一级按钮的去向（截图工具条的"贴到屏幕"）——不在菜单里重复。
    var excluding: Set<CreativeHandoff.Destination> = []
    let perform: (CreativeHandoff.Destination) -> Void

    private var destinations: [CreativeHandoff.Destination] {
        CreativeHandoff.menu(for: source, hasRemoteURL: hasRemoteURL, excluding: excluding)
    }

    var body: some View {
        Menu {
            ForEach(destinations) { destination in
                Button(CreativeHandoff.title(for: destination)) { perform(destination) }
            }
        } label: {
            Image(systemName: "arrow.turn.down.right")
                .font(.system(size: 13))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Send To…")
        .disabled(destinations.isEmpty)
    }
}

#Preview {
    CreativeHandoffMenu(source: .screenshot, excluding: [.pin]) { _ in }
        .padding(20)
}
