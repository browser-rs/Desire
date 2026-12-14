import SwiftUI

/// 鼠标手势映射编辑器（v0.9.24 ①-1）：轨迹列表（箭头 + 动作 Picker + 删除）、
/// 录制新轨迹、恢复默认。状态与持久化在 MouseGestureStore；纯逻辑在 MouseGestureCore。
struct GestureMappingEditor: View {
    @ObservedObject var store: MouseGestureStore
    @State private var recording = false
    @State private var pendingTrail: String?
    @State private var pendingAction = "reload"
    @State private var errorText: String?

    private var trails: [String] {
        store.mapping.keys.sorted()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(String(localized: "Gesture Mapping"))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Button(String(localized: "Reset to Defaults")) {
                    store.resetMapping()
                    pendingTrail = nil
                    errorText = nil
                }
                .buttonStyle(.plain)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
            }
            if trails.isEmpty {
                Text(String(localized: "No gestures assigned. Record one below."))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
            ForEach(trails, id: \.self) { trail in
                trailRow(trail)
            }
            if let pendingTrail {
                pendingRow(pendingTrail)
            }
            HStack(spacing: 8) {
                Button(recording
                       ? String(localized: "Recording… right-drag here (Esc to cancel)")
                       : String(localized: "Record Gesture")) {
                    if recording {
                        store.cancelRecording()
                        recording = false
                    } else {
                        errorText = nil
                        pendingTrail = nil
                        recording = true
                        store.beginRecording { trail in
                            recording = false
                            if let trail {
                                pendingTrail = trail
                                pendingAction = "reload"
                            } else {
                                errorText = String(localized: "No gesture detected — hold the right button and drag")
                            }
                        }
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            if let errorText {
                Text(errorText)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.orange)
            }
            Text(String(localized: "Directions: ← l · → r · ↑ u · ↓ d. A plain right-click never triggers a gesture."))
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func trailRow(_ trail: String) -> some View {
        HStack(spacing: 8) {
            Text(MouseGestureCore.arrowLabel(trail))
                .font(.system(size: 12, design: .monospaced))
                .frame(width: 52, alignment: .leading)
            Picker(String(localized: "Action"), selection: Binding(
                get: { store.mapping[trail] ?? "back" },
                set: { next in
                    if let error = store.addBinding(trail: trail, action: next) {
                        errorText = error
                    } else {
                        errorText = nil
                    }
                })) {
                ForEach(MouseGestureCore.actions, id: \.self) { id in
                    Text(Self.actionLabel(id)).tag(id)
                }
            }
            .labelsHidden()
            .frame(width: 190)
            Spacer()
            Button {
                store.removeBinding(trail: trail)
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(String(localized: "Remove gesture \(MouseGestureCore.arrowLabel(trail))")))
        }
    }

    private func pendingRow(_ trail: String) -> some View {
        HStack(spacing: 8) {
            Text(MouseGestureCore.arrowLabel(trail))
                .font(.system(size: 12, design: .monospaced))
                .frame(width: 52, alignment: .leading)
            Picker(String(localized: "Action"), selection: $pendingAction) {
                ForEach(MouseGestureCore.actions, id: \.self) { id in
                    Text(Self.actionLabel(id)).tag(id)
                }
            }
            .labelsHidden()
            .frame(width: 190)
            Button(String(localized: "Add")) {
                if let error = store.addBinding(trail: trail, action: pendingAction) {
                    errorText = error
                } else {
                    pendingTrail = nil
                    errorText = nil
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            Button(String(localized: "Cancel")) { pendingTrail = nil }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            Spacer()
        }
    }

    private static func actionLabel(_ id: String) -> String {
        switch id {
        case "back": return String(localized: "Back")
        case "forward": return String(localized: "Forward")
        case "reload": return String(localized: "Reload")
        case "new-tab": return String(localized: "New Tab")
        case "close-tab": return String(localized: "Close Tab")
        case "reopen-closed-tab": return String(localized: "Reopen Closed Tab")
        case "scroll-top": return String(localized: "Scroll to Top")
        case "scroll-bottom": return String(localized: "Scroll to Bottom")
        case "zoom-in": return String(localized: "Zoom In")
        case "zoom-out": return String(localized: "Zoom Out")
        case "zoom-reset": return String(localized: "Reset Zoom")
        case "copy-url": return String(localized: "Copy URL")
        default: return id
        }
    }
}
