import AppKit
import Combine
import os
import SwiftUI
// `@preconcurrency`: UNUserNotificationCenter is thread-safe but predates
// Sendable annotations, which trips strict-concurrency captures.
@preconcurrency import UserNotifications

@MainActor
class DownloadStore: ObservableObject {
    /// The app's primary store instance — the automation bridge reads this
    /// (multiple instances may exist; in-flight state lives only here).
    static private(set) weak var live: DownloadStore?

    @Published var downloads: [DownloadItem] = []
    @Published private(set) var downloadFolder: URL
    @Published var groupingMode: GroupingMode = .date
    @Published var fileTypeFilter: DownloadItem.FileType? = nil
    /// 状态过滤（v0.8.25）：与类型过滤叠加，分组视图与搜索都以此为可见集。
    @Published var statusFilter: DownloadStatusFilter = .all
    /// 类型 + 状态过滤后的可见行（v0.8.25，统一口径）。
    func visibleDownloads() -> [DownloadItem] {
        downloads.filter { item in
            (fileTypeFilter == nil || item.fileType == fileTypeFilter)
                && DownloadFilterCore.matchesStatus(statusFilter, state: item.state.rawValue,
                                                    isPaused: item.isPaused)
        }
    }

    private var accessedURL: URL?
    private let bookmarkKey = "desire.downloadFolder.bookmark"
    private let historyKey = "desire.downloadHistory"
    /// 跨重启续传的 resumeData 落盘目录（v0.8.80）：只存 URLSession 的
    /// resumeData（几 KB 的占位信息，引用系统临时文件），不是文件本体。
    private static var resumeDirectory: URL {
        let dir = StorageRoot.directory.appendingPathComponent("download-resume", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
    private static func resumeFile(_ id: UUID) -> URL {
        resumeFileURL(id)
    }
    /// nonisolated：退出时 resumeData 由 URLSession 回调线程直接落盘，
    /// 不能再 hop 回主线程（主线程正等在 DispatchGroup 上）。
    nonisolated private static func resumeFileURL(_ id: UUID) -> URL {
        let dir = StorageRoot.directory.appendingPathComponent("download-resume", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("\(id.uuidString).resume")
    }
    /// Rust 引擎的临时下载路径（跨重启稳定，续传依赖它）。
    private static func rustTempPath(_ id: UUID) -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("desire-download-\(id.uuidString).tmp")
    }
    /// Rust 引擎的续传检查点（暂停时写，完成/取消/删除时清）。
    private static func checkpointFile(_ id: UUID) -> URL {
        resumeDirectory.appendingPathComponent("\(id.uuidString).json")
    }
    /// Active URLSession download tasks keyed by DownloadItem.id, so
    /// pause/resume can actually suspend/resume the network transfer.
    private var activeTasks: [UUID: URLSessionDownloadTask] = [:]
    /// Rust 下载引擎的句柄（v0.8.97）；暂停/恢复/取消走控制行。
    private var rustDownloads: [UUID: SidecarClient.Service] = [:]
    /// 引擎启动失败一次后，本进程不再尝试（回退 URLSession）。
    private var rustEngineDisabled = false
    /// Rust 在跑行的检查点写盘节流（v0.9.13 ①-1）：重启后靠它续传。
    private var lastRustCheckpointWrite: [UUID: Date] = [:]
    /// Rust 行的资源验证器（v0.9.14 ①-2）：HEAD 读一次，写进检查点。
    private var rustValidators: [UUID: DownloadBoundaryCore.Validator] = [:]
    /// 本进程新建的下载行（启动自动续扫必须跳过它们）。
    private var startedThisSession = Set<UUID>()
    /// 活动行台账落盘节流（v0.9.13 ①-1）：退出后要能恢复在跑行。
    private var lastActiveHistorySave = Date.distantPast
    /// Store-owned session: the completion-handler download API only
    /// reports at the END of a transfer (restarted downloads sat frozen at
    /// 0 bytes), so progress flows through the delegate instead.
    /// 本地代理起停会把它置空：进行中的任务留在旧 session 上跑完，新任务用新代理。
    private var cachedStoreSession: URLSession?
    private var storeSession: URLSession {
        if let cachedStoreSession { return cachedStoreSession }
        let session = URLSession(configuration: {
            let c = URLSessionConfiguration.default
            ProxyEnvironment.apply(to: c)
            return c
        }(), delegate: StoreDownloadDelegate(store: self), delegateQueue: nil)
        cachedStoreSession = session
        return session
    }
    private var proxyObserver: NSObjectProtocol?
    /// Resume requests parked because the webview's checkpoint data had not
    /// arrived yet: pausing a webview download cancels it and the resume
    /// data is delivered asynchronously — resuming with a nil checkpoint
    /// strands the row (unpaused, nothing transferring).
    @Published private(set) var pendingResumeIDs: Set<UUID> = []
    /// Low Power：只恢复"因低电量被我们暂停"的行，不碰用户手动暂停的。
    private var powerObserver: NSObjectProtocol?
    /// 并发名额释放通知（URLSession 行没有 WebView 的 observer，这里统一回泵）。
    private var slotObserver: NSObjectProtocol?
    private var lowPowerPaused: Set<UUID> = []
    private var lastLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled

    enum GroupingMode: String, CaseIterable {
        case date, fileType, status
    }

    var hasActive: Bool { downloads.contains { $0.state == .inProgress && !$0.isPaused } }
    var activeCount: Int { downloads.filter { $0.state == .inProgress && !$0.isPaused }.count }
    var pausedCount: Int { downloads.filter { $0.isPaused && !$0.isQueued }.count }
    /// 失败行数（v0.8.25，状态条与过滤菜单用）。
    var failedCount: Int { downloads.filter { $0.state == .failed }.count }

    init() {
        conflictPolicyRaw = AppPrefs.defaults.string(forKey: "download.conflictPolicy")
            ?? ConflictPolicy.rename.rawValue
        downloadFolder = DownloadStore.defaultDownloadsURL()
        if let custom = DownloadStore.resolveBookmarkedFolder(bookmarkKey: bookmarkKey) {
            downloadFolder = custom.url
            if custom.url.startAccessingSecurityScopedResource() {
                accessedURL = custom.url
            }
        }
        loadHistory()
        installPowerPolicy()
        // v0.9.13 ①-1：上次退出时仍在跑的直连/Rust 行在启动后自动续；
        // 人工暂停/排队行不动，WebKit 行明确标中断（没有进程外断点）。
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(800))
            self?.autoResumeInterruptedRows()
        }
        // 下载时段窗口（v0.8.81 批 5）：窗口一开就放行排队项；没有窗口时
        // resumeQueuedIfPossible 立刻返回（不产生额外网络/状态写）。
        Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                guard let self, !Task.isCancelled else { return }
                self.resumeQueuedIfPossible()
            }
        }
        slotObserver = NotificationCenter.default.addObserver(
            forName: .downloadSlotFreed, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.resumeQueuedIfPossible() }
        }
        proxyObserver = NotificationCenter.default.addObserver(
            forName: .localProxyDidChange, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.cachedStoreSession = nil }
        }
        DownloadStore.live = self
    }

    /// 低电量暂停/恢复（v0.8.0）：默认开，设置里可关。
    private func installPowerPolicy() {
        guard powerObserver == nil else { return }
        lastLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        powerObserver = NotificationCenter.default.addObserver(
            forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.applyPowerState() }
        }
        if lastLowPower {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(2))
                self?.applyPowerState(force: true)
            }
        }
    }

    private func applyPowerState(force: Bool = false) {
        let low = ProcessInfo.processInfo.isLowPowerModeEnabled
        if !force && low == lastLowPower { return }
        lastLowPower = low
        let pauseEnabled = AppPrefs.defaults
            .object(forKey: "downloads.pauseOnLowPower") as? Bool ?? true
        guard pauseEnabled else { return }
        if low {
            for item in downloads where item.state == .inProgress && !item.isPaused {
                lowPowerPaused.insert(item.id)
                pause(id: item.id)
            }
        } else {
            let ids = lowPowerPaused
            lowPowerPaused.removeAll()
            for id in ids { resume(id: id) }
        }
    }

    /// 高危下载类型（0.2.15 加固）：安装器/可执行脚本/磁盘镜像——页面
    /// 自动发起这类下载前必须经过用户确认（见 WebView 的
    /// navigationResponse 决策点）。扩展名优先，MIME 兜底。
    static func isDangerousType(_ response: URLResponse) -> Bool {
        let dangerousExtensions: Set<String> = [
            "dmg", "pkg", "mpkg", "app", "deb", "rpm", "iso", "img", "hdim",
            "sh", "zsh", "bash", "command", "tool", "terminal", "scpt",
            "applescript", "workflow", "jar", "exe", "msi", "bat", "cmd",
            "ps1", "vbs", "reg",
        ]
        if let name = response.suggestedFilename ?? response.url?.lastPathComponent {
            let ext = (name as NSString).pathExtension.lowercased()
            if dangerousExtensions.contains(ext) { return true }
        }
        let dangerousMIMEs: Set<String> = [
            "application/x-apple-diskimage", "application/x-msdownload",
            "application/x-ms-installer", "application/vnd.apple.installer+xml",
            "application/x-sh", "application/x-bsh", "application/java-archive",
        ]
        if let mime = response.mimeType?.lowercased(), dangerousMIMEs.contains(mime) {
            return true
        }
        return false
    }

    private static func defaultDownloadsURL() -> URL {
        StorageRoot.downloadsDirectory
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Downloads")
    }

    private static func resolveBookmarkedFolder(bookmarkKey: String) -> (url: URL, data: Data)? {
        guard let data = AppPrefs.defaults.data(forKey: bookmarkKey) else { return nil }
        var stale = false
        guard let url = try? URL(
            resolvingBookmarkData: data,
            options: [.withSecurityScope],
            relativeTo: nil,
            bookmarkDataIsStale: &stale
        ) else { return nil }
        if stale {
            if let refreshed = try? url.bookmarkData(options: [.withSecurityScope]) {
                AppPrefs.defaults.set(refreshed, forKey: bookmarkKey)
            }
        }
        return (url, data)
    }

    @discardableResult
    func chooseDownloadFolder() -> Bool {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = downloadFolder
        panel.prompt = "选择"
        guard panel.runModal() == .OK, let url = panel.url else { return false }

        if url.startAccessingSecurityScopedResource() {
            if let data = try? url.bookmarkData(options: [.withSecurityScope]) {
                AppPrefs.defaults.set(data, forKey: bookmarkKey)
            }
            accessedURL?.stopAccessingSecurityScopedResource()
            accessedURL = url
        }
        downloadFolder = url
        return true
    }

    func resetToDefaultFolder() {
        accessedURL?.stopAccessingSecurityScopedResource()
        accessedURL = nil
        AppPrefs.defaults.removeObject(forKey: bookmarkKey)
        downloadFolder = DownloadStore.defaultDownloadsURL()
    }

    /// 文件名冲突策略（对齐 Chrome/Safari 的"下载重复文件时"设置）。
    enum ConflictPolicy: String, CaseIterable {
        case rename   // 追加 " 2"、" 3"（默认——此前唯一行为）
        case replace  // 覆盖旧文件
        case ask      // 每次询问
    }

    @Published var conflictPolicyRaw: String {
        didSet { AppPrefs.defaults.set(conflictPolicyRaw, forKey: "download.conflictPolicy") }
    }

    var conflictPolicy: ConflictPolicy {
        get { ConflictPolicy(rawValue: conflictPolicyRaw) ?? .rename }
        set { conflictPolicyRaw = newValue.rawValue }
    }

    /// 目标解析（按策略）：rename/ask 都先给"不撞"的名字（ask 若用户在
    /// 询问条里选了替换，DestinationResolver 再换回原名）；replace 直接原名。
    /// filename 恒过 FilePathing.sanitizeFileName——远端可控的
    /// Content-Disposition 名字不允许穿越出下载目录（0.7.4 安全轮）。
    func resolveDestination(for filename: String) -> URL {
        let safe = FilePathing.sanitizeFileName(filename)
        switch conflictPolicy {
        case .replace:
            return downloadFolder.appendingPathComponent(safe)
        case .rename, .ask:
            return FilePathing.uniqueURL(in: downloadFolder, for: safe)
        }
    }

    func uniqueURL(for filename: String) -> URL {
        FilePathing.uniqueURL(in: downloadFolder, for: filename)
    }

    /// 完成行内存上限（0.3.4）：列表是展示用历史，超限裁掉最旧的完成
    /// 行（进行中/暂停行永不裁）。持久化不受影响。
    private static let completedRowCap = 100

    @discardableResult
    func add(item: DownloadItem) -> UUID {
        let id = item.id
        // 本进程新建的行不能被启动恢复误判为“上次退出时的在跑行”——
        // 800ms 自动续扫如果恰好落在新任务注册传输之前，会把它标失败。
        startedThisSession.insert(id)
        // 磁盘空间卫士（v0.8.20 基础件 4）：剩余空间低于阈值 → 新任务
        // 直接标失败（条目仍入列表可见），防止写满卷。
        if let free = Self.freeDiskBytes(in: downloadFolder),
           free < Self.minFreeBytes {
            ProactiveNotificationStore.shared.deliver(
                title: String(localized: "Download paused: low disk space"),
                body: String(localized: "Less than \(Self.minFreeBytes / 1_000_000_000)GB free — clean up and retry."),
                tier: .routine)
            BridgeEventBus.shared.publish("downloadStarted", [
                "id": id.uuidString, "file": item.filename,
                "source": item.sourceURL?.absoluteString ?? "",
            ])
            return id
        }
        downloads.insert(item, at: 0)
        trimCompletedRows()
        syncDockBadge()
        // Single funnel for every new row (webview + URLSession paths).
        BridgeEventBus.shared.publish("downloadStarted", [
            "id": id.uuidString, "file": item.filename, "source": item.sourceURL?.absoluteString ?? "",
        ])
        return id
    }

    private func trimCompletedRows() {
        // R2-19：failed 也是终态——此前只裁 completed，离线批量下载留下的
        // 数百条失败行永久驻留内存+磁盘（completedRowCap 对它不生效）。
        let terminal = downloads.filter { $0.state == .completed || $0.state == .failed }
        guard terminal.count > Self.completedRowCap else { return }
        let victims = Set(terminal.suffix(terminal.count - Self.completedRowCap).map(\.id))
        downloads.removeAll { victims.contains($0.id) }
    }

    func setDestination(id: UUID, filename: String, fileURL: URL, totalBytes: Int64) {
        guard let i = downloads.firstIndex(where: { $0.id == id }) else { return }
        downloads[i].filename = filename
        downloads[i].fileURL = fileURL
        downloads[i].totalBytes = totalBytes
    }

    func updateProgress(id: UUID, totalBytes: Int64, downloadedBytes: Int64) {
        guard let i = downloads.firstIndex(where: { $0.id == id }) else { return }
        // PERF-3：KVO/代理回调可能每秒数百次，每次都写 @Published 数组会触发
        // 全 app 重绘风暴（WebView representable 也观察本 store）——节流到
        // 150ms 一拍；终值（含未知总长的完成事件）不节流。速度按两次"接受
        // 的采样"间均值算，精度足够。
        let now = Date()
        let isFinal = totalBytes > 0 && downloadedBytes >= totalBytes
        if !isFinal, now.timeIntervalSince(downloads[i].lastUpdateTime) < 0.15 { return }
        let elapsed = now.timeIntervalSince(downloads[i].lastUpdateTime)
        let oldBytes = downloads[i].downloadedBytes
        let newSpeed = elapsed > 0 ? Int64(Double(downloadedBytes - oldBytes) / elapsed) : downloads[i].speed

        downloads[i].totalBytes = totalBytes
        downloads[i].downloadedBytes = downloadedBytes
        downloads[i].speed = max(0, newSpeed)
        downloads[i].lastUpdateTime = now
        maybeSaveActiveHistory()
    }

    /// 活动行每 2 秒落一次台账（进度回调本来很密，不能每拍都写）。
    private func maybeSaveActiveHistory() {
        let now = Date()
        guard now.timeIntervalSince(lastActiveHistorySave) >= 2 else { return }
        lastActiveHistorySave = now
        saveHistory()
    }

    /// 退出前强制落一次活动行（桥/⌘Q 同一路径）。
    func flushActiveHistory() {
        lastActiveHistorySave = Date()
        saveHistory()
    }

    /// 退出前为 URLSession 在跑行补一份 resumeData（v0.9.14 ①-2）。
    /// 崩溃无法保证，但正常退出/桥退出能带偏移续传；最多等 2 秒，
    /// 服务器不给 resumeData 时下次启动走 Range/从头（`DownloadBoundaryCore`）。
    func prepareForTermination() {
        let group = DispatchGroup()
        for item in downloads where item.state == .inProgress
            && !item.isPaused && !item.isPrivate
            && item.engine == .some(.directHTTP) {
            guard let task = activeTasks[item.id] else { continue }
            let id = item.id
            let file = Self.resumeFileURL(id)
            group.enter()
            task.cancel(byProducingResumeData: { data in
                if let data, !data.isEmpty {
                    try? data.write(to: file, options: .atomic)
                } else {
                    try? FileManager.default.removeItem(at: file)
                }
                group.leave()
            })
        }
        _ = group.wait(timeout: .now() + 2)
        flushActiveHistory()
    }

    func pause(id: UUID) {
        guard let i = downloads.firstIndex(where: { $0.id == id }), downloads[i].state == .inProgress else { return }
        guard !downloads[i].isPaused else { return }
        downloads[i].isPaused = true
        downloads[i].speed = 0
        // Real transfer pause: URLSession tasks suspend; webview downloads
        // cancel-with-resume-data (WKDownload cannot be suspended).
        if let pauseAction = downloads[i].pauseAction {
            pauseAction()
        } else {
            activeTasks[id]?.suspend()
        }
        // Persist immediately — a quit/crash right after pausing must not
        // resurrect the row as fake-active on next launch.
        saveHistory()
    }

    func resume(id: UUID) {
        guard let i = downloads.firstIndex(where: { $0.id == id }),
              downloads[i].isPaused,
              !downloads[i].isQueued else { return }
        if rustDownloads[id] != nil {
            performResume(id: id)
            return
        }
        if let checkpoint = downloads[i].rustCheckpoint {
            startRustResume(itemId: id, checkpoint: checkpoint)
            return
        }
        // Webview pause is a resume-data checkpoint that lands asynchronously.
        // If it hasn't arrived yet, park the request — storeResumeData fires
        // it the moment the checkpoint is in.
        if downloads[i].resumeAction != nil, downloads[i].resumeData == nil {
            if downloads[i].resumeUnavailable {
                restartFromSource(id: id)
            } else {
                pendingResumeIDs.insert(id)
            }
            return
        }
        // URLSession 行（v0.8.80）：暂停时已把 resumeData 落盘——重启后也能续传。
        if downloads[i].portableResume, let data = downloads[i].resumeData,
           let sourceURL = downloads[i].sourceURL {
            attachURLSessionTask(itemID: id, sourceURL: sourceURL, resumeData: data)
            return
        }
        // Rows restored from disk have no live transfer behind them —
        // resume means restarting from the source URL.
        if downloads[i].resumeAction == nil, activeTasks[id] == nil {
            restartFromSource(id: id)
            return
        }
        performResume(id: id)
    }

    /// 统一恢复状态（v0.9.31 B-02）：UI 与桥共用同一份事实推导。
    func recoveryState(for item: DownloadItem) -> DownloadRecoveryCore.RecoveryState {
        let facts = DownloadRecoveryCore.Facts(
            state: item.state.rawValue,
            isPaused: item.isPaused,
            isQueued: item.isQueued,
            waitingForWindow: item.isWaitingForWindow == true,
            hasResumeData: item.resumeData?.isEmpty == false,
            resumeUnavailable: item.resumeUnavailable,
            hasRustCheckpoint: item.rustCheckpoint != nil,
            portableResume: item.portableResume,
            engine: item.engine?.rawValue,
            downloadedBytes: item.downloadedBytes,
            totalBytes: item.totalBytes,
            hasPendingResumeRequest: pendingResumeIDs.contains(item.id),
            hasResumeAction: item.resumeAction != nil,
            hasActiveTask: activeTasks[item.id] != nil || rustDownloads[item.id] != nil)
        return DownloadRecoveryCore.evaluate(facts)
    }

    private func performResume(id: UUID) {
        guard let i = downloads.firstIndex(where: { $0.id == id }), downloads[i].isPaused else { return }
        downloads[i].isPaused = false
        downloads[i].lastUpdateTime = Date()
        if let resumeAction = downloads[i].resumeAction {
            resumeAction(downloads[i].resumeData)
        } else {
            activeTasks[id]?.resume()
        }
        saveHistory()
    }

    /// 用 resumeData 在**同一行**上新建 URLSession 任务（v0.8.80：跨重启续传/
    /// 进程内取消后续传共用）。
    private func attachURLSessionTask(itemID: UUID, sourceURL: URL, resumeData: Data?) {
        let task: URLSessionDownloadTask = if let resumeData {
            storeSession.downloadTask(withResumeData: resumeData)
        } else {
            storeSession.downloadTask(with: sourceURL)
        }
        task.taskDescription = itemID.uuidString
        activeTasks[itemID] = task
        if let index = downloads.firstIndex(where: { $0.id == itemID }) {
            downloads[index].state = .inProgress
            downloads[index].isPaused = false
            downloads[index].resumeData = nil
            downloads[index].resumeUnavailable = false
            downloads[index].error = nil
            downloads[index].engine = .some(.directHTTP)
            downloads[index].portableResume = true
            downloads[index].lastUpdateTime = Date()
            downloads[index].cancel = { [weak task] in
                task?.cancel(byProducingResumeData: { _ in })
            }
            downloads[index].pauseAction = { [weak self, weak task] in
                task?.cancel(byProducingResumeData: { data in
                    Task { @MainActor in self?.storeResumeData(data, for: itemID, portable: true) }
                })
            }
            downloads[index].resumeAction = { [weak self] data in
                self?.resumeURLSessionRow(itemID: itemID, sourceURL: sourceURL, resumeData: data)
            }
        }
        // resumeData 已被新任务消费；盘上那份删掉，避免下次启动拿旧偏移再试。
        try? FileManager.default.removeItem(at: Self.resumeFile(itemID))
        task.resume()
        saveHistory()
    }

    /// URLSession 行的恢复入口（v0.9.31 B-02）：有断点用 resumeData 重挂，
    /// 断点不可用/为空时从头重来——两种情况都保持同一下载 ID。
    private func resumeURLSessionRow(itemID: UUID, sourceURL: URL, resumeData: Data?) {
        guard downloads.contains(where: { $0.id == itemID }) else { return }
        if let resumeData, !resumeData.isEmpty {
            attachURLSessionTask(itemID: itemID, sourceURL: sourceURL, resumeData: resumeData)
        } else {
            restartFromSource(id: itemID)
        }
    }

    /// Checkpoint resume is impossible (no usable resume data, e.g. a server
    /// that ignores Range requests): restart the transfer from scratch on the
    /// same row identity the user sees. Falls back to failing the row when
    /// the source URL is unknown.
    private func restartFromSource(id: UUID) {
        pendingResumeIDs.remove(id)
        guard let index = downloads.firstIndex(where: { $0.id == id }),
              let sourceURL = downloads[index].sourceURL else {
            fail(id: id, message: String(localized: "This download cannot be resumed"))
            return
        }
        // v0.9.31 B-02：从头重下保留同一下载 ID（不删除行另建 UUID）。
        if let partial = downloads[index].fileURL, downloads[index].state != .completed,
           FileManager.default.fileExists(atPath: partial.path) {
            try? FileManager.default.removeItem(at: partial)
        }
        if let oldTask = activeTasks[id] {
            oldTask.cancel()
            activeTasks[id] = nil
        }
        downloads[index].state = .inProgress
        downloads[index].isPaused = false
        downloads[index].isQueued = false
        downloads[index].downloadedBytes = 0
        downloads[index].totalBytes = 0
        downloads[index].speed = 0
        downloads[index].resumeData = nil
        downloads[index].resumeUnavailable = false
        downloads[index].rustCheckpoint = nil
        downloads[index].error = nil
        downloads[index].engine = .some(.directHTTP)
        downloads[index].portableResume = true
        downloads[index].usesRustEngine = false
        downloads[index].lastUpdateTime = Date()
        try? FileManager.default.removeItem(at: Self.resumeFile(id))
        attachURLSessionTask(itemID: id, sourceURL: sourceURL, resumeData: nil)
    }

    func setPriority(id: UUID, priority: DownloadItem.Priority) {
        guard let i = downloads.firstIndex(where: { $0.id == id }) else { return }
        downloads[i].priority = priority
        // Re-sort downloads by priority
        sortDownloadsByPriority()
    }

    private func sortDownloadsByPriority() {
        downloads.sort { $0.priority.rawValue > $1.priority.rawValue }
    }

    func pauseAll() {
        for i in downloads.indices where downloads[i].state == .inProgress && !downloads[i].isPaused {
            pause(id: downloads[i].id)
        }
    }

    func resumeAll() {
        // 只恢复用户主动暂停的行；排队行由名额空出时统一放行（v0.9.2 件 1）。
        for i in downloads.indices where downloads[i].isPaused && !downloads[i].isQueued {
            resume(id: downloads[i].id)
        }
    }

    func cancelAll() {
        for item in downloads where item.state == .inProgress {
            item.cancel?()
        }
        downloads.removeAll { $0.state == .inProgress }
        pendingResumeIDs.removeAll()
        saveHistory()
    }

    // MARK: - Grouping

    func groupedByDate() -> [(String, [DownloadItem])] {
        let cal = Calendar.current
        let now = Date()
        let todayStart = cal.startOfDay(for: now)
        guard let yesterdayStart = cal.date(byAdding: .day, value: -1, to: todayStart) else { return [] }
        guard let weekStart = cal.date(from: cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: now)) else { return [] }
        guard let monthStart = cal.date(byAdding: .month, value: -1, to: now) else { return [] }

        var today: [DownloadItem] = []
        var yesterday: [DownloadItem] = []
        var thisWeek: [DownloadItem] = []
        var thisMonth: [DownloadItem] = []
        var earlier: [DownloadItem] = []

        let filtered = visibleDownloads()

        for item in filtered {
            if item.startTime >= todayStart {
                today.append(item)
            } else if item.startTime >= yesterdayStart {
                yesterday.append(item)
            } else if item.startTime >= weekStart {
                thisWeek.append(item)
            } else if item.startTime >= monthStart {
                thisMonth.append(item)
            } else {
                earlier.append(item)
            }
        }

        var sections: [(String, [DownloadItem])] = []
        if !today.isEmpty { sections.append((String(localized: "Today"), today)) }
        if !yesterday.isEmpty { sections.append((String(localized: "Yesterday"), yesterday)) }
        if !thisWeek.isEmpty { sections.append((String(localized: "This Week"), thisWeek)) }
        if !thisMonth.isEmpty { sections.append((String(localized: "This Month"), thisMonth)) }
        if !earlier.isEmpty { sections.append((String(localized: "Earlier"), earlier)) }
        return sections
    }

    func groupedByFileType() -> [(String, [DownloadItem])] {
        var groups: [DownloadItem.FileType: [DownloadItem]] = [:]
        for item in visibleDownloads() {
            groups[item.fileType, default: []].append(item)
        }
        return groups.sorted { $0.key.rawValue < $1.key.rawValue }.map { ($0.key.rawValue.capitalized, $0.value) }
    }

    func groupedByStatus() -> [(String, [DownloadItem])] {
        var inProgress: [DownloadItem] = []
        var waiting: [DownloadItem] = []
        var paused: [DownloadItem] = []
        var completed: [DownloadItem] = []
        var failed: [DownloadItem] = []

        let filtered = visibleDownloads()

        for item in filtered {
            if item.isQueued {
                // v0.9.2 件 1：排队不是"用户暂停"——独立一节；Resume All
                // 也不会把它绕过并发闸门拉起来。
                waiting.append(item)
            } else if item.isPaused {
                paused.append(item)
            } else {
                switch item.state {
                case .inProgress: inProgress.append(item)
                case .completed: completed.append(item)
                case .failed: failed.append(item)
                case .paused: paused.append(item)
                }
            }
        }

        var sections: [(String, [DownloadItem])] = []
        if !inProgress.isEmpty { sections.append((String(localized: "In Progress"), inProgress)) }
        if !waiting.isEmpty { sections.append((String(localized: "Waiting for a slot"), waiting)) }
        if !paused.isEmpty { sections.append((String(localized: "Paused"), paused)) }
        if !completed.isEmpty { sections.append((String(localized: "Completed"), completed)) }
        if !failed.isEmpty { sections.append((String(localized: "Failed"), failed)) }
        return sections
    }

    // MARK: - 并发上限（v0.7.19）

    /// 同时传输的下载上限（UserDefaults "maxConcurrentDownloads"；0 = 不限）。
    /// WebKit 的 WKDownload 没有节流 API——限速做不了真的（勿做假 UI）；
    /// 并发是能真控的：超限的下载在 `decideDestinationUsing` 处被挂起
    /// （completionHandler 不回调 = WebKit 不开始传输），名额空出再放行。
    var maxConcurrentDownloads: Int {
        AppPrefs.defaults.object(forKey: "maxConcurrentDownloads") as? Int ?? 0
    }

    /// 普通下载的时段窗口（v0.8.81 批 5）：与批量下载共用
    /// `BatchDownloadWindow` 的判定（支持跨午夜，0 时长 = 不限）。
    var downloadWindow: BatchDownloadWindow? {
        let defaults = AppPrefs.defaults
        let start = defaults.string(forKey: "downloadWindowStart") ?? ""
        let end = defaults.string(forKey: "downloadWindowEnd") ?? ""
        guard !start.isEmpty, !end.isEmpty else { return nil }
        return BatchDownloadWindow(
            start: start, end: end,
            maxDurationMinutes: defaults.integer(forKey: "downloadWindowMaxMinutes"))
    }

    var isDownloadWindowOpen: Bool {
        guard let window = downloadWindow else { return true }
        return window.isOpen(at: Date())
    }

    /// 窗口打开时按并发上限放行排队项（60s 一拍；窗口变化时也会立即调）。
    /// 回泵正在跑的标志：remove(id:) 会发 `.downloadSlotFreed`，观察者立刻
    /// 再进本函数——没有这道闸，"重启失败再排队"的路径会自旋成环（v0.8.84
    /// 发版闸门真事故：排队→回泵→重启→remove→再通知，日志每秒数万条）。
    private var isPumpingQueued = false

    func resumeQueuedIfPossible() {
        guard !isPumpingQueued else { return }
        guard isDownloadWindowOpen else { return }
        // 资源退避 paused 档：排队项重启也会被闸拦回（再排队白转一圈），
        // 等档位回 normal 的下一次触发再泵。
        let governorLoad = ResourceGovernor.load(ResourceGovernor.Conditions(
            memoryPressure: TabManager.mainMemoryPressureActive,
            thermalRaw: ProcessInfo.processInfo.thermalState.rawValue,
            lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled))
        guard governorLoad != .paused else { return }
        let limit = maxConcurrentDownloads
        var active = activeTransferCount
        isPumpingQueued = true
        defer { isPumpingQueued = false }
        for item in downloads where item.isQueued {
            if limit > 0, active >= limit { break }
            guard item.state == .inProgress else { continue }
            resumeFromQueue(id: item.id)
            active += 1
        }
    }

    /// 正在传输的条数（inProgress 且非暂停/非排队）。
    var activeTransferCount: Int {
        downloads.filter { $0.state == .inProgress && !$0.isPaused && !$0.isQueued }.count
    }

    /// 为一次将要开始的下载预留名额；超限返回 false。**必须传 excluding：**
    /// 新下载的 item 已在 downloads 里（inProgress）——不排除它会把自己算进
    /// 进行中计数，上限=1 时第一条就自锁（实测踩过）。
    /// **maxConcurrentDownloads = 0 是"不限"**（v0.8.84 发版闸门逮到的真
    /// 事故：把 0 喂给 concurrency() 再 `guard limit > 0`，默认设置下每个
    /// 下载都永远排队，回泵→重启→再排队每秒自旋数万次）。
    func beginTransferIfAllowed(excluding id: UUID? = nil) -> Bool {
        guard isDownloadWindowOpen else { return false }
        // 资源退避（批 3 第 15 件）：内存压力/critical 热状态 → 暂停入队；
        // 低电量/serious 热状态 → 并发减半。normal 档照旧。
        let conditions = ResourceGovernor.Conditions(
            memoryPressure: TabManager.mainMemoryPressureActive,
            thermalRaw: ProcessInfo.processInfo.thermalState.rawValue,
            lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled)
        let load = ResourceGovernor.load(conditions)
        guard load != .paused else { return false }
        let maxSetting = maxConcurrentDownloads
        guard maxSetting > 0 else { return true } // 0 = 不限（paused 已在上面拦）
        let limit = ResourceGovernor.concurrency(currentMax: maxSetting, load: load)
        let active = downloads.filter {
            $0.state == .inProgress && !$0.isPaused && !$0.isQueued && $0.id != id
        }.count
        return active < limit
    }

    /// 排队（超并发上限）：走**既有暂停机制**停成 resumeData——挂住
    /// decideDestination 的版本实测会把 parked 下载判失败（WebKit 的等待
    /// 窗口/连接语义不可赌），而 pause/resume 是本应用已充分验证的一条路。
    func pauseForQueue(id: UUID) {
        markQueued(id: id, waitingForWindow: !isDownloadWindowOpen)
        pause(id: id)
    }

    /// 名额空出、放行排队项：清排队标记 → 走既有 resume（checkpoint 未到位
    /// 会由 pendingResumeIDs 接力，竞态安全）。
    func resumeFromQueue(id: UUID) {
        markUnqueued(id: id)
        resume(id: id)
    }

    func markQueued(id: UUID, waitingForWindow: Bool = false) {
        guard let i = downloads.firstIndex(where: { $0.id == id }) else { return }
        downloads[i].isQueued = true
        downloads[i].isWaitingForWindow = waitingForWindow
        // 立即落盘：quit/崩溃紧跟排队时不能丢标记（pause 可能因已暂停而早退）。
        saveHistory()
    }

    func markUnqueued(id: UUID) {
        guard let i = downloads.firstIndex(where: { $0.id == id }) else { return }
        downloads[i].isQueued = false
        downloads[i].isWaitingForWindow = nil
    }

    /// 下载完成自动分析（v0.8.15 替人干活 18，opt-in 默认关）：文档类下载
    /// 完成后旁路生成一句话摘要进通知（routine 档）。不进会话、不烧回合；
    /// 摘要失败静默（下载完成通知仍是主通道）。
    /// 下载自动归档（v0.8.17 替人干活 16，默认关）：规则表
    /// "downloadArchiveRules"（[{ext: "pdf", folder: "Documents"}, {domain: "arxiv.org", folder: "Papers"}]）
    /// 首条命中即把完成文件移入下载目录下的子目录（不越出下载根）。
    /// 移动结果写进条目 fileURL；失败静默留原地。
    private func autoArchiveIfMatched(index: Int) async {
        guard let data = AppPrefs.defaults.data(forKey: "downloadArchiveRules"),
              let rules = try? JSONDecoder().decode([ArchiveRule].self, from: data),
              !rules.isEmpty else { return }
        let item = downloads[index]
        guard let fileURL = item.fileURL else { return }
        for rule in rules where rule.matches(item: item) {
            guard let dest = rule.destination(for: fileURL, downloadRoot: downloadFolder) else { continue }
            do {
                try FileManager.default.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
                try FileManager.default.moveItem(at: fileURL, to: dest)
                downloads[index].fileURL = dest
                var body = String(localized: "Moved to \(dest.deletingLastPathComponent().lastPathComponent)/")
                // 后处理链（v0.8.20 替人干活 16）：规则带 convertTo → 转换产物
                // 落同目录并入账；失败静默（归档本身仍成立）。
                if let convertTo = rule.convertTo?.lowercased(), !convertTo.isEmpty {
                    let converted = dest.deletingPathExtension().appendingPathExtension(convertTo)
                    let outcome = await DocumentConvert.convert(
                        sources: [dest], format: convertTo, to: converted)
                    if outcome.ok {
                        RecentLocalFiles.record(url: converted)
                        body += "\n" + String(localized: "Converted: \(converted.lastPathComponent)")
                    }
                }
                ProactiveNotificationStore.shared.deliver(
                    title: String(localized: "Archived: \(item.filename)"),
                    body: body,
                    tier: .routine)
            } catch {
                Log.downloads.error("auto-archive move failed: \(error.localizedDescription, privacy: .public)")
            }
            break   // 首条命中即止
        }
    }

    /// 磁盘空间卫士（v0.8.20 基础件 4）：默认 2GB，UserDefaults 可调。
    nonisolated static var minFreeBytes: Int64 {
        let raw = AppPrefs.defaults.integer(forKey: "download.minFreeGB")
        return Int64((1...50).contains(raw) ? raw : 2) * 1_000_000_000
    }

    nonisolated static func freeDiskBytes(in directory: URL) -> Int64? {
        let values = try? directory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage
    }

    /// 规则表读写（UI 编辑器与桥端点共用；UserDefaults "downloadArchiveRules"）。
    static func loadArchiveRules() -> [ArchiveRule] {
        guard let data = AppPrefs.defaults.data(forKey: "downloadArchiveRules"),
              let rules = try? JSONDecoder().decode([ArchiveRule].self, from: data) else { return [] }
        return rules
    }

    static func saveArchiveRules(_ rules: [ArchiveRule]) {
        guard !rules.isEmpty,
              let data = try? JSONEncoder().encode(rules) else {
            AppPrefs.defaults.removeObject(forKey: "downloadArchiveRules")
            return
        }
        AppPrefs.defaults.set(data, forKey: "downloadArchiveRules")
    }

    /// 归档规则（扩展名或来源域 → 子目录；可选 convertTo 后处理动作）。
    struct ArchiveRule: Codable {
        var ext: String?
        var domain: String?
        var folder: String
        /// 命中后触发 convertDocument 转换（如 "md"：pdf→md）。旧规则缺键 = nil。
        var convertTo: String?

        func matches(item: DownloadItem) -> Bool {
            if let ext, !ext.isEmpty {
                return (item.filename as NSString).pathExtension.lowercased() == ext.lowercased()
            }
            if let domain, !domain.isEmpty {
                return item.sourceURL?.host?.localizedCaseInsensitiveContains(domain) == true
            }
            return false
        }

        /// 落点（钳在下载根内，防 ".." 穿越子目录语义）。
        func destination(for file: URL, downloadRoot: URL) -> URL? {
            let safeFolder = folder
                .replacingOccurrences(of: "..", with: "_")
                .replacingOccurrences(of: "/", with: "-")
                .trimmingCharacters(in: .whitespaces)
            guard !safeFolder.isEmpty else { return nil }
            return downloadRoot
                .appendingPathComponent(safeFolder, isDirectory: true)
                .appendingPathComponent(file.lastPathComponent)
        }
    }

    private func maybeAutoSummarize(_ item: DownloadItem) {
        guard AppPrefs.defaults.bool(forKey: "downloadAutoSummarize") else { return }
        let ext = (item.filename as NSString).pathExtension.lowercased()
        guard let url = item.fileURL else { return }
        let filename = item.filename
        // 视频文件（v0.8.16）：ffprobe 本地取时长/分辨率/编码，零模型调用。
        let videoExts = ["mp4", "mov", "webm", "mkv", "ts", "m4v"]
        if videoExts.contains(ext) {
            let path = url.path
            Task { @MainActor in
                guard let receipt = Self.probeVideoReceipt(path: path) else { return }
                ProactiveNotificationStore.shared.deliver(
                    title: String(localized: "Finished: \(filename)"),
                    body: receipt,
                    tier: .routine)
            }
            return
        }
        let supported = ["pdf", "docx", "doc", "rtf", "odt", "txt", "md"]
        guard supported.contains(ext) else { return }
        Task { @MainActor in
            let text: String?
            if ext == "pdf" {
                text = PDFTextExtractor.extractText(from: url, maxChars: 12_000)
            } else if ext == "md" || ext == "txt" {
                text = try? String(contentsOf: url, encoding: .utf8)
            } else {
                text = DocumentText.extractPlainText(from: url, maxChars: 12_000)
            }
            guard let text, !text.isEmpty, let app = AppState.live else { return }
            let summary = await MemoryExtractor.collectText(
                preference: app.aiPreference,
                system: "You summarize downloaded documents. Reply with ONE sentence in the document's language: what it is and its key point. No preamble.",
                user: String(text.prefix(10_000)))
            let clean = summary.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty,
                  !clean.localizedCaseInsensitiveContains("error"),
                  !clean.localizedCaseInsensitiveContains("无法") else { return }
            ProactiveNotificationStore.shared.deliver(
                title: String(localized: "Finished: \(filename)"),
                body: clean,
                tier: .routine)
        }
    }

    /// ffprobe 回执（"12s · 1920x1080 · h264+aac"）：未装 ffmpeg 返回 nil。
    /// 探测路径与 SystemCommandStore 同目录族（其 searchPaths 是 private）。
    nonisolated private static func probeVideoReceipt(path: String) -> String? {
        let dirs = ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin"]
        guard let ffprobe = dirs.map({ $0 + "/ffprobe" })
            .first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else { return nil }
        // 有界等待（v0.9.21 ⑧-1）：此前读到 EOF + waitUntilExit() 都没有超时，
        // 刚下载的坏媒体文件能让 ffprobe 挂住这条调用链。
        let probed = try? ProcessTimeout.run(
            executable: URL(fileURLWithPath: ffprobe),
            arguments: ["-v", "quiet", "-print_format", "json", "-show_format", "-show_streams", path],
            timeout: 15, captureStdout: true)
        guard let probed, probed.status == 0,
              let obj = (try? JSONSerialization.jsonObject(with: probed.stdout)) as? [String: Any] else {
            return nil
        }
        var parts: [String] = []
        if let format = obj["format"] as? [String: Any],
           let durationText = format["duration"] as? String,
           let duration = Double(durationText), duration > 0 {
            parts.append(duration >= 60
                ? String(format: "%.0fmin", duration / 60)
                : String(format: "%.0fs", duration))
        }
        var codecs: [String] = []
        if let streams = obj["streams"] as? [[String: Any]] {
            for stream in streams {
                if stream["codec_type"] as? String == "video" {
                    if let w = stream["width"] as? Int, let h = stream["height"] as? Int {
                        parts.append("\(w)x\(h)")
                    }
                    if let codec = stream["codec_name"] as? String { codecs.append(codec) }
                } else if stream["codec_type"] as? String == "audio",
                          let codec = stream["codec_name"] as? String {
                    codecs.append(codec)
                }
            }
        }
        parts.append(codecs.joined(separator: "+"))
        let receipt = parts.filter { !$0.isEmpty }.joined(separator: " · ")
        return receipt.isEmpty ? nil : receipt
    }

    /// 本周下载统计（v0.8.16 面板摘要）：近 7 天完成条数与总字节。
    func weeklyStats() -> (count: Int, bytes: Int64) {
        let items = DiskStore.load([HistoryItem].self, key: historyKey) ?? []
        let weekAgo = Calendar.current.date(byAdding: .day, value: -7, to: Date()) ?? Date()
        let week = items.filter { $0.state == "completed" && $0.startTime >= weekAgo }
        return (week.count, week.reduce(0) { $0 + $1.totalBytes })
    }

    /// 名额可能空出的统一出口（完成/失败/移除/暂停）——等待队列回泵。
    private func postSlotFreed() {
        NotificationCenter.default.post(name: .downloadSlotFreed, object: nil)
    }

    func complete(id: UUID) {
        guard let i = downloads.firstIndex(where: { $0.id == id }) else { return }
        downloads[i].isQueued = false
        downloads[i].state = .completed
        if let url = downloads[i].fileURL,
           let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size]) as? Int64 {
            downloads[i].totalBytes = size
            downloads[i].downloadedBytes = size
        } else {
            downloads[i].downloadedBytes = max(downloads[i].totalBytes, 0)
        }
        Task { @MainActor [weak self] in
            await self?.autoArchiveIfMatched(index: i)
        }
        saveHistory()
        scanFilePresence()
        syncDockBadge()
        maybeAutoSummarize(downloads[i])
        NotificationCenter.default.post(name: .downloadCompletedNotification, object: nil)
        BridgeEventBus.shared.publish("downloadCompleted", [
            "id": id.uuidString, "file": downloads[i].filename,
            "bytes": downloads[i].downloadedBytes, "private": downloads[i].isPrivate,
        ])
        queueCompletionNotification(filename: downloads[i].filename, fileURL: downloads[i].fileURL)
        postSlotFreed()
    }

    func fail(id: UUID, message: String) {
        guard let i = downloads.firstIndex(where: { $0.id == id }) else { return }
        downloads[i].state = .failed
        downloads[i].isQueued = false
        downloads[i].error = message
        saveHistory()
        BridgeEventBus.shared.publish("downloadFailed", [
            "id": id.uuidString, "file": downloads[i].filename, "error": message,
        ])
        postSlotFreed()
    }

    func remove(id: UUID) {
        pendingResumeIDs.remove(id)
        rustValidators[id] = nil
        try? FileManager.default.removeItem(at: Self.resumeFile(id))
        try? FileManager.default.removeItem(at: Self.checkpointFile(id))
        if let item = downloads.first(where: { $0.id == id }), item.state == .inProgress {
            item.cancel?()
        }
        downloads.removeAll { $0.id == id }
        saveHistory()
        postSlotFreed()
    }

    func clearFinished() {
        for item in downloads where item.state != .inProgress {
            try? FileManager.default.removeItem(at: Self.resumeFile(item.id))
        }
        downloads.removeAll { $0.state != .inProgress }
        saveHistory()
    }

    /// 记录完成文件的显式完整性基线 SHA-256（v0.9.38 B-09）：只允许 completed 条目，
    /// 更新内存行并走既有历史持久化；不改下载文件/状态。
    @discardableResult
    func recordSHA256(id: UUID, sha256: String) -> Bool {
        guard let digest = DownloadVerificationCore.normalizedDigest(sha256),
              let index = downloads.firstIndex(where: { $0.id == id }),
              downloads[index].state == .completed else { return false }
        downloads[index].sha256 = digest
        saveHistory()
        return true
    }

    private func saveHistory() {
        // Paused downloads must survive quit too — the partial file is on
        // disk and the user expects the row back on relaunch. Incognito
        // downloads are excluded: they must leave no trace on disk.
        // 排队行即使还没落成"暂停"也要持久化（v0.9.3 件 1-1）：否则重启后
        // 丢失排队标记，行会以假活/用户暂停的形态回来。
        let finished = downloads.filter {
            guard !$0.isPrivate else { return false }
            if $0.state != .inProgress || $0.isPaused || $0.isQueued { return true }
            // v0.9.13：直连/Rust 的在跑行也要落盘，重启后自动续传；
            // WebKit 行没有进程外断点，保持原来的"不持久化在跑行"。
            return $0.state == .inProgress
                && ($0.engine == .some(.directHTTP) || $0.engine == .some(.rust))
        }
        let items = finished.map { HistoryItem($0) }
        DiskStore.save(items, key: historyKey)
        syncDockBadge()
    }

    private func loadHistory() {
        if let items = DiskStore.load([HistoryItem].self, key: historyKey) {
            downloads = items.map { $0.toDownloadItem() }
            hydratePortableResume()
            return
        }
        // One-time migration from the legacy UserDefaults blob.
        if let data = AppPrefs.defaults.data(forKey: historyKey),
           let items = try? JSONDecoder().decode([HistoryItem].self, from: data) {
            downloads = items.map { $0.toDownloadItem() }
            hydratePortableResume()
            // Re-save finished items to DiskStore and drop the legacy key.
            let finished = downloads.filter { $0.state != .inProgress }.map { HistoryItem($0) }
            DiskStore.save(finished, key: historyKey)
            AppPrefs.defaults.removeObject(forKey: historyKey)
        }
    }

    /// 启动时把盘上的 resumeData 挂回暂停行（只有 URLSession 行有 portableResume），
    /// 并清掉孤儿文件（行已不存在 / 已完成）。
    private func hydratePortableResume() {
        let fm = FileManager.default
        for index in downloads.indices where downloads[index].portableResume
            && downloads[index].state == .inProgress
            && (downloads[index].engine == .some(.directHTTP) || downloads[index].engine == nil) {
            let file = Self.resumeFile(downloads[index].id)
            if let data = try? Data(contentsOf: file), !data.isEmpty {
                downloads[index].resumeData = data
            }
        }
        // Rust 引擎的暂停行：检查点里有临时路径/总大小/分段数，恢复时直接续传。
        for index in downloads.indices where downloads[index].state == .inProgress
            && (downloads[index].engine == .some(.rust) || downloads[index].usesRustEngine) {
            let file = Self.checkpointFile(downloads[index].id)
            if let data = try? Data(contentsOf: file),
               let checkpoint = try? JSONDecoder().decode(RustDownloadCheckpoint.self, from: data) {
                downloads[index].rustCheckpoint = checkpoint
                downloads[index].rustConnections = checkpoint.connections
                downloads[index].usesRustEngine = true
            }
        }
        guard let files = try? fm.contentsOfDirectory(at: Self.resumeDirectory, includingPropertiesForKeys: nil) else { return }
        for file in files where file.pathExtension == "resume" || file.pathExtension == "json" {
            guard let id = UUID(uuidString: file.deletingPathExtension().lastPathComponent) else {
                try? fm.removeItem(at: file)
                continue
            }
            let keep: Bool
            // v0.9.14 ①-2：活动行（退出时刚写下的断点）也必须保留——此前只
            // 保留暂停行，启动加载完就删，下一次强杀会丢断点。
            if file.pathExtension == "resume" {
                keep = downloads.contains { $0.id == id && $0.state == .inProgress && $0.portableResume }
            } else {
                keep = downloads.contains { $0.id == id && $0.state == .inProgress }
            }
            if !keep {
                try? fm.removeItem(at: file)
            }
        }
    }

    /// 重新下载（文件被本地删除后的 completed 行入口）：按原来源 URL 重新发起。
    func redownload(_ item: DownloadItem) {
        guard let url = item.sourceURL else { return }
        remove(id: item.id)
        startURLSessionDownload(sourceURL: url, filename: item.filename,
                                isPrivate: item.isPrivate)
    }

    /// 重新定位已完成下载（v0.9.39 B-10）：只更新 fileURL/filename 并持久化，不改文件。
    @discardableResult
    func applyRelink(id: UUID, newURL: URL) -> Bool {
        guard let index = downloads.firstIndex(where: { $0.id == id }),
              downloads[index].state == .completed else { return false }
        let standardized = newURL.standardizedFileURL
        downloads[index].fileURL = standardized
        downloads[index].filename = standardized.lastPathComponent
        missingFiles.remove(id)
        saveHistory()
        return true
    }

    /// 完成行对应的本地文件是否还在（用户会清理 Downloads——面板要如实反映）。
    func fileExists(_ item: DownloadItem) -> Bool {
        guard let url = item.fileURL else { return false }
        return FileManager.default.fileExists(atPath: url.path)
    }

    /// 批量重链（v0.9.40 B-11）：只更新 completed 非无痕行的 fileURL/filename，
    /// 清 missingFiles 缓存并一次持久化；调用方须先完成全量校验。
    @discardableResult
    func applyRelinkBatch(_ pairs: [(id: UUID, url: URL)]) -> Int {
        guard !pairs.isEmpty else { return 0 }
        var map: [UUID: URL] = [:]
        for pair in pairs where map[pair.id] == nil {
            map[pair.id] = pair.url.standardizedFileURL
        }
        var updated = downloads
        var applied = 0
        for i in updated.indices {
            guard updated[i].state == .completed, !updated[i].isPrivate,
                  let url = map[updated[i].id] else { continue }
            updated[i].fileURL = url
            updated[i].filename = url.lastPathComponent
            applied += 1
        }
        guard applied > 0 else { return 0 }
        downloads = updated
        missingFiles.subtract(map.keys)
        saveHistory()
        return applied
    }

    /// 清理缺失历史行（v0.9.40 B-11）：只删 completed 非无痕且文件缺失的行；
    /// 不删磁盘文件、不动进行中/暂停/排队行。
    @discardableResult
    func removeMissingDownloads(ids: Set<UUID>) -> Int {
        guard !ids.isEmpty else { return 0 }
        let removable = downloads.filter {
            ids.contains($0.id) && $0.state == .completed && !$0.isPrivate && !fileExists($0)
        }.map(\.id)
        guard !removable.isEmpty else { return 0 }
        let removableSet = Set(removable)
        downloads.removeAll { removableSet.contains($0.id) }
        missingFiles.subtract(removableSet)
        saveHistory()
        return removable.count
    }

    // MARK: - 文件存在性缓存（防卡顿，2026-10-02）

    /// 已删除文件的 id 集合（**后台批量扫描的结果缓存**）。面板渲染只读
    /// 这份缓存——此前每行渲染在主线程同步 `fileExists`，外置卷/休眠卷的
    /// 一次 stat 可达几十 ms～秒级，几十行一渲染面板就卡死（实测）。
    /// 语义：不在集合里 = 存在（或未知，按存在处理）。
    @Published private(set) var missingFiles: Set<UUID> = []
    private var presenceScanTask: Task<Void, Never>?
    private var presenceScanInstalled = false

    /// 后台批量扫描下载文件存在性（重复调用 = 取消旧扫描重新扫，天然防抖）。
    func scanFilePresence() {
        installPresenceObservers()
        presenceScanTask?.cancel()
        let snapshot = downloads.compactMap { item -> (UUID, URL?) in (item.id, item.fileURL) }
        presenceScanTask = Task.detached(priority: .utility) { [weak self] in
            var missing: Set<UUID> = []
            for (id, url) in snapshot {
                if Task.isCancelled { return }
                if let url, !FileManager.default.fileExists(atPath: url.path) {
                    missing.insert(id)
                }
            }
            let result = missing
            await MainActor.run { [weak self] in
                guard let self, !Task.isCancelled else { return }
                if self.missingFiles != result {
                    self.missingFiles = result
                }
            }
        }
    }

    /// 卷挂载/卸载会瞬间改变一批文件的存在性——系统通知驱动重扫。
    private func installPresenceObservers() {
        guard !presenceScanInstalled else { return }
        presenceScanInstalled = true
        let center = NSWorkspace.shared.notificationCenter
        // weak self 捕获在 Sendable 闭包里报 concurrent-capture 警告——
        // 用局部强引用转接（store 是进程级单例，生命周期覆盖观察者）。
        let observerTarget = self
        center.addObserver(forName: NSWorkspace.didMountNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in observerTarget.scanFilePresence() }
        }
        center.addObserver(forName: NSWorkspace.didUnmountNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in observerTarget.scanFilePresence() }
        }
    }

    func revealInFinder(_ item: DownloadItem) {
        guard let url = item.fileURL else { return }
        if FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            // 文件已被删除：退化到打开所在文件夹（目录通常仍在）。
            NSWorkspace.shared.activateFileViewerSelecting([downloadFolder])
        }
    }

    func openFile(_ item: DownloadItem) {
        guard let url = item.fileURL, FileManager.default.fileExists(atPath: url.path) else { return }
        NSWorkspace.shared.open(url)
    }

    /// Re-runs a failed download. Prefers the item's stored resume data
    /// (partial transfer continues); falls back to a fresh request.
    func retry(_ item: DownloadItem) {
        if item.resumeData != nil, let resumeAction = item.resumeAction {
            guard let i = downloads.firstIndex(where: { $0.id == item.id }) else { return }
            downloads[i].state = .inProgress
            downloads[i].isPaused = false
            downloads[i].error = nil
            downloads[i].lastUpdateTime = Date()
            resumeAction(item.resumeData)
            return
        }
        guard let sourceURL = item.sourceURL else { return }
        let wasPrivate = item.isPrivate
        remove(id: item.id)
        startURLSessionDownload(sourceURL: sourceURL, filename: item.filename, isPrivate: wasPrivate)
    }

    /// Store-owned transfer for retries ("下载链接" style): validates the HTTP
    /// status (URLSession hands us the ERROR PAGE for a 404 and would happily
    /// save it as the file), classifies failures, and captures resume data
    /// when the server allows ranges. Progress arrives via StoreDownloadDelegate.
    @discardableResult
    func startURLSessionDownload(sourceURL: URL, filename: String, resumeData: Data? = nil, isPrivate: Bool = false) -> Bool {
        // 重复检测（v0.8.0）：同一来源已有进行中的传输，或完成的文件仍在盘上，
        // 不再新建行（用户要重下可从完成行走"Download Again"→redownload 会先删）。
        if resumeData == nil, !isPrivate {
            let duplicate = downloads.first { item in
                guard item.sourceURL == sourceURL else { return false }
                switch item.state {
                case .inProgress:
                    return true
                case .completed:
                    if let url = item.fileURL {
                        return FileManager.default.fileExists(atPath: url.path)
                    }
                    return false
                case .failed, .paused:
                    return false
                }
            }
            if duplicate != nil {
                Log.downloads.info("duplicate download skipped: \(sourceURL.absoluteString, privacy: .public)")
                return false
            }
        }
        // 时段窗口/并发上限（v0.8.81 批 5）：URLSession 路径此前完全没有
        // 排队——窗口关闭时也立刻开始。这里先落一行"排队中"（不建 task），
        // 窗口/名额一开由 resumeQueuedIfPossible / 完成回泵重新起。
        if !beginTransferIfAllowed() {
            let queuedID = UUID()
            var queued = DownloadItem(
                id: queuedID, filename: filename, fileURL: nil,
                totalBytes: 0, downloadedBytes: 0,
                state: .inProgress, error: nil,
                cancel: nil,
                sourceURL: sourceURL)
            queued.isPrivate = isPrivate
            queued.engine = .some(.directHTTP)
            queued.portableResume = false
            queued.isPaused = true
            queued.isQueued = true
            queued.isWaitingForWindow = !isDownloadWindowOpen
            _ = add(item: queued)
            saveHistory()
            Log.downloads.info("download queued: window=\(self.isDownloadWindowOpen, privacy: .public) \(sourceURL.absoluteString, privacy: .public)")
            return true
        }
        let itemId = UUID()
        // 新建行优先 Rust 引擎（多段 + SHA-256）；resumeData 只能交给 URLSession。
        if resumeData == nil, !rustEngineDisabled {
            startRustDownloadRow(itemId: itemId, sourceURL: sourceURL,
                                 filename: filename, isPrivate: isPrivate)
            return true
        }
        let task: URLSessionDownloadTask
        if let resumeData {
            task = storeSession.downloadTask(withResumeData: resumeData)
        } else {
            task = storeSession.downloadTask(with: sourceURL)
        }
        // The delegate routes progress/completion back by id.
        task.taskDescription = itemId.uuidString
        activeTasks[itemId] = task
        var item = DownloadItem(
            id: itemId, filename: filename, fileURL: nil,
            totalBytes: 0, downloadedBytes: 0,
            state: .inProgress, error: nil,
            cancel: { [weak task] in
                task?.cancel(byProducingResumeData: { _ in })
            },
            sourceURL: sourceURL
        )
        item.isPrivate = isPrivate
        item.engine = .some(.directHTTP)
        item.portableResume = true
        // 暂停 = cancel(byProducingResumeData:)：resumeData 落盘后重启还能续传
        // （suspend 的任务随进程消失，进度全丢——v0.8.80）。
        item.pauseAction = { [weak self, weak task] in
            task?.cancel(byProducingResumeData: { data in
                Task { @MainActor in self?.storeResumeData(data, for: itemId, portable: true) }
            })
        }
        item.resumeAction = { [weak self] data in
            self?.resumeURLSessionRow(itemID: itemId, sourceURL: sourceURL, resumeData: data)
        }
        _ = add(item: item)
        task.resume()
        return true
    }

    /// Delegate-only: called by `StoreDownloadDelegate` (same file) with the
    /// moved temp file or a transfer error.
    // MARK: - Rust download engine (v0.8.97)

    private func startRustDownloadRow(itemId: UUID, sourceURL: URL,
                                      filename: String, isPrivate: Bool) {
        var item = DownloadItem(
            id: itemId, filename: filename, fileURL: nil,
            totalBytes: 0, downloadedBytes: 0,
            state: .inProgress, error: nil,
            cancel: { [weak self] in self?.cancelRustDownload(id: itemId) },
            sourceURL: sourceURL)
        item.isPrivate = isPrivate
        item.engine = .some(.rust)
        item.portableResume = false
        item.usesRustEngine = true
        item.pauseAction = { [weak self] in self?.pauseRustDownload(id: itemId) }
        item.resumeAction = { [weak self] _ in self?.resumeRustDownload(id: itemId) }
        _ = add(item: item)
        Task { @MainActor [weak self] in
            await self?.startRustDownload(itemId: itemId, sourceURL: sourceURL)
        }
    }

    private func startRustDownload(itemId: UUID, sourceURL: URL,
                                   resume: RustDownloadCheckpoint? = nil) async {
        guard let index = downloads.firstIndex(where: { $0.id == itemId }) else { return }
        guard let info = await SidecarClient.info(), info.supports("download") else {
            Log.downloads.info("rust engine unavailable; falling back to URLSession")
            rustEngineDisabled = true
            attachURLSessionTask(itemID: itemId, sourceURL: sourceURL, resumeData: nil)
            return
        }
        // v0.9.14 ①-2：续传前 HEAD 校验 ETag/Last-Modified/长度；资源变过就
        // 清掉分片从头开始。HEAD 失败/无验证器时退回引擎的 total 校验。
        var effectiveResume = resume
        // 只有续传才需要等 HEAD（决定能不能用旧分片）；新下载并行探测，
        // 不把用户的首字节拖在 HEAD 后面。
        let remote = resume == nil ? nil : await Self.headValidator(url: sourceURL)
        if let stored = resume?.validator, let remote,
           Self.validatorsConflict(stored, remote) {
            Self.clearRustParts(path: resume?.path ?? Self.rustTempPath(itemId).path)
            effectiveResume = nil
            if let index = downloads.firstIndex(where: { $0.id == itemId }) {
                downloads[index].downloadedBytes = 0
                downloads[index].totalBytes = 0
                downloads[index].rustCheckpoint = nil
            }
            try? FileManager.default.removeItem(at: Self.checkpointFile(itemId))
            Log.downloads.info("rust resume validator mismatch; restarting item=\(itemId.uuidString, privacy: .public)")
        }
        if let remote {
            rustValidators[itemId] = remote
        } else if let stored = effectiveResume?.validator,
                  stored.etag != nil || stored.lastModified != nil {
            rustValidators[itemId] = stored
        } else if effectiveResume == nil {
            Task { @MainActor [weak self] in
                guard let validator = await Self.headValidator(url: sourceURL) else { return }
                guard self?.downloads.contains(where: {
                    $0.id == itemId && $0.state == .inProgress
                }) == true else { return }
                self?.rustValidators[itemId] = validator
            }
        }
        let temp = effectiveResume.map { URL(fileURLWithPath: $0.path) } ?? Self.rustTempPath(itemId)
        var connections = effectiveResume?.connections ?? 4
        var args: [String: Any] = ["url": sourceURL.absoluteString, "path": temp.path]
        if let port = LocalProxyEndpoint.current {
            // 本地代理按连接计节流：走它时单连接，避免 N 段把带宽放大 N 倍。
            // 续传沿用检查点里的连接数（分片边界必须一致）。
            args["proxy"] = ["kind": "http", "host": "127.0.0.1", "port": port]
            if effectiveResume == nil { connections = 1 }
        } else if ProxyEnvironment.current.isValid {
            let proxy = ProxyEnvironment.current
            args["proxy"] = ["kind": proxy.kind.rawValue,
                             "host": proxy.trimmedHost, "port": proxy.port]
        }
        args["connections"] = connections
        let speedLimit = effectiveResume?.speedLimit ?? downloads[index].speedLimit
        if speedLimit > 0 {
            args["bytesPerSecond"] = speedLimit
        }
        downloads[index].rustConnections = connections
        if let effectiveResume {
            args["keepPartial"] = true
            if effectiveResume.total > 0 {
                args["expectedTotal"] = effectiveResume.total
            }
        }
        do {
            let service = try await SidecarClient.startService(
                "download", args: args, timeout: 20,
                onEvent: { [weak self] name, data in
                    Task { @MainActor [weak self] in
                        self?.handleRustDownloadEvent(itemId: itemId, name: name, data: data)
                    }
                },
                onResult: { [weak self] ok, result, error in
                    Task { @MainActor [weak self] in
                        self?.finishRustDownload(itemId: itemId, ok: ok, result: result, error: error)
                    }
                })
            rustDownloads[itemId] = service
            Log.downloads.info("rust download started item=\(itemId.uuidString, privacy: .public)")
        } catch {
            Log.downloads.error("rust download start failed: \(String(describing: error), privacy: .public)")
            rustEngineDisabled = true
            attachURLSessionTask(itemID: itemId, sourceURL: sourceURL, resumeData: nil)
        }
    }

    private func handleRustDownloadEvent(itemId: UUID, name: String, data: [String: Any]) {
        guard downloads.contains(where: { $0.id == itemId }) else { return }
        let total = (data["total"] as? NSNumber)?.int64Value ?? 0
        switch name {
        case "meta":
            let received = (data["received"] as? NSNumber)?.int64Value ?? 0
            updateProgress(id: itemId, totalBytes: total, downloadedBytes: received)
            persistRustCheckpoint(itemId: itemId, total: total)
        case "progress":
            let received = (data["received"] as? NSNumber)?.int64Value ?? 0
            updateProgress(id: itemId, totalBytes: total, downloadedBytes: received)
            persistRustCheckpoint(itemId: itemId, total: total)
        case "paused":
            // 暂停的最终字节数以引擎为准（进度事件 150ms 节流会漏掉最后一拍），
            // 并且立刻落盘——重启后行上的进度要从这里恢复。
            if let index = downloads.firstIndex(where: { $0.id == itemId }) {
                let received = (data["received"] as? NSNumber)?.int64Value ?? 0
                downloads[index].downloadedBytes = received
                downloads[index].totalBytes = total
                downloads[index].lastUpdateTime = Date()
            }
            saveHistory()
        default:
            break
        }
    }

    /// 运行中的 Rust 行每 2 秒落一次检查点，进程退出后能从分片边界续。
    private func persistRustCheckpoint(itemId: UUID, total: Int64) {
        guard let index = downloads.firstIndex(where: { $0.id == itemId }),
              let url = downloads[index].sourceURL else { return }
        let now = Date()
        if let last = lastRustCheckpointWrite[itemId],
           now.timeIntervalSince(last) < 2 {
            return
        }
        lastRustCheckpointWrite[itemId] = now
        let validator = rustValidators[itemId]
        let checkpoint = RustDownloadCheckpoint(
            url: url.absoluteString,
            path: Self.rustTempPath(itemId).path,
            total: total > 0 ? total : downloads[index].totalBytes,
            connections: downloads[index].rustConnections,
            speedLimit: downloads[index].speedLimit,
            etag: validator?.etag,
            lastModified: validator?.lastModified,
            contentLength: validator?.contentLength)
        downloads[index].rustCheckpoint = checkpoint
        if let data = try? JSONEncoder().encode(checkpoint) {
            try? data.write(to: Self.checkpointFile(itemId), options: .atomic)
        }
        maybeSaveActiveHistory()
    }

    private func finishRustDownload(itemId: UUID, ok: Bool,
                                    result: [String: Any], error: String?) {
        rustDownloads[itemId] = nil
        rustValidators[itemId] = nil
        try? FileManager.default.removeItem(at: Self.checkpointFile(itemId))
        if let index = downloads.firstIndex(where: { $0.id == itemId }) {
            downloads[index].rustCheckpoint = nil
        }
        guard downloads.contains(where: { $0.id == itemId }) else { return }
        if result["cancelled"] as? Bool == true { return }
        if downloads.first(where: { $0.id == itemId })?.isPaused == true { return }
        guard ok, let path = result["path"] as? String else {
            fail(id: itemId, message: error ?? String(localized: "The download failed"))
            return
        }
        placeFile(id: itemId, tempURL: URL(fileURLWithPath: path),
                  sha256: result["sha256"] as? String)
    }

    private func pauseRustDownload(id: UUID) {
        if let index = downloads.firstIndex(where: { $0.id == id }),
           let url = downloads[index].sourceURL {
            // 暂停检查点必须与周期检查点同口径（v0.9.19 F4）：此前这里不带
            // 验证器，一暂停就把带 ETag/Last-Modified 的检查点覆盖成空——
            // 重启续传时无法再识别资源变化。
            let validator = rustValidators[id]
            let checkpoint = RustDownloadCheckpoint(
                url: url.absoluteString,
                path: Self.rustTempPath(id).path,
                total: downloads[index].totalBytes,
                connections: downloads[index].rustConnections,
                speedLimit: downloads[index].speedLimit,
                etag: validator?.etag,
                lastModified: validator?.lastModified,
                contentLength: validator?.contentLength)
            if let data = try? JSONEncoder().encode(checkpoint) {
                try? data.write(to: Self.checkpointFile(id), options: .atomic)
            }
            downloads[index].rustCheckpoint = checkpoint
        }
        rustDownloads[id]?.send(["control": "pause"])
    }

    /// 启动后自动续传（v0.9.13 ①-1）：只处理"进程退出导致的中断"，
    /// 人工暂停/排队不动；WebKit 行标失败并提示重开页面。
    private func autoResumeInterruptedRows() {
        var resumed = 0
        for index in downloads.indices {
            guard downloads[index].state == .inProgress,
                  !downloads[index].isPaused,
                  !downloads[index].isQueued,
                  !startedThisSession.contains(downloads[index].id),
                  activeTasks[downloads[index].id] == nil,
                  rustDownloads[downloads[index].id] == nil else { continue }
            let id = downloads[index].id
            switch downloads[index].engine {
            case .some(.directHTTP):
                guard activeTasks[id] == nil else { continue }
                restartURLSessionDownload(at: index)
                resumed += 1
            case .some(.rust):
                guard let checkpoint = downloads[index].rustCheckpoint else {
                    downloads[index].state = .failed
                    downloads[index].error = "Interrupted by app restart; resume from the original link."
                    continue
                }
                startRustResume(itemId: id, checkpoint: checkpoint)
                resumed += 1
            case .some(.webKit), .none:
                downloads[index].state = .failed
                downloads[index].error = "Interrupted by app restart; open the page again to resume."
            }
        }
        if resumed > 0 {
            saveHistory()
            Log.downloads.info("auto-resumed \(resumed) interrupted download(s)")
        }
    }

    /// 用已持久化的 resumeData/sourceURL 重启一行 URLSession 下载。
    private func restartURLSessionDownload(at index: Int) {
        let id = downloads[index].id
        guard let sourceURL = downloads[index].sourceURL else { return }
        let data = downloads[index].resumeData.flatMap { $0.isEmpty ? nil : $0 }
        attachURLSessionTask(itemID: id, sourceURL: sourceURL, resumeData: data)
    }

    private func resumeRustDownload(id: UUID) {
        rustDownloads[id]?.send(["control": "resume"])
    }

    /// 该行是否支持真限速（只有 Rust 引擎有字节级预算；v0.9.2 件 1）。
    func speedLimitSupported(id: UUID) -> Bool {
        downloads.first(where: { $0.id == id })?.usesRustEngine == true
    }

    /// 每下载限速（v0.8.99）：运行中的 Rust 行经控制行即时生效；暂停行写入检查点。
    func setSpeedLimit(id: UUID, bytesPerSecond: Int) {
        guard let index = downloads.firstIndex(where: { $0.id == id }) else { return }
        // 非 Rust 行没有执行通道——不接收假控制（UI 也不显示该菜单）。
        guard downloads[index].usesRustEngine else { return }
        downloads[index].speedLimit = max(0, bytesPerSecond)
        if let checkpoint = downloads[index].rustCheckpoint {
            var updated = checkpoint
            updated.speedLimit = downloads[index].speedLimit
            downloads[index].rustCheckpoint = updated
            if let data = try? JSONEncoder().encode(updated) {
                try? data.write(to: Self.checkpointFile(id), options: .atomic)
            }
        }
        rustDownloads[id]?.send(["control": "limit",
                                 "bytesPerSecond": downloads[index].speedLimit])
        saveHistory()
    }

    private func cancelRustDownload(id: UUID) {
        rustDownloads[id]?.send(["control": "cancel"])
        rustDownloads[id] = nil
        rustValidators[id] = nil
        try? FileManager.default.removeItem(at: Self.checkpointFile(id))
    }

    /// 重启后恢复：用检查点重新起引擎（保留分片、按上次总大小校验）。
    private func startRustResume(itemId: UUID, checkpoint: RustDownloadCheckpoint) {
        guard let index = downloads.firstIndex(where: { $0.id == itemId }),
              let url = URL(string: checkpoint.url) else { return }
        downloads[index].isPaused = false
        downloads[index].state = .inProgress
        downloads[index].error = nil
        downloads[index].lastUpdateTime = Date()
        Task { @MainActor [weak self] in
            await self?.startRustDownload(itemId: itemId, sourceURL: url, resume: checkpoint)
        }
    }

    fileprivate func finishURLSessionDownload(id: UUID, tempURL: URL?, response: URLResponse?, error: Error?) {
        activeTasks[id] = nil
        if let error {
            let resumeData = (error as NSError).userInfo[NSURLSessionDownloadTaskResumeData] as? Data
            // 暂停 = cancel(byProducingResumeData:)，取消也会以 -999 走到这里。
            // 行要保持"暂停"：不能用 nil 覆盖 pauseAction 刚写下的 resumeData，
            // 更不能把行判成失败（v0.8.80 实测）。
            if downloads.first(where: { $0.id == id })?.isPaused == true {
                if let resumeData, !resumeData.isEmpty {
                    storeResumeData(resumeData, for: id, portable: true)
                }
                return
            }
            storeResumeData(resumeData, for: id, portable: true)
            fail(id: id, message: DownloadFailure.describe(error))
            return
        }
        // A 4xx/5xx response still "succeeds" as a transfer — the payload is
        // the server's error page. Never write that as the downloaded file.
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            fail(id: id, message: DownloadFailure.httpStatus(http.statusCode))
            return
        }
        guard let tempURL else {
            fail(id: id, message: String(localized: "The download produced no file"))
            return
        }
        placeFile(id: id, tempURL: tempURL)
    }

    /// 把完成的临时文件落到目标位置（保存面板、自动归档、完成标记）。
    /// URLSession 与 Rust 引擎两条路径共用。
    private func placeFile(id: UUID, tempURL: URL, sha256: String? = nil) {
        guard let i = downloads.firstIndex(where: { $0.id == id }) else { return }
        var destination = resolveDestination(for: downloads[i].filename)
        var userChoseDestination = false
        // 设置 ▸ Downloads ▸ Ask where to save each file：落盘前弹保存
        // 面板（此时已有完整文件名建议，比 Safari 在开始时猜名字更准）。
        if AppPrefs.defaults.object(forKey: "askWhereToSaveDownloads") as? Bool ?? false {
            let panel = NSSavePanel()
            panel.nameFieldStringValue = downloads[i].filename
            panel.directoryURL = downloadFolder
            panel.canCreateDirectories = true
            if panel.runModal() == .OK, let chosen = panel.url {
                destination = chosen
                userChoseDestination = true
            }
        }
        try? FileManager.default.removeItem(at: Self.resumeFile(id))
        do {
            try FileManager.default.moveItem(at: tempURL, to: destination)
        } catch {
            // 静默吞掉的话 UI 显示完成、目标位置没有文件（BUG-5）。
            Log.downloads.error("download move failed: \(error.localizedDescription, privacy: .public)")
            fail(id: id, message: "Could not move file into place: \(error.localizedDescription)")
            return
        }
        // 自动归档（v0.8.0，默认关）：只整理落在下载目录根部的文件；用户在
        // 保存面板里手选的目标绝不动。
        if !userChoseDestination,
           AppPrefs.defaults.bool(forKey: "downloads.organizeByType"),
           destination.deletingLastPathComponent().standardizedFileURL == downloadFolder.standardizedFileURL {
            let organized = organizedDestination(for: destination,
                                                 type: downloads[i].fileType)
            if organized != destination {
                do {
                    try FileManager.default.moveItem(at: destination, to: organized)
                    destination = organized
                } catch {
                    Log.downloads.error("download organize failed: \(error.localizedDescription, privacy: .public)")
                }
            }
        }
        downloads[i].fileURL = destination
        downloads[i].sha256 = sha256
        complete(id: id)
        // 完成动作（v0.8.99）：自动打开优先于 Finder 显示。
        if AppPrefs.defaults.bool(forKey: "downloads.openWhenDone") {
            NSWorkspace.shared.open(destination)
        } else if AppPrefs.defaults.bool(forKey: "downloads.revealWhenDone") {
            NSWorkspace.shared.activateFileViewerSelecting([destination])
        }
    }

    /// 完成文件按类型归档到下载目录子文件夹（Images/Documents/Archives/...）。
    private func organizedDestination(for source: URL, type: DownloadItem.FileType) -> URL {
        let folder: String = switch type {
        case .image: "Images"
        case .video: "Video"
        case .audio: "Audio"
        case .document: "Documents"
        case .archive: "Archives"
        case .application: "Apps"
        case .other: "Other"
        }
        let dir = downloadFolder.appendingPathComponent(folder, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return FilePathing.uniqueURL(in: dir, for: source.lastPathComponent)
    }

    /// Stashes resume data on the item (in-memory) so pause/retry can
    /// continue the partial transfer, and fires any resume request that was
    /// parked while the checkpoint was in flight.
    func storeResumeData(_ data: Data?, for id: UUID, portable: Bool = false) {
        Log.downloads.info("resume checkpoint item=\(id.uuidString, privacy: .public) bytes=\(data?.count ?? -1, privacy: .public) portable=\(portable, privacy: .public)")
        guard let i = downloads.firstIndex(where: { $0.id == id }) else { return }
        downloads[i].resumeData = data
        // 只有 URLSession 的 resumeData 跨重启可用（v0.8.80）。
        if portable, let data, !data.isEmpty {
            try? data.write(to: Self.resumeFile(id), options: .atomic)
        } else if data == nil || data?.isEmpty == true {
            try? FileManager.default.removeItem(at: Self.resumeFile(id))
        }
        if let data, !data.isEmpty {
            if pendingResumeIDs.remove(id) != nil {
                performResume(id: id)
            }
        } else {
            // WebKit cannot checkpoint this transfer — a parked resume (or a
            // later one) must restart from the source instead.
            downloads[i].resumeUnavailable = true
            if pendingResumeIDs.remove(id) != nil {
                restartFromSource(id: id)
            }
        }
    }

    /// HEAD 读资源验证器；失败/没有验证器时返回 nil（续传交给引擎 total 校验）。
    nonisolated private static func headValidator(url: URL) async -> DownloadBoundaryCore.Validator? {
        var request = URLRequest(url: url, timeoutInterval: 6)
        request.httpMethod = "HEAD"
        let config = URLSessionConfiguration.ephemeral
        ProxyEnvironment.apply(to: config)
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        guard let (_, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else { return nil }
        let headers = http.allHeaderFields
        func header(_ name: String) -> String? {
            headers.first { ($0.key as? String)?.caseInsensitiveCompare(name) == .orderedSame }
                .map { String(describing: $0.value) }
        }
        let validator = DownloadBoundaryCore.Validator(
            etag: header("ETag"),
            lastModified: header("Last-Modified"),
            contentLength: http.expectedContentLength > 0 ? http.expectedContentLength : nil)
        guard validator.etag != nil || validator.lastModified != nil
                || validator.contentLength != nil else { return nil }
        return validator
    }

    /// 至少一个强验证器相同才算同一资源；长度变化也算冲突。
    nonisolated static func validatorsConflict(_ stored: DownloadBoundaryCore.Validator,
                                               _ remote: DownloadBoundaryCore.Validator) -> Bool {
        if let a = stored.etag, let b = remote.etag, !a.isEmpty, !b.isEmpty {
            return a != b
        }
        if let a = stored.lastModified, let b = remote.lastModified, !a.isEmpty, !b.isEmpty {
            return a != b
        }
        if let a = stored.contentLength, let b = remote.contentLength, a > 0, b > 0 {
            return a != b
        }
        return false
    }

    /// 资源变了：删掉临时文件与全部分片，避免错位拼接。
    nonisolated private static func clearRustParts(path: String) {
        let fm = FileManager.default
        let url = URL(fileURLWithPath: path)
        let name = url.lastPathComponent
        guard let files = try? fm.contentsOfDirectory(
            at: url.deletingLastPathComponent(), includingPropertiesForKeys: nil) else { return }
        for file in files {
            let component = file.lastPathComponent
            guard component == name || component.hasPrefix(name + ".part") else { continue }
            try? fm.removeItem(at: file)
        }
    }

    /// Maps transfer failures to short, actionable localized messages.
    enum DownloadFailure {
        static func describe(_ error: Error) -> String {
            if let urlError = error as? URLError {
                switch urlError.code {
                case .notConnectedToInternet: return String(localized: "No internet connection")
                case .networkConnectionLost: return String(localized: "Connection lost")
                case .timedOut: return String(localized: "Connection timed out")
                case .cannotFindHost, .dnsLookupFailed: return String(localized: "Server not found")
                case .cannotConnectToHost: return String(localized: "Could not connect to the server")
                case .secureConnectionFailed, .serverCertificateUntrusted:
                    return String(localized: "Secure connection failed")
                default: break
                }
            }
            return error.localizedDescription
        }

        static func httpStatus(_ code: Int) -> String {
            switch code {
            case 401, 403: return String(localized: "Server requires authentication")
            case 404: return String(localized: "File not found on the server (404)")
            case 408: return String(localized: "Request timed out")
            case 500...599: return String(localized: "Server error (\(code))")
            default: return String(localized: "Server returned HTTP \(code)")
            }
        }
    }

    private func notifyDownload(filename: String) {
        NSApp.requestUserAttention(.informationalRequest)
        // NSUserNotification was deprecated in macOS 11; UserNotifications is
        // the replacement. The authorization prompt is shown once — macOS
        // remembers the decision, so a repeated request is a no-op.
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = "下载完成"
            content.body = filename
            let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
            center.add(request)
        }
    }

    // MARK: - Completion notification throttle & Dock badge

    /// Completions inside this window collapse into ONE notification —
    /// a 10-file batch must not ring the bell ten times.
    private var completedBuffer = 0
    private var notificationTask: Task<Void, Never>?

    private func queueCompletionNotification(filename: String, fileURL: URL?) {
        completedBuffer += 1
        notificationTask?.cancel()
        notificationTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, let self, self.completedBuffer > 0 else { return }
            let count = self.completedBuffer
            self.completedBuffer = 0
            self.notifyCompleted(count: count, lastFilename: filename, fileURL: fileURL)
        }
    }

    private func notifyCompleted(count: Int, lastFilename: String, fileURL: URL?) {
        // 设置 ▸ General ▸ Downloads ▸ 通知开关。直读 UserDefaults（与
        // suspendAfterMinutes 同款模式）——改设置即时生效，无需重启。
        guard AppPrefs.defaults.object(forKey: "downloadNotifications") as? Bool ?? true else {
            return
        }
        NSApp.requestUserAttention(.informationalRequest)
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            // v0.8.5：下载完成通知带操作按钮（Open / Show in Finder）。
            content.categoryIdentifier = "DOWNLOAD_COMPLETE"
            if let fileURL { content.userInfo = ["filePath": fileURL.path] }
            if count == 1 {
                content.title = String(localized: "Download Complete")
                content.body = lastFilename
            } else {
                content.title = String(localized: "Downloads Complete")
                content.body = String(localized: "\(count) files finished downloading")
            }
            let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
            center.add(request)
        }
    }

    /// Mirror the active-download count on the Dock icon; clear when idle.
    private func syncDockBadge() {
        guard AppPrefs.defaults.object(forKey: "downloadDockBadge") as? Bool ?? true else {
            NSApp.dockTile.badgeLabel = nil
            return
        }
        NSApp.dockTile.badgeLabel = hasActive ? "\(activeCount)" : nil
    }
}

