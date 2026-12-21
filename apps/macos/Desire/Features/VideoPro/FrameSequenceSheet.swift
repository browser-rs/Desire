import AppKit
import SwiftUI

/// 导出 PNG / JPEG 帧序列弹层（v0.9.26 ⑤-1）：范围/fps/格式/质量/最大宽度/前缀/
/// 空目录选择 + 进度/取消。导出动作由 `VideoEditorStore.exportFrameSequence` 驱动。
struct FrameSequenceSheet: View {
    @ObservedObject var store: VideoEditorStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        FrameSequenceSheetContent(
            duration: store.projectDuration,
            state: store.frameSequenceExportState,
            defaultPrefix: store.project.title,
            initialDirectory: "",
            onExport: { plan, directory, prefix in
                store.exportFrameSequence(plan: plan, directory: directory, prefix: prefix)
            },
            onCancelRunning: { store.cancelFrameSequenceExport() },
            onReveal: { url in NSWorkspace.shared.activateFileViewerSelecting([url]) },
            onDone: { dismiss() })
        .onAppear { store.resetFrameSequenceExportState() }
        .onDisappear { store.resetFrameSequenceExportState() }
        .interactiveDismissDisabled(store.isExportingFrameSequence)
    }
}

/// 纯内容视图（快照 `videoframes` 直接渲染，不依赖真实编辑器会话）。
struct FrameSequenceSheetContent: View {
    let duration: Double
    let state: VideoEditorStore.AnimationExportState
    let defaultPrefix: String
    let initialDirectory: String
    var onExport: (FrameSequenceExportCore.Plan, URL, String) -> Void
    var onCancelRunning: () -> Void
    var onReveal: (URL) -> Void
    var onDone: () -> Void

    @State private var format: FrameSequenceExportCore.Format
    @State private var startText: String
    @State private var endText: String
    @State private var fps: Double
    @State private var maxWidth: FrameSequenceExportCore.MaxWidth
    @State private var quality: Double
    @State private var prefix: String
    @State private var directoryText: String

    init(duration: Double,
         state: VideoEditorStore.AnimationExportState,
         defaultPrefix: String = "",
         initialDirectory: String = "",
         onExport: @escaping (FrameSequenceExportCore.Plan, URL, String) -> Void,
         onCancelRunning: @escaping () -> Void,
         onReveal: @escaping (URL) -> Void,
         onDone: @escaping () -> Void) {
        self.duration = duration
        self.state = state
        self.defaultPrefix = defaultPrefix
        self.initialDirectory = initialDirectory
        self.onExport = onExport
        self.onCancelRunning = onCancelRunning
        self.onReveal = onReveal
        self.onDone = onDone
        _format = State(initialValue: .png)
        _startText = State(initialValue: "0")
        _endText = State(initialValue: String(format: "%.2f", max(0, duration)))
        _fps = State(initialValue: FrameSequenceExportCore.defaultFPS)
        _maxWidth = State(initialValue: .source)
        _quality = State(initialValue: FrameSequenceExportCore.defaultQuality)
        _prefix = State(initialValue: FrameSequenceExportCore.sanitizePrefix(defaultPrefix))
        _directoryText = State(initialValue: initialDirectory)
    }

    private var planned: Result<FrameSequenceExportCore.Plan, FrameSequenceExportCore.Failure> {
        let startRaw = startText.trimmingCharacters(in: .whitespaces)
        let endRaw = endText.trimmingCharacters(in: .whitespaces)
        guard (startRaw.isEmpty || Double(startRaw) != nil),
              (endRaw.isEmpty || Double(endRaw) != nil) else {
            return .failure(.invalidRange)
        }
        return FrameSequenceExportCore.plan(
            rangeStart: startRaw.isEmpty ? nil : Double(startRaw),
            rangeEnd: endRaw.isEmpty ? nil : Double(endRaw),
            timelineDuration: duration, fps: fps, maxWidth: maxWidth,
            format: format, quality: quality)
    }

    private var running: Bool {
        if case .running = state { return true }
        return false
    }

    private var canExport: Bool {
        if case .success = planned, resolvedDirectory != nil { return true }
        return false
    }

    private var resolvedDirectory: URL? {
        let raw = directoryText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return nil }
        return URL(fileURLWithPath: (raw as NSString).expandingTildeInPath)
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "photo.stack",
            title: String(localized: "Export Frame Sequence"),
            width: 440,
            scrollsContent: false,
            actions: { EmptyView() },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(String(localized: "Format"))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Picker("", selection: $format) {
                            Text("PNG").tag(FrameSequenceExportCore.Format.png)
                            Text("JPEG").tag(FrameSequenceExportCore.Format.jpg)
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .disabled(running)
                        .accessibilityIdentifier("video.frames.format")
                    }
                    if format == .jpg {
                        HStack(spacing: 8) {
                            Text(String(localized: "JPEG quality"))
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                            Slider(value: $quality, in: 0.5...1, step: 0.05)
                                .disabled(running)
                            Text(String(format: "%.2f", quality))
                                .font(.system(size: 11, design: .monospaced))
                                .frame(width: 36, alignment: .trailing)
                        }
                    }

