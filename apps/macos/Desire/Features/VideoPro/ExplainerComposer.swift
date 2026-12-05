//
//  ExplainerComposer.swift
//  Desire
//
//  讲解视频的编排（v0.8.91 件 12c / 件 13）：分镜 → 逐段旁白（SpeechFileWriter）→ 画面
//  （页面分区裁剪 / 整屏快照 / 文字卡片）→ 进程内直接构建 `TimelineCore.Project`
//  （逐段显式 start；不经 editTimeline 的首尾相接语义）→ 预设导出（响度走导出管线的
//  两遍归一）。后台 Job：JobStore 台账 + 进度 + 取消 + 完成通知 + 会话备注，
//  **立刻返回任务 id**（downloadMedia 模式——长任务不能阻塞 agent 轮次）。
//  产物是一个文件夹：成片 mp4 + 字幕 srt + 工程 project.dtl（可在 VideoPro 里继续精剪）
//  + 旁白 narration.m4a + 分镜画面 visuals/。
//
//  批量（件 13）：`sources`（多 URL / 书签文件夹 / 当前窗口标签页）每源一条，**串行**成片，
//  一源失败不中断批次；批次目录下一源一个子目录 + `manifest.json`（成功 / 失败 / 未开始
//  及原因）。来源没带分镜时按页面正文让旁路档案写一份（用量记 `explainer`）。
//  取消：已成保留、在做的拆掉、没开始的不留任何文件。
//

import AppKit
import Combine
import Foundation
import WebKit

@MainActor
final class ExplainerComposer: ObservableObject {

    static let shared = ExplainerComposer()

    struct Request {
        var board: ExplainerStoryboard.Board
        var title: String
        /// 页面画面来源；nil 时整屏/分区画面退化为文字卡片。
        var webView: WKWebView?
        var preset = "H.264 1080p"
        /// 旁白语言（zh-CN / en-US …）；nil = 按旁白文字判定。
        var language: String?
        /// 字幕烧进成片（v0.8.96 件 5）：字幕同时进工程文字轨，`.srt` 照旧另存。
        var captions = true
        var conversationID: UUID?
        /// 批量：每个来源一条成片（此时 board 只承载全局设定——片长与画布）。
        var sources: [ExplainerBatch.Source] = []
        /// 参数里显式给了 length / canvas：批量时盖过各来源分镜里的写法。
        var explicitLength: Int?
        var verticalOverride: Bool?
        /// 批量解析时被丢弃的条目（地址不合法 / 非 http(s)），进终态备注。
        var dropped: [String] = []

        var isBatch: Bool { !sources.isEmpty }
    }

    enum ComposerError: Error, LocalizedError {
        case noSegments
        case noVoice(String)
        /// 参数层面的问题（缺 storyboard / 不是 JSON / 没有有效段 / 批量来源不合法）。
        case invalid(String)

        /// 英文直出：只进工具回执与任务备注（给模型和测试看）。
        var errorDescription: String? {
            switch self {
            case .noSegments:
                "The storyboard has no segments with narration."
            case .noVoice(let language):
                SpeechFileWriterError.noVoice(language).errorDescription
            case .invalid(let message):
                message
            }
        }
    }

    struct SegmentInfo {
        var title: String
        var narration: String
        /// 画面类型说明（card / screenshot / section <selector>）。
        var visual: String
        var start: Double
        var duration: Double
        var narrationDuration: Double
        var image: String
        /// 这一段的旁白按句拆开（字幕一条一句，与 .srt 同序）。
        var sentences: [String]
    }

    private struct Record {
        var title: String
        var state = "running"
        var detail = ""
        var startedAt = Date()
        var finishedAt: Date?
        var folder: URL?
        var video: URL?
        var project: URL?
        var srt: URL?
        var voice: String?
        var error: String?
        var totalDuration = 0.0
        var segments: [SegmentInfo] = []
        var notes: [String] = []
        /// 批量：各来源的结果与 manifest.json 的位置（nil = 单条任务）。
        var sources: [ExplainerBatch.Outcome]?
        var manifest: URL?
        let flag = ExplainerCancelFlag()
    }

    private var records: [UUID: Record] = [:]
    /// 待执行/执行中的请求（含 webview，不能进 @Sendable 闭包——任务里按 id 取）。
    private var pending: [UUID: Request] = [:]
    private var order: [UUID] = []
    private var tasks: [UUID: Task<Void, Never>] = [:]

    /// 一个来源页面的加载上限（秒）。
    private static let pageTimeout: TimeInterval = 25
    /// 送进分镜生成的正文上限（字符）；再长的正文模型也用不上。
    private static let promptTextLimit = 9_000

    private init() {}

    // MARK: - 入口

    /// 同步做完所有"能立刻回错"的检查（空分镜、没有该语言的系统语音），然后起后台任务。
    func start(_ request: Request) -> Result<UUID, Error> {
        if request.isBatch { return startBatch(request) }
        let normalized = ExplainerStoryboard.normalize(request.board)
        guard !normalized.board.segments.isEmpty else { return .failure(ComposerError.noSegments) }
        let language = request.language
            ?? ExplainerStoryboard.detectLanguage(normalized.board.segments.map(\.narration).joined(separator: " "))
        guard SpeechFileWriter.pickVoice(language: language) != nil else {
            return .failure(ComposerError.noVoice(language))
        }
        let title = request.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let display = title.isEmpty ? "Explainer" : title
        // JobStore 的 id 就是对外的任务 id（台账、取消、终态备注都按它找回）。
        let id = JobStore.shared.start(title: display, kind: .media, detail: "narration",
                                       source: "explainer", conversationID: request.conversationID)
        records[id] = Record(title: display, detail: "narration", notes: normalized.notes)
        remember(id)
        var prepared = request
        prepared.board = normalized.board
        pending[id] = prepared
        tasks[id] = Task { [weak self] in
            await self?.compose(id: id, language: language)
        }
        return .success(id)
    }

