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
    /// v0.8.92：密码与支付卡同步、技能/档案/搜索引擎同步、手机↔Mac 任意文件互传、
    /// 手机端产物预览、钓鱼防护。
    private var highlights: [Highlight] {
        [
            .init(icon: "key.horizontal", title: String(localized: "Passwords and cards that follow you"),
                  detail: String(localized: "Saved logins and payment cards sync between your Macs as end-to-end encrypted records — the secrets never sit readable on the server — and the browser fills them in on every machine.")),
            .init(icon: "puzzlepiece.extension", title: String(localized: "Skills, models and search engines sync"),
                  detail: String(localized: "Agent skills, service profiles (API keys stay on the machine that has them) and custom search engines travel with you, so a new Mac feels like home right after signing in.")),
            .init(icon: "arrow.up.arrow.down.circle", title: String(localized: "Any file, both directions"),
                  detail: String(localized: "Send a document, a video or a whole folder from the phone to the Mac and back — encrypted before it leaves the device, up to 50MB from the phone, with catch-up when the other side was offline.")),
            .init(icon: "play.rectangle.on.rectangle", title: String(localized: "Artifacts preview on the phone"),
                  detail: String(localized: "Videos and audio play as a 60-second clip, folders unfold file by file, and Word / Excel documents open as text — without downloading the originals. Videos fall back to a still frame when ffmpeg is not installed.")),
            .init(icon: "checkmark.shield", title: String(localized: "A warning before a phishing site"),
                  detail: String(localized: "Desire can check every navigation against a phishing list and stop on a clear warning page with a way back or a one-week pass for the site. Off by default; turn it on in Settings.")),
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