/// Bridges `URLSessionDownloadDelegate` callbacks into the (MainActor)
/// `DownloadStore`. The task's `taskDescription` carries the item id.
private final class StoreDownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    weak var store: DownloadStore?

    init(store: DownloadStore) {
        self.store = store
        super.init()
    }

    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard let id = downloadTask.taskDescription.flatMap(UUID.init(uuidString:)) else { return }
        Task { @MainActor [weak store] in
            store?.updateProgress(id: id, totalBytes: totalBytesExpectedToWrite, downloadedBytes: totalBytesWritten)
        }
    }

    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        // The file at `location` is deleted as soon as this method returns —
        // move it somewhere stable before hopping to the main actor.
        let stable = FileManager.default.temporaryDirectory
            .appendingPathComponent("desire-dl-\(UUID().uuidString)")
        do {
            try FileManager.default.moveItem(at: location, to: stable)
        } catch {
            // location 在本方法返回后即被删除——移动失败这个下载就丢了，必须留痕。
            Log.downloads.error("download stash failed: \(error.localizedDescription, privacy: .public)")
        }
        guard let id = downloadTask.taskDescription.flatMap(UUID.init(uuidString:)) else { return }
        let response = downloadTask.response
        Task { @MainActor [weak store] in
            store?.finishURLSessionDownload(id: id, tempURL: stable, response: response, error: nil)
        }
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error,
              let downloadTask = task as? URLSessionDownloadTask,
              let id = downloadTask.taskDescription.flatMap(UUID.init(uuidString:)) else { return }
        // Success already went through didFinishDownloadingTo.
        let response = downloadTask.response
        Task { @MainActor [weak store] in
            store?.finishURLSessionDownload(id: id, tempURL: nil, response: response, error: error)
        }
    }
}