    private func startBatch(_ request: Request) -> Result<UUID, Error> {
        let title = request.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let display = title.isEmpty ? "Batch" : title
        let detail = "batch · \(request.sources.count) sources"
        // 批量各源语言可能不同（没给 language 时按正文判定），语音检查放到每一源里做。
        let id = JobStore.shared.start(title: display, kind: .media, detail: detail,
                                       source: "explainerBatch", conversationID: request.conversationID)
        records[id] = Record(title: display, detail: detail,
                             sources: request.sources.map {
                                 ExplainerBatch.Outcome(url: $0.url.absoluteString, title: $0.title, state: "notStarted")
                             })
        remember(id)
        pending[id] = request
        tasks[id] = Task { [weak self] in
            await self?.composeBatch(id: id)
        }
        return .success(id)
    }

    /// 最近 40 条留在内存里供 explainerStatus 回看；更早的连任务句柄一起放掉。
    private func remember(_ id: UUID) {
        order.append(id)
        guard order.count > 40 else { return }
        let overflow = order.removeFirst()
        records[overflow] = nil
        tasks[overflow] = nil
        pending[overflow] = nil
    }

    /// 工具参数 / 桥请求体 → Request。storyboard 解析失败回可读原因（工具侧再包 `Error:`）；
    /// `length` / `canvas` 显式给了就盖过分镜里的写法。带 `sources` / `bookmarkFolder` /
    /// `openTabs` 任一参数 = 批量（顶层 `storyboard` 作为没带分镜的来源的共用分镜）。
    static func request(from args: [String: Any], webView: WKWebView?, conversationID: UUID?) -> Result<Request, ComposerError> {
        if args["sources"] != nil || args["bookmarkFolder"] != nil || args["openTabs"] != nil {
            return batchRequest(from: args, conversationID: conversationID)
        }
        guard let raw = args["storyboard"] else {
            return .failure(.invalid("Missing storyboard — pass {length: 30|60|90, canvas: \"16:9\"|\"9:16\", segments: [{title, narration, visual}]}"))
        }
        let board: ExplainerStoryboard.Board
        switch ExplainerStoryboard.parse(raw) {
        case .success(let parsed): board = parsed
        case .failure(.noObject): return .failure(.invalid("storyboard is not valid JSON (an object with a `segments` array)"))
        case .failure(.noSegments):
            return .failure(.invalid("storyboard has no segments with narration (each segment needs a `narration` string)"))
        }
        var request = Request(board: board, title: (args["title"] as? String) ?? "",
                              webView: webView, conversationID: conversationID)
        var lengthNumber: Int?
        if let number = args["length"] as? NSNumber, !(args["length"] is String) { lengthNumber = number.intValue }
        else if let text = args["length"] as? String { lengthNumber = Int(text) }
        if let lengthNumber {
            request.board.lengthSeconds = ExplainerStoryboard.nearestLength(lengthNumber)
            request.explicitLength = request.board.lengthSeconds
        }
        if let canvas = args["canvas"] as? String, !canvas.isEmpty {
            request.board.vertical = ExplainerStoryboard.isVertical(canvas)
            request.verticalOverride = request.board.vertical
        }
        if let preset = args["preset"] as? String, !preset.isEmpty { request.preset = preset }
        if let language = args["language"] as? String, !language.isEmpty { request.language = language }
        if let captions = args["captions"] as? Bool { request.captions = captions }
        request.title = request.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if request.title.isEmpty { request.title = "\(board.segments.count)-step explainer" }
        return .success(request)
    }

    private static func batchRequest(from args: [String: Any], conversationID: UUID?) -> Result<Request, ComposerError> {
        var board = ExplainerStoryboard.Board(segments: [], lengthSeconds: ExplainerStoryboard.Board.defaultLength, vertical: false)
        var request = Request(board: board, title: (args["title"] as? String) ?? "", webView: nil, conversationID: conversationID)
        if let number = args["length"] as? NSNumber, !(args["length"] is String) {
            board.lengthSeconds = ExplainerStoryboard.nearestLength(number.intValue)
            request.explicitLength = board.lengthSeconds
        } else if let text = args["length"] as? String, let number = Int(text) {
            board.lengthSeconds = ExplainerStoryboard.nearestLength(number)
            request.explicitLength = board.lengthSeconds
        }
        if let canvas = args["canvas"] as? String, !canvas.isEmpty {
            board.vertical = ExplainerStoryboard.isVertical(canvas)
            request.verticalOverride = board.vertical
        }
        request.board = board
        let shared = ExplainerBatch.storyboardText(args["storyboard"])
        switch ExplainerBatch.resolve(args: args, folderLeaves: bookmarkFolderLeaves(named:), openTabs: openTabCandidates) {
        case .failure(let error):
            return .failure(.invalid(error.errorDescription ?? "invalid batch"))
        case .success(let plan):
            request.sources = plan.sources.map { source in
                var source = source
                if source.storyboard == nil { source.storyboard = shared }
                return source
            }
            request.dropped = plan.dropped
        }
        if let preset = args["preset"] as? String, !preset.isEmpty { request.preset = preset }
        if let language = args["language"] as? String, !language.isEmpty { request.language = language }
        if let captions = args["captions"] as? Bool { request.captions = captions }
        request.title = request.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return .success(request)
    }

    /// 书签文件夹（按标题，大小写不敏感）里的全部书签（含子文件夹），保持顺序；nil = 没有这个文件夹。
    private static func bookmarkFolderLeaves(named name: String) -> [ExplainerBatch.Candidate]? {
        guard let store = AppState.live?.bookmarkStore else { return nil }
        guard !name.isEmpty,
              let folder = store.bookmarks.find(where: { $0.isFolder && $0.title.caseInsensitiveCompare(name) == .orderedSame })
        else { return nil }
        return folder.flattened().filter { $0.0.isLeaf }.map {
            ExplainerBatch.Candidate(title: $0.0.title, url: $0.0.url ?? "")
        }
    }

