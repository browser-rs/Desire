import AppKit
import Foundation

/// 扩展 manifest `commands` 的应用内快捷键分发（v0.9.17 ①-2）。
///
/// 只在 Desire 是活动应用时匹配；不注册系统级 global hotkey（manifest 的
/// `global:true` 只展示为“仅应用内”）。键事件先于页面/输入框处理，命中即消费；
/// 未命中的事件原样放行。
@MainActor
final class ExtensionCommandCenter {
    static let shared = ExtensionCommandCenter()

    private var monitor: Any?

    private init() {}

    func install() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, NSApp.isActive, !event.isARepeat else { return event }
            return self.handle(event) ? nil : event
        }
    }

    private func handle(_ event: NSEvent) -> Bool {
        guard let canonical = Self.canonical(event),
              let app = AppState.live else { return false }
        for plugin in app.pluginStore.plugins where plugin.isEnabled {
            for command in plugin.commands ?? [] where command.key == canonical {
                PluginBackgroundRuntime.shared.dispatchCommand(
                    pluginID: plugin.id, name: command.name)
                return true
            }
        }
        return false
    }

    static func canonical(_ event: NSEvent) -> String? {
        var modifiers = Set<String>()
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags.contains(.command) { modifiers.insert("cmd") }
        if flags.contains(.control) { modifiers.insert("ctrl") }
        if flags.contains(.option) { modifiers.insert("opt") }
        if flags.contains(.shift) { modifiers.insert("shift") }
        guard let characters = event.charactersIgnoringModifiers?.lowercased(),
              !characters.isEmpty else { return nil }
        return ExtensionCommandsCore.canonicalKey(
            key: characters, modifiers: modifiers)
    }
}
