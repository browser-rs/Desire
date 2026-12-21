import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// 片段导出 GIF / APNG 弹层（v0.9.25 ⑤-1）：观察 Store 的导出进度，
/// 选保存路径后调 `VideoEditorStore.exportAnimation(plan:to:)`。
struct VideoAnimationSheet: View {
    @ObservedObject var store: VideoEditorStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VideoAnimationSheetContent(
            duration: store.projectDuration,
            state: store.animationExportState,
            onExport: { plan in chooseDestination(plan) },
            onCancelRunning: { store.cancelAnimationExport() },
            onReveal: { url in NSWorkspace.shared.activateFileViewerSelecting([url]) },
            onDone: { dismiss() })
        .onAppear { store.resetAnimationExportState() }
        .onDisappear { store.resetAnimationExportState() }
        .interactiveDismissDisabled(store.isExportingAnimation)
    }

    private func chooseDestination(_ plan: VideoAnimationExportCore.Plan) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [plan.format == .gif ? UTType.gif : UTType.png]
        panel.canCreateDirectories = true
        let base = sanitized(store.project.title)
        panel.nameFieldStringValue = "\(base).\(plan.format.fileExtension)"
        guard panel.runModal() == .OK, let chosen = panel.url else { return }
        let destination: URL
        if chosen.pathExtension.lowercased() == plan.format.fileExtension {
            destination = chosen
        } else {
            destination = chosen.deletingPathExtension()
                .appendingPathExtension(plan.format.fileExtension)
        }
        store.exportAnimation(plan: plan, to: destination)
    }

    private func sanitized(_ title: String) -> String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleaned = trimmed.replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        return cleaned.isEmpty ? "animation" : cleaned
    }
}


/// 片段导出 GIF / APNG 弹层的内容视图（v0.9.25 ⑤-1）：只收参数、纯渲染，
/// 导出动作由外层 `VideoAnimationSheet` 驱动 Store。离屏快照（`videoanimation`）
/// 也直接渲染这里，不依赖真实编辑器会话。
struct VideoAnimationSheetContent: View {
    let duration: Double
    let state: VideoEditorStore.AnimationExportState
    var onExport: (VideoAnimationExportCore.Plan) -> Void
    var onCancelRunning: () -> Void
    var onReveal: (URL) -> Void
    var onDone: () -> Void

    @State private var format: VideoAnimationExportCore.Format
    @State private var startText: String
    @State private var endText: String
    @State private var fps: Double
    @State private var maxWidth: Int
    @State private var loopForever: Bool
    @State private var loopCount: Int

    init(duration: Double,
         state: VideoEditorStore.AnimationExportState,
         initialFormat: VideoAnimationExportCore.Format = .gif,
         onExport: @escaping (VideoAnimationExportCore.Plan) -> Void,
         onCancelRunning: @escaping () -> Void,
         onReveal: @escaping (URL) -> Void,
         onDone: @escaping () -> Void) {
        self.duration = duration
        self.state = state
        self.onExport = onExport
        self.onCancelRunning = onCancelRunning
        self.onReveal = onReveal
        self.onDone = onDone
        _format = State(initialValue: initialFormat)
        _startText = State(initialValue: "0")
        _endText = State(initialValue: String(format: "%.2f", max(0, duration)))
        _fps = State(initialValue: VideoAnimationExportCore.defaultFPS)
        _maxWidth = State(initialValue: VideoAnimationExportCore.defaultWidth)
        _loopForever = State(initialValue: true)
        _loopCount = State(initialValue: 3)
    }

    private var rangeParsed: Bool {
        let start = startText.trimmingCharacters(in: .whitespaces)
        let end = endText.trimmingCharacters(in: .whitespaces)
        return (start.isEmpty || Double(start) != nil) && (end.isEmpty || Double(end) != nil)
    }

    private var planned: Result<VideoAnimationExportCore.Plan, VideoAnimationExportCore.Failure> {
        let startRaw = startText.trimmingCharacters(in: .whitespaces)
        let endRaw = endText.trimmingCharacters(in: .whitespaces)
        guard (startRaw.isEmpty || Double(startRaw) != nil),
              (endRaw.isEmpty || Double(endRaw) != nil) else {
            return .failure(.invalidRange)
        }
        return VideoAnimationExportCore.plan(
            rangeStart: startRaw.isEmpty ? nil : Double(startRaw),
            rangeEnd: endRaw.isEmpty ? nil : Double(endRaw),
            timelineDuration: duration,
            fps: fps, maxWidth: maxWidth,
            loop: loopForever ? 0 : loopCount,
            format: format)
    }