    /// 当前窗口的全部标签页（内部页在 resolve 里按非 http(s) 丢弃并记进 dropped）。
    private static func openTabCandidates() -> [ExplainerBatch.Candidate] {
        let tabs = TabSessionCoordinator.shared.activeTabManager?.tabs ?? []
        return tabs.compactMap { tab in
            guard let url = tab.browser.webView.url else { return nil }
            return ExplainerBatch.Candidate(title: tab.displayTitle, url: url.absoluteString)
        }
    }

    func cancel(_ id: UUID) {
        guard let record = records[id], record.state == "running" else { return }
        record.flag.cancel()
        tasks[id]?.cancel()
    }

    func status(id: UUID) -> [String: Any]? {
        guard let record = records[id] else { return nil }
        return Self.json(id: id, record: record)
    }

    func list(limit: Int = 10) -> [[String: Any]] {
        order.suffix(limit).reversed().compactMap { status(id: $0) }
    }

    /// 右键菜单 / 命令面板 / 工具菜单的入口：把"做一条讲解视频"交给 Agent——它读完页面后
    /// 调一次 `makeExplainer`。没有会话时提示先打开 Agent 面板（与"Agent 修图"同口径：
    /// 投递到最新注册的会话 deliveryTarget）。
    @discardableResult
    func handOffToAgent() -> Bool {
        let tab = TabSessionCoordinator.shared.activeTabManager?.selectedTab
        let title = tab?.displayTitle ?? ""
        let urlString = tab?.browser.webView.url?.absoluteString ?? ""
        guard let session = AgentScheduler.shared.deliveryTarget else {
            AgentBallPanel.shared.flashToast(String(localized: "Open the Agent panel once to start a session first"))
            return false
        }
        session.sendMessage(String(format: String(localized: "Make a 60-second explainer video of this page (%@). Read the page first, then call makeExplainer once with a storyboard of 4–8 segments (narration in my language, visuals from the page). Tell me where the files are when it finishes."), title.isEmpty ? urlString : title))
        NotificationCenter.default.post(name: .desireShowAgentPanel, object: nil)
        return true
    }

    /// 在 VideoPro 里打开这一条的工程，继续精剪（没有编辑器会话就开一个）。批量任务没有
    /// 单一工程——回 false（各源的 project.dtl 在 manifest 里）。
    func openInVideoPro(id: UUID) -> Bool {
        guard let project = records[id]?.project, FileManager.default.fileExists(atPath: project.path) else {
            return false
        }
        Task { @MainActor in
            guard let store = await VideoProCommands.openEditorIfNeeded() else { return }
            _ = await VideoProCommands.apply(["action": "load", "path": project.path], store: store)
        }
        return true
    }

    private static func json(id: UUID, record: Record) -> [String: Any] {
        var value: [String: Any] = [
            "id": id.uuidString, "title": record.title, "state": record.state, "detail": record.detail,
            "startedAt": ISO.string(from: record.startedAt),
            "totalDuration": record.totalDuration,
            "segments": record.segments.map { segment in
                ["title": segment.title, "narration": segment.narration, "visual": segment.visual,
                 "start": segment.start, "duration": segment.duration,
                 "narrationDuration": segment.narrationDuration, "image": segment.image,
                 "sentences": segment.sentences] as [String: Any]
            },
            "notes": record.notes,
        ]
        if let finishedAt = record.finishedAt { value["finishedAt"] = ISO.string(from: finishedAt) }
        if let folder = record.folder { value["folder"] = folder.path }
        if let video = record.video { value["video"] = video.path }
        if let project = record.project { value["project"] = project.path }
        if let srt = record.srt { value["srt"] = srt.path }
        if let voice = record.voice { value["voice"] = voice }
        if let error = record.error { value["error"] = error }
        if let manifest = record.manifest { value["manifest"] = manifest.path }
        if let sources = record.sources {
            value["batch"] = true
            value["sources"] = sources.map(Self.json(outcome:))
            value["counts"] = ["total": sources.count,
                               "done": sources.filter { $0.state == "done" }.count,
                               "failed": sources.filter { $0.state == "failed" }.count,
                               "notStarted": sources.filter { $0.state == "notStarted" }.count]
        }
        return value
    }

    private static func json(outcome: ExplainerBatch.Outcome) -> [String: Any] {
        var item: [String: Any] = ["url": outcome.url, "title": outcome.title, "state": outcome.state]
        if let error = outcome.error { item["error"] = error }
        if let storyboard = outcome.storyboard { item["storyboard"] = storyboard }
        if let video = outcome.video { item["video"] = video }
        if let project = outcome.project { item["project"] = project }
        if let srt = outcome.srt { item["srt"] = srt }
        if let folder = outcome.folder { item["folder"] = folder }
        if let duration = outcome.duration { item["duration"] = duration }
        if let segments = outcome.segments { item["segments"] = segments }
        if let prompt = outcome.usagePrompt { item["usagePrompt"] = prompt }
        if let completion = outcome.usageCompletion { item["usageCompletion"] = completion }
        if let model = outcome.model { item["model"] = model }
        return item
    }

    // MARK: - 单条任务