private struct HistoryItem: Codable {
    let id: UUID
    var filename: String
    var fileURL: URL?
    var totalBytes: Int64
    var downloadedBytes: Int64
    var state: String
    var error: String?
    var sourceURL: URL?
    var priority: Int
    var startTime: Date
    /// Restored rows must come back PAUSED (with no live transfer behind
    /// them); without this they loaded as fake-active zombie rows.
    var isPaused: Bool = false
    /// URLSession 的 resumeData 可跨重启（v0.8.80）；旧的存档没有这个键 = false。
    var portableResume: Bool = false
    /// 自身限速（v0.8.99；旧存档没有这个键 = 不限）。
    var speedLimit: Int?
    /// 排队标记（v0.9.3 件 1-1）：此前只在内存里，重启后排队行会伪装成
    /// 用户暂停，`Resume All` 还能绕过并发闸门；持久化后仍按"等待空位"恢复。
    var queued: Bool = false
    /// 排队原因：true = 等下载时段窗口（旧存档没有该键）。
    var waitingForWindow: Bool?
    /// 承载引擎（v0.9.13 ①-1；旧存档缺键 = nil）。
    var engine: String?
    /// 完成文件完整性基线 SHA-256（v0.9.38 B-09；旧存档缺键 = nil）。
    var sha256: String?

