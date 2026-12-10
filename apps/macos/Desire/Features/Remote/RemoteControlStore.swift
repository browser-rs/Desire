import AppKit
import Combine
import CoreImage
import CryptoKit
import Foundation
import LocalAuthentication
import os   // MemberImportVisibility：Log.app（os.Logger）
import Security

/// 专用 WebSocket 会话代理：open/close 事件打点（诊断收发问题）。
/// CONC-5：此前闭包属性在主线程写、URLSession delegate 队列读（@unchecked
/// 下的真数据竞争）。改为只持 weak store（**初始化后无可变状态**），事件统一
/// 跳回主 actor——delegate 本身真正线程安全，不再需要同步原语。
final class RemoteWSDelegate: NSObject, URLSessionWebSocketDelegate, @unchecked Sendable {
    private weak var store: RemoteControlStore?

    init(store: RemoteControlStore?) {
        self.store = store
    }

    func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask,
                    didOpenWithProtocol protocol: String?) {
        RemoteControlStore.remoteDebug("ws didOpen protocol=\(`protocol` ?? "none")")
        Task { @MainActor [weak self] in self?.store?.noteLinkActivity() }
    }

    func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask,
                    didCloseWith closeCode: URLSessionWebSocketTask.CloseCode, reason: Data?) {
        RemoteControlStore.remoteDebug("ws didClose code=\(closeCode.rawValue)")
        Task { @MainActor [weak self] in self?.store?.noteLinkActivity() }
    }
}

/// 远程控制（Mac 被控端）：手机经 api 中继远程对话本机 Agent，
/// **工作仍全部在本地执行**，手机只发指令、看进度、批确认。
///
/// 传输拓扑（服务端可水平扩展，连接无状态，照 Trove im_ws 模式）：
/// - **上行一律 REST** `POST /remote/push`（本端帧 = 快照/回包，E2E 密文，
///   快照带 replace=true：新帧作废收件信箱 pending 旧帧）。
/// - **下行 = WS 频道订阅（express，即时） + `GET /remote/pull`（1s 兜底）**，
///   两条路径按信箱行 id 去重后走同一处理函数。WS 不承载业务帧。
/// - WS 服务端 20s Ping 保活（防 LB 空闲回收）；客户端 20s sendPing 探活，
///   探活失败即触发重连（半开连接 ≤20s 内暴露）。
/// - 连接状态由"最近一次链路活动"（WS 帧/REST 成功）驱动，不再凭
///   `task.resume()` 想当然置 .online。
/// - 配对：设置页生成一次性配对码（10 分钟）+ 本机会话密钥（256 位随机，
///   Keychain 持久），二维码携带 `服务器/码/密钥/设备id`。服务器只见密文。
///   认领后服务器向桌面频道发布 `pairing_claimed` 通知 → 二维码自动收起
///   （Redis 未配置时降级为二维码显示期间的 2s 设备数轮询兜底）。
@MainActor
final class RemoteControlStore: ObservableObject {

    /// 远程链路诊断日志（/tmp/remote_mac_debug.log）——排查链路问题用，
    /// 只在关键事件打点、量极小；后续稳定可移除。
    private nonisolated(unsafe) static var debugHandle: FileHandle?
    private nonisolated static let debugQueue = DispatchQueue(label: "me.siwi.Desire.remote-debug")

    nonisolated static func remoteDebug(_ line: String) {
        let path = "/tmp/remote_mac_debug.log"
        let stamp = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
        let text = "[\(stamp)] \(line)\n"
        // PERF-5：句柄常驻 + 串行队列——此前每条日志同步开关一次文件。
        debugQueue.sync {
            if debugHandle == nil {
                FileManager.default.createFile(atPath: path, contents: nil)
                debugHandle = FileHandle(forWritingAtPath: path)
            }
            guard let handle = debugHandle else { return }
            handle.seekToEndOfFile()
            handle.write(Data(text.utf8))
        }
        if debugHandle == nil {
            try? text.write(toFile: path, atomically: true, encoding: .utf8)
        }
    }

    enum ConnectionState: Equatable {
        case off
        case connecting
        case online
        case error(String)
    }

    struct ActivePairing {
        let code: String
        let expiresAt: Date
        let qrImage: NSImage?
    }

    @Published private(set) var isEnabled: Bool
    @Published private(set) var connection: ConnectionState = .off

    /// 审批透传（v0.8.11）：手机在线时 Mac 面板**不呈现**审批卡（互斥——
    /// 远端先响应为准），改由快照的 approval 载荷在手机上弹。开关默认开；
    /// 手机关掉 = 两端照常各自呈现（旧行为）。连通判定含 connecting——
    /// 弹审批的瞬间恰在重连时按"在线"处理（宁可 Mac 不弹，不要两头弹）。
    @Published var approvalForwardingEnabled = true
    /// 手机是否声明支持结构化审批（v0.9.12）：旧客户端不声明 → outbound/
    /// purchase 不让手机盲批，Mac 显示完整卡。
    @Published private(set) var remoteStructuredApprovals = false

    var isRemoteAttached: Bool {
        guard approvalForwardingEnabled,
              connection == .online || connection == .connecting else { return false }
        // 结构化出站/购买审批必须展示收件人/金额；旧 iOS 载荷只有 summary。
        // 在 iOS 能力协商落地前，宁可让 Mac 面板显示完整卡，也绝不让手机盲批。
        if let pending = remoteSession?.pendingApproval,
           pending.purchase != nil || pending.outbound != nil,
           !remoteStructuredApprovals {
            return false
        }
        return true
    }
    @Published private(set) var activePairing: ActivePairing?
    @Published private(set) var pairedDevices: [SyncAPIClient.RemotePairedDevice] = []

    private let syncStore: SyncStore
    private let defaults = AppPrefs.defaults
    private let enabledKey = "remote.enabled"
    private let sessionKeyAccount = "remote.session-key"
    /// 服务端 base（与 Sync 同源）。
    private var baseURL: String { syncStore.serverBaseURL }

    private var webSocketTask: URLSessionWebSocketTask?
    private lazy var wsDelegate = RemoteWSDelegate(store: self)
    /// CONC-5：connect 的内层 Task 须存句柄——teardown 后仍可能在 await 令牌
    /// 期间继续执行，把刚拆掉的连接"复活"（双活连接 / 旧 URLSession 泄漏）。
    private var connectTask: Task<Void, Never>?
    private var wsSession: URLSession?
    private var receiveTask: Task<Void, Never>?
    private var reconnectTask: Task<Void, Never>?
    private var wsPingTask: Task<Void, Never>?
    /// 链路心跳定时器：pull 兜底 + 快照推送 + 状态评估 + 认领检测，1s 一拍。
    private var linkTimer: Timer?

    /// 链路活动（WS 帧到达 / REST 成功）；8s 内有活动 = online。
    private var lastLinkActivity = Date.distantPast
    private var consecutivePollFailures = 0
    private var lastPollError: String?
    private var lastForcedPush = Date.distantPast
    private var lastSnapshotJSON = ""
    /// PERF-5：廉价指纹（见 pushSnapshot）。
    private var lastSnapshotFingerprint: Int?

    /// Sync 账号状态订阅：登出时联动关闭远程（远程鉴权全靠 Sync 的 token）。
    private var authObserver: AnyCancellable?
    private var lastAuthState: SyncStore.AuthState = .signedOut

    init(syncStore: SyncStore) {
        self.syncStore = syncStore
        isEnabled = defaults.bool(forKey: enabledKey)
        lastAuthState = syncStore.authState
        // 账号一登出，远程就彻底不可用了（没有 access token）。此前只把
        // `connection` 静默置成 .off，开关的持久化真值仍是 true——设置页于是
        // 一直显示"远程开启"，用户以为手机还能连上；心跳定时器也在空转。
        authObserver = syncStore.$authState
            .removeDuplicates()
            .sink { [weak self] state in
                Task { @MainActor in self?.authStateChanged(state) }
            }
    }

    /// 只在「已登录 → 登出」这一次转换上联动。启动时 `authState` 初值就是
    /// signedOut（Keychain 尚未读完），不能把它误当成"用户刚登出"。
    private func authStateChanged(_ state: SyncStore.AuthState) {
        let previous = lastAuthState
        lastAuthState = state
        guard case .signedIn = previous, case .signedOut = state else { return }
        shutDownForSignOut()
    }

    /// 登出后的收尾：关开关（持久化）、拆链路、停定时器、清设备与配对码。
    private func shutDownForSignOut() {
        setEnabled(false)      // 内含 teardownLink + 定时器失效 + connection = .off
        pairedDevices = []
        activePairing = nil
        lastSnapshotJSON = ""
    }

    // MARK: - 开关

    func setEnabled(_ enabled: Bool) {
        isEnabled = enabled
        defaults.set(enabled, forKey: enabledKey)
        if enabled {
            startLinkLoop()
            connect()
        } else {
            disconnect()
        }
    }

    /// 启动入口（AppState.init 调；内部自判条件，不占启动路径）。
    func startIfEnabled() {
        guard isEnabled else { return }
        startLinkLoop()
        connect()
    }

    private func disconnect() {
        teardownLink()
        linkTimer?.invalidate()
        linkTimer = nil
        lastLinkActivity = .distantPast
        consecutivePollFailures = 0
        connection = .off
    }

    /// 只拆 WS（REST 链路独立于 WS 存活），不动定时器。
    private func teardownLink() {
        connectTask?.cancel()
        connectTask = nil
        webSocketTask?.cancel(with: .goingAway, reason: nil)
        webSocketTask = nil
        wsSession?.invalidateAndCancel()
        wsSession = nil
        receiveTask?.cancel()
        receiveTask = nil
        wsPingTask?.cancel()
        wsPingTask = nil
        reconnectTask?.cancel()
        reconnectTask = nil
    }

    // MARK: - 链路心跳循环（1s：pull 兜底 + 快照推送 + 状态评估 + 认领检测）