    private func compose(id: UUID, language: String) async {
        guard let record = records[id], let request = pending[id] else { return }
        defer { pending[id] = nil }
        let flag = record.flag
        let work = FileManager.default.temporaryDirectory
            .appendingPathComponent("desire-explainer-\(id.uuidString)", isDirectory: true)
        // 产物目录一旦建出来就归这条任务：失败/取消整目录删掉（不留 .partial，也不留半套素材）。
        var createdFolder: URL?
        defer {
            try? FileManager.default.removeItem(at: work)
            if records[id]?.state != "done", let createdFolder {
                try? FileManager.default.removeItem(at: createdFolder)
            }
        }
        func stage(_ text: String, _ progress: Double) {
            guard var current = records[id] else { return }
            current.detail = text
            records[id] = current
            JobStore.shared.update(id, detail: text, progress: progress)
        }
        do {
            let downloads = StorageRoot.downloadsDirectory
                ?? FileManager.default.temporaryDirectory
            let folder = FilePathing.uniqueURL(in: downloads, for: "Explainer_\(record.title)_\(Self.stamp())")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            createdFolder = folder
            let rendered = try await render(board: request.board, title: record.title, webView: request.webView,
                                            preset: request.preset, language: language,
                                            captions: request.captions, work: work,
                                            makeFolder: { _ in folder }, jobID: id,
                                            progressBase: 0.55, progressSpan: 0.4, flag: flag, stage: stage,
                                            storyboard: "supplied", usage: nil)

            // 台账 + 备注 + 通知
            var done = records[id] ?? record
            done.state = "done"
            done.finishedAt = Date()
            done.detail = rendered.detail
            done.folder = rendered.folder
            done.video = rendered.video
            done.project = rendered.project
            done.srt = rendered.srt
            done.voice = rendered.voice
            done.totalDuration = rendered.totalDuration
            done.segments = rendered.segmentInfo
            records[id] = done
            JobStore.shared.finish(id, state: .done, detail: done.detail, receipt: rendered.video.path, artifactURL: rendered.video.path)
            JobEventCenter.shared.recordExternalTerminal(
                externalID: id.uuidString, title: "Explainer video finished",
                body: "\(rendered.video.path) — \(request.board.segments.count) segments, \(Int(rendered.totalDuration.rounded())) s. "
                    + "Project to refine in VideoPro: \(rendered.project.path). "
                    + "Open it with editVideoPro {action:\"load\", path:<project>}.",
                tier: .routine, artifact: rendered.video.path)
        } catch {
            var failed = records[id] ?? record
            failed.finishedAt = Date()
            let cancelled = flag.isCancelled() || error is CancellationError
            if cancelled {
                failed.state = "cancelled"
                failed.detail = "cancelled"
                failed.error = "Cancelled."
                records[id] = failed
                JobStore.shared.finish(id, state: .cancelled, detail: "cancelled")
                JobEventCenter.shared.recordExternalTerminal(
                    externalID: id.uuidString, title: "Explainer video cancelled",
                    body: "The explainer job was cancelled; no files were kept.", tier: .routine)
                return
            }
            failed.state = "failed"
            failed.error = error.localizedDescription
            failed.detail = "failed: \(error.localizedDescription)"
            records[id] = failed
            JobStore.shared.finish(id, state: .failed, detail: failed.detail, error: failed.error)
            JobEventCenter.shared.recordExternalTerminal(
                externalID: id.uuidString, title: "Explainer video failed",
                body: error.localizedDescription, tier: .urgent)
        }
    }

    // MARK: - 批量

