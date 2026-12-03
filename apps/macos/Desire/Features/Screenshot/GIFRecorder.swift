//
//  GIFRecorder.swift
//  Desire
//
//  GIF 录制（v0.8.91 件 4）：ScreenCaptureKit 流 → PNG 帧序列 → GIF。
//  目标是一个窗口（SCWindow）或一个屏幕区域（全局 CGRect）。帧先落临时目录的
//  PNG 序列（采样线程只做最便宜的落盘），停录后再编码：有 ffmpeg 走两遍调色
//  （palettegen/paletteuse，颜色最好），没有就用 ImageIO 直写 GIF。
//  产物先写 `<名字>.partial.gif`，成功才改名——中断不会留下半成品冒充成品。
//  ScreenCaptureKit 只在画面变化时出帧，所以每帧延时取**真实时间戳**之差
//  （`GIFPolicy.frameDelays(timestamps:)`），停住不动的画面只占一帧。
//

import AppKit
import Combine
import ImageIO
import ScreenCaptureKit
import UniformTypeIdentifiers

@MainActor
final class GIFRecorder: ObservableObject {

    static let shared = GIFRecorder()

    enum Target {
        case window(SCWindow)
        /// 全局屏幕坐标（左下原点，点）。
        case region(CGRect)
    }

    struct Output: Sendable {
        let url: URL
        let frames: Int
        let width: Int
        let height: Int
        let usedFFmpeg: Bool
    }

    enum RecorderError: LocalizedError {
        case alreadyRecording
        case notRecording
        case permissionDenied
        case invalidRegion
        case noFrames
        case encodeFailed(String)

        var errorDescription: String? {
            switch self {
            case .alreadyRecording: String(localized: "A GIF recording is already in progress.")
            case .notRecording: String(localized: "No GIF recording is in progress.")
            case .permissionDenied:
                String(localized: "Screen Recording permission is required. Open System Settings → Privacy & Security → Screen Recording.")
            case .invalidRegion: String(localized: "That area is not on any screen.")
            case .noFrames: String(localized: "Nothing was captured.")
            case .encodeFailed(let message):
                String(format: String(localized: "GIF encoding failed: %@"), message)
            }
        }
    }

    @Published private(set) var isRecording = false
    @Published private(set) var frameCount = 0
    @Published private(set) var startedAt: Date?

    private var stream: SCStream?
    private var sink: GIFFrameSink?
    private(set) var fps = GIFPolicy.defaultFrameRate
    private var outputDirectory = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
    private var limitWork: DispatchWorkItem?

    /// 到达时长/帧数上限时由录制器自己收尾（没人点停止也不会无限录下去）。
    var onLimitReached: (() -> Void)?
    /// 系统侧把流停掉了（权限被撤销、窗口被关……）。
    var onStreamStopped: ((Error) -> Void)?

    private init() {}

    // MARK: - 开始