    init(_ item: DownloadItem) {
        id = item.id
        filename = item.filename
        fileURL = item.fileURL
        totalBytes = item.totalBytes
        downloadedBytes = item.downloadedBytes
        state = item.state.rawValue
        error = item.error
        sourceURL = item.sourceURL
        priority = item.priority.rawValue
        startTime = item.startTime
        isPaused = item.isPaused
        portableResume = item.portableResume
        speedLimit = item.speedLimit
        queued = item.isQueued
        waitingForWindow = item.isWaitingForWindow
        engine = item.engine?.rawValue
        sha256 = DownloadVerificationCore.normalizedDigest(item.sha256)
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        filename = try container.decode(String.self, forKey: .filename)
        fileURL = try container.decodeIfPresent(URL.self, forKey: .fileURL)
        totalBytes = try container.decode(Int64.self, forKey: .totalBytes)
        downloadedBytes = try container.decode(Int64.self, forKey: .downloadedBytes)
        state = try container.decode(String.self, forKey: .state)
        error = try container.decodeIfPresent(String.self, forKey: .error)
        sourceURL = try container.decodeIfPresent(URL.self, forKey: .sourceURL)
        priority = try container.decode(Int.self, forKey: .priority)
        startTime = try container.decode(Date.self, forKey: .startTime)
        // Pre-2026-09 blobs have no isPaused key.
        isPaused = try container.decodeIfPresent(Bool.self, forKey: .isPaused) ?? false
        portableResume = try container.decodeIfPresent(Bool.self, forKey: .portableResume) ?? false
        speedLimit = try container.decodeIfPresent(Int.self, forKey: .speedLimit)
        queued = try container.decodeIfPresent(Bool.self, forKey: .queued) ?? false
        waitingForWindow = try container.decodeIfPresent(Bool.self, forKey: .waitingForWindow)
        engine = try container.decodeIfPresent(String.self, forKey: .engine)
        sha256 = try container.decodeIfPresent(String.self, forKey: .sha256)
    }