    private func composeBatch(id: UUID) async {
        guard let record = records[id], let request = pending[id] else { return }
        defer { pending[id] = nil }
        let flag = record.flag
        let total = request.sources.count
        var outcomes = record.sources ?? []
        guard outcomes.count == total else { return }
        let work = FileManager.default.temporaryDirectory
            .appendingPathComponent("desire-explainer-batch-\(id.uuidString)", isDirectory: true)
        var createdFolder: URL?
        var manifestURL: URL?
        defer {
            try? FileManager.default.removeItem(at: work)
            // 一条都没成（全败 / 一开始就取消）：批次目录整目录删掉——不留残件。
            if !outcomes.contains(where: { $0.state == "done" }), let createdFolder {
                try? FileManager.default.removeItem(at: createdFolder)
            }
        }
        func publish(_ detail: String, _ progress: Double) {
            guard var current = records[id] else { return }
            current.detail = detail
            current.sources = outcomes
            current.manifest = manifestURL
            records[id] = current
            JobStore.shared.update(id, detail: detail, progress: progress)
        }
        /// 批次目录：第一源走到"落素材"那一步才建（之前失败不留空目录）。
        func ensureFolder() throws -> URL {
            if let createdFolder { return createdFolder }
            let downloads = StorageRoot.downloadsDirectory
                ?? FileManager.default.temporaryDirectory
            let root = FilePathing.uniqueURL(in: downloads, for: "Explainer_\(record.title)_\(Self.stamp())")
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            createdFolder = root
            return root
        }
        func writeManifest() throws {
            guard let createdFolder else { return }
            let manifest = ExplainerBatch.Manifest(
                title: record.title, createdAt: ISO.string(from: Date()),
                state: ExplainerBatch.state(sources: outcomes, cancelled: flag.isCancelled()),
                sources: outcomes)
            let url = createdFolder.appendingPathComponent("manifest.json")
            try ExplainerBatch.encode(manifest).write(to: url, options: .atomic)
            manifestURL = url
        }

        // 串行：一源做完（或失败）再做下一源——每源都要吃满导出管线，并行只会互相拖慢。
        for (index, source) in request.sources.enumerated() {
            guard !flag.isCancelled() else { break }
            let position = "source \(index + 1)/\(total)"
            outcomes[index].state = "running"
            publish("\(position) · loading \(source.url.host ?? source.url.absoluteString)",
                    Double(index) / Double(total))
            let sourceWork = work.appendingPathComponent(String(format: "%02d", index + 1), isDirectory: true)
            var destination: URL?
            do {
                let rendered = try await renderSource(
                    source, request: request, work: sourceWork, flag: flag, jobID: id,
                    progressBase: Double(index) / Double(total), progressSpan: 1 / Double(total),
                    makeFolder: { title in
                        let root = try ensureFolder()
                        return root.appendingPathComponent(
                            ExplainerBatch.sourceFolderName(index: index, title: title), isDirectory: true)
                    },
                    stage: { text, progress in
                        publish("\(position) · \(text)", (Double(index) + progress) / Double(total))
                    })
                destination = rendered.folder
                outcomes[index] = ExplainerBatch.Outcome(
                    url: source.url.absoluteString, title: rendered.title, state: "done", storyboard: rendered.storyboard,
                    video: rendered.video.path, project: rendered.project.path, srt: rendered.srt.path,
                    folder: rendered.folder.path, duration: rendered.totalDuration, segments: rendered.segmentInfo.count,
                    usagePrompt: rendered.usage?.prompt, usageCompletion: rendered.usage?.completion, model: rendered.usage?.model)
            } catch {
                if let destination { try? FileManager.default.removeItem(at: destination) }
                if flag.isCancelled() || error is CancellationError {
                    outcomes[index].state = "cancelled"
                    outcomes[index].error = "Cancelled."
                } else {
                    outcomes[index].state = "failed"
                    outcomes[index].error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                }
            }
            try? FileManager.default.removeItem(at: sourceWork)
            // 每源落一次 manifest：中途被杀，已成的条目与失败原因也在盘上。
            try? writeManifest()
            guard !flag.isCancelled() else { break }
        }

        let cancelled = flag.isCancelled()
        let manifest = ExplainerBatch.Manifest(
            title: record.title, createdAt: ISO.string(from: Date()),
            state: ExplainerBatch.state(sources: outcomes, cancelled: cancelled), sources: outcomes)
        let done = outcomes.filter { $0.state == "done" }
        var final = records[id] ?? record
        final.finishedAt = Date()
        final.sources = outcomes
        final.folder = createdFolder
        final.manifest = manifestURL
        final.detail = ExplainerBatch.summary(manifest)
        let note = Self.batchNote(manifest, folder: createdFolder, dropped: request.dropped)
        let title = cancelled ? "Explainer batch cancelled"
            : (done.isEmpty ? "Explainer batch failed" : "Explainer batch finished")
        let tier: NotificationTier = done.count == total && !cancelled ? .routine : .urgent
        if cancelled {
            final.state = "cancelled"
            final.error = "Cancelled."
            records[id] = final
            JobStore.shared.finish(id, state: .cancelled, detail: final.detail)
        } else if done.isEmpty {
            let errors = outcomes.compactMap(\.error).prefix(3).joined(separator: " | ")
            final.state = "failed"
            final.error = errors
            records[id] = final
            JobStore.shared.finish(id, state: .failed, detail: final.detail, error: errors)
        } else {
            final.state = "done"
            records[id] = final
            JobStore.shared.finish(id, state: .done, detail: final.detail,
                                   receipt: manifestURL?.path ?? done.first?.video, artifactURL: createdFolder?.path)
        }
        // 通知带"打开文件夹"（批次目录没了就退回普通通知）。
        JobEventCenter.shared.recordExternalTerminal(
            externalID: id.uuidString, title: title, body: note, tier: tier, artifact: createdFolder?.path,
            notify: createdFolder.map { folder in
                { notificationTitle, body, notificationTier in
                    ProactiveNotificationStore.shared.deliverFolder(
                        title: notificationTitle, body: body, tier: notificationTier, folder: folder.path)
                }
            })
    }

    private static func batchNote(_ manifest: ExplainerBatch.Manifest, folder: URL?, dropped: [String]) -> String {
        var lines = [ExplainerBatch.summary(manifest) + "."]
        if let folder {
            lines.append("Folder: \(folder.path) — manifest.json lists every source; each source has its own subfolder "
                + "(mp4, .srt, project.dtl, narration.m4a, visuals).")
        }
        for (index, outcome) in manifest.sources.enumerated() {
            let name = outcome.title.isEmpty ? outcome.url : outcome.title
            switch outcome.state {
            case "done":
                let origin = outcome.storyboard == "generated" ? " [storyboard generated from the page]" : ""
                lines.append("\(index + 1). \(name) — \(outcome.video ?? "")\(origin)")
            case "failed":
                lines.append("\(index + 1). FAILED \(name) — \((outcome.error ?? "").prefix(200))")
            case "cancelled":
                lines.append("\(index + 1). cancelled \(name)")
            default:
                lines.append("\(index + 1). not started \(outcome.url)")
            }
        }
        if !dropped.isEmpty { lines.append("Dropped: " + dropped.joined(separator: "; ")) }
        return lines.joined(separator: "\n")
    }

    /// 一个来源的失败原因（英文直出，进 manifest 与任务备注）。
    private enum SourceError: Error, LocalizedError {
        /// 正文太短：登录墙 / 空壳页 / 纯交互页——不编内容，如实失败。
        case noBody
        /// 没有可用的模型档案：来源没带分镜时无法生成。
        case noModel
        case noVoice(String)
        case storyboard(String)

        var errorDescription: String? {
            switch self {
            case .noBody:
                "no body text on the page (login wall, empty or app-only page) and no storyboard was supplied"
            case .noModel:
                "no storyboard supplied and no model profile with an API key is available to generate one"
            case .noVoice(let language):
                SpeechFileWriterError.noVoice(language).errorDescription
            case .storyboard(let reason):
                "storyboard: " + reason
            }
        }
    }

    private struct StoryboardUsage {
        var prompt: Int
        var completion: Int
        var model: String?
    }

    private struct Rendered {
        var title: String
        /// supplied / generated
        var storyboard: String
        var usage: StoryboardUsage?
        var folder: URL
        var video: URL
        var project: URL
        var srt: URL
        var voice: String
        var totalDuration: Double
        var detail: String
        var segmentInfo: [SegmentInfo]
    }

