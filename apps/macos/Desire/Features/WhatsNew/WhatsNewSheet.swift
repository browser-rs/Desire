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
    private var highlights: [Highlight] {
        [
            .init(icon: "diamond", title: String(localized: "Keyframes on the timeline"),
                  detail: String(localized: "Animate a clip's position, scale, rotation and opacity with five easings (linear, ease in/out, ease in-out, hold). Diamonds sit right on the timeline — drag them, snap to the playhead, and hit ⌃K to stamp a keyframe while you scrub. Trimming and splitting carry the animation with the content.")),
            .init(icon: "camera.filters", title: String(localized: "Color grading and LUTs"),
                  detail: String(localized: "Nine clip-level controls — exposure, contrast, saturation, temperature, tint, highlights, shadows, sharpening and vignette — plus built-in looks and .cube LUTs. Previews and exports go through the same Core Image compositor, and a frame tool lets the agent look at the result before and after.")),
            .init(icon: "textformat.size", title: String(localized: "A real title designer"),
                  detail: String(localized: "Titles get fonts, weights, stroke, shadow, background, alignment, wrapping and a safe area, with presets for lower thirds, subtitles, titles and vertical covers. Drag the position pad to place text exactly, then fine-tune it in the inspector.")),
            .init(icon: "waveform", title: String(localized: "Sound that behaves"),
                  detail: String(localized: "Normalize a clip to a target peak, auto-duck music under voice with adjustable attack and release, and ramp playback speed across a clip. Chapter markers, ripple delete/trim, roll and slip make the cut itself faster too.")),
            .init(icon: "square.stack.3d.down.right", title: String(localized: "Deliverables, and speed"),
                  detail: String(localized: "Large media gets a 960×540 proxy for smooth previews while exports always use the originals. Encoding presets give H.264, HEVC or ProRes with a real average bitrate, exports queue up serially, and a playback probe reports build time, dropped frames and memory so edits stay honest.")),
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
