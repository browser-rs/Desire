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
    /// v0.8.91：整页截图 / 贴图 / GIF、右键菜单、讲解视频、素材互通、大图护栏。
    private var highlights: [Highlight] {
        [
            .init(icon: "camera.viewfinder", title: String(localized: "Full-page shots, pins and GIFs"),
                  detail: String(localized: "Capture a whole page as one long PNG, pin any image to the screen as a floating always-on-top window, and record a window or an area as a GIF. All of them are on the menu, in the floating ball hub and under shortcuts you can rebind.")),
            .init(icon: "menucard", title: String(localized: "Right-click menus that finish the job"),
                  detail: String(localized: "Images, links, selected text and blank page areas get their own menus: edit or reverse-search a picture, open a link in a new window, translate a selection, take a full-page shot or print — without hunting through toolbars.")),
            .init(icon: "film", title: String(localized: "Explainer videos from a page"),
                  detail: String(localized: "Ask the agent for a 60-second explainer and it writes a storyboard, narrates it with the system voice, cuts in page sections and on-screen cards, and exports an MP4 with subtitles — one page or a whole folder of bookmarks at a time.")),
            .init(icon: "arrow.turn.down.right", title: String(localized: "Send To: one menu between the tools"),
                  detail: String(localized: "Anything you capture can go anywhere: a screenshot, a whiteboard block or a pinned image can open in the image editor, join the whiteboard, become a clip in VideoPro, get pinned or be sent to your phone.")),
            .init(icon: "checkmark.shield", title: String(localized: "A guardrail for huge images"),
                  detail: String(localized: "Opening, placing or creating anything above 100 megapixels now asks first and tells you how much memory it will take; above 250 it opens a smaller copy instead of freezing the app.")),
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