    func toDownloadItem() -> DownloadItem {
        var item = DownloadItem(
            id: id, filename: filename, fileURL: fileURL,
            totalBytes: totalBytes, downloadedBytes: downloadedBytes,
            state: DownloadItem.State(rawValue: state) ?? .failed,
            error: error, cancel: nil, sourceURL: sourceURL,
            priority: DownloadItem.Priority(rawValue: priority) ?? .normal,
            startTime: startTime
        )
        item.isPaused = isPaused && state == DownloadItem.State.inProgress.rawValue
        item.portableResume = portableResume
        item.speedLimit = speedLimit ?? 0
        item.isQueued = queued
        item.isWaitingForWindow = waitingForWindow
        item.engine = engine.flatMap(DownloadResidencyCore.Kind.init(rawValue:))
        item.sha256 = DownloadVerificationCore.normalizedDigest(sha256)
        return item
    }
}

func formatBytes(_ bytes: Int64) -> String {
    let formatter = ByteCountFormatter()
    // .useBytes matters: without it a 32-byte file rounds to "0 KB".
    formatter.allowedUnits = [.useBytes, .useKB, .useMB, .useGB]
    formatter.countStyle = .file
    return formatter.string(fromByteCount: bytes)
}

func formatSpeed(_ bytesPerSecond: Int64) -> String {
    let formatter = ByteCountFormatter()
    formatter.allowedUnits = [.useKB, .useMB, .useGB]
    formatter.countStyle = .file
    return formatter.string(fromByteCount: bytesPerSecond) + "/s"
}

func formatTimeRemaining(_ seconds: TimeInterval) -> String {
    guard seconds > 0 else { return "" }
    let hours = Int(seconds) / 3600
    let minutes = (Int(seconds) % 3600) / 60
    let secs = Int(seconds) % 60

    if hours > 0 {
        return String(localized: "\(hours)h \(minutes)m")
    } else if minutes > 0 {
        return String(localized: "\(minutes)m \(secs)s")
    } else {
        return String(localized: "\(secs)s")
    }
}


extension Notification.Name {
    /// 一个传输名额空出（下载完成/失败/移除/暂停）——各 webview 协调器的
    /// 等待队列监听它做回泵（v0.7.19 并发上限）。
    static let downloadSlotFreed = Notification.Name("desire.downloadSlotFreed")
    /// 一条下载完成（v0.8.16 面板本周统计刷新用）。
    static let downloadCompletedNotification = Notification.Name("desire.downloadCompleted")
}