    /// 一源：加载页面 → 取正文 → 分镜（自带或按正文生成）→ 成片。
    private func renderSource(_ source: ExplainerBatch.Source, request: Request, work: URL, flag: ExplainerCancelFlag,
                              jobID: UUID, progressBase: Double, progressSpan: Double,
                              makeFolder: (String) throws -> URL,
                              stage: (String, Double) -> Void) async throws -> Rendered {
        guard !flag.isCancelled() else { throw CancellationError() }
        let page = ExplainerPageLoader(vertical: request.verticalOverride ?? request.board.vertical)
        defer { page.close() }
        try await page.load(source.url, timeout: Self.pageTimeout)
        let pageText = try await page.readText()
        guard !flag.isCancelled() else { throw CancellationError() }
        guard pageText.text.count >= ExplainerBatch.minBodyChars else { throw SourceError.noBody }
        let title = Self.sourceTitle(source.title, pageTitle: pageText.title, url: source.url)

        var board: ExplainerStoryboard.Board
        var storyboardOrigin = "supplied"
        var usage: StoryboardUsage?
        if let raw = source.storyboard {
            switch ExplainerStoryboard.parse(raw) {
            case .success(let parsed): board = parsed
            case .failure: throw SourceError.storyboard("the supplied storyboard has no segments with narration")
            }
        } else {
            stage("storyboard", 0.1)
            guard let preference = AppState.live?.aiPreference, preference.hasAPIKey else { throw SourceError.noModel }
            let language = request.language ?? ExplainerStoryboard.detectLanguage(pageText.text)
            guard SpeechFileWriter.pickVoice(language: language) != nil else { throw SourceError.noVoice(language) }
            let (raw, used) = try await generateStoryboard(
                title: title, url: source.url, text: pageText.text, language: language,
                length: request.board.lengthSeconds, vertical: request.board.vertical,
                preference: preference, flag: flag)
            switch ExplainerStoryboard.parse(raw) {
            case .success(let parsed): board = parsed
            case .failure: throw SourceError.storyboard("the model returned no usable storyboard")
            }
            storyboardOrigin = "generated"
            usage = used
            if let used {
                // 旁路用量记到发起会话（没有活动会话时由 recordBypassUsage 自己丢弃）。
                AgentSessionStore.recordBypassUsage(kind: "explainer", prompt: used.prompt,
                                                    completion: used.completion, model: used.model)
            }
        }
        if let length = request.explicitLength { board.lengthSeconds = length }
        if let override = request.verticalOverride { board.vertical = override }
        page.resize(vertical: board.vertical)
        return try await render(board: board, title: title, webView: page.webView, preset: request.preset,
                                language: request.language ?? ExplainerStoryboard.detectLanguage(
                                    board.segments.map(\.narration).joined(separator: " ")),
                                captions: request.captions,
                                work: work, makeFolder: makeFolder, jobID: jobID,
                                progressBase: progressBase, progressSpan: progressSpan, flag: flag, stage: stage,
                                storyboard: storyboardOrigin, usage: usage)
    }

