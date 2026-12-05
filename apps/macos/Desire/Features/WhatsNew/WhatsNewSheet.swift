import AppKit
import SwiftUI

/// 更新后 What's New（v0.8.0）：本版亮点 + 一次性迁移入口。
struct WhatsNewSheet: View {
    @ObservedObject var sync: SyncStore
    @ObservedObject private var store = WhatsNewStore.shared
    @Environment(\.dismiss) private var dismiss

    private struct Highlight: Identifiable {
        let id = UUID()
        let icon: String
        let title: String
        let detail: String
    }

    /// 每次发版更新为当版亮点（v0.8.26 / v0.8.46 两次漏过的坑——发版 checklist 固定项）。
    /// v0.8.95：网页应用进启动台、同步删除/修改修好、本地化补齐、应用内代理、自动字幕。
    private var highlights: [Highlight] {
        [
            .init(icon: "square.grid.2x2", title: String(localized: "Web apps, now on your Launchpad"),
                  detail: String(localized: "Installing a site as a web app can also drop a small launcher into ~/Applications/Desire: its own icon and name, double-click to open. Your sign-in and windows are unchanged.")),
            .init(icon: "arrow.triangle.2.circlepath", title: String(localized: "Sync you can actually trust"),
                  detail: String(localized: "Deleting or editing a promotion goal now reaches your other Macs — before, those changes were never queued. Remote deletions in jobs, excerpts and clipboard history were silently skipped too; both are fixed.")),
            .init(icon: "character.bubble", title: String(localized: "No more half-translated screens"),
                  detail: String(localized: "226 English strings that showed up in the Chinese UI now have proper translations, 96 Chinese strings got English ones, and 314 dead entries were removed. A new check keeps it that way.")),
            .init(icon: "network", title: String(localized: "A proxy just for Desire"),
                  detail: String(localized: "Settings → Network routes pages, downloads, model requests and ffmpeg through your HTTP CONNECT or SOCKS5 proxy — without touching the system proxy. LAN remote control stays direct.")),
            .init(icon: "captions.bubble", title: String(localized: "Subtitles from the video itself"),
                  detail: String(localized: "VideoPro can transcribe a video's audio on-device into editable subtitle clips (or an SRT). No model tokens; the speech language pack downloads once, with your consent.")),
        ]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "sparkles")
                    .font(.system(size: 24, weight: .medium))
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text("What's New in Desire \(store.versionName)")
                        .font(.system(size: 18, weight: .semibold))
                    Text("A browser that does more of the work.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(highlights) { item in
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

            if sync.needsSecretMigration {
                HStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Sync is paused once after this update")
                            .font(.system(size: 12, weight: .semibold))
                        Text("Re-authorize the stored sync credentials once; later updates ask at most once.")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Re-authorize") { openSyncSettings() }
                        .buttonStyle(.borderedProminent)
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 8)
                    .fill(Color.orange.opacity(0.08)))
            }

            HStack {
                Button("Release Notes") {
                    NSWorkspace.shared.open(
                        URL(string: "https://github.com/browser-rs/Desire/releases")!)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                Spacer()
                Button("Done") {
                    store.dismiss()
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(width: 560, height: 470)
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