    private func startLinkLoop() {
        guard linkTimer == nil else { return }
        let timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.tick()
            }
        }
        linkTimer = timer
        tick()
    }

    private func tick() {
        evaluateConnection()
        pollInbox()
        // 快照 15s 强推一拍兜底（平时变化才发）：手机错过一帧也能在半分钟内追平
        pushSnapshot(force: Date().timeIntervalSince(lastForcedPush) > 15)
        notifyTurnCompletionIfNeeded()
        claimWatchTick()
        pollPendingBlobs()
    }

    /// Remote 完成通知（0.6.8）：回合 busy→idle 沿检测到就往 controller lane
    /// 发一帧 `turnDone`——手机端收到后按自身前后台决定是否弹本地通知
    /// （iOS 对前台 app 默认不展示本地通知，正好是"页面在前台就不打扰"）。
    /// 失败收场的回合同样通知——用户要知道它停了。**只在已配对时发**。
    private var lastTickBusy = false
    private func notifyTurnCompletionIfNeeded() {
        let busyNow = remoteSession?.isProcessing ?? false
        defer { lastTickBusy = busyNow }
        guard lastTickBusy, !busyNow, isEnabled, sessionKeyB64 != nil,
              let session = remoteSession else { return }
        let title = session.conversationId
            .flatMap { AppState.live?.conversationStore.conversation(for: $0)?.title }
        let snippet = session.messages.last(where: { $0.role == .assistant })
            .flatMap { $0.content.map { String($0.prefix(160)) } }
        sendInner(["t": "turnDone",
                   "text": title ?? String(localized: "Conversation"),
                   "body": snippet ?? String(localized: "Turn finished.")])
    }

    func noteLinkActivity() {
        lastLinkActivity = Date()
        consecutivePollFailures = 0
        if connection != .online { connection = .online }
    }

    /// 状态诚实化：online = 8s 内有链路活动；连续 3 次 pull 失败才报 error
    /// （单次网络抖动不打脸）。
    private func evaluateConnection() {
        guard isEnabled else {
            if connection != .off { connection = .off }
            return
        }
        guard case .signedIn = syncStore.authState else {
            if connection != .off { connection = .off }
            return
        }
        if consecutivePollFailures >= 3 {
            let message = lastPollError ?? String(localized: "Sync server error")
            if connection != .error(message) { connection = .error(message) }
            return
        }
        let fresh = Date().timeIntervalSince(lastLinkActivity) < 8
        let target: ConnectionState = fresh ? .online : .connecting
        if connection != target { connection = target }
    }

    // MARK: - WS（下行订阅 + 探活；断线 5s 退避重连）

    private func connect() {
        guard isEnabled, case .signedIn = syncStore.authState else { return }
        // **无条件先拆旧连接**：旧 task 残留（死 socket）会吞掉所有重连——
        // 曾经的"existing task 早退"就是重连永久停摆的根因。
        teardownLink()
        connectTask = Task { @MainActor in
            do {
                let token = try await syncStore.remoteAuthToken()
                // await 期间可能被 teardown/disconnect 拆过场——此时绝不能再
                // 碰连接属性（复活刚拆除的连接 = 双活 + 泄漏，CONC-5）。
                guard !Task.isCancelled else { return }
                guard let url = Self.remoteWSURL(base: self.baseURL, deviceID: self.syncStore.deviceID) else {
                    self.connection = .error(String(localized: "Invalid sync server address"))
                    return
                }
                var request = URLRequest(url: url)
                request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
                // 专用会话（非 .shared）+ 显式禁代理：系统代理会中转 localhost WS
                // 并把服务器写入的下行帧吞在代理侧（下行全灭的根因假设，实测验证）
                let config = URLSessionConfiguration.ephemeral
                config.connectionProxyDictionary = [:]
                guard !Task.isCancelled else { return }
                let session = URLSession(configuration: config, delegate: self.wsDelegate, delegateQueue: nil)
                self.wsSession = session
                let task = session.webSocketTask(with: request)
                self.webSocketTask = task
                task.resume()
                Self.remoteDebug("ws resumed url=\(url.absoluteString)")
                self.startPingLoop(task)
                self.startReceiving(task)
            } catch {
                Self.remoteDebug("connect failed: \(error.localizedDescription)")
                self.scheduleReconnect()
            }
        }
    }

    /// https → wss / http → ws，拼 `/remote/ws?role=desktop&device=<id>`。
    static func remoteWSURL(base: String, deviceID: String) -> URL? {
        var wsBase = base
        if wsBase.hasPrefix("https://") {
            wsBase = "wss://" + wsBase.dropFirst("https://".count)
        } else if wsBase.hasPrefix("http://") {
            wsBase = "ws://" + wsBase.dropFirst("http://".count)
        }
        return URL(string: "\(wsBase)/remote/ws?role=desktop&device=\(deviceID)")
    }

    private func scheduleReconnect() {
        guard isEnabled, case .signedIn = syncStore.authState, reconnectTask == nil else { return }
        reconnectTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(5))
            reconnectTask = nil
            self.connect()
        }
    }

    /// 20s sendPing：保活 + 半开连接探活。探活失败 = 链路已死，走统一断开路径
    /// （NAT/对端静默掉线时 receive() 会永远挂着，只有 ping 能暴露）。
    private func startPingLoop(_ task: URLSessionWebSocketTask) {
        wsPingTask?.cancel()
        wsPingTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(20))
                guard !Task.isCancelled else { break }
                await MainActor.run { RemoteControlStore.remoteDebug("ws ping →") }
                task.sendPing { [weak self] error in
                    guard let error else { return }
                    RemoteControlStore.remoteDebug("ws ping failed: \(error.localizedDescription)")
                    Task { @MainActor [weak self] in
                        self?.handleDisconnect(dead: task)
                    }
                }
            }
        }
    }

    /// SyncStore 登录态变化时由设置页/AppState 驱动；未登录即断开。
    func syncAuthDidChange() {
        if case .signedOut = syncStore.authState {
            disconnect()
        } else if case .signedIn = syncStore.authState, isEnabled {
            startLinkLoop()
            connect()
        }
    }

    // MARK: - 收帧（express WS + pull 兜底，单一处理路径）

    /// completion 式接收（re-arm 循环）。async receive() 在本 App 的
    /// MainActor 上下文下曾出现永不返回（下行全灭），回调式无此问题。
    /// 接收循环跑在 **非隔离的 detached 任务**里（与脚本验证环境一致），
    /// 帧处理再跳回 MainActor。曾实测：MainActor 隔离的 receive 永不返回
    /// （下行全灭），非隔离上下文同一 API 正常收帧。
    private func startReceiving(_ task: URLSessionWebSocketTask) {
        receiveTask = Task.detached(priority: .utility) { [weak self] in
            while !Task.isCancelled {
                let message: URLSessionWebSocketTask.Message
                do {
                    message = try await task.receive()
                } catch {
                    break
                }
                let text: String
                switch message {
                case .string(let t): text = t
                case .data(let d): text = String(data: d, encoding: .utf8) ?? ""
                @unknown default: continue
                }
                await self?.handleExpressEnvelope(text)
            }
            await self?.handleDisconnect(dead: task)
        }
    }

    private func handleDisconnect(dead: URLSessionWebSocketTask) {
        // 严格身份匹配：teardown（webSocketTask 已 nil 或换了新 task）后，旧
        // 任务的迟到失败/ping 超时绝不能触发重连——否则会把刚建立的**健康**
        // 连接拆掉重建（周期性掉线抖动的根源，CONC-5）。
        guard self.webSocketTask === dead else { return }
        self.webSocketTask = nil
        self.receiveTask = nil
        self.wsPingTask?.cancel()
        self.wsPingTask = nil
        Self.remoteDebug("ws lost → schedule reconnect")
        self.scheduleReconnect()
    }

    /// WS express 帧：`{"id":..,"payload":".."}`（业务，与 pull items 同形）
    /// 或 `{"kind":"notify","event":..}`（服务器控制通知，明文）。
    private func handleExpressEnvelope(_ text: String) {
        NSLog("REMOTE-DBG express: %@", String(text.prefix(160)))
        guard let data = text.data(using: .utf8) else { return }
        if let ctrl = try? SyncJSON.makeDecoder().decode(RemoteNotifyEnvelope.self, from: data),
           ctrl.kind == "notify" {
            if ctrl.event == "pairing_claimed" { handlePairingClaimed() }
            return
        }
        if let item = try? SyncJSON.makeDecoder().decode(SyncAPIClient.RemoteInboxPullItem.self, from: data) {
            noteLinkActivity()
            ingestInboxItems([item])
        }
    }

    /// express 与 pull 共用入口：按行 id 去重 → 解密 → 业务帧。
    /// 去重集**滑动窗淘汰**（超限丢最旧的 100 条）——此前集满 500 一次性
    /// `removeAll()`，窗口内 WS 与 pull 重叠投递的旧行全部重新可命中，
    /// 重放 = 重复派活（消息重复发送/会话重复打开）。
    private func ingestInboxItems(_ items: [SyncAPIClient.RemoteInboxPullItem]) {
        for item in items {
            guard !processedInboxIDs.contains(item.id) else { continue }
            processedInboxIDs.insert(item.id)
            processedInboxOrder.append(item.id)
            queueAck(id: item.id)
            if processedInboxOrder.count > 500 {
                let evict = processedInboxOrder.prefix(100)
                processedInboxOrder.removeFirst(100)
                for id in evict { processedInboxIDs.remove(id) }
            }
            if let inner = Self.decrypt(payloadB64: item.payload, sessionKeyB64: sessionKeyB64) {
                Self.remoteDebug("inner ← \(String(inner.prefix(100)))")
                handleInnerFrame(inner)
            }
        }
    }

    /// 帧回执（v0.8.81 批 4）：500ms 合并一次，最多 200 条/批；失败就把
    /// id 放回队首等下次——绝不让 ack 影响业务处理。
    private func queueAck(id: Int64) {
        guard !pendingAckIDs.contains(id) else { return }
        pendingAckIDs.append(id)
        guard ackTask == nil else { return }
        ackTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard let self, !Task.isCancelled else { return }
            self.ackTask = nil
            self.flushAcks()
        }
    }

    private func flushAcks() {
        guard !ackInFlight, !pendingAckIDs.isEmpty else { return }
        guard isEnabled, case .signedIn = syncStore.authState else { return }
        let batch = Array(pendingAckIDs.prefix(200))
        pendingAckIDs.removeFirst(batch.count)
        ackInFlight = true
        let deviceID = syncStore.deviceID
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.ackInFlight = false }
            guard let token = try? await self.syncStore.remoteAuthToken() else {
                self.pendingAckIDs.insert(contentsOf: batch, at: 0)
                return
            }
            do {
                let deleted = try await SyncAPIClient.remoteAck(
                    baseURL: self.baseURL, accessToken: token,
                    deviceID: deviceID, ids: batch)
                self.lastAckAt = Date()
                self.ackedFrames += batch.count
                Self.remoteDebug("ack \(batch.count) ids, deleted \(deleted)")
            } catch {
                // 旧服务端没有 /remote/ack 或网络抖动：**不重排队**——1s 的
                // pull 兜底会取走这些行；重排会在 404 上形成重试风暴。
                self.pendingAckIDs.removeAll()
                Self.remoteDebug("ack failed (pull fallback will clear): \(error.localizedDescription)")
            }
            // defer 里才清 ackInFlight；这里直接递归会被闸门挡回。等一拍再续
            // （失败时 pending 已清空，不会形成 404 重试风暴）。
            if !self.pendingAckIDs.isEmpty {
                Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .milliseconds(50))
                    self?.flushAcks()
                }
            }
        }
    }

    /// 控制通知信封（明文；服务器生成，无业务数据）。
    nonisolated struct RemoteNotifyEnvelope: Codable {
        var kind: String
        var event: String?
    }

    // MARK: - 业务帧（E2E 解密后）：prompt / cancel / sync。

    private func handleInnerFrame(_ text: String) {
        guard let data = text.data(using: .utf8),
              let inner = try? SyncJSON.makeDecoder().decode(RemoteInnerFrame.self, from: data)
        else { return }
        switch inner.t {
        case "photo-start", "photo-chunk":
            handlePhotoFrame(inner)
            return
        case "file":
            handleFileFrame(inner)
            return
        case "openURL":
            guard let raw = inner.text?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !raw.isEmpty else { return }
            if raw.lowercased().hasPrefix("desire://") {
                if let destination = InternalPages.parse(raw),
                   let tab = TabSessionCoordinator.shared.activeTabManager?.selectedTab {
                    InternalPages.open(destination, in: tab)
                }
            } else if let url = URL(string: raw),
                      ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
                TabSessionCoordinator.shared.activeTabManager?.addTab(url: raw)
            }
        case "prompt":
            let text = inner.text ?? ""
            guard !text.isEmpty else { return }
            // P1-21：基准 = 面板**当前**会话（deliveryTarget 跟随桌面切换）。
            // 此前比对 stale 的 remoteConversationID——手机在会话 A、桌面点开
            // B 后，手机发的消息会静默落进 B。
            let currentSessionID = remoteSession?.conversationId?.uuidString
            if let sid = inner.session, sid != currentSessionID {
                remoteConversationID = sid
                openRemoteConversation()
            }
            guard let target = remoteSession else {
                sendInner(["t": "error", "message": String(localized: "No live agent session")])
                return
            }
            target.sendMessage(text, recordHistory: false)
            pushSnapshot(force: true)
        case "select":
            remoteConversationID = inner.session
            markRemoteSeen(inner.session)
            openRemoteConversation()
            pushSnapshot(force: true)
        case "sessions":
            sendInnerRaw(sessionsFrame())
        case "newSession":
            // 手机端"+"：新建一条真实对话（落盘、有标题）并在面板中打开。
            // create 只构造值对象——必须再 save()（落盘 + 进内存列表），
            // 否则 sessionsFrame 列表里没有它，手机端永远刷不出新会话。
            guard let app = AppState.live else { return }
            let conversation = app.conversationStore.create(title: "New Conversation")
            app.conversationStore.save(conversation)
            remoteConversationID = conversation.id.uuidString
            openRemoteConversation()
            sendInnerRaw(sessionsFrame())
            pushSnapshot(force: true)
        case "cancel":
            AgentScheduler.shared.deliveryTarget?.cancel()
            pushSnapshot(force: true)
        case "deleteSession":
            // 手机端滑动删除：与桌面历史列表删除同一语义（delete 即移除）；
            // 删到面板正打开的会话时同步把面板重置回空态（此前桌面端也一样残留，
            // 已修——不重置的话残留消息显示 + 下一回合落盘复活已删会话）。
            guard let app = AppState.live, let sid = inner.session, let id = UUID(uuidString: sid) else { return }
            app.conversationStore.delete(id)
            AgentScheduler.shared.deliveryTarget?.handleConversationsDeleted([id])
            if remoteConversationID == sid {
                remoteConversationID = nil
            }
            sendInnerRaw(sessionsFrame())
        case "renameSession":
            // 新标题走内层帧的 text 字段
            guard let app = AppState.live, let sid = inner.session, let id = UUID(uuidString: sid) else { return }
            let title = (inner.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty, var conversation = app.conversationStore.conversation(for: id) else { return }
            conversation.title = String(title.prefix(100))
            app.conversationStore.save(conversation)
            sendInnerRaw(sessionsFrame())
        case "sync":
            pushSnapshot(force: true)
        case "fetchEarlier":
            // 长会话分页（0.6.8）：手机端点「加载更早」，按它当前最旧消息的 id
            // 往回取一帧。快照只发 suffix(100) 且每秒整体替换——更早的消息必须
            // 独立成帧（earlierMessages），由手机端存侧缓冲、不参与快照替换。
            struct EarlierFrame: Codable {
                var t: String
                var session: String
                var hasMore: Bool
                var messages: [RemoteSnapshotMessage]
            }
            func send(_ frame: EarlierFrame) {
                if let data = try? SyncJSON.makeEncoder().encode(frame),
                   let json = String(data: data, encoding: .utf8) {
                    sendInnerRaw(json)
                }
            }
            guard let app = AppState.live,
                  let sid = inner.session ?? remoteSession?.conversationId?.uuidString,
                  let conversationID = UUID(uuidString: sid),
                  let conversation = app.conversationStore.conversation(for: conversationID) else {
                send(EarlierFrame(t: "earlierMessages", session: inner.session ?? "",
                                  hasMore: false, messages: []))
                return
            }
            let all = conversation.messages
            let anchorID = inner.id.flatMap(UUID.init(uuidString:))
            let anchorIndex = anchorID.flatMap { id in all.firstIndex { $0.id == id } } ?? all.count
            let start = max(0, anchorIndex - Self.earlierBatchSize)
            let slice = all[start..<anchorIndex]
            send(EarlierFrame(t: "earlierMessages", session: sid,
                              hasMore: start > 0,
                              messages: Self.mapMessagesForRemote(slice)))
        case "getMemory":
            if let json = memoryFrame() { sendInnerRaw(json) }
        case "deleteMemory":
            // id 形如 "fact:<uuid>" / "summary:<uuid>"；走桌面同款删除（记 tombstone）
            guard let rid = inner.id else { return }
            if rid.hasPrefix("fact:"), let uuid = UUID(uuidString: String(rid.dropFirst(5))) {
                AgentMemoryStore.shared.removeFact(uuid)
            } else if rid.hasPrefix("summary:"), let uuid = UUID(uuidString: String(rid.dropFirst(8))) {
                AgentMemoryStore.shared.removeSummary(uuid)
            }
            if let json = memoryFrame() { sendInnerRaw(json) }
        case "approve":
            // 手机端审批。id 必须与当前挂起的审批一致——手机可能停在旧审批上
            // （桌面已批过 A、Agent 又发起 B），不校验就会误批 B。
            guard let id = inner.id, let target = remoteSession,
                  target.pendingApproval?.id.uuidString == id,
                  let decision = inner.decision else {
                pushSnapshot(force: true)
                return
            }
            target.resolveApproval(Self.approvalDecision(decision))
            pushSnapshot(force: true)
        case "answer":
            // askUser 反问：UserPromptCenter 是全局单例，不挂在 session 上。
            guard let text = inner.text,
                  !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            if let id = inner.id, UserPromptCenter.shared.pending?.id.uuidString != id {
                pushSnapshot(force: true)
                return
            }
            UserPromptCenter.shared.answer(text)
            pushSnapshot(force: true)
        case "regenerate":
            remoteSession?.regenerate()
            pushSnapshot(force: true)
        case "quickAction":
            guard let key = inner.action, let action = AgentQuickAction(wire: key) else { return }
            remoteSession?.performQuickAction(action)
            pushSnapshot(force: true)
        case "removeQueued":
            guard let id = inner.id, let uuid = UUID(uuidString: id) else { return }
            remoteSession?.removeQueued(id: uuid)
            pushSnapshot(force: true)
        case "clearQueued":
            remoteSession?.clearQueuedMessages()
            pushSnapshot(force: true)
        case "clear":
            // 「新对话」：桌面 clear() 会先沉淀 L2 摘要再清空，语义与面板一致。
            remoteSession?.clear()
            pushSnapshot(force: true)
        case "pause":
            remoteSession?.pause()
            pushSnapshot(force: true)
        case "resume":
            remoteSession?.resume()
            pushSnapshot(force: true)
        case "setFullAccess":
            guard let flag = inner.flag, let target = remoteSession else { return }
            target.accessLevel = flag ? .fullAccess : .confirmChanges
            pushSnapshot(force: true)
        case "setAccessLevel":
            // 手机端直接选三档之一（level ∈ confirm/autoEdit/full——Int rawValue）。
            guard let raw = inner.text.flatMap({ Int($0.trimmingCharacters(in: .whitespacesAndNewlines)) }),
                  let level = AgentSessionStore.AccessLevel(rawValue: raw),
                  let target = remoteSession else { return }
            target.accessLevel = level
            pushSnapshot(force: true)
        case "clientCapabilities":
            remoteStructuredApprovals = inner.structuredApproval == true
            pushSnapshot(force: true)
        case "capabilities":
            // 只读回包：Agent 能用的工具（含风险分级）+ 技能库。
            sendInnerRaw(Self.capabilitiesFrame())
        case "stats":
            sendInnerRaw(Self.statsFrame())
        case "trace":
            sendInnerRaw(traceFrame())
        case "models":
            sendInnerRaw(Self.modelsFrame())
        case "setModel":
            applyModelChange(inner)
            pushSnapshot(force: true)
        case "notificationPolicy":
            if let frame = Self.notificationPolicyFrame() { sendInnerRaw(frame) }
        case "downloads":
            if let frame = Self.downloadsFrame() { sendInnerRaw(frame) }
        // ── 控制帧通道扩展（v0.8.80 批 4）──
        case "artifacts":
            sendArtifactsFrame()
        case "artifactRead":
            Task { @MainActor [weak self] in
                await self?.sendArtifactContent(path: inner.text ?? inner.id ?? "")
            }
        case "artifactPreview":
            Task { @MainActor [weak self] in
                await self?.sendArtifactPreview(path: inner.text ?? "")
            }
        case "artifactFile":
            Task { @MainActor [weak self] in
                await self?.sendArtifactFile(path: inner.text ?? "")
            }
        case "tabs":
            sendTabsFrame()
        case "tabAction":
            handleTabAction(inner)
        case "doctor":
            Task { @MainActor [weak self] in
                await self?.sendDoctorFrame()
            }
        case "syncHealth":
            sendSyncHealthFrame()
        case "syncAction":
            handleSyncAction(inner)
        case "syncConflict":
            handleSyncConflict(inner)
        case "adapters":
            sendAdaptersFrame()
        case "toggleAdapter":
            if let name = inner.text, let enabled = inner.flag {
                DPPAdapterStore.shared.setEnabled(enabled, for: name)
            }
            sendAdaptersFrame()
        case "batchDownloads":
            sendBatchDownloadsFrame()
        case "batchAction":
            handleBatchAction(inner)
        case "downloadHistory":
            sendDownloadHistoryFrame()
        case "recentFiles":
            if let frame = Self.recentFilesFrame() { sendInnerRaw(frame) }
        case "excerpts":
            if let frame = Self.excerptsFrame() { sendInnerRaw(frame) }
        case "briefs":
            if let frame = Self.briefsFrame() { sendInnerRaw(frame) }
        // ── 后台任务（v0.8.39）──
        case "backgroundJobs":
            if let frame = Self.backgroundJobsFrame() { sendInnerRaw(frame) }
        case "jobDetail":
            guard let raw = inner.id, let id = UUID(uuidString: raw),
                  let frame = Self.backgroundJobDetailFrame(id: id) else { return }
            sendInnerRaw(frame)
        case "openJobArtifact":
            guard let raw = inner.text?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !raw.isEmpty else { return }
            if raw.hasPrefix("http://") || raw.hasPrefix("https://") {
                TabSessionCoordinator.shared.activeTabManager?.addTab(url: raw)
            } else {
                NSWorkspace.shared.open(URL(fileURLWithPath: raw))
            }
        case "cancelJob":
            guard let raw = inner.id, let id = UUID(uuidString: raw) else { return }
            switch JobControl.cancel(id) {
            case .success(let message):
                sendInner(["t": "ok", "message": message])
            case .failure(let message):
                sendInner(["t": "error", "message": message])
            }
            if let frame = Self.backgroundJobsFrame() { sendInnerRaw(frame) }
        case "retryJob":
            guard let raw = inner.id, let id = UUID(uuidString: raw) else { return }
            Task { @MainActor in
                switch await JobControl.retry(id) {
                case .success(let newID):
                    sendInner(["t": "ok", "message": String(localized: "Retry started as job \(newID.uuidString).")])
                case .failure(let message):
                    sendInner(["t": "error", "message": message])
                }
                if let frame = Self.backgroundJobsFrame() { sendInnerRaw(frame) }
            }
        // ── 书架 / 工具箱 / 工作区（v0.8.38 批二）──
        case "books":
            if let frame = Self.booksFrame() { sendInnerRaw(frame) }
        case "bookOpen":
            guard let raw = inner.id, let id = UUID(uuidString: raw) else { return }
            var url = "desire://books/\(id.uuidString)"
            if let chapter = inner.chapter, chapter >= 0 {
                url += "?chapter=\(chapter)"
            }
            if let destination = InternalPages.parse(url) {
                InternalPages.openAnywhere(destination)
            }
        case "bookHighlights":
            guard let raw = inner.id, let id = UUID(uuidString: raw),
                  let frame = Self.bookHighlightsFrame(bookID: id) else { return }
            sendInnerRaw(frame)
        case "toolboxCatalog":
            if let frame = Self.toolboxCatalogFrame() { sendInnerRaw(frame) }
        case "toolboxRun":
            let tool = (inner.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard ToolboxRuntimeCore.toolNames.contains(tool) else {
                sendInner(["t": "error",
                           "message": String(localized: "Unknown toolbox tool")])
                return
            }
            let output = ToolboxRuntimeCore.run(
                tool: tool, args: Self.toolboxArguments(from: inner.body))
            if let frame = Self.toolboxResultFrame(tool: tool, output: output) {
                sendInnerRaw(frame)
            }
        case "workspaces":
            if let frame = Self.workspacesFrame() { sendInnerRaw(frame) }
        case "openWorkspace":
            guard let raw = inner.id, let uuid = UUID(uuidString: raw),
                  let workspace = WorkspaceStore.shared.workspaces.first(where: { $0.id == uuid }),
                  let manager = TabSessionCoordinator.shared.activeTabManager,
                  let app = AppState.live else {
                sendInner(["t": "error",
                           "message": String(localized: "Workspace not found")])
                return
            }
            if let pid = workspace.session.profileID {
                manager.profileID = pid
                manager.profileDataStore = ProfileStore.shared.dataStore(for: pid)
            }
            manager.apply(session: workspace.session,
                          javaScriptEnabled: app.settings.isJavaScriptEnabled,
                          contentBlocker: app.contentBlocker,
                          videoAdBlocker: app.videoAdBlocker)
            sendInner(["t": "ok",
                       "message": String(localized: "Restored \(workspace.name) on Mac")])
        case "startDownload":
            // 手机发起下载（v0.8.20）：URL → URLSession 下载管线
            // （与桥 startDownload 同源；危险扩展名/空间卫士照走各自闸）。
            guard let raw = inner.text?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !raw.isEmpty, let url = URL(string: raw),
                  url.scheme == "http" || url.scheme == "https",
                  let store = DownloadStore.live else { return }
            store.startURLSessionDownload(
                sourceURL: url,
                filename: url.lastPathComponent.isEmpty ? "download" : url.lastPathComponent)
            sendInner(["t": "ok", "message": String(localized: "Download started: \(url.lastPathComponent)")])
        case "downloadsBulk":
            // 批量操作（v0.8.20）：action ∈ pauseAll|resumeAll|clearFinished。
            guard let store = AppState.live?.downloadStore else { return }
            switch inner.action {
            case "pauseAll": store.pauseAll()
            case "resumeAll": store.resumeAll()
            case "clearFinished": store.clearFinished()
            default: break
            }
            if let frame = Self.downloadsFrame() { sendInnerRaw(frame) }
        case "archivedSessions":
            if let frame = Self.archivedSessionsFrame() { sendInnerRaw(frame) }
        case "restoreArchivedSession":
            // 恢复归档会话到当前窗口（遥控对偶；file 名来自 archivedSessions 帧，
            // isSafeArchiveName 校验防穿越；恢复语义与工具一致——替换当前标签）。
            guard let raw = inner.id?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !raw.isEmpty,
                  TabSessionCoordinator.isSafeArchiveName(raw),
                  let manager = TabSessionCoordinator.shared.activeTabManager,
                  let app = AppState.live else { return }
            let restored = TabSessionCoordinator.shared.restoreArchivedSession(
                named: raw, into: manager,
                settings: app.settings,
                contentBlocker: app.contentBlocker,
                videoAdBlocker: app.videoAdBlocker)
            sendInner(["t": "ok",
                       "message": String(localized: "Restored \(restored ?? 0) tab(s) on Mac")])
        case "openExcerpt":
            // 摘录来源在 Mac 上打开（v0.8.18）：http 直接开标签；文件路径
            // 转 file URL 进查看器路由（openRecentFile 的 URL(string:) 对
            // 裸路径不成立，这里补分支）。
            guard let raw = inner.id, !raw.isEmpty,
                  let manager = TabSessionCoordinator.shared.activeTabManager else { return }
            let url: URL?
            if raw.hasPrefix("/") {
                url = URL(fileURLWithPath: raw)
            } else {
                url = URL(string: raw)
            }
            guard let resolved = url else { return }
            manager.addTab(url: resolved.absoluteString,
                           javaScriptEnabled: true,
                           contentBlocker: AppState.live?.contentBlocker)
        case "openRecentFile":
            // 远端打开：活动窗口加载该文件（本地查看器路由复用）。
            guard let raw = inner.id, let url = URL(string: raw),
                  let manager = TabSessionCoordinator.shared.activeTabManager else { return }
            manager.addTab(url: url.absoluteString,
                           javaScriptEnabled: true,
                           contentBlocker: AppState.live?.contentBlocker)
        case "downloadAction":
            // 远端暂停/恢复单条（v0.8.11）：id + action ∈ pause|resume
            guard let raw = inner.id, let id = UUID(uuidString: raw),
                let store = AppState.live?.downloadStore else { return }
            guard let item = store.downloads.first(where: { $0.id == id }) else { return }
            switch inner.action {
            case "pause": store.pause(id: item.id)
            case "resume": store.resume(id: item.id)
            default: break
            }
            if let frame = Self.downloadsFrame() { sendInnerRaw(frame) }
        case "setNightOwl":
            guard let flag = inner.flag else { return }
            ProactiveNotificationStore.shared.setNightOwl(flag)
            if let frame = Self.notificationPolicyFrame() { sendInnerRaw(frame) }
        // ── 定时任务面（v0.8.11）：手机新建/启停/删/立即投递 ──
        case "tasks":
            if let frame = Self.tasksFrame() { sendInnerRaw(frame) }
        case "createTask":
            let name = (inner.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let prompt = (inner.body ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else {
                sendInner(["t": "error", "message": String(localized: "Task name required")])
                return
            }
            let recurrence: AgentScheduler.ScheduledTask.Recurrence?
            if let minutes = inner.minutes, minutes >= 5 {
                recurrence = .everyMinutes(minutes)
            } else if let hour = inner.hour, let minute = inner.minute {
                recurrence = .daily(hour: hour, minute: minute)
            } else {
                recurrence = nil
            }
            guard let rec = recurrence else {
                sendInner(["t": "error", "message": String(localized: "Need minutes ≥ 5, or hour+minute")])
                return
            }
            let targetID = AgentScheduler.shared.deliveryTarget?.registryID
            if AgentScheduler.shared.add(
                name: name, prompt: prompt, recurrence: rec,
                targetSessionID: targetID) != nil {
                if let frame = Self.tasksFrame() { sendInnerRaw(frame) }
            } else {
                sendInner(["t": "error", "message": String(localized: "Task name already in use")])
            }
        case "toggleTask":
            guard let raw = inner.taskID, let id = UUID(uuidString: raw) else { return }
            if let task = AgentScheduler.shared.tasks.first(where: { $0.id == id }) {
                AgentScheduler.shared.setEnabled(!task.isEnabled, for: id)
                if let frame = Self.tasksFrame() { sendInnerRaw(frame) }
            }
        case "updateTask":
            // 任务编辑（v0.8.19 遥控写侧）：name 定位，prompt/节奏可改。
            guard let name = inner.text?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !name.isEmpty else {
                sendInner(["t": "error", "message": String(localized: "Task name required")])
                return
            }
            if AgentScheduler.shared.updateFromRemote(
                name: name,
                prompt: inner.body?.trimmingCharacters(in: .whitespacesAndNewlines),
                minutes: inner.minutes, hour: inner.hour, minute: inner.minute) != nil {
                if let frame = Self.tasksFrame() { sendInnerRaw(frame) }
            } else {
                sendInner(["t": "error", "message": String(localized: "Task not found")])
            }
        case "removeTask":
            guard let raw = inner.taskID, let id = UUID(uuidString: raw) else { return }
            AgentScheduler.shared.remove(id)
            if let frame = Self.tasksFrame() { sendInnerRaw(frame) }
        case "fireTask":
            guard let raw = inner.taskID, let id = UUID(uuidString: raw) else { return }
            if let task = AgentScheduler.shared.tasks.first(where: { $0.id == id }) {
                _ = AgentScheduler.shared.remove(named: task.name)
                if AgentScheduler.shared.add(
                    name: task.name, prompt: task.prompt,
                    recurrence: task.recurrence,
                    targetSessionID: AgentScheduler.shared.deliveryTarget?.registryID) != nil {
                    AgentScheduler.shared.setEnabled(task.isEnabled, for: task.id)
                }
            }
            if let frame = Self.tasksFrame() { sendInnerRaw(frame) }
        default:
            break
        }
    }

    /// 最近本地文件帧（v0.8.12 融合 17）：与新标签页"最近本地文件"同源。
    nonisolated struct RemoteRecentFile: Codable {
        var url: String
        var filename: String
        var kind: String
        /// 文件元数据（v0.8.38 批三）：手机显示大小/时间与图片缩略图。
        var sizeBytes: Int64?
        var modifiedAt: Double?
        var thumbnail: String?
    }

    nonisolated struct RemoteRecentFilesFrame: Codable {
        var t: String
        var files: [RemoteRecentFile]
    }

    /// 摘录帧（v0.8.18 融合）：内容截 240 字（手机列表浏览），
    /// 远端打开走 openExcerpt（http 与文件路径两形态）。
    nonisolated struct RemoteExcerptItem: Codable {
        var id: String
        var title: String
        var kind: String
        var content: String
        var source: String
    }

    nonisolated struct RemoteExcerptsFrame: Codable {
        var t: String
        var items: [RemoteExcerptItem]
    }

    /// 每日简报帧（v0.8.20 融合 13）：最近 7 份产物。
    nonisolated struct RemoteBriefItem: Codable {
        var date: String
        var text: String
        var path: String
    }

    nonisolated struct RemoteBriefsFrame: Codable {
        var t: String
        var items: [RemoteBriefItem]
    }

    nonisolated struct RemoteArchivedSession: Codable {
        var fileName: String
        var tabCount: Int
        var topURLs: String
        var savedAt: TimeInterval
    }

    nonisolated struct RemoteArchivedSessionsFrame: Codable {
        var t: String
        var items: [RemoteArchivedSession]
    }

    private static func archivedSessionsFrame() -> String? {
        let entries = SessionArchive.list(in: TabSessionCoordinator.archiveDirectory)
        let frame = RemoteArchivedSessionsFrame(
            t: "archivedSessions",
            items: entries.map {
                RemoteArchivedSession(fileName: $0.fileName, tabCount: $0.tabCount,
                                      topURLs: $0.topURLs.prefix(2).joined(separator: ", "),
                                      savedAt: $0.savedAt.timeIntervalSince1970)
            })
        guard let data = try? SyncJSON.makeEncoder().encode(frame) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func briefsFrame() -> String? {
        let frame = RemoteBriefsFrame(
            t: "briefs",
            items: DailyBriefService.recentBriefs().map {
                RemoteBriefItem(date: $0.date,
                                text: String($0.text.prefix(1_800)),
                                path: $0.url.path)
            })
        guard let data = try? SyncJSON.makeEncoder().encode(frame) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func excerptsFrame() -> String? {
        let frame = RemoteExcerptsFrame(
            t: "excerpts",
            items: ExcerptStore.shared.excerpts.prefix(20).map { excerpt in
                RemoteExcerptItem(
                    id: excerpt.id.uuidString,
                    title: excerpt.title,
                    kind: excerpt.kind.rawValue,
                    content: String(excerpt.content.prefix(240)),
                    source: excerpt.source)
            })
        guard let data = try? SyncJSON.makeEncoder().encode(frame) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func recentFilesFrame() -> String? {
        var thumbnailsLeft = 4
        let frame = RemoteRecentFilesFrame(
            t: "recentFiles",
            files: RecentLocalFiles.load().prefix(20).map { entry in
                let url = URL(string: entry.url)
                let values = url.flatMap {
                    try? $0.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
                }
                var thumbnail: String?
                if thumbnailsLeft > 0, entry.kind == "image" {
                    thumbnail = thumbnailBase64(for: entry)
                    if thumbnail != nil { thumbnailsLeft -= 1 }
                }
                return RemoteRecentFile(
                    url: entry.url,
                    filename: entry.filename,
                    kind: entry.kind,
                    sizeBytes: values?.fileSize.map { Int64($0) },
                    modifiedAt: values?.contentModificationDate?.timeIntervalSince1970,
                    thumbnail: thumbnail)
            })
        guard let data = try? SyncJSON.makeEncoder().encode(frame) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// 最近文件缩略图缓存（url#mtime → base64；空串 = 解码失败也已缓存）。
    private static var thumbnailCache: [String: String] = [:]

    /// 手机端列表用的小缩略图：64px JPEG（质量 0.6）。帧预算单条 32KB，
    /// 所以每帧最多 4 张、缓存按文件 mtime 失效。
    private static func thumbnailBase64(for entry: RecentLocalFiles.Entry) -> String? {
        guard let url = URL(string: entry.url) else { return nil }
        let mtime = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?
            .contentModificationDate?.timeIntervalSince1970 ?? 0
        let key = "\(entry.url)#\(mtime)"
        if let cached = thumbnailCache[key] { return cached.isEmpty ? nil : cached }
        defer {
            if thumbnailCache.count > 80 { thumbnailCache.removeAll() }
        }
        guard let image = NSImage(contentsOf: url) else {
            thumbnailCache[key] = ""
            return nil
        }
        let source = image.size
        guard source.width > 0, source.height > 0 else {
            thumbnailCache[key] = ""
            return nil
        }
        let scale = 64 / max(source.width, source.height)
        let target = NSSize(width: max(1, source.width * scale),
                            height: max(1, source.height * scale))
        let thumb = NSImage(size: target)
        thumb.lockFocus()
        image.draw(in: NSRect(origin: .zero, size: target))
        thumb.unlockFocus()
        guard let tiff = thumb.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let jpeg = rep.representation(using: .jpeg,
                                            properties: [.compressionFactor: 0.6])
        else {
            thumbnailCache[key] = ""
            return nil
        }
        let base64 = jpeg.base64EncodedString()
        thumbnailCache[key] = base64
        return base64
    }

    /// 书架帧（v0.8.38 批二）：手机只读浏览 + 在 Mac 打开/续读。
    nonisolated struct RemoteBookItem: Codable {
        var id: String
        var title: String
        var author: String
        var format: String
        var progress: Double
        var chapterIndex: Int
        var chapterCount: Int
        var favorite: Bool
        var collection: String?
        var lastOpenedAt: Double?
        var fileSize: Int64
    }

    nonisolated struct RemoteBooksFrame: Codable {
        var t: String
        var books: [RemoteBookItem]
    }

    private static func booksFrame() -> String? {
        let items = EbookLibraryStore.shared.books
            .sorted { ($0.lastOpenedAt ?? .distantPast) > ($1.lastOpenedAt ?? .distantPast) }
            .map { book in
                RemoteBookItem(
                    id: book.id.uuidString,
                    title: book.title,
                    author: book.author,
                    format: book.format.displayName,
                    progress: book.progress,
                    chapterIndex: book.lastChapterIndex,
                    chapterCount: book.chapterCount,
                    favorite: book.favorite,
                    collection: book.collectionName,
                    lastOpenedAt: book.lastOpenedAt?.timeIntervalSince1970,
                    fileSize: book.fileSize)
            }
        let frame = RemoteBooksFrame(t: "books", books: items)
        guard let data = try? SyncJSON.makeEncoder().encode(frame) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// 书高亮帧（v0.8.64 批 4，B1 剩余）：单本书的最近高亮/笔记——数据源
    /// 与摘录库同一份（ExcerptStore，bookHash 关联），手机端只读。
    nonisolated struct RemoteBookHighlight: Codable {
        var id: String
        var chapterTitle: String?
        var content: String
        var note: String?
        var createdAt: Double
    }

    nonisolated struct RemoteBookHighlightsFrame: Codable {
        var t: String
        var bookId: String
        var highlights: [RemoteBookHighlight]
    }

    private static func bookHighlightsFrame(bookID: UUID) -> String? {
        guard let book = EbookLibraryStore.shared.books
            .first(where: { $0.id == bookID }) else { return nil }
        let items = ExcerptStore.shared.excerpts
            .filter { $0.bookHash == book.hash }
            .sorted { $0.createdAt > $1.createdAt }
            .prefix(20)
            .map { excerpt in
                RemoteBookHighlight(
                    id: excerpt.id.uuidString,
                    chapterTitle: excerpt.chapterTitle,
                    content: String(excerpt.content.prefix(300)),
                    note: excerpt.note,
                    createdAt: excerpt.createdAt.timeIntervalSince1970)
            }
        let frame = RemoteBookHighlightsFrame(
            t: "bookHighlights", bookId: bookID.uuidString, highlights: Array(items))
        guard let data = try? SyncJSON.makeEncoder().encode(frame) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// 工具箱目录帧（v0.8.38 批二）：与 Agent `runToolboxTool` /
    /// 桥 `/toolbox/run` 同一份注册表（ToolboxRuntimeCore.specs），只读。
    nonisolated struct RemoteToolboxTool: Codable {
        var name: String
        var summary: String
        var arguments: String
    }

    nonisolated struct RemoteToolboxCatalogFrame: Codable {
        var t: String
        var tools: [RemoteToolboxTool]
    }

    nonisolated struct RemoteToolboxResultFrame: Codable {
        var t: String
        var tool: String
        var ok: Bool
        var text: String
    }

    private static func toolboxCatalogFrame() -> String? {
        let frame = RemoteToolboxCatalogFrame(
            t: "toolboxCatalog",
            tools: ToolboxRuntimeCore.specs.map {
                RemoteToolboxTool(name: $0.name, summary: $0.summary, arguments: $0.arguments)
            })
        guard let data = try? SyncJSON.makeEncoder().encode(frame) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func toolboxResultFrame(
        tool: String, output: ToolboxRuntimeCore.Output) -> String? {
        // 纯文本工具的输出可能很长（diff/格式化）；手机阅读上限内截断，
        // 完整结果仍在 Mac 工具箱里。
        var text = output.text
        if text.count > 20_000 {
            text = String(text.prefix(20_000)) + "\n…"
        }
        let frame = RemoteToolboxResultFrame(
            t: "toolboxResult", tool: tool, ok: output.ok, text: text)
        guard let data = try? SyncJSON.makeEncoder().encode(frame) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// 上行 `body` 是 `{参数名: 值}` 的 JSON 对象；值统一转字符串，与
    /// `ToolboxRuntimeCore.run(tool:args:)` 的约定一致（布尔写 "true"/"false"）。
    private static func toolboxArguments(from body: String?) -> [String: String] {
        guard let body, let data = body.data(using: .utf8),
              let raw = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return [:] }
        var args: [String: String] = [:]
        for (key, value) in raw {
            switch value {
            case let string as String:
                args[key] = string
            case let bool as Bool:
                args[key] = bool ? "true" : "false"
            case let number as NSNumber:
                args[key] = number.stringValue
            default:
                break
            }
        }
        return args
    }

    /// 工作区帧（v0.8.38 批二）：手机浏览命名标签组并一键在 Mac 恢复。
    nonisolated struct RemoteWorkspaceItem: Codable {
        var id: String
        var name: String
        var tabCount: Int
        var savedAt: Double
        var profileID: String?
    }

    nonisolated struct RemoteWorkspacesFrame: Codable {
        var t: String
        var workspaces: [RemoteWorkspaceItem]
    }

    private static func workspacesFrame() -> String? {
        let frame = RemoteWorkspacesFrame(
            t: "workspaces",
            workspaces: WorkspaceStore.shared.workspaces.map {
                RemoteWorkspaceItem(
                    id: $0.id.uuidString,
                    name: $0.name,
                    tabCount: $0.session.tabs.count,
                    savedAt: $0.savedAt.timeIntervalSince1970,
                    profileID: $0.session.profileID?.uuidString)
            })
        guard let data = try? SyncJSON.makeEncoder().encode(frame) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// 后台任务帧（v0.8.39）：手机看统一 Job 账本（下载/批量/导出/命令/定时）。
    nonisolated struct RemoteJobItem: Codable {
        var id: String
        var title: String
        var kind: String
        var state: String
        var progress: Double?
        var detail: String
        var error: String?
        var artifact: String?
        var logFile: String?
        var exitCode: Int32?
        var updatedAt: Double
        var conversationID: String?
    }

    nonisolated struct RemoteBackgroundJobsFrame: Codable {
        var t: String
        var active: Int
        var jobs: [RemoteJobItem]
    }

    private static func backgroundJobsFrame() -> String? {
        let all = JobStore.shared.allJobs
        let items = all.prefix(60).map { job in
            RemoteJobItem(
                id: job.id.uuidString,
                title: job.title,
                kind: job.kind.rawValue,
                state: job.state.rawValue,
                progress: job.progress,
                detail: String(job.detail.prefix(240)),
                error: job.error.map { String($0.prefix(300)) },
                artifact: job.artifactURL.map { String($0.prefix(1000)) },
                logFile: job.logFile,
                exitCode: job.exitCode,
                updatedAt: job.updatedAt.timeIntervalSince1970,
                conversationID: job.conversationID?.uuidString)
        }
        let frame = RemoteBackgroundJobsFrame(
            t: "backgroundJobs",
            active: all.filter { $0.state.isActive }.count,
            jobs: items)
        guard let data = try? SyncJSON.makeEncoder().encode(frame) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// 单个后台任务详情（v0.8.40）：日志尾 + 订阅条件 + 操作所需字段。
    nonisolated struct RemoteJobDetailFrame: Codable {
        var t: String
        var id: String
        var title: String
        var kind: String
        var state: String
        var progress: Double?
        var detail: String
        var error: String?
        var artifact: String?
        var exitCode: Int32?
        var logTail: String
        var watchCondition: String?
        var watchMode: String?
        var updatedAt: Double
    }

    private static func backgroundJobDetailFrame(id: UUID) -> String? {
        guard let job = JobStore.shared.allJobs.first(where: { $0.id == id }) else {
            return nil
        }
        let watch = JobWatchStore.shared.active.first {
            $0.jobIDs.contains(id.uuidString)
        }
        let tail = job.logFile.map {
            BackgroundCommandStore.readTail(path: $0, maxLines: 120)
        } ?? ""
        let frame = RemoteJobDetailFrame(
            t: "jobDetail",
            id: job.id.uuidString,
            title: job.title,
            kind: job.kind.rawValue,
            state: job.state.rawValue,
            progress: job.progress,
            detail: String(job.detail.prefix(500)),
            error: job.error.map { String($0.prefix(500)) },
            artifact: job.artifactURL.map { String($0.prefix(1000)) },
            exitCode: job.exitCode,
            logTail: String(JobLogRedactor.redact(tail).suffix(8_000)),
            watchCondition: watch.map { JobWatchCore.conditionDescription($0.effectiveCondition) },
            watchMode: watch?.mode.rawValue,
            updatedAt: job.updatedAt.timeIntervalSince1970)
        guard let data = try? SyncJSON.makeEncoder().encode(frame) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// 下载帧（v0.8.11 融合 13）：手机监控下载列表（状态/进度）。
    nonisolated struct RemoteDownloadItem: Codable {
        var id: String
        var filename: String
        var state: String
        var progress: Double
        var isPaused: Bool
        /// 元数据（v0.8.38 批三）：手机显示已下载/总量、速度与失败原因。
        var totalBytes: Int64?
        var downloadedBytes: Int64?
        var speed: Int64?
        var error: String?
        var isPrivate: Bool?
    }

    nonisolated struct RemoteDownloadsFrame: Codable {
        var t: String
        var downloads: [RemoteDownloadItem]
    }

    private static func downloadsFrame() -> String? {
        guard let store = AppState.live?.downloadStore else { return nil }
        let items = store.downloads.prefix(40).map { item in
            RemoteDownloadItem(
                id: item.id.uuidString,
                filename: item.filename,
                state: item.state.rawValue,
                progress: item.totalBytes > 0
                    ? Double(item.downloadedBytes) / Double(item.totalBytes)
                    : 0,
                isPaused: item.isPaused,
                totalBytes: item.totalBytes,
                downloadedBytes: item.downloadedBytes,
                speed: item.speed,
                error: item.error.map { String($0.prefix(300)) },
                isPrivate: item.isPrivate)
        }
        let frame = RemoteDownloadsFrame(t: "downloads", downloads: Array(items))
        guard let data = try? SyncJSON.makeEncoder().encode(frame) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// 免打扰策略帧（v0.8.11 融合 12）：手机只读展示 + 临时改夜间档。
    nonisolated struct RemoteNotificationPolicyFrame: Codable {
        var t: String
        var quietEnabled: Bool
        var quietStart: String
        var quietEnd: String
        var dailyLimit: Int
        var nightOwl: Bool
        var heldCount: Int
    }

    private static func notificationPolicyFrame() -> String? {
        let store = ProactiveNotificationStore.shared
        let policy = store.policy
        func clock(_ minute: Int) -> String {
            String(format: "%02d:%02d", minute / 60, minute % 60)
        }
        let frame = RemoteNotificationPolicyFrame(
            t: "notificationPolicy",
            quietEnabled: policy.quietHoursEnabled,
            quietStart: clock(policy.quietStartMinute),
            quietEnd: clock(policy.quietEndMinute),
            dailyLimit: policy.dailyRoutineLimit,
            nightOwl: policy.nightOwlEnabled,
            heldCount: store.heldCount)
        guard let data = try? SyncJSON.makeEncoder().encode(frame) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// 定时任务帧（v0.8.11）：手机任务面的数据源——id/名称/启用/周期/最近结果。
    nonisolated struct RemoteTaskItem: Codable {
        var id: String
        var name: String
        var prompt: String
        var enabled: Bool
        var recurrence: String
        var lastResult: String?
        var builtin: Bool
    }

    nonisolated struct RemoteTasksFrame: Codable {
        var t: String
        var tasks: [RemoteTaskItem]
    }

    private static func tasksFrame() -> String? {
        let items = AgentScheduler.shared.tasks.map { task in
            RemoteTaskItem(
                id: task.id.uuidString,
                name: task.name,
                prompt: String(task.prompt.prefix(400)),
                enabled: task.isEnabled,
                recurrence: task.recurrenceText,
                lastResult: task.lastResult.map { String($0.prefix(160)) },
                builtin: task.builtin != nil)
        }
        let frame = RemoteTasksFrame(t: "tasks", tasks: Array(items))
        guard let data = try? SyncJSON.makeEncoder().encode(frame) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// 序列化 Agent 记忆（画像 + 事实 + 摘要）为手机端可读帧。
    private func memoryFrame() -> String? {
        let archive = AgentMemoryStore.shared.archive
        let facts = archive.facts.prefix(80).map { fact in
            RemoteMemoryFact(
                id: fact.id.uuidString,
                content: String(fact.content.prefix(120)),
                category: fact.category,
                pinned: fact.pinned,
                scope: fact.scope)
        }
        let summaries = archive.summaries.prefix(20).map { summary in
            RemoteMemorySummary(id: summary.id.uuidString, summary: String(summary.summary.prefix(160)))
        }
        let frame = RemoteMemoryFrame(
            t: "memory",
            profileName: archive.profile.name,
            profileLanguage: archive.profile.language,
            profileStyle: archive.profile.style,
            profileCustom: archive.profile.customInstructions,
            facts: Array(facts),
            summaries: Array(summaries))
        guard let data = try? SyncJSON.makeEncoder().encode(frame) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    // MARK: - 上行（一律 REST push）

    /// lane: "snapshot" = 快照 lane（replace 只清同 lane，不误删 sessions 回包）。
    private func pushPayload(_ payload: String, lane: String, replace: Bool) {
        Task { @MainActor [weak self] in
            guard let self, case .signedIn = self.syncStore.authState else { return }
            guard let token = try? await self.syncStore.remoteAuthToken() else { return }
            do {
                try await SyncAPIClient.remotePush(
                    baseURL: self.baseURL, accessToken: token, deviceID: self.syncStore.deviceID,
                    role: "desktop", lane: lane, payload: payload, replace: replace)
                self.noteLinkActivity()
            } catch {
                Self.remoteDebug("push failed: \(error.localizedDescription)")
            }
        }
    }

    func sendInnerRaw(_ json: String) {
        if let debugFrameSink,
           let object = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any] {
            debugFrameSink(object)
            return
        }
        // 帧预算护栏（v0.8.93 件 1）：中转单帧硬顶 32KB、超了服务器直接拒收，此前
        // 只有一行 debug 日志——手机上表现为"转圈到超时"，两端都查不出原因。
        // 现在：fault 日志点名帧类型（同类每小时一条），并明确回一条 error 帧。
        let bytes = json.utf8.count
        let type = Self.frameType(of: json)
        if !RemoteBlobTransfer.fitsFrameBudget(plaintextBytes: bytes) {
            noteOversizedFrame(type: type, bytes: bytes)
            if type != "error" {
                sendInner(["t": "error",
                           "message": String(localized: "A reply was too large for the relay (\(type), \(bytes) bytes) — see the Mac for details")])
            }
            return
        }
        guard let payload = Self.encrypt(data: Data(json.utf8), sessionKeyB64: sessionKeyB64) else { return }
        pushPayload(payload, lane: "", replace: false)
    }

    /// 帧类型（只读解析 `t`；解析不出来给 "?"）。
    nonisolated static func frameType(of json: String) -> String {
        guard let data = json.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = object["t"] as? String else { return "?" }
        return type
    }

    /// 超限帧的 fault 日志（同类每小时一条，避免刷屏）。
    private static var lastOversizedLogAt: [String: Date] = [:]
    private func noteOversizedFrame(type: String, bytes: Int) {
        let now = Date()
        if let last = Self.lastOversizedLogAt[type], now.timeIntervalSince(last) < 3600 { return }
        Self.lastOversizedLogAt[type] = now
        Log.app.fault("remote: oversized frame dropped — type=\(type, privacy: .public) plaintext=\(bytes) bytes payload=\(RemoteBlobTransfer.encryptedPayloadLength(plaintextBytes: bytes)) limit=\(RemoteBlobTransfer.maxFramePayloadBytes)")
    }

    func sendInner(_ dict: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: dict),
              let json = String(data: data, encoding: .utf8) else { return }
        sendInnerRaw(json)
    }

    /// 桥用测试钩子（v0.8.80 批 4）：以"手机发来的内层帧"身份跑一遍分发，
    /// 把本该推到中继的回帧收集起来（不触网、不用配对）。仅用于本机 E2E；
    /// 副作用仍走真实 store（与手机操作同一语义）。
    func debugDispatch(innerJSON: String) async -> [[String: Any]] {
        var frames: [[String: Any]] = []
        let previous = debugFrameSink
        debugFrameSink = { frames.append($0) }
        defer { debugFrameSink = previous }
        // doctor（异步自检）与 artifactPreview（跑 ffmpeg）是异步回帧：直接 await，
        // 测试才能在同一调用里拿到回帧。
        if let data = innerJSON.data(using: .utf8),
           let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if object["t"] as? String == "doctor" {
                await sendDoctorFrame()
                return frames
            }
            if object["t"] as? String == "artifactPreview" {
                await sendArtifactPreview(path: object["text"] as? String ?? "")
                return frames
            }
            if object["t"] as? String == "artifactRead" {
                await sendArtifactContent(path: object["text"] as? String ?? "")
                return frames
            }
            if object["t"] as? String == "artifactFile" {
                await sendArtifactFile(path: object["text"] as? String ?? "")
                return frames
            }
        }
        handleInnerFrame(innerJSON)
        return frames
    }

    private var debugFrameSink: (([String: Any]) -> Void)?

    /// 主动发送到手机（v0.8.38）：只发用户明确选中的页面/链接/选区/书摘。
    @discardableResult
    func sendToPhone(title: String, url: String? = nil, text: String? = nil,
                     kind: String) -> Bool {
        guard isEnabled, connection == .online else { return false }
        var payload: [String: Any] = [
            "t": "sendToPhone",
            "id": UUID().uuidString,
            "title": String(title.prefix(200)),
            "kind": kind,
            "at": Date().timeIntervalSince1970,
        ]
        if let url, !url.isEmpty { payload["url"] = String(url.prefix(2000)) }
        if let text, !text.isEmpty { payload["text"] = String(text.prefix(8000)) }
        sendInner(payload)
        return true
    }

    /// 后台任务终态通知（v0.8.39）：手机在线时推一帧，本地通知带 jobID/产物。
    func notifyBackgroundJob(id: UUID, title: String, body: String,
                             failed: Bool, artifact: String?) {
        guard isEnabled, connection == .online, sessionKeyB64 != nil else { return }
        var payload: [String: Any] = [
            "t": "notify",
            "kind": "job",
            "id": id.uuidString,
            "text": String(title.prefix(200)),
            "body": String(body.prefix(800)),
            "flag": failed,
        ]
        if let artifact, !artifact.isEmpty { payload["artifact"] = String(artifact.prefix(2000)) }
        sendInner(payload)
    }

    // MARK: - 快照推送（1s 一拍、变化才发；15s 强推兜底）

    /// 快照 JSON 预算（字符）：加密后 base64 须落在信箱 32KB 单条上限内。
    static let snapshotFrameBudget = 22_000

    struct RemoteSnapshotMessage: Codable {
        let id: String
        let role: String
        var content: String?
        var reasoning: String?
        let toolCalls: [String]?
        /// 与 toolCalls 一一对应的参数摘要（各截 160 字符），手机端展开显示
        var toolArgs: [String]? = nil
        /// 截图类工具结果：原 content 是超长 data URI（截 2000 后是乱码碎片）
        /// ——改为降采样 JPEG 预览（短边 ≤640、quality 0.55）+ 原始大小，
        /// 手机端直接渲染成图。
        var imageKB: Int? = nil
        var imagePreview: String? = nil
    }

    struct RemoteSnapshotFrame: Codable {
        let t: String
        var messages: [RemoteSnapshotMessage]
        let busy: Bool
        /// 当前遥控的 Mac 会话 id（手机端会话列表高亮用）
        let session: String?
        /// Agent 状态行（手机看板/状态胶囊）：当前模型
        var model: String? = nil
        /// 上下文占用%（与面板状态行同口径 contextFraction）
        var contextPercent: Int? = nil
        /// 当前生效的压缩预算（字符）与自动压缩阈值（v0.8.81 批 3）
        var contextBudget: Int? = nil
        var contextTriggerPercent: Int? = nil
        /// Mac 处理完远端帧的回执时间（v0.8.81 批 4；手机可显示链路健康）
        var lastAckAt: String? = nil
        /// 排队消息条数
        var queueCount: Int? = nil
        /// busy 时当前回合已用时（秒）
        var elapsed: Int? = nil

        // MARK: 人工介入 / 进度（0.1.x 远程对齐桌面面板；全部可选，旧客户端忽略）

        /// 待审批的工具调用（Agent 挂起等 Allow Once / Always Allow / Deny）
        var approval: ApprovalPayload? = nil
        /// Agent 的反问（askUser 挂起等回答；全局单例，不挂 session）
        var question: QuestionPayload? = nil
        /// updatePlan 维护的任务清单
        var plan: [PlanStepPayload]? = nil
        /// spawnSubagent / crew 子代理实时进度
        var subagents: [SubagentPayload]? = nil
        /// 回合进行中输入、排队待发的消息（可逐条移除）
        var queued: [QueuedPayload]? = nil
        /// Agent 将要操作的目标页（"Title — host"）
        var context: String? = nil
        /// FULL ACCESS：所有工具免审批（手机据此解释"为何不弹审批"）
        var fullAccess: Bool? = nil
        var accessLevelName: String? = nil
        /// 三档访问等级原始值（0 确认 / 1 自动编辑 / 2 完全访问；v0.8.80 批 4）
        var accessLevel: Int? = nil
        /// 上一轮已结束且末条是 assistant → 可重新生成
        var canRegenerate: Bool? = nil
        /// 快捷动作（Mac 为唯一文案来源，避免两端硬编码漂移）
        var quickActions: [QuickActionPayload]? = nil
        /// 回合被暂停（pause 后、resume 前；面板头部同款按钮的状态）
        var paused: Bool? = nil
        /// 本对话累计 token（与桌面状态行同一套 AgentUsage）
        var tokens: Int? = nil
        /// 本对话累计成本（未填单价时为 nil——**不显示 0**，与桌面同口径）
        var cost: String? = nil
        /// 本机（Mac）显示名。手机端此前只在配对响应里拿到过一次、且没持久化，
        /// 冷启动后名字为 nil 就会被渲染成"未连接 Mac"，与真实的连接状态互相
        /// 矛盾。随快照持续下发后，手机始终有权威名字（Mac 改名也能跟上）。
        var desktop: String? = nil
        /// 当前会话的白板（2026-10-04 内嵌卡对齐）：标题 + 块清单（preview 截
        /// 200 字符，**不带 base64**——image 块只报 contentLength，帧不超重）。
        var board: BoardPayload? = nil

        /// 板载荷的块类型 = `RemoteBoardContent.BlockPayload`（v0.7.23 起
        /// 单一真相：构建/编码/契约单测都在那边；这里的容器只负责 title）。
        struct BoardPayload: Codable {
            var title: String
            /// image | mermaid | chart | note | table
            var blocks: [RemoteBoardContent.BlockPayload]
            /// 评论（v0.7.24）：未解决在前，手机只读展示。
            var comments: [RemoteBoardContent.CommentPayload]?
        }

        struct ApprovalPayload: Codable {
            var id: String
            var tool: String
            /// readonly | sideEffect | dangerous
            var risk: String
            var summary: String
            /// dangerous 档不提供"始终允许"
            var dangerous: Bool
            /// 结构化出站/购买（v0.9.12）；旧客户端忽略。
            var outbound: OutboundPayload? = nil
            var purchase: PurchasePayload? = nil
        }

        struct OutboundPayload: Codable {
            var channel: String
            var recipients: [String]
            var subject: String?
            var bodyPreview: String?
            var attachmentNames: [String]
            var host: String?
            var actionName: String?
        }

        struct PurchasePayload: Codable {
            var merchant: String
            var amount: String?
            var currency: String?
            var orderID: String?
            var host: String
        }

        struct QuestionPayload: Codable {
            var id: String
            var text: String
            /// 兜底超时（秒），供手机端提示
            var timeout: Int
        }

        struct PlanStepPayload: Codable {
            var content: String
            /// pending | in_progress | done
            var status: String
        }

        struct SubagentPayload: Codable {
            var label: String
            var step: Int
            var maxSteps: Int
            var tool: String?
        }

        struct QueuedPayload: Codable {
            var id: String
            var text: String
        }

        struct QuickActionPayload: Codable {
            var key: String
            var title: String
            var icon: String
        }
    }

    /// 分页帧的批量与截断口径：20 条 × 内容 800 字符 ≈ 16KB，安全落在信箱
    /// 32KB（base64 后）上限内——快照的 2000 字符口径在这里会爆。
    private static let earlierBatchSize = 20

    /// 快照/分页共用的消息映射：截图只报大小（previewLastImage 时最近一张带
    /// 降采样预览），正文/思考/工具参数按快照口径截短。
    private static func mapMessagesForRemote(
        _ slice: ArraySlice<AgentMessage>, previewLastImage: Bool = false
    ) -> [RemoteSnapshotMessage] {
        let lastImageMessageID = previewLastImage
            ? slice.last { ($0.content ?? "").hasPrefix("data:image/") }?.id : nil
        return slice.map { message -> RemoteSnapshotMessage in
            var msg = RemoteSnapshotMessage(
                id: message.id.uuidString,
                role: message.role.rawValue,
                content: message.content.map { String($0.prefix(2000)) },
                reasoning: message.reasoning.map { String($0.prefix(600)) },
                toolCalls: message.toolCalls.map { $0.map(\.function.name) },
                toolArgs: message.toolCalls.map { $0.map { String($0.function.arguments.prefix(160)) } })
            if let content = message.content, content.hasPrefix("data:image/") {
                msg.imageKB = content.count / 1024
                msg.content = nil
                if message.id == lastImageMessageID {
                    msg.imagePreview = Self.downscaledPreviewDataURI(from: content)
                }
            }
            return msg
        }
    }

    func pushSnapshot(force: Bool) {
        // 手机正停在对话页 = 看过（未读接力：快照推送即"浏览中"的回执）。
        markRemoteSeen(remoteConversationID)
        guard isEnabled, case .signedIn = syncStore.authState else { return }
        if force { lastForcedPush = Date() }
        // 无活动会话也要回空快照：手机端"已连接、空闲"是合法状态，静默会让对端以为信道死了
        let session = remoteSession
        // 截图消息：content 是超长 data URI（截断后是乱码碎片）——不发原文，
        // 只报大小；**最近一张**才带降采样预览（帧预算有限，见下方 encode 分层）。
        let messages = Self.mapMessagesForRemote(session?.messages.suffix(100) ?? [],
                                                 previewLastImage: true)
        // PERF-5：先算**廉价指纹**（整数组合，O(可见消息数)），没变化就不走
        // "映射 100 条消息 + 全量 JSON 编码"的重路径——此前编码只为指纹比对，
        // Agent 流式期间每秒与 flush 节拍叠在 MainActor 上。字段必须与下方
        // frame 的全部输入一一对应，漏一个 = 手机端 stale。
        var fingerprintInput = Hasher()
        fingerprintInput.combine(remoteConversationID)
        fingerprintInput.combine(AppState.live?.aiPreference.model)
        fingerprintInput.combine(session?.contextLabel)
        fingerprintInput.combine(session?.fullAccess)
        fingerprintInput.combine(session?.conversationUsage.formattedUSD)
        fingerprintInput.combine(session?.isPaused ?? false)
        fingerprintInput.combine(session?.isProcessing ?? false)
        fingerprintInput.combine(session.map { Int(($0.contextFraction * 100).rounded()) })
        fingerprintInput.combine(session?.queuedMessages.count)
        fingerprintInput.combine(UserPromptCenter.shared.pending?.id)
        fingerprintInput.combine(session?.pendingApproval?.id)
        fingerprintInput.combine(Self.remoteCanRegenerate(session))
        fingerprintInput.combine(Self.quickActionPayloads()?.count)
        fingerprintInput.combine(AgentPlanStore.shared.lastUpdated)
        fingerprintInput.combine(WhiteboardStore.shared.lastUpdated)
        fingerprintInput.combine(Self.remoteTokenCount(session))
        fingerprintInput.combine(Host.current().localizedName)
        if session?.isProcessing == true {
            fingerprintInput.combine(session?.processingStartedAt.map { Int(Date().timeIntervalSince($0)) } ?? 0)
        }
        for message in session?.messages.suffix(100) ?? [] {
            fingerprintInput.combine(message.id)
            fingerprintInput.combine(message.content?.count)
            fingerprintInput.combine(message.reasoning?.count)
            fingerprintInput.combine(message.toolCalls?.count)
            fingerprintInput.combine(message.toolCalls?.last?.function.arguments.count)
        }
        for run in session?.runningSubagents ?? [] {
            fingerprintInput.combine(run.id)
            fingerprintInput.combine(run.step)
            fingerprintInput.combine(run.currentTool)
        }
        let cheapFingerprint = fingerprintInput.finalize()
        if !force && cheapFingerprint == lastSnapshotFingerprint { return }
        lastSnapshotFingerprint = cheapFingerprint

        let elapsedSeconds = session?.processingStartedAt.map {
            max(0, Int(Date().timeIntervalSince($0)))
        }
        // 帧预算：信箱单条上限 32KB（AES-GCM combined → base64 后），JSON 侧留
        // 22K。超限逐级降级（长会话 100 条 × 2000 字符的老隐患也顺带收口）：
        // ① 消息截短（40 条/内容 500）② 只留状态与 board、消息清空。
        func encodeFrame(_ frame: RemoteSnapshotFrame) -> String? {
            (try? SyncJSON.makeEncoder().encode(frame)).flatMap { String(data: $0, encoding: .utf8) }
        }
        var frame = RemoteSnapshotFrame(
            t: "snapshot", messages: Array(messages),
            busy: session?.isProcessing ?? false,
            // P1-21：报面板**实际**会话（deliveryTarget 跟随桌面切换）而非
            // 远程最后一次触达的 stale 缓存——手机高亮与会话流一致。
            session: session?.conversationId?.uuidString ?? remoteConversationID,
            model: AppState.live?.aiPreference.model,
            contextPercent: session.map { Int(($0.contextFraction * 100).rounded()) },
            contextBudget: session?.effectiveContextBudget,
            contextTriggerPercent: session.map {
                Int(($0.streamPreference.compactionTriggerPercent * 100).rounded())
            },
            lastAckAt: lastAckAt.map { ISO8601DateFormatter().string(from: $0) },
            queueCount: session.map { $0.queuedMessages.count },
            elapsed: (session?.isProcessing ?? false) ? elapsedSeconds : nil,
            approval: Self.approvalPayload(session?.pendingApproval),
            question: Self.questionPayload(UserPromptCenter.shared.pending),
            plan: Self.planPayload(session?.conversationId?.uuidString),
            subagents: Self.subagentPayloads(session?.runningSubagents ?? []),
            queued: Self.queuedPayloads(session?.queuedMessages ?? []),
            context: session?.contextLabel,
            fullAccess: session?.fullAccess,
            accessLevelName: session.map { $0.accessLevel.displayName },
            accessLevel: session?.accessLevel.rawValue,
            canRegenerate: Self.remoteCanRegenerate(session),
            quickActions: Self.quickActionPayloads(),
            paused: session?.isPaused ?? false,
            tokens: Self.remoteTokenCount(session),
            cost: session?.conversationUsage.formattedUSD,
            desktop: Host.current().localizedName ?? "Mac",
            board: Self.boardPayload(session?.conversationId?.uuidString))
        var frameJSON = encodeFrame(frame) ?? ""
        if frameJSON.count > Self.snapshotFrameBudget {
            // 二级：减消息量与截断（保住截图预览）
            frame.messages = messages.suffix(16).map { message -> RemoteSnapshotMessage in
                var m = message
                m.content = m.content.map { String($0.prefix(300)) }
                m.reasoning = m.reasoning.map { String($0.prefix(150)) }
                m.toolArgs = m.toolArgs.map { $0.map { String($0.prefix(100)) } }
                return m
            }
            frameJSON = encodeFrame(frame) ?? ""
        }
        if frameJSON.count > Self.snapshotFrameBudget {
            // 三级：丢预览（手机只看得到"截图 · N KB"），消息保 16 条短文
            frame.messages = frame.messages.map { message -> RemoteSnapshotMessage in
                var m = message
                m.imagePreview = nil
                return m
            }
            frameJSON = encodeFrame(frame) ?? ""
        }
        if frameJSON.count > Self.snapshotFrameBudget {
            // 四级：只留状态与 board
            frame.messages = []
            frameJSON = encodeFrame(frame) ?? ""
        }
        guard !frameJSON.isEmpty else { return }
        let fingerprint = frameJSON
        if !force && fingerprint == lastSnapshotJSON { return }
        lastSnapshotJSON = fingerprint
        guard let payload = Self.encrypt(data: Data(frameJSON.utf8), sessionKeyB64: sessionKeyB64) else { return }
        Self.remoteDebug("snapshot push (\(frame.messages.count) msgs, busy=\(frame.busy), force=\(force))")
        pushPayload(payload, lane: "snapshot", replace: true)
        notifyInterventionTransitions(frame)
    }

    /// 审批 / 提问出现的沿触发（v0.8.38 批三）：手机在前台也能立刻看到 banner，
    /// 通知里直接 Allow/Deny。同一 id 只发一次；消失后清空以便下一轮再触发。
    private var lastNotifiedApprovalID: String?
    private var lastNotifiedQuestionID: String?

    private func notifyInterventionTransitions(_ frame: RemoteSnapshotFrame) {
        guard isEnabled, sessionKeyB64 != nil else { return }
        let session = remoteSession?.conversationId?.uuidString ?? remoteConversationID
        if let approval = frame.approval {
            if approval.id != lastNotifiedApprovalID {
                lastNotifiedApprovalID = approval.id
                var payload: [String: Any] = [
                    "t": "notify",
                    "kind": "approval",
                    "id": approval.id,
                    "text": String(localized: "Approval needed: \(approval.tool)"),
                    "body": approval.summary,
                ]
                if let session { payload["session"] = session }
                sendInner(payload)
            }
        } else {
            lastNotifiedApprovalID = nil
        }
        if let question = frame.question {
            if question.id != lastNotifiedQuestionID {
                lastNotifiedQuestionID = question.id
                var payload: [String: Any] = [
                    "t": "notify",
                    "kind": "question",
                    "id": question.id,
                    "text": String(localized: "Agent has a question"),
                    "body": String(question.text.prefix(400)),
                ]
                if let session { payload["session"] = session }
                sendInner(payload)
            }
        } else {
            lastNotifiedQuestionID = nil
        }
    }

    // MARK: - 快照：人工介入 / 进度载荷组装（有界截断，保持帧小）

    /// 待审批工具调用 → 载荷。`dangerous` 档供手机禁用"始终允许"。
    private static func approvalPayload(
        _ approval: PendingToolApproval?
    ) -> RemoteSnapshotFrame.ApprovalPayload? {
        guard let approval else { return nil }
        let risk: String
        switch approval.risk {
        case .readonly: risk = "readonly"
        case .sideEffect: risk = "sideEffect"
        case .dangerous: risk = "dangerous"
        }
        let outbound = approval.outbound.map {
            RemoteSnapshotFrame.OutboundPayload(
                channel: $0.channel.rawValue,
                recipients: $0.recipients,
                subject: $0.subject,
                bodyPreview: $0.bodyPreview.map { String($0.prefix(600)) },
                attachmentNames: $0.attachmentNames,
                host: $0.host,
                actionName: $0.actionName)
        }
        let purchase = approval.purchase.map {
            RemoteSnapshotFrame.PurchasePayload(
                merchant: $0.merchant,
                amount: $0.amount.map { "\($0)" },
                currency: $0.currency,
                orderID: $0.orderID,
                host: $0.host)
        }
        return RemoteSnapshotFrame.ApprovalPayload(
            id: approval.id.uuidString,
            tool: approval.toolCall.function.name,
            risk: risk,
            summary: String(approval.argumentsSummary.prefix(240)),
            dangerous: approval.risk == .dangerous,
            outbound: outbound,
            purchase: purchase)
    }

    /// Agent 反问（`UserPromptCenter` 是全局单例，不挂 session）→ 载荷。
    private static func questionPayload(
        _ pending: PendingUserQuestion?
    ) -> RemoteSnapshotFrame.QuestionPayload? {
        guard let pending else { return nil }
        return RemoteSnapshotFrame.QuestionPayload(
            id: pending.id.uuidString,
            text: String(pending.question.prefix(800)),
            timeout: Int(UserPromptCenter.answerTimeout))
    }

    /// 当前会话白板 → 载荷（空板返回 nil——不发空帧）。构建在纯逻辑
    /// `RemoteBoardContent`（预算感知：note 全文/表格行/图片缩略按真实编码
    /// 字节数逐块填充，装不下退回 preview）。
    static func boardPayload(_ conversationID: String?) -> RemoteSnapshotFrame.BoardPayload? {
        let board = WhiteboardStore.shared.board(for: conversationID)
        guard !board.blocks.isEmpty else { return nil }
        let result = RemoteBoardContent.build(
            blocks: board.blocks.map {
                RemoteBoardContent.Input(type: $0.type, title: $0.title, content: $0.content)
            },
            thumbnail: { dataURI in downscaledPreviewDataURI(from: dataURI) })
        let comments = RemoteBoardContent.buildComments(board.comments ?? []) { blockID in
            guard let blockID else { return "整板" }
            guard let number = board.blockNumber(of: blockID) else { return "已删除的块" }
            let block = board.blocks[number - 1]
            return "块 \(number) · \((block.title?.isEmpty == false) ? block.title! : block.type)"
        }
        return RemoteSnapshotFrame.BoardPayload(
            title: board.title, blocks: result.payload,
            comments: comments.isEmpty ? nil : comments)
    }

    /// 截图 data URI → 预算内降采样 JPEG data URI。快照帧有 22K 预算，
    /// 预览只占 ~10K：按 (边长, 质量) 逐档降级，哪档装得下用哪档。
    static func downscaledPreviewDataURI(from dataURI: String) -> String? {
        guard let comma = dataURI.firstIndex(of: ","),
              let data = Data(base64Encoded: String(dataURI[dataURI.index(after: comma)...]),
                              options: .ignoreUnknownCharacters),
              let image = NSImage(data: data) else { return nil }
        let budget = 12_000
        for (maxSide, quality) in [(CGFloat(480), 0.5), (CGFloat(360), 0.4),
                                   (CGFloat(280), 0.32), (CGFloat(220), 0.28),
                                   (CGFloat(180), 0.25)] {
            var size = image.size
            let longest = max(size.width, size.height)
            guard longest > 0 else { return nil }
            if longest > maxSide {
                let scale = maxSide / longest
                size = NSSize(width: size.width * scale, height: size.height * scale)
            }
            guard let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(max(1, size.width)), pixelsHigh: Int(max(1, size.height)),
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .calibratedRGB, bytesPerRow: 0, bitsPerPixel: 0) else { continue }
            rep.size = size
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            image.draw(in: NSRect(origin: .zero, size: size))
            NSGraphicsContext.restoreGraphicsState()
            guard let jpeg = rep.representation(using: .jpeg, properties: [.compressionFactor: quality]),
                  let uri = "data:image/jpeg;base64,\(jpeg.base64EncodedString())" as String?,
                  uri.count <= budget else { continue }
            return uri
        }
        return nil
    }

    /// `updatePlan` 清单：最多 20 步、每步截 120（按会话读取——计划跟着会话走）。
    private static func planPayload(_ conversationID: String?) -> [RemoteSnapshotFrame.PlanStepPayload]? {
        let steps = AgentPlanStore.shared.steps(for: conversationID)
        guard !steps.isEmpty else { return nil }
        return steps.prefix(20).map {
            RemoteSnapshotFrame.PlanStepPayload(
                content: String($0.content.prefix(120)), status: $0.status)
        }
    }

    /// 子代理进度：最多 4 条、label 截 80。
    private static func subagentPayloads(
        _ runs: [AgentSessionStore.SubagentProgress]
    ) -> [RemoteSnapshotFrame.SubagentPayload]? {
        guard !runs.isEmpty else { return nil }
        return runs.prefix(4).map {
            RemoteSnapshotFrame.SubagentPayload(
                label: String($0.label.prefix(80)), step: $0.step,
                maxSteps: $0.maxSteps, tool: $0.currentTool)
        }
    }

    /// 排队消息：最多 8 条、每条截 120（手机端可逐条移除）。
    private static func queuedPayloads(
        _ items: [AgentSessionStore.QueuedMessage]
    ) -> [RemoteSnapshotFrame.QueuedPayload]? {
        guard !items.isEmpty else { return nil }
        return items.prefix(8).map {
            RemoteSnapshotFrame.QueuedPayload(
                id: $0.id.uuidString, text: String($0.text.prefix(120)))
        }
    }

    /// 快捷动作（Mac 为唯一文案来源，两端不硬编码）。
    private static func quickActionPayloads() -> [RemoteSnapshotFrame.QuickActionPayload]? {
        let list = AgentQuickAction.allCases.map {
            RemoteSnapshotFrame.QuickActionPayload(key: $0.wire, title: $0.title, icon: $0.icon)
        }
        return list.isEmpty ? nil : list
    }

    /// 与桌面 `AgentPanel.canRegenerate` 同口径：回合结束、非提问态、末条是 assistant。
    private static func remoteCanRegenerate(_ session: AgentSessionStore?) -> Bool {
        guard let session, !session.isProcessing, !session.awaitingQuestion else { return false }
        return session.messages.last?.role == .assistant
    }

    /// 手机端审批决定的线路值 → `ApprovalDecision`（未知值按最保守的"拒绝"处理）。
    private static func approvalDecision(_ wire: String) -> ApprovalDecision {
        switch wire {
        case "allowOnce": return .allowOnce
        case "alwaysAllow": return .alwaysAllow
        default: return .deny
        }
    }

    /// 本对话累计 token（0 → nil：手机端不显示 "0 token" 这种噪音）。
    private static func remoteTokenCount(_ session: AgentSessionStore?) -> Int? {
        let total = session?.conversationUsage.totalTokens ?? 0
        return total > 0 ? total : nil
    }

    // MARK: - 只读信息帧（能力 / 统计 / 轨迹 / 模型）
    //
    // 这四类都是**手机主动请求、Mac 一次性回包**（走 controller lane 的普通
    // 回包，不进每秒快照——数据量比状态大，按需取才合理，也与 sessions 列表
    // 的既有约定一致）。

    /// 组装内层回包 JSON（编码失败给一个显式错误帧，别让手机端干等）。
    private static func encodeInfoFrame(_ dict: [String: Any]) -> String {
        (try? JSONSerialization.data(withJSONObject: dict))
            .flatMap { String(data: $0, encoding: .utf8) }
            ?? "{\"t\":\"error\",\"message\":\"encode failed\"}"
    }

    private static func remoteRiskName(_ risk: ToolRisk) -> String {
        switch risk {
        case .readonly: return "readonly"
        case .sideEffect: return "sideEffect"
        case .dangerous: return "dangerous"
        }
    }

    /// 能力与工具：Agent 可调用的全部工具（含风险分级）+ 技能库。
    /// 与桌面「能力」页同源（`AgentCapabilitiesView`）。
    private static func capabilitiesFrame() -> String {
        let defs = BrowserToolProvider.toolDefs + MCPStore.shared.toolDefs
        let tools: [[String: Any]] = defs.map { def in
            [
                "name": def.function.name,
                "description": String(def.function.description.prefix(300)),
                "risk": remoteRiskName(ToolRisk.classify(def.function.name)),
            ]
        }
        let skills: [[String: String]] = SkillStore.shared.skills.map {
            ["name": $0.name, "description": String($0.description.prefix(300))]
        }
        return encodeInfoFrame(["t": "capabilities", "tools": tools, "skills": skills])
    }

    /// 跨会话用量统计（与桌面「用量」页、桥 `/agent/stats` 同一份口径）。
    private static func statsFrame() -> String {
        let store = ConversationStore()
        let preference = AppState.live?.aiPreference
        let stats = UsageStats.derive(from: store.conversations,
                                      price: { preference?.usagePrice(for: $0) })
        var payload: [String: Any] = [
            "t": "stats",
            "totalTokens": stats.totalTokens,
            "promptTokens": stats.promptTokens,
            "completionTokens": stats.completionTokens,
            "turns": stats.turns,
            "conversations": stats.conversations,
            "unpricedTokens": stats.unpricedTokens,
            "longestConversationSeconds": (stats.longestConversation * 10).rounded() / 10,
            "currentStreak": stats.currentStreak,
            "longestStreak": stats.longestStreak,
            "models": stats.models.map { model -> [String: Any] in
                ["model": model.id, "tokens": model.tokens,
                 "promptTokens": model.promptTokens,
                 "completionTokens": model.completionTokens,
                 "cost": model.cost as Any]
            },
        ]
        payload["cost"] = stats.cost as Any
        payload["peakDayTokens"] = stats.peakDayTokens
        return encodeInfoFrame(payload)
    }

    /// 当前会话的轨迹（Thought → Action → Observation，按回合）+ 聚合统计。
    /// 只回最近 20 个回合、每回合只留手机要展示的字段——帧能小则小。
    private func traceFrame() -> String {
        guard let app = AppState.live,
              let sid = remoteConversationID ?? remoteSession?.conversationId?.uuidString,
              let id = UUID(uuidString: sid),
              let conversation = app.conversationStore.conversation(for: id) else {
            return Self.encodeInfoFrame(["t": "trace", "turns": [], "stats": [:]])
        }
        let preference = app.aiPreference
        let turns = AgentTrace.turns(of: conversation, price: { preference.usagePrice(for: $0) })
        let stats = AgentTrace.stats(of: turns)
        let trimmed: [[String: Any]] = turns.suffix(20).map { turn in
            var out: [String: Any] = [
                "turn": turn["turn"] as? Int ?? 0,
                "goal": String((turn["goal"] as? String ?? "").prefix(240)),
                "toolCalls": turn["toolCalls"] as? Int ?? 0,
            ]
            if let answer = turn["answer"] as? String, !answer.isEmpty {
                out["answer"] = String(answer.prefix(400))
            }
            if let started = turn["startedAt"] as? String { out["startedAt"] = started }
            if let tokens = turn["tokens"] { out["tokens"] = tokens }
            if let cost = turn["cost"] { out["cost"] = cost }
            if let model = turn["model"] { out["model"] = model }
            out["steps"] = (turn["steps"] as? [[String: Any]] ?? []).map { step -> [String: Any] in
                var s: [String: Any] = ["action": step["action"] as? String ?? "?"]
                if let ms = step["ms"] { s["ms"] = ms }
                if let denied = step["denied"] as? Bool, denied { s["denied"] = true }
                if let threw = step["threwError"] as? Bool, threw { s["failed"] = true }
                return s
            }
            return out
        }
        return Self.encodeInfoFrame(["t": "trace", "turns": trimmed, "stats": stats])
    }

    /// 可用的模型服务档案 + 当前档案的候选模型（手机「模型」页）。
    private static func modelsFrame() -> String {
        guard let preference = AppState.live?.aiPreference else {
            return encodeInfoFrame(["t": "models", "profiles": [], "models": [], "active": ""])
        }
        let profiles: [[String: String]] = preference.profiles.map {
            ["id": $0.id.uuidString, "name": $0.name, "model": $0.model]
        }
        return encodeInfoFrame([
            "t": "models",
            "profiles": profiles,
            "active": preference.activeProfile?.id.uuidString ?? "",
            "models": preference.activeProfile?.modelList ?? [],
        ])
    }

    /// 手机切换服务档案 / 模型（与桌面模型菜单同一落点：改当前档案）。
    private func applyModelChange(_ inner: RemoteInnerFrame) {
        guard let preference = AppState.live?.aiPreference else { return }
        if let pid = inner.profile, let uuid = UUID(uuidString: pid) {
            preference.activeProfileID = uuid
        }
        if let model = inner.model, !model.isEmpty {
            preference.model = model
        }
    }

    /// pull 兜底（1s 一拍）：取走桌面信箱帧；服务器顺带盖在线戳。
    private var pollInFlight = false
    /// 已处理过的帧 id（express 先到时，兜底 pull 的同 id 行直接跳过）
    private var processedInboxIDs: Set<Int64> = []
    /// 去重集的插入序（淘汰最旧用；Set 无序）。
    private var processedInboxOrder: [Int64] = []
    /// 待回执帧（v0.8.81 批 4）：WS express 行不会像 pull 那样被取走，
    /// 处理完要 ack 才会从服务器信箱删除。按 200 条/批、500ms 合并发送。
    private var pendingAckIDs: [Int64] = []
    private var ackTask: Task<Void, Never>?
    private var ackInFlight = false
    @Published private(set) var lastAckAt: Date?
    @Published private(set) var ackedFrames = 0
    /// 诊断/桥用：还没回执的帧数（不出现在 UI 热路径）。
    var pendingAckCountForBridge: Int { pendingAckIDs.count }
    private func pollInbox() {
        guard isEnabled, case .signedIn = syncStore.authState, !pollInFlight else { return }
        pollInFlight = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.pollInFlight = false }
            guard let token = try? await self.syncStore.remoteAuthToken() else { return }
            do {
                let resp = try await SyncAPIClient.remotePullInbox(
                    baseURL: self.baseURL, accessToken: token,
                    deviceID: self.syncStore.deviceID, role: "desktop")
                self.noteLinkActivity()
                self.ingestInboxItems(resp.items)
            } catch {
                self.consecutivePollFailures += 1
                self.lastPollError = error.localizedDescription
                Self.remoteDebug("pull failed: \(error.localizedDescription)")
            }
        }
    }

    // MARK: - 配对

    struct RemotePairingQR: Codable {
        var v: Int
        var s: String
        var c: String
        var k: String
        var d: String
    }

    /// 生成配对码 + 二维码（会话密钥首次生成后存 Keychain，长期复用）。
    func startPairing() {
        Task { @MainActor in
            do {
                let token = try await syncStore.remoteAuthToken()
                // 先对齐已配对数（认领检测的基线），再签发新码
                if let existing = try? await SyncAPIClient.remoteDevices(
                    baseURL: baseURL, accessToken: token).devices {
                    pairedDevices = existing
                }
                deviceCountAtPairingStart = pairedDevices.count
                let deviceName = Host.current().localizedName ?? "Mac"
                let resp = try await SyncAPIClient.remotePairingStart(
                    baseURL: baseURL, accessToken: token,
                    deviceID: syncStore.deviceID, deviceName: deviceName)
                let key = try currentOrCreateSessionKey()
                let qrPayload = RemotePairingQR(
                    v: 1, s: baseURL, c: resp.code, k: key, d: syncStore.deviceID)
                let qrData = try SyncJSON.makeEncoder().encode(qrPayload)
                pairingStartedAt = Date()
                activePairing = ActivePairing(
                    code: resp.code,
                    expiresAt: Date().addingTimeInterval(600),
                    qrImage: Self.makeQR(from: String(data: qrData, encoding: .utf8) ?? ""))
                refreshDevices()
            } catch {
                connection = .error(error.localizedDescription)
            }
        }
    }

    /// 登录二维码要顺带携带的配对信息（c/k/d）；远程未开启或未登录时返回 nil
    /// —— 那样手机只完成「登录本机」，仍需单独扫码配对。
    ///
    /// 起因：会话密钥（`k`）此前**只存在于配对码里**，扫码登录只解决账号登录，
    /// 于是手机扫完登录码会一直停在配对页（用户实测反馈）。
    func pairingPayloadForLoginQR() async -> [String: Any]? {
        guard isEnabled, case .signedIn = syncStore.authState else { return nil }
        do {
            let token = try await syncStore.remoteAuthToken()
            let resp = try await SyncAPIClient.remotePairingStart(
                baseURL: baseURL, accessToken: token,
                deviceID: syncStore.deviceID,
                deviceName: Host.current().localizedName ?? "Mac")
            let key = try currentOrCreateSessionKey()
            return ["c": resp.code, "k": key, "d": syncStore.deviceID]
        } catch {
            Self.remoteDebug("pairing payload for login QR failed: \(error.localizedDescription)")
            return nil
        }
    }

    /// 服务器向桌面频道发布的认领通知（express）——二维码即刻收起。
    private func handlePairingClaimed() {
        guard activePairing != nil else { return }
        Self.remoteDebug("pairing claimed (notify) → clear QR")
        clearActivePairing()
        refreshDevices()
    }

    private func clearActivePairing() {
        activePairing = nil
        pairingStartedAt = nil
    }

    /// 认领检测兜底（Redis 未配置时 notify 收不到）：二维码显示期间每 2s
    /// 刷一次设备列表，数量增加 = 已认领；过期自动收起。
    private var pairingStartedAt: Date?
    private var deviceCountAtPairingStart = 0
    private var claimWatchCounter = 0
    private func claimWatchTick() {
        guard let pairing = activePairing else {
            claimWatchCounter = 0
            return
        }
        if pairing.expiresAt.timeIntervalSinceNow < -5 {
            clearActivePairing()
            return
        }
        claimWatchCounter += 1
        guard claimWatchCounter % 2 == 0 else { return }
        Task { @MainActor [weak self] in
            guard let self, let token = try? await self.syncStore.remoteAuthToken() else { return }
            guard let devices = try? await SyncAPIClient.remoteDevices(
                baseURL: self.baseURL, accessToken: token).devices else { return }
            self.pairedDevices = devices
            if self.activePairing != nil,
               devices.count > self.deviceCountAtPairingStart {
                Self.remoteDebug("pairing claimed (poll) → clear QR")
                self.clearActivePairing()
            }
        }
    }

    func refreshDevices() {
        guard case .signedIn = syncStore.authState else { return }
        Task { @MainActor [weak self] in
            guard let self, let token = try? await self.syncStore.remoteAuthToken() else { return }
            guard let devices = try? await SyncAPIClient.remoteDevices(
                baseURL: self.baseURL, accessToken: token).devices else { return }
            self.pairedDevices = devices
        }
    }

    func revoke(deviceID: String, controllerName: String?) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let token = try await self.syncStore.remoteAuthToken()
                try await SyncAPIClient.remotePairingRevoke(
                    baseURL: self.baseURL, accessToken: token,
                    deviceID: deviceID, controllerName: controllerName)
                self.refreshDevices()
            } catch {
                self.connection = .error(error.localizedDescription)
            }
        }
    }

    // MARK: - 桥（E2E/自动化）辅助

    /// 桥（E2E/自动化）读取当前配对码与密钥。**仅限本地自动化桥**，
    /// 等价于把二维码内容给到本机脚本——不得经任何网络端点外暴。
    struct PairingSecrets {
        let code: String
        let sessionKeyB64: String
    }

    var pairingSecrets: PairingSecrets? {
        guard let activePairing, let key = sessionKeyB64 else { return nil }
        return PairingSecrets(code: activePairing.code, sessionKeyB64: key)
    }

    /// 桥用：本机在配对里的设备 id（手机的 push / blob 上传都按它寻址这台 Mac）。
    var deviceIDForBridge: String { syncStore.deviceID }

    var connectionForBridge: String {
        switch connection {
        case .off: return "off"
        case .connecting: return "connecting"
        case .online: return "online"
        case .error(let message): return "error: \(message)"
        }
    }

    // MARK: - 手机遥控的目标会话

    /// 手机端选中的**对话** id（ConversationStore 的对话；nil = 最新一条）
    private var remoteConversationID: String?
    /// 远程新建的会话强引用——AgentScheduler 里是弱引用，不持有会立即释放，
    /// 表现为"列表闪烁/新建无效"。
    private var remoteCreatedSessions: [AgentSessionStore] = []

    /// 远程对话的执行者 = Mac 当前活跃的 Agent 会话（面板）；选中的对话
    /// 会在它里面打开——**远程发消息与本地发消息完全等效**。
    private var remoteSession: AgentSessionStore? {
        AgentScheduler.shared.deliveryTarget
    }

    // MARK: - 手机发图（v0.8.69 批 1）

    /// 图片分片聚合缓冲（id → 状态）。push 帧硬限 32KB——图片 base64 切
    /// ~24KB 片分帧传输，Mac 端按 id 聚齐 total 片后落盘。非配对信道的
    /// 明文不会出现：分片走 innerFrame（端到端密文，与指令同密级）。
    private var photoBuffers: [String: RemotePhotoTransfer.Accumulator] = [:]

    /// 落盘目录：agent workspace 下的 RemoteUploads/（readFile/lookImage
    /// 白名单内——Agent 无需额外授权即可读）。
    private var photoUploadDirectory: URL {
        AgentWorkspace.shared.directory.appendingPathComponent("RemoteUploads", isDirectory: true)
    }

    /// 单帧处理入口（photo-start / photo-chunk）。
    private func handlePhotoFrame(_ inner: RemoteInnerFrame) {
        guard let id = inner.id, !id.isEmpty else { return }
        switch inner.t {
        case "photo-start":
            let total = max(1, inner.total ?? 1)
            guard let acc = RemotePhotoTransfer.Accumulator(
                total: total, name: inner.name ?? "photo.jpg") else {
                sendInner(["t": "photo-error", "id": id,
                           "message": String(localized: "Invalid photo metadata")])
                return
            }
            photoBuffers[id] = acc
        case "photo-chunk":
            guard photoBuffers[id] != nil else { return }
            let idx = inner.idx ?? 0
            guard let b64 = inner.data, let data = Data(base64Encoded: b64) else {
                photoBuffers[id] = nil
                sendInner(["t": "photo-error", "id": id,
                           "message": String(localized: "A chunk failed to decode — please resend the photo")])
                return
            }
            if !photoBuffers[id]!.add(chunk: idx, data: data) {
                photoBuffers[id] = nil
                sendInner(["t": "photo-error", "id": id,
                           "message": String(localized: "Invalid chunk index — please resend the photo")])
                return
            }
            guard photoBuffers[id]!.isComplete else { return }
            finishPhoto(id: id)
        default:
            break
        }
    }

    /// 聚齐落盘：workspace/RemoteUploads/<时间戳>-<名> → 当前会话 system 备注
    /// （模型可见，Agent 可直接 lookImage 该路径）→ 回执手机。
    private func finishPhoto(id: String) {
        guard let transfer = photoBuffers[id] else { return }
        photoBuffers[id] = nil
        guard let joined = transfer.assembled, !joined.isEmpty else {
            sendInner(["t": "photo-error", "id": id,
                       "message": String(localized: "Photo chunks arrived incomplete — please resend")])
            return
        }
        try? FileManager.default.createDirectory(at: photoUploadDirectory,
                                                 withIntermediateDirectories: true)
        let url = photoUploadDirectory.appendingPathComponent(
            RemotePhotoTransfer.Accumulator.uploadFileName(name: transfer.name, stamp: remoteUploadStamp))
        do {
            try joined.write(to: url, options: .atomic)
        } catch {
            sendInner(["t": "photo-error", "id": id,
                       "message": String(localized: "Failed to save on the Mac: \(error.localizedDescription)")])
            return
        }
        let size = ByteCountFormatter.string(fromByteCount: Int64(joined.count), countStyle: .file)
        remoteSession?.appendExternalNote(String(localized: "Phone sent a photo, saved to \(url.path) (\(size)). Use lookImage on this path if the user asks about it."))
        sendInner(["t": "photo-saved", "id": id, "path": url.path, "size": joined.count])
        Log.app.info("remote: photo \(transfer.name, privacy: .public) → \(url.path, privacy: .public) (\(joined.count) bytes)")
    }

    /// 落盘文件名里的时间戳（秒级；本地时区，去掉路径分隔符）。
    private var remoteUploadStamp: String {
        DateFormatter.localizedString(from: Date(), dateStyle: .short, timeStyle: .medium)
            .replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
            .replacingOccurrences(of: " ", with: "_")
    }

    // MARK: - 文件中转（v0.8.92 件 3）

    /// 任意文件走服务器 blob（线格式与纯逻辑见 `RemoteBlobTransfer`）。收文件**串行**：
    /// 帧触发的与补投的排同一条队，一次只下一份——大文件不并发抢带宽，
    /// 落地顺序 = 到达顺序。
    private var blobQueue: [(id: String, manifest: RemoteBlobTransfer.Manifest)] = []
    /// 排着或正在下的 id：补投列表里再见到的直接跳过（去重的另一半是已处理集）。
    private var blobActiveIDs: Set<String> = []
    private var blobWorkerRunning = false
    private var lastBlobPollAt: Date?
    private var lastBlobError: String?
    private var recentlyLandedFiles: [[String: Any]] = []
    static let blobPollInterval: TimeInterval = 30

    /// 已处理完的 blob id（落地成功，或内容对不上、已让服务器删掉）。落偏好——
    /// 重启后"落地成功但 DELETE 没发出去"的那份不会被再下一遍。
    private static let receivedBlobIDsKey = "remote.receivedBlobIDs"
    private static let receivedBlobIDLimit = 300
    private var receivedBlobIDsCache: [String]?

    private var receivedBlobIDs: [String] {
        get {
            if let cache = receivedBlobIDsCache { return cache }
            let stored = AppPrefs.defaults.stringArray(forKey: Self.receivedBlobIDsKey) ?? []
            receivedBlobIDsCache = stored
            return stored
        }
        set {
            receivedBlobIDsCache = Array(newValue.suffix(Self.receivedBlobIDLimit))
            AppPrefs.defaults.set(receivedBlobIDsCache, forKey: Self.receivedBlobIDsKey)
        }
    }

    /// 手机发来的 `file` 帧：清单在帧里，内容去服务器取。
    private func handleFileFrame(_ inner: RemoteInnerFrame) {
        guard let id = inner.id, RemoteBlobTransfer.isBlobID(id) else { return }
        let manifest = RemoteBlobTransfer.Manifest(
            name: inner.name ?? "file", mime: inner.mime ?? "",
            size: inner.size ?? 0, sha256: inner.sha256 ?? "")
        if let failure = RemoteBlobTransfer.claimedSizeFailure(manifest) {
            // 声称的大小就超出上限：不下载，直接让服务器删掉并回执
            Task { @MainActor in await self.discardBlob(id: id, manifest: manifest, failure: failure) }
            return
        }
        enqueueBlob(id: id, manifest: manifest)
    }

    private func enqueueBlob(id: String, manifest: RemoteBlobTransfer.Manifest) {
        guard !blobActiveIDs.contains(id), !receivedBlobIDs.contains(id) else { return }
        blobActiveIDs.insert(id)
        blobQueue.append((id, manifest))
        startBlobWorker()
    }

    private func startBlobWorker() {
        guard !blobWorkerRunning else { return }
        blobWorkerRunning = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.blobWorkerRunning = false }
            while !self.blobQueue.isEmpty {
                let next = self.blobQueue.removeFirst()
                await self.receiveBlob(id: next.id, manifest: next.manifest)
            }
        }
    }

    /// 下一份：下载 → 解密 → 与清单核对 → 落 workspace/RemoteUploads/ → 会话备注
    /// → 回执手机 → 删服务器上的那份。失败分两类：**内容对不上 / 服务器上已经没了**
    /// 是永久性的，记进已处理并让服务器删掉（否则补投每轮重下）；网络与令牌问题
    /// 不记，留给补投在下一轮重试，也不回执（回执了手机会显示失败，其实随后就成）。
    private func receiveBlob(id: String, manifest: RemoteBlobTransfer.Manifest) async {
        defer { blobActiveIDs.remove(id) }
        let key = sessionKeyB64
        do {
            let token = try await syncStore.remoteAuthToken()
            let ciphertext = try await SyncAPIClient.remoteBlobDownload(
                baseURL: baseURL, accessToken: token, id: id)
            guard let key else { throw RemoteBlobTransfer.Failure.badKey }
            let plaintext = try RemoteBlobTransfer.open(ciphertext, sessionKeyB64: key)
            if let failure = RemoteBlobTransfer.verify(plaintext, against: manifest) {
                throw failure
            }
            let url = try landBlob(plaintext, manifest: manifest)
            receivedBlobIDs.append(id)
            lastBlobError = nil
            try? await SyncAPIClient.remoteBlobDelete(baseURL: baseURL, accessToken: token, id: id)
            let size = ByteCountFormatter.string(fromByteCount: Int64(plaintext.count), countStyle: .file)
            remoteSession?.appendExternalNote(String(localized: "Phone sent a file, saved to \(url.path) (\(size)). Use readFile on this path if the user asks about it (lookImage for images)."))
            sendInner(["t": "file-saved", "id": id, "name": manifest.name,
                       "path": url.path, "size": plaintext.count])
            Log.app.info("remote: file \(manifest.name, privacy: .public) → \(url.path, privacy: .public) (\(plaintext.count) bytes)")
        } catch let failure as RemoteBlobTransfer.Failure {
            await discardBlob(id: id, manifest: manifest, failure: failure)
        } catch SyncBlobError.notFound {
            receivedBlobIDs.append(id)
            lastBlobError = "not found: \(id)"
            sendInner(["t": "file-error", "id": id, "name": manifest.name,
                       "message": String(localized: "The file is no longer on the server (expired or already taken)")])
        } catch {
            lastBlobError = error.localizedDescription
            Self.remoteDebug("blob \(id) deferred: \(error.localizedDescription)")
        }
    }

    /// 这份 blob 这台 Mac 永远用不了（声称超限 / 解不开 / 校验不过）：
    /// 记进已处理、让服务器删掉、回执失败。
    private func discardBlob(id: String, manifest: RemoteBlobTransfer.Manifest,
                             failure: RemoteBlobTransfer.Failure) async {
        receivedBlobIDs.append(id)
        let reason: String
        switch failure {
        case .badKey: reason = String(localized: "The Mac has no session key")
        case .decryptFailed: reason = String(localized: "The file could not be decrypted — please resend it")
        case .empty: reason = String(localized: "The file is empty")
        case .tooLarge(let claimed):
            reason = String(localized: "The file is too large (\(ByteCountFormatter.string(fromByteCount: Int64(claimed), countStyle: .file)))")
        case .mismatch: reason = String(localized: "The file does not match its description — please resend it")
        }
        lastBlobError = "rejected \(id): \(reason)"
        do {
            let token = try await syncStore.remoteAuthToken()
            try? await SyncAPIClient.remoteBlobDelete(baseURL: baseURL, accessToken: token, id: id)
        } catch {
            // 令牌拿不到就留给下一轮补投：已处理集里有它，补投会直接删
        }
        sendInner(["t": "file-error", "id": id, "name": manifest.name, "message": reason])
        Log.app.error("remote: blob \(id, privacy: .public) rejected — \(reason, privacy: .public)")
    }

    /// 落盘：workspace/RemoteUploads/<时间戳>-<名>（readFile / lookImage 白名单内，
    /// Agent 无需额外授权即可读）。同一秒内同名文件不覆盖，追加序号。
    private func landBlob(_ data: Data, manifest: RemoteBlobTransfer.Manifest) throws -> URL {
        try FileManager.default.createDirectory(at: photoUploadDirectory,
                                                withIntermediateDirectories: true)
        let base = RemoteBlobTransfer.landingName(manifest, stamp: remoteUploadStamp)
        var url = photoUploadDirectory.appendingPathComponent(base)
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            let ext = (base as NSString).pathExtension
            let stem = (base as NSString).deletingPathExtension
            url = photoUploadDirectory.appendingPathComponent(ext.isEmpty ? "\(stem) \(n)" : "\(stem) \(n).\(ext)")
            n += 1
        }
        try data.write(to: url, options: .atomic)
        recentlyLandedFiles.insert(["id": manifest.sha256, "name": base,
                                    "path": url.path, "size": data.count], at: 0)
        recentlyLandedFiles = Array(recentlyLandedFiles.prefix(50))
        return url
    }

    /// 补投：帧只保留 24 小时、blob 留 7 天——离线超过一天的 Mac 靠服务器的列表把
    /// 漏掉的文件补回来。只认给桌面的（`to=desktop`）：自己上传给手机的产物不在其中。
    private func pollPendingBlobs() {
        guard isEnabled, case .signedIn = syncStore.authState, sessionKeyB64 != nil,
              Date().timeIntervalSince(lastBlobPollAt ?? .distantPast) >= Self.blobPollInterval else { return }
        lastBlobPollAt = Date()
        let deviceID = syncStore.deviceID
        let key = sessionKeyB64
        Task { @MainActor [weak self] in
            guard let self, let key else { return }
            do {
                let token = try await self.syncStore.remoteAuthToken()
                let list = try await SyncAPIClient.remoteBlobList(
                    baseURL: self.baseURL, accessToken: token, deviceID: deviceID, recipient: "desktop")
                for entry in list.blobs {
                    guard !self.blobActiveIDs.contains(entry.id),
                          !self.receivedBlobIDs.contains(entry.id) else { continue }
                    guard let manifest = RemoteBlobTransfer.manifest(
                        fromEncryptedMeta: entry.meta, sessionKeyB64: key) else {
                        // 清单都解不开：不是这把密钥加密的（旧配对留下的），这台 Mac 永远读不了——删掉
                        try? await SyncAPIClient.remoteBlobDelete(
                            baseURL: self.baseURL, accessToken: token, id: entry.id)
                        continue
                    }
                    if let failure = RemoteBlobTransfer.claimedSizeFailure(manifest) {
                        await self.discardBlob(id: entry.id, manifest: manifest, failure: failure)
                        continue
                    }
                    self.enqueueBlob(id: entry.id, manifest: manifest)
                }
            } catch SyncAPIError.unauthorized {
                // 令牌过期：链路循环会刷新，下一轮再补
                self.lastBlobError = "unauthorized"
            } catch {
                self.lastBlobError = error.localizedDescription
            }
        }
    }

    // MARK: - 产物内联预览（v0.8.93 件 1）

    /// 内联文本的帧预算：超过就走 blob——帧里还有信封与名字，8KB 直发留足余量。
    static let inlineTextBytes = 8 * 1024

    /// `artifactRead` 的回帧：小文本内联；图片 / PDF、大文本经 blob 送达。
    /// 此前一律内联——超过约 16KB 的图片 / PDF 撞上中转 32KB 单帧上限被静默拒收。
    func sendArtifactContent(path raw: String) async {
        let path = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty else {
            sendInner(["t": "artifactContent", "path": "", "ok": false, "error": "missing path"])
            return
        }
        var payload = AutomationServer.readArtifact(path: path)
        payload["t"] = "artifactContent"
        payload["path"] = path
        if payload["ok"] as? Bool == true, let mime = payload["mime"] as? String {
            let name = (path as NSString).lastPathComponent
            if let dataURI = payload["dataURI"] as? String,
               let data = Self.dataFromURI(dataURI) {
                payload.removeValue(forKey: "dataURI")
                if let uploaded = await uploadPreviewBlob(data: data, mime: mime, name: name) {
                    payload.merge(uploaded) { _, new in new }
                } else {
                    payload["ok"] = false
                    payload["error"] = "preview upload failed"
                }
            } else if let text = payload["content"] as? String,
                      text.utf8.count > Self.inlineTextBytes {
                payload.removeValue(forKey: "content")
                if let uploaded = await uploadPreviewBlob(
                    data: Data(text.utf8), mime: "text/plain", name: name) {
                    payload.merge(uploaded) { _, new in new }
                } else {
                    // 传不上去也别丢：退回上下文预算内的开头，手机上明确提示截断
                    payload["content"] = String(text.prefix(Self.inlineTextBytes / 4))
                    payload["truncated"] = true
                }
            }
        }
        sendInner(payload)
    }

    /// `data:<mime>;base64,<…>` → 原始字节。
    nonisolated static func dataFromURI(_ uri: String) -> Data? {
        guard let comma = uri.firstIndex(of: ",") else { return nil }
        return Data(base64Encoded: String(uri[uri.index(after: comma)...]))
    }

    /// 预览负载 → 端到端加密 → blob（给手机的）。返回要并进回帧的字段；
    /// 没配对 / 上传失败返回 nil（调用方按自己的语义回错）。
    private func uploadPreviewBlob(data: Data, mime: String, name: String) async -> [String: Any]? {
        guard let key = sessionKeyB64 else { return nil }
        let manifest = RemoteBlobTransfer.Manifest(name: name, mime: mime, size: data.count,
                                                   sha256: RemoteBlobTransfer.sha256Hex(data))
        guard let meta = RemoteBlobTransfer.encryptedManifest(manifest, sessionKeyB64: key),
              let ciphertext = try? RemoteBlobTransfer.seal(data, sessionKeyB64: key) else { return nil }
        do {
            let token = try await syncStore.remoteAuthToken()
            let uploaded = try await SyncAPIClient.remoteBlobUpload(
                baseURL: baseURL, accessToken: token, deviceID: syncStore.deviceID,
                recipient: "controller", meta: meta, ciphertext: ciphertext)
            return ["blob": uploaded.id, "mime": mime, "sizeBytes": data.count,
                    "sha256": manifest.sha256, "name": name]
        } catch {
            return nil
        }
    }

    // MARK: - 整份产物下发（v0.8.93）

    /// `artifactFile`：手机"保存到手机"——文件本体经 blob 送达。
    /// 目标与预览同一套校验（产物索引里的文件，或文件夹产物的直接子项；文件夹不行）。
    func sendArtifactFile(path raw: String) async {
        let path = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        func fail(_ message: String) {
            sendInner(["t": "artifactFile", "ok": false, "path": raw, "error": message])
        }
        guard !path.isEmpty else { return fail("missing path") }
        let indexed = ArtifactIndex.derive(from: JobStore.shared.allJobs).map(\.path)
        guard let kind = RemoteArtifactPreview.resolve(path: path, indexed: indexed) else {
            return fail("path is not in the artifact index")
        }
        guard kind != .folder else { return fail("folder has no single file") }
        let manager = FileManager.default
        guard let attrs = try? manager.attributesOfItem(atPath: path),
              let size = (attrs[.size] as? NSNumber)?.intValue else {
            return fail("file is missing on disk")
        }
        guard size <= RemoteBlobTransfer.maxOutgoingBytes else {
            return fail("file is too large (\(size) bytes)")
        }
        guard let data = manager.contents(atPath: path), !data.isEmpty else {
            return fail("file is unreadable")
        }
        let name = (path as NSString).lastPathComponent
        guard let uploaded = await uploadPreviewBlob(
            data: data, mime: RemoteArtifactPreview.mimeType(forPath: path), name: name) else {
            return fail("upload failed")
        }
        var payload: [String: Any] = ["t": "artifactFile", "ok": true, "path": path,
                                      "kind": kind.rawValue]
        payload.merge(uploaded) { _, new in new }
        sendInner(payload)
    }

    // MARK: - 产物预览（v0.8.92 件 4）

    /// 音视频片段 / 视频首帧经 blob 送达；文件夹清单与 Office 文本短，内联在回帧里。
    /// 目标必须是产物索引里的条目，或某个文件夹产物的直接子项（展开后逐个预览）。
    /// 分类与参数在 `RemoteArtifactPreview`（纯逻辑），IO 在 `RemoteArtifactPreviewBuilder`。
    func sendArtifactPreview(path raw: String) async {
        let path = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty else {
            sendInner(["t": "artifactPreview", "ok": false, "path": raw, "error": "missing path"])
            return
        }
        let indexed = ArtifactIndex.derive(from: JobStore.shared.allJobs).map(\.path)
        guard let kind = RemoteArtifactPreview.resolve(path: path, indexed: indexed) else {
            sendInner(["t": "artifactPreview", "ok": false, "path": path,
                       "error": "path is not in the artifact index"])
            return
        }
        var frame: [String: Any] = ["t": "artifactPreview", "ok": true, "path": path,
                                    "kind": kind.rawValue]
        let preview = RemoteArtifactPreview.previewKind(
            path: path, isDirectory: kind == .folder, ffmpegAvailable: FFmpegExporter.isAvailable)
        frame["preview"] = preview.rawValue
        switch preview {
        case .folder:
            guard let listed = RemoteArtifactPreviewBuilder.folderEntries(path: path) else {
                sendInner(["t": "artifactPreview", "ok": false, "path": path,
                           "error": "folder is missing on disk"])
                return
            }
            frame["entries"] = listed.entries.map { entry -> [String: Any] in
                var row: [String: Any] = ["path": entry.path, "name": entry.name, "kind": entry.kind]
                row["sizeBytes"] = entry.sizeBytes ?? NSNull()
                return row
            }
            frame["truncated"] = listed.truncated
            sendInner(frame)
        case .office:
            guard let text = await RemoteArtifactPreviewBuilder.officeText(path: path) else {
                sendInner(["t": "artifactPreview", "ok": false, "path": path,
                           "error": "could not extract text"])
                return
            }
            let clipped = RemoteArtifactPreview.clippedText(text)
            frame["content"] = clipped.text
            frame["truncated"] = clipped.truncated
            sendInner(frame)
        case .clip, .thumbnail:
            await sendMediaPreview(path: path, preview: preview, frame: frame)
        case .inline, .none:
            // 图片 / PDF / 文本沿用 artifactRead；没有预览时手机端自己提示
            sendInner(frame)
        }
    }

    /// 片段（转码不出来、或本机没有 ffmpeg 时退回视频首帧）→ 端到端加密 → 上传给
    /// 手机的 blob → 回帧带引用。blob 由手机取走后删除，没取走的 7 天过期。
    private func sendMediaPreview(path: String, preview: RemoteArtifactPreview.Kind,
                                  frame: [String: Any]) async {
        guard sessionKeyB64 != nil else {
            sendInner(["t": "artifactPreview", "ok": false, "path": path,
                       "error": "remote session key missing"])
            return
        }
        var payload = frame
        var data: Data?
        var mime = ""
        var name = ""
        if preview == .clip, let clip = await RemoteArtifactPreviewBuilder.makeClip(source: path) {
            data = clip.data
            mime = clip.mime
            name = clip.name
        } else {
            // 音频截不了帧；视频转码失败时退回首帧
            guard RemoteArtifactPreview.isVideo(path: path),
                  let jpeg = await RemoteArtifactPreviewBuilder.makeThumbnail(source: path) else {
                sendInner(["t": "artifactPreview", "ok": false, "path": path,
                           "error": "could not generate a preview"])
                return
            }
            data = jpeg
            mime = RemoteArtifactPreview.thumbnailMIME
            let stem = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
            name = "\(stem)-thumbnail.jpg"
            payload["preview"] = RemoteArtifactPreview.Kind.thumbnail.rawValue
        }
        // 清单里的名字只用于显示：不带路径
        name = (name as NSString).lastPathComponent
        guard let data else {
            sendInner(["t": "artifactPreview", "ok": false, "path": path,
                       "error": "could not generate a preview"])
            return
        }
        guard let uploaded = await uploadPreviewBlob(data: data, mime: mime, name: name) else {
            sendInner(["t": "artifactPreview", "ok": false, "path": path,
                       "error": "preview upload failed"])
            return
        }
        payload.merge(uploaded) { _, new in new }
        sendInner(payload)
    }

    /// 桥用：立刻补投一轮（不等 30 秒）。
    func pollPendingBlobsNow() {
        lastBlobPollAt = nil
        pollPendingBlobs()
    }

    var blobStatusForBridge: [String: Any] {
        [
            "queued": blobQueue.count,
            "busy": blobWorkerRunning,
            "received": receivedBlobIDs.count,
            "lastPollAt": lastBlobPollAt.map { ISO8601DateFormatter().string(from: $0) } ?? NSNull(),
            "lastError": lastBlobError ?? NSNull(),
            "landed": recentlyLandedFiles,
        ]
    }

    /// 在活跃会话里打开手机选中的对话（面板同步切换到该对话）。
    private func openRemoteConversation() {
        guard let remoteConversationID, let id = UUID(uuidString: remoteConversationID) else { return }
        remoteSession?.loadConversation(id)
    }

    /// 会话列表 = **用户的真实对话**（ConversationStore，有标题/会持久化），
    /// 不再是窗口会话——远程 App 就是本地 Agent 对话的镜像。
    ///
    /// v0.7.23 未读接力：每行带 `unread`（手机最后一次"看过"该会话之后新增的
    /// 助手回合数；首次配对把存量标记为已读，不制造一整屏红点）。"看过"的
    /// 两个输入：手机 select 该会话（回执上行）、或该会话正被快照推送（手机
    /// 正停在对话页）。
    private func sessionsFrame() -> String {
        guard let app = AppState.live else {
            return "{\"t\":\"sessions\",\"list\":[]}"
        }
        let busy = remoteSession?.isProcessing ?? false
        let epoch = remoteSeenEpoch
        let list = app.conversationStore.conversations
            .sorted { $0.updatedAt > $1.updatedAt }
            .prefix(50)
            .map { conversation -> [String: Any] in
                let id = conversation.id.uuidString
                let since = max(remoteSeenAt[id] ?? .distantPast, epoch)
                let unread = conversation.messages.filter {
                    $0.role == .assistant && $0.createdAt > since
                }.count
                return ["id": id,
                        "label": conversation.title,
                        "busy": busy && id == remoteConversationID,
                        "count": conversation.messages.count,
                        "date": conversation.updatedAt.timeIntervalSince1970,
                        "unread": min(unread, 99)]
            }
        let dict: [String: Any] = ["t": "sessions", "list": Array(list)]
        return (try? JSONSerialization.data(withJSONObject: dict)).flatMap { String(data: $0, encoding: .utf8) }
            ?? "{\"t\":\"sessions\",\"list\":[]}"
    }

    /// 桥/探针用：原样给出当前 sessions 帧字符串（同一构建函数）。
    func debugSessionsFrame() -> String {
        sessionsFrame()
    }

    // MARK: - 远程已读台账（v0.7.23 未读接力）

    private static let remoteSeenAtKey = "remote.seenAt"
    private static let remoteSeenEpochKey = "remote.seenEpoch"
    private static let remoteSeenPersistInterval: TimeInterval = 10
    private var lastRemoteSeenPersist = Date.distantPast

    /// 会话 → 手机最后一次"看过"的时刻。陈旧键随会话增长无害（按 id 稀疏读）。
    private lazy var remoteSeenAt: [String: Date] = {
        guard let data = AppPrefs.defaults.data(forKey: Self.remoteSeenAtKey),
              let decoded = try? JSONDecoder().decode([String: Date].self, from: data) else { return [:] }
        return decoded
    }()

    /// 首次用到 sessions 帧时的"配对基线"：在此之前的历史一律视为已读
    /// （否则新配对的第一屏整个是未读）。惰性初始化并持久化。
    private var remoteSeenEpoch: Date {
        if let stored = AppPrefs.defaults.object(forKey: Self.remoteSeenEpochKey) as? Date {
            return stored
        }
        let now = Date()
        AppPrefs.defaults.set(now, forKey: Self.remoteSeenEpochKey)
        return now
    }

    /// 手机"看过"某会话（select 回执 / 正在被快照推送）。写内存即时、
    /// 落盘节流（快照秒级刷新别把 UserDefaults 写穿）。
    func markRemoteSeen(_ conversationID: String?) {
        guard let conversationID, !conversationID.isEmpty else { return }
        remoteSeenAt[conversationID] = Date()
        let now = Date()
        guard now.timeIntervalSince(lastRemoteSeenPersist) >= Self.remoteSeenPersistInterval else { return }
        lastRemoteSeenPersist = now
        AppPrefs.defaults.set(try? JSONEncoder().encode(remoteSeenAt),
                                  forKey: Self.remoteSeenAtKey)
    }

    // MARK: - E2E 会话密钥（Keychain 持久；二维码携带）

    private var cachedSessionKey: String?

    private var sessionKeyB64: String? {
        if let cachedSessionKey { return cachedSessionKey }
        let key = keychainRead(sessionKeyAccount)
        cachedSessionKey = key
        return key
    }

    private func currentOrCreateSessionKey() throws -> String {
        if let existing = sessionKeyB64 { return existing }
        let key = Self.randomKeyB64()
        keychainWrite(key, account: sessionKeyAccount)
        cachedSessionKey = key
        return key
    }

    nonisolated static func randomKeyB64() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        if status != errSecSuccess {
            // 退化路径：系统 CSPRNG 失败极罕见；用 CryptoKit 随机
            let key = SymmetricKey(size: .bits256)
            return Data(key.withUnsafeBytes { Data($0) }).base64EncodedString()
        }
        return Data(bytes).base64EncodedString()
    }

    /// AES-256-GCM。密钥 = 会话密钥原文 32 字节；随机 nonce；combined → base64。
    nonisolated static func encrypt(dict: [String: Any], sessionKeyB64: String?) -> String? {
        guard let json = try? JSONSerialization.data(withJSONObject: dict) else { return nil }
        return encrypt(data: json, sessionKeyB64: sessionKeyB64)
    }

    nonisolated static func encrypt(data: Data, sessionKeyB64: String?) -> String? {
        guard let sessionKeyB64,
              let keyData = Data(base64Encoded: sessionKeyB64),
              keyData.count == 32 else { return nil }
        let key = SymmetricKey(data: keyData)
        guard let sealed = try? AES.GCM.seal(data, using: key).combined else { return nil }
        return sealed.base64EncodedString()
    }

    nonisolated static func decrypt(payloadB64: String, sessionKeyB64: String?) -> String? {
        guard let sessionKeyB64,
              let keyData = Data(base64Encoded: sessionKeyB64), keyData.count == 32,
              let combined = Data(base64Encoded: payloadB64) else { return nil }
        let key = SymmetricKey(data: keyData)
        guard let box = try? AES.GCM.SealedBox(combined: combined),
              let plain = try? AES.GCM.open(box, using: key) else { return nil }
        return String(data: plain, encoding: .utf8)
    }

    // MARK: - QR

    nonisolated static func makeQR(from text: String) -> NSImage? {
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(Data(text.utf8), forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        let context = CIContext()
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return NSImage(cgImage: cgImage, size: NSSize(width: 220, height: 220))
    }

    // MARK: - Keychain（范式同 SyncStore；非交互读）

    // Keychain 原语收口到共享 KeychainService（service 名此前硬编码在此）。
    private func keychainRead(_ account: String) -> String? {
        KeychainService.readString(account: account, interactive: false)
    }

    private func keychainWrite(_ value: String, account: String) {
        KeychainService.write(value, account: account)
    }
}

/// 业务帧（E2E 内层）。t = snapshot/prompt/cancel/sync/error。
nonisolated struct RemoteInnerFrame: Codable {
    var t: String
    var text: String?
    var message: String?
    var body: String?
    var session: String?
    /// 记忆条目 id（"fact:<uuid>" / "summary:<uuid>"，deleteMemory 用）；
    /// 亦作 approve / answer / removeQueued 的目标 id（approval / question / queued 行 id）
    var id: String?
    /// 批量子项 id（v0.8.80 批 4：batchAction 的 skip/retry 用）
    var itemID: String?
    /// 目标窗口标识（v0.8.80 批 4：标签移动用）
    var window: String?
    /// 审批决定（approve 用）：allowOnce | alwaysAllow | deny
    var decision: String?
    /// 快捷动作 key（quickAction 用，见 AgentQuickAction.wire）
    var action: String?
    /// 布尔开关负载（setFullAccess 用）
    var flag: Bool?
    /// 手机结构化审批能力（clientCapabilities，v0.9.12）
    var structuredApproval: Bool?
    /// 模型 id（setModel 用）
    var model: String?
    /// 服务档案 id（setModel 用，切换服务；nil = 只改当前档案的模型）
    var profile: String?
    /// 定时任务面（v0.8.11）：minutes / hour / minute（createTask 用）
    var minutes: Int?
    var hour: Int?
    var minute: Int?
    /// 任务名（tasks 域：toggle/remove/fire 用 id；create 用 text）
    var taskID: String?
    /// 电子书续读章节（bookOpen 用，v0.8.38）
    var chapter: Int?
    /// 手机发图分片（v0.8.69 批 1）：分片序号/总数/base64 载荷/文件名
    var idx: Int?
    var total: Int?
    var data: String?
    var name: String?
    /// 文件中转帧（v0.8.92 件 3，`t = "file"`）：id = 服务器上的 blob id，
    /// name / mime / size / sha256 = 清单（内容去服务器取）。见 RemoteBlobTransfer
    var mime: String?
    var size: Int?
    var sha256: String?
}

// MARK: - 记忆帧（手机拉取 Agent 记忆：画像 / 事实 / 摘要）

nonisolated struct RemoteMemoryFact: Codable {
    var id: String
    var content: String
    var category: String
    var pinned: Bool
    var scope: String
}

nonisolated struct RemoteMemorySummary: Codable {
    var id: String
    var summary: String
}

/// `t = "memory"`。摘要截 160 字符、事实截 120——列表可读即可，全文在桌面端。
nonisolated struct RemoteMemoryFrame: Codable {
    var t: String
    var profileName: String
    var profileLanguage: String
    var profileStyle: String
    var profileCustom: String
    var facts: [RemoteMemoryFact]
    var summaries: [RemoteMemorySummary]
}