    /// 来源标题：显式给的 > 页面 <title> > 主机名。
    private static func sourceTitle(_ explicit: String, pageTitle: String, url: URL) -> String {
        if !explicit.isEmpty { return explicit }
        let trimmed = pageTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return String(trimmed.prefix(80)) }
        return url.host ?? url.absoluteString
    }

    /// 分镜生成的 system 提示。标记 `EXPLAINER-STORYBOARD` 供评估夹具识别（E71）。
    private static let storyboardPrompt = """
        You turn a web page into the storyboard of a short narrated explainer video.
        Reply with a JSON object only — no prose before or after, no code fence:
        {"length": <30|60|90>, "canvas": "16:9"|"9:16", "segments": [{"title": "...", "narration": "...", "visual": "screenshot"}]}
        visual is one of "screenshot" (the page as shown), {"section": "<css selector of an element that exists on the page>"} (a cropped part of the page) or {"card": ["bullet", "..."]} (a text card).
        Rules: 4–8 segments; the narrations read back-to-back must fill about the requested length (about 2.5 words per second in English, about 4 characters per second in Chinese, Japanese and Korean); each narration is one or two spoken sentences, never a list of bullets; hook in the first segment and conclude in the last; write every title and narration in the requested language; prefer page visuals over cards and use selectors only for elements you can see in the page.
        """

    /// 按页面正文让旁路档案写一份分镜（最多两遍：第一遍不是可用 JSON 就重写一次）。
    /// 两遍的用量累加上报——重写也是花用户的钱。
    private func generateStoryboard(title: String, url: URL, text: String, language: String, length: Int,
                                    vertical: Bool, preference: AgentPreferenceStore,
                                    flag: ExplainerCancelFlag) async throws -> (String, StoryboardUsage?) {
        let user = """
            EXPLAINER-STORYBOARD
            Length: \(length) seconds
            Canvas: \(vertical ? "9:16" : "16:9")
            Language: \(language)
            Page title: \(title)
            Page URL: \(url.absoluteString)
            Page text:
            \(String(text.prefix(Self.promptTextLimit)))
            """
        var usage: StoryboardUsage?
        for _ in 0..<2 {
            let raw = await MemoryExtractor.collectText(preference: preference, system: Self.storyboardPrompt,
                                                        user: user, onUsage: { prompt, completion, model in
                if var total = usage {
                    total.prompt += prompt
                    total.completion += completion
                    total.model = model ?? total.model
                    usage = total
                } else {
                    usage = StoryboardUsage(prompt: prompt, completion: completion, model: model)
                }
            })
            guard !flag.isCancelled() else { throw CancellationError() }
            if case .success = ExplainerStoryboard.parse(raw) { return (raw, usage) }
        }
        throw SourceError.storyboard("the model returned no usable storyboard")
    }

    // MARK: - 成片

    private static func stamp() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd_HHmmss"
        return formatter.string(from: Date())
    }

    /// 一条成片的全过程：旁白 → 画面 → 素材搬进产物目录 → 工程 → 字幕 → 导出。
    /// 单条任务与批量的每一源都走它；`stage` 的进度是一条片内的 0…1，`makeFolder` 在
    /// 素材齐了之后才建产物目录（之前失败不留空目录），入参是清洗过的文件名。
    private func render(board: ExplainerStoryboard.Board, title: String, webView: WKWebView?, preset name: String,
                        language: String, captions: Bool, work: URL, makeFolder: (String) throws -> URL,
                        jobID: UUID, progressBase: Double, progressSpan: Double, flag: ExplainerCancelFlag,
                        stage: (String, Double) -> Void, storyboard: String, usage: StoryboardUsage?) async throws -> Rendered {
        var canvas = board.vertical ? TimelineCore.Canvas.vertical : .hd1080
        canvas.background = "#141418"
        try FileManager.default.createDirectory(at: work.appendingPathComponent("visuals"), withIntermediateDirectories: true)

        // ① 旁白：逐句合成 → 句级实测时长 → 一条音轨（段间留白）
        let sentences = board.segments.map { ExplainerStoryboard.sentences(in: $0.narration) }
        stage("narration · \(sentences.flatMap { $0 }.count) lines", 0.05)
        let narration = try await SpeechFileWriter.narrate(
            segments: sentences, language: language, gap: ExplainerStoryboard.Board.gapSeconds,
            output: work.appendingPathComponent("narration.m4a"), isCancelled: { flag.isCancelled() })
        guard !flag.isCancelled() else { throw CancellationError() }

        // ② 画面
        stage("visuals · 0/\(board.segments.count)", 0.35)
        var images: [URL] = []
        var labels: [String] = []
        for (index, segment) in board.segments.enumerated() {
            guard !flag.isCancelled() else { throw CancellationError() }
            let (image, label) = try await visual(for: segment, webView: webView, canvas: canvas)
            let url = work.appendingPathComponent("visuals/seg-\(String(format: "%02d", index + 1)).png")
            try ScreenshotCapture.writePNG(image, to: url)
            images.append(url)
            labels.append(label)
            stage("visuals · \(index + 1)/\(board.segments.count)", 0.35 + Double(index + 1) / Double(max(1, board.segments.count)) * 0.1)
        }

        // ③ 产物目录，素材先搬进去——**工程引用最终路径**（曾把临时目录写进
        //    project.dtl，任务一收尾临时目录被清，工程就再也打不开了）。
        stage("timeline", 0.5)
        let folder = try makeFolder(FilePathing.sanitizeFileName(title))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let visualsFolder = folder.appendingPathComponent("visuals", isDirectory: true)
        try FileManager.default.moveItem(at: work.appendingPathComponent("visuals"), to: visualsFolder)
        let narrationURL = folder.appendingPathComponent("narration.m4a")
        try FileManager.default.moveItem(at: narration.url, to: narrationURL)
        images = images.map { visualsFolder.appendingPathComponent($0.lastPathComponent) }

        let placements = ExplainerStoryboard.placements(
            narrationDurations: narration.lineDurations.map { $0.reduce(0, +) },
            gap: ExplainerStoryboard.Board.gapSeconds)
        // 字幕先算出来：进工程文字轨（导出时烧进成片），.srt 仍另存一份。
        let cues = ExplainerStoryboard.cues(board: board, sentenceDurations: narration.lineDurations,
                                            gap: ExplainerStoryboard.Board.gapSeconds)
        let project = buildProject(board: board, images: images, placements: placements,
                                   narrationURL: narrationURL, narrationDuration: narration.totalDuration,
                                   canvas: canvas, title: title,
                                   cues: cues, captions: captions)
        let baseName = FilePathing.sanitizeFileName(title)
        let srt = folder.appendingPathComponent(baseName + ".srt")
        try ExplainerStoryboard.srt(cues).write(to: srt, atomically: true, encoding: .utf8)

        // ④ 导出（预设；响度由导出管线两遍归一到 -16 LU）
        stage("export", 0.55)
        let video = folder.appendingPathComponent(baseName + ".mp4")
        let preset = VideoExportPresetStore.shared.preset(named: name)?.clamped() ?? .builtins[0].clamped()
        let progressBox = ExplainerProgressBox(last: -1.0)
        try await VideoExportEngine.export(project: project, preset: preset, destination: video) { value in
            // 5% 一档：JobStore 每次更新都会触发落盘。
            let snapped = (value * 20).rounded() / 20
            guard progressBox.swapIfChanged(snapped) else { return }
            Task { @MainActor in JobStore.shared.update(jobID, progress: progressBase + snapped * progressSpan) }
        }
        guard !flag.isCancelled(), FileManager.default.fileExists(atPath: video.path) else {
            throw CancellationError()
        }
        let projectURL = folder.appendingPathComponent("project.dtl")
        try JSONEncoder().encode(project).write(to: projectURL, options: .atomic)

        let segmentInfo = zip(board.segments.indices, labels).map { index, label in
            let narrationDuration = narration.lineDurations.indices.contains(index)
                ? narration.lineDurations[index].reduce(0, +) : 0
            return SegmentInfo(title: board.segments[index].title, narration: board.segments[index].narration,
                               visual: label, start: placements[index].start, duration: placements[index].duration,
                               narrationDuration: narrationDuration, image: images[index].lastPathComponent,
                               sentences: index < sentences.count ? sentences[index] : [])
        }
        return Rendered(title: title, storyboard: storyboard, usage: usage, folder: folder, video: video,
                        project: projectURL, srt: srt, voice: narration.voice, totalDuration: narration.totalDuration,
                        detail: "\(board.segments.count) segments · \(Int(narration.totalDuration.rounded())) s",
                        segmentInfo: segmentInfo)
    }

    // MARK: - 画面

    /// 分区裁剪 / 整屏快照 / 文字卡片。没有页面或选择器找不到时退化为文字卡片（label 里说明）。
    private func visual(for segment: ExplainerStoryboard.Segment, webView: WKWebView?,
                        canvas: TimelineCore.Canvas) async throws -> (NSImage, String) {
        switch segment.visual {
        case .card(let bullets):
            return (try await card(segment, bullets: bullets, width: canvas.width), "card")
        case .screenshot:
            guard let webView else {
                return (try await card(segment, bullets: [], width: canvas.width), "card (no page to screenshot)")
            }
            return (try await webView.takeSnapshot(configuration: nil), "screenshot")
        case .section(let selector):
            guard let webView else {
                return (try await card(segment, bullets: [], width: canvas.width), "card (no page to crop)")
            }
            if let image = try await section(webView, selector: selector) {
                return (image, "section \(selector)")
            }
            return (try await card(segment, bullets: [], width: canvas.width), "card (selector not found: \(selector))")
        }
    }

    /// 文字卡片走白板的 note 块离屏渲染（与 whiteboard 工具自检同一条路）。
    private func card(_ segment: ExplainerStoryboard.Segment, bullets: [String], width: Int) async throws -> NSImage {
        let points = bullets.isEmpty
            ? Array(ExplainerStoryboard.sentences(in: segment.narration).prefix(5))
            : bullets
        let content = points.map { "- \($0)" }.joined(separator: "\n\n")
        let spec = WhiteboardSpec(title: segment.title, blocks: [
            WhiteboardBlock(type: WhiteboardBlock.Kind.note, title: segment.title, content: content),
        ])
        return try await BoardRenderService.shared.render(spec, width: CGFloat(width)).image
    }

    /// 页面分区：按选择器取元素矩形（滚动到可见），裁出视口坐标里那一块。
    private func section(_ webView: WKWebView, selector: String) async throws -> NSImage? {
        let quoted = (try? JSONSerialization.data(withJSONObject: [selector]))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
        let body = """
            const sel = \(quoted)[0];
            try {
                const el = document.querySelector(sel);
                if (!el) return null;
                el.scrollIntoView({block: "center", inline: "nearest"});
                const r = el.getBoundingClientRect();
                return {x: r.x, y: r.y, w: r.width, h: r.height};
            } catch (e) { return null; }
            """
        guard let raw = try? await webView.callAsyncJavaScript(body, arguments: [:], in: nil, contentWorld: .page),
              let rect = raw as? [String: Any],
              let x = (rect["x"] as? NSNumber)?.doubleValue,
              let y = (rect["y"] as? NSNumber)?.doubleValue,
              let w = (rect["w"] as? NSNumber)?.doubleValue,
              let h = (rect["h"] as? NSNumber)?.doubleValue,
              w > 1, h > 1 else {
            return nil
        }
        // getBoundingClientRect 是视口 CSS px；快照矩形是视图坐标——pageZoom 换算并钳到可见区。
        let zoom = CGFloat(webView.pageZoom)
        let bounds = webView.bounds.size
        let frame = CGRect(x: max(0, CGFloat(x) * zoom), y: max(0, CGFloat(y) * zoom),
                           width: min(CGFloat(w) * zoom, bounds.width),
                           height: min(CGFloat(h) * zoom, bounds.height))
        let configuration = WKSnapshotConfiguration()
        configuration.rect = frame
        configuration.afterScreenUpdates = true
        return try await webView.takeSnapshot(configuration: configuration)
    }

    // MARK: - 工程

    private func buildProject(board: ExplainerStoryboard.Board, images: [URL], placements: [ExplainerStoryboard.Placement],
                              narrationURL: URL, narrationDuration: Double,
                              canvas: TimelineCore.Canvas, title: String,
                              cues: [ExplainerStoryboard.Cue], captions: Bool) -> TimelineCore.Project {
        var project = TimelineCore.Project()
        project.title = title
        project.canvas = canvas
        project.loudnessTarget = -16
        guard let videoTrack = project.tracks.first(where: { $0.kind == .video })?.id,
              let audioTrack = project.tracks.first(where: { $0.kind == .audio })?.id else {
            return project
        }
        for (index, segment) in board.segments.enumerated()
        where index < images.count && index < placements.count {
            let clip = TimelineCore.Clip(start: placements[index].start, duration: placements[index].duration,
                                         sourceURL: images[index], label: segment.title, fit: .fit, isStill: true)
            project = TimelineCore.upsertClip(project, trackID: videoTrack, clip: clip) ?? project
        }
        let audio = TimelineCore.Clip(start: 0, duration: narrationDuration,
                                      sourceURL: narrationURL, label: "Narration")
        project = TimelineCore.upsertClip(project, trackID: audioTrack, clip: audio) ?? project
        // 字幕（v0.8.96 件 5）：进文字轨 → 导出时烧进成片；`.srt` 仍另存。
        if captions, !cues.isEmpty,
           let textTrack = project.tracks.first(where: { $0.kind == .text })?.id {
            let style = TimelineCore.TitleStyle.applying(preset: .subtitle, to: nil)
            for cue in cues {
                var clip = TimelineCore.Clip(start: cue.start,
                                             duration: max(0.2, cue.end - cue.start),
                                             sourceURL: nil,
                                             label: String(cue.text.prefix(12))
                                                 .replacingOccurrences(of: "\n", with: " "),
                                             text: cue.text)
                clip.titleStyle = style
                project = TimelineCore.upsertClip(project, trackID: textTrack, clip: clip) ?? project
            }
        }
        return project
    }
}

/// 取消标志：落盘在后台线程里跑，那里读不到 `Task.isCancelled`——用一把锁的标志位。
private nonisolated final class ExplainerCancelFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }

    func isCancelled() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }
}

/// 导出进度的 5% 去重（回调来自导出线程）。
private nonisolated final class ExplainerProgressBox: @unchecked Sendable {
    private let lock = NSLock()
    private var last: Double

    init(last: Double) {
        self.last = last
    }

    /// 值变了才回 true（调用方再去主线程更新台账）。
    func swapIfChanged(_ value: Double) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard abs(value - last) >= 0.049 else { return false }
        last = value
        return true
    }
}
