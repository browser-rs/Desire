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
    /// v0.8.96：网页应用窗口补齐、字幕列表/翻译、讲解视频字幕、备份补全、置顶与工具面、GPC 头。
    private var highlights: [Highlight] {
        [
            .init(icon: "macwindow", title: String(localized: "Web apps that behave like apps"),
                  detail: String(localized: "Web app windows can now download files, pick uploads and use camera, microphone and location under your per-site rules. OAuth popups keep window.opener, alert/confirm/prompt work, phishing warnings show up, and each app remembers its window size.")),
            .init(icon: "list.bullet.rectangle", title: String(localized: "Subtitles you can edit"),
                  detail: String(localized: "VideoPro lists every cue: fix text, type in/out points, merge, split, delete, jump. Import into a chosen or new track, export one track or a bilingual SRT.")),
            .init(icon: "character.bubble", title: String(localized: "Translate subtitles on-device"),
                  detail: String(localized: "One click turns the subtitle track into a second, translated track placed above the original — batched, with progress, cancel and a per-cue cache. No model tokens.")),
            .init(icon: "captions.bubble", title: String(localized: "Captions that travel with the video"),
                  detail: String(localized: "Explainer videos now burn the narration captions into the mp4 (and keep the .srt). Transcription reports progress, can be cancelled, and follows every clip's timeline offset.")),
            .init(icon: "externaldrive.badge.checkmark", title: String(localized: "A backup that takes everything"),
                  detail: String(localized: "The unified backup now includes whiteboards, scheduled tasks, skills, RSS subscriptions, form profiles, site settings, permission rules and tab groups. Old backups still import.")),
            .init(icon: "pin", title: String(localized: "Pins, console, apps and privacy"),
                  detail: String(localized: "Pin conversations to the top of the history list. The agent can read console logs, pause downloads, manage web apps and search history semantically. GPC now sends the Sec-GPC header on macOS 27+.")),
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
