//
//  GIFRecordingHUD.swift
//  Desire
//
//  GIF 录制的悬浮条（v0.8.91 件 4）：录制中（计时/帧数/停止/取消）→ 编码中 →
//  完成（复制/显示/关闭）或失败。状态在 GIFHUDModel，面板见 GIFRecordingSession。
//

import AppKit
import Combine
import SwiftUI

@MainActor
final class GIFHUDModel: ObservableObject {

    enum Phase: Equatable {
        case recording
        case encoding
        case done(path: String, frames: Int, bytes: Int64)
        case failed(String)
    }

    @Published var phase: Phase = .recording
    @Published var elapsed: TimeInterval = 0
    @Published var frames: Int = 0
    /// 剩余可录秒数（GIFPolicy.maxDuration − elapsed）。
    @Published var remaining: TimeInterval = GIFPolicy.maxDuration
}

struct GIFHUDView: View {
    /// 应用强调色（见 AppAccent.swift：Color.accentColor 不可用）。
    @Environment(\.appAccent) private var appAccent: Color
    @ObservedObject var model: GIFHUDModel
    let onStop: () -> Void
    let onCancel: () -> Void
    let onCopy: () -> Void
    let onReveal: () -> Void
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            switch model.phase {
            case .recording:
                Circle()
                    .fill(Color.red)
                    .frame(width: 8, height: 8)
                Text(Self.clock(model.elapsed))
                    .monospacedDigit()
                    .font(.system(size: 13, weight: .semibold))
                Text(String(format: String(localized: "%ld frames · %ld s left"), model.frames, Int(model.remaining.rounded())))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                Button(action: onStop) { Label("Stop", systemImage: "stop.fill") }
                    .controlSize(.small)
                Button(action: onCancel) { Label("Cancel", systemImage: "xmark") }
                    .controlSize(.small)
            case .encoding:
                ProgressView()
                    .controlSize(.small)
                Text("Encoding GIF…")
                    .font(.system(size: 13))
            case .done(let path, let frames, let bytes):
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(appAccent)
                Text(String(format: String(localized: "GIF saved · %ld frames · %@"), frames, Self.sizeText(bytes)))
                    .font(.system(size: 13))
                    .help(path)
                Button(action: onCopy) { Label("Copy", systemImage: "doc.on.doc") }
                    .controlSize(.small)
                Button(action: onReveal) { Label("Show", systemImage: "folder") }
                    .controlSize(.small)
                Button(action: onClose) { Label("Close", systemImage: "xmark") }
                    .controlSize(.small)
            case .failed(let message):
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text(message)
                    .font(.system(size: 12))
                    .lineLimit(2)
                    .frame(maxWidth: 320, alignment: .leading)
                Button(action: onClose) { Label("Close", systemImage: "xmark") }
                    .controlSize(.small)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(minHeight: 40)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(appAccent.opacity(model.phase == .recording ? 0.5 : 0.15), lineWidth: 1))
    }

    static func clock(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    static func sizeText(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