    private var running: Bool {
        if case .running = state { return true }
        return false
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "photo.on.rectangle.angled",
            title: String(localized: "Export Animation"),
            width: 420,
            scrollsContent: false,
            actions: { EmptyView() },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(String(localized: "Format"))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Picker("", selection: $format) {
                            Text("GIF").tag(VideoAnimationExportCore.Format.gif)
                            Text("APNG").tag(VideoAnimationExportCore.Format.apng)
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .disabled(running)
                        .accessibilityIdentifier("video.anim.format")
                    }

                    HStack(spacing: 8) {
                        Text(String(localized: "Range (seconds)"))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        TextField("0", text: $startText)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 62)
                            .disabled(running)
                            .accessibilityIdentifier("video.anim.start")
                        Text(String(localized: "to"))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        TextField(String(format: "%.2f", duration), text: $endText)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 62)
                            .disabled(running)
                            .accessibilityIdentifier("video.anim.end")
                        Text(String(format: "%.2f s total", duration))
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }

                    HStack(spacing: 10) {
                        Text(String(localized: "Frame rate"))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Stepper(value: $fps, in: 5...30, step: 1) {
                            Text(String(format: "%.0f fps", fps))
                                .font(.system(size: 11, design: .monospaced))
                                .frame(width: 52, alignment: .leading)
                        }
                        .disabled(running)
                        .accessibilityIdentifier("video.anim.fps")
                    }

                    HStack(spacing: 10) {
                        Text(String(localized: "Max width"))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Picker("", selection: $maxWidth) {
                            ForEach(VideoAnimationExportCore.allowedWidths, id: \.self) { width in
                                Text("\(width) px").tag(width)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 110)
                        .disabled(running)
                        .accessibilityIdentifier("video.anim.width")
                    }

                    HStack(spacing: 8) {
                        Toggle(String(localized: "Loop forever"), isOn: $loopForever)
                            .toggleStyle(.switch)
                            .controlSize(.small)
                            .disabled(running)
                        if !loopForever {
                            Stepper(value: $loopCount, in: 1...VideoAnimationExportCore.maxLoop) {
                                Text(String(localized: "Loop count: \(loopCount)"))
                                    .font(.system(size: 11))
                            }
                            .disabled(running)
                        }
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
                                .frame(maxWidth: 240)
                            Text("\(Int((fraction * 100).rounded()))%")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                        .accessibilityIdentifier("video.anim.progress")
                    case .done(let url):
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                            Text(url.lastPathComponent)
                                .font(.system(size: 11))
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }

                    Text(String(localized: "No audio. GIF is limited to 256 colors; APNG keeps full color and transparency. Max 30 seconds / 360 frames."))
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
                            .accessibilityIdentifier("video.anim.cancel")
                    case .done(let url):
                        Button(String(localized: "Show in Finder")) { onReveal(url) }
                        Button(String(localized: "Done")) { onDone() }
                            .keyboardShortcut(.defaultAction)
                            .accessibilityIdentifier("video.anim.done")
                    case .idle, .failed:
                        Button(String(localized: "Cancel")) { onDone() }
                            .keyboardShortcut(.cancelAction)
                        Button(String(localized: "Export…")) {
                            if case .success(let plan) = planned { onExport(plan) }
                        }
                        .keyboardShortcut(.defaultAction)
                        .buttonStyle(.borderedProminent)
                        .disabled(planned.failure != nil)
                        .accessibilityIdentifier("video.anim.export")
                    }
                }
            }
        )
        .accessibilityIdentifier("video.anim.sheet")
    }

    @ViewBuilder
    private var planSummary: some View {
        switch planned {
        case .success(let plan):
            Text(String(localized: "\(plan.frameCount) frames at \(String(format: "%.2f", plan.end - plan.start)) s · \(plan.format.label)"))
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("video.anim.summary")
        case .failure(let failure):
            Text(rangeParsed
                 ? (failure.errorDescription ?? failure.rawValue)
                 : String(localized: "Enter a valid start and end time."))
                .font(.system(size: 10.5))
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("video.anim.error")
        }
    }
}

private extension Result {
    var failure: Failure? {
        if case .failure(let error) = self { return error }
        return nil
    }
}
