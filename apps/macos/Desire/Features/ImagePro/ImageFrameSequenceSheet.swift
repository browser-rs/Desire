import AppKit
import SwiftUI

/// 帧序列编辑器（v0.9.26 ⑥-1）：列表缩略图/序号/名称/单帧延时/上移下移/复制/删除，
/// Reset Timing 与逐帧延时播放预览；改动直接写 Document（可撤销）。
struct ImageFrameSequenceSheet: View {
    @Environment(\.appAccent) private var appAccent: Color
    @ObservedObject var document: ImageEditorDocument
    var onClose: () -> Void

    @State private var selectedFrameID: UUID?
    @State private var previewing = false
    @State private var previewIndex = 0
    @State private var previewTask: Task<Void, Never>?
    @State private var errorMessage: String?

    private var frames: [FrameSequenceEditCore.Frame] {
        document.frameSequenceFrames()
    }

    private var previewFrame: FrameSequenceEditCore.Frame? {
        let list = frames
        guard !list.isEmpty else { return nil }
        return list.indices.contains(previewIndex) ? list[previewIndex] : list[0]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "film.stack")
                    .foregroundStyle(appAccent)
                Text(String(localized: "Edit Frame Sequence"))
                    .font(.system(size: 13, weight: .semibold))
                Text(String(localized: "\(frames.count) frame(s)"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button(String(localized: "Reset Timing")) {
                    errorMessage = document.resetFrameDelays()?.rawValue
                    previewing = false
                    previewTask?.cancel()
                }
                .font(.caption)
                .disabled(document.frameDelays == nil)
                .accessibilityIdentifier("image.frames.reset")
                Button {
                    close()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("image.frames.close")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)

            Divider()

            if frames.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "film")
                        .font(.system(size: 24))
                        .foregroundStyle(.tertiary)
                    Text(String(localized: "This document has no frame sequence. Import an animated image first."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(24)
            } else {
                HStack(alignment: .top, spacing: 0) {
                    ScrollView {
                        VStack(spacing: 0) {
                            ForEach(Array(frames.enumerated()), id: \.element.id) { index, frame in
                                frameRow(index, frame)
                                Divider().opacity(0.4)
                            }
                        }
                    }
                    .frame(width: 360)
                    .frame(maxHeight: .infinity)
                    Divider()
                    previewPane
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 4)
            }

            Divider()
            HStack(spacing: 8) {
                Text(String(localized: "Changes apply immediately and can be undone from the History panel."))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                Spacer()
                Button(String(localized: "Done")) { close() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("image.frames.done")
            }
            .padding(12)
        }
        .frame(width: 620, height: 500)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("image.frames.sheet")
        .onAppear {
            if selectedFrameID == nil { selectedFrameID = frames.first?.id }
        }
        .onDisappear {
            previewing = false
            previewTask?.cancel()
        }
    }

    private func frameRow(_ index: Int, _ frame: FrameSequenceEditCore.Frame) -> some View {
        let selected = selectedFrameID == frame.id
        let delayValue = frame.delay ?? (document.suggestedFrameAnimationDuration
                                         ?? FrameSequenceEditCore.defaultDelay)
        return HStack(spacing: 8) {
            thumbnail(frame.id, maxSide: 40)
                .frame(width: 40, height: 40)
                .background(RoundedRectangle(cornerRadius: 4).fill(Color.black.opacity(0.06)))
            VStack(alignment: .leading, spacing: 2) {
                Text("#\(index + 1) \(frame.name)")
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
                HStack(spacing: 4) {
                    Stepper(value: Binding(
                        get: { delayValue },
                        set: { value in
                            errorMessage = document.setFrameDelay(at: index, seconds: value)?.rawValue
                        }), in: FrameSequenceEditCore.minDelay...FrameSequenceEditCore.maxDelay,
                        step: 0.01) {
                        Text(String(format: "%.2f s", delayValue))
                            .font(.system(size: 10.5, design: .monospaced))
                    }
                    .controlSize(.mini)
                    .accessibilityIdentifier("image.frames.delay.\(index)")
                }
            }
            Spacer(minLength: 4)
            Button { moveFrame(index, by: -1) } label: {
                Image(systemName: "chevron.up")
            }
            .buttonStyle(.borderless)
            .disabled(index == 0)
            .accessibilityIdentifier("image.frames.moveUp.\(index)")
            Button { moveFrame(index, by: 1) } label: {
                Image(systemName: "chevron.down")
            }
            .buttonStyle(.borderless)
            .disabled(index == frames.count - 1)
            .accessibilityIdentifier("image.frames.moveDown.\(index)")
            Button {
                errorMessage = document.duplicateFrame(at: index)?.rawValue
            } label: {
                Image(systemName: "plus.square.on.square")
            }
            .buttonStyle(.borderless)
            .disabled(frames.count >= FrameSequenceEditCore.maxFrames)
            .accessibilityIdentifier("image.frames.dup.\(index)")
            Button {
                errorMessage = document.deleteFrame(at: index)?.rawValue
                if selectedFrameID == frame.id {
                    selectedFrameID = frames.first?.id
                }
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .disabled(frames.count <= 1)
            .accessibilityIdentifier("image.frames.delete.\(index)")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(selected ? appAccent.opacity(0.12) : Color.clear)
        .contentShape(Rectangle())
        .onTapGesture { selectedFrameID = frame.id }
        .accessibilityIdentifier("image.frames.row.\(index)")
    }

    private var previewPane: some View {
        VStack(spacing: 8) {
            if let frame = previewFrame {
                thumbnail(frame.id, maxSide: 180)
                    .frame(maxWidth: 220, maxHeight: 220)
                    .background(RoundedRectangle(cornerRadius: 8)
                        .fill(Color.black.opacity(0.06)))
                Text("#\(max(1, previewIndex + 1)) \(frame.name)")
                    .font(.system(size: 11, weight: .medium))
                Text(String(format: "%.2f s", frame.delay
                            ?? document.suggestedFrameAnimationDuration
                            ?? FrameSequenceEditCore.defaultDelay))
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            Button(previewing ? String(localized: "Stop") : String(localized: "Play Preview")) {
                togglePreview()
            }
            .accessibilityIdentifier("image.frames.play")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(12)
    }

    private func thumbnail(_ id: UUID, maxSide: CGFloat) -> some View {
        Group {
            if let cg = document.thumbnail(for: id, maxSide: maxSide) {
                Image(nsImage: NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height)))
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            } else {
                Image(systemName: "photo")
                    .foregroundStyle(.tertiary)
            }
        }
    }

    private func moveFrame(_ index: Int, by delta: Int) {
        let target = index + delta
        guard frames.indices.contains(target) else { return }
        errorMessage = document.moveFrame(from: index, to: target)?.rawValue
        if previewing { previewIndex = 0 }
    }

    private func togglePreview() {
        if previewing {
            previewing = false
            previewTask?.cancel()
            return
        }
        guard !frames.isEmpty else { return }
        previewing = true
        previewTask = Task { @MainActor in
            var index = min(previewIndex, max(0, frames.count - 1))
            while !Task.isCancelled, previewing {
                let current = frames
                guard !current.isEmpty else { break }
                index = index % current.count
                previewIndex = index
                let delay = current[index].delay
                    ?? document.suggestedFrameAnimationDuration
                    ?? FrameSequenceEditCore.defaultDelay
                try? await Task.sleep(nanoseconds: UInt64(max(0.02, delay) * 1_000_000_000))
                index = (index + 1) % max(1, frames.count)
            }
        }
    }

    private func close() {
        previewing = false
        previewTask?.cancel()
        onClose()
    }
}
