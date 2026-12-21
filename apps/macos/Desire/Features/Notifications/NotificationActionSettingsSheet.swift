import SwiftUI

/// 通知动作自定义（v0.9.29 ④-1）：按类别开关每条通知显示的快捷按钮。
/// 隐藏只影响新通知；通知体点击与既有动作路由不变。
struct NotificationActionSettingsSheet: View {
    @ObservedObject private var store = NotificationActionStore.shared
    /// 离屏快照夹具注入配置；正常路径为 nil（读写实时 store）。
    let previewConfig: NotificationActionCore.Config?
    @Environment(\.dismiss) private var dismiss

    init(previewConfig: NotificationActionCore.Config? = nil) {
        self.previewConfig = previewConfig
    }

    private var config: NotificationActionCore.Config {
        previewConfig?.normalized() ?? store.config
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "hand.tap",
            title: String(localized: "Notification Action Buttons"),
            width: 560,
            height: 480,
            actions: {
                Button(String(localized: "Reset Defaults")) { resetDefaults() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityIdentifier("notifaction.reset")
            },
            content: {
                VStack(alignment: .leading, spacing: 12) {
                    Text(String(localized: "Choose which shortcut buttons appear on each notification. Hiding only affects new notifications; clicking the notification body still opens its default view."))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    VStack(spacing: 0) {
                        ForEach(Array(NotificationActionCore.Category.allCases.enumerated()), id: \.offset) { index, category in
                            HStack(alignment: .center, spacing: 12) {
                                Text(categoryTitle(category))
                                    .font(.system(size: 11.5, weight: .medium))
                                    .frame(width: 150, alignment: .leading)
                                HStack(spacing: 14) {
                                    ForEach(NotificationActionCore.actions(for: category), id: \.id) { descriptor in
                                        if let action = NotificationActionCore.Action(rawValue: descriptor.id) {
                                            Toggle(isOn: binding(category: category, action: action)) {
                                                Text(actionTitle(descriptor.titleKey))
                                                    .font(.system(size: 11.5))
                                            }
                                            .toggleStyle(.checkbox)
                                            .controlSize(.small)
                                            .accessibilityIdentifier("notifaction.\(category.rawValue).\(descriptor.id)")
                                        }
                                    }
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            if index < NotificationActionCore.Category.allCases.count - 1 {
                                Divider().opacity(0.5)
                            }
                        }
                    }
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color(nsColor: .controlBackgroundColor).opacity(0.45)))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5))
                    Text(String(localized: "Hiding all actions still lets you click the notification body to open its default view."))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            },
            footer: {
                HStack {
                    Spacer()
                    Button(String(localized: "Done")) { dismiss() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .keyboardShortcut(.cancelAction)
                }
            }
        )
        .accessibilityIdentifier("notifaction.sheet")
    }

    private func binding(category: NotificationActionCore.Category,
                         action: NotificationActionCore.Action) -> Binding<Bool> {
        Binding(
            get: {
                NotificationActionCore.isEnabled(
                    category: category, action: action, config: config)
            },
            set: { enabled in
                guard previewConfig == nil else { return }
                store.set(category: category, action: action, enabled: enabled)
            })
    }

    private func resetDefaults() {
        guard previewConfig == nil else { return }
        store.reset()
    }

    private func categoryTitle(_ category: NotificationActionCore.Category) -> String {
        switch category {
        case .downloadComplete: String(localized: "Download complete")
        case .jobComplete: String(localized: "Job complete")
        case .taskFailed: String(localized: "Scheduled task failed")
        case .explainerBatchComplete: String(localized: "Batch video complete")
        }
    }

    private func actionTitle(_ key: String) -> String {
        switch key {
        case "Open": String(localized: "Open")
        case "Show in Finder": String(localized: "Show in Finder")
        case "Open Result": String(localized: "Open Result")
        case "Show Jobs": String(localized: "Show Jobs")
        case "Retry": String(localized: "Retry")
        case "Ignore": String(localized: "Ignore")
        case "Open Folder": String(localized: "Open Folder")
        default: key
        }
    }
}
