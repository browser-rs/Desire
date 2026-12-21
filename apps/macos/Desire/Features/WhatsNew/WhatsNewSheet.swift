import AppKit
import SwiftUI

/// 更新后 What's New（v0.8.0）：本版亮点 + 一次性迁移入口。
struct WhatsNewSheet: View {
    @ObservedObject var sync: SyncStore
    @ObservedObject private var store = WhatsNewStore.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        DesireSheetScaffold(
            icon: "sparkles",
            title: "What's New in Desire \(store.versionName)",
            subtitle: String(localized: "A browser that does more of the work."),
            width: 560,
            height: 500,
            actions: { EmptyView() },
            content: {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(store.releasesToShow) { release in
                        VStack(alignment: .leading, spacing: 8) {
                            if store.releasesToShow.count > 1 {
                                Text(release.version)
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            DesireSectionCard(padding: 12) {
                                VStack(alignment: .leading, spacing: 10) {
                                    ForEach(release.highlights) { item in
                                        HStack(alignment: .top, spacing: 10) {
                                            Image(systemName: item.icon)
                                                .font(.system(size: 13, weight: .medium))
                                                .foregroundStyle(.secondary)
                                                .frame(width: 22, height: 20)
                                            VStack(alignment: .leading, spacing: 1) {
                                                Text(item.title)
                                                    .font(.system(size: 12.5, weight: .semibold))
                                                Text(item.detail)
                                                    .font(.system(size: 11))
                                                    .foregroundStyle(.secondary)
                                                    .fixedSize(horizontal: false, vertical: true)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    if sync.needsSecretMigration {
                        DesireSheetNotice(
                            kind: .warning,
                            message: String(localized: "Sync is paused once after this update"),
                            detail: String(localized: "Re-authorize the stored sync credentials once; later updates ask at most once."),
                            actionTitle: String(localized: "Re-authorize"),
                            action: openSyncSettings)
                    }
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Button(String(localized: "Release Notes")) {
                        NSWorkspace.shared.open(
                            URL(string: "https://github.com/browser-rs/Desire/releases")!)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    Spacer()
                    Button(String(localized: "Done")) {
                        store.dismiss()
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .keyboardShortcut(.defaultAction)
                }
            }
        )
        .onDisappear { store.markSeen() }
    }

    private func openSyncSettings() {
        store.markSeen()
        dismiss()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(150))
            SettingsView.SettingsSectionNavigator.shared.selected = .sync
            CommandBus.shared.send(.showSettings)
        }
    }
}
