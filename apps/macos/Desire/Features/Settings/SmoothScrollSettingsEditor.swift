import SwiftUI

/// 平滑滚动设置（v0.9.24 ①-2）：默认关；只平滑鼠标滚轮（触控板保持原生），
/// 对新开标签生效（与 GPC 信号同一边界）。
struct SmoothScrollSettingsEditor: View {
    @AppStorage("smoothScroll.enabled", store: AppPrefs.defaults) private var enabled = false
    @AppStorage("smoothScroll.durationMs", store: AppPrefs.defaults) private var durationMs = 280

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(String(localized: "Smooth Scrolling"), isOn: $enabled)
                .toggleStyle(.switch)
                .controlSize(.small)
            if enabled {
                HStack(spacing: 8) {
                    Text(String(localized: "Animation duration"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    Picker("", selection: $durationMs) {
                        Text(String(localized: "Fast")).tag(180)
                        Text(String(localized: "Standard")).tag(280)
                        Text(String(localized: "Slow")).tag(400)
                    }
                    .labelsHidden()
                    .frame(width: 130)
                    .accessibilityLabel(Text(String(localized: "Smooth scroll duration")))
                }
            }
            Text(String(localized: "Animates mouse-wheel scrolling; trackpads stay native. Applies to newly opened tabs."))
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}