                    HStack(spacing: 8) {
                        Text(String(localized: "Range (seconds)"))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        TextField("0", text: $startText)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 62)
                            .disabled(running)
                            .accessibilityIdentifier("video.frames.start")
                        Text(String(localized: "to"))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        TextField(String(format: "%.2f", duration), text: $endText)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 62)
                            .disabled(running)
                            .accessibilityIdentifier("video.frames.end")
                        Text(String(format: "%.2f s total", duration))
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }

                    HStack(spacing: 10) {
                        Text(String(localized: "Frame rate"))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Stepper(value: $fps, in: 1...60, step: 1) {
                            Text(String(format: "%.0f fps", fps))
                                .font(.system(size: 11, design: .monospaced))
                                .frame(width: 52, alignment: .leading)
                        }
                        .disabled(running)
                        .accessibilityIdentifier("video.frames.fps")
                        Text(String(localized: "Max width"))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Picker("", selection: $maxWidth) {
                            ForEach(FrameSequenceExportCore.MaxWidth.allCases, id: \.self) { width in
                                Text(width.pixelWidth.map { "\($0) px" } ?? String(localized: "Source"))
                                    .tag(width)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 100)
                        .disabled(running)
                        .accessibilityIdentifier("video.frames.width")
                    }

                    HStack(spacing: 8) {
                        Text(String(localized: "Prefix"))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        TextField("frame", text: $prefix)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 140)
                            .disabled(running)
                            .accessibilityIdentifier("video.frames.prefix")
                        if case .success(let plan) = planned {
                            Text(FrameSequenceExportCore.fileName(prefix: prefix, index: 1,
                                                                  format: plan.format))
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }

                    HStack(spacing: 8) {
                        Text(String(localized: "Folder"))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        TextField(String(localized: "Empty folder for the frames"), text: $directoryText)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11))
                            .disabled(running)
                            .accessibilityIdentifier("video.frames.directory")
                        Button(String(localized: "Choose…")) { chooseDirectory() }
                            .disabled(running)
                            .accessibilityIdentifier("video.frames.choose")
                    }

                    switch state {
                    case .idle, .failed:
                        planSummary
                        if case .failed(let message) = state {
                            Label(message, systemImage: "exclamationmark.triangle.fill")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.red)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    case .running(let fraction):
                        HStack(spacing: 8) {
                            ProgressView(value: fraction)
                                .frame(maxWidth: 260)
                            Text("\(Int((fraction * 100).rounded()))%")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                        .accessibilityIdentifier("video.frames.progress")
                    case .done(let url):
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                            Text(url.path)
                                .font(.system(size: 11))
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }

                    Text(String(localized: "Numbered PNG/JPEG files into an empty folder. No audio. Max 120 seconds / 1800 frames."))
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            },
            footer: {
                HStack {
                    Spacer()
                    switch state {
                    case .running:
                        Button(String(localized: "Cancel")) { onCancelRunning() }
                            .accessibilityIdentifier("video.frames.cancel")
                    case .done(let url):
                        Button(String(localized: "Show in Finder")) { onReveal(url) }
                        Button(String(localized: "Done")) { onDone() }
                            .keyboardShortcut(.defaultAction)
                            .accessibilityIdentifier("video.frames.done")
                    case .idle, .failed:
                        Button(String(localized: "Cancel")) { onDone() }
                            .keyboardShortcut(.cancelAction)
                        Button(String(localized: "Export…")) {
                            guard case .success(let plan) = planned,
                                  let directory = resolvedDirectory else { return }
                            onExport(plan, directory, prefix)
                        }
                        .keyboardShortcut(.defaultAction)
                        .buttonStyle(.borderedProminent)
                        .disabled(!canExport)
                        .accessibilityIdentifier("video.frames.export")
                    }
                }
            }
        )
        .accessibilityIdentifier("video.frames.sheet")
    }

    private func chooseDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = String(localized: "Choose")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        directoryText = url.path
    }

    @ViewBuilder
    private var planSummary: some View {
        switch planned {
        case .success(let plan):
            Text(String(localized: "\(plan.frameCount) frames at \(String(format: "%.2f", plan.end - plan.start)) s · \(plan.format.label)"))
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("video.frames.summary")
        case .failure(let failure):
            Text(failure.errorDescription ?? failure.rawValue)
                .font(.system(size: 10.5))
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("video.frames.error")
        }
    }
}

#Preview {
    FrameSequenceSheetContent(
        duration: 6, state: .idle, defaultPrefix: "demo",
        onExport: { _, _, _ in }, onCancelRunning: {}, onReveal: { _ in }, onDone: {})
}
