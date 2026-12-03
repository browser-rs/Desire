//
//  PinnedImagePanel.swift
//  Desire
//
//  贴图的面板（v0.8.91 件 2）：**非激活**——不当 key window、不当 main window，
//  所以点、拖、滚轮贴图都不会把 Desire 带到前台（正在别的应用里打字不会被抢焦点）。
//  框架层面：`NSWindowStyleMaskNonactivatingPanel` 让面板收鼠标事件而不激活应用。
//

import AppKit

final class PinnedImagePanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