    /// 开始录制。`outputDirectory` 是成品 GIF 的目录；帧序列落系统临时目录。
    func start(target: Target, fps: Int, outputDirectory: URL,
                excluding excludedWindows: [SCWindow] = []) async throws {
        guard !isRecording else { throw RecorderError.alreadyRecording }
        guard CGPreflightScreenCaptureAccess() else { throw RecorderError.permissionDenied }
        self.fps = GIFPolicy.normalizedFrameRate(fps)
        self.outputDirectory = outputDirectory

        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let filter: SCContentFilter
        var sourceRect: CGRect?
        let sourcePixels: CGSize
        switch target {
        case .window(let window):
            filter = SCContentFilter(desktopIndependentWindow: window)
            let center = CGPoint(x: window.frame.midX, y: window.frame.midY)
            let scale = (Self.screen(containing: center) ?? NSScreen.main)?.backingScaleFactor ?? 2
            sourcePixels = CGSize(width: window.frame.width * scale, height: window.frame.height * scale)
        case .region(let rect):
            guard rect.width >= 1, rect.height >= 1,
                  let screen = Self.screen(containing: CGPoint(x: rect.midX, y: rect.midY)),
                  let display = Self.display(matching: screen, in: content.displays) else {
                throw RecorderError.invalidRegion
            }
            filter = SCContentFilter(display: display, excludingWindows: excludedWindows)
            // sourceRect 与 SCDisplay.frame 同一个坐标系（全局、左上原点）。
            let global = CGRect(x: rect.minX, y: Self.primaryScreenHeight - rect.maxY,
                                width: rect.width, height: rect.height)
            guard !global.intersection(display.frame).isEmpty else { throw RecorderError.invalidRegion }
            sourceRect = global
            sourcePixels = CGSize(width: rect.width * screen.backingScaleFactor,
                                  height: rect.height * screen.backingScaleFactor)
        }
        let output = GIFPolicy.outputSize(source: sourcePixels)
        let config = SCStreamConfiguration()
        config.width = Int(output.width)
        config.height = Int(output.height)
        config.minimumFrameInterval = CMTime(value: 1, timescale: Int32(fps))
        config.queueDepth = 6
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.showsCursor = false
        config.sourceRect = sourceRect ?? .zero

        let framesDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("desire-gif-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: framesDirectory, withIntermediateDirectories: true)
        let sink = GIFFrameSink(directory: framesDirectory, maxFrames: GIFPolicy.maxFrames(fps: fps))
        // 强引用：录制器在停录/取消时清掉 sink，循环随之断开；闭包本身要是 @Sendable，
        // 而 weak 捕获在 Swift 6 里不允许出现在 @Sendable 闭包中。
        let recorder = self
        sink.onFrame = { count in
            Task { @MainActor in recorder.frameCount = count }
        }
        sink.onLimit = {
            Task { @MainActor in recorder.limitReached() }
        }
        sink.onStopped = { error in
            Task { @MainActor in recorder.streamStopped(error) }
        }
        let stream = SCStream(filter: filter, configuration: config, delegate: sink)
        try stream.addStreamOutput(sink, type: .screen, sampleHandlerQueue: sink.queue)
        do {
            try await stream.startCapture()
        } catch {
            try? FileManager.default.removeItem(at: framesDirectory)
            throw error
        }
        self.stream = stream
        self.sink = sink
        frameCount = 0
        startedAt = Date()
        isRecording = true
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor in self?.limitReached() }
        }
        limitWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + GIFPolicy.maxDuration, execute: work)
    }

    private static var primaryScreenHeight: CGFloat {
        NSScreen.screens.first?.frame.height ?? 0
    }

    private static func screen(containing point: CGPoint) -> NSScreen? {
        NSScreen.screens.first { $0.frame.contains(point) }
    }

    /// NSScreen ↔ SCDisplay：两者 frame 的原点上下相反，按主屏高度翻转后比对。
    private static func display(matching screen: NSScreen, in displays: [SCDisplay]) -> SCDisplay? {
        let flipped = CGRect(x: screen.frame.minX, y: primaryScreenHeight - screen.frame.maxY,
                             width: screen.frame.width, height: screen.frame.height)
        return displays.first {
            abs($0.frame.minX - flipped.minX) <= 1 && abs($0.frame.minY - flipped.minY) <= 1
                && abs($0.frame.width - flipped.width) <= 1 && abs($0.frame.height - flipped.height) <= 1
        }
    }

    private func limitReached() {
        guard isRecording else { return }
        onLimitReached?()
    }

    // MARK: - 定时录制（无人值守）

    /// 目标解析失败的原因。只给桥（`error` 文案）与 Agent 工具（`Error:` 前缀）看，
    /// 不上界面——所以是英文直出，不进字符串目录：工具回执要可断言、模型读得稳。
    enum TargetError: LocalizedError {
        case missing
        case noWindowAtPoint
        case noMatch

        var errorDescription: String? {
            switch self {
            case .missing: "Give a window (title/bundle or x,y) or a region {x,y,w,h}."
            case .noWindowAtPoint: "No window at that point."
            case .noMatch: "No matching window."
            }
        }
    }

    /// 解析录制目标（桥 `POST /gif/*` 与 Agent 工具 `recordGIF` 共用这一份）：`region`
    /// （全局坐标、左下原点）优先；其次点所在的窗口；最后按 `title` / `bundle` 子串匹配。
    static func resolveTarget(region: CGRect?, point: CGPoint?, title: String, bundle: String?) async throws -> Target {
        if let region { return .region(region) }
        let windows = await WindowCapture.shareableWindows(excluding: ScreenshotSession.activeOverlayWindowIDs)
        if let point {
            guard let picked = WindowCapture.pick(windows, at: point) else { throw TargetError.noWindowAtPoint }
            return .window(picked)
        }
        guard !title.isEmpty || bundle?.isEmpty == false else { throw TargetError.missing }
        guard let matched = WindowCapture.match(windows, title: title, bundle: bundle) else {
            throw TargetError.noMatch
        }
        return .window(matched)
    }

    /// 定时录制（Agent `recordGIF` 用；交互路径走 GIFRecordingSession 的悬浮条）：录
    /// `seconds` 秒自动停并编码。期间到达时长/帧数上限 → 提前收尾、照常出片；
    /// 系统停流（权限被撤销、窗口被关）→ 抛错、不出片。没有悬浮条。
    func record(target: Target, fps: Int, seconds: TimeInterval, outputDirectory: URL,
                excluding excludedWindows: [SCWindow] = []) async throws -> Output {
        guard !isRecording else { throw RecorderError.alreadyRecording }
        let waiter = RecordWaiter()
        // 录制器同一时刻只有一条录制：这两个回调位在这里归定时录制所有，用完让出。
        onLimitReached = { [weak self] in self?.finishTimed(waiter) }
        onStreamStopped = { error in waiter.fail(error) }
        defer {
            onLimitReached = nil
            onStreamStopped = nil
        }
        try await start(target: target, fps: fps, outputDirectory: outputDirectory,
                        excluding: excludedWindows)
        let clamped = min(GIFPolicy.maxDuration, max(0.5, seconds))
        let timer = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(clamped))
            self?.finishTimed(waiter)
        }
        defer { timer.cancel() }
        try await waiter.wait()
        return try await stop()
    }

    private func finishTimed(_ waiter: RecordWaiter) {
        // 已经被别的路径收尾（系统停流）就不再唤醒——调用方等的是那一个错误。
        guard isRecording else { return }
        waiter.finish()
    }

    private func streamStopped(_ error: Error) {
        guard isRecording else { return }
        let sink = self.sink
        reset()
        if let sink {
            // 流已经停了：等残余帧落盘后连同帧序列一起清掉（这次录制不出成品）。
            Task {
                await GIFRecorder.drain(sink)
                try? FileManager.default.removeItem(at: sink.directory)
            }
        }
        onStreamStopped?(error)
    }

    private func reset() {
        limitWork?.cancel()
        limitWork = nil
        stream = nil
        sink = nil
        isRecording = false
        startedAt = nil
    }

    // MARK: - 结束

    /// 停录并编码；返回成品。一帧都没收到 → 抛 `noFrames`（不留空 GIF）。
    func stop() async throws -> Output {
        guard isRecording else { throw RecorderError.notRecording }
        let stream = self.stream
        let sink = self.sink
        reset()
        try? await stream?.stopCapture()
        guard let sink else { throw RecorderError.noFrames }
        await Self.drain(sink)
        guard sink.snapshot().count > 0 else {
            try? FileManager.default.removeItem(at: sink.directory)
            throw RecorderError.noFrames
        }
        let fps = self.fps
        let directory = outputDirectory
        return try await Task.detached(priority: .userInitiated) {
            try GIFRecorder.encode(sink: sink, fps: fps, outputDirectory: directory)
        }.value
    }

    /// 放弃这次录制：停流、删帧序列、不留任何产物。
    func cancel() async {
        guard isRecording else { return }
        let stream = self.stream
        let sink = self.sink
        reset()
        try? await stream?.stopCapture()
        if let sink {
            await Self.drain(sink)
            try? FileManager.default.removeItem(at: sink.directory)
        }
    }

    /// 等采样队列里已排队的帧全部落盘（stopCapture 返回后队列里可能还有残余）。
    private nonisolated static func drain(_ sink: GIFFrameSink) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            sink.queue.async { continuation.resume() }
        }
    }

    // MARK: - 编码（后台线程，无主线程状态）

    private nonisolated static func encode(sink: GIFFrameSink, fps: Int, outputDirectory: URL) throws -> Output {
        defer { try? FileManager.default.removeItem(at: sink.directory) }
        let snapshot = sink.snapshot()
        let delays = GIFPolicy.frameDelays(timestamps: snapshot.timestamps,
                                           firstDelay: GIFPolicy.nominalDelay(fps: fps))
        let frames = (0..<snapshot.count).map { sink.directory.appendingPathComponent(GIFFrameSink.fileName($0)) }
        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd_HHmmss"
        let url = FilePathing.uniqueURL(in: outputDirectory,
                                        for: GIFPolicy.filename(stamp: formatter.string(from: Date())))
        let result: GIFEncoder.Result
        do {
            result = try GIFEncoder.encode(frames: frames, delays: delays, to: url, ffmpeg: FFmpegExporter.locate())
        } catch {
            throw RecorderError.encodeFailed(error.localizedDescription)
        }
        return Output(url: result.url, frames: result.frames, width: result.width, height: result.height,
                      usedFFmpeg: result.usedFFmpeg)
    }
}

/// 定时录制的一次性等待点：定时到点 / 上限到达 / 系统停流三方竞态，只认第一个。
@MainActor
private final class RecordWaiter {
    private var continuation: CheckedContinuation<Void, Error>?
    private var outcome: Result<Void, Error>?

    func wait() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            // 等待点建立之前就已经结算（start 挂起期间系统停流）：直接返回那个结果。
            if let outcome {
                continuation.resume(with: outcome)
                return
            }
            self.continuation = continuation
        }
    }

    func finish() { settle(.success(())) }
    func fail(_ error: Error) { settle(.failure(error)) }

    private func settle(_ result: Result<Void, Error>) {
        guard outcome == nil else { return }
        outcome = result
        guard let continuation else { return }
        self.continuation = nil
        continuation.resume(with: result)
    }
}

// MARK: - 采样出口

/// ScreenCaptureKit 的采样出口。状态全部约束在 `queue` 上——采样回调**已经在**这条
/// 队列上跑，回调里不要再 `queue.sync` 自身（见 WindowRecorder 的死锁教训）。
nonisolated final class GIFFrameSink: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {

    let queue = DispatchQueue(label: "me.siwi.Desire.gif", qos: .userInitiated)
    let directory: URL
    private let maxFrames: Int
    private var timestamps: [TimeInterval] = []
    private var finished = false

    var onFrame: (@Sendable (Int) -> Void)?
    /// 收满帧数上限。
    var onLimit: (@Sendable () -> Void)?
    /// 系统停流，或帧写盘失败。
    var onStopped: (@Sendable (Error) -> Void)?

    init(directory: URL, maxFrames: Int) {
        self.directory = directory
        self.maxFrames = maxFrames
    }

    static func fileName(_ index: Int) -> String {
        String(format: "frame_%05d.png", index)
    }

    struct Snapshot: Sendable {
        let count: Int
        let timestamps: [TimeInterval]
    }

    func snapshot() -> Snapshot {
        queue.sync { Snapshot(count: timestamps.count, timestamps: timestamps) }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, !finished, CMSampleBufferDataIsReady(sampleBuffer) else { return }
        // 只收完整帧：被遮挡/正在移动的窗口会给 incomplete 之类的帧。
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false)
            as? [[SCStreamFrameInfo: Any]],
           let rawStatus = attachments.first?[.status] as? Int,
           let status = SCFrameStatus(rawValue: rawStatus), status != .complete {
            return
        }
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let index = timestamps.count
        guard Self.writePNG(pixelBuffer, to: directory.appendingPathComponent(Self.fileName(index))) else {
            finished = true
            onStopped?(GIFRecorder.RecorderError.encodeFailed("frame \(index) could not be written"))
            return
        }
        timestamps.append(CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sampleBuffer)))
        let count = timestamps.count
        if count >= maxFrames { finished = true }
        onFrame?(count)
        if finished { onLimit?() }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        guard !finished else { return }
        finished = true
        onStopped?(error)
    }

    /// BGRA 像素缓冲 → PNG。缓冲只在锁定期间读一次（拷一份给 CGImage），不解锁着等编码。
    private static func writePNG(_ buffer: CVPixelBuffer, to url: URL) -> Bool {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return false }
        let bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)
        let height = CVPixelBufferGetHeight(buffer)
        guard let provider = CGDataProvider(data: Data(bytes: base, count: bytesPerRow * height) as CFData),
              let image = CGImage(width: CVPixelBufferGetWidth(buffer), height: height,
                                  bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: bytesPerRow,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGBitmapInfo(rawValue: CGBitmapInfo.byteOrder32Little.rawValue
                                      | CGImageAlphaInfo.premultipliedFirst.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent),
              let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
        else { return false }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination)
    }
}
