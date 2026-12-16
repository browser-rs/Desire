import Speech
import AppKit
import Foundation
import SwiftUI
import Network
import PDFKit
import os
import ScreenCaptureKit
import WebKit

/// Localhost-only automation bridge for external test drivers (curl).
///
/// Gated behind the `--automation` launch argument — never enabled by
/// default. Binds 127.0.0.1:8799 only; every handler runs on the main
/// actor against the ACTIVE window's TabManager
/// (TabSessionCoordinator.shared).
///
/// Self-describing: `GET /` returns the full endpoint catalog (with params
/// and examples) plus the SSE event list — machines learn the driver there.
///
/// Auth (optional): launch with `--automation-token <token>`; every request
/// must then carry `Authorization: Bearer <token>`. Default stays open on
/// localhost.
///
/// Endpoints (JSON in / JSON out):
///   GET  /state              → {tabs:[{index,title,url,incognito}], selected, agentBusy}
///   POST /navigate           {"url":"https://…","index":0?}   → {ok}
///   POST /back               {"index":0?}                     → {ok}
///   POST /forward            {"index":0?}                     → {ok}
///   POST /reload             {"index":0?}                     → {ok}
///   POST /new-tab            {"url":"…"?,"incognito":false?}  → {index}
///   POST /close-tab          {"index":0?}                     → {ok}
///   POST /switch-tab         {"index":0}                      → {ok}
///   GET  /page/text?index=0  → {text} (visible text, ≤20k chars)
///   GET  /page/url?index=0   → {url,title}
///   GET  /page/timing?index=0 → {ttfb,domContentLoaded,load,transferBytes,protocol}
///   GET  /screenshot         → {path} PNG of the selected tab (≤1280w)
///   GET  /history?count=10   → {entries:[{title,url}]}
///   POST /devtools/eval      {"js":"…"}     → console REPL (executes + logs)
///   POST /devtools/inspect   {"selector":"…"} → fill the Element tab
///   GET  /devtools           → console/network/element counters + last rows
///   GET  /devtools/application → cookies + localStorage/sessionStorage of the tab
///   POST /devtools/edit      {"selector":"…","style":{…},"attributes":{…}}
///   POST /devtools/application/delete {"kind":"cookie|localStorage|sessionStorage","key":"…"}
///   POST /devtools/application/set    {"kind":"localStorage|sessionStorage|extension",
///                                       "key":"…","value":"…","ext":uuid?}
///   GET  /rules              → ad-rule sources (builtin/local/remote) + dir
///   POST /rules/refresh      → re-read local overrides + fetch remote bundle
///   GET  /diag/geometry?index=0 → web view frame/superview/subview tree +
///                              every window's frame, style mask & screen
///   GET  /bookmarks          → {entries:[{title,url}]}
///   GET  /downloads          → {downloads:[{id,file,state,paused,bytes,total,private}]}
///   POST /downloads/pause    {"id"?:uuid}  (first in-progress if omitted) → {ok,id}
///   POST /downloads/resume   {"id"?:uuid}  (first paused if omitted)      → {ok,id}
///   GET  /beforeunload?index=0 → {pending,message?}   (form-protection prompt)
///   POST /beforeunload/resolve {"leave":true,"index":0?} → {ok}
///   GET  /shortcuts         → {shortcuts:[{id,key,modifierFlags,customized}],menu}
///   POST /shortcuts/update  {"id":"newTab","key":"k","modifierFlags":cmd} →
///                             {ok} | {error:"conflict",conflicts:[ids]}
///                             (menu picks it up on next launch)
///   POST /execute            {"js":"…","index":0?} → {result} (page JS, for
///                              synthetic-event tests like middle click)
///   POST /panel              {"name":"downloads","show":true?} → {ok,visible}
///                              (show omitted → toggle)
///   GET  /panel/snapshot?name=downloads → {path} PNG rendered in-process
///                              (works even when the display is shielded)
///   GET  /agent/messages     → {messages:[{role,content…}],busy}
///   POST /agent/send         {"text":"…"}                     → {ok}
///   GET  /agent/tasks        → {tasks:[{name,prompt,enabled,recurrence,lastResult}]}
///   POST /agent/tasks/create {"name","prompt",minutes | hour+minute} → {ok}
///   POST /agent/tasks/remove {"name"} → {ok}
///   POST /agent/tasks/fire   {"name"} — deliver immediately (E2E) → {ok}
///   POST /approvals/simulate — arm a REAL pending approval (no model turn;
///                              resolve via /approvals/resolve) → {ok}
@MainActor
final class AutomationServer {
    static let shared = AutomationServer()

    private var listener: NWListener?
    nonisolated static let port: UInt16 = 8799
    /// "127.0.0.1:8799" 文案与判定统一从这里取（ARCH-7：字面量曾散布 4 处）。
    /// nonisolated：非隔离上下文（索引构建/Extract 判定）也要取。
    nonisolated static let hostPort = "127.0.0.1:\(port)"
    nonisolated static let baseURL = "http://\(hostPort)"

    private init() {}

    /// Call once at app startup — no-op unless `--automation` was passed.
    func startIfRequested() {
        guard CommandLine.arguments.contains("--automation"), listener == nil else { return }
        start()
    }

    func start() {
        let params = NWParameters.tcp
        // Fast relaunches (pkill → open) hit TIME_WAIT on the port;
        // without reuse the listener silently fails and the bridge dies.
        params.allowLocalEndpointReuse = true
        params.requiredLocalEndpoint = NWEndpoint.hostPort(
            host: "127.0.0.1",
            port: NWEndpoint.Port(rawValue: Self.port)!
        )
        guard let listener = try? NWListener(using: params) else {
            Log.agent.error("automation server: port \(Self.port) unavailable")
            return
        }
        self.listener = listener
        // 前台借用的"还给谁"要从一开始就记（v0.8.92 件 7）：只在自动化模式下装。
        FocusLoan.startObserving()
        listener.newConnectionHandler = { [weak self] connection in
            Task { @MainActor [weak self] in
                self?.handle(connection)
            }
        }
        // 专用串行队列，**不再挂 .main**：主 actor 被打瘫（ObjC 异常穿 async 帧
        // 的僵尸态发生过两次）时，桥必须还能收发——回调各自 Task { @MainActor }
        // 跳回主 actor，Network.framework 本身线程安全（CONC-1）。
        listener.start(queue: Self.bridgeQueue)
        Log.agent.info("automation server ready on 127.0.0.1:\(Self.port)")
    }

    // MARK: - Connection handling

    /// When the app was launched with `--automation-token <token>`, every
    /// request (including /events) must carry `Authorization: Bearer <token>`.
    /// Default: no token → localhost open, behavior unchanged.
    private static let requiredToken: String? = {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--automation-token"), i + 1 < args.count {
            return args[i + 1]
        }
        if let i = args.firstIndex(where: { $0.hasPrefix("--automation-token=") }) {
            return String(args[i].dropFirst("--automation-token=".count))
        }
        return nil
    }()

    static func isAuthorized(_ request: String) -> Bool {
        guard let requiredToken else { return true }
        guard let header = request
            .split(separator: "\r\n", omittingEmptySubsequences: false)
            .first(where: { $0.lowercased().hasPrefix("authorization:") }) else {
            return false
        }
        let value = header.split(separator: ":", maxSplits: 1).last
            .map { String($0).trimmingCharacters(in: .whitespaces) }
        return BearerAuthentication.matches(header: value, token: requiredToken)
    }

    /// 请求头取值（大小写不敏感；唯一命中）。
    static func header(_ request: String, _ name: String) -> String? {
        request
            .split(separator: "\r\n", omittingEmptySubsequences: false)
            .first { $0.lowercased().hasPrefix("\(name.lowercased()):") }?
            .split(separator: ":", maxSplits: 1).last?
            .trimmingCharacters(in: .whitespaces)
    }

    /// DNS-rebinding / 浏览器跨站防御（0.7.4 安全轮）。两条硬闸：
    /// ① **Host 必须是本机**（127.0.0.1 / localhost，端口可带）——攻击者把
    ///    自家域名 A 记录改指 127.0.0.1 后，浏览器视其为同源，页面不仅能
    ///    打到桥、还能**读到响应**（GET /page/text 之类变成任意内幕读取）。
    /// ② **带 Origin 头的请求必须源自本机**——浏览器对跨站 fetch/表单 POST
    ///    总会带 Origin（no-cors 也带，副作用照样发生：恶意页面能给
    ///    /agent/send 发指令）；curl / CI / MCP 客户端不带 Origin，不受影响。
    ///    `null`（file:// 源）同样拒绝——桥没有来自本地文件的合法调用方。
    static func passesOriginGuard(_ request: String) -> Bool {
        // Host 头无 scheme；Origin 头是 scheme://host[:port]——先剥 scheme 再取 host。
        func localHost(_ value: String, stripScheme: Bool) -> Bool {
            var v = value
            if stripScheme, let range = v.range(of: "://") { v = String(v[range.upperBound...]) }
            let host = v.split(separator: ":").first.map(String.init)?.lowercased() ?? v.lowercased()
            return host == "127.0.0.1" || host == "localhost"
        }
        // 请求行不带 Host 的客户端（极老式 HTTP/1.0 工具）按本机对待——
        // HTTP/1.1 浏览器必带 Host，rebinding 防线不受影响。
        if let host = header(request, "Host"), !localHost(host, stripScheme: false) {
            Log.agent.fault("automation bridge rejected: non-local Host '\(host, privacy: .public)'")
            return false
        }
        if let origin = header(request, "Origin"),
           origin == "null" || !localHost(origin, stripScheme: true) {
            Log.agent.fault("automation bridge rejected: non-local Origin '\(origin, privacy: .public)'")
            return false
        }
        return true
    }

    /// 请求是否已收完整：头齐全 + body 字节数 ≥ Content-Length。
    /// **必须按字节找头尾**——`String(data:)` 会在多字节字符被分段处直接失败，
    /// 反过来把"不完整"误判成"不该等"。
    private nonisolated static func requestIsComplete(_ data: Data) -> Bool {
        let bytes = [UInt8](data)
        let separator = Array("\r\n\r\n".utf8)
        guard bytes.count >= separator.count else { return false }
        var headEnd: Int?
        for i in 0...(bytes.count - separator.count) {
            if bytes[i] == separator[0], Array(bytes[i..<(i + separator.count)]) == separator {
                headEnd = i
                break
            }
        }
        guard let headEnd else { return false }
        var contentLength = 0
        let head = String(decoding: data.prefix(headEnd), as: UTF8.self)
        for line in head.components(separatedBy: "\r\n") {
            let parts = line.split(separator: ":", maxSplits: 1)
            guard parts.count == 2 else { continue }
            if parts[0].trimmingCharacters(in: .whitespaces).lowercased() == "content-length",
               let n = Int(parts[1].trimmingCharacters(in: .whitespaces)) {
                contentLength = n
            }
        }
        return bytes.count - (headEnd + separator.count) >= contentLength
    }

    /// 桥的网络事件队列（串行）。见 start() 里的注释：绝不挂 .main。
    private nonisolated static let bridgeQueue = DispatchQueue(label: "me.siwi.Desire.automation-bridge")

    func handle(_ connection: NWConnection) {
        connection.start(queue: Self.bridgeQueue)
        receiveRequest(connection, accumulated: Data())
    }

    /// **一次 `receive()` 不保证收完整请求**——TCP 想什么时候分段就什么时候分段
    /// （CI 虚机的网络栈上尤其常见）。曾经单个 receive 直接进 `route`：请求被
    /// 截断在头部的那些回合，`body` 解析成空字典，`/agent/send` 之类全数报
    /// "missing text"，而且完全随机、本地几乎复现不出来（2026-09-24，eval 在
    /// CI 上 E2/E3 稳定失败才现形）。现在按 Content-Length 攒齐再路由。
    private nonisolated func receiveRequest(_ connection: NWConnection, accumulated: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            guard let self, error == nil, let data else {
                connection.cancel()
                return
            }
            let buffer = accumulated + data
            guard Self.requestIsComplete(buffer) else {
                if isComplete {
                    // 对端已关连接但请求仍不完整——没有可路由的东西了。
                    connection.cancel()
                    return
                }
                self.receiveRequest(connection, accumulated: buffer)
                return
            }
            guard let request = String(data: buffer, encoding: .utf8) else {
                connection.cancel()
                return
            }
            Task { @MainActor in
                guard Self.passesOriginGuard(request) else {
                    let body = Self.error("forbidden — bridge only accepts local Host/Origin (DNS-rebinding & cross-site guard)")
                    let head = "HTTP/1.1 403 Forbidden\r\nContent-Type: application/json; charset=utf-8\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
                    connection.send(content: head.data(using: .utf8)! + body.data(using: .utf8)!, completion: .contentProcessed { _ in
                        connection.cancel()
                    })
                    return
                }
                guard Self.isAuthorized(request) else {
                    let body = Self.error("unauthorized — missing or wrong bearer token")
                    let head = "HTTP/1.1 401 Unauthorized\r\nContent-Type: application/json; charset=utf-8\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
                    connection.send(content: head.data(using: .utf8)! + body.data(using: .utf8)!, completion: .contentProcessed { _ in
                        connection.cancel()
                    })
                    return
                }
                // X-Desire-Window: the caller (e.g. the MCP server with a
                // window-bound session) targets a specific window — switch
                // the active TabManager for this request, restore after.
                let windowHeader = request
                    .split(separator: "\r\n", omittingEmptySubsequences: false)
                    .first { $0.lowercased().hasPrefix("x-desire-window:") }
                    .map { $0.split(separator: ":", maxSplits: 1).last?.trimmingCharacters(in: .whitespaces) ?? "" }
                    .flatMap { UUID(uuidString: String($0)) }
                if let windowHeader,
                   let target = TabSessionCoordinator.shared.manager(forSession: windowHeader),
                   let previous = TabSessionCoordinator.shared.activeTabManager {
                    TabSessionCoordinator.shared.setActive(target)
                    defer { TabSessionCoordinator.shared.setActive(previous) }
                    let response = await self.route(request)
                    let body = response.data(using: .utf8) ?? Data()
                    let head = "HTTP/1.1 200 OK\r\nContent-Type: application/json; charset=utf-8\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
                    connection.send(content: head.data(using: .utf8)! + body, completion: .contentProcessed { _ in
                        connection.cancel()
                    })
                    return
                }
                // SSE stream: long-lived, not routed through the one-shot
                // request/response path.
                if request.hasPrefix("GET /events") {
                    self.startEventStream(connection)
                    return
                }
                let response = await self.route(request)
                let body = response.data(using: .utf8) ?? Data()
                let head = "HTTP/1.1 200 OK\r\nContent-Type: application/json; charset=utf-8\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
                connection.send(content: head.data(using: .utf8)! + body, completion: .contentProcessed { _ in
                    connection.cancel()
                })
            }
        }
    }

    // MARK: - Event stream (SSE)

    private var eventStreamConnections: [UUID: NWConnection] = [:]
    private var eventStreamHeartbeats: [UUID: Task<Void, Never>] = [:]

    /// Continues draining an SSE connection (called on the main actor).
    func drainEvents(_ connection: NWConnection, id: UUID) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16 * 1024) { _, _, _, error in
            Task { @MainActor in
                if error == nil {
                    self.drainEvents(connection, id: id)
                } else {
                    BridgeEventBus.shared.unsubscribe(id)
                    self.eventStreamConnections.removeValue(forKey: id)
                    self.eventStreamHeartbeats.removeValue(forKey: id)?.cancel()
                    connection.cancel()
                }
            }
        }
    }

    /// `GET /events` — upgrade the connection to an SSE stream fed by
    /// BridgeEventBus. Kept open until the client goes away; every inbound
    /// byte from the client is drained so we notice disconnects.
    func startEventStream(_ connection: NWConnection) {
        let head = "HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\nCache-Control: no-cache\r\nConnection: keep-alive\r\n\r\n"
        connection.send(content: head.data(using: .utf8)!, completion: .contentProcessed { _ in })
        let id = BridgeEventBus.shared.subscribe { [weak connection] frame in
            connection?.send(content: frame.data(using: .utf8)!, completion: .contentProcessed { error in
                if let error {
                    Log.agent.error("bridge events: SSE send failed: \(error.localizedDescription, privacy: .public)")
                }
            })
        }
        eventStreamConnections[id] = connection

        // 15 s keep-alive comment: dead sockets surface as send errors and
        // get cleaned up instead of lingering in the sinks dict.
        let heartbeat = Task { [weak connection] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(15))
                guard !Task.isCancelled else { break }
                connection?.send(content: Data(": keep-alive\n\n".utf8), completion: .contentProcessed { error in
                    if error != nil { connection?.cancel() }
                })
            }
        }
        eventStreamHeartbeats[id] = heartbeat

        func drain() {
            connection.receive(minimumIncompleteLength: 1, maximumLength: 16 * 1024) { _, _, _, error in
                Task { @MainActor in
                    if error == nil {
                        self.drainEvents(connection, id: id) // keep-alives land here; events keep flowing
                    } else {
                        BridgeEventBus.shared.unsubscribe(id)
                        self.eventStreamConnections.removeValue(forKey: id)
                        self.eventStreamHeartbeats.removeValue(forKey: id)?.cancel()
                        connection.cancel()
                    }
                }
            }
        }
        drain()
        Log.agent.info("bridge events: stream opened (\(self.eventStreamConnections.count, privacy: .public) live)")
    }

    // MARK: - Self description

    /// Self-describing endpoint catalog served at `GET /`. Lets any AI or
    /// script learn the driver without external docs. KEEP IN SYNC with the
    /// switch below — new endpoints get an entry here.
    private static let endpointCatalog: [[String: Any]] = { () -> [[String: Any]] in
        var eps: [[String: Any]] = []
        func ep(_ method: String, _ path: String, _ description: String, params: [String] = [], example: String) {
            eps.append(["method": method, "path": path, "description": description,
                        "params": params,
                        "example": "curl -s \(method == "GET" ? "" : "-X \(method) ")\(baseURL)\(path) → \(example)"])
        }
        // Browsing
        ep("GET", "/diag/startup", "Launch diagnostics: window/managers, abnormal-exit flag, first-window ms, self-heal attempts", example: "…/diag/startup")
        ep("POST", "/diag/simulate-stall", "DEBUG-only: block the main thread for N seconds to exercise the health watchdog", params: ["seconds?:number"], example: "-d '{}'")
        ep("GET", "/settings/clear-on-quit", "Clear-on-quit scopes (v0.9.22 ①-2): cookies/cache/localStorage/indexedDB/sessionStorage + pending marker", example: "…/settings/clear-on-quit")
        ep("POST", "/settings/clear-on-quit", "Set clear-on-quit scopes (empty disables); applied at quit and on the next launch if quitting was interrupted", params: ["scopes?:array"], example: #"-d '{"scopes":["cookies","cache"]}'"#)
        ep("GET", "/startup/pending-clear", "Whether a clear-on-quit marker is waiting for the next launch (v0.9.22 ①-2)", example: "…/startup/pending-clear")
        ep("GET", "/startup/recovery", "Crash-recovery prompt state (v0.9.22 ①-1): launchedAfterCrash / visible / tabCount / disabled", example: "…/startup/recovery")
        ep("POST", "/startup/recovery", "Resolve the crash-recovery prompt: freshStart | dismiss | disable", params: ["action:string"], example: #"-d '{"action":"dismiss"}'"#)
        ep("GET", "/state", "All tabs (index/title/url/incognito/selected/suspended/domNodes) + selected + window flags + startup (isolation gates) + agentWorkspace + downloads", example: #"{"tabs":[…],"selected":0}"#)
        ep("POST", "/navigate", "Navigate a tab", params: ["url:string (required)", "index?:int"], example: #"-d '{"url":"https://example.com"}'"#)
        ep("POST", "/video-speed", "Set video playback rate for the selected tab (persisted per page via video-speed.js)", params: ["rate:number (0.25-3)", "window?:uuid"], example: #"-d '{"rate":1.5}'"#)
        ep("POST", "/back", "Go back", params: ["index?:int"], example: "-d '{}'")
        ep("POST", "/forward", "Go forward", params: ["index?:int"], example: "-d '{}'")
        ep("POST", "/reload", "Reload", params: ["index?:int"], example: "-d '{}'")
        ep("POST", "/new-tab", "Open a tab (optionally incognito / in a named container)", params: ["url?:string", "incognito?:bool", "container?:string"], example: #"-d '{"url":"https://example.com","incognito":true}'"#)
        ep("POST", "/close-tab", "Close tab (last tab closes its window)", params: ["index?:int"], example: "-d '{\"index\":1}'")
        ep("POST", "/switch-tab", "Select tab", params: ["index:int"], example: "-d '{\"index\":0}'")
        ep("GET", "/page/text", "Visible page text (≤20k chars)", params: ["index?:int"], example: "…/page/text?index=0")
        ep("GET", "/page/url", "url/title/isLoading/zoom/error", params: ["index?:int"], example: "…/page/url")
        ep("GET", "/page/timing", "Navigation timing (ttfb/load/protocol)", params: ["index?:int"], example: "…/page/timing")
        ep("GET", "/find", "Find in page: matchFound + count + first-match snippet", params: ["q:string", "index?:int", "caseSensitive?:0|1"], example: "…/find?q=hello")
        ep("GET", "/suggest", "Address-bar suggestions (local rows)", params: ["q:string"], example: "…/suggest?q=git")
        ep("GET", "/conversations/search", "Search saved agent conversations (same code path as the searchConversations tool)", params: ["q:string", "limit?:int", "mode?:literal|semantic"], example: "…/conversations/search?q=github")
        ep("POST", "/agent/pin", "Pin or unpin a conversation (pinned ones sort first in the history list; v0.8.96)", params: ["id:uuid", "pinned?:bool (default true)"], example: #"-d '{"id":"<uuid>","pinned":true}'"#)
        ep("POST", "/conversations/delete", "Delete conversations (cleanup after tests, batch)", params: ["ids:[uuid]", "id?:uuid"], example: #"-d '{"ids":["…"]}'"#)
        ep("GET", "/conversations/trash", "Conversations in the recycle bin (deletedAt, title, message count) — 30-day retention", example: "…/conversations/trash")
        ep("POST", "/conversations/trash", "Move conversations to the recycle bin (soft delete; live file and archive kept)", params: ["ids:[uuid]", "id?:uuid"], example: #"-d '{"ids":["…"]}'"#)
        ep("POST", "/conversations/restore", "Restore conversations from the recycle bin", params: ["ids:[uuid]", "id?:uuid"], example: #"-d '{"ids":["…"]}'"#)
        ep("POST", "/conversations/purge", "Permanently delete recycle-bin conversations (same as /conversations/delete)", params: ["ids:[uuid]", "id?:uuid"], example: #"-d '{"ids":["…"]}'"#)
        ep("GET", "/agent/trace", "Conversation trace as JSONL — one line per turn (goal, steps with per-tool ms, answer, critique, verification, feedback)", params: ["conversation?:uuid (default: live)", "limit?:int"], example: "…/agent/trace?limit=3")
        ep("GET", "/agent/undo", "Agent write-undo groups (bookmark/reading-list changes by recent turns)", example: "…/agent/undo")
        ep("POST", "/agent/undo/revert", "Revert one write-undo group (restores snapshots, removes adds)", params: ["id:uuid"], example: #"-d '{"id":"…"}'"#)
        ep("GET", "/agent/stats", "Token usage statistics derived from saved conversations (same code as the panel's Usage page)", params: ["days?:int (include the daily series)"], example: "…/agent/stats?days=30")
        ep("POST", "/execute", "Run JS in the page, return result", params: ["js:string", "index?:int", "world?:string(main|extension)"], example: #"-d '{"js":"document.title"}'"#)
        ep("GET", "/screenshot", "PNG of a tab (default selected). inline=1 → base64 in response; otherwise writes a PNG file and returns its path (hermetic instances keep it under <dataDir>/Automation/)", params: ["index?:int", "inline?:bool"], example: "…/screenshot?index=0&inline=1")
        ep("POST", "/screenshot/fullpage", "Whole scrollable page. Default = PDF (path returned; home directory, or <dataDir>/Automation/ for hermetic instances); format=png → PNG long image(s), split/1x when too tall (v0.8.91)", params: ["index?:int", "format?:pdf|png", "dir?:string", "base?:string", "scale?:number"], example: #"-d '{"format":"png","dir":"/tmp"}'"#)
        ep("GET", "/capture/status", "Screen Recording permission + active screenshot overlay windows (v0.8.91)", example: "")
        ep("GET", "/capture/windows", "Windows available to the window picker (front to back; overlay panels excluded)", example: "")
        ep("POST", "/capture/pick", "Which window the picker would select at a global screen point", params: ["x:number", "y:number"], example: #"-d '{"x":400,"y":400}'"#)
        ep("POST", "/screenshot/window", "Capture one window without shadows (v0.8.91). Pick by title substring / bundle, or by point", params: ["title?:string", "bundle?:string", "x?:number", "y?:number", "dir?:string", "base?:string"], example: #"-d '{"title":"Safari","dir":"/tmp"}'"#)
        ep("GET", "/media/audio", "Tabs that are playing audio (most recently used first) + the media-key target (v0.8.91)", example: "…/media/audio")
        ep("POST", "/media/pause", "Pause playing media in one tab (index; default = media-key target) or in every audible tab (all:true)", params: ["index?:int", "all?:bool"], example: #"-d '{"all":true}'"#)
        ep("POST", "/media/key", "Feed a play/pause media key through the same router the real key uses → handled", example: "-d '{}'")
        ep("POST", "/contextmenu/dryrun", "E2E: record right-click targets without popping the (modal) menu; on:true/false — v0.8.91", params: ["on:bool"], example: #"-d '{"on":true}'"#)
        ep("GET", "/contextmenu/last", "Right-click targets recorded by dry-run (newest last), each with the entries it would get", example: "…/contextmenu/last")
        ep("GET", "/contextmenu/entries", "Right-click menu entries for a target (same model as the real menu; v0.8.91)", params: ["imageUrl?:string", "linkUrl?:string", "selection?:string"], example: "…/contextmenu/entries?linkUrl=https%3A%2F%2Fexample.com")
        ep("GET", "/agentball/capabilities", "Floating ball capability catalog (v0.8.91 item 11): count = BallCapability.allCases.count; per item id / name / icon / cluster", example: "…/agentball/capabilities")
        ep("GET", "/agentball", "Floating ball state: visible / enabled / expanded / showsAll / slots (the user's order) / actionToast", example: "…/agentball")
        ep("POST", "/agentball", "Drive the floating ball (its gestures are not AX actions): expand, toggle, open the full hub or trigger one capability by id", params: ["expanded?:bool", "enabled?:bool", "showsAll?:bool", "perform?:string (capability id — same path as tapping it in the hub)", "pendingDrop?:string", "cancelDrop?:bool"], example: #"-d '{"perform":"pinClipboard"}'"#)
        ep("GET", "/pins", "Images pinned on screen: count + per pin scale/opacity/rotation/frame/windowNumber/onscreen (v0.8.91)", example: "…/pins")
        ep("POST", "/pins", "Pinned images: create (path, else clipboard) / update / close / closeAll", params: ["action:create|update|close|closeAll|handoff (destination, same path as the pin menu)", "id?:uuid", "path?:string", "cx?/cy?:number (create center)", "scale?:number", "ax?/ay?:number (zoom anchor)", "opacity?:number", "rotation?:number (relative degrees)", "frame?:{x,y,w,h}", "collapsed?:bool"], example: #"-d '{"action":"create","path":"/tmp/a.png"}'"#)
        ep("POST", "/pins/ocr", "Recognize the text in a pinned image (Vision, on-device)", params: ["id:uuid"], example: #"-d '{"id":"<uuid>"}'"#)
        ep("POST", "/pins/color", "Color under a global screen point inside a pin (RRGGBB)", params: ["id:uuid", "x:number", "y:number"], example: #"-d '{"id":"<uuid>","x":400,"y":300}'"#)
        ep("GET", "/gif/status", "GIF recording state (recording/frames/elapsed/maxDuration) — v0.8.91", example: "…/gif/status")
        ep("POST", "/gif/start", "Start a GIF recording of a window (title/bundle or x,y) or an area (region {x,y,w,h}); needs Screen Recording permission", params: ["title?:string", "bundle?:string", "x?/y?:number", "region?:{x,y,w,h}", "fps?:10|15|20", "dir?:string"], example: #"-d '{"title":"Safari","fps":10}'"#)
        ep("POST", "/gif/stop", "Stop and encode → path/frames/width/height/bytes", example: "-d '{}'")
        ep("POST", "/gif/cancel", "Discard the recording (frames and partial file removed)", example: "-d '{}'")
        ep("POST", "/gif/record", "Start + wait `duration` seconds (0.5…30, default 3) + stop, in one call", params: ["duration?:number", "(same target params as /gif/start)"], example: #"-d '{"region":{"x":0,"y":0,"w":400,"h":300},"duration":3}'"#)
        ep("POST", "/explainer/start", "Explainer video (v0.8.91): storyboard → system-voice narration + still visuals → a folder in Downloads (mp4, .srt, project.dtl, narration.m4a, visuals). Returns a job id at once; wait:true blocks until done. Batch: sources / bookmarkFolder / openTabs → one video per source + manifest.json (a source without a storyboard gets one generated from the page text)", params: ["storyboard:{length,canvas,segments:[{title,narration,visual}]}", "sources?:[{url,title?,storyboard?}] (≤10)", "bookmarkFolder?:string", "openTabs?:bool", "title?:string", "preset?:string", "language?:string", "captions?:bool", "length?:30|60|90", "canvas?:16:9|9:16", "wait?:bool"], example: #"-d '{"title":"Demo","storyboard":{"segments":[{"title":"Intro","narration":"第一步。","visual":{"type":"card","bullets":["a"]}}]}}'"#)
        ep("GET", "/explainer/status", "Explainer jobs (newest first) or one job by id: state, progress, output paths, per-segment timings; batch jobs add sources[] (state / video / error each), counts and manifest", params: ["id?:uuid"], example: "…/explainer/status")
        ep("POST", "/explainer/cancel", "Cancel an explainer job (partial files are removed; a batch keeps the videos already finished)", params: ["id:uuid"], example: #"-d '{"id":"<uuid>"}'"#)
        ep("POST", "/explainer/open", "Open the job's project.dtl in VideoPro for further editing", params: ["id:uuid"], example: #"-d '{"id":"<uuid>"}'"#)
        // Panels & chrome
        ep("POST", "/panel", "Open/close an app panel (downloads, devtools+tab; jobs = open the Jobs sheet, v0.9.21)", params: ["name:string", "show?:bool", "tab?:string"], example: #"-d '{"name":"devtools","tab":"network"}'"#)
        ep("POST", "/app/focus", "Borrow the foreground (action=borrow: activate this instance and start timing) or give it back (action=release: re-activate the user's previous app and log how long it was held). A release without a borrow does nothing; /state.focus reports held / from / loans / lastLoanMs plus foregroundAllowed / strayActivations / strayUnreturned / maxStrayMs. An instance started in the background (no --foreground-allowed) never keeps the foreground without a loan: if it becomes active anyway it returns it at once and counts the event", params: ["action?:borrow|release (default borrow)"], example: #"-d '{"action":"borrow"}'"#)
        ep("POST", "/app/quit", "Graceful quit (same path as Cmd+Q: terminate → flush → exit)", example: "-d '{}'")
        ep("GET", "/app/resident", "Always-on state: login item status, menu-bar start, missed-run summary, honesty flag pausedWhileQuit", example: "…/app/resident")
        ep("POST", "/app/resident", "Set menu-bar start / missed-run notifications", params: ["startInMenuBar?:bool", "notifyMissedRuns?:bool"], example: #"-d '{"startInMenuBar":true}'"#)
        ep("POST", "/app/resident/login-item", "Register/unregister the login item (only the /Applications build)", params: ["enabled:bool"], example: #"-d '{"enabled":true}'"#)
        ep("POST", "/app/resident/summary", "Emit the missed-run catch-up summary now (E2E/debug helper)", example: "-d '{}'")
        ep("GET", "/resident/status", "Resident v2 state: specs, checkpoints, leases, pending approvals", example: "…/resident/status")
        ep("GET", "/resident/away-summary", "What ran while you were away: running/needs approval/completed/failed + dead letters; titles and tool digests only", example: "…/resident/away-summary")
        ep("POST", "/resident/handoff", "Mark running jobs interrupted and recompute the wake schedule (E2E/debug)", example: "-d '{}'")
        ep("POST", "/resident/unknown/resolve", "Resolve one unknown side-effect call after manual verification (v0.9.31 W-02): action completed|retry|cancel; records resolution audit and updates ledger/checkpoint; never executes/replays tools automatically", params: ["callID:string", "action:completed|retry|cancel", "jobID?:string", "source?:string (default bridge)"], example: #"-d '{"callID":"call-1","action":"completed"}'"#)
        ep("GET", "/resident/concurrency", "Background job concurrency (1–3, default 2)", example: "…/resident/concurrency")
        ep("POST", "/resident/concurrency", "Set background job concurrency (clamped 1–3)", params: ["maxConcurrent:int"], example: #"-d '{"maxConcurrent":2}'"#)
        ep("GET", "/app/wake", "Scheduled wake state: enabled/eligible/nextFire/lastWakeAt/lastError/agentLoaded", example: "…/app/wake")
        ep("POST", "/app/wake", "Enable/disable the LaunchAgent that starts Desire hidden for due tasks", params: ["enabled:bool"], example: #"-d '{"enabled":true}'"#)
        ep("POST", "/app/wake/run-due", "E2E: run due scheduled tasks/page watches now through the wake path (no launchctl)", example: "-d '{}'")
        ep("GET", "/conversations", "Newest agent conversations (id/title/messages/firstMessage) — pair with /conversations/delete for cleanup", params: ["limit?:int (default 20)"], example: "…/conversations?limit=5")
        ep("GET", "/media/batch/log", "Full per-batch download log (create/resolve/download/merge/pause/fail, newest last)", params: ["id:string (batch uuid)", "tail?:int (default all)"], example: "…/media/batch/log?id=…")
        ep("POST", "/media/batch/manage", "Manage a batch directly (no agent round-trip): pause/resume/cancel/skip; batchId/itemId accept 8-char short ids", params: ["action:pause|resume|cancel|skip|remove", "batchId:string", "itemId?:string"], example: #"-d '{"action":"pause","batchId":"76a91071"}'"#)
        ep("GET", "/panel/snapshot", "In-process PNG of an open panel (capture-shield safe)", params: ["name:string (downloads|devtools|agentstats|agenttasks|agentsitepolicy|notificationsactions|docxtextbox|inbox|workspaces|whiteboard|syncchecklist|skillpatch|dppstudio|downloadhistory|sitecontrols|…)", "tab?:string (devtools)", "w?/h?:number", "popupBlocks?:int (sitecontrols: show the pop-ups-blocked row, v0.9.21 ①-1)"], example: "…/panel/snapshot?name=devtools&tab=network")
        ep("POST", "/command", "Drive any BrowserCommand (menu actions)", params: ["name:string (zoomIn/newTab/bookmarkPage/toggleReader/addSelectionToWhiteboard/…)", "index?:int (selectTab)"], example: #"-d '{"name":"newTab"}'"#)
        ep("POST", "/spellcheck", "Spell-check text with NSSpellChecker (manual check; no live underlines)", params: ["text:string", "language?:string"], example: #"-d '{"text":"teh cat"}'"#)
        // Downloads
        ep("GET", "/downloads", "Rows: id/file/state/paused/bytes/total/private + v0.9.31 recoveryPhase/keepsPartialBytes/resumableAfterRestart/canResume/pendingResume/hasResumeData/resumeUnavailable", example: "…/downloads")
        ep("POST", "/downloads/inspect", "Inspect a downloaded file locally: size/SHA-256, codesign, notarization, quarantine and zip members; never uploads or opens it", params: ["path:string"], example: #"-d '{"path":"/tmp/installer.dmg"}'"#)
        ep("GET", "/downloads/history", "Per-site download history derived from persisted batches (success/failure, bytes, average speed, engines)", example: "…/downloads/history")
        ep("POST", "/downloads/remove", "Remove a row from the list (file on disk untouched)", params: ["id:uuid"], example: #"-d '{"id":"…"}'"#)
        ep("POST", "/downloads/limit", "Set a per-download speed limit in bytes/s (0 = unlimited; applies live to engine downloads)", params: ["id:uuid", "bytesPerSecond:int"], example: #"-d '{"id":"…","bytesPerSecond":100000}'"#)
        ep("POST", "/downloads/pause", "Pause", params: ["id?:uuid"], example: "-d '{}'")
        ep("POST", "/downloads/resume", "Resume", params: ["id?:uuid"], example: "-d '{}'")
        ep("POST", "/downloads/concurrency", "Set the simultaneous download limit (0 = unlimited); queued rows wait for a slot", params: ["max:int"], example: #"-d '{"max":1}'"#)
        ep("GET", "/downloads/scheduled", "Scheduled downloads (id/url/filename/startAt)", example: "…/downloads/scheduled")
        ep("GET", "/downloads/rules", "Auto-archive rules (ext/domain -> subfolder)", example: "…/downloads/rules")
        ep("GET", "/agent/tasks/export", "Scheduled task configs as JSON (name/prompt/recurrence/chain/quiet)", example: "…/agent/tasks/export")
        ep("POST", "/agent/tasks/import", "Import task configs (merge by name; conflicts skipped)", params: ["json:string"], example: #"-d '{"json":"{...}"}'"#)
        ep("POST", "/downloads/rules", "Replace the auto-archive rule table", params: ["rules:array of {ext?, domain?, folder}"], example: #"-d '{"rules":[{"ext":"pdf","folder":"Papers"}]}'"#)
        ep("POST", "/downloads/schedule", "Schedule a download: startAt (unix seconds) or inSeconds", params: ["url:string", "startAt?:double", "inSeconds?:double", "filename?:string"], example: "-d '{\"url\":\"https://a.b/f.zip\",\"inSeconds\":5}'")
        ep("POST", "/downloads/scheduled/cancel", "Cancel a scheduled download", params: ["id:uuid"], example: "-d '{\"id\":\"…\"}'")
        // Data stores
        ep("GET", "/history", "History, newest first; grouped=1 aggregates by domain (panel site-grouping equivalent)", params: ["count?:int", "grouped?:1"], example: "…/history?count=10")
        ep("POST", "/history/remove", "Remove one history entry by id (test hygiene)", params: ["id:uuid"], example: #"-d '{"id":"<uuid>"}'"#)
        ep("GET", "/history/content", "Search locally indexed page text (opt-in). Returns url/title/snippet/score", params: ["q:string", "limit?:int"], example: "…/history/content?q=rust")
        ep("GET", "/history/content/stats", "Page-text index state (enabled/count)", example: "…/history/content/stats")
        ep("POST", "/history/content", "Enable/disable page-text indexing", params: ["enabled:bool"], example: "-d '{\"enabled\":true}'")
        ep("POST", "/history/content/clear", "Delete the local page-text index", example: "-d '{}'")
        ep("GET", "/whatsnew", "What's New state for the current build (hasUnseen/presented/version)", example: "…/whatsnew")
        ep("POST", "/whatsnew/show", "Show the What's New sheet (automation; normal launches auto-show once)", example: "-d '{}'")
        ep("POST", "/whatsnew/dismiss", "Mark What's New as seen for this build", example: "-d '{}'")
        ep("POST", "/whatsnew/reset", "Forget the seen marker (testing/replay)", example: "-d '{}'")
        ep("GET", "/windows", "Visible app windows (title/size) — popup windows included; E2E for new-window rules", example: "…/windows")
        ep("GET", "/diag/geometry", "Web view + window frames (fullscreen debugging)", params: ["index?:int"], example: "…/diag/geometry")
        ep("GET", "/diag/toolbar", "Toolbar layout: item order, hidden items and the effective right-side order", example: "…/diag/toolbar")
        ep("POST", "/diag/toolbar", "E2E: set toolbar order/hidden items, or reset to defaults", params: ["order?:array", "hidden?:array", "reset?:bool"], example: #"-d '{"hidden":["agent"]}'"#)
        ep("GET", "/diag/browser", "Browser diagnostics: content-process crash count + recent crashes", example: "…/diag/browser")
        ep("POST", "/diag/screen-lock", "E2E: override the screen-lock flag (locked bool; omit to restore the system value)", params: ["locked?:bool"], example: #"-d '{"locked":true}'"#)
        ep("POST", "/diag/memory-pressure", "E2E: simulate a memory-pressure event (same chain as the DispatchSource)", params: ["level:warning|critical"], example: #"-d '{"level":"warning"}'"#)
        ep("GET", "/diag/storage", "Storage health by domain (conversations/archives/sessions/translation caches/batch logs/spills/resume) with retention settings", example: "…/diag/storage")
        ep("POST", "/diag/storage/clean", "Clear one storage domain (conversations/archives require olderThanDays > 0; the open conversation is never deleted)", params: ["domain:string", "olderThanDays?:int"], example: #"-d '{"domain":"translations"}'"#)
        ep("POST", "/diag/storage/retention", "Set conversation/archive retention in days (0 = keep forever)", params: ["conversationDays?:int", "archiveDays?:int"], example: #"-d '{"conversationDays":90}'"#)
        ep("GET", "/diag/health", "Runtime health: main-thread stall history + cooperative-pool scheduling latency (p50/p95 over a 12-min sliding window)", example: "…/diag/health")
        ep("GET", "/videopro/diag", "VideoPro playback baseline: preview build ms + render size, AVPlayer dropped frames/stalls, export queue, process footprint", example: "…/videopro/diag")
        ep("GET", "/diag/nowplaying", "System Now Playing snapshot (title/duration/elapsed/rate/playbackState/commands)", example: "…/diag/nowplaying")
        ep("GET", "/diag/performance", "Aggregated performance snapshot (tabs/launch/guards/plugin hosts/resources) — same source as desire://performance", example: "…/diag/performance")
        ep("GET", "/diag/resource-governor", "Current resource-backoff state (memory pressure / thermal / low power -> background load)", example: "…/diag/resource-governor")
        ep("GET", "/activity", "Activity center: downloads/batch media/exports/scheduled runs/agent sessions/crew", example: "…/activity")
        ep("POST", "/diag/export", "Export a diagnostics zip (MetricKit + crash counters + last 30 min OSLog)", example: "-d '{}'")
        ep("GET", "/diag/upload", "Diagnostics upload config (enabled/configured/hasToken/last status; token never returned)", example: "…/diag/upload")
        ep("POST", "/diag/upload", "Upload a diagnostics archive to the configured HTTPS endpoint; dryRun packages only, confirm:true is required for network", params: ["dryRun?:bool", "confirm?:bool"], example: #"-d '{"dryRun":true}'"#)
        ep("POST", "/workflow/start", "Start recording a web workflow on the active tab", example: "-d '{}'")
        ep("POST", "/workflow/stop", "Stop recording and save the workflow", params: ["name:string"], example: #"-d '{"name":"login flow"}'"#)
        ep("GET", "/workflow/list", "Saved web workflows (host/steps/sensitive count/inputs definitions with type/choices/min/max + webhookEnabled/webhookEligible — never runtime input values or webhook tokens)", example: "…/workflow/list")
        ep("GET", "/workflow/webhook", "Workflow webhook status (v0.9.29 ③-1; v0.9.30 ④-1 signing): eligible/enabled/url + signingEnabled/authMode/requireTimestamp/secretState/secretHint/previousSecretHint/previousSecretExpiresAt/lastAuthFailure; never returns token or secret", params: ["id?:string", "name?:string"], example: "…/workflow/webhook?name=Load%20more")
        ep("POST", "/workflow/webhook", "Manage a workflow webhook: enabled:true/false toggles listener (needs eligible workflow + signing key when signed); rotate:true replaces the URL token immediately; v0.9.30 ④-1 signing action=enable|disable|rotate|retire|set (+secret for set, requireTimestamp?, graceHours 0-168 default 24 for rotate) stores keys in AppSecretsVault by ref; full secret returned once on generated enable/rotate only, rotate keeps previous key during grace, retire revokes immediately, 401 generic/429 Retry-After/503 never downgrades", params: ["id?:string", "name?:string", "enabled?:bool", "rotate?:bool", "action?:enable|disable|rotate|retire|set", "secret?:string (32-128 hex, for set)", "requireTimestamp?:bool", "graceHours?:int (0-168)"], example: #"-d '{"name":"Load more","action":"enable"}'"#)
        ep("POST", "/workflow/run", "Replay a workflow on the active tab (sensitive step values via values map, workflow inputs via inputs map). Supports cross-tab steps (openTab/switchTab/closeTab), page variables (extract + {{name}} in url/value/assertion.expected), typed inputs (string/number/boolean/enum/url; canonicalized) and step retries/timeouts; failures classify with failureCode/pageActionAttempted/outcomeKnown/retryable; validation failure returns error + errors[code,inputName]; values never appear in results/history", params: ["id?/name?", "values?:{stepId:value}", "inputs?:{name:value}"], example: #"-d '{"name":"login flow","inputs":{"limit":"42","enabled":"true"},"values":{"<step-uuid>":"…"}}'"#)
        ep("POST", "/workflow/delete", "Delete a saved workflow", params: ["id:string"], example: #"-d '{"id":"<uuid>"}'"#)
        ep("POST", "/workflow/edit", "Edit a workflow's steps: op=update {step, selectors|value|url|note|sensitive|assertion|repeatCount|retryCount|timeoutSeconds; null clears timing} | move {from,to} | delete {step|index} | insert {index, kind:..., timing?} | replace {steps:[{kind, selectors?, value?, url?, note?, sensitive?, assertion?, repeatCount?, variableName?, extractMode?, extractAttribute?, retryCount?, timeoutSeconds?}]} (whole array must balance; retryCount 0..3; timeoutSeconds 1..60 only navigate/openTab/waitFor) | inputs {inputs:[{name, description?, defaultValue?, required?, sensitive?, type?:string|number|boolean|enum|url, choices?:[string], minimum?:number, maximum?:number}]} (max 16; sensitive forbids default; typed defaults/ranges validated; enum choices 1–32 unique ≤100 chars; names cannot clash with extract/openTab variables)", params: ["id?/name?", "op:string"], example: #"-d '{"name":"login flow","op":"inputs","inputs":[{"name":"order","required":true}]}'"#)
        ep("GET", "/workflow/runs", "Workflow run history (v0.9.25 ③-1; v0.9.31 F-02 adds failureCode/pageActionAttempted/outcomeKnown/retryable): newest first, up to 20 per workflow; includes step results and failure screenshot path", params: ["id?/name?", "limit?:int"], example: "…/workflow/runs?name=login%20flow")
        ep("POST", "/workflow/runs/clear", "Clear workflow run history (and saved failure screenshots); pass id/name for one workflow, omit for all", params: ["id?/name?"], example: "-d '{}'")
        ep("POST", "/workflow/offer", "Toggle 'offer on visit' for a workflow (id or name)", params: ["id?:string", "name?:string", "offer:bool"], example: "-d '{\"name\":\"login flow\",\"offer\":true}'")
        ep("GET", "/workflow/schedules", "Scheduled workflows (off-screen replay, no model)", example: "…/workflow/schedules")
        ep("POST", "/workflow/template", "Create a generic workflow from the template library (url defaults to the active tab)", params: ["template:dismiss-banners|load-more|expand-read-more", "url?:string"], example: #"-d '{"template":"load-more"}'"#)
        ep("POST", "/workflow/schedule", "Schedule a workflow: everyMinutes (>=5) or dailyAt \"HH:MM\"", params: ["id?/name?", "everyMinutes?:string", "dailyAt?:string"], example: #"-d '{"name":"Load more","dailyAt":"09:00"}'"#)
        ep("POST", "/workflow/unschedule", "Remove a workflow's schedule (id or name)", params: ["id?/name?"], example: #"-d '{"name":"Load more"}'"#)
        ep("POST", "/workflow/run-offscreen", "Replay a workflow now in an off-screen webview (no tab switch); uses declared input defaults only and validates typed defaults (explicit inputs rejected; sensitive inputs require a manual run)", params: ["id?/name?"], example: #"-d '{"name":"Load more"}'"#)
        ep("POST", "/workflow/suggestion/dismiss", "Dismiss the current page's workflow suggestion", example: "-d '{}'")
        ep("POST", "/backup/export", "Write a full backup JSON (settings/bookmarks/history/reading list/quick dials/Agent memory; no keys)", params: ["path:string (file or directory)"], example: #"-d '{"path":"/tmp/desire-backup.json"}'"#)
        ep("POST", "/backup/import", "Restore a backup: mode=merge (add missing) | replace (overwrite); optional domains filter", params: ["path:string", "mode?:merge|replace", "domains?:[settings|bookmarks|history|readingList|quickDials|agentMemory|readerHighlights|workflows]"], example: #"-d '{"path":"/tmp/desire-backup.json","mode":"merge","domains":["bookmarks"]}'"#)
        ep("POST", "/backup/preview", "Preview a backup file: version/date/domain counts (no changes)", params: ["path:string"], example: #"-d '{"path":"/tmp/desire-backup.json"}'"#)
        ep("POST", "/forms/preview", "Capture visible form fields + proposed values into a review draft (read-only; nothing is written) (v0.9.5)", params: ["fields?:[{selector|label|name, value, checked?}]", "index?:int"], example: #"-d '{"fields":[{"selector":"input[name=name]","value":"Ada"}]}'"#)
        ep("GET", "/forms/draft", "Current form preview draft (fields, current values, proposed values, fingerprint)", example: "…/forms/draft")
        ep("POST", "/forms/apply", "Apply a form preview draft: requires draftID + fingerprint; only checked rows are written, sensitive/disabled are refused (never submits)", params: ["draftID:uuid", "fingerprint:string", "fields?:[{id, enabled?, value?, checked?}]"], example: #"-d '{"draftID":"…","fingerprint":"…"}'"#)
        ep("POST", "/forms/undo", "Undo the last completed form fill (refused if a field changed since)", params: ["draftID?:uuid"], example: "-d '{}'")
        ep("POST", "/devtools/eval", "Run JS in the console REPL path", params: ["js:string", "index?:int"], example: #"-d '{"js":"document.title"}'"#)
        ep("POST", "/devtools/inspect", "Fill the Element tab from a selector", params: ["selector:string", "index?:int"], example: #"-d '{"selector":"h1"}'"#)
        ep("GET", "/devtools", "DevTools panel state (scoped counters, tab list, totals)", example: "…/devtools")
        ep("GET", "/devtools/har", "HAR 1.2 export of captured network requests (same records as the panel)", params: ["scope?:string(all|current|tab=<uuid>)"], example: "…/devtools/har?scope=all")
        ep("POST", "/devtools/config", "Runtime toggles (console clearing, Application section, tab scope)", params: ["clearConsoleOnNavigate?:bool", "applicationSection?:string", "tabScope?:current|all|<tab uuid>"], example: #"-d '{"tabScope":"all"}'"#)
        ep("POST", "/devtools/preview", "Fetch a page resource via the page (cookies included) and save it as PNG", params: ["url:string", "index?:int"], example: #"-d '{"url":"http://127.0.0.1:8878/pixel.png"}'"#)
        ep("POST", "/devtools/replay", "Re-send a recorded request from the page (same path as the ↻ button)", params: ["url:string", "index?:int"], example: #"-d '{"url":"http://127.0.0.1:8879/api/data"}'"#)
        ep("GET", "/devtools/console/ref", "Expand a console object handle (one level; handles come from console rows)", params: ["ref:string", "index?:int"], example: "…/devtools/console/ref?ref=c1")
        ep("GET", "/devtools/application", "Cookies + web storage of the active tab", params: ["index?:int"], example: "…/devtools/application")
        ep("POST", "/devtools/edit", "Edit inline style/attributes of an element", params: ["selector:string", "style?:json", "attributes?:json"], example: #"-d '{"selector":"h1","style":{"color":"red"}}'"#)
        ep("POST", "/devtools/application/set", "Write a cookie / localStorage / sessionStorage / extension key", params: ["kind:string", "key:string", "value:string", "domain?:string (cookies)", "ext?:uuid", "index?:int"], example: #"-d '{"kind":"localStorage","key":"foo","value":"bar"}'"#)
        ep("POST", "/devtools/application/delete", "Delete a cookie/storage/IndexedDB/cache/service worker (cookie 的 key = name@domain，面板行 id 同款)", params: ["kind:string", "key:string", "ext?:uuid", "index?:int"], example: #"-d '{"kind":"cookie","key":"name@domain"}'"#)
        ep("GET", "/rules", "Video ad-rule sources (builtin/local/remote)", example: "…/rules")
        ep("POST", "/rules/refresh", "Reload local rule overrides + fetch remote bundle", example: "-d '{}'")
        ep("GET", "/bookmarks", "Bookmark leaves; ?tree=1 returns the folder tree with ids", example: "…/bookmarks?tree=1")
        ep("POST", "/bookmarks/add", "Add bookmark", params: ["title:string", "url:string"], example: #"-d '{"title":"X","url":"https://a.b"}'"#)
        ep("POST", "/bookmarks/remove", "Remove by URL or id (folder id removes its subtree)", params: ["url?:string", "id?:uuid"], example: "-d '{\"url\":\"https://a.b\"}'")
        ep("POST", "/bookmarks/update", "Edit bookmark title/url/tags by id (stamps LWW for sync)", params: ["id:uuid", "title?:string", "url?:string", "tags?:[string]"], example: #"-d '{"id":"…","title":"New"}'"#)
        ep("POST", "/bookmarks/import", "Import Netscape-format bookmarks (html= or path=); duplicate plan + import; dryRun plans only, strategy=skipDuplicates|keepAll", params: ["html?/path?", "dryRun?", "strategy?"], example: #"-d '{"path":"/tmp/bm.html","dryRun":true}'"#)
        ep("GET", "/bookmarks/duplicates", "Scan the bookmark library for duplicate URLs (same folder; ?crossFolder=1 merges across folders). Preview only (v0.9.5)", params: ["crossFolder?:0|1"], example: "…/bookmarks/duplicates?crossFolder=1")
        ep("POST", "/bookmarks/dedupe", "Apply (or preview with apply=false) a duplicate merge: keep first per group, union tags, tombstone the rest", params: ["apply?:bool", "crossFolder?:bool"], example: #"-d '{"apply":true,"crossFolder":true}'"#)
        ep("POST", "/bookmarks/dedupe/undo", "Undo the last duplicate merge (restores the pre-merge tree, clears its tombstones)", example: "-d '{}'")
        ep("GET", "/bookmarks/health", "Bookmark link check state (running/progress/dead/redirected)", example: "…/bookmarks/health")
        ep("POST", "/bookmarks/health/cleanup", "Remove bookmarked dead links after review (wizard equivalent; tombstones)", params: ["urls:[string]"], example: #"-d '{"urls":["https://dead.example"]}'"#)
        ep("POST", "/bookmarks/health/check", "Start a background bookmark link check (nothing deleted automatically)", params: ["urls?:[string]", "limit?:int"], example: #"-d '{"limit":100}'"#)
        ep("POST", "/open-url", "Open an internal deep link (desire://tools[/<tool>]) in a new tab — same path external URL opens use", params: ["url:string"], example: #"-d '{"url":"desire://tools/mortgage"}'"#)
        ep("POST", "/open-file", "Open a local file through the viewer routing (PDF/tables/images/zip/JSON/PPTX/documents/media) in a new tab — same mapping as drag-and-drop and \"Open With\"", params: ["path:string"], example: #"-d '{"path":"/tmp/probe.json"}'"#)
        ep("POST", "/image/batch-exif", "Batch EXIF metadata / privacy cleanup (v0.9.28 ⑥-1): writes title/artist/copyright/description/keywords and/or clearGPS/clearAll into a NEW folder (default <folder>/MetadataCleaned; never overwrites sources or existing outputs; jpg/jpeg/png/heic/tiff/tif; gif/webp/psd counted skipped; max 200 files; manifest.json written)", params: ["folder:string", "output?:string", "recursive?:bool", "limit?:int (1-200)", "title?:string", "artist?:string", "copyright?:string", "description?:string", "keywords?:string|[string]", "clearGPS?:bool", "clearAll?:bool"], example: #"-d '{"folder":"/tmp/photos","clearGPS":true,"artist":"Desire"}'"#)
        ep("GET", "/image/large/pending", "Large image guard (v0.8.91 item 14): what the confirmation sheet is asking (tier confirm|reject, context image|canvas, megapixels, estimated GB); pending=false when nothing is waiting", example: "…/image/large/pending")
        ep("POST", "/image/large/answer", "Answer that sheet without clicking", params: ["choice:openOriginal|downsample|cancel"], example: #"-d '{"choice":"downsample"}'"#)
        ep("POST", "/videopro/transcribe", "Transcribe a video on-device (Speech framework) into subtitle cues; returns a job id immediately and writes an SRT next to the video when done (v0.8.95)", params: ["path:string", "language?:string (zh-CN/en-US…)"], example: #"-d '{"path":"/tmp/a.mp4"}'"#)
        ep("GET", "/videopro/transcribe/pack", "Speech language pack status (installed/supported/unsupported) for a language (v0.8.95)", params: ["language?:string"], example: "…/videopro/transcribe/pack?language=zh-CN")
        ep("POST", "/videopro/transcribe/prepare", "Trigger the system speech language-pack download (the user must confirm the system dialog; the request waits for completion) (v0.8.95)", params: ["language?:string"], example: #"-d '{"language":"zh-CN"}'"#)
        ep("GET", "/videopro/transcribe/status", "Transcription job state (running/done/failed/cancelled + progress + cue count + SRT path)", params: ["id:uuid"], example: "…/videopro/transcribe/status?id=<uuid>")
        ep("POST", "/videopro/transcribe/cancel", "Cancel a running transcription job (v0.8.96; stops the speech analyzer)", params: ["id:uuid"], example: "-d '{\"id\":\"<uuid>\"}'")
        ep("POST", "/videopro/transcribe/mock-job", "DEBUG-only fake transcription job (progress + cancel state machine, no Speech)", params: ["steps?:int", "delayMs?:int"], example: "-d '{\"steps\":10,\"delayMs\":120}'")
        ep("POST", "/videopro/transcribe/mock", "Test hook: build cues from fixed segments (no Speech); import=true adds them to the open editor (v0.8.95)", params: ["segments:[{start,end,text}]", "import?:bool"], example: #"-d '{"segments":[{"start":0,"end":2,"text":"hello"}],"import":true}'"#)
        ep("POST", "/videopro/subtitles/translate", "Translate the open editor's subtitle track on-device into a new text track; returns a job id (v0.8.96)", params: ["track?:string", "target?:string"], example: #"-d '{"target":"en"}'"#)
        ep("GET", "/videopro/subtitles/translate/status", "Subtitle translation job state (running/done/failed/cancelled + progress + new track id)", params: ["id:uuid"], example: "…/videopro/subtitles/translate/status?id=<uuid>")
        ep("POST", "/video/edit", "VideoPro command API (drive the open multi-track editor; action=scene does shot-cut detection/split). Time values are SECONDS on the timeline. Target a specific editor with session=<uuid> or file=<project path> (omitted = active one; no match = error). Actions: state; new; addmedia {paths}; addclip {path,track:video|audio,trackID?,in?,duration?,at?,speed?,volume?}; addimage {path,at?,duration?}; addimagesequence {folder, fps?} (append numbered image frames as equal-length still clips); addtext {text,at?,duration?}; scene {clip, op: detect|split, cuts?, minGap?, sensitivity?}; split {at?}; trim {id,start?,duration?,sourceStart?}; move {id,track?,at}; delete {ids?}; select {id?}; link {ids} (group clips so move/trim/split/delete follow each other); unlink {id}; setclip {id,speed?,volume?,fadeIn?,fadeOut?,rotate?,fit?:fit|fill|stretch,flipH?,flipV?,crop?:{left,top,right,bottom},blend?:normal|multiply|screen|overlay|darken|lighten|add|softLight|hardLight,chroma?:{enabled,colorHex,similarity,smoothness,spill}}; mask {id, op: set|clear|track|keyframe, path?:[{x,y}] normalized closed roto path (3-32 points), at?, smooth?, shape?: rectangle|ellipse, rect?: {x,y,width,height} normalized 0..1, feather? (0-200), invert?, opacity?, subject?}; envelope {id,points:[{at,volume}]}; keyframe {op:add|move|remove|clear|list,id,property:positionX|positionY|scale|rotation|opacity,value?,time?,easing?,keyframe?}; color {op:set|preset|clear|lut|lutoff|exportlut|applylut,id,exposure?,contrast?,saturation?,warmth?,tint?,highlights?,shadows?,sharpen?,vignette?,lutIntensity?,name?,path? (.cube LUT file: imported into the managed folder, exportlut also dimension? 2-64 default 17 + title?, applylut also ids? or allVideoClips?:true)}; frame {at?,outPath?}; scopes {at?,maxSide?}; titlestyle {op:set|preset|clear,id,font?,weight?,size?,color?,strokeWidth?,strokeColor?,shadow?,background?,backgroundColor?,backgroundPadding?,alignment?,positionX?,positionY?,maxWidth?,safeArea?,name?,animation?:none|typewriter|slideUp|pop}; deflicker {id,strength} (analyze brightness flicker and write per-frame gains, 0 clears); audiofx {op: get|set|preset|clear, id, settings?: {eq?: [{kind: lowShelf|peak|highShelf, frequency, gainDB, q}], compressor?: {thresholdDB, ratio, attackMs, releaseMs, kneeDB, makeupDB}, limiterCeilingDB?, bypassed?}, preset?: vocal|podcast|music} (per-clip EQ/compressor/limiter rendered on export, preset expands a ready-made chain); audionorm {id,targetDBFS?,targetLUFS?,off?}; loudness {op:set|get|clear,target?}; duck {id,amountDB?,attack?,release?,off?}; speedramp {id,to?,off?}; marker {op:add|remove|rename|list|export,at?,name?,id?,path?}; ripple {op:delete|trim,id,duration?}; smartcut {clip,mode?:preview|apply,ranges?,leadIn?,leadOut?,minKeep?,minSilence?,mergeGap?}; autoreframe {clip,canvas?:16:9|9:16|1:1,smoothing?,strength?,maxFrames?,minDelta?,maxSpeed?,mode?:preview|apply,confirmOverwrite?}; roll {left,delta}; slip {id,delta}; proxy {op:status|on|off|generate|remove|clear,path?}; exportpreset {op:list|save|delete|import|export|apply,name?,codec?:h264|hevc|prores422|prores4444|audio,height?,frameRate?,videoBitrateKbps?,audioBitrateKbps?,id?,path?}; exportqueue {op:list|cancel,job?}; export {path,preset?,queue?,in?,out?}; exportanimation {format?:gif|apng,path,start?,end?,fps?,maxWidth?,loop?}; exportframes {directory,prefix?,start?,end?,fps?,format?:png|jpg,quality?,maxWidth?:source|320|480|640|960|1280|1920}; exportsegments {name?,preset?,directory?,queue?}; recipe {op:list|apply|export,name?,path?}; transition {left,right,overlap?,type?:dissolve|dipToBlack|dipToWhite|wipeLeft|wipeRight|pushUp|pushDown|zoom}; track {op:add|solo|mute|gain|move|remove,...}; mixsnapshot {op: list|save|apply|rename|remove, id?, name?} (project mix snapshots of audio/video track mute/solo/gain — apply matches by track UUID, reports appliedTrackIDs/missingTrackIDs/unchangedCount, one undo step); play {toggle?,seek?}; zoom {pps}; freeze {at?,duration?}; reverse {id}; canvas {op:get|set|clear,preset?:1080p|4k|vertical|square,width?,height?,frameRate?,background? (#RRGGBB|transparent)}; undo; export {path,height?}; save {path}; load {path}; relink {from,to}; removesource {path}; draft {op:status|save|restore|discard}; addsubtitles {path,track?,newTrack?,name?}; exportsubtitles {path,track?,bilingual?,format?:srt|vtt|ass}; subtitles {op:list|merge|split|retime|delete|rename|style,track?,index?,id?,start?,end?,name?,from?}", params: ["action:string"], example: #"-d '{"action":"state"}'"#)
        ep("GET", "/video/state", "VideoPro editor state (tracks/clips/playhead/export + v0.9.32 previewLifecycle ticket counters)", example: "…/video/state")
        ep("POST", "/video/preview/hold", "DEBUG automation gate for preview race tests (v0.9.32 V-02): hold next preview build at stage build|naturalSize, then release:true (10s timeout auto-release; not an Agent tool)", params: ["stage?:build|naturalSize", "release?:bool"], example: #"-d '{"stage":"naturalSize","release":false}'"#)
        ep("POST", "/video/multicam", "Multicam: state|create {paths}|offset {angleID,offset}|applySegments {angleID,segments}|cut {angleID,at}|removeCut {id}|build|clear", params: ["op:string", "paths?:array", "angleID?:uuid", "offset?:number", "segments?:array", "at?:number", "id?:uuid"], example: #"-d '{"op":"state"}'"#)
        ep("POST", "/video/multicam/autosync", "Auto-sync the open multicam group from the first 60 seconds of audio; writes offsets once (one undo)", example: "-d '{}'")
        ep("GET", "/reading-list", "Reading list", example: "…/reading-list")
        ep("GET", "/workspaces", "Saved window workspaces (name/tabs/savedAt)", example: "…/workspaces")
        ep("POST", "/workspaces/delete", "Delete a saved workspace by name", params: ["name:string"], example: #"-d '{"name":"…"}'"#)
        ep("GET", "/tab-groups", "Tab groups (name/color/tabCount)", example: "…/tab-groups")
        ep("POST", "/agent/eval-export", "Export 👍-rated turns as eval JSONL (AgentTrace-derived); path = target directory", params: ["path?:string"], example: "-d '{}'")
        ep("GET", "/agent/eval-exports", "Existing eval exports (newest first)", example: "…/agent/eval-exports")
        ep("POST", "/agent/eval-export/delete", "Delete one eval export (only eval-thumbsup-*.jsonl)", params: ["path:string"], example: #"-d '{"path":"/…"}'"#)
        ep("POST", "/agent/eval-fixture/register", "Turn an eval JSONL export into an agent-eval --fixtures JSON (redacted)", params: ["path:string"], example: #"-d '{"path":"/…/eval-thumbsup-….jsonl"}'"#)
        ep("GET", "/agent/eval-fixtures", "Existing eval fixtures (agent-eval --fixtures directory)", example: "…/agent/eval-fixtures")
        ep("POST", "/agent/eval-fixture/delete", "Delete one eval fixture (only fixtures-*.json)", params: ["path:string"], example: #"-d '{"path":"/…"}'"#)
        ep("GET", "/crew", "Tab-crew observation: per-worker state/currentStep/elapsed/toolCalls + tokens", example: "…/crew")
        ep("POST", "/crew", "Crew control: action=clear (dismiss settled strip) | cancel (cancel running workers)", params: ["action"], example: #"-d '{"action":"clear"}'"#)
        ep("GET", "/crew/history", "Recent crew runs from the persisted ledger (mode, done/failed, interrupted tasks, resume plan)", example: "…/crew/history")
        ep("POST", "/crew/resume", "Resume an interrupted crew run: only pending/interrupted tasks run; completed tasks are never rerun", params: ["id:uuid"], example: #"-d '{"id":"…"}'"#)
        ep("POST", "/diag/crew/seed", "DEBUG-only: inject a crew ledger snapshot (simulate an interrupted run without a model)", params: ["objective:string", "tasks:array [{instruction,url?,dependsOn?,state?,result?}]"], example: #"-d '{"objective":"demo","tasks":[{"instruction":"a","state":"done","result":"ok"},{"instruction":"b","state":"pending"}]}'"#)
        ep("POST", "/inbox/dismiss", "Hide inbox items: action=ignore (permanent) | snooze (hours? or until epoch)", params: ["ids:[string]", "action", "hours?/until?"], example: #"-d '{"ids":["…"],"action":"snooze","hours":2}'"#)
        ep("POST", "/inbox/batch", "Batch inbox actions: retry failed scheduled tasks | ignore | snooze", params: ["action: retry|ignore|snooze", "ids:[string]", "hours?/until?"], example: #"-d '{"action":"retry","ids":["run-daily-1800000000"]}'"#)
        ep("POST", "/inbox/restore", "Restore hidden inbox items (ids omitted = all)", params: ["ids?:[string]"], example: "-d '{}'")
        ep("GET", "/inbox", "Inbox: 等你处理 + 变化与结果（与 Agent 窗口收件箱页同源）", example: "…/inbox")
        ep("GET", "/session-archives", "Archived sessions of closed windows (newest first)", example: "…/session-archives")
        ep("POST", "/session-archives/restore", "Restore an archived session into a window (replaces its tabs)", params: ["file:string", "window?:uuid"], example: #"-d '{"file":"archived-…json"}'"#)
        ep("POST", "/session-archives/delete", "Delete an archived session file", params: ["file:string"], example: #"-d '{"file":"archived-…json"}'"#)
        ep("POST", "/tab-groups/delete", "Delete a tab group by name (test cleanup)", params: ["name:string"], example: #"-d '{"name":"…"}'"#)
        ep("POST", "/reading-list/add", "Add item", params: ["title:string", "url:string"], example: #"-d '{"url":"https://a.b"}'"#)
        ep("POST", "/reading-list/remove", "Remove by URL", params: ["url:string"], example: #"-d '{"url":"https://a.b"}'"#)
        ep("POST", "/reading-list/cache", "Cache an item for offline reading (.webarchive; reuses the item's open tab when available)", params: ["url:string"], example: #"-d '{"url":"https://a.b"}'"#)
        ep("POST", "/reading-list/cache-all", "Batch-cache uncached reading-list items offline (v0.9.23 ①-1: concurrency 2, one retry, skips cached/removed/invalid URLs); returns queued count", example: "-d '{}'")
        ep("GET", "/reading-list/cache-status", "Batch offline-cache progress {running, autoCacheOnAdd, progress:{total,done,failed,pending}, caching:[id], failed:[id]}", example: "…/reading-list/cache-status")
        ep("POST", "/settings/reading-list-auto-cache", "Auto-cache new reading-list items on add (persisted in prefs; default off)", params: ["enabled:bool"], example: #"-d '{"enabled":true}'"#)
        ep("POST", "/reading-list/progress", "Set reading progress (0..1) for an item (stamps LWW for sync)", params: ["url:string", "ratio:double"], example: #"-d '{"url":"https://a.b","ratio":0.42}'"#)
        ep("POST", "/reading-list/tags", "Replace an item's tags (comma-separated string or array; stamps LWW for sync)", params: ["url:string", "tags:string|[string]"], example: #"-d '{"url":"https://a.b","tags":"work, reading"}'"#)
        ep("POST", "/json/format", "Format/minify/sort/validate JSON text with the built-in JSON engine (same code path as the viewer and formatJSON tool)", params: ["text:string", "indent?:2|4", "sortKeys?:bool", "minify?:bool", "jsonl?:bool"], example: #"-d '{"text":"{\"a\":1}","sortKeys":true}'"#)
        ep("POST", "/json/validate", "Validate JSON/JSONL text; returns line/column on failure", params: ["text:string", "jsonl?:bool"], example: #"-d '{"text":"{\"a\":}"}'"#)
        ep("POST", "/documents/pdf/compare", "Compare two PDFs: page-by-page text diff (same/changed/added/removed + line diffs + Markdown report, v0.9.25 ⑦-1) and optional rendered-page visual pixel diff (v0.9.28 ⑦-1: visual=true renders pages at 800px on white, reports changedFraction/boxes/status same|changed|added|removed|unavailable|skipped with max 100 pages; visualError on visual-only failure); encrypted PDFs refused", params: ["a:string", "b:string", "ignoreWhitespace?:bool", "ignoreCase?:bool", "visual?:bool (default false)"], example: #"-d '{"a":"/tmp/old.pdf","b":"/tmp/new.pdf","visual":true}'"#)
        ep("POST", "/documents/pptx/crop-image", "Crop a PPTX picture (v0.9.25 ⑦-2): rectangular a:srcRect l/t/r/b fractions 0–0.49 (opposite sums ≤0.98; zero/nil removes crop); in-place save keeps .pptx.bak + zip/readback checks, inPlace=false writes output", params: ["path:string", "slide:int (1-based presentation order)", "imageIndex:int (0-based on that slide)", "crop?:{l,t,r,b}", "inPlace?:bool (default true)", "output?:string"], example: #"-d '{"path":"/tmp/deck.pptx","slide":2,"imageIndex":0,"crop":{"l":0.1,"t":0.05,"r":0.1,"b":0.05}}'"#)
        ep("POST", "/documents/pptx/comments", "Read/add/delete legacy PPTX slide comments (v0.9.27 ⑦-1): p:cmLst + ppt/commentAuthors.xml; add {op:add,text,author?,slide} / delete {op:delete,slide,idx}; in-place saves keep .pptx.bak, inPlace=false writes output; modern threaded comments are rejected without touching the file", params: ["path:string", "slide:int (1-based presentation order)", "op:add|delete", "idx?:int (existing comment id for delete)", "text?:string (add)", "author?:string (add; default Desire User)", "inPlace?:bool (default true)", "output?:string"], example: #"-d '{"path":"/tmp/deck.pptx","slide":1,"op":"add","text":"Tighten this slide","author":"Reviewer"}'"#)
        ep("POST", "/documents/presentation", "Read a .pptx into a Markdown outline (slides, bullets, notes, comments) — same reader as the presentation viewer; returns comments/commentCount/commentsUnsupported", params: ["path:string", "maxSlides?:int", "notes?:bool"], example: #"-d '{"path":"/tmp/deck.pptx"}'"#)
        ep("POST", "/documents/presentation/export", "Write a minimal .pptx from a Markdown outline (# deck title / ## slide title / - bullet / > note) — same writer as the exportPresentation tool; refuses to overwrite", params: ["outline:string", "path:string", "title?:string"], example: #"-d '{"outline":"概览\n- 要点","path":"/tmp/deck.pptx"}'"#)
        ep("POST", "/documents/presentation/reexport", "Re-export a .pptx preserving slide images to a new file (never overwrites)", params: ["path:string", "output:string"], example: #"-d '{"path":"/tmp/deck.pptx","output":"/tmp/deck-out.pptx"}'"#)
        ep("POST", "/documents/presentation/export-pdf", "Render visible slides (text + images, viewer layout) to PDF or self-contained HTML (v0.9.22 ⑦-2; never overwrites)", params: ["path:string", "output:string", "format?:pdf|html", "notes?:bool"], example: #"-d '{"path":"/tmp/deck.pptx","output":"/tmp/deck.pdf"}'"#)
        ep("GET", "/documents/xlsx/conditional", "Conditional-formatting rules of an .xlsx sheet (type/sqref/colors/thresholds/fill)", params: ["path:string", "sheet?:int"], example: "…/documents/xlsx/conditional?path=/tmp/book.xlsx")
        ep("POST", "/documents/email/attachments", "Save attachments of an .eml/.msg/.mbox into a directory (v0.9.23 ⑫-1: sanitized filenames, duplicates get -1/-2, existing files never overwritten; returns name/size/path per attachment)", params: ["path:string", "dir:string (or outputDir/attachmentsDir)"], example: #"-d '{"path":"/tmp/mail.eml","dir":"/tmp/attachments"}'"#)
        ep("POST", "/documents/xlsx/conditional", "Write conditional formatting into an .xlsx (v0.9.23 ⑦-1): add rules (colorScale {sqref, colors[]}; dataBar {sqref, colors:[hex]}; iconSet {sqref, iconSet}; cellIs {sqref, operator, value, fill}; top10 {sqref, rank?, fill}; expression {sqref, formulas:[…], fill}) and/or remove existing rules by index; unknown existing rules are preserved; .bak + zip check; output optional", params: ["path:string", "sheet?:int", "add?:[rule]", "remove?:[int]", "output?:string"], example: #"-d '{"path":"/tmp/book.xlsx","add":[{"type":"cellIs","sqref":"D1:D10","operator":"greaterThan","value":"100","fill":"FFC6EFCE"}]}'"#)
        ep("POST", "/documents/presentation/image-slide", "Append a full-slide PNG/JPEG to a new copy of an existing .pptx; other parts stay byte-identical (never overwrites)", params: ["path:string", "imagePath:string", "output:string"], example: #"-d '{"path":"/tmp/deck.pptx","imagePath":"/tmp/photo.png","output":"/tmp/deck-plus.pptx"}'"#)
        ep("POST", "/documents/presentation/structure", "Slide structure on a COPY of a .pptx: op=reorder|duplicate|delete|hide|show; slides are 1-based presentation order ([from,to] for reorder); duplicates share media and skip notes; never overwrites", params: ["path:string", "output:string", "op:string", "slides?:array"], example: #"-d '{"path":"in.pptx","output":"out.pptx","op":"reorder","slides":[3,1]}'"#)
        ep("POST", "/documents/presentation/replace-image", "Replace one existing slide picture with a PNG/JPEG in a new .pptx; slide XML (xfrm/crop) stays untouched, source is never modified", params: ["path:string", "imagePath:string", "output:string", "slide?:int (default 1)", "picture?:int (0-based, default 0)", "name?:string (picture name instead of index)"], example: #"-d '{"path":"/tmp/deck.pptx","imagePath":"/tmp/logo.png","output":"/tmp/deck-out.pptx","slide":2}'"#)
        ep("GET", "/documents/presentation/theme", "Read a .pptx theme color scheme (dk1/lt1/dk2/lt2/accent1-6, hex)", params: ["path:string"], example: "…/documents/presentation/theme?path=/tmp/deck.pptx")
        ep("POST", "/documents/docx/images", "List a .docx body's embedded pictures in document order (docPr name/alt, media part, EMU size, inline vs floating)", params: ["path:string"], example: #"-d '{"path":"/tmp/report.docx"}'"#)
        ep("POST", "/documents/docx/html", "Render a .docx body through the image-aware viewer pipeline (placeholders → textutil → <img>); no inline images = error", params: ["path:string"], example: #"-d '{"path":"/tmp/report.docx"}'"#)
        ep("POST", "/documents/docx/replace-image", "Replace one embedded picture (1-based document order) in a new .docx: same extension overwrites word/media, a different extension adds media + rel + Content-Type; the source is never modified", params: ["path:string", "imagePath:string", "output:string", "index?:int (default 1)"], example: #"-d '{"path":"/tmp/report.docx","imagePath":"/tmp/new.png","output":"/tmp/report-out.docx","index":1}'"#)
        ep("GET", "/presentation/tables", "List standard PPTX table cells (slide/table/row/col, merged and read-only reasons) — same parser as Edit Text…", params: ["path:string"], example: "…/presentation/tables?path=/tmp/deck.pptx")
        ep("POST", "/presentation/tables/edit", "Edit PPTX table cell text in place: first run rPr and tcPr are kept, merged/nested cells rejected, .bak written before the zip is replaced", params: ["path:string", "edits?:[{slide,table,row,col,value,notes?}]", "slide?:int", "table?:int", "row?:int", "col?:int", "value?:string", "notes?:bool"], example: #"-d '{"path":"/tmp/deck.pptx","slide":1,"table":1,"row":1,"col":1,"value":"42"}'"#)
        ep("GET", "/documents/docx/parts", "List DOCX body/header/footer paragraphs and table cells with stable part ids (body|header1|footer1…), editable/kind/canInsertDelete, read-only reasons, fieldInstruction and isTextBox/textBoxDepth (plain text box paragraphs are editable; anchors/fields stay read-only)", params: ["path:string"], example: "…/documents/docx/parts?path=/tmp/report.docx")
        ep("POST", "/documents/docx/edit", "Edit DOCX paragraph text in an existing part (body/header/footer), a plain text box paragraph, or a table cell ({table,row,col,value}, 1-based); first run formatting is kept, .bak written, zip verified; trackChanges:true writes author-side w:ins/w:del (simple non-textbox text paragraphs only, table cells and text boxes skipped)", params: ["path:string", "edits?:[{part?,paragraph,value}]", "part?:string", "paragraph?:int", "value?:string", "trackChanges?:bool", "author?:string"], example: #"-d '{"path":"/tmp/report.docx","paragraph":1,"value":"ACME","trackChanges":true,"author":"WenQiang"}'"#)
        ep("POST", "/documents/docx/paragraph-ops", "Insert or delete plain top-level body paragraphs in a .docx (v0.9.24 ⑦-2): ops = [{op: insertBefore|insertAfter, paragraph:N, text} | {op: delete, paragraph:N}], 1-based paragraph indexes from /documents/docx/parts, all-or-nothing; inserts copy the anchor paragraph's pPr; fields/content controls/tables/bookmarks/comments are rejected; .bak + zip check", params: ["path:string", "ops:[{op,paragraph,text?}]"], example: #"-d '{"path":"/tmp/report.docx","ops":[{"op":"insertAfter","paragraph":2,"text":"New paragraph"}]}'"#)
        ep("GET", "/documents/docx/revisions", "List DOCX tracked changes (author/date/text/paragraph/simple) and comments (read-only)", params: ["path:string"], example: "…/documents/docx/revisions?path=/tmp/report.docx")
        ep("POST", "/documents/docx/revisions", "Accept/reject simple DOCX tracked changes (action=accept|reject, ids optional = all); .bak + zip check; complex revisions skipped", params: ["path:string", "action:string", "ids?:[string]"], example: #"-d '{"path":"/tmp/report.docx","action":"accept"}'"#)
        ep("POST", "/documents/docx/comment", "Add a DOCX comment anchored to a body paragraph (0-based); writes comments.xml + rels/content types, .bak + zip check", params: ["path:string", "paragraph:int", "text:string", "author?:string"], example: #"-d '{"path":"/tmp/report.docx","paragraph":1,"text":"Check this"}'"#)
        ep("POST", "/documents/docx/format", "Run-level DOCX formatting (v0.9.21 ⑦-2): bold / italic / underline one passage inside a paragraph (1-based; occurrence picks repeats); other runs and rPr attributes are preserved, .bak + zip check", params: ["path:string", "paragraph:int", "text:string", "format:bold|italic|underline", "on?:bool", "occurrence?:int", "part?:string"], example: #"-d '{"path":"/tmp/a.docx","paragraph":2,"text":"重要","format":"bold","on":true}'"#)
        ep("POST", "/documents/docx/comment/delete", "Delete a DOCX comment and its body anchors by id; .bak + zip check", params: ["path:string", "id:int"], example: #"-d '{"path":"/tmp/report.docx","id":1}'"#)
        ep("POST", "/documents/docx/comment/reply", "Reply to an existing DOCX comment (commentsExtended thread); .bak + zip check", params: ["path:string", "commentID:int", "text:string", "author?:string"], example: #"-d '{"path":"/tmp/report.docx","commentID":1,"text":"Agreed"}'"#)
        ep("POST", "/documents/docx/table/edit", "Edit a simple DOCX table structure: insertRow|deleteRow|insertColumn|deleteColumn|merge|split (1-based table/row/col); .bak + zip check, complex tables rejected", params: ["path:string", "table:int", "op:string", "row?:int", "col?:int", "span?:int"], example: #"-d '{\"path\":\"/tmp/report.docx\",\"table\":1,\"op\":\"insertRow\",\"row\":1}'"#)
        ep("GET", "/pdf/form", "Form widgets of the PDF currently open in the workbench (stable id/name/kind/value/page/options/read-only) plus the export values view (radio = selected state name)", example: "…/pdf/form")
        ep("POST", "/pdf/form", "Set a form widget in the open PDF: text/choice by value, checkbox/radio by checked (radio value may match its state name); save=true writes the file (v0.9.6)", params: ["name:string", "value?:string", "checked?:bool", "save?:bool"], example: #"-d '{"name":"agree","checked":true,"save":true}'"#)
        ep("GET", "/pdf/annotations", "List annotations of the PDF open in the workbench (page/type/contents/color/bounds)", example: "…/pdf/annotations")
        ep("POST", "/pdf/annotations", "Add ink or update an annotation color/contents in the open PDF (action=addInk|update)", params: ["action:string", "page?:int", "points?:[[x,y]]", "index?:int", "color?:hex", "contents?:string"], example: #"-d '{"action":"update","index":0,"contents":"check"}'"#)
        ep("POST", "/pdf/flatten", "Export a rasterized flattened copy of the open PDF (annotations baked; text no longer searchable; forms/signatures not flattened). output must differ; confirm:true required", params: ["output:string", "confirm:bool"], example: #"-d '{"output":"/tmp/a-flattened.pdf","confirm":true}'"#)
        ep("POST", "/pdf/redact", "TRUE redaction: rasterize the given page(s) with black boxes (text in those regions is gone); output must be a new file; encrypted/locked/signed refused", params: ["page:int (1-based)", "rects:array of [x,y,w,h] in page points", "output:string"], example: #"-d '{"page":1,"rects":[[100,300,200,40]],"output":"out.pdf"}'"#)
        ep("POST", "/pdf/compress", "Compress a PDF to a new file (v0.9.23 ⑦-2): preset raster150|raster96 (JPEG pages; text becomes image and is no longer searchable) or structure (pages copied, text/vector preserved, limited savings); reports input/output bytes, pages and savedPercent; never overwrites the source", params: ["path:string", "output:string", "preset?:raster150|raster96|structure", "password?:string (encrypted input)"], example: #"-d '{"path":"/tmp/scan.pdf","output":"/tmp/scan-small.pdf","preset":"raster96"}'"#)
        ep("POST", "/pdf/watermark", "Text watermark tiled over pages (rasterized copy, output is a new file)", params: ["text:string", "output:string", "opacity?:double 0-1", "angle?:double", "fontSize?:double", "pages?:array (1-based, omit = all)"], example: #"-d '{"text":"CONFIDENTIAL","output":"out.pdf"}'"#)
        ep("POST", "/pdf/encrypt", "Write an open-password copy (PDFKit encryption; never overwrites; password never logged)", params: ["password:string", "output:string", "confirm:true"], example: #"-d '{"password":"secret","output":"out.pdf","confirm":true}'"#)
        ep("POST", "/pdf/ocr-searchable", "OCR a scanned PDF into a new searchable copy (invisible text layer; encrypted/locked/signed refused; never overwrites)", params: ["path:string", "output:string"], example: #"-d '{"path":"/tmp/scan.pdf","output":"/tmp/scan-searchable.pdf"}'"#)
        ep("POST", "/pdf/form/bulk", "Bulk-fill AcroForm fields from values/json/csv (atomic by default; skipErrors opt-in; no flatten/signature)", params: ["values?:object", "json?:string", "csv?:string", "skipErrors?:bool", "save?:bool"], example: #"-d '{"values":{"name":"Ada","agree":"on"},"save":false}'"#)
        ep("POST", "/pdf/form/flatten", "Export a rasterized copy with form values baked in and widgets removed; encrypted/locked/signed PDFs refused", params: ["output:string", "confirm:bool"], example: #"-d '{"output":"/tmp/a-form-flattened.pdf","confirm":true}'"#)
        ep("POST", "/pdf/form/create", "Add text/checkbox fields to a PDF (new file; rect is 0-1 top-left; encrypted/locked/signed refused)", params: ["path:string", "fields:[{name,type:text|checkbox,page,rect:{x,y,width,height},defaultValue?,checked?}]", "outPath?:string"], example: #"-d '{"path":"/tmp/form.pdf","fields":[{"name":"fullName","type":"text","page":1,"rect":{"x":0.1,"y":0.1,"width":0.4,"height":0.05}}],"outPath":"/tmp/form-filled.pdf"}'"#)
        ep("POST", "/markdown/find", "Find in a saved .md file: count with per-line positions", params: ["path:string", "query:string", "caseSensitive?:bool", "wholeWord?:bool"], example: #"-d '{"path":"/x/a.md","query":"alpha"}'"#)
        ep("POST", "/markdown/replace", "Replace-all in a saved .md file (keeps .bak); returns the count", params: ["path:string", "query:string", "replacement:string", "caseSensitive?:bool"], example: #"-d '{"path":"/x/a.md","query":"alpha","replacement":"beta"}'"#)
        ep("POST", "/markdown/stats", "Markdown word/character/line count (CJK per character, Latin per word)", params: ["path:string", "content?:string"], example: #"-d '{"path":"/x/a.md"}'"#)
            ep("POST", "/markdown/save", "Save a Markdown file through the Markdown workspace writer (atomic UTF-8, previous contents kept as <name>.md.bak) — same path as the editor's Save button", params: ["path:string", "content:string"], example: #"-d '{"path":"/tmp/note.md","content":"hi"}'"#)
        ep("POST", "/markdown/outline", "Parse ATX headings into an outline (level/title/line/anchor; code fences skipped, duplicate anchors suffixed)", params: ["markdown|text:string"], example: "-d '{\"markdown\":\"Title\"}'")
        ep("POST", "/reading-list/summarize", "Batch-summarize saved pages in the background (readURL + bypass model call; summaries land on the items)", params: ["limit?:int", "force?:bool", "urls?:[string]"], example: #"-d '{"limit":5}'"#)
        ep("GET", "/system/integrations", "OS integration permission state (reminders / calendar: granted|denied|restricted|notDetermined; backing: eventkit|file — a --data-dir instance answers from a file stand-in under the data dir and never touches the user's reminders or calendar) — read-only, never prompts", example: "…/system/integrations")
        ep("GET", "/speech", "Text-to-speech state (speaking/paused) — reader TTS, also driven by the readAloud tool", example: "…/speech")
        ep("POST", "/speech/stop", "Stop text-to-speech immediately (automation cleanup)", example: "-d '{}'")
        ep("GET", "/agent/budget", "Conversation token budget (budget/used/state off|within|warning|stopped/stopLevel/percent)", example: "…/agent/budget")
        ep("POST", "/agent/budget", "Set the conversation token budget (0 = off; resets the tier)", params: ["tokens:int"], example: #"-d '{"tokens":50000}'"#)
        ep("GET", "/agent/cost-budget", "Daily/monthly USD budget state: spent, limits, level (ok|warn80|reached), enforce, overrideArmed, blocked, today's alert keys (v0.9.6)", example: "…/agent/cost-budget")
        ep("POST", "/agent/cost-budget", "Set the USD cost budget and optional hard stop (0 = off; enforce defaults off)", params: ["daily?:number", "monthly?:number", "enforce?:bool"], example: #"-d '{"daily":5,"enforce":true}'"#)
        ep("POST", "/agent/cost-budget/override", "Allow exactly one more turn past a reached budget (one-shot; consumed at the next gate)", example: "-d '{}'")
        ep("POST", "/agent/cost-budget/check", "Re-run the turn-end reconciliation now (refresh costs + deliver 80/100% alerts if crossed)", example: "-d '{}'")
        ep("GET", "/sync/devices", "Account devices + per-device pull cursors (live fetch from the sync server)", example: "…/sync/devices")
        ep("GET", "/sync/conflicts", "Recent sync conflicts (entries where the server's LWW copy won; decrypted readable labels)", example: "…/sync/conflicts")
        ep("POST", "/sync/conflicts/resolve", "Resolve one conflict: useLocal=true pushes this Mac's copy again; false keeps the server winner", params: ["id:uuid", "useLocal:bool"], example: #"-d '{"id":"…","useLocal":true}"#)
        ep("POST", "/sync/conflicts/clear", "Clear the conflict-details ledger", example: "-d '{}'")
        ep("GET", "/sync/conflicts/audit", "Conflict-resolution audit: time/domain/label/local-vs-remote/result/device (newest 100)", example: "…/sync/conflicts/audit")
        ep("POST", "/sync/conflicts/audit/clear", "Clear the conflict-resolution audit", example: "-d '{}'")
        ep("GET", "/sync/status", "Cloud sync state (auth / syncing / lastSyncAt / lastError / per-domain cursors + pending tombstones)", example: "…/sync/status")
        ep("GET", "/sync/health", "Same-address duplicate detection for URL domains + per-domain local counts/tombstones/cursor presence (sync integrity, v0.8.65)", example: "…/sync/health")
        ep("POST", "/sync/purge-profile", "Mark every remote item of one profile (bookmarks/history/quick dials scoped domains) deleted; dryRun only counts", params: ["profileID:uuid", "dryRun?:bool"], example: #"-d '{"profileID":"…","dryRun":true}'"#)
        ep("POST", "/sync/now", "Run a full sync cycle (all domains), return resulting status", example: "-d '{}'")
        ep("POST", "/sync/cursors/reset", "E2E: clear per-domain pull cursors so the next cycle fetches a full snapshot", example: "-d '{}'")
        ep("POST", "/sync/dirty/mark-all", "E2E: mark every domain dirty (simulate the first sync after launch)", example: "-d '{}'")
        ep("POST", "/sync/login", "Sign in (then auto-sync at launch + every 5 min)", params: ["username:string", "password:string"], example: #"-d '{"username":"u","password":"p"}'"#)
        ep("POST", "/sync/register", "Create account + sign in", params: ["username:string", "password:string"], example: #"-d '{"username":"u","password":"p"}'"#)
        ep("POST", "/sync/logout", "Sign out on this device (server tokens revoked)", example: "-d '{}'")
        ep("POST", "/sync/server", "Point the sync client at a server base URL (persisted)", params: ["baseURL:string"], example: #"-d '{"baseURL":"http://127.0.0.1:18090"}'"#)
        ep("POST", "/sync/setting", "Write one syncable setting locally (pushed to server on next sync)", params: ["key:string", "string|bool|number:value"], example: #"-d '{"key":"homePage","string":"https://example.com"}'"#)
        ep("POST", "/remote/toggle", "E2E/automation: enable/disable remote control (Mac side)", params: ["enabled:bool"], example: #"-d '{"enabled":true}'"#)
        ep("POST", "/remote/pair", "E2E/automation: start a pairing code on the Mac side", example: "-d '{}'")
        ep("GET", "/remote/sessions-frame", "The remote sessions frame (same builder as the phone's frame; includes per-session unread)", example: "…/remote/sessions-frame")
        ep("POST", "/remote/mark-seen", "Mark a conversation as seen by the phone (same path as the phone's select receipt)", params: ["conversationId:string"], example: #"-d '{"conversationId":"…"}'"#)
        ep("POST", "/remote/dispatch", "E2E: run one decrypted remote inner frame through the dispatcher and return the frames it would push (no relay/network)", params: ["json:string"], example: #"-d '{"json":"{\"t\":\"tabs\"}"}'"#)
        ep("GET", "/remote/board-payload", "The snapshot board payload for a conversation (same builder the remote frame uses)", params: ["conversationId?:string"], example: "…/remote/board-payload")
        ep("POST", "/share-card", "Generate a page share card (first-screen snapshot + title/domain + optional side-model summary) and save it to Downloads", params: ["index?:int (tab; default selected)", "summarize?:bool (default true)"], example: #"-d '{"summarize":false}'"#)
        ep("GET", "/history/archive-search", "Search the full archived browsing history (client-side: pulls the encrypted history domain and decrypts locally; requires sync sign-in)", params: ["q:string", "limit?:int (default 50)"], example: "…/history/archive-search?q=rust")
        ep("GET", "/agent/cost-breakdown", "This conversation's cost broken down by model x category (main/subagent/bypass), plus the AgentUsage total", params: ["window?:string"], example: "…/agent/cost-breakdown")
        ep("GET", "/ai/routing", "Routing state (costAware / providerKind / lockedToCloud / lastProviderUsed)", example: "…/ai/routing")
        ep("POST", "/ai/routing", "Enable/disable cost-aware routing (existing RoutingProvider: simple text turns prefer on-device/Ollama)", params: ["enabled:bool"], example: "-d '{\"enabled\":true}'")
        ep("POST", "/agent/daily-brief", "Run the daily brief now (today's conversations/usage/inbox/memory → session note + routine notification; toBoard=true also puts it on the whiteboard)", params: ["toBoard?:bool"], example: "-d '{}'")
        ep("POST", "/selection/assist", "Run the selection in-place card once (side-model streaming; no conversation messages created)", params: ["text:string", "mode?:auto|explain|translate|dictionary"], example: #"-d '{"text":"serendipity"}'"#)
        ep("POST", "/selection/rewrite", "Rewrite the current editable selection and optionally write it back (contenteditable / textarea / input[type=text] only; password, payment, OTP and read-only targets are rejected)", params: ["instruction?:string", "preset?:shorter|formal|casual|polish", "applyText?:string (skip the model; automation)", "apply?:bool", "anchor?:object (reuse a preview anchor)", "index?:int"], example: #"-d '{"preset":"shorter","apply":true}'"#)
        ep("POST", "/selection/undo", "Undo the last in-place rewrite on the current tab (rejected after navigation or if the page changed the text)", params: ["index?:int"], example: "-d '{}'")
        ep("GET", "/board/gallery", "Whiteboard template gallery index (community)", params: ["baseURL?:string (default https://desire.mankong.icu/gallery/; E2E uses a fixture)"], example: "…/board/gallery")
        ep("POST", "/board/gallery/import", "Import a community template into the whiteboard", params: ["id:string", "mode?:auto|append|replace (auto = set when empty else append)", "baseURL?:string", "conversationId?:uuid"], example: #"-d '{"id":"swot"}'"#)
        ep("GET", "/remote/status", "E2E/automation: remote state incl. active pairing code + session key + this Mac's device id (LOCAL DEV BRIDGE ONLY — never expose beyond localhost)", example: "…/remote/status")
        ep("GET", "/remote/blobs", "File relay state: queued / busy / received ids / last error / recently landed files", example: "…/remote/blobs")
        ep("POST", "/artifacts/register", "Register a finished file or folder as a job artifact (same path as Agent writeFile; shows up in the artifact index and the remote artifacts frame)", params: ["path:string", "title?:string", "kind?:string (JobRecord.Kind, default other)"], example: #"-d '{"path":"/tmp/report.pdf","title":"Report"}'"#)
        ep("POST", "/remote/blobs/poll", "Run one catch-up poll of pending blobs now (same path as the 30s timer)", example: "-d '{}'")
        ep("POST", "/remote/send-inner", "E2E: push one inner frame for real (encrypted, through the relay) — used to exercise the frame budget guard", params: ["json:string"], example: #"-d '{"json":"{\"t\":\"ping\"}"}'"#)
        ep("POST", "/sync/domain", "Enable/disable a sync category (any SyncDomain raw value; passwords / payment_cards are off by default and bypass the settings confirmation here)", params: ["domain:string (bookmarks|quickdials|reading_list|keyboard_shortcuts|settings|…|passwords|payment_cards)", "enabled:bool"], example: #"-d '{"domain":"quickdials","enabled":false}'"#)
        ep("GET", "/search-history", "Recent search queries", params: ["count?:int"], example: "…/search-history?count=5")
        ep("POST", "/search-history/add", "Record a search", params: ["query:string", "engine?:string"], example: #"-d '{"query":"weather"}'"#)
        ep("POST", "/search-history/clear", "Clear search history", example: "-d '{}'")
        ep("GET", "/quickdial", "New-tab quick dial", example: "…/quickdial")
        ep("POST", "/quickdial/add", "Add dial", params: ["title:string", "url:string"], example: #"-d '{"title":"X","url":"https://a.b"}'"#)
        ep("POST", "/quickdial/delete", "Delete by URL", params: ["url:string"], example: #"-d '{"url":"https://a.b"}'"#)
        ep("GET", "/site-settings", "Per-host zoom/darkMode/blockedSelectors/mute/autoBilingual/fonts(textScale)", params: ["host:string"], example: "…/site-settings?host=example.com")
        ep("POST", "/site-settings/auto-bilingual", "Toggle automatic AI bilingual translation for a site", params: ["host:string", "enabled:bool"], example: #"-d '{"host":"example.com","enabled":true}'"#)
        ep("POST", "/site-settings/darkmode", "Set per-host dark mode", params: ["host:string", "enabled:bool"], example: #"-d '{"host":"example.com","enabled":true}'"#)
        ep("POST", "/site-settings/javascript", "Per-site JavaScript: {enabled:bool} or {follow:true} (v0.8.95)", params: ["host:string", "enabled?:bool", "follow?:bool"], example: #"-d '{"host":"example.com","enabled":false}'"#)
        ep("GET", "/settings/proxy", "In-app proxy state (v0.8.95): enabled/kind/host/port/valid", example: "…/settings/proxy")
        ep("POST", "/settings/proxy", "Set the in-app proxy (web stores + URLSession + ffmpeg); LAN remote control stays direct", params: ["enabled:bool", "kind?:http|socks5", "host?:string", "port?:int", "username?:string", "password?:string (Keychain)"], example: #"-d '{"enabled":true,"kind":"http","host":"127.0.0.1","port":10809}'"#)
        ep("GET", "/settings/gpc", "Global Privacy Control signal state (v0.8.95)", example: "…/settings/gpc")
        ep("POST", "/settings/gpc", "Turn the Global Privacy Control signal on/off (applies to new tabs)", params: ["enabled:bool"], example: #"-d '{"enabled":true}'"#)
        ep("GET", "/settings/popup-block", "Block-pop-ups setting (v0.9.21 ①-1): engine blocks window.open without a user gesture; default off", example: "…/settings/popup-block")
        ep("POST", "/settings/popup-block", "Turn block-pop-ups on/off (applies to open tabs immediately)", params: ["enabled:bool"], example: #"-d '{"enabled":true}'"#)
        ep("GET", "/settings/smooth-scroll", "Smooth scrolling setting (v0.9.24 ①-2): enabled + durationMs (applies to newly opened tabs)", example: "…/settings/smooth-scroll")
        ep("POST", "/settings/smooth-scroll", "Set smooth scrolling (enabled, durationMs 120–800; persisted)", params: ["enabled?:bool", "durationMs?:int"], example: #"-d '{"enabled":true,"durationMs":280}'"#)
        ep("GET", "/settings/background-limits", "Background job time limits (v0.9.24 ④-2): inactivity/hard wall-clock/approval seconds, ranges and defaults", example: "…/settings/background-limits")
        ep("POST", "/settings/background-limits", "Set background job time limits (seconds; validated; applies to new runs)", params: ["inactivitySeconds?:int", "hardMaxSeconds?:int", "approvalSeconds?:int"], example: #"-d '{"inactivitySeconds":600,"hardMaxSeconds":14400}'"#)
        ep("GET", "/settings/mouse-gestures", "Mouse gesture settings (v0.9.24 ①-1): enabled flags, trail→action mapping, known actions/defaults, how many tabs have super-drag wired", example: "…/settings/mouse-gestures")
        ep("POST", "/settings/mouse-gestures", "Update mouse gesture settings: mapping (trail→action; validated), gestureEnabled, superDragEnabled (v0.9.24 ①-1)", params: ["mapping?:object", "gestureEnabled?:bool", "superDragEnabled?:bool"], example: #"-d '{"mapping":{"l":"back","r":"forward","du":"scroll-bottom"}}'"#)
        ep("GET", "/settings/sites", "Site settings overview (v0.9.25 ①-1): all hosts with per-site overrides across browsing settings, Agent preferences, permissions and site-memory-disabled; optional ?q= filter", example: "…/settings/sites")
        ep("POST", "/settings/sites/clear", "Clear per-site overrides ({host} for one site, omit host for all); cookies/storage/bookmarks/history are untouched (v0.9.25 ①-1)", params: ["host?:string"], example: #"-d '{"host":"example.com"}'"#)
        ep("POST", "/diag/mouse-gesture", "E2E: run a gesture trail through MouseGestureStore.performGesture and return the action id (v0.9.24 ①-1)", params: ["trail:string"], example: #"-d '{"trail":"l"}'"#)
        ep("GET", "/popups/blocked", "Pop-ups blocked on this page (v0.9.21 ①-1): count since the last navigation + the policy in effect for the page host", params: ["index?:int"], example: "…/popups/blocked?index=0")
        ep("POST", "/popups/allow", "Always allow pop-ups for a host (site rule allow — overrides block-pop-ups; takes effect without a reload)", params: ["host:string"], example: #"-d '{"host":"example.com"}'"#)
        ep("POST", "/site-settings/zoom", "Set per-host zoom", params: ["host:string", "zoom:double"], example: #"-d '{"host":"example.com","zoom":1.5}'"#)
        ep("POST", "/site-settings/font", "Per-site fonts: minFontSize (0=off), textScale (75-200, 100=off), fontFamily (''=off), null/omitted=leave unchanged, textScale null=follow default; re-injects immediately", params: ["host", "minFontSize?", "textScale?", "fontFamily?"], example: #"-d '{"host":"a.b","minFontSize":16,"textScale":150}'"#)
        ep("POST", "/site-settings/autoplay", "Per-site auto-play override: mode allow|block|follow (follow = global / video-site default). Takes effect on the next webview (new tab).", params: ["host:string", "mode:string"], example: #"-d '{"host":"www.youtube.com","mode":"block"}'"#)
        ep("POST", "/site-settings/mute", "Per-site mute: pages on this host load muted (and the active tab is muted now)", params: ["host:string", "enabled:bool"], example: #"-d '{"host":"a.b","enabled":true}'"#)
        ep("POST", "/site-settings/adblock", "Per-site ad/tracker blocking exemption (v0.9.19): true pauses both rule lists for this host on the next document commit", params: ["host:string", "exempt:bool"], example: #"-d '{"host":"a.b","exempt":true}'"#)
        ep("GET", "/site-settings/adblock/status", "Last exemption application observed for a host (diagnostics: exempt + timestamp; null = not applied yet)", params: ["host:string"], example: "…/site-settings/adblock/status?host=a.b")
        ep("GET", "/site-agent-prefs", "Per-site agent stance: autoOperate / requireConfirmation / alwaysIsolate", example: "…/site-agent-prefs")
        ep("POST", "/site-agent-prefs", "Update one host's agent stance (omitted flags unchanged; turning everything off deletes the record)", params: ["host:string", "autoOperate?:bool", "requireConfirmation?:bool", "alwaysIsolate?:bool"], example: #"-d '{"host":"a.b","autoOperate":true}'"#)
        ep("POST", "/site-agent-prefs/remove", "Forget one host's agent stance", params: ["host:string"], example: #"-d '{"host":"a.b"}'"#)
        ep("POST", "/site-settings/clear", "Clear all per-site UI overrides (zoom/dark/auto-play/fonts; blocked rules untouched) and re-apply to the active tab", params: ["host:string"], example: #"-d '{"host":"a.b"}'"#)
        ep("GET", "/agent/weekly-digest", "Weekly report state (enabled/weekday/hour/due/lastDeliveredAt/lastText)", example: "…/agent/weekly-digest")
        ep("POST", "/agent/weekly-digest", "Weekly report actions: run-now (templated digest → session note + routine notification) / run-pipeline (digest → seed weekly board template → append digest block → optional Notes write) / enable / disable", params: ["action", "writeToNotes?:bool (run-pipeline)", "conversationId?:uuid (run-pipeline; default = delivery target)"], example: #"-d '{"action":"run-pipeline"}'"#)
        ep("GET", "/agent/rule-draft", "Derive Output-Rule drafts from a trace turn's failure/slow patterns (templated, no model call)", params: ["conversation?:uuid", "turn?:int (default last)"], example: "…/agent/rule-draft")
        ep("GET", "/agent/find", "Find messages in the live conversation (v0.9.25 ②-2: substring or regex, whole-word, case-sensitive, optional field filter; fields: content/reasoning/quoted/toolCall/toolResult; returns ids + hits with field/snippet)", params: ["q:string", "window?:string", "mode?:substring|regex", "wholeWord?:bool", "caseSensitive?:bool", "fields?:comma list"], example: "…/agent/find?q=deploy&mode=regex")
        ep("GET", "/agent/archive", "Browse archived turns of the live/selected conversation (v0.9.27 ②-1): count/stats/messages (latest 200, previews truncated to 200 chars); q filters content/reasoning/tool name+args", params: ["window?:string", "q?:string"], example: "…/agent/archive?q=deploy")
        ep("POST", "/agent/archive/restore", "Merge archived turns back into the current conversation (backup written to .archive.json.bak first; archive removed)", params: ["window?:string"], example: "-d '{}'")
        ep("POST", "/agent/archive/clear", "Clear the archived turns of the current conversation (keeps .archive.json.bak backup)", params: ["window?:string"], example: "-d '{}'")
        ep("POST", "/memory/checkup", "Run a memory checkup now: merge near-duplicates (0.9 threshold), retire stale facts, report pending conflicts. Removed originals archived", example: "-d '{}'")
        ep("GET", "/memory/conflicts", "Pending memory-conflict reviews (approximate relatedness; queue from auto-extraction)", example: "…/memory/conflicts")
        ep("GET", "/memory/site", "Per-site agent-memory switch (v0.9.7): ?host=example.com", example: "…/memory/site?host=example.com")
        ep("POST", "/memory/site", "Disable/enable agent memory for a host (site-scoped facts are not injected while off)", params: ["host:string", "disabled:bool"], example: #"-d '{"host":"example.com","disabled":true}'"#)
        ep("POST", "/memory/forget-site", "Preview or delete site-scoped memory for a host (global facts untouched); confirm:true required to delete", params: ["host:string", "confirm?:bool"], example: #"-d '{"host":"example.com","confirm":false}'"#)
        ep("POST", "/memory/conflicts/resolve", "Resolve a conflict: resolution=keepNew|keepOld|keepBoth|merge; factID (review) or newText (manual)", params: ["factID?/newText?", "relatedIDs:[uuid]", "resolution", "mergedText?"], example: #"-d '{"newText":"…","relatedIDs":["…"],"resolution":"merge"}'"#)
        ep("GET", "/skills/candidates", "Skill candidate inbox: kind=draft (distilled from successful long runs) or kind=patch (targeted correction to an existing skill, with find/replace/reason); all waiting for user adoption", example: "…/skills/candidates")
        ep("GET", "/skills/scoped-tools", "Which tool definitions a direct-hit turn of this skill would send: declared/mentioned/history sources, the resulting set, and whether slimming applies", params: ["name:string"], example: "…/skills/scoped-tools?name=my-skill")
        ep("POST", "/skills/candidates/adopt", "Adopt one candidate by id: draft → written as a new skill; patch → applied in place to the named skill with the previous version backed up under skill-backups/", params: ["id:uuid"], example: #"-d '{"id":"…"}'"#)
        ep("POST", "/skills/candidates/discard", "Dismiss one candidate by id", params: ["id:uuid"], example: #"-d '{"id":"…"}'"#)
        ep("GET", "/skills/versions", "Skill version history (v0.9.25 ②-1): snapshots newest first (kept latest 10), current flag", params: ["name:string"], example: "…/skills/versions?name=my-skill")
        ep("GET", "/skills/versions/diff", "Line diff between a saved skill version and the current SKILL.md", params: ["name:string", "id:string"], example: "…/skills/versions/diff?name=my-skill&id=20261215-010203-456.md")
        ep("POST", "/skills/versions/restore", "Restore a skill version (backs up current first, reloads skills; directory skills touch SKILL.md only)", params: ["name:string", "id:string"], example: #"-d '{"name":"my-skill","id":"20261215-010203-456.md"}'"#)
        ep("POST", "/skills/versions/snapshot", "Snapshot the current skill content now (history/E2E helper)", params: ["name:string"], example: #"-d '{"name":"my-skill"}'"#)
        ep("POST", "/skills/distill", "Distill a SKILL.md draft from the live conversation (one bypass model call); save=true writes it", params: ["save?:bool", "window?:string"], example: #"-d '{"save":true}'"#)
        ep("GET", "/skills/files", "Every file under the skills directory as a relative path (same set the skills sync domain collects)", example: "…/skills/files")
        ep("GET", "/skills/file", "Read one file under the skills directory by relative path (text as content, otherwise base64)", params: ["path:string"], example: "…/skills/file?path=my-skill/SKILL.md")
        ep("POST", "/skills/file/write", "Write a text file under the skills directory (relative path) and reload skills", params: ["path:string", "content:string"], example: #"-d '{"path":"my-skill/notes.md","content":"…"}'"#)
        ep("POST", "/skills/file/delete", "Delete one file under the skills directory by relative path", params: ["path:string"], example: #"-d '{"path":"my-skill/notes.md"}'"#)
        ep("GET", "/search-engines", "Custom search engines (id/name/searchURL/suggestionURL/keyword)", example: "…/search-engines")
        ep("POST", "/search-engines/add", "Add a custom search engine", params: ["name:string", "searchURL:string", "suggestionURL?:string", "keyword?:string"], example: #"-d '{"name":"GitHub","searchURL":"https://github.com/search?q=%s","keyword":"gh"}'"#)
        ep("POST", "/search-engines/remove", "Remove a custom search engine by id; ok=false when it was already gone", params: ["id:uuid"], example: #"-d '{"id":"…"}'"#)
        ep("POST", "/skills/export", "Export a skill as a .skill package (zip) or single .md to a local path", params: ["name:string", "to:string"], example: #"-d '{"name":"my-skill","to":"/tmp/my.skill"}'"#)
        ep("GET", "/palette", "Command-palette mixed search (commands/tabs/bookmarks/history/conversations, grouped + per-source totals)", params: ["q:string"], example: "…/palette?q=book")
        ep("GET", "/bilingual", "Bilingual reading state for the active tab (on/running/done/total/error)", example: "…/bilingual")
        ep("POST", "/bilingual", "Toggle bilingual reading (AI translations inserted under each paragraph)", params: ["on:bool", "index?:int"], example: #"-d '{"on":true}'"#)
        ep("POST", "/bilingual/save-book", "Save the active tab's translated bilingual pairs as a book in the library (HTML offline book)", params: ["index?:int"], example: #"-d '{}'"#)
        ep("GET", "/elements", "Element-blocker rules", example: "…/elements")
        ep("POST", "/elements/add", "Hide matching CSS on matching hosts", params: ["selector:string", "pattern:string"], example: #"-d '{"selector":"nav","pattern":"example.com"}'"#)
        ep("POST", "/elements/remove", "Remove rule", params: ["selector:string", "pattern:string"], example: "-d '{…}'")
        ep("POST", "/tabs/pin", "Pin/unpin", params: ["index?:int", "pinned?:bool"], example: #"-d '{"index":0,"pinned":true}'"#)
        ep("POST", "/tabs/suspend", "Suspend or restore one tab (restore-safety loops; refuses the selected tab)", params: ["index?:int", "id?:string", "action?:suspend|unsuspend"], example: #"-d '{"index":1,"action":"suspend"}'"#)
        ep("GET", "/frames", "Sub-frames of the selected tab as the listFrames tool sees them (index/url/sameOrigin/declared)", example: "…/frames")
        ep("GET", "/tabs/resources", "Tab resource overview: per-site counts, suspended/audio state, duplicate URL groups", example: "…/tabs/resources")
        ep("POST", "/tabs/resources/action", "Tab resource action: suspendBackground | closeDuplicates | closeHost (host) | closeOthers | closeLeft | closeRight (index? = target tab)", params: ["action:string", "host?:string", "index?:int"], example: #"-d '{"action":"closeDuplicates"}'"#)
        ep("GET", "/tabs/links", "All tab links as a Markdown list or plain URLs (skips blank/new-tab pages)", params: ["format?:string (markdown|plain)"], example: "…/tabs/links?format=markdown")
        ep("POST", "/windows/focus", "Bring a browser window to the front", params: ["window:string (8-char session id or full session-<uuid>)"], example: #"-d '{"window":"8E6AEA63"}'"#)
        ep("POST", "/windows/move-tab", "Move a tab between windows (same semantics as drag)", params: ["to:string", "from?:string", "index?:int", "tabId?:string", "targetIndex?:int"], example: #"-d '{"to":"8E6AEA63"}'"#)
        ep("POST", "/windows/organize", "Organize tabs across windows: mergeAll | dedupe | onlyHost (host) | splitBySite", params: ["mode:string", "host?:string", "from?:string"], example: #"-d '{"mode":"mergeAll"}'"#)
        ep("GET", "/tabgroups", "Tab groups", example: "…/tabgroups")
        ep("POST", "/tabgroups/create", "Create group (optionally absorb tab)", params: ["name:string", "index?:int"], example: #"-d '{"name":"Work","index":1}'"#)
        ep("POST", "/tabgroups/collapse", "Collapse/expand", params: ["name:string", "collapsed?:bool"], example: "-d '{\"name\":\"Work\"}'")
        ep("POST", "/tabgroups/color", "Recolor a tab group (0-based palette index)", params: ["name:string", "colorIndex:int"], example: "-d '{\"name\":\"Work\",\"colorIndex\":3}'")
        ep("POST", "/tabgroups/add", "Add a tab (by index) to a group", params: ["name:string", "index:int"], example: "-d '{\"name\":\"Work\",\"index\":1}'")
        ep("POST", "/tabgroups/delete", "Delete group (tabs survive)", params: ["name:string"], example: "-d '{\"name\":\"Work\"}'")
        ep("POST", "/tabgroups/organize", "Group ungrouped tabs of the active window by site (>=3 tabs/site)", example: "-d '{}'")
        ep("POST", "/tabgroups/undo", "Undo the last organize", example: "-d '{}'")
        ep("GET", "/downloads/dangerous", "Pending dangerous-download confirmation (bar)", example: "…/downloads/dangerous")
        ep("POST", "/downloads/dangerous/resolve", "Resolve the confirmation (allow=true reloads the URL as a download)", params: ["allow:bool"], example: "-d '{\"allow\":true}'")
        ep("GET", "/plugins", "User plugin (userscript) list", example: "…/plugins")
        ep("POST", "/plugins/options", "Open an extension's options page in its own window", params: ["id:uuid"], example: #"-d '{"id":"<uuid>"}'"#)
        ep("POST", "/plugins/command", "Dispatch a declared extension command to its background (commands.onCommand); only names in the manifest are accepted", params: ["id:uuid", "command:string"], example: #"-d '{"id":"<uuid>","command":"toggle"}'"#)
        ep("GET", "/webext/debug", "ExtensionEventHub listener count + tab listener flags", example: "…/webext/debug")
        ep("POST", "/webext/fire", "Manually fire an extension tab event (diagnostics)", params: ["event:string"], example: "-d '{\"event\":\"tabs.onActivated\"}'")
        ep("POST", "/webext/eval", "Run JS in the ISOLATED extension world of the selected tab (sees browser.*; /execute cannot)", params: ["js:string"], example: "-d '{\"js\":\"typeof browser\"}'")
        ep("GET", "/webext/native-hosts", "Discovered native messaging hosts (no executable paths)", example: "…/webext/native-hosts")
        ep("POST", "/webext/native/install", "Register a local native host manifest (.json; absolute executable path)", params: ["path:string"], example: "-d '{\"path\":\"/tmp/host.json\"}'")
        ep("POST", "/plugins/add", "Create a userscript plugin (runs in the isolated extension world with browser.* API)", params: ["name:string", "js:string", "patterns?:array", "runAt?:string(document_start|document_end|document_idle)", "pinned?:bool", "icon?:string(sf-symbol)", "background?:string(background script source)"], example: "-d '{\"name\":\"t\",\"js\":\"console.log(1)\",\"patterns\":[\"*://127.0.0.1/*\"]}'")
        ep("POST", "/plugins/pin", "Pin/unpin a plugin to the toolbar", params: ["id:string", "pinned:bool"], example: "-d '{\"id\":\"<uuid>\",\"pinned\":true}'")
        ep("POST", "/plugins/bg-eval", "Evaluate JS in a plugin's background webview (debugging/E2E)", params: ["id:string", "js:string"], example: "-d '{\"id\":\"<uuid>\",\"js\":\"window.__bgLog\"}'")
        ep("GET", "/plugins/dnr", "Plugin declarativeNetRequest diagnostics (rule counts per store + dropped rules)", params: ["id:string"], example: "…/plugins/dnr?id=<uuid>")
        ep("POST", "/plugins/setEnabled", "Enable/disable a plugin (hot-plugs its declarativeNetRequest rules and syncs the built-in ad guard to the settings layer)", params: ["id:string", "enabled:bool"], example: #"-d '{"id":"<uuid>","enabled":false}'"#)
        ep("POST", "/plugins/install-msex", "Install a .msex package (manifest v3 subset: content_scripts + popup)", params: ["path:string", "sha256?:string(expected package hash)", "trust?:bool(default true; false = reject changed updates without signature)", "source?:string"], example: "-d '{\"path\":\"/tmp/demo.msex\"}'")
        ep("GET", "/plugins/catalog", "Extension catalog (user catalog in <data-dir>/Plugins/catalog.json, else bundled)", example: "…/plugins/catalog")
        ep("POST", "/plugins/catalog/install", "Install a catalog entry by name+version (verifies checksum; remote entries must be signed)", params: ["name:string", "version?:string"], example: "-d '{\"name\":\"Page Word Count\"}'")
        ep("POST", "/mail/compose", "Open a system mail draft (never sends): recipients/subject/body/attachments; dryRun previews the mailto link", params: ["to?:string", "cc?:string", "bcc?:string", "subject?:string", "body:string", "attachments?:array|string", "dryRun?:bool"], example: "-d '{\"to\":\"a@example.com\",\"subject\":\"Hi\",\"body\":\"Hello\",\"dryRun\":true}'")
        ep("POST", "/plugins/remove", "Remove a plugin", params: ["id:string"], example: "-d '{\"id\":\"<uuid>\"}'")
        ep("GET", "/passwords", "Password metadata + pendingSave (never secrets)", example: "…/passwords")
        ep("POST", "/passwords/add", "Seed a credential (domain/username/password)", params: ["domain:string", "username:string", "password:string"], example: "-d '{\"domain\":\"example.com\",\"username\":\"u\",\"password\":\"p\"}'")
        ep("POST", "/passwords/import", "Import CSV (Chrome format) into the store", params: ["csv:string"], example: "-d '{\"csv\":\"name,url,username,password\\n…\"}'")
        ep("POST", "/passwords/resolve", "Resolve save/update-password prompt", params: ["save:bool"], example: "-d '{\"save\":true}'")
        ep("POST", "/passwords/delete", "Delete credentials for a domain (optional username = one account)", params: ["domain:string", "username?:string"], example: "-d '{\"domain\":\"example.com\",\"username\":\"u\"}'")
        ep("POST", "/passwords/update", "Edit a stored credential in place (domain/username/password)", params: ["domain:string", "username:string", "newDomain?:string", "newUsername?:string", "newPassword?:string"], example: "-d '{\"domain\":\"a.com\",\"username\":\"u\",\"newPassword\":\"x\"}'")
        ep("POST", "/passwords/verify", "Does a stored credential equal the given password? Boolean only — never returns the stored value", params: ["domain:string", "username:string", "password:string"], example: "-d '{\"domain\":\"a.com\",\"username\":\"u\",\"password\":\"x\"}'")
        ep("POST", "/passwords/health", "Local weak/reused/stale report (reads the keychain once — explicit action)", example: "-d '{}'")
        ep("POST", "/passwords/health/mute", "Mark a health finding handled (forever) or snooze it; clear=true restores it", params: ["id:uuid", "days?:int", "clear?:bool"], example: #"-d '{"id":"…","days":30}'"#)
        ep("POST", "/passwords/archive/export", "Encrypted password archive (base64) — explicit export, reads all secrets", params: ["password:string"], example: #"-d '{"password":"archive-pass"}'"#)
        ep("POST", "/passwords/archive/import", "Import an encrypted password archive (base64); existing site+username entries are kept", params: ["data:string", "password:string"], example: #"-d '{"data":"…","password":"archive-pass"}'"#)
        ep("GET", "/payment-cards", "Payment card metadata (brand/last4/expiry; never the number)", example: "…/payment-cards")
        ep("POST", "/payment-cards/add", "Add a payment card (number goes to the keychain; CVV is never accepted)", params: ["label?:string", "holder:string", "number:string", "month:int", "year:int"], example: #"-d '{"holder":"A","number":"4242424242424242","month":12,"year":2030}'"#)
        ep("POST", "/payment-cards/update", "Edit a card (number omitted/empty keeps the current number)", params: ["id:uuid", "label?:string", "holder?:string", "number?:string", "month?:int", "year?:int"], example: #"-d '{"id":"…","label":"Travel"}'"#)
        ep("POST", "/payment-cards/delete", "Delete a payment card by id", params: ["id:uuid"], example: #"-d '{"id":"…"}'"#)
        ep("POST", "/payment-cards/verify", "Does a stored card number equal the given digits? Boolean only — never returns the number", params: ["id:uuid", "number:string"], example: #"-d '{"id":"…","number":"4111…"}'"#)
        ep("POST", "/payment-cards/import-csv", "Import payment cards from a local CSV (header row; CVV columns ignored); returns counts/issues, never card numbers", params: ["path:string"], example: #"-d '{"path":"/tmp/cards.csv"}'"#)
        ep("GET", "/autofill/profiles", "Address profiles: the working copy plus saved ones (id/label/summary)", example: "…/autofill/profiles")
        ep("POST", "/autofill/import-csv", "Import address profiles from a local CSV (one profile per row); returns counts/issues", params: ["path:string"], example: #"-d '{"path":"/tmp/addresses.csv"}'"#)
        ep("POST", "/autofill/save-current", "Save the working address profile into the library (upsert by id)", example: "-d '{}'")
        ep("POST", "/autofill/new", "Start a blank working profile (save it to add to the library)", example: "-d '{}'")
        ep("POST", "/autofill/load", "Load a saved profile into the working copy", params: ["id:uuid"], example: "-d '{\"id\":\"…\"}'")
        ep("POST", "/autofill/delete", "Delete a saved profile", params: ["id:uuid"], example: "-d '{\"id\":\"…\"}'")
        ep("POST", "/translate/text", "One-shot text translation through the bypass profile (streams internally; nothing is written to the chat)", params: ["text:string"], example: #"-d '{"text":"hello world"}'"#)
        ep("POST", "/translate/system", "Start on-device whole-page translation (Apple Translation; zero tokens) — no-op toggle when already on with the same mode", params: ["index?:int", "mode?:replace|interlinear"], example: #"-d '{"mode":"replace"}'"#)
        ep("POST", "/translate/stop", "Stop on-device page translation and restore the original text", params: ["index?:int"], example: "-d '{}'")
        ep("GET", "/translate/state", "On-device translation status (running/done/total/error/source→target/cache hits)", example: "-d ''")
        ep("POST", "/translate/mock", "DEBUG-only fake on-device translator for E2E (does not call Apple Translation)", params: ["enabled?:bool"], example: "-d '{\"enabled\":true}'")
        ep("POST", "/translate/ondevice", "Translate one text on-device (Apple Translation; zero tokens) with glossary protection", params: ["text:string", "target?:bcp47"], example: #"-d '{"text":"hello world"}'"#)
        ep("POST", "/translate/document", "Start a background document translation job (txt/md/html/pdf/epub → Markdown) and return its id", params: ["path:string", "output?:string", "target?:bcp47"], example: #"-d '{"path":"/tmp/a.md"}'"#)
        ep("GET", "/translate/jobs", "List document translation jobs (status/progress/output)", example: "-d ''")
        ep("POST", "/autofill/fill", "Fill the page form with a profile (defaults to the working copy; only empty fields)", params: ["index?:int", "profileID?:uuid"], example: "-d '{}'")
        ep("POST", "/autofill/update", "Update fields of the working address profile (any subset)", params: ["label?/givenName?/familyName?/email?/phone?/organization?/streetAddress?/city?/state?/zipCode?/country?"], example: "-d '{\"givenName\":\"Ada\",\"email\":\"a@example.com\"}'")
        ep("POST", "/passwords/breach-check", "HIBP k-anonymous breach check: only 5-char SHA-1 prefixes leave the Mac. endpoint is for tests", params: ["endpoint?:string"], example: "-d '{}'")
        ep("GET", "/feeds", "RSS subscriptions (url/title/unread)", example: "…/feeds")
        ep("POST", "/feeds/subscribe", "Subscribe to a feed URL (debug/E2E; no fetch)", params: ["url:string", "title?:string"], example: #"-d '{"url":"https://example.com/feed.xml","title":"Example"}'"#)
        ep("POST", "/feeds/refresh", "Refresh one subscribed feed now (debug/E2E): returns how many new items appeared", params: ["url:string"], example: #"-d '{"url":"https://example.com/feed.xml"}'"#)
        ep("GET", "/import/browsers", "Detected Chrome/Edge/Brave/Arc/Safari profiles with bookmarks/history paths", example: "…/import/browsers")
        ep("POST", "/import/preview", "Preview a browser profile (path = profile folder or data file): bookmark/history counts, settings, warnings", params: ["path:string"], example: "-d '{\"path\":\"/Users/me/Library/Application Support/Google/Chrome/Default\"}'")
        ep("POST", "/import/run", "Import from a browser profile (bookmarks/history/settings booleans, default all). Password import stays CSV-only.", params: ["path:string", "bookmarks?:bool", "history?:bool", "settings?:bool"], example: "-d '{\"path\":\"…/Default\",\"bookmarks\":true,\"history\":true}'")
        ep("GET", "/webapps", "Installed web apps (App Mode) with id/name/url/shareSession", example: "…/webapps")
        ep("POST", "/webapps/add", "Install a URL as a Web App (no window opened via bridge)", params: ["url:string", "name?:string", "shareSession?:bool"], example: "-d '{\"url\":\"https://example.com\",\"name\":\"Example\"}'")
        ep("GET", "/webapps/manifest", "Discover and parse the page's web app manifest (name/start_url/scope/display/colors/icons); optional url, defaults to the active tab", params: ["url?:string"], example: "…/webapps/manifest")
        ep("POST", "/webapps/install", "Install a Web App from its manifest (name/start_url/scope/display/icon); no window opened via bridge", params: ["url?:string", "name?:string", "shareSession?:bool", "addToLaunchpad?:bool"], example: #"-d '{"url":"https://example.com/app"}'"#)
        ep("POST", "/webapps/delete", "Uninstall a Web App by id (clears its isolated data store)", params: ["id:uuid"], example: "-d '{\"id\":\"<uuid>\"}'")
        ep("POST", "/webapps/launcher", "Install or remove the Launchpad launcher .app for a web app (v0.8.95; hermetic instances write under <dataDir>/Launchers)", params: ["id:uuid", "action?:install|remove"], example: "-d '{\"id\":\"<uuid>\",\"action\":\"install\"}'")
        ep("GET", "/webapps/window", "Web app window state: open/url/title/frame (v0.8.96; the app window's webview is registered weakly)", params: ["id:uuid"], example: "…/webapps/window?id=<uuid>")
        ep("POST", "/webapps/eval", "Run JavaScript in a web app window (async function body: use `return`). E2E/debug only", params: ["id:uuid", "code:string"], example: "-d '{\"id\":\"<uuid>\",\"code\":\"return document.title\"}'")
        ep("POST", "/upload-intent", "Arm a local file for the next page file-picker (setUploadFile's bridge form; consumed once). E2E/debug only", params: ["path:string", "clear?:bool"], example: "-d '{\"path\":\"/tmp/payload.txt\"}'")
        ep("POST", "/webapps/close", "Close a web app window by id (the app stays installed)", params: ["id:uuid"], example: "-d '{\"id\":\"<uuid>\"}'")
        ep("POST", "/webapps/dialog", "Answer the app window's next JS dialogs automatically: policy ok|cancel|text (clear = back to sheets). E2E/debug only", params: ["id:uuid", "policy:string", "text?:string"], example: "-d '{\"id\":\"<uuid>\",\"policy\":\"ok\"}'")
        ep("POST", "/webapps/window/frame", "Set the app window frame (the move/resize observers persist it per app). E2E/debug only", params: ["id:uuid", "x:number", "y:number", "w:number", "h:number"], example: "-d '{\"id\":\"<uuid>\",\"x\":100,\"y\":100,\"w\":900,\"h\":600}'")
        ep("POST", "/webapps/warning", "Resolve the app window's phishing warning: action proceed|leave (same actions as the overlay)", params: ["id:uuid", "action:string"], example: "-d '{\"id\":\"<uuid>\",\"action\":\"leave\"}'")
        ep("POST", "/guest/window", "Open a Guest window (temporary data store; no history/session/memory)", example: "-d '{}'")
        ep("POST", "/guest/end", "Close the active Guest window and clear its temporary data store", example: "-d '{}'")
        ep("GET", "/split", "Split-view state (selected + partner tab index)", example: "…/split")
        ep("POST", "/split", "Set the split-view right pane to a tab index", params: ["index:int"], example: "-d '{\"index\":1}'")
        ep("POST", "/split/close", "Leave split view", example: "-d '{}'")
        ep("GET", "/profiles", "Named browsing personas", example: "…/profiles")
        ep("POST", "/profiles/add", "Create profile", params: ["name:string"], example: "-d '{\"name\":\"Work\"}'")
        ep("POST", "/profiles/remove", "Delete profile", params: ["name:string"], example: "-d '{\"name\":\"Work\"}'")
        ep("GET", "/profiles/active", "Active profile data store of this window", example: "…/profiles/active")
        ep("GET", "/sitedata", "Website data records for a scope (default|profile:<uuid>|container:<uuid>|webapp:<uuid>)", params: ["scope?:string"], example: "…/sitedata?scope=profile:…")
        ep("POST", "/sitedata/remove", "Clear all site data for a host in one scope (same path as the lock icon)", params: ["scope?:string", "host:string"], example: #"-d '{"host":"example.com","scope":"profile:…"}'"#)
        ep("POST", "/profiles/active", "Switch this window's profile (empty = default)", params: ["name:string"], example: "-d '{\"name\":\"Work\"}'")
        ep("GET", "/annotations", "Highlights of a tab's page (Agent/export)", params: ["index?:int"], example: "…/annotations?index=0")
        ep("POST", "/annotations", "Add a page highlight (v0.9.19 ③-2): text/quote plus optional colorIndex/note/prefix/suffix; marks the page immediately and stores it in the excerpt library", params: ["text|quote:string", "colorIndex?:int (0-3)", "note?:string", "prefix?:string", "suffix?:string", "index?:int"], example: #"-d '{"text":"key sentence","colorIndex":1,"note":"follow up"}'"#)
        ep("POST", "/annotations/remove", "Remove a page highlight by id (also unwraps its marks)", params: ["id:string", "url?:string"], example: #"-d '{"id":"<uuid>"}'"#)
        ep("GET", "/shortcuts", "Shortcut mappings + live NSMenu accelerators", example: "…/shortcuts")
        ep("POST", "/shortcuts/update", "Re-record binding (next launch)", params: ["id:string", "key:string", "modifierFlags:uint"], example: #"-d '{"id":"newTab","key":"k","modifierFlags":1048576}'"#)
        // Agent
        ep("GET", "/ai/profiles", "Model services: endpoint/model/headers/key state + which is active", example: "…/ai/profiles")
        ep("POST", "/ai/profiles", "Create (no id) or update a model service; key supported", params: ["id?:uuid", "name:string", "endpoint:string", "model?:string", "models?:array", "headers?:object", "key?:string"], example: #"-d '{"name":"My gateway","endpoint":"https://host/v1/chat/completions","model":"gpt-4o","key":"sk-…"}'"#)
        ep("POST", "/ai/profiles/activate", "Switch the active model service", params: ["id:uuid"], example: #"-d '{"id":"…"}'"#)
        ep("GET", "/ai/bypass-profile", "Which service runs the quiet bypass calls (title / memory); null = same as the chat", example: "…/ai/bypass-profile")
        ep("POST", "/ai/bypass-profile", "Route bypass calls (title / memory extraction / summaries) to a service — usually a cheaper model; omit id to clear", params: ["id?:uuid"], example: #"-d '{"id":"…"}'"#)
        ep("GET", "/ai/scoped-tools", "Scoped tool definitions for direct-hit skill turns (experimental switch, default off)", example: "…/ai/scoped-tools")
        ep("POST", "/ai/scoped-tools", "Enable/disable scoped tool definitions (experimental)", params: ["enabled:bool"], example: #"-d '{"enabled":true}'"#)
        ep("GET", "/ai/fallback-profile", "Which service takes over when the current one keeps failing on transient errors; null = no failover", example: "…/ai/fallback-profile")
        ep("POST", "/ai/fallback-profile", "Set the failover service (one extra stream attempt after a transient retry fails); omit id to clear", params: ["id?:uuid"], example: #"-d '{"id":"…"}'"#)
        ep("POST", "/ai/model", "Switch the current model (same path as the input-bar menu)", params: ["model:string"], example: #"-d '{"model":"gpt-4o-mini"}'"#)
        ep("POST", "/ai/models/fetch", "Fetch a service's /models list into its model list (same fetcher the UI uses)", params: ["id?:uuid (default: active)"], example: "-d '{}'")
        ep("POST", "/ai/profiles/delete", "Delete a custom model service (built-ins cannot be deleted)", params: ["id:uuid"], example: #"-d '{"id":"…"}'"#)
        ep("POST", "/ai/calibration/prune", "Drop token-calibration entries for the given model names (test teardown)", params: ["models:array"], example: #"-d '{"models":["fake-1"]}'"#)
        ep("GET", "/ai/output-rules", "Output rules (the <output_rules> prompt layer)", example: "…/ai/output-rules")
        ep("POST", "/ai/output-rules/add", "Append one output rule (dedup)", params: ["text:string"], example: #"-d '{"text":"…"}'"#)
        ep("POST", "/ai/output-rules/remove", "Remove one output rule by exact text", params: ["text:string"], example: #"-d '{"text":"…"}'"#)
        ep("GET", "/ai/prices", "Model price table (USD per Mtok) used to turn token usage into cost", example: "…/ai/prices")
        ep("POST", "/ai/prices", "Set/clear model prices; 0 or omitted = unknown (that model shows no money)", params: ["models?:{model:{input,output}}", "remove?:[model]"], example: #"-d '{"models":{"gpt-4o":{"input":2.5,"output":10}}}'"#)
        ep("GET", "/ai/context-budget", "Context budget: manual chars (null = auto), calibrated auto value, effective value and compaction trigger percent", example: "…/ai/context-budget")
        ep("POST", "/ai/context-budget", "Set the per-profile manual context budget (chars=null clears) and/or the compaction trigger (0.6-0.95)", params: ["chars?:int|null", "triggerPercent?:double"], example: #"-d '{"chars":120000,"triggerPercent":0.85}'"#)
        ep("GET", "/ai/routing/advice", "Cost/latency routing **advice** (advisory only — nothing is switched). Uses filled prices + observed TTFT p50", params: ["chars?:int", "promptTokens?:int", "completionTokens?:int"], example: "…/ai/routing/advice?promptTokens=4000&completionTokens=800")
        ep("GET", "/agent/tool-catalog", "Tool catalog stats: total count, groups, flat vs grouped prompt index sizes", example: "…/agent/tool-catalog")
        ep("GET", "/agent/tool-stats", "Per-tool usage from saved conversations (calls/failures/avg ms) — same source as the stats page", params: ["sinceDays?:int"], example: "…/agent/tool-stats?sinceDays=7")
        ep("POST", "/diag/tool-timeout-probe", "DEBUG-only: exercise the tool timeout race (seconds vs workSeconds)", params: ["seconds?:number", "workSeconds?:number"], example: #"-d '{"seconds":1,"workSeconds":2}'"#)
        ep("GET", "/diag/list-tools", "DEBUG-only: run the listTools catalog expansion (query/group) without an agent turn", params: ["query?:string", "group?:string"], example: "…/diag/list-tools?query=read%20file")
        ep("GET", "/diag/tools-section", "DEBUG-only: the exact <tools> block the prompt builder inserts, plus its size", example: "…/diag/tools-section")
        ep("POST", "/diag/tool-chain", "DEBUG-only: run runToolChain against the live session without an agent turn", params: ["steps:array", "onError?:stop|continue"], example: #"-d '{"steps":[{"tool":"listTools","args":{"group":"sync"}}]}'"#)
        ep("POST", "/diag/undo", "DEBUG-only: undo the last undoable edit of the first visible window that has one (text editors on the window share its undo manager); reports the undo action name", example: #"-d '{}'"#)
        ep("POST", "/diag/pdf-lock", "DEBUG-only: pre-fill the next open-password sheet (secure fields cannot be typed through accessibility); mismatch=true leaves the confirmation empty. The password stays in memory and is never logged", params: ["password:string", "mismatch?:bool"], example: #"-d '{"password":"…"}'"#)
        ep("POST", "/diag/save-panel", "DEBUG-only: pre-set where the next export save panel writes (the panel is not shown; used once). path=clear resets", params: ["path:string"], example: #"-d '{"path":"/tmp/desire-e2e/out.pdf"}'"#)
        ep("GET", "/agent/messages", "Live agent conversation + busy (+hasInterruptedTurn: 上回合被中断待继续)", example: "…/agent/messages")
        ep("GET", "/agent/variants", "Answer variants of one turn (per user message; count/active/variants with id/index/model/usage; regenerate produces up to 4)", params: ["userMessage?:uuid (default: last user message)", "window?:uuid"], example: "…/agent/variants")
        ep("POST", "/agent/variants/select", "Pick one answer variant for a turn (variantID or 1-based index; not while a turn is running)", params: ["userMessage?:uuid", "variantID?:uuid", "index?:int"], example: #"-d '{"index":2}'"#)
        ep("POST", "/agent/regenerate", "Regenerate the last answer (the old answer is kept as a variant, up to 4 per turn)", example: "-d '{}'")
        ep("GET", "/selection/actions", "Selection-bar actions (v0.9.23 ③-1: id/title/symbol/prompt/enabled/order/isBuiltin; default 8, max 12)", example: "…/selection/actions")
        ep("POST", "/selection/actions", "Edit selection-bar actions: setEnabled {id, enabled} | update {id, title?, symbol?, prompt?, enabled?} | add {title, symbol?, prompt} | remove {id} | move {id, index} | reset; prompts use {selection}", params: ["action:string"], example: #"-d '{"action":"add","title":"Meeting notes","prompt":"Summarize as meeting notes:\\n{selection}"}'"#)
        ep("GET", "/agent/conversations/json", "Conversation export as JSON (desire-conversation/1: messages incl. tool calls/quote/variants/usage; id omitted = live session)", params: ["id?:uuid"], example: "…/agent/conversations/json")
        ep("POST", "/agent/conversations/import", "Import a conversation JSON export as a new conversation (ids remapped; switches the live session; 20 MB / 5,000 messages)", params: ["json:string"], example: #"-d '{"json":"{…export…}"}'"#)
        ep("GET", "/agent/plan", "Plan mode state (on/once/blocked) and the pending plan card content", example: "…/agent/plan")
        ep("POST", "/agent/plan/mode", "Turn plan mode on/off/once (same as /plan on|off|once)", params: ["mode:string"], example: #"-d '{"mode":"on"}'"#)
        ep("POST", "/agent/plan/resolve", "Resolve the pending plan: approve | edit | reject (edit takes steps[])", params: ["decision:string", "steps?:array"], example: #"-d '{"decision":"approve"}'"#)
        ep("POST", "/workspace/search", "Full-text search in the agent workspace (read-only; same engine as searchFiles). Returns matches with path/line/column/text/before/after and scan counters; query supports literal or regex, glob, caseSensitive, wholeWord, context 0-2, maxResults 1-200", params: ["query:string", "path?:string", "mode?:literal|regex", "glob?:string", "caseSensitive?:bool", "wholeWord?:bool", "context?:int", "maxResults?:int"], example: #"-d '{"query":"TODO","glob":"*.swift","context":1}'"#)
        ep("GET", "/agent/cwd", "This conversation's working directory (runCommand cwd); null = Agent workspace", example: "…/agent/cwd")
        ep("POST", "/agent/cwd", "Set or clear the conversation working directory (the path must exist)", params: ["path:string|null (omit to clear)"], example: #"-d '{"path":"/Users/me/project"}'"#)
        ep("GET", "/agent/taint", "Cross-turn untrusted-source taint for the live session (sources/tools/turns; no page text)", example: "…/agent/taint")
        ep("POST", "/agent/taint/clear", "Clear the live session's cross-turn taint", example: "-d '{}'")
        ep("POST", "/agent/cost-estimate", "Read-only pre-run estimate for the live agent session: approximate input tokens/cost from the last request's layered character account and the model's calibrated chars/token; no request is sent and output tokens are not predicted", params: ["text:string", "window?:uuid"], example: #"-d '{"text":"summarize this page"}'"#)
        ep("POST", "/knowledge/weekly", "Cluster this week's excerpts into themes on-device and write a Markdown digest into the agent workspace", params: ["days?:int (default 7)", "path?:string (target directory)"], example: "-d '{}'")
        ep("GET", "/review/queue", "Spaced-repetition review queue (total/due + per-entry stage/dueAt/lapses)", example: "…/review/queue")
        ep("POST", "/review/grade", "Grade a review item: remembered=true advances a stage, false resets to stage 1", params: ["id:uuid", "remembered:bool"], example: "-d '{\"id\":\"…\",\"remembered\":true}'")
        ep("POST", "/review/reset", "Clear the review queue", example: "-d '{}'")
        ep("GET", "/peek", "Peek (user-assist) state: active request, last resolution, locked surface count", example: "…/peek")
        ep("POST", "/peek", "Peek control: request / open / resolve / dismiss", params: ["action:string", "reason?:string", "needsPage?:bool"], example: "-d '{\"action\":\"request\",\"reason\":\"请登录\"}'")
        ep("POST", "/page/read-ephemeral", "Read a page in a throwaway in-memory session (no cookies/sessions touch the user profile)", params: ["url:string", "maxChars?:int"], example: "-d '{\"url\":\"https://example.com\"}'")
        ep("GET", "/history/insights", "Local history analytics: totals, top sites, 24h distribution, last 7 days", example: "…/history/insights")
        ep("GET", "/site-data", "Per-site website data (displayName + normalized types); optional container by name", params: ["container?:string"], example: "…/site-data")
        ep("POST", "/site-data/remove", "Remove site data by displayName, optionally only some types (cookies/cache/localstorage/indexeddb…)", params: ["displayName:string", "types?:[string]", "container?:string"], example: "-d '{\"displayName\":\"example.com\",\"types\":[\"cookies\"]}'")
        ep("POST", "/cookies/seed", "Copy this Mac's cookies into a container (login-state snapshot; localStorage/IndexedDB not migrated)", params: ["name?:string (default Agent)"], example: "-d '{\"name\":\"Agent\"}'")
        ep("POST", "/containers/remove", "Purge and remove a tab container by name (cleanup)", params: ["name:string"], example: "-d '{\"name\":\"Agent\"}'")
        ep("GET", "/diag/windows", "Window roles (user/agent/agentPane), tab counts, selected URL and key-window flag — focus/mode E2E probe", example: "…/diag/windows")
        ep("GET", "/app/mode", "Usage mode (browser / agentFocus / hybrid) + available modes", example: "…/app/mode")
        ep("POST", "/app/mode", "Switch usage mode; hybrid opens an agent window if none exists", params: ["mode:string (browser|agentFocus|hybrid)"], example: "-d '{\"mode\":\"hybrid\"}'")
        ep("GET", "/agent/gaps", "Capability gaps the agent reported via reportCapabilityGap (ranked by count; feeds the improvement loop)", example: "…/agent/gaps")
        ep("POST", "/agent/gaps", "Record a capability gap from outside (same store the tool writes)", params: ["capability:string", "blocked?", "workaround?", "severity?:blocker|friction|nice-to-have", "context?"], example: "-d '{\"capability\":\"批量重命名下载文件\"}'")
        ep("POST", "/agent/gaps/clear", "Clear all recorded capability gaps", example: "-d '{}'")
        ep("GET", "/agent/report", "Per-turn work report: goal/outcome/steps/tool counts/failures/critique/answer (derived from saved messages)", params: ["conversation?:uuid (default: live)", "limit?:int"], example: "…/agent/report?limit=10")
        ep("POST", "/agent/report/export", "Write a Markdown work report (turns + capability gaps) into the agent workspace", params: ["path?:string (target directory)"], example: "-d '{}'")
        ep("POST", "/agent/open", "Load a conversation into the live agent panel (crash-recovery: open the interrupted one before /agent/resume)", params: ["conversationId:uuid"], example: #"-d '{"conversationId":"…"}'"#)
        ep("POST", "/agent/rerun-step", "Re-run ONE failed/denied tool call of the live conversation with its original arguments; result is appended as a fresh assistant+tool pair, optional continue=true resumes the model", params: ["callId:string", "continue?:bool"], example: #"-d '{"callId":"call_abc","continue":false}'"#)
        ep("POST", "/agent/feedback", "Rate an assistant message (thumbs up/down); persisted with the conversation", params: ["messageId:string", "vote:up|down|none"], example: #"-d '{"messageId":"…","vote":"up"}'"#)
        ep("GET", "/filters", "Community + custom filter lists state (enabled, lastUpdated, ruleCount, error, custom, kind)", example: "…/filters")
        ep("POST", "/filters/custom", "Add a custom filter list from a URL (http/https), a local .txt/.abp file path, or inline abp text (exactly one of url/path/abp); validation failure returns ok=false, compile failure keeps the definition with ok=true, compiled=false, error", params: ["name?:string", "url?:string", "path?:string", "abp?:string"], example: #"-d '{"name":"Company Rules","url":"http://127.0.0.1:8080/rules.txt"}'"#)
        ep("POST", "/filters/custom/remove", "Remove a custom filter list (only its compiled rules + cached file; built-ins rejected)", params: ["id:string"], example: #"-d '{"id":"custom-…"}'"#)
        ep("GET", "/filters/manifest", "Export URL subscription manifest (v0.9.30 ①-1): schemaVersion=1 subscriptions [{name,url,enabled}] for built-in + custom URL lists only; omits local lists (omittedLocalCount) and never includes cache/timestamps/compiled rules/ids/paths", example: "…/filters/manifest")
        ep("POST", "/filters/manifest", "Preview/apply a filter subscription manifest (v0.9.30 ①-1): op=preview (+manifest object, text/json or path; ≤100 entries/256KB) returns planID/digest/expiresAt/baseRevision/entries classifications without writing or fetching; op=apply (+planID, selectedEntryIDs, enableImported?, digest?) imports selected new entries as disabled definitions atomically (stale-plan on config/digest/expiry; invalid/alreadyApplied selections rejected; enableImported only enables newly added entries whose source enabled=true)", params: ["op:preview|apply", "manifest?:object", "text?/json?:string", "path?:string", "planID?:string", "selectedEntryIDs?:[string]", "enableImported?:bool", "digest?:string"], example: #"-d '{"op":"preview","manifest":{"schemaVersion":1,"subscriptions":[{"name":"Rules","url":"https://example.com/rules.txt","enabled":true}]}}'"#)
        ep("POST", "/filters/toggle", "Enable or disable any filter list (built-in or custom)", params: ["id:string", "enabled:bool"], example: #"-d '{"id":"custom-…","enabled":false}'"#)
        ep("GET", "/safebrowsing", "Phishing protection (Safe Browsing): enabled, health (off|notReady|ready|stale), per-source snapshots, whitelist, lastWarning. POST actions: refresh | enable | disable | fixture {domains:[registered domains], ageDays?} | clearFixture | proceed {domain} | clearWarnings | check {url} → verdict | revoke {domain}", example: #"-d '{"action":"fixture","domains":["bad.co.uk"]}'"#)
        ep("POST", "/filters/probe", "Convert ABP lines to content-blocker JSON and compile them, reporting per-line errors", params: ["abp:string (one rule per line)", "includeHiding?:bool"], example: #"-d '{"abp":"/web_ads/*$image"}'"#)
        ep("POST", "/filters/refresh", "Re-download + compile filter lists", params: ["id?:string", "force?:bool"], example: "-d '{}'")
        ep("GET", "/ads/rules", "Saved element-block rules (optional host filter)", params: ["host?:string"], example: "…/ads/rules")
        ep("POST", "/ads/rules/clear", "Remove element-block rules (host, or all)", params: ["host?:string"], example: "-d '{}'")
        ep("GET", "/ads/candidates", "Ad-like elements on the tab, with the reason each matched (same scan the agent runs)", params: ["index?:int"], example: "…/ads/candidates")
        ep("POST", "/ads/block", "Hide elements on this host now and on future loads (+ optional request blocks)", params: ["selectors:[string]", "urlPattern?:string", "requests?:[string]", "index?:int"], example: #"-d '{"selectors":["[id=\"banner\"]"]}'"#)
        ep("GET", "/toolbox/catalog", "Programmatic Toolbox tools (name, summary, arguments)", example: "…/toolbox/catalog")
        ep("POST", "/toolbox/run", "Run a pure Toolbox utility (no file/network access)", params: ["tool:string", "args?:object"], example: #"-d '{"tool":"base64","args":{"text":"hi"}}'"#)
        ep("GET", "/media/exports", "Background media exports (downloadMedia) with state (each job carries its download plan: facts → method, plus the speed probe)", example: "…/media/exports")
        ep("GET", "/media/probe", "Assess a media/stream URL without downloading (read-only): facts, the method the built-in engine will use and why, measured single- vs multi-connection speed of the first segments, ETA", params: ["url:string", "connections?:int (1-32)"], example: "…/media/probe?url=https%3A%2F%2Fexample.com%2Fa%2Findex.m3u8")
        ep("POST", "/media/exports/cancel", "Cancel a running media export", params: ["id:uuid"], example: #"-d '{"id":"…"}'"#)
        ep("POST", "/media/batch", "Batch video download: mode=page queues every stream sniffed on the tab; mode=list resolves each detail-page URL in a hidden browser (serialized, Cloudflare-aware)", params: ["mode:page|list", "urls?:[string] (mode=list)", "folderName?:string", "index?:int (mode=page)", "windowStart?:string(HH:mm)", "windowEnd?:string", "maxMinutes?:int", "maxConcurrent?:int"], example: #"-d '{"mode":"list","urls":["https://…/v1","https://…/v2"],"folderName":"demo"}'"#)
        ep("POST", "/settings/section", "Select the settings window section (automation; also opens the settings window)", params: ["section:string (general|ai|sync|remote|privacy|autofill|toolbar|keyboardShortcuts|batchDownloads)"], example: #"-d '{"section":"batchDownloads"}'"#)
        ep("GET", "/settings/search", "Search the settings catalog (section/title/subtitle/keywords); returns section raw values", params: ["q:string", "limit?:int"], example: "…/settings/search?q=sync")
        ep("GET", "/research", "Ranked local research sources (current page/open tabs/page-text index/history/reading list/bookmarks) with citation numbers", params: ["q:string", "limit?:int", "scope?:all|tabs|history"], example: "…/research?q=quantum%20cookware")
        ep("GET", "/documents/research", "Cited passages across documents in a folder (default: agent workspace); supports docx/pdf/xlsx/csv/txt/html", params: ["q:string", "folder?:string", "limit?:int"], example: "…/documents/research?q=budget")
        ep("GET", "/spreadsheet", "Read an .xlsx/.csv table for display: raw value rows plus number-formatted display rows (dates/percent/currency) + v0.9.31 calcSettings/formulaSummary (cached vs external recalc)", params: ["path:string", "sheet?:int", "maxRows?:int", "maxCols?:int"], example: "…/spreadsheet?path=/tmp/report.xlsx&sheet=1")
        ep("GET", "/spreadsheet/panes", "Spreadsheet viewer diagnostic: four-pane frozen layout frame for the open viewer (visible original CellRefs, region rects, degraded merges, fallback); optional synthetic scroll/viewport injection and hit test", params: ["path:string", "sheet?:int", "viewportWidth?:number", "viewportHeight?:number", "scrollX?:number", "scrollY?:number", "hitX?:number", "hitY?:number", "liveScroll?:1"], example: "…/spreadsheet/panes?path=/tmp/report.xlsx&sheet=1&viewportWidth=620&viewportHeight=360&scrollX=40&scrollY=80&hitX=40&hitY=60")
        ep("POST", "/spreadsheet/panes/action", "Spreadsheet viewer diagnostic action on the open viewer: sort/filter/edit/save through the real viewer state (automation only; not an Agent tool)", params: ["path:string", "sheet?:int", "action:sort|filter|edit|save", "column?:int|null", "ascending?:bool (sort)", "text?:string (filter)", "row?:int", "col?:int", "value?:string (edit)"], example: #"-d '{"path":"/tmp/report.xlsx","sheet":1,"action":"edit","row":2,"col":1,"value":"42"}'"#)
        ep("GET", "/documents/spreadsheet/structure", "Read an .xlsx sheet's structure: merged ranges, column widths/hidden, frozen pane, row heights and hyperlinks (external targets resolved from the sheet rels)", params: ["path:string", "sheet?:int"], example: "…/documents/spreadsheet/structure?path=/tmp/report.xlsx&sheet=1")
        ep("POST", "/documents/spreadsheet/structure", "Edit an .xlsx sheet's structure (writes a new output file, or in place with a .bak): merge/unmerge, column width, row height, freeze pane, hyperlink add/remove; the result is re-read to validate", params: ["path:string", "sheet?:int", "edits:[{op:merge|unmerge|columnWidth|rowHeight|freeze|hyperlink|removeHyperlink,…}]", "outPath?:string"], example: #"-d '{"path":"/tmp/report.xlsx","edits":[{"op":"merge","firstRow":1,"firstCol":1,"lastRow":1,"lastCol":3}],"outPath":"/tmp/report-structured.xlsx"}'"#)
        ep("GET", "/spreadsheet/charts", "Native XLSX charts: type/title/sheet and cached series values (read-only; unsupported types skipped)", params: ["path:string"], example: "…/spreadsheet/charts?path=/tmp/report.xlsx")
        ep("POST", "/spreadsheet/chart", "Insert a native bar/line/pie chart into an existing .xlsx (new output file; sheet must not already contain a drawing)", params: ["path:string", "range:string (A1:B4, header row + at least 2 data rows)", "sheet?:string", "type?:bar|line|pie", "title?:string", "outPath?:string"], example: #"-d '{"path":"/tmp/report.xlsx","range":"A1:B4","type":"bar","title":"Sales","outPath":"/tmp/report-chart.xlsx"}'"#)
        ep("GET", "/notifications/policy", "Proactive notification policy (quiet hours / daily routine budget) + digest queue state", example: "…/notifications/policy")
        ep("GET", "/notifications/history", "Notification history center (v0.9.26 ④-2): newest first, cap 200; filter by q/tier/outcome/limit", params: ["q?:string", "tier?:routine|urgent", "outcome?:delivered|held|digest", "limit?:int (default 50, max 200)"], example: "…/notifications/history?q=digest&limit=20")
        ep("POST", "/notifications/history/clear", "Clear notification history (all, or pass olderThanDays to keep recent records)", params: ["olderThanDays?:number"], example: "-d '{}'")
        ep("POST", "/notifications/policy", "Update the notification policy (omit fields to keep)", params: ["quietHoursEnabled?:bool", "quietStart?:HH:mm", "quietEnd?:HH:mm", "dailyRoutineLimit?:int (0 = unlimited)"], example: #"-d '{"quietHoursEnabled":true,"quietStart":"23:00","quietEnd":"08:00"}'"#)
        ep("POST", "/notifications/test", "Push a test notification through the tiering gate (E2E): reports held vs delivered", params: ["tier:routine|urgent", "title?:string", "body?:string"], example: #"-d '{"tier":"routine","title":"T"}'"#)
        ep("POST", "/notifications/flush", "Deliver the held digest now (ignores quiet hours)", example: "-d '{}'")
        ep("POST", "/notifications/simulate", "E2E: build a scheduled-task-failure notification payload (category/userInfo/enabled actions) without posting it", params: ["taskName:string"], example: #"-d '{"taskName":"eval"}'"#)
        ep("GET", "/notifications/actions", "Notification action button configuration (v0.9.29 ④-1): 4 fixed categories × actions with enabled flags in fixed order", example: "…/notifications/actions")
        ep("POST", "/notifications/actions", "Customize notification action buttons (v0.9.29 ④-1): set category/action enabled or reset all to defaults; invalid category/action rejected", params: ["category?:string", "action?:string", "enabled?:bool", "reset?:bool"], example: #"-d '{"category":"SCHEDULED_TASK_FAILED","action":"RETRY_TASK","enabled":false}'"#)
        ep("POST", "/notifications/action", "E2E: dispatch a notification action through the same router the system delegate uses", params: ["category:string", "action:string", "identifier?:string", "userInfo?:object"], example: #"-d '{"category":"SCHEDULED_TASK_FAILED","action":"RETRY_TASK","userInfo":{"taskName":"eval"}}'"#)
        ep("GET", "/notifications/site", "Per-site notification rules (allow/deny/ask) + the global website-notification switch", params: ["host?:string"], example: "…/notifications/site")
        ep("POST", "/notifications/site", "Set a per-site notification rule; decision allow|deny|ask (ask = remove)", params: ["host:string", "decision:string"], example: #"-d '{"host":"example.com","decision":"allow"}'"#)
        ep("POST", "/notifications/site/test", "E2E: deliver a site notification through the same center (reports delivered/blocked)", params: ["host:string", "title?:string", "body?:string", "tag?:string"], example: #"-d '{"host":"example.com","title":"T"}'"#)
        ep("GET", "/notifications/recent", "Page notifications recorded by the web-notification bridge this run (runtime only; no Web Push)", example: "…/notifications/recent")
        ep("POST", "/notifications/clear", "Clear the page-notification recent list (also resets the rate window)", example: "-d '{}'")
        ep("POST", "/diag/email", "Prepare a diagnostics-email draft with the generated zip attached; dryRun defaults true and nothing is ever sent", params: ["dryRun?:bool"], example: #"-d '{"dryRun":true}'"#)
        ep("GET", "/ads/stats", "Ad-blocking statistics (video-rule events only; see the stats panel)", example: "…/ads/stats")
        ep("POST", "/ads/stats/clear", "Reset ad-blocking statistics", example: "-d '{}'")
        ep("GET", "/media/batch", "Batch download progress (per-item states; needsHuman = waiting for a manual check in the popup window)", params: ["id?:uuid"], example: "…/media/batch")
        ep("POST", "/media/batch/cancel", "Cancel a whole batch", params: ["id:uuid"], example: "-d '{\"id\":\"…\"}'")
        ep("POST", "/media/batch/skip", "Skip one pending/needsHuman item", params: ["id:uuid", "itemId:uuid"], example: "-d '{\"id\":\"…\",\"itemId\":\"…\"}'")
        ep("POST", "/media/batch/retry", "Re-run a finished batch's failed items (list mode re-resolves for fresh signed URLs)", params: ["id:uuid"], example: "-d '{\"id\":\"…\"}'")
        ep("POST", "/media/batch/pause", "Pause a running batch (in-flight items return to pending)", params: ["id:uuid"], example: "-d '{\"id\":\"…\"}'")
        ep("POST", "/media/batch/resume", "Resume a paused batch", params: ["id:uuid"], example: "-d '{\"id\":\"…\"}'")
        ep("POST", "/media/batch/window", "Set/clear a batch time window (auto start/pause, optional duration and per-batch concurrency); start/end use HH:mm, equal = all day", params: ["id:uuid", "start?:string", "end?:string", "maxMinutes?:int", "maxConcurrent?:int"], example: #"-d '{"id":"…","start":"02:00","end":"08:00","maxMinutes":360,"maxConcurrent":4}'"#)
        ep("POST", "/media/batch/add", "Append tasks to an existing batch (deduped; numbering continues)", params: ["id:uuid", "urls:[string]", "kind?:list|media", "referer?:string"], example: #"-d '{"id":"…","urls":["https://…/v13"]}'"#)
        ep("GET", "/media/batch/config", "Batch download preferences (disk reserve GB / naming / save root)", example: "…/media/batch/config")
        ep("POST", "/media/batch/config", "Set batch preferences; free space below reserveGB suspends the batch until it recovers", params: ["reserveGB?:int (default 5)", "naming?:clean|code|title", "baseDirectory?:string|null"], example: #"-d '{"reserveGB":5}'"#)
        ep("POST", "/agent/directive", "Set/clear the session-scoped temporary instruction (empty text clears)", params: ["text:string"], example: #"-d '{"text":"Answer in English for this conversation"}'"#)
        ep("POST", "/agent/note", "Append a system note to the conversation (not rendered; folded into the system prompt)", params: ["text:string"], example: #"-d '{"text":"Download finished: x.bin"}'"#)
        ep("POST", "/agent/doctor/fix", "Run one safe doctor fix (clear spills / clear translation cache / recalibrate active model / open settings)", params: ["action:string"], example: #"-d '{"action":"clearSpills"}'"#)
        ep("GET", "/agent/doctor", "Agent self-check report (model endpoint reachability, keys, MCP, ffmpeg, hooks, skills, notifications, heartbeat)", example: "…/agent/doctor")
        ep("GET", "/containers", "Tab containers (includes ephemeral agent-isolation containers while in use)", example: "…/containers")
        ep("GET", "/agent/modes", "Agent modes (standard/research/writing) + per-window bindings", example: "…/agent/modes")
        ep("GET", "/agent/roster", "Agent persona roster (personas + per-window bindings)", example: "…/agent/roster")
        ep("POST", "/agent/roster", "Manage the persona roster: action=add (name, tone) | remove (id) | bind (window, persona? — omit to unbind) | bind-model (window, profile? — omit to follow global)", params: ["action:add|remove|bind|bind-model", "name?:string", "tone?:string", "id?:uuid", "window?:uuid", "persona?:uuid", "profile?:uuid"], example: #"-d '{"action":"bind","window":"…","persona":"…"}'"#)
        ep("GET", "/agent/guard", "AI action review (guard) toggle state", example: "…/agent/guard")
        ep("POST", "/agent/guard", "Enable/disable the guard review that checks auto-edit actions against the user's rules before they run silently", params: ["enabled:bool"], example: #"-d '{"enabled":true}'"#)
        ep("POST", "/agent/guard/check", "Run one guard review offline (E2E/debug; no gate, no turn): classify a planned action against given rules", params: ["tool:string", "arguments?:object|string", "identity?:string", "rules?:[string]", "directive?:string"], example: #"-d '{"tool":"deleteFile","arguments":{"path":"~/notes.txt"},"identity":"Always confirm before deleting anything."}'"#)
        ep("GET", "/agent/heartbeat", "Heartbeat check-in state (enabled / interval / checklist / last beat)", example: "…/agent/heartbeat")
        ep("POST", "/agent/heartbeat", "Configure the heartbeat check-in (omit fields to keep)", params: ["enabled?:bool", "intervalMinutes?:int (15|30|60|120|240)", "checklist?:string"], example: #"-d '{"enabled":true,"intervalMinutes":60}'"#)
        ep("POST", "/agent/heartbeat/fire", "Run one heartbeat beat now (E2E; bypasses interval and quiet hours): model decides silent vs ping", example: "-d '{}'")
        ep("GET", "/agent/hooks", "Lifecycle hooks state (enabled + per-file list)", example: "…/agent/hooks")
        ep("POST", "/agent/hooks", "Enable/disable hooks globally", params: ["enabled:bool"], example: #"-d '{"enabled":true}'"#)
        ep("POST", "/agent/hooks/reload", "Rescan the hooks folder and rebuild the JS contexts", example: "-d '{}'")
        ep("GET", "/agent/actions", "Agent side-effect audit (fileWrite/fileEdit/workflowRun/…); file actions may be undoable", params: ["limit?:int"], example: "…/agent/actions?limit=20")
        ep("POST", "/agent/actions/undo", "Undo an undoable file action (verifies the file hasn't changed since)", params: ["id:uuid"], example: "-d '{\"id\":\"<uuid>\"}'" )
        ep("POST", "/agent/actions/clear", "Clear the audit log and undo snapshots", example: "-d '{}'")
        ep("POST", "/agent/new", "Start a fresh agent conversation (old conversation file untouched)", example: "-d '{}'")
        ep("GET", "/update", "Update state (installed / latestTag / updateAvailable / installState / installError / progress / arch / channel / lastCheckChannel / betaAvailable)", example: "…/update")
        ep("POST", "/update/channel", "Select the update channel: stable (formal releases only, default) or beta (prereleases such as v0.9.10-beta.1; stable never sees them); switching triggers a check", params: ["channel:stable|beta"], example: #"-d '{"channel":"beta"}'"#)
        ep("GET", "/update/launch-health", "Launch health: consecutive unclean exits, restore-offer threshold/eligibility (automation instances never actually offer)", example: "…/update/launch-health")
        ep("POST", "/update/launch-health/simulate", "E2E: set the unclean-exit counter (optional hasBackup) and re-evaluate the restore offer", params: ["count:int", "hasBackup?:bool"], example: #"-d '{"count":2,"hasBackup":true}'"#)
        ep("POST", "/update/dismiss", "Dismiss the update banner for the current tag (persisted across restarts, v0.8.95)", example: "-d '{}'")
        ep("POST", "/update/check", "Re-run the release check now (version-compared against the installed build)", example: "-d '{}'")
        ep("POST", "/update/install", "Self-update: check → download (arch-matched zip) → SHA256 → code-signature verify → replace bundle → relaunch (only when installed in /Applications, or update.allowAnyPath in tests)", example: "-d '{}'")
        ep("POST", "/update/rollback", "Restore the previous version backup (created before the last update); dryRun=true verifies without replacing/relaunching", params: ["dryRun?:bool"], example: "-d '{\"dryRun\":true}'")
        ep("POST", "/agent/cancel", "Stop the running turn (same as Esc in the panel)", example: "-d '{}'")
        ep("GET", "/agent/prompt", "Pending user question (agent askUser / batch low-disk-space ask)", example: "…/agent/prompt")
        ep("POST", "/agent/prompt/answer", "Answer the pending question (free text; the asker interprets it)", params: ["text:string"], example: #"-d '{"text":"继续"}'"#)
        ep("POST", "/agent/send", "Prompt the live agent session (attachments: file paths — PDF/Office/text, extracted text only, 12k chars each)", params: ["text:string", "attachments?:[string|{path}]", "recordHistory?:bool (default false)"], example: #"-d '{"text":"summarize this page","attachments":["report.docx"]}'"#)
        ep("POST", "/agent/resume", "Checkpoint resume: continue a turn that was interrupted by a crash/force-quit (action=resume) or clear the marker (action=discard)", params: ["action:resume|discard", "window?:string"], example: #"-d '{"action":"resume"}'"#)
        ep("GET", "/context/system", "Mac context snapshot/config (calendar/reminders/notes/mail summary) and per-source permission state", example: "…/context/system")
        ep("POST", "/context/system/config", "Enable/disable Mac context and per-source switches (calendar/reminders/notes/mail)", params: ["enabled?:bool", "calendar?:bool", "reminders?:bool", "notes?:bool", "mail?:bool"], example: #"-d '{"enabled":true}'"#)
        ep("POST", "/context/system/refresh", "Force a Mac context refresh now (cached snapshot is what the next agent turn sees)", example: "-d '{}'")
        ep("POST", "/context/system/seed", "DEBUG-only: inject a fake Mac context snapshot for E2E", params: ["snapshot:object"], example: #"-d '{"snapshot":{"capturedAt":0,"notes":[{"title":"n"}]}}'"#)
        ep("GET", "/context/packs", "Context Packs visible to the live session (name/items + attached ids)", example: "…/context/packs")
        ep("POST", "/context/packs", "Create a Context Pack from explicit items (kind/title/source/excerpt); profile follows the live session", params: ["name:string", "items:array"], example: #"-d '{"name":"Research","items":[{"kind":"text","title":"Note","source":"","excerpt":"..."}]}'"#)
        ep("POST", "/context/packs/capture", "Capture the current window's tabs into a Context Pack (optional tabIDs subset) and attach it", params: ["name:string", "tabIDs?:array"], example: #"-d '{"name":"Research"}'"#)
        ep("POST", "/context/packs/attach", "Attach/detach a Context Pack to the live conversation (or a target window)", params: ["id:uuid", "attached?:bool", "window?:uuid"], example: #"-d '{"id":"…","attached":true}'"#)
        ep("POST", "/context/packs/remove", "Delete a Context Pack", params: ["id:uuid"], example: #"-d '{"id":"…"}'"#)
        ep("GET", "/purchases", "Purchase policy, local ledger and today/month summary (DPP checkout only; no card data)", example: "…/purchases")
        ep("GET", "/purchases/intent", "Read the current checkout page's declared orderSummary (read-only; does not place an order)", example: "…/purchases/intent")
        ep("POST", "/purchases/policy", "Update purchase limits/merchant lists (limits only block; every order still asks for confirmation)", params: ["enabled?:bool", "currency?:string", "perPurchaseLimit?:number|null", "dailyLimit?:number|null", "monthlyLimit?:number|null", "blockedMerchants?:array", "trustedMerchants?:array"], example: #"-d '{"enabled":true,"currency":"CNY","perPurchaseLimit":500}'"#)
        ep("POST", "/purchases/check", "Read-only purchase-intent policy check (does not execute place-order)", params: ["merchant:string", "total?:number|string", "currency?:string", "host?:string", "pageURL?:string", "profile?:string", "actionName?:string", "origin?:user|background"], example: #"-d '{"merchant":"Demo","total":129,"currency":"CNY","host":"shop.example"}'"#)
        ep("POST", "/purchases/clear", "Clear the local purchase ledger (confirm:true required)", params: ["confirm:bool"], example: #"-d '{"confirm":true}'"#)
        ep("GET", "/purchases/ordinary", "Ordinary-page checkout guard state (enabled + allow-list; DPP checkout unaffected)", example: "…/purchases/ordinary")
        ep("POST", "/purchases/ordinary", "Enable/disable the ordinary-page checkout guard or replace its allow-list", params: ["enabled?:bool", "allowHosts?:array"], example: #"-d '{"enabled":true,"allowHosts":["shop.example"]}'"#)
        ep("POST", "/purchases/detect", "Read-only ordinary checkout detection on the selected tab (button text + labeled total; never reads inputs or clicks)", params: ["selector?:string", "ref?:string", "text?:string", "x?:double", "y?:double", "debug?:bool (include raw features)"], example: #"-d '{"text":"Buy now"}'"#)
        ep("GET", "/outbound", "Outbound policy, local ledger and send/deny counts (no message bodies)", example: "…/outbound")
        ep("POST", "/outbound/policy", "Update outbound rate limits and blocked recipients/domains (limits only block; every send still asks)", params: ["enabled?:bool", "emailHourlyLimit?:int", "emailDailyLimit?:int", "dppHourlyLimit?:int", "dppDailyLimit?:int", "blockedRecipients?:array", "blockedDomains?:array"], example: #"-d '{"emailHourlyLimit":20,"emailDailyLimit":100}'"#)
        ep("POST", "/outbound/check", "Read-only outbound policy check (never sends)", params: ["channel?:email|dppAction", "recipients?:array", "to?:string", "subject?:string", "body?:string", "host?:string", "actionName?:string", "origin?:user|background"], example: #"-d '{"to":"a@example.com","body":"hi"}'"#)
        ep("POST", "/outbound/clear", "Clear the local outbound ledger (confirm:true required)", params: ["confirm:bool"], example: #"-d '{"confirm":true}'"#)
        ep("GET", "/agent/tasks", "Scheduled agent tasks (with per-task next-run token/cost forecast when history exists)", example: "…/agent/tasks")
        ep("POST", "/agent/tasks/forecast", "Read-only next-run forecast for one scheduled task: median tokens/USD from recent successful runs, today's remaining budget and whether the next run may exceed it", params: ["name:string"], example: #"-d '{"name":"daily digest"}'"#)
        ep("GET", "/agent/tasks/calendar", "Upcoming scheduled runs per task (from/to ISO-8601, default now..+7d)", params: ["from?:ISO-8601", "to?:ISO-8601", "count?:int (max 20)"], example: "…/agent/tasks/calendar")
        ep("POST", "/agent/tasks/evaluate", "Run the due-check now (E2E/debug; optional now=ISO-8601 simulates the clock); returns fired task names", params: ["now?:ISO-8601"], example: #"-d '{"now":"2026-12-15T09:01:00Z"}'"#)
        ep("POST", "/agent/tasks/dependencies", "Set a task's dependency list (all must succeed in the cycle before it fires; max 5; no cycles)", params: ["name:string", "dependsOn:[string]"], example: #"-d '{"name":"report","dependsOn":["fetchA","fetchB"]}'"#)
        ep("POST", "/agent/tasks/runs/seed", "Append a run record for a task (E2E/debug: drive dependency verdicts without delivering)", params: ["name:string", "success?:bool", "status?:string", "output?:string", "error?:string", "prompt?:string", "context?:string", "origin?:string", "at?:ISO-8601"], example: #"-d '{"name":"fetchA","success":true,"output":"ok"}'"#)
        ep("GET", "/agent/tasks/runs", "Task run history 2.0 (v0.9.25 ④-1): newest first, with failure category, prompt/context/origin", params: ["name?:string", "limit?:int (max 100)"], example: "…/agent/tasks/runs?name=nightly")
        ep("POST", "/agent/tasks/rerun", "Replay a historical run by id using its saved prompt/context (new RunRecord origin=rerun; task must exist and not be running; 60s cooldown; v0.9.25 ④-1)", params: ["runId:string"], example: #"-d '{"runId":"<uuid>"}'"#)
        ep("POST", "/agent/handoff", "Hand the current delivery session's conversation to another window (target takes over; source returns to a fresh conversation)", params: ["window:string (live session id from GET /agent/windows)"], example: #"-d '{"window":"…"}'"#)
        ep("GET", "/agent/crew", "Tab Crew status (per-subtask progress + reports)", example: "…/agent/crew")
        ep("POST", "/agent/crew/cancel", "Cancel the whole crew (or one subtask)", params: ["index?:int"], example: "-d '{}'")
        ep("POST", "/agent/crew-dispatch", "Dispatch a crew (objective + subtasks); MCP crewDispatch maps here", params: ["objective:string", "tasks:array[{url?,instruction,dependsOn?,persona?,model?}] (persona = roster name/id, tab mode only)", "isolated?:bool (ephemeral container, wiped on settle)", "windowMode?:bool (persona/model rejected in window mode)"], example: "-d '{\"objective\":\"compare\",\"tasks\":[{\"url\":\"https://a\",\"instruction\":\"price of X\",\"persona\":\"Researcher\",\"model\":\"cheap-model\"}]}'")
        ep("POST", "/agent/tasks/create", "Create task", params: ["name:string", "prompt?:string", "minutes?:int | hour+minute(+weekday 1=Sun…7=Sat, +monthlyDay 1–28) | onceAt:ISO-8601 (one-time; disables itself after firing)", "lastFiredAt?:ISO-8601 (E2E: backdate for catch-up)", "retries?:int (0-3; per-task override)", "jobTemplate?:string (run a command template; prompt unused)", "window?:uuid (target a specific window; default = newest)", "builtin?:string (weeklyReport = built-in report pipeline; prompt unused)", "dailyTokenBudget?:int (v0.9.1: skip runs after today's usage reaches this)"], example: #"-d '{"name":"t","prompt":"p","minutes":30}'"#)
        ep("POST", "/agent/tasks/remove", "Remove by name", params: ["name:string"], example: "-d '{\"name\":\"t\"}'")
        ep("POST", "/agent/tasks/timezone", "Set a task's time zone (v0.9.21 ④-2): IANA identifier like Asia/Shanghai; empty = this Mac; unknown identifiers fall back to this Mac (valid=false)", params: ["name:string", "timeZone:string"], example: #"-d '{"name":"nightly","timeZone":"Asia/Shanghai"}'"#)
        ep("POST", "/agent/tasks/budget", "Set a task's daily token budget (v0.9.1; tokens=0 clears it)", params: ["name:string", "tokens:int"], example: #"-d '{"name":"t","tokens":100000}'"#)
        ep("GET", "/agent/tasks/triggers", "Event triggers (folder/deeplink/feed/webhook) with armed state, last fire time, excludeKeywords/conditions/lastSkipReason and webhook listening state/URLs", example: "…/agent/tasks/triggers")
        ep("POST", "/agent/tasks/conditions/test", "Test task trigger conditions without firing (v0.9.26 ④-1): payload object or JSON string for webhook, or feed object {title,summary,link,author,publishedAt}", params: ["name:string", "payload?:object|string", "feed?:object"], example: #"-d '{"name":"deploy hook","payload":{"event":"deploy","branch":"main"}}'"#)
        ep("POST", "/agent/tasks/conditions", "Replace a task trigger's conditions/excludeKeywords (validated; empty array clears)", params: ["name:string", "conditions?:[object]", "excludeKeywords?:[string]"], example: #"-d '{"name":"deploy hook","conditions":[{"path":"event","op":"equals","value":"deploy"}]}'"#)
        ep("POST", "/agent/tasks/webhook/rotate", "Rotate a webhook task's token (old URL stops working immediately; v0.9.24 ④-1)", params: ["name:string"], example: #"-d '{"name":"deploy hook"}'"#)
        ep("POST", "/agent/tasks/webhook/signing", "Enable/disable/rotate/set/retire HMAC signature verification for a webhook task (v0.9.27 ④-1; v0.9.28 ④-1 timestamp/rotation grace): sender signs raw body, or with requireTimestamp=true sends X-Desire-Timestamp (Unix seconds, ±300s) and signs <timestamp>.<raw body>, with HMAC-SHA256 in X-Desire-Signature-256: sha256=<hex>; replays within 600s get 401 replay-detected; rotate accepts graceHours 0-168 (default 24, 0 clears old immediately); retire clears previous; full secret returned once on enable/rotate/set, triggers only expose hints/expiry", params: ["name:string", "action:enable|disable|rotate|set|retire", "secret?:string (32-128 hex, for set)", "requireTimestamp?:bool", "graceHours?:int (0-168, default 24, for rotate)"], example: #"-d '{"name":"deploy hook","action":"rotate","graceHours":24}'"#)
        ep("POST", "/agent/tasks/trigger", "Fire a task now via the event path (force defaults true)", params: ["name:string", "force?:bool"], example: #"-d '{"name":"nightly"}'"#)
        ep("POST", "/agent/tasks/fire", "Deliver prompt now (E2E)", params: ["name:string"], example: "-d '{\"name\":\"t\"}'")
        ep("POST", "/agent/tasks/continue", "Continue a chain step using its upstream's latest successful output", params: ["name:string"], example: #"-d '{"name":"report"}'"#)
        ep("POST", "/agent/tasks/chain", "Set/clear the completion chain (A → B; B's prompt may use {{prev.output}}, {{prev.output:N}}, {{prev.task}}, {{prev.artifacts}})", params: ["name:string", "chainTo?:string (empty clears)"], example: #"-d '{"name":"collect","chainTo":"report"}'"#)
        ep("GET", "/approvals", "Pending tool approval", example: "…/approvals")
        ep("POST", "/approvals/resolve", "Resolve approval", params: ["decision:string"], example: #"-d '{"decision":"allow_once"}'"#)
        ep("POST", "/approvals/simulate", "Arm a REAL pending approval (no model turn)", params: ["tool?:string", "arguments?:json-string", "risk?:readonly|sideEffect|dangerous", "batchCandidates?:int (E2E preview count)"], example: "-d '{}'")
        ep("GET", "/approvals/policy", "List approval rules (global and site-specific; host rules expose mode=decision)", example: "…/approvals/policy")
        ep("POST", "/approvals/policy/add", "Add or update an approval rule (legacy allow/deny; host optional)", params: ["tool:string", "decision:allow|deny", "host?:string"], example: #"-d '{"tool":"executeJS","host":"bank.example","decision":"deny"}'"#)
        ep("POST", "/approvals/policy/mode", "Set a tool's global approval mode (always allow / ask / disabled); site rules untouched", params: ["tool:string", "mode:allow|ask|deny"], example: #"-d '{"tool":"executeJS","mode":"ask"}'"#)
        ep("POST", "/approvals/policy/remove", "Remove approval rules by tool (host omitted removes only the global rule)", params: ["tool:string", "host?:string"], example: #"-d '{"tool":"executeJS","host":"bank.example"}'"#)
        ep("POST", "/approvals/policy/site-mode", "Set a site × tool approval mode (v0.9.29 ②-1): allow/deny upserts a host rule; ask removes it and falls back to the global mode; global rules untouched", params: ["tool:string", "host:string", "mode:allow|ask|deny"], example: #"-d '{"tool":"executeJS","host":"bank.example","mode":"deny"}'"#)
        ep("POST", "/approvals/policy/transfer", "Export/preview/apply/restore site tool rules (v0.9.30 ②-1): op=export returns schemaVersion=1 rules [{toolName,host,decision}] host-only (no id/timestamps/suspended/global); op=preview (+manifest/content/text/path/rules; ≤500 rules/512KB) returns planID/digest/expiresAt/baseRevision/kind/entries classifications new|conflict|unchanged|unknown-tool|invalid-host; op=apply (+planID, selectedEntryIDs, selectedAllowEntryIDs? explicit allow IDs, digest?) recalculates from plan, rejects stale-plan/allow-not-confirmed/invalid selections, writes local restricted backup before applying; op=restore returns diff preview from last backup (consistent keys default, conflicts explicit, later-created rules untouched), apply deletes backup after success", params: ["op:export|preview|apply|restore", "manifest?:object", "content?:object|string", "text?/json?:string", "rules?:array", "path?:string", "planID?:string", "selectedEntryIDs?:[string]", "selectedAllowEntryIDs?:[string]", "digest?:string"], example: #"-d '{\"op\":\"preview\",\"manifest\":{\"schemaVersion\":1,\"rules\":[{\"toolName\":\"executeJS\",\"host\":\"bank.example\",\"decision\":\"deny\"}]}}'"#)
        ep("POST", "/agent/revision/undo", "Undo an auto-revision (restore the original answer)", params: ["message:uuid", "window?:uuid"], example: #"-d '{"message":"…"}'"#)
        ep("GET", "/beforeunload", "beforeunload guard state", params: ["index?:int"], example: "…/beforeunload")
        ep("GET", "/auth/pending", "Pending HTTP Basic/Digest authentication prompt (host/realm; no secrets)", params: ["index?:int"], example: "…/auth/pending")
        ep("POST", "/auth/respond", "Answer the pending HTTP auth prompt (cancel=true cancels)", params: ["user?:string", "password?:string", "cancel?:bool", "index?:int"], example: #"-d '{"user":"ada","password":"secret"}'"#)
        ep("POST", "/beforeunload/resolve", "Resolve guard (leave=true navigates)", params: ["leave:bool", "index?:int"], example: "-d '{\"leave\":false}'")
        ep("GET", "/reader", "Reader-mode extraction state (includes style summary: fontFamily/pageWidth/maxWidth/textAlign/fontSize/lineSpacing)", params: ["index?:int"], example: "…/reader")
        ep("GET", "/reader/settings", "Reader typography settings: global, effective and site override (v0.9.27 ①-1 adds customColors background/text/accent/contrast)", params: ["host?:string"], example: "…/reader/settings?host=example.com")
        ep("POST", "/reader/settings", "Update reader typography (fontFamily:system|serif|sans|mono, pageWidth:narrow|normal|wide, textAlign:left|justify, fontSize:12-36, lineSpacing:1.0-3.0, theme:auto|light|sepia|dark|custom, customBackground/customText/customAccent:#RGB|#RRGGBB; forSite + host writes only keys differing from global)", params: ["host?:string", "forSite?:bool", "fontFamily?:string", "pageWidth?:string", "textAlign?:string", "fontSize?:int", "lineSpacing?:number", "theme?:string", "customBackground?:string", "customText?:string", "customAccent?:string"], example: ##"-d '{"theme":"custom","customBackground":"#FBF7EE","customText":"#2B2620","customAccent":"#2F6FEB"}'"##)
        ep("POST", "/reader/settings/clear-site", "Clear a site's reader typography override (falls back to global)", params: ["host:string"], example: #"-d '{"host":"example.com"}'"#)
        ep("POST", "/reader/translate", "Set the Reader translation target (empty/system = follow system; zh-Hans/zh-Hant/en/ja)", params: ["target?:string"], example: #"-d '{"target":"ja"}'"#)
        ep("GET", "/console", "Console messages", params: ["count?:int"], example: "…/console?count=20")
        // Misc
        ep("GET", "/settings", "A couple of global settings", example: "…/settings")
        ep("GET", "/permissions", "Per-site permission rules (camera/mic/location/popups/clipboardRead/notifications) for the privacy dashboard", example: "…/permissions")
        ep("POST", "/permissions", "Set a per-site permission rule; decision allow|deny|ask (ask = remove the rule). Omit decision to cycle ask→allow→deny→ask", params: ["host:string", "type:string (camera|microphone|geolocation|popups|clipboardRead|notifications)", "decision?:string"], example: #"-d '{"host":"example.com","type":"popups","decision":"deny"}'"#)
        ep("POST", "/page/continue-insecure", "Equivalent of the error page's 'Continue to the HTTP address' button (HTTPS-only mode)", params: ["index?:int"], example: #"-d '{}'"#)
        ep("POST", "/page/undo-edit", "Undo the most recent Agent form edits in a tab (fillForm/type/select); returns restored/skipped/conflicts", params: ["steps?:int", "index?:int"], example: "-d '{\"steps\":1}'")
        ep("GET", "/page/edits", "Page edit ledger for a tab (v0.9.22): batches recorded across navigation; values are masked", params: ["index?:int"], example: "…/page/edits?index=0")
        ep("GET", "/page/clicks", "Click ledger for a tab (v0.9.24 ③-1): recent main-frame clicks (selector/tag/text/link/page URL), memory-only across navigation", params: ["index?:int"], example: "…/page/clicks?index=0")
        ep("POST", "/page/clicks/draft", "Turn the tab's click ledger into a saved workflow draft (click steps + navigate on URL change; v0.9.24 ③-1)", params: ["index?:int", "name?:string"], example: "-d '{\"index\":0,\"name\":\"Checkout clicks\"}'")
        ep("POST", "/page/clicks/clear", "Clear a tab's click ledger (v0.9.24 ③-1)", params: ["index?:int"], example: "-d '{\"index\":0}'")
        ep("GET", "/page/edits/stack", "Undo/redo depth of a tab's page edit journals (page + agent worlds)", params: ["index?:int"], example: "…/page/edits/stack?index=0")
        ep("POST", "/page/edits/undo", "Undo the most recent page edit batches (same as /page/undo-edit; works across navigation)", params: ["steps?:int", "index?:int"], example: "-d '{\"steps\":1}'")
        ep("POST", "/page/edits/redo", "Redo (or re-apply after navigation) the most recent page edit batches", params: ["steps?:int", "index?:int"], example: "-d '{\"steps\":1}'")
        ep("POST", "/page/edits/clear", "Clear the page edit ledger and both journals for a tab", params: ["index?:int"], example: "-d '{\"index\":0}'")
        ep("POST", "/privacy/clear-site", "Delete all website data for one host (cookies, storage, cache; subdomains included)", params: ["host:string"], example: #"-d '{"host":"example.com"}'"#)
        ep("POST", "/privacy/clear", "Clear browsing data in a time range (range: pastHour|pastDay|pastWeek|allTime); each type defaults to true", params: ["range?:string", "cookies?:bool", "cache?:bool", "storage?:bool", "history?:bool"], example: #"-d '{"range":"pastDay","history":true}'"#)
        ep("POST", "/settings/https-only", "Toggle strict HTTPS-only mode (failed upgrades no longer fall back to HTTP); applies to new webviews", params: ["enabled:bool"], example: #"-d '{"enabled":true}'"#)
        ep("GET", "/privacy/site-data", "Website data records with their data types", example: "…/privacy/site-data")
        ep("GET", "/privacy/cookie-policy", "Cookie policy + third-party cookie rule status (v0.9.7)", example: "…/privacy/cookie-policy")
        ep("POST", "/privacy/cookie-policy", "Set cookie policy: always | never | onlyFromMainDocumentDomain (the latter compiles a real third-party block-cookies rule list)", params: ["policy:string"], example: #"-d '{"policy":"onlyFromMainDocumentDomain"}'"#)
        ep("GET", "/privacy/webrtc", "WebRTC JavaScript block state (peer connections + camera/mic/screen capture; applies to new tabs; not a network kill switch)", example: "…/privacy/webrtc")
        ep("POST", "/privacy/webrtc", "Enable/disable the WebRTC JavaScript block for new tabs", params: ["enabled:bool"], example: #"-d '{"enabled":true}'"#)
        ep("GET", "/mcp/catalog", "MCP prompts & resources catalog for one server (v0.9.28 ②-1): prompt argument declarations + resource uri/name/description/mimeType; unknown server error", params: ["server:string"], example: "…/mcp/catalog?server=local")
        ep("POST", "/mcp/prompt", "Render an MCP prompt through the workbench: validates declared arguments (required/4000 chars, unknown ignored) before calling the server; returns text + truncated flag (20,000 chars cap); Error: prefix on failure", params: ["server:string", "name:string", "arguments?:object"], example: #"-d '{"server":"local","name":"summarize","arguments":{"topic":"MCP"}}'"#)
        ep("POST", "/mcp/resource", "Read an MCP resource via the workbench: URI must belong to that server's cached list; returns text + truncated flag (60,000 chars cap); Error: prefix on failure", params: ["server:string", "uri:string"], example: #"-d '{"server":"local","uri":"file:///tmp/readme.txt"}'"#)
        ep("POST", "/mcp/catalog/refresh", "Re-fetch prompts/list + resources/list for an MCP server (replaces cache on success, keeps old cache on failure) and return the refreshed catalog", params: ["server:string"], example: #"-d '{"server":"local"}'"#)
        ep("GET", "/mcp", "MCP server configs + tools", example: "…/mcp")
        ep("POST", "/mcp/remove", "Remove an MCP server by name", params: ["name:string"], example: #"-d '{"name":"local"}'"#)
        ep("POST", "/mcp/tools", "Enable or disable one tool of an MCP server (disabled tools leave the tool list and the prompt)", params: ["name:string", "tool:string", "enabled:bool"], example: #"-d '{"name":"remote","tool":"deleteRepo","enabled":false}'"#)
        ep("POST", "/mcp/approval", "Force every tool on a server to ask for approval (overrides tool annotations)", params: ["name:string", "require:bool"], example: #"-d '{"name":"remote","require":true}'"#)
        ep("POST", "/mcp/token", "Set or clear an MCP server's bearer token (stored in the Keychain, never in mcp-servers.json)", params: ["name:string", "token:string"], example: #"-d '{"name":"remote","token":"…"}'"#)
        ep("POST", "/mcp/inherit", "Toggle whether a stdio MCP server inherits the app environment (default off for new servers)", params: ["name:string", "inherit:bool"], example: #"-d '{"name":"local","inherit":true}'"#)
        ep("GET", "/mcp/oauth", "OAuth state of an MCP server (authorized / authorization required)", params: ["name:string"], example: "…/mcp/oauth?name=remote")
        ep("POST", "/mcp/oauth/start", "Discover the authorization server, register a client and return the PKCE authorization URL (no browser)", params: ["name:string"], example: #"-d '{"name":"remote"}'"#)
        ep("POST", "/mcp/oauth/complete", "Exchange an authorization code for tokens, store them in the Keychain and reconnect", params: ["name:string", "code:string", "state:string"], example: #"-d '{"name":"remote","code":"…","state":"…"}'"#)
        ep("POST", "/mcp/oauth/signout", "Delete the OAuth tokens of an MCP server", params: ["name:string"], example: #"-d '{"name":"remote"}'"#)
        ep("POST", "/mcp/sampling", "Allow or deny a server's use of the local model (sampling); requireApproval turns on per-request consent", params: ["name:string", "allow:bool", "requireApproval?:bool"], example: #"-d '{"name":"local","allow":true,"requireApproval":true}'"#)
        ep("GET", "/mcp/sampling", "Pending per-request sampling consent (id/server/summary/maxTokens/model); resolve with /mcp/sampling/resolve", example: "…/mcp/sampling")
        ep("POST", "/mcp/sampling/resolve", "Decide a pending sampling request: allow (once), always or deny", params: ["id?:string", "decision:allow|always|deny"], example: #"-d '{"decision":"deny"}'"#)
        ep("POST", "/mcp/roots", "Allow or deny a server's roots/list access to the agent workspace; directories adds extra folders", params: ["name:string", "allow:bool", "directories?:[string]"], example: #"-d '{"name":"local","allow":true,"directories":["/tmp"]}'"#)
        ep("GET", "/mcp/guards", "Argument guards of an MCP server", params: ["name:string"], example: "…/mcp/guards?name=local")
        ep("POST", "/mcp/guards", "Replace an MCP server's argument guards (checked before approval)", params: ["name:string", "guards:array"], example: #"-d '{"name":"local","guards":[{"tool":"writeThing","argument":"path","mode":"prefix","value":"/tmp/agent"}]}'"#)
        ep("GET", "/mcp/elicitation", "Pending MCP elicitation form (if any)", example: "…/mcp/elicitation")
        ep("POST", "/mcp/elicitation/resolve", "Answer the pending elicitation form", params: ["action:string (accept|decline|cancel)", "content?:object"], example: #"-d '{"action":"accept","content":{"name":"x"}}'"#)
        ep("GET", "/protocol/inspect", "Inspect the DPP protocol of the current page (views/signals/actions/context/warnings)", params: [], example: "…/protocol/inspect")
        ep("GET", "/search/everything", "Unified search across open tabs / history / bookmarks / reading list (Search Everywhere panel query)", params: ["q:string"], example: "…/search/everything?q=github")
        ep("POST", "/find/other-tabs", "Find text inside every open tab (all windows): per-tab match count + first-hit snippet (same scan as the find bar's other-tabs popover)", params: ["q:string", "exclude?:uuid"], example: #"-d '{"q":"invoice"}'"#)
        ep("GET", "/index/status", "On-device semantic index state: per-source item count, bytes, last build, enabled flags", example: "…/index/status")
        ep("POST", "/index/rebuild", "Rebuild the semantic index (all enabled sources, or one via source)", params: ["source?:history|bookmark|excerpt|highlight|conversation"], example: "-d '{}'")
        ep("POST", "/index/clear", "Delete semantic index shards (all, or one source)", params: ["source?:string"], example: "-d '{}'")
        ep("GET", "/search/semantic", "Semantic search over the on-device index (same-language shard; literal search remains primary)", params: ["q:string", "limit?:int (default 20)", "source?:string", "minScore?:float (diagnostic override)"], example: "…/search/semantic?q=offline%20reading")
        ep("GET", "/spotlight/status", "Spotlight indexing state (enabled / last indexed count / last error)", example: "…/spotlight/status")
        ep("POST", "/spotlight/rebuild", "Re-index history/bookmarks/excerpts into Spotlight now", example: "-d '{}'")
        ep("POST", "/tabs/digest", "Summarize all open tabs in the background (per-tab digest + overview with [n] citations; lands as session note + notification)", params: ["urls?:[string]", "maxCharsPerTab?:int"], example: "-d '{}'")
        ep("GET", "/tabs/digest", "Latest tab digest state (running/done/total/digest/sources)", example: "…/tabs/digest")
        ep("POST", "/tabs/ask", "Answer a question from the open tabs with [n] citations (one side-model call)", params: ["question:string", "urls?:[string]", "maxTabs?:int", "maxCharsPerTab?:int"], example: #"-d '{"question":"这几篇的主要观点是否一致？"}'"#)
        ep("GET", "/promotion/state", "Operations workbench: goals, posts (with metric history + growth), accounts (snapshots + growth), lessons, progress, digest (shared with the agent's promotionBrief tool)", example: "…/promotion/state")
        ep("GET", "/promotion/campaigns", "Operations campaigns (v0.8.2) with linked post counts and next scheduled draft", example: "…/promotion/campaigns")
        ep("POST", "/promotion/campaign/generate", "Generate a campaign + per-platform drafts from a release brief (deterministic, no model); drafts are never auto-published", params: ["version:string", "title?:string", "objective?:string", "productURL?:string", "highlights:[string]", "platforms?:[string]", "audience?:string", "cta?:string", "goal?:string", "startDate?:yyyy-MM-dd"], example: #"-d '{"version":"0.8.2","highlights":["后台任务","运营驾驶舱"],"platforms":["X","V2EX","小红书"]}'"#)
        ep("POST", "/promotion/campaign/status", "Update a campaign status (planning/drafting/scheduled/publishing/review/done/archived)", params: ["id:string", "status:string"], example: #"-d '{"id":"<uuid>","status":"scheduled"}'"#)
        ep("POST", "/promotion/campaign/remove", "Remove a campaign (linked posts are kept, link cleared)", params: ["id:string"], example: #"-d '{"id":"<uuid>"}'"#)
        ep("POST", "/promotion/publish/prepare", "Open the channel composer in a new tab and fill the draft's title/body — NEVER publishes; the human presses Publish", params: ["id:string", "composerURL?:string (test override)"], example: #"-d '{"id":"<post-uuid>"}'"#)
        ep("GET", "/promotion/mentions/sources", "Mention-radar sources (search/community URL templates)", example: "…/promotion/mentions/sources")
        ep("POST", "/promotion/mentions/source", "Add/remove/toggle a mention-radar source", params: ["action:add|remove|toggle", "name?:string", "platform?:string", "searchURL?:string (use {query})", "id?:uuid", "enabled?:bool"], example: #"-d '{"action":"add","name":"DuckDuckGo","platform":"Web","searchURL":"https://duckduckgo.com/html/?q={query}"}'"#)
        ep("POST", "/promotion/mentions/scan", "Scan enabled sources off-screen for a keyword; new links go to the interaction ledger (deduped)", params: ["query:string", "limit?:int"], example: #"-d '{"query":"Desire browser"}'"#)
        ep("POST", "/promotion/share", "Build a ready-to-post Desire caption + UTM link for a channel (no network, no posting)", params: ["channel?:string (X/小红书/V2EX/掘金/即刻/Hacker News)", "version?:string"], example: #"-d '{"channel":"X"}'"#)
        ep("POST", "/research/briefs", "Start a web research brief (background job): search → fetch → read → compose with citations. Returns the brief id", params: ["topic:string", "urls?:array (skip search, research these pages)", "depth?:int(3-12)", "language?:string", "template?:summary|compare|timeline"], example: #"-d '{"topic":"macOS browser architectures","depth":5}'"#)
        ep("GET", "/research/briefs", "List research briefs (id/topic/state/sources/createdAt)", example: "…/research/briefs")
        ep("GET", "/research/briefs/state", "One brief's full document + rendered markdown", params: ["id:uuid"], example: "…/research/briefs/state?id=<uuid>")
        ep("POST", "/research/briefs/cancel", "Cancel a running brief", params: ["id:uuid"], example: #"-d '{"id":"<uuid>"}'"#)
        ep("POST", "/research/briefs/delete", "Delete a brief's stored files", params: ["id:uuid"], example: #"-d '{"id":"<uuid>"}'"#)
        ep("POST", "/research/briefs/export", "Copy the rendered brief to Downloads/Research/", params: ["id:uuid"], example: #"-d '{"id":"<uuid>"}'"#)
        ep("POST", "/research/briefs/toexcerpts", "Add one verified quote per source to Excerpts", params: ["id:uuid"], example: #"-d '{"id":"<uuid>"}'"#)
        ep("GET", "/excerpts", "Excerpt library (id/kind/title/source/createdAt)", params: ["limit?:int"], example: "…/excerpts")
        ep("POST", "/excerpts/delete", "Delete one excerpt", params: ["id:uuid"], example: #"-d '{"id":"<uuid>"}'"#)
        ep("POST", "/video/batch", "Batch trim/concat videos in a folder (mp4/mov/m4v). trim writes <name>-trimmed.mp4 into Trimmed/, concat joins name order into Merged/merged.mp4. Returns a job id; poll GET /jobs for progress/results", params: ["folder:string", "start?:number", "end?:number", "concat?:bool", "recursive?:bool", "height?:number", "audioOnly?:bool"], example: #"-d '{"folder":"~/Movies/clips","start":3,"end":42}'"#)
        ep("GET", "/jobs", "Unified job ledger (publish/mention scan/campaign…) with states, artifacts and receipts", params: ["limit?:int", "q?:string"], example: "…/jobs?q=export")
        ep("GET", "/jobs/interrupted", "Jobs interrupted by the last app exit (resumable flag included)", example: "…/jobs/interrupted")
        ep("POST", "/jobs/interrupted/resume", "Resume a resumable interrupted job as a new job (currently background commands)", params: ["id:uuid"], example: #"-d '{"id":"<uuid>"}'"#)
        ep("GET", "/artifacts", "Artifact index derived from the job ledger (deduped by path, newest wins)", params: ["kind?:string (folder|image|video|audio|pdf|document|archive|data|other)", "days?:int (0=all)"], example: "…/artifacts?kind=folder&days=7")
        ep("POST", "/jobs/run", "Start an allowlisted CLI tool in the background (argv-only, no shell); returns a job id immediately", params: ["tool:string", "args?:string[]", "title?:string", "cwd?:string", "timeoutMinutes?:number", "report?:notify|resume|none", "conversationId?:uuid"], example: #"-d '{"tool":"python3","args":["-c","print(1)"],"title":"smoke"}'"#)
        ep("POST", "/jobs/watch", "Watch one or more jobs; one completion note/notification when ALL reach a terminal state", params: ["ids?:string[]", "kind?:string", "mode?:notify|resume|handle", "conversationId?:uuid", "condition?:terminal|failed|progress|logMatch|heartbeat|failureRate|stalled", "failureRate?:double", "stalledMinutes?:int"], example: #"-d '{"ids":["<uuid>"],"mode":"notify"}'"#)
        ep("POST", "/jobs/cancel", "Cancel background jobs (command/download/batch/export): one id or ids[] for a batch with per-job results", params: ["id?:uuid", "ids?:[uuid]"], example: #"-d '{"id":"<uuid>"}'"#)
        ep("POST", "/jobs/pause", "Pause a running background command (SIGSTOP to its process group; timeout does not advance while paused) (v0.9.5)", params: ["id:uuid"], example: #"-d '{"id":"<uuid>"}'"#)
        ep("POST", "/jobs/resume", "Resume a paused background command (SIGCONT; same log, timeout continues) (v0.9.5)", params: ["id:uuid"], example: #"-d '{"id":"<uuid>"}'"#)
        ep("POST", "/jobs/retry", "Retry a failed background command as a NEW job", params: ["id:uuid"], example: #"-d '{"id":"<uuid>"}'"#)
        ep("GET", "/jobs/chains", "Job chains (v0.9.21 ④-1): per chain — state (running|finished|stopped), stopReason, step states (done|failed|pending|running|cancelled|unknown), jobID per started step, stepArtifacts and resumeFrom (1-based step a stopped chain would continue at; null when it cannot resume)", example: "…/jobs/chains")
        ep("POST", "/jobs/chains/resume", "Continue a stopped chain from its first unfinished step (finished steps are not re-run). chainID or name; patch maps 1-based step numbers to {param: value} for the resume step and later", params: ["chainID?:uuid", "name?:string", "patch?:object"], example: #"-d '{"chainID":"<uuid>","patch":{"2":{"format":"pdf"}}}'"#)
        ep("POST", "/jobs/chains/cancel", "Cancel a running chain: it stops advancing and the step's command job is cancelled too", params: ["chainID:uuid"], example: #"-d '{"chainID":"<uuid>"}'"#)
        ep("GET", "/tools/batch", "Current batch-tool run: running/progress/detail/summary and per-file results", example: "…/tools/batch")
        ep("POST", "/tools/batch", "Run a pure file batch in the background: regexReplace | hash | encoding (sources are never modified; returns a job id)", params: ["action:string", "paths?:string[]", "path?:string", "pattern?:string", "template?:string", "algorithm?:string", "fromEncoding?:string", "toEncoding?:string", "textEncoding?:string", "outputDir?:string"], example: #"-d '{"action":"hash","paths":["/tmp/a.txt"],"algorithm":"sha256"}'"#)
        ep("POST", "/tools/batch/cancel", "Cancel the running batch-tool job", example: "-d '{}'")
        ep("GET", "/jobs/log", "Tail a background command's log file", params: ["id:uuid", "lines?:int"], example: "…/jobs/log?id=<uuid>&lines=40")
        ep("GET", "/jobs/watches", "List job watchers (active/delivered/resume state)", example: "…/jobs/watches")
        ep("GET", "/books", "Local ebook library (id/title/author/format/progress/chapterCount/favorite/collection/highlights)", example: "…/books")
        ep("POST", "/books/import-web", "Save an article HTML fragment as an offline HTML book in the library (images localized, same URL dedupes)", params: ["title?:string", "html:string", "url?:string"], example: #"-d '{"title":"Article","html":"<p>…</p>","url":"https://example.com/a"}'"#)
        ep("POST", "/books/remove", "Remove a book from the library (deleteFiles=false keeps the copy on disk)", params: ["id:uuid", "deleteFiles?:bool"], example: #"-d '{"id":"<uuid>","deleteFiles":true}'"#)
        ep("POST", "/artifacts/read", "Read an artifact's content for preview — path must be in the artifact index; text ≤256KB or image ≤5MB", params: ["path:string"], example: #"-d '{"path":"/Users/me/Downloads/out.md"}'"#)
        ep("POST", "/jobs/action", "Dismiss an active job / delete a job / clear finished jobs / approve or deny a background approval", params: ["action:dismiss|delete|clearFinished|approve|deny", "id?:uuid"], example: #"-d '{"action":"clearFinished"}'"#)
        ep("GET", "/playbooks", "Operations playbooks (parameterized runnable prompts)", example: "…/playbooks")
        ep("POST", "/playbooks/run", "Compose a playbook with values and send it to the live agent session (no auto-publish)", params: ["id:uuid", "values?:object"], example: #"-d '{"id":"<uuid>","values":{"focus":"pricing"}}'"#)
        ep("POST", "/playbooks/schedule", "Schedule a playbook with its default parameter values (dailyAt or everyMinutes) / remove it", params: ["id:uuid", "action?:schedule|remove", "dailyAt?:HH:MM", "everyMinutes?:int"], example: #"-d '{"id":"<uuid>","dailyAt":"09:00"}'"#)
        ep("POST", "/dataset/collect", "Deterministic list→CSV collection (row selector + field selectors + pagination) or {name} to run a saved spec and diff its snapshot; writes to Downloads, creates a Job", params: ["url:string", "rowSelector:string", "fields:[{key,selector}]|fieldsText:string", "pagination?:none|next|url|scroll", "nextSelector?:string", "urlTemplate?:string", "maxPages?:int", "maxRows?:int", "dedupeKey?:string", "fileName?:string"], example: #"-d '{"url":"https://…","rowSelector":".item","fieldsText":"title=.title\nprice=.price"}'"#)
        ep("GET", "/dataset/specs", "Saved dataset specs (name, URL, field count, dedupe key)", example: "…/dataset/specs")
        ep("POST", "/dataset/specs", "Save a named dataset spec (same params as /dataset/collect + name)", params: ["name:string", "url:string", "rowSelector:string", "fieldsText:string"], example: #"-d '{"name":"prices","url":"https://…","rowSelector":".item","fieldsText":"name=.name\nprice=.price","dedupeKey":"name"}'"#)
        ep("POST", "/dataset/specs/remove", "Delete a named dataset spec and its snapshot", params: ["name?:string", "id?:uuid"], example: #"-d '{"name":"prices"}'"#)
        ep("GET", "/dataset/diff", "Last snapshot diff for a named spec (added/removed/at/truncated)", params: ["name:string"], example: "…/dataset/diff?name=prices")
        ep("POST", "/promotion/goal", "Add a promotion goal", params: ["title:string", "objective?:string", "platforms?:array", "targetPosts?:int", "dueDate?:string(yyyy-MM-dd|ISO8601)"], example: #"-d '{"title":"v0.7.15 发布宣传","platforms":["掘金"],"targetPosts":2}'"#)
        ep("POST", "/promotion/goal/active", "Activate or deactivate a promotion goal (v0.8.95: the change now syncs via updatedAt)", params: ["id:string", "active:bool"], example: #"-d '{"id":"<uuid>","active":false}'"#)
        ep("POST", "/promotion/goal/remove", "Remove a promotion goal by id (posts keep their history, link cleared)", params: ["id:string"], example: #"-d '{"id":"<uuid>"}'"#)
        ep("POST", "/promotion/post", "Save or update a workbench post (idea/draft/published; pass id to update, plannedFor=yyyy-MM-dd) — same semantics as the agent's promotionSave tool", params: ["id?:string", "platform?:string", "title?:string", "body?:string", "status?:idea|draft|published", "url?:string", "goal?:string", "plannedFor?:string", "variant?:string (A/B label)"], example: #"-d '{"platform":"掘金","title":"…","body":"…","status":"draft","plannedFor":"2026-10-20"}'"#)
        ep("POST", "/promotion/metrics", "Record engagement metrics for a post by id or published URL", params: ["idOrURL:string", "views?:int", "likes?:int", "comments?:int"], example: #"-d '{"idOrURL":"https://…","views":320,"likes":12}'"#)
        ep("POST", "/promotion/post/remove", "Remove a promotion post by id", params: ["id:string"], example: #"-d '{"id":"<uuid>"}'"#)
        ep("POST", "/promotion/account", "Register/update an operations account (upsert by domain+platform+handle)", params: ["platform:string", "handle:string", "domain?:promotion|media|ecommerce", "url?:string", "note?:string"], example: #"-d '{"platform":"掘金","handle":"siwi","domain":"media"}'"#)
        ep("POST", "/promotion/account/metrics", "Append an account snapshot (followers/views/likes) by id, exact handle or URL", params: ["idOrHandle:string", "followers?:int", "views?:int", "likes?:int"], example: #"-d '{"idOrHandle":"siwi","followers":1280}'"#)
        ep("POST", "/promotion/account/remove", "Remove an account by id", params: ["id:string"], example: #"-d '{"id":"<uuid>"}'"#)
        ep("POST", "/promotion/lesson", "Record an operations lesson (exact duplicates are skipped)", params: ["text:string", "domain?:promotion|media|ecommerce", "platform?:string"], example: #"-d '{"text":"掘金长文数据优于短沸点","platform":"掘金"}'"#)
        ep("POST", "/promotion/lesson/remove", "Remove a lesson by id", params: ["id:string"], example: #"-d '{"id":"<uuid>"}'"#)
        ep("POST", "/promotion/review", "Schedule (idempotent) or remove an operations automation task", params: ["kind?:dailyCollect|weeklyReview|dailyTopics|mentionScan", "action?:schedule|remove"], example: #"-d '{"kind":"dailyTopics"}'"#)
        ep("GET", "/promotion/report", "Operations weekly report as Markdown (shared with the promotionReport tool and the panel's copy button)", params: ["periodDays?:int"], example: "…/promotion/report?periodDays=7")
        ep("POST", "/promotion/interaction", "Log interaction(s) (comments/DMs/reviews) into the ledger — single object or {items:[…]}, duplicates skipped", params: ["platform?:string", "author?:string", "text?:string", "kind?:comment|dm|mention|review", "url?:string", "postTitle?:string", "items?:array"], example: #"-d '{"platform":"掘金","author":"u1","text":"好文！","url":"https://…"}'"#)
        ep("POST", "/promotion/interaction/reply", "Draft/close one interaction: store reply text and/or set status", params: ["id:string", "reply?:string", "status?:replied|ignored|pending"], example: #"-d '{"id":"<uuid>","reply":"谢谢支持！","status":"replied"}'"#)
        ep("POST", "/promotion/interaction/remove", "Remove an interaction by id", params: ["id:string"], example: #"-d '{"id":"<uuid>"}'"#)
        ep("GET", "/page/extract", "Run the agent's pageExtract tool against the selected tab (same implementation, read-only)", params: ["view:string", "all?:bool"], example: "…/page/extract?view=stories")
        ep("POST", "/page/dpp-action", "Run a declared DPP action via the agent toolchain — local-effect actions only (persist/outbound go through the agent approval loop)", params: ["name:string", "args?:object"], example: #"-d '{"name":"fill-article-title","args":{"title":"hi"}}'"#)
        ep("GET", "/dpp/modes", "Per-site DPP event automation modes (off/draft/auto)", example: "…/dpp/modes")
        ep("GET", "/dpp/events/recent", "Recent DPP event decisions (fired/suppressedOff/debounced/rateLimited/noDeliveryTarget) with suppression reasons", params: ["host?:string"], example: "…/dpp/events/recent?host=example.com")
        ep("GET", "/dpp/events/journal", "Persisted DPP event journal (pending/live) filtered by host", params: ["host?:string", "limit?:int"], example: "…/dpp/events/journal?limit=20")
        ep("POST", "/dpp/events/drain", "Drain pending event journal through the resident policy (E2E/helper)", example: "-d '{}'")
        ep("POST", "/dpp/events/retry", "Reset dead-letter DPP events so the next drain can retry", params: ["ids:[uuid]"], example: #"-d '{"ids":["<uuid>"]}'"#)
        ep("GET", "/dpp/events/budget", "Per-host DPP event turn/token budget for today", example: "…/dpp/events/budget")
        ep("POST", "/dpp/events/simulate", "Deliver a synthetic DPP event through the normal mode/debounce/rate/approval pipeline (debug a site's draft/auto setup)", params: ["host:string", "name:string", "detail?:object"], example: #"-d '{"host":"example.com","name":"price-drop","detail":{"price":"99"}}'"#)
        ep("POST", "/dpp/mode", "Set the DPP event automation mode for a host", params: ["host:string", "mode:string(off|draft|auto)"], example: #"-d '{"host":"example.com","mode":"draft"}'"#)
        ep("GET", "/dpp/action-approvals", "Per-action DPP approvals (host × action; decision allow|deny; deny wins)", example: "…/dpp/action-approvals")
        ep("POST", "/dpp/action-approvals/allow", "Allow a DPP page action for a host (does not override an existing deny)", params: ["host:string", "action:string"], example: #"-d '{"host":"a.b","action":"submit"}'"#)
        ep("POST", "/dpp/action-approvals/deny", "Deny a DPP page action for a host (v0.9.23 ⑩: persisted; checked before allow/site grants)", params: ["host:string", "action:string"], example: #"-d '{"host":"a.b","action":"submit"}'"#)
        ep("POST", "/dpp/action-approvals/revoke", "Revoke a DPP action approval/deny by id or host+action", params: ["id?:uuid", "host?:string", "action?:string"], example: #"-d '{"host":"a.b","action":"submit"}'"#)
        ep("GET", "/whiteboard", "Current conversation's whiteboard blocks (type/title/contentLength/200-char preview; ?conversationId= override; ?format=readout|markdown|png — png returns the share-card image as base64)", example: "…/whiteboard")
        ep("POST", "/whiteboard", "Drive the whiteboard: action=render (replace) | append | insert (with index) | clear | get (read back) | undo/redo | edit/delete/move (single block by 1-based index) | comment/comment-resolve/comment-delete (v0.7.24); blocks = [{type: mermaid|chart|note|table|image, title?, content}]", params: ["action?:string", "title?:string", "blocks?:array", "index?:int", "includeContent?:bool (get 时带完整内容与 sha256)", "delta?:int", "content?:any", "text?:string (comment)", "blockIndex?:int (comment target, 1-based; omit = whole board)", "commentId?:string", "conversationId?:string"], example: #"-d '{"action":"append","blocks":[{"type":"note","title":"备注","content":"hi"}]}'"#)
        ep("POST", "/whiteboard/export", "Export the current conversation's whiteboard as PNG files or a minimal PPTX (format=pptx: note/table → text slides, diagrams → one image slide per block): whole board (share card) or one file per block — the same files the Send To menu uses", params: ["format:png|pptx", "perBlock?:bool", "width?:int (default 1280)", "dir?:string (default Downloads)", "conversationId?:string"], example: #"-d '{"format":"png","perBlock":true,"dir":"/tmp"}'"#)
        ep("POST", "/creative/handoff", "Creative handoff (v0.8.91 item 10) — the same code path as the Send To menus: send an image file / the clipboard image / the current whiteboard to the image editor, the whiteboard, VideoPro or a pin", params: ["source:file|clipboard|whiteboard", "destination:imagePro|whiteboard|videoPro|pin|phone", "path?:string (source=file)", "url?:string (http(s) address — enables phone)", "title?:string", "mode?:whole|perBlock (whiteboard → VideoPro)", "motion?:bool (default true)", "dir?:string"], example: #"-d '{"source":"file","path":"/tmp/a.png","destination":"pin"}'"#)
        ep("GET", "/dpp/config", "Agent-side DPP config (enabled / promptHints / defaultEventMode / siteModes)", example: "…/dpp/config")
        ep("POST", "/dpp/config", "Set agent-side DPP config (omit fields to keep)", params: ["enabled?:bool", "promptHints?:bool", "defaultEventMode?:string(off|draft|auto)"], example: #"-d '{"enabled":true,"defaultEventMode":"auto"}'"#)
        ep("POST", "/dpp/context-toggle", "Disable/enable site-authored context injection for a host (design review #6)", params: ["host:string", "disabled?:bool"], example: #"-d '{"host":"example.com","disabled":true}'"#)
        ep("GET", "/dpp/adapters", "Third-party DPP adapter packages (list + enabled + loadErrors)", example: "…/dpp/adapters")
        ep("GET", "/dpp/adapter-trust", "Trusted DPP adapter publisher key fingerprints and per-adapter version pins", example: "…/dpp/adapter-trust")
        ep("POST", "/dpp/adapter-trust", "Trust/revoke a publisher fingerprint or pin/unpin an adapter version", params: ["action:trust|revoke|pin|unpin", "fingerprint?:string", "label?:string", "name?:string", "version?:int"], example: #"-d '{"action":"trust","fingerprint":"sha256:…"}'"#)
        ep("GET", "/dpp/undo", "Last DPP action undo state (whether the adapter declared a safe local undo)", example: "…/dpp/undo")
        ep("POST", "/dpp/undo", "Undo the last DPP action when the adapter declared undo (local/persist only; never outbound/danger)", params: ["name?:string"], example: "-d '{}'")
        ep("POST", "/dpp/adapters/verify", "Live-verify adapter packs against open matching tabs — reports per-view element counts (rot detection, design review #8)", example: "-d '{}'")
        ep("POST", "/dpp/adapters/check-update", "Re-download each adapter's recorded sourceURL and compare the package by SHA-256 of its normalized JSON (hosts/path prefixes/protocol body/download rules)", params: ["name?:string (omit = all adapters)"], example: "-d '{}'")
        ep("GET", "/dpp/adapters/update-monitor", "Daily DPP adapter update monitor state: enabled, last check, per-adapter reports (upToDate/updateAvailable/failed); only https sourceURL adapters are checked", example: "…/dpp/adapters/update-monitor")
        ep("POST", "/dpp/adapters/update-monitor", "Enable/disable the daily adapter update monitor or run it now; updates notify but are never auto-installed", params: ["enabled?:bool", "checkNow?:bool"], example: #"-d '{"enabled":true,"checkNow":true}'"#)
        ep("POST", "/dpp/adapters/update", "Install the latest package from an adapter's recorded HTTPS source (same store as /dpp/adapters/install; enable state is preserved)", params: ["name:string"], example: #"-d '{"name":"juejin"}'"#)
        ep("POST", "/dpp/adapters/import", "Import an adapter JSON file by absolute path (same-name = overwrite; optional sha256; content changes need confirmUpdate=true)", params: ["path:string", "sha256?:string", "confirmUpdate?:bool"], example: #"-d '{"path":"/tmp/juejin.json"}'"#)
        ep("POST", "/dpp/adapters/draft", "Validate and save a DPP adapter as a DISABLED draft (ops/1 safety contract enforced); enabled=true enables it immediately", params: ["name:string", "hosts:[string]", "pathPrefixes?:[string]", "notes?:string", "protocolBody:object", "enabled?:bool"], example: #"-d '{"name":"demo-ops","hosts":["example.com"],"protocolBody":{"profile":"ops","views":{}},"enabled":false}'"#)
        ep("POST", "/dpp/adapters/install", "Install an adapter JSON from an http(s) URL (community distribution; optional sha256 checksum, same-name changes need confirmUpdate=true, new URL installs start disabled)", params: ["url:string", "sha256?:string", "confirmUpdate?:bool"], example: #"-d '{"url":"https://…/juejin.json"}'"#)
        ep("POST", "/dpp/adapters/toggle", "Enable/disable an adapter by name", params: ["name:string", "enabled:bool"], example: #"-d '{"name":"juejin","enabled":false}'"#)
        ep("POST", "/dpp/adapters/remove", "Delete an adapter package", params: ["name:string"], example: #"-d '{"name":"juejin"}'"#)
        ep("POST", "/dpp/adapters/export", "Export an adapter as shareable JSON (local provenance and telemetry stripped); path defaults to Downloads", params: ["name:string", "path?:string"], example: #"-d '{"name":"demo","path":"/tmp/demo.json"}'"#)
        ep("GET", "/agent/approvals", "Pending tool approval (the card waiting in the panel) or a snapshot recovered after a restart", example: "…/agent/approvals")
        ep("POST", "/agent/approvals/resolve", "Resolve the pending approval from outside the panel (agent full-loop E2E without a human click); allowTurn batches the same tool + site + argument shape for the rest of this turn", params: ["decision:string(allowOnce|allowTurn|alwaysAllow|deny|recoveredAllow|recoveredDeny)"], example: #"-d '{"decision":"allowTurn"}'"#)
        ep("GET", "/agent/action-ledger", "Recent destructive click confirmations (time/tool/target/phrase/decision; memory only, no page text)", example: "…/agent/action-ledger")
        ep("POST", "/mcp/add", "Add an MCP server (omit command for HTTP url; command = stdio argv, space-separated with quotes; duplicate names are rejected)", params: ["name:string", "url?:string", "command?:string"], example: #"-d '{"name":"local","command":"python3 /tmp/mcp.py"}'"#)
        ep("POST", "/mcp/update", "Edit an MCP server by current name (url for HTTP, command/env for stdio) and reconnect", params: ["name:string", "newName?:string", "url?:string", "command?:string", "env?:object"], example: #"-d '{"name":"local","newName":"local-2","command":"python3 /tmp/mcp2.py"}'"#)
        ep("GET", "/mcp/log", "Per-server log ring (last 100 notifications + stdio stderr lines) and status", params: ["server:string"], example: "…/mcp/log?server=local")
        ep("POST", "/responsive", "Toggle responsive design mode", params: ["enabled?:bool", "preset?:string", "index?:int", "pixelRatio?:number"], example: "-d '{\"enabled\":true,\"pixelRatio\":3}'")
        ep("GET", "/spawn-test", "Probe: spawn system binaries", example: "…/spawn-test")
        ep("GET", "/sidecar/info", "Rust helper handshake: available, path, protocol, version and command names (docs/RUST-TOOLS-DESIGN.md)", example: "…/sidecar/info")
        ep("POST", "/sidecar/run", "Run a helper command through the same client the tools use (test aid)", params: ["command:string", "args?:object", "timeoutMs?:number"], example: #"-d '{"command":"ping"}'"#)
        ep("POST", "/sidecar/override", "Point the helper client at another binary (tests; empty path restores the bundled one)", params: ["path:string"], example: #"-d '{"path":"/tmp/desire-tools"}'"#)
        ep("GET", "/proxy/local", "Local proxy status: running, port, requests/blocked counts, per-host byte ledger and the current throttle settings", example: "…/proxy/local")
        ep("POST", "/proxy/local", "Enable/disable the local proxy and update throttling, host rules, HTTPS inspection or Secure DNS (DoH only covers proxied traffic; mocks/header overrides need a trusted local CA)", params: ["enabled?:bool", "preset?:off|slow3G|fast3G|wifi|custom", "bytesPerSecond?:int", "latencyMs?:int", "throttleHosts?:[string]", "blockHosts?:[string]", "allowHosts?:[string]", "httpsInspection?:bool", "mitmHosts?:[string]", "mitmExcludeHosts?:[string]", "mocks?:[{urlContains,status,contentType,body}]", "requestHeaders?:[{name,value}]", "secureDNS?:system|cloudflare|quad9|google|custom", "customDoHURL?:string"], example: #"-d '{"enabled":true,"preset":"slow3G","secureDNS":"cloudflare"}'"#)
        ep("POST", "/proxy/local/reset", "Clear the local proxy counters, ledger and recent events", example: "-d '{}'")
        ep("GET", "/proxy/breakpoints", "Paused HTTPS requests and the current breakpoint rules", example: "…/proxy/breakpoints")
        ep("POST", "/proxy/breakpoints/rules", "Replace breakpoint rules ({pattern, methods?}); applies on restart", params: ["rules:array"], example: #"-d '{"rules":[{"pattern":"/api/","methods":["POST"]}]}'"#)
        ep("POST", "/proxy/breakpoints/resolve", "Decide a paused request: allow, block, mock or modify (rewrite request/response bodies)", params: ["id:int", "decision:allow|block|mock|modify", "status?:int", "body?:string", "requestBody?:string", "responseBody?:string"], example: #"-d '{"id":1,"decision":"mock","status":200,"body":"{}"}'"#)
        ep("GET", "/proxy/mitm/ca", "Local HTTPS-inspection CA: present, trusted and the certificate PEM (the private key never leaves the Keychain)", example: "…/proxy/mitm/ca")
        ep("POST", "/proxy/mitm/ca", "Manage the local CA: action generate|install|remove|delete. install/remove touch the user trust settings and show a system authorization prompt", params: ["action:string"], example: #"-d '{"action":"generate"}'"#)
        return eps
    }()

    /// Machine-readable driver documentation: endpoint catalog + SSE events.
    static func index() throws -> [String: Any] {
        let events: [[String: Any]] = [
            ["event": "pageReady", "payload": ["url", "title"], "when": "a tab finished loading"],
            ["event": "downloadStarted", "payload": ["id", "file", "source"]],
            ["event": "downloadCompleted", "payload": ["id", "file", "bytes", "private"]],
            ["event": "downloadFailed", "payload": ["id", "file", "error"]],
            ["event": "approvalPending", "payload": ["tool", "risk"], "resolve": "POST /approvals/resolve"],
            ["event": "tabOpened", "payload": ["index", "count"]],
            ["event": "tabClosed", "payload": ["closedId", "count"]],
            ["event": "beforeunloadPending", "payload": ["url", "message"], "resolve": "POST /beforeunload/resolve"],
            // v0.9.0 件 10（审计 R4-2 收口）：此前索引漏掉的 9 个事件补全。
            ["event": "pageWatchChanged", "payload": ["name", "url", "changeCount", "diff"]],
            ["event": "pageWatchNumericAlert", "payload": ["name", "url", "value", "alert"]],
            ["event": "agentBudgetWarning", "payload": ["used", "budget", "percent"]],
            ["event": "agentBudgetStopped", "payload": ["used", "budget", "stopLevel"]],
            ["event": "crewStarted", "payload": ["objective", "tasks"]],
            ["event": "crewSettled", "payload": ["objective", "done", "failed"]],
            ["event": "scheduledTaskSucceeded", "payload": ["task"]],
            ["event": "scheduledTaskFailed", "payload": ["task", "error", "attempts"]],
            ["event": "answerRevisionUndone", "payload": ["conversation", "message"]],
        ]
        return [
            "service": "Desire Automation Bridge",
            "baseUrl": baseURL,
            "auth": "optional — launch with `--automation-token <token>`, send `Authorization: Bearer <token>`",
            "events": ["transport": "SSE", "path": "/events", "kinds": events],
            "endpoints": endpointCatalog,
        ]
    }

    // MARK: - Routing

    /// Single-entry API for in-app consumers of the bridge pipeline (the
    /// MCP server's tools route through here, so both surfaces stay in
    /// sync). Returns the endpoint's JSON body string.
    func callEndpoint(method: String, path: String, json: [String: Any]? = nil, window: String? = nil) async -> String {
        var request = "\(method) \(path) HTTP/1.1\r\nHost: 127.0.0.1\r\n"
        if let window {
            request += "X-Desire-Window: \(window)\r\n"
        }
        var bodyText = ""
        if let json, let data = try? JSONSerialization.data(withJSONObject: json) {
            bodyText = String(data: data, encoding: .utf8) ?? ""
            request += "Content-Type: application/json\r\nContent-Length: \(bodyText.count)\r\n"
        }
        request += "\r\n" + bodyText
        return await route(request)
    }

    func route(_ request: String) async -> String {
        let lines = request.split(separator: "\r\n", omittingEmptySubsequences: false)
        guard let requestLine = lines.first else { return Self.error("empty request") }
        let parts = requestLine.split(separator: " ")
        guard parts.count >= 2 else { return Self.error("bad request line") }
        let method = String(parts[0])
        let target = String(parts[1])

        let pathComponents = target.split(separator: "?", maxSplits: 2)
        let path = String(pathComponents[0])
        var query: [String: String] = [:]
        if pathComponents.count > 1 {
            // maxSplits 1：值里允许带 `=`（如 scope=tab=<uuid>）——此前按 2 切，
            // 三段的键值对被整对丢弃（0.7.5 HAR 端点首踩）。
            for pair in pathComponents[1].split(separator: "&") {
                let kv = pair.split(separator: "=", maxSplits: 1)
                guard kv.count == 2 else { continue }
                query[String(kv[0])] = String(kv[1]).removingPercentEncoding ?? String(kv[1])
            }
        }

        var body: [String: Any] = [:]
        if let bodyStart = request.range(of: "\r\n\r\n"),
           let data = request[bodyStart.upperBound...].data(using: .utf8),
           let parsed = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            body = parsed
        }

        do {
            switch (method, path) {
            case ("GET", "/"):
                return try Self.json(Self.index())
                        case ("GET", "/diag/startup"):
                return try Self.json(Self.startupDiagnostics())
            case ("POST", "/diag/simulate-stall"):
                #if DEBUG
                let seconds = min(30, max(1, body["seconds"] as? Double ?? 15))
                // **必须真阻塞主线程**：Task.sleep 会挂起而不是卡住，心跳照常，
                // 测不到停滞。usleep 是 C 函数，不进 async 限制。
                usleep(useconds_t(seconds * 1_000_000))
                return try Self.json(["ok": true, "slept": seconds])
                #else
                return try Self.json(["error": "simulate-stall is debug-only"])
                #endif
case ("GET", "/settings/clear-on-quit"):
    let store = ClearOnQuitStore.shared
    return try Self.json(["scopes": store.scopes.map(\.rawValue),
                          "enabled": store.isEnabled,
                          "pending": store.hasPendingMarker])
case ("POST", "/settings/clear-on-quit"):
    ClearOnQuitStore.shared.setScopes(
        (body["scopes"] as? [Any])?.compactMap { $0 as? String } ?? [])
    let store = ClearOnQuitStore.shared
    return try Self.json(["ok": true, "scopes": store.scopes.map(\.rawValue),
                          "enabled": store.isEnabled])
case ("GET", "/startup/pending-clear"):
    return try Self.json(["pending": ClearOnQuitStore.shared.hasPendingMarker])
case ("GET", "/startup/recovery"):
    return try Self.json(Self.startupRecovery())
case ("POST", "/startup/recovery"):
    return try Self.json(Self.startupRecoveryAction(body))
case ("GET", "/state"):
                // ?window=<sessionKey|UUID|windowNumber>：指定窗口读状态
                // （自动化用自己那扇窗，不碰用户的前台窗口）。
                return try Self.json(Self.appState(window: Self.string(query, "window")))
            case ("POST", "/image/batch-exif"):
                return try Self.json(await Self.imageBatchEXIFEndpoint(body))
            case ("POST", "/image/edit"):
                // ImagePro 命令 API（UI/Agent/桥共用）。坐标 = 图片像素。
                // 多窗口：body 带 session=<id> / file=<路径> 定向，缺省 active。
                return try Self.json(await ImageEditorCommands.apply(
                    body, session: ImageEditorSession.resolve(body)))
            case ("GET", "/image/large/pending"):
                // 大图护栏（v0.8.91 件 14）：确认框正在问什么；没在问回 pending=false。
                let prompt: [String: Any] = LargeImageGuard.prompt.map {
                    ["pending": true, "tier": $0.tier, "context": $0.context,
                     "megapixels": $0.megapixels, "gigabytes": $0.gigabytes]
                } ?? ["pending": false]
                return try Self.json(prompt)
            case ("POST", "/image/large/answer"):
                // 程序化回答确认框（自动化不必去点按钮）。
                guard let raw = Self.string(body, "choice"),
                      let choice = LargeImageGuard.Choice(rawValue: raw) else {
                    return try Self.json(["error": "choice must be openOriginal | downsample | cancel"])
                }
                return try Self.json(["ok": LargeImageGuard.answer(choice),
                                     "pending": LargeImageGuard.prompt != nil])
            case ("GET", "/image/state"):
                var stateBody: [String: Any] = ["action": "state"]
                let wantedFile = Self.string(query, "file") ?? ""
                let wantedSession = Self.string(query, "session") ?? ""
                if !wantedFile.isEmpty { stateBody["file"] = wantedFile }
                if !wantedSession.isEmpty { stateBody["session"] = wantedSession }
                return try Self.json(await ImageEditorCommands.apply(
                    stateBody, session: ImageEditorSession.resolve(stateBody)))
            case ("POST", "/videopro/transcribe"):
                return try Self.json(Self.startVideoTranscription(body))
            case ("GET", "/videopro/transcribe/status"):
                return try Self.json(Self.videoTranscriptionStatus(query))
            case ("POST", "/videopro/transcribe/cancel"):
                return try Self.json(Self.cancelVideoTranscription(body))
            case ("POST", "/videopro/transcribe/mock-job"):
                #if DEBUG
                let steps = (body["steps"] as? Int) ?? 10
                let delay = (body["delayMs"] as? Int) ?? 120
                let id = VideoTranscribeJobs.shared.startMock(steps: steps, delayMs: delay)
                return try Self.json(["ok": true, "id": id.uuidString])
                #else
                return try Self.json(["error": "mock-job is debug-only"])
                #endif
            case ("GET", "/videopro/transcribe/pack"):
                return try Self.json(await Self.videoSpeechPackStatus(query))
            case ("POST", "/videopro/transcribe/prepare"):
                return try Self.json(await Self.prepareVideoSpeechPack(body))
            case ("POST", "/videopro/transcribe/mock"):
                return try Self.json(Self.mockVideoTranscription(body))
            case ("POST", "/videopro/subtitles/translate"):
                return try Self.json(Self.translateVideoSubtitles(body))
            case ("GET", "/videopro/subtitles/translate/status"):
                return try Self.json(Self.videoSubtitleTranslationStatus(query))
            case ("POST", "/video/edit"):
                // VideoPro 命令 API（UI/Agent/桥共用）。时间 = 秒（时间线位置）。
                return try Self.json(await VideoProCommands.apply(body))
            case ("POST", "/video/preview/hold"):
                #if DEBUG
                guard let store = VideoEditorStore.active else {
                    return try Self.json(["error": "No video editor is open"])
                }
                return try Self.json(store.configurePreviewHold(
                    stage: Self.string(body, "stage"),
                    release: body["release"] as? Bool ?? false))
                #else
                return try Self.json(["error": "debug builds only"])
                #endif
            case ("POST", "/video/multicam"):
                return try Self.json(Self.videoMulticam(body))
            case ("POST", "/video/multicam/autosync"):
                return try Self.json(await Self.videoMulticamAutoSync())
            case ("GET", "/video/state"):
                return try Self.json(await VideoProCommands.apply(["action": "state"]))
            case ("POST", "/editor/synthetic"):
                // 编辑器交互测试钩子（DEBUG-only；搭桥 E2E 用）：在活动标签
                // 所在窗口合成真实 NSEvent（拖拽/点击/按键）——SwiftUI 手势
                // 无法经桥直驱，SyntheticInput 是唯一通道。
                #if DEBUG
                return try await Self.json(Self.editorSynthetic(body))
                #else
                return try Self.json(["error": "debug builds only"])
                #endif
            case ("POST", "/navigate"):
                return try await Self.json(Self.navigate(
                    Self.string(body, "url"), index: Self.index(body),
                    window: Self.string(body, "window")))
            case ("POST", "/video-speed"):
                // 视频速度接管（0.6.5）：rate 钳制 0.25–3，经 video-speed.js
                // 应用到当前与未来媒体元素。E2E：executeJS 读 playbackRate 断言。
                guard let session = Self.resolveSession(Self.string(body, "window")) else {
                    return try Self.json(["error": "no live agent session"])
                }
                guard let rate = (body["rate"] as? Double) ?? (Self.string(body, "rate").flatMap(Double.init)) else {
                    return try Self.json(["error": "rate required (0.25–3)"])
                }
                let clamped = min(3, max(0.25, rate))
                session.boundTabManager?.selectedTab?.browser.setPlaybackRate(clamped)
                return try Self.json(["ok": true, "rate": clamped])
            case ("POST", "/back"):
                return try await Self.json(Self.goBack(index: Self.index(body)))
            case ("POST", "/forward"):
                return try await Self.json(Self.goForward(index: Self.index(body)))
            case ("POST", "/reload"):
                return try await Self.json(Self.reload(index: Self.index(body)))
            case ("POST", "/new-tab"):
                return try await Self.json(Self.newTab(
                    url: Self.string(body, "url"),
                    incognito: body["incognito"] as? Bool ?? false,
                    container: Self.string(body, "container")
                ))
            case ("POST", "/close-tab"):
                return try await Self.json(Self.closeTab(index: Self.index(body)))
            case ("POST", "/switch-tab"):
                return try await Self.json(Self.switchTab(index: Self.index(body) ?? 0))
            case ("GET", "/page/text"):
                return try await Self.json(Self.pageText(index: Self.index(query)))
            case ("GET", "/find"):
                return try await Self.json(Self.find(
                    query: query["q"] ?? "",
                    index: Self.index(query),
                    caseSensitive: query["caseSensitive"] == "1"))
            case ("GET", "/page/timing"):
                guard let tab = Self.shared.resolveIndex(Self.index(query)) else {
                    return Self.error("no such tab")
                }
                let timingJS = """
(function(){
    var n = performance.getEntriesByType('navigation')[0];
    if (!n) return JSON.stringify({error: 'no timing entry'});
    return JSON.stringify({
        ttfb: Math.round(n.responseStart),
        domContentLoaded: Math.round(n.domContentLoadedEventEnd),
        load: Math.round(n.loadEventEnd),
        transferBytes: n.transferSize,
        protocol: n.nextHopProtocol
    });
})()
"""
                let raw: String = await withCheckedContinuation { continuation in
                    tab.browser.webView.evaluateJavaScript(timingJS) { result, _ in
                        continuation.resume(returning: (result as? String) ?? "{}")
                    }
                }
                let parsed = (try? JSONSerialization.jsonObject(with: Data(raw.utf8))) as? [String: Any]
                var out = parsed ?? ["error": "parse failed"]
                // didFinish 发起的页面求值次数（v0.8.84 批 2 第 5 件）——
                // "简单页面往返 ≤4" 的验收读数（didStart 归零，页面级）。
                out["jsRoundTrips"] = tab.browser.jsRoundTrips
                return try Self.json(out)
            case ("GET", "/page/url"):
                return try await Self.json(Self.pageMeta(index: Self.index(query)))
            case ("POST", "/screenshot/fullpage"):
                if (Self.string(body, "format") ?? "").lowercased() == "png" {
                    return try Self.json(try await Self.fullPageScreenshotPNG(index: Self.index(body), body: body))
                }
                return try await Self.json(Self.fullPageScreenshot(index: Self.index(body)))
            case ("GET", "/screenshot"):
                return try await Self.json(Self.screenshot(
                    index: Self.index(query),
                    inline: query["inline"] == "1"
                ))
            case ("GET", "/capture/status"):
                return try Self.json(Self.captureStatus())
            case ("GET", "/capture/windows"):
                return try Self.json(await Self.captureWindows())
            case ("POST", "/capture/pick"):
                return try Self.json(await Self.capturePick(body: body))
            case ("POST", "/screenshot/window"):
                return try Self.json(await Self.screenshotWindow(body: body))
            case ("GET", "/contextmenu/entries"):
                return try Self.json(Self.contextMenuEntries(query))
            case ("GET", "/media/audio"):
                return try Self.json(Self.mediaAudio())
            case ("POST", "/media/pause"):
                return try Self.json(Self.mediaPause(body: body))
            case ("POST", "/media/key"):
                let handled = MediaKeyRouter.synthesizedPlayPause().map { MediaKeyRouter.handle($0) } ?? false
                return try Self.json(["handled": handled])
            case ("POST", "/contextmenu/dryrun"):
                PageContextMenu.dryRun = (body["on"] as? Bool) ?? true
                PageContextMenu.clearRecorded()
                return try Self.json(["ok": true, "dryRun": PageContextMenu.dryRun])
            case ("GET", "/contextmenu/last"):
                let rows: [[String: Any]] = PageContextMenu.recorded.map { info in
                    let entries = PageContextMenuModel.entries(for: PageContextMenuModel.Info(
                        imageUrl: info.imageUrl, linkUrl: info.linkUrl, linkText: info.linkText,
                        selection: info.selection, pageUrl: info.pageUrl))
                    return ["imageUrl": info.imageUrl, "linkUrl": info.linkUrl, "linkText": info.linkText,
                            "selection": info.selection, "pageUrl": info.pageUrl, "trusted": info.trusted,
                            "ids": PageContextMenuModel.ids(for: entries)]
                }
                return try Self.json(["dryRun": PageContextMenu.dryRun, "targets": rows])
            case ("GET", "/pins"):
                return try Self.json(PinStore.shared.windowJSON())
            case ("POST", "/pins"):
                if Self.string(body, "action") == "handoff" {
                    return try Self.json(await Self.pinHandoff(body: body))
                }
                return try Self.json(Self.pinsCommand(body: body))
            case ("POST", "/pins/ocr"):
                return try Self.json(await Self.pinOCR(body: body))
            case ("POST", "/pins/color"):
                return try Self.json(Self.pinColor(body: body))
            case ("GET", "/gif/status"):
                return try Self.json(Self.gifStatus())
            case ("POST", "/gif/start"):
                return try Self.json(await Self.gifStart(body))
            case ("POST", "/gif/stop"):
                return try Self.json(await Self.gifStop())
            case ("POST", "/gif/cancel"):
                return try Self.json(await Self.gifCancel())
            case ("POST", "/gif/record"):
                return try Self.json(await Self.gifRecord(body: body))
            case ("POST", "/explainer/start"):
                return try Self.json(await Self.explainerStart(body: body))
            case ("GET", "/explainer/status"):
                return try Self.json(Self.explainerStatus(id: Self.string(query, "id")))
            case ("POST", "/explainer/cancel"):
                return try Self.json(Self.explainerCancel(id: Self.string(body, "id") ?? ""))
            case ("POST", "/explainer/open"):
                return try Self.json(Self.explainerOpen(id: Self.string(body, "id") ?? ""))
            case ("POST", "/whiteboard/export"):
                return try Self.json(await Self.whiteboardExport(body: body))
            case ("POST", "/creative/handoff"):
                return try Self.json(await Self.creativeHandoff(body: body))
            case ("GET", "/history"):
                if query["grouped"] == "1" {
                    return try Self.json(Self.historyGrouped())
                }
                return try Self.json(Self.history(count: Int(query["count"] ?? "10") ?? 10))
            case ("GET", "/diag/geometry"):
                return try Self.json(Self.geometry(index: Self.index(query)))
            case ("GET", "/diag/toolbar"):
                return try Self.json(ToolbarCustomizationStore.shared.diagnostics())
            case ("POST", "/diag/toolbar"):
                let layoutStore = ToolbarCustomizationStore.shared
                if body["reset"] as? Bool == true {
                    layoutStore.reset()
                }
                if let rawOrder = body["order"] as? [String] {
                    layoutStore.setOrder(rawOrder.compactMap(ToolbarItem.init(rawValue:)))
                }
                if let rawHidden = body["hidden"] as? [String] {
                    layoutStore.setHidden(Set(rawHidden.compactMap(ToolbarItem.init(rawValue:))))
                }
                return try Self.json(layoutStore.diagnostics())
            case ("GET", "/diag/performance"):
                return try Self.json(PerformanceSnapshot.collect().bridgeDictionary())
            case ("GET", "/diag/resource-governor"):
                let c = ResourceGovernor.Conditions(
                    memoryPressure: TabManager.mainMemoryPressureActive,
                    thermalRaw: ProcessInfo.processInfo.thermalState.rawValue,
                    lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled)
                return try Self.json(["ok": true,
                                      "memoryPressure": c.memoryPressure,
                                      "thermalRaw": c.thermalRaw,
                                      "lowPower": c.lowPower,
                                      "load": ResourceGovernor.load(c).rawValue,
                                      "downloadConcurrencyAt4": ResourceGovernor.concurrency(currentMax: 4, load: ResourceGovernor.load(c))])
            case ("GET", "/diag/health"):
                var health = RuntimeHealthMonitor.shared.healthSummary(preference: AppState.live?.aiPreference)
                // 钓鱼防护状态（v0.8.92 件 5）：关闭时可见 "off"——"关闭后零代码路径"的可观测口径。
                health["safeBrowsing"] = SafeBrowsingStore.shared.healthState
                // Web Inspector 可检查性（v0.8.94 件 6）：Release 默认关，设置可开。
                health["webInspector"] = InspectorAccess.healthState
                return try Self.json(health)
            case ("GET", "/videopro/diag"):
                guard let store = VideoEditorStore.active else {
                    return try Self.json(["ok": false, "error": "No video editor is open"])
                }
                return try Self.json(store.diagnostics())
            case ("GET", "/diag/nowplaying"):
                return try Self.json(NowPlayingController.shared.debugState)
            case ("POST", "/diag/memory-pressure"):
                let critical = (Self.string(body, "level") ?? "warning").lowercased() == "critical"
                let managers = TabSessionCoordinator.shared.liveManagers()
                guard !managers.isEmpty else {
                    return try Self.json(["error": "no live tab manager"])
                }
                for manager in managers {
                    manager.simulateMemoryPressure(critical: critical)
                }
                return try Self.json(["ok": true, "critical": critical,
                                      "managers": managers.count])
            case ("POST", "/diag/screen-lock"):
                // E2E：模拟锁屏标志（nil = 回到系统真值）。
                if let locked = body["locked"] as? Bool {
                    SessionGuard.debugLockedOverride = locked
                } else {
                    SessionGuard.debugLockedOverride = nil
                }
                return try Self.json(["ok": true,
                                      "screenLocked": SessionGuard.isScreenLocked()])
            case ("GET", "/diag/storage"):
                return try Self.json(Self.storageReport())
            case ("POST", "/diag/storage/clean"):
                guard let domain = Self.string(body, "domain") else {
                    return try Self.json(["error": "missing domain"])
                }
                return try Self.json(StorageMaintenance.clean(
                    domain: domain, olderThanDays: body["olderThanDays"] as? Int))
            case ("POST", "/diag/storage/retention"):
                if let days = body["conversationDays"] as? Int {
                    StorageMaintenance.setRetentionDays(days, for: "conversations")
                }
                if let days = body["archiveDays"] as? Int {
                    StorageMaintenance.setRetentionDays(days, for: "archives")
                }
                return try Self.json(["ok": true,
                                      "conversationDays": StorageMaintenance.retentionDays(for: "conversations"),
                                      "archiveDays": StorageMaintenance.retentionDays(for: "archives")])
            case ("GET", "/diag/browser"):
                return try Self.json(BrowserDiagnostics.shared.summary())
            case ("GET", "/activity"):
                return try Self.json(ActivityCenter.summary(
                    ActivityCenter.build(ActivityCenterCollector.liveInputs())))
            case ("POST", "/diag/export"):
                return try Self.json(Self.diagExport())
            case ("GET", "/diag/upload"):
                return try Self.json(Self.diagnosticsUploadState())
            case ("POST", "/diag/upload"):
                return try Self.json(await Self.diagnosticsUpload(body))
            case ("POST", "/workflow/start"):
                return try Self.json(Self.workflowStart())
            case ("POST", "/workflow/stop"):
                return try Self.json(Self.workflowStop(name: Self.string(body, "name") ?? ""))
            case ("GET", "/workflow/list"):
                return try Self.json(Self.workflowList())
            case ("GET", "/workflow/webhook"):
                return try Self.json(await Self.workflowWebhook(body: query))
            case ("POST", "/workflow/webhook"):
                return try Self.json(await Self.workflowWebhook(body: body))
            case ("POST", "/workflow/run"):
                return try Self.json(await Self.workflowRun(body: body))
            case ("GET", "/workflow/runs"):
                return try Self.json(Self.workflowRuns(body: query))
            case ("POST", "/workflow/runs/clear"):
                return try Self.json(Self.workflowRunsClear(body: body))
            case ("POST", "/workflow/delete"):
                return try Self.json(Self.workflowDelete(id: Self.string(body, "id") ?? ""))
            case ("POST", "/workflow/edit"):
                return try Self.json(Self.workflowEdit(body: body))
            case ("POST", "/workflow/offer"):
                return try Self.json(Self.workflowOffer(body: body))
            case ("GET", "/workflow/schedules"):
                return try Self.json(Self.workflowSchedules())
            case ("POST", "/workflow/template"):
                return try Self.json(Self.workflowAddTemplate(body: body))
            case ("POST", "/workflow/schedule"):
                return try Self.json(Self.workflowSchedule(body: body))
            case ("POST", "/workflow/unschedule"):
                return try Self.json(Self.workflowUnschedule(body: body))
            case ("POST", "/workflow/run-offscreen"):
                return try Self.json(await Self.workflowRunOffscreen(body: body))
            case ("POST", "/workflow/suggestion/dismiss"):
                TabSessionCoordinator.shared.activeTabManager?.selectedTab?
                    .browser.pendingWorkflowSuggestion = nil
                return try Self.json(["ok": true])
            case ("POST", "/backup/export"):
                return try Self.json(Self.backupExport(body: body))
            case ("POST", "/backup/import"):
                return try Self.json(Self.backupImport(body: body))
            case ("POST", "/backup/preview"):
                return try Self.json(Self.backupPreview(body: body))
            case ("GET", "/spawn-test"):
                // Direct spawn probe — proves the (removed) sandbox really
                // lets the app run system binaries, no LLM involved.
                let out = await withCheckedContinuation { (continuation: CheckedContinuation<String, Never>) in
                    Task.detached {
                        let p = Process()
                        p.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
                        p.arguments = ["-c", "print('spawn-ok')"]
                        let pipe = Pipe()
                        p.standardOutput = pipe
                        do {
                            try p.run()
                            let data = pipe.fileHandleForReading.readDataToEndOfFile()
                            continuation.resume(returning: String(data: data, encoding: .utf8) ?? "")
                        } catch {
                            continuation.resume(returning: "SPAWN FAILED: \(error.localizedDescription)")
                        }
                    }
                }
                return try Self.json(["spawn": out.trimmingCharacters(in: .whitespacesAndNewlines)])
            case ("POST", "/responsive"):
                guard let tab = Self.shared.resolveIndex(Self.index(body)) else {
                    return Self.error("no such tab")
                }
                let enabled = body["enabled"] as? Bool ?? true
                if let presetName = Self.string(body, "preset"),
                   let preset = devicePresets.first(where: { $0.name == presetName }) {
                    tab.responsiveConfig.selectedPresetID = preset.id
                    tab.responsiveConfig.customWidth = preset.width
                    tab.responsiveConfig.customHeight = preset.height
                }
                let pixelRatio = (body["pixelRatio"] as? Double) ?? (Self.string(body, "pixelRatio").flatMap(Double.init))
                let size = tab.responsiveConfig.effectiveSize
                // 配置变更**异步**执行（0.6.6）：同步走会触发 SwiftUI onChange →
                // Applier（UA 换装/触摸模拟/DPR 覆写三层 evaluateJavaScript），
                // 响应发不出去、桥 listener 随后整体失联（E2E 实测）。跳一帧
                // 再改配置，响应先回。
                Task { @MainActor in
                    tab.responsiveConfig.isEnabled = enabled   // onChange → Applier
                    if let pixelRatio {
                        tab.responsiveConfig.pixelRatio = min(4, max(1, pixelRatio))
                    }
                }
                // 注意：size 是 CGSize——NSJSONSerialization 不能序列化，
                // ObjC 异常穿 async 帧会把主 actor 打成僵尸（桥全灭）。
                return try Self.json([
                    "ok": true, "enabled": enabled,
                    "size": ["width": Double(size.width), "height": Double(size.height)],
                    "pixelRatio": pixelRatio ?? tab.responsiveConfig.pixelRatio,
                ])
            case ("GET", "/approvals"):
                return try Self.json(Self.pendingApproval(window: Self.string(query, "window")))
            case ("GET", "/beforeunload"):
                return try Self.json(Self.beforeUnloadState(index: Self.index(query)))
            case ("GET", "/auth/pending"):
                return try Self.json(Self.authPending(index: Self.index(query)))
            case ("POST", "/auth/respond"):
                return try Self.json(Self.authRespond(
                    index: Self.index(body),
                    user: Self.string(body, "user"),
                    password: Self.string(body, "password"),
                    cancel: (body["cancel"] as? Bool) ?? false))
            case ("POST", "/history/remove"):
                guard let app = AppState.live, let id = UUID(uuidString: Self.string(body, "id") ?? "") else {
                    return try Self.json(["error": "missing/invalid id"])
                }
                app.historyStore.removeEntry(id: id)
                return try Self.json(["ok": true])
            case ("GET", "/history/content"):
                return try Self.json(Self.historyContentSearch(
                    query: Self.string(query, "q") ?? "",
                    limit: Int(Self.string(query, "limit") ?? "") ?? 20))
            case ("GET", "/history/content/stats"):
                return try Self.json(Self.historyContentStats())
            case ("POST", "/history/content"):
                return try Self.json(Self.historyContentSetEnabled(
                    body["enabled"] as? Bool ?? false))
            case ("POST", "/history/content/clear"):
                return try Self.json(Self.historyContentClear())
            case ("GET", "/whatsnew"):
                return try Self.json(Self.whatsNewState())
            case ("POST", "/whatsnew/show"):
                WhatsNewStore.shared.show()
                return try Self.json(Self.whatsNewState())
            case ("POST", "/whatsnew/dismiss"):
                WhatsNewStore.shared.dismiss()
                return try Self.json(Self.whatsNewState())
            case ("POST", "/whatsnew/reset"):
                WhatsNewStore.shared.resetForTesting()
                return try Self.json(Self.whatsNewState())
            case ("GET", "/reader"):
                return try Self.json(Self.readerState(index: Self.index(query)))
            case ("GET", "/reader/settings"):
                return try Self.json(Self.readerSettingsGet(query: query))
            case ("POST", "/reader/settings"):
                return try Self.json(Self.readerSettingsPost(body: body, query: query))
            case ("POST", "/reader/settings/clear-site"):
                return try Self.json(Self.readerSettingsClearSite(body: body))
            case ("POST", "/reader/translate"):
                guard let target = TranslationLanguageCore.normalizedReaderTarget(
                    Self.string(body, "target")) else {
                    return try Self.json([
                        "error": "target must be empty/system or one of "
                            + TranslationLanguageCore.readerTargets.filter { !$0.isEmpty }
                                .joined(separator: ", "),
                    ])
                }
                AppPrefs.defaults.set(target, forKey: "reader.translation.target")
                return try Self.json(["ok": true, "target": target,
                                      "followSystem": target.isEmpty])
            case ("GET", "/console"):
                return try Self.json(Self.console(count: Int(query["count"] ?? "20") ?? 20))
            case ("GET", "/plugins"):
                return try Self.json(Self.pluginList())
            case ("POST", "/plugins/options"):
                guard let raw = Self.string(body, "id"), let id = UUID(uuidString: raw),
                      let plugin = AppState.live?.pluginStore.plugins.first(where: {
                          $0.id == id
                      }), plugin.optionsPage != nil else {
                    return try Self.json(["ok": false, "error": "no options page"])
                }
                ExtensionOptionsWindowController.shared.open(pluginID: id)
                return try Self.json(["ok": true])
            case ("POST", "/plugins/command"):
                guard let raw = Self.string(body, "id"), let id = UUID(uuidString: raw),
                      let name = Self.string(body, "command"), !name.isEmpty,
                      let plugin = AppState.live?.pluginStore.plugins.first(where: {
                          $0.id == id
                      }) else {
                    return try Self.json(["ok": false, "error": "plugin or command missing"])
                }
                guard plugin.isEnabled else {
                    return try Self.json(["ok": false, "error": "plugin is disabled"])
                }
                guard (plugin.commands ?? []).contains(where: { $0.name == name }) else {
                    return try Self.json(["ok": false,
                                          "error": "command is not declared by this plugin"])
                }
                PluginBackgroundRuntime.shared.dispatchCommand(pluginID: id, name: name)
                return try Self.json(["ok": true, "command": name])
            case ("GET", "/plugins/dnr"):
                // DNR 诊断：三源规则数 + 编译丢弃清单。
                guard let uuid = UUID(uuidString: Self.string(query, "id") ?? "") else {
                    return try Self.json(["error": "invalid id"])
                }
                return try Self.json(PluginDNRStore.shared.diagnostics(pluginID: uuid))
            case ("GET", "/webext/debug"):
                return try Self.json(ExtensionEventHub.shared.debugInfo())
            case ("GET", "/webext/pending-events"):
                let counts = PluginBackgroundRuntime.shared.pendingEventCounts()
                return try Self.json(["pending": Dictionary(uniqueKeysWithValues:
                    counts.map { ($0.key.uuidString, $0.value) })])
            #if DEBUG
            case ("POST", "/webext/suspend-background"):
                guard let raw = Self.string(body, "id"),
                      let id = UUID(uuidString: raw) else {
                    return try Self.json(["ok": false, "error": "valid id required"])
                }
                PluginBackgroundRuntime.shared.suspendForTesting(pluginID: id)
                return try Self.json(["ok": true])
            #endif
            case ("POST", "/webext/fire"):
                let tm = try tabManager
                guard let tab = tm?.selectedTab else { return try Self.json(["error": "no selected tab"]) }
                ExtensionEventHub.shared.fire(
                    Self.string(body, "event") ?? "tabs.onActivated",
                    tabID: tab.id,
                    extra: ["probe": true]
                )
                return try Self.json(["ok": true])
            case ("POST", "/webext/eval"):
                let tm = try tabManager
                guard let tab = tm?.selectedTab else { return try Self.json(["error": "no selected tab"]) }
                let js = Self.string(body, "js") ?? ""
                let result: String = await withCheckedContinuation { cont in
                    tab.browser.webView.evaluateJavaScript(js, in: nil, in: WebView.extensionWorld) { value in
                        switch value {
                        case .success(let v): cont.resume(returning: String(describing: v))
                        case .failure(let error): cont.resume(returning: "ERROR: \(error.localizedDescription)")
                        }
                    }
                }
                return try Self.json(["result": result])
            case ("GET", "/webext/native-hosts"):
                NativeMessagingHostStore.shared.reload()
                return try Self.json(NativeMessagingHostStore.shared.bridgeState())
            case ("POST", "/webext/native/install"):
                guard let path = Self.string(body, "path"), !path.isEmpty else {
                    return try Self.json(["error": "path is required"])
                }
                let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
                do {
                    let host = try NativeMessagingHostStore.shared.installManifest(from: url)
                    return try Self.json([
                        "ok": true,
                        "name": host.name,
                        "description": host.manifest.description ?? "",
                    ])
                } catch {
                    return try Self.json(["error": error.localizedDescription])
                }
            case ("POST", "/plugins/add"):
                return try Self.json(Self.pluginAdd(
                    name: Self.string(body, "name") ?? "",
                    js: Self.string(body, "js") ?? "",
                    patterns: body["patterns"] as? [String] ?? ["*"],
                    runAt: Self.string(body, "runAt") ?? "document_end",
                    css: Self.string(body, "css") ?? "",
                    pinned: body["pinned"] as? Bool ?? false,
                    icon: Self.string(body, "icon"),
                    background: Self.string(body, "background")
                ))
            case ("POST", "/plugins/install-msex"):
                guard let app = AppState.live else { return try Self.json(["error": "app state not ready"]) }
                let path = Self.string(body, "path") ?? ""
                let packageURL = URL(fileURLWithPath: path)
                guard FileManager.default.fileExists(atPath: path) else {
                    return try Self.json(["error": "file not found: \(path)"])
                }
                do {
                    // 目录 = 已解压扩展（Chrome 式"从文件夹加载"）→ Safari 包管线
                    var isDir: ObjCBool = false
                    let isDirectory = FileManager.default.fileExists(atPath: path, isDirectory: &isDir) && isDir.boolValue
                    var signatureVerified = false
                    if let signature = Self.string(body, "signature"),
                       let publicKey = Self.string(body, "publicKey") {
                        let hash = isDirectory
                            ? try PluginPackageCore.sha256Directory(packageURL)
                            : try PluginPackageCore.sha256File(packageURL)
                        signatureVerified = PluginPackageCore.verifySignature(
                            hashHex: hash, signatureBase64: signature,
                            publicKeyBase64: publicKey)
                    }
                    let source = MSExInstaller.InstallSource(
                        kind: Self.string(body, "source") ?? "local",
                        url: path,
                        expectedHash: Self.string(body, "sha256"),
                        signatureVerified: signatureVerified,
                        trustConfirmed: body["trust"] as? Bool ?? true)
                    let result = isDirectory
                        ? try MSExInstaller.installSafariPackage(from: packageURL, store: app.pluginStore, source: source)
                        : try MSExInstaller.install(from: packageURL, store: app.pluginStore, source: source)
                    var payload = Self.pluginSummary(result.plugin)
                    payload["ok"] = true
                    payload["hasPopup"] = result.plugin.popupHTML != nil
                    return try Self.json(payload)
                } catch {
                    return try Self.json(["error": error.localizedDescription])
                }
            case ("GET", "/plugins/catalog"):
                guard AppState.live != nil else { return try Self.json(["error": "app state not ready"]) }
                let catalog = PluginCatalogStore()
                let store = AppState.live!.pluginStore
                return try Self.json([
                    "source": catalog.source,
                    "entries": catalog.entries.map { entry -> [String: Any] in
                        let permissions = PluginPackageCore.Permissions(
                            declared: entry.permissions ?? [],
                            hosts: entry.hostPermissions ?? [],
                            optional: entry.optionalPermissions ?? [])
                        let summary = PluginPackageCore.summarize(permissions)
                        var row: [String: Any] = [
                            "id": entry.id,
                            "name": entry.name,
                            "version": entry.version,
                            "author": entry.author ?? "",
                            "description": entry.description ?? "",
                            "sha256": entry.sha256,
                            "remote": entry.isRemote,
                            "installable": entry.isInstallable && entry.hasRequiredSignature,
                            "installed": catalog.isInstalled(entry, in: store),
                            "permissions": entry.permissions ?? [],
                            "hostPermissions": entry.hostPermissions ?? [],
                            "riskLevel": summary.riskLevel.rawValue,
                        ]
                        if let resource = entry.resource { row["resource"] = resource }
                        if let url = entry.downloadURL { row["downloadURL"] = url }
                        return row
                    },
                ])
            case ("POST", "/plugins/catalog/install"):
                guard let app = AppState.live else { return try Self.json(["error": "app state not ready"]) }
                let name = Self.string(body, "name") ?? ""
                let version = Self.string(body, "version")
                let catalog = PluginCatalogStore()
                guard let entry = catalog.entries.first(where: {
                    $0.name == name && (version == nil || $0.version == version)
                }) else {
                    return try Self.json(["error": "no catalog entry named \(name)"])
                }
                do {
                    let plugin = try await catalog.install(entry, into: app.pluginStore)
                    var payload = Self.pluginSummary(plugin)
                    payload["ok"] = true
                    return try Self.json(payload)
                } catch {
                    return try Self.json(["error": error.localizedDescription])
                }
            case ("POST", "/mail/compose"):
                return try Self.json(await Self.mailCompose(body))
            case ("GET", "/plugins/context-menus"):
                let app = AppState.live
                let enabled = Set(app?.pluginStore.plugins.filter { $0.isEnabled && $0.backgroundCode != nil }.map(\.id) ?? [])
                let items = PluginContextMenuStore.shared.visibleItems(enabledPluginIDs: enabled)
                return try Self.json(["menus": items.map { item -> [String: Any] in
                    ["pluginId": item.pluginID.uuidString, "menuId": item.menuID,
                     "title": item.title, "contexts": item.contexts]
                }])
            case ("POST", "/plugins/context-menus/click"):
                guard let pluginID = Self.string(body, "pluginId").flatMap(UUID.init),
                      let menuID = Self.string(body, "menuId") else {
                    return try Self.json(["error": "missing pluginId/menuId"])
                }
                PluginBackgroundRuntime.shared.contextMenuClick(
                    pluginID: pluginID, menuItemID: menuID,
                    pageURL: Self.string(body, "pageUrl").flatMap(URL.init),
                    linkURL: Self.string(body, "linkUrl").flatMap(URL.init),
                    srcURL: Self.string(body, "srcUrl").flatMap(URL.init),
                    selectionText: Self.string(body, "selectionText"))
                return try Self.json(["ok": true])
            case ("POST", "/plugins/bg-eval"):
                // 在插件 background webview 里求值（调试/E2E——背景页没有
                // 桥可达的 world，此前只能靠 content script 转发探针）。
                guard let uuid = UUID(uuidString: Self.string(body, "id") ?? "") else {
                    return try Self.json(["error": "invalid id"])
                }
                guard let bgWeb = PluginBackgroundRuntime.shared.backgroundWebview(for: uuid) else {
                    return try Self.json(["error": "no background host (plugin disabled or no background)"])
                }
                let bgJS = Self.string(body, "js") ?? ""
                let bgResult: Any? = await withCheckedContinuation { cont in
                    bgWeb.evaluateJavaScript(bgJS, in: nil, in: .page) { result in
                        switch result {
                        case .success(let value): cont.resume(returning: value)
                        case .failure: cont.resume(returning: NSNull())
                        }
                    }
                }
                return try Self.json(["result": bgResult ?? NSNull()])
            case ("POST", "/plugins/pin"):
                let app = AppState.live
                guard let uuid = UUID(uuidString: Self.string(body, "id") ?? "") else {
                    return try Self.json(["error": "invalid id"])
                }
                guard app?.pluginStore.plugins.contains(where: { $0.id == uuid }) == true else {
                    return try Self.json(["error": "no such plugin"])
                }
                // 显式 pinned=true/false 设定；缺省为切换。
                if let pinned = body["pinned"] as? Bool {
                    app?.pluginStore.setPinned(uuid, pinned)
                } else {
                    app?.pluginStore.togglePin(uuid)
                }
                return try Self.json(["ok": true])
            case ("POST", "/plugins/setEnabled"):
                guard let raw = Self.string(body, "id"), let id = UUID(uuidString: raw) else {
                    return try Self.json(["error": "id required"])
                }
                let enabled = (body["enabled"] as? Bool) ?? false
                guard let store = AppState.live?.pluginStore else {
                    return try Self.json(["error": "app state not ready"])
                }
                guard store.plugins.contains(where: { $0.id == id }) else {
                    return try Self.json(["error": "plugin not found"])
                }
                store.setEnabled(id, enabled)
                let plugin = store.plugins.first { $0.id == id }
                return try Self.json(["ok": true,
                                      "name": plugin?.name ?? "",
                                      "enabled": plugin?.isEnabled ?? enabled])
            case ("POST", "/plugins/remove"):
                return try Self.json(Self.pluginRemove(id: Self.string(body, "id") ?? ""))
            case ("GET", "/passwords"):
                return try Self.json(Self.passwords())
    case ("GET", "/index/status"):
            return try Self.json(SemanticIndexStore.shared.statusPayload())
            case ("POST", "/index/rebuild"):
                SemanticIndexStore.shared.rebuild(source: Self.semanticSource(from: body["source"]))
                return try Self.json(["ok": true, "building": true])
            case ("POST", "/index/clear"):
                SemanticIndexStore.shared.clear(source: Self.semanticSource(from: body["source"]))
                return try Self.json(SemanticIndexStore.shared.statusPayload())
            case ("GET", "/search/semantic"):
                guard let q = Self.string(query, "q"), !q.isEmpty else {
                    return try Self.json(["error": "missing q"])
                }
                let limit = Int(query["limit"] ?? "") ?? 20
                let source = Self.semanticSource(from: query["source"])
                let minScore = Float(query["minScore"] ?? "")
                return try Self.json(Self.semanticSearch(query: q, limit: limit,
                                                         source: source,
                                                         minScore: minScore))
    case ("POST", "/tabs/digest"):
                let urls = (body["urls"] as? [String]) ?? Self.activeTabURLsBridge()
                guard !urls.isEmpty, let digestApp = AppState.live else {
                    return try Self.json(["ok": false, "error": "no open tabs"])
                }
                let maxChars = min(20_000, max(1_000, (body["maxCharsPerTab"] as? Int) ?? 6_000))
                let queued = TabDigestStore.shared.startDigest(
                    urls: urls,
                    maxCharsPerTab: maxChars,
                    preference: digestApp.aiPreference,
                    session: AgentScheduler.shared.deliveryTarget)
                return try Self.json(["ok": true, "queued": queued,
                                      "running": TabDigestStore.shared.isRunning])
            case ("GET", "/spotlight/status"):
                return try Self.json(SpotlightIndexer.statusPayload())
            case ("POST", "/spotlight/rebuild"):
                SpotlightIndexer.rebuild()
                return try Self.json(["ok": true])
    case ("GET", "/tabs/digest"):
                return try Self.json(Self.tabDigestStatus())
            case ("POST", "/tabs/ask"):
                guard let question = Self.string(body, "question"), !question.isEmpty else {
                    return try Self.json(["error": "missing question"])
                }
                let urls = (body["urls"] as? [String]) ?? Self.activeTabURLsBridge()
                guard !urls.isEmpty, let askApp = AppState.live else {
                    return try Self.json(["error": "no open tabs"])
                }
                let maxTabs = min(12, max(1, (body["maxTabs"] as? Int) ?? 8))
                let maxChars = min(20_000, max(1_000, (body["maxCharsPerTab"] as? Int) ?? 6_000))
                guard let answer = await TabDigestStore.shared.ask(
                    question: question, urls: urls,
                    maxCharsPerTab: maxChars, maxTabs: maxTabs,
                    preference: askApp.aiPreference) else {
                    return try Self.json(["error": "no readable tabs"])
                }
                return try Self.json(["answer": answer.answer, "sources": answer.sources])
    case ("GET", "/search/everything"):
            // 集中搜索的桥面（SearchEverywhere 同一查询）：四源结构化断言。
            guard let q = Self.string(query, "q"), !q.isEmpty else {
                return try Self.json(["error": "missing q"])
            }
            var items: [[String: Any]] = []
            if let tm = TabSessionCoordinator.shared.activeTabManager {
                for (idx, tab) in tm.tabs.enumerated() {
                    items.append(["source": "tab", "index": idx,
                                  "title": tab.displayTitle,
                                  "url": tab.browser.webView.url?.absoluteString ?? tab.urlString])
                }
            }
            if let hs = AppState.live?.historyStore {
                for e in hs.entries where e.title.lowercased().contains(q.lowercased()) || e.url.lowercased().contains(q.lowercased()) {
                    items.append(["source": "history", "title": e.title, "url": e.url])
                }
            }
            if let bs = AppState.live?.bookmarkStore {
                func walk(_ nodes: [Bookmark]) {
                    for b in nodes {
                        if let url = b.url, b.title.lowercased().contains(q.lowercased()) || url.lowercased().contains(q.lowercased()) {
                            items.append(["source": "bookmark", "title": b.title, "url": url])
                        }
                        walk(b.children)
                    }
                }
                walk(bs.bookmarks)
            }
            if let rl = AppState.live?.readingListStore {
                for i in rl.items where i.title.lowercased().contains(q.lowercased()) || i.url.lowercased().contains(q.lowercased()) {
                    items.append(["source": "readingList", "title": i.title, "url": i.url])
                }
            }
            // 最近本地文件（第六源，v0.8.15）：触发预热后按当前快照命中。
            LocalFileContentIndex.shared.warmUp()
            for i in LocalFileContentIndex.shared.matchingItems(query: q) {
                items.append(["source": "localFile", "title": i.title, "url": i.url])
            }
            return try Self.json(["q": q, "results": items])
            case ("POST", "/find/other-tabs"):
                guard let q = Self.string(body, "q"), !q.isEmpty else {
                    return try Self.json(["error": "missing q"])
                }
                let exclude = (Self.string(body, "exclude")).flatMap(UUID.init(uuidString:))
                let matches = await CrossTabFindStore.scanMatches(query: q, excluding: exclude)
                return try Self.json(["q": q, "matches": matches.map { match -> [String: Any] in
                    var row: [String: Any] = [
                        "tabID": match.tabID.uuidString,
                        "title": match.title,
                        "url": match.url,
                        "count": match.count,
                    ]
                    if let snippet = match.snippet { row["snippet"] = snippet }
                    return row
                }])

            // ── 运营工作台（0.7.15）─────────────────────────────
            case ("GET", "/promotion/state"):
                return try Self.json(Self.promotionState())
            case ("GET", "/promotion/campaigns"):
                return try Self.json(Self.promotionCampaigns())
            case ("POST", "/promotion/campaign/generate"):
                return try Self.json(Self.promotionCampaignGenerate(body))
            case ("POST", "/promotion/campaign/status"):
                return try Self.json(Self.promotionCampaignStatus(body))
            case ("POST", "/promotion/campaign/remove"):
                return try Self.json(Self.promotionCampaignRemove(body))
            case ("POST", "/promotion/publish/prepare"):
                return try Self.json(await Self.promotionPublishPrepare(body))
            case ("GET", "/promotion/mentions/sources"):
                return try Self.json(Self.promotionMentionSources())
            case ("POST", "/promotion/mentions/source"):
                return try Self.json(Self.promotionMentionSourceAction(body))
            case ("POST", "/promotion/mentions/scan"):
                return try Self.json(await Self.promotionMentionScan(body))
            case ("POST", "/promotion/share"):
                return try Self.json(Self.promotionShare(body))
            case ("POST", "/video/batch"):
                return try Self.json(Self.videoBatch(body))
            case ("POST", "/research/briefs"):
                return try Self.json(Self.researchBriefStart(body))
            case ("GET", "/research/briefs"):
                return try Self.json(Self.researchBriefList())
            case ("GET", "/research/briefs/state"):
                return try Self.json(Self.researchBriefState(query))
            case ("POST", "/research/briefs/cancel"):
                return try Self.json(Self.researchBriefCancel(body))
            case ("POST", "/research/briefs/delete"):
                return try Self.json(Self.researchBriefDelete(body))
            case ("POST", "/research/briefs/export"):
                return try Self.json(Self.researchBriefExport(body))
            case ("POST", "/research/briefs/toexcerpts"):
                return try Self.json(Self.researchBriefToExcerpts(body))
            case ("GET", "/excerpts"):
                return try Self.json(Self.excerptsList(query))
            case ("POST", "/excerpts/delete"):
                return try Self.json(Self.excerptsDelete(body))
            case ("GET", "/jobs"):
                return try Self.json(Self.jobsList(
                    limit: Int(Self.string(query, "limit") ?? "") ?? 100,
                    query: Self.string(query, "q")))
            case ("GET", "/jobs/interrupted"):
                return try Self.json([
                    "ok": true,
                    "jobs": JobStore.shared.interrupted.map(Self.jobJSON),
                ])
            case ("POST", "/jobs/interrupted/resume"):
                guard let id = UUID(uuidString: Self.string(body, "id") ?? ""),
                      let job = JobStore.shared.job(id: id),
                      job.resumable == true else {
                    return try Self.json(["error": "no resumable interrupted job with that id"])
                }
                switch await JobControl.retry(id) {
                case .success(let newID):
                    return try Self.json(["ok": true, "id": newID.uuidString])
                case .failure(let error):
                    return try Self.json(["error": error.localizedDescription])
                }
            case ("GET", "/artifacts"):
                // 产物中心（v0.8.57 批 1）：ArtifactIndex 从 Job 台账派生。
                let kindRaw = Self.string(query, "kind") ?? ""
                let days = Int(Self.string(query, "days") ?? "") ?? 0
                let items = ArtifactIndex.derive(from: JobStore.shared.allJobs)
                let filtered = ArtifactIndex.filter(
                    items,
                    kind: ArtifactIndex.Kind(rawValue: kindRaw),
                    withinDays: days)
                // 尺寸现查（v0.8.63 批 4）：只对过滤后的条目 stat。
                let sized = ArtifactIndex.withSizes(filtered)
                return try Self.json([
                    "ok": true,
                    "count": sized.count,
                    "artifacts": sized.map { item -> [String: Any] in
                        ["path": item.path, "kind": item.kind.rawValue,
                         "jobId": item.jobID.uuidString, "jobTitle": item.jobTitle,
                         "at": ISO8601DateFormatter().string(from: item.at),
                         "conversationId": item.conversationID?.uuidString ?? "",
                         // size（v0.8.63 批 4）：iOS 产物卡显示；目录产物为
                         // null（尺寸没有意义）。既有字段不动。
                         "sizeBytes": item.sizeBytes != nil ? item.sizeBytes! : NSNull()]
                    },
                ])
            case ("POST", "/artifacts/read"):
                // 产物内容读取（v0.8.64 批 4，iOS 预览 v1）：**安全边界铁律
                // = 路径必须 ∈ 产物索引派生清单**（拒绝任意路径读取）；v1 预
                // 览范围 = 文本 ≤256KB（UTF-8 解码，含 0 字节即拒绝）+ 图片
                // ≤5MB（dataURI），其余回 meta only + reason。
                return try Self.json(Self.readArtifact(path: Self.string(body, "path") ?? ""))
            case ("POST", "/jobs/action"):
                return try Self.json(Self.jobsAction(body))
            case ("POST", "/jobs/watch"):
                return try Self.json(Self.jobsWatch(body))
            case ("POST", "/jobs/run"):
                return try Self.json(await Self.jobsRun(body))
            case ("POST", "/jobs/cancel"):
                return try Self.json(Self.jobsCancel(body))
            case ("POST", "/jobs/pause"):
                return try Self.json(Self.jobsPauseResume(body, resume: false))
            case ("POST", "/jobs/resume"):
                return try Self.json(Self.jobsPauseResume(body, resume: true))
            case ("POST", "/jobs/retry"):
                return try Self.json(await Self.jobsRetry(body))
            case ("GET", "/jobs/chains"):
                return try Self.json(Self.jobChainsList())
            case ("POST", "/jobs/chains/resume"):
                return try Self.json(await Self.jobChainsResume(body))
            case ("POST", "/jobs/chains/cancel"):
                return try Self.json(Self.jobChainsCancel(body))
            case ("GET", "/tools/batch"):
                return try Self.json(Self.batchToolStatus())
            case ("POST", "/tools/batch"):
                return try Self.json(Self.startBatchTool(body))
            case ("POST", "/tools/batch/cancel"):
                BatchToolStore.shared.cancel()
                return try Self.json(["ok": true, "running": BatchToolStore.shared.isRunning])
            case ("GET", "/jobs/log"):
                return try Self.json(Self.jobsLog(query))
            case ("GET", "/jobs/watches"):
                return try Self.json(Self.jobsWatches())
            case ("POST", "/office/batch"):
                return try Self.json(Self.officeBatch(body))
            case ("GET", "/jobs/templates"):
                return try Self.json(Self.jobsTemplateList())
            case ("POST", "/jobs/templates"):
                return try Self.json(await Self.jobsTemplateAction(body))
            case ("GET", "/playbooks"):
                return try Self.json(Self.playbooksList())
            case ("POST", "/playbooks/run"):
                return try Self.json(Self.playbookRun(body))
            case ("POST", "/playbooks/schedule"):
                return try Self.json(Self.playbookSchedule(body))
            case ("POST", "/dataset/collect"):
                return try Self.json(await Self.datasetCollect(body))
            case ("GET", "/dataset/specs"):
                return try Self.json(["specs": DatasetSpecStore.shared.specs.map { named -> [String: Any] in
                    var row: [String: Any] = ["id": named.id.uuidString, "name": named.name,
                                              "url": named.spec.startURL, "fields": named.spec.fields.count,
                                              "dedupeKey": named.spec.dedupeKey ?? ""]
                    row.merge(OffscreenProfileContext.payload(profileID: named.spec.profileID,
                                                              containerID: named.spec.containerID)) { _, new in new }
                    return row
                }])
            case ("POST", "/dataset/specs"):
                guard let name = Self.string(body, "name"), !name.isEmpty,
                      let spec = Self.datasetSpec(from: body) else {
                    return try Self.json(["error": "name, url, rowSelector and fields are required"])
                }
                let named = DatasetSpecStore.shared.save(name: name, spec: spec)
                return try Self.json(["ok": true, "id": named.id.uuidString,
                                      "name": named.name])
            case ("POST", "/dataset/specs/remove"):
                if let name = Self.string(body, "name"), !name.isEmpty {
                    guard let named = DatasetSpecStore.shared.specs.first(where: { $0.name == name }) else {
                        return try Self.json(["error": "no such dataset spec"])
                    }
                    DatasetSpecStore.shared.remove(id: named.id)
                    return try Self.json(["ok": true])
                }
                if let id = Self.string(body, "id").flatMap(UUID.init) {
                    DatasetSpecStore.shared.remove(id: id)
                    return try Self.json(["ok": true])
                }
                return try Self.json(["error": "name or id required"])
            case ("GET", "/dataset/diff"):
                let name = Self.string(query, "name") ?? ""
                guard !name.isEmpty,
                      let named = DatasetSpecStore.shared.specs.first(where: { $0.name == name }),
                      let snap = DatasetSpecStore.shared.snapshot(for: named.id) else {
                    return try Self.json(["error": "no snapshot for that spec"])
                }
                return try Self.json([
                    "name": named.name, "path": snap.path, "rows": snap.rowCount,
                    "at": snap.at.timeIntervalSince1970,
                    "added": snap.added ?? NSNull(), "removed": snap.removed ?? NSNull(),
                    "truncated": snap.truncated, "keys": snap.keys.count,
                ])
            case ("POST", "/promotion/goal"):
                return try Self.json(Self.promotionGoalAdd(body))
            case ("POST", "/promotion/goal/active"):
                return try Self.json(Self.promotionGoalSetActive(body))
            case ("POST", "/promotion/goal/remove"):
                return try Self.json(Self.promotionGoalRemove(body))
            case ("POST", "/promotion/post"):
                return try Self.json(Self.promotionPostSave(body))
            case ("POST", "/promotion/metrics"):
                return try Self.json(Self.promotionMetricsSave(body))
            case ("POST", "/promotion/post/remove"):
                return try Self.json(Self.promotionPostRemove(body))
            case ("POST", "/promotion/account"):
                return try Self.json(Self.promotionAccountSave(body))
            case ("POST", "/promotion/account/metrics"):
                return try Self.json(Self.promotionAccountMetricsSave(body))
            case ("POST", "/promotion/account/remove"):
                return try Self.json(Self.promotionAccountRemove(body))
            case ("POST", "/promotion/lesson"):
                return try Self.json(Self.promotionLessonAdd(body))
            case ("POST", "/promotion/lesson/remove"):
                return try Self.json(Self.promotionLessonRemove(body))
            case ("POST", "/promotion/review"):
                return try Self.json(Self.promotionReview(body))
            case ("GET", "/promotion/report"):
                return try Self.json(Self.promotionReport(query))
            case ("POST", "/promotion/interaction"):
                return try Self.json(Self.promotionInteractionLog(body))
            case ("POST", "/promotion/interaction/reply"):
                return try Self.json(Self.promotionInteractionReply(body))
            case ("POST", "/promotion/interaction/remove"):
                return try Self.json(Self.promotionInteractionRemove(body))

            case ("GET", "/protocol/inspect"):
                // index? 指定标签（多窗口下 deliveryTarget 的窗口未必是
                // active 窗口——E2E 实测错位）；缺省 = deliveryTarget 的 selected。
                let inspectedTab = Self.shared.resolveIndex(Self.index(query))
                    ?? AgentScheduler.shared.deliveryTarget?.boundTabManager?.selectedTab
                let matchedAdapter = inspectedTab?.browser.webView.url
                    .flatMap { DPPAdapterStore.shared.adapter(for: $0) }
                guard let dpp = inspectedTab?.browser.effectiveProtocol else {
                    return try Self.json(["declared": false, "adapter": matchedAdapter?.name ?? ""])
                }
                var views: [String: Any] = [:]
                for (name, view) in dpp.views {
                    // fields 显式摊平成 String→String——自定义 struct 直接进
                    // JSONSerialization 会静默产出空响应（非 plist 类型）。
                    views[name] = ["item": view.item,
                                   "fields": view.fields.mapValues { $0.expression },
                                   "pagination": view.pagination?.type ?? "none"]
                }
                let dppHost = inspectedTab?.browser.webView.url?.host ?? ""
                return try Self.json([
                    "declared": true, "version": dpp.protocolVersion,
                    "adapter": matchedAdapter?.name ?? "",
                    "profile": dpp.profile ?? "",
                    "pages": dpp.pages.count,
                    "pageType": dpp.pageType ?? "", "contentMain": dpp.contentMain ?? "",
                    "sections": dpp.sections,
                    "ignore": dpp.ignore, "views": views,
                    "signals": dpp.signals,
                    "actions": dpp.actions.map { ["name": $0.name, "description": $0.description ?? "",
                                                  "effects": $0.effects ?? "local", "danger": $0.danger ?? false] },
                    "events": dpp.events.mapValues { event -> [String: Any] in
                        // 自定义 struct 直接进 JSONSerialization 会静默产出空
                        // 响应——手动摊平成 plist 类型（同 views 的处理）。
                        var dict: [String: Any] = ["watch": event.watch]
                        if let on = event.on { dict["on"] = on }
                        if let debounce = event.debounce { dict["debounce"] = debounce }
                        if let compare = event.compare {
                            var raw: [String: Any] = [:]
                            if let gt = compare.gt { raw["gt"] = gt }
                            if let lt = compare.lt { raw["lt"] = lt }
                            if let eq = compare.eq { raw["eq"] = eq }
                            dict["compare"] = raw
                        }
                        return dict
                    },
                    "context": dpp.context,
                    "warnings": dpp.warnings,
                    "eventMode": PageEventHub.shared.mode(for: dppHost),
                    "siteLevel": inspectedTab?.browser.siteProtocol != nil,
                ])
            case ("GET", "/dpp/modes"):
                return try Self.json(["modes": PageEventHub.shared.siteModes])
            case ("GET", "/dpp/events/recent"):
                let hostFilter = (Self.string(query, "host") ?? "").lowercased()
                let iso = ISO8601DateFormatter()
                let rows = PageEventHub.shared.decisions
                    .filter { hostFilter.isEmpty || $0.host.lowercased() == hostFilter }
                    .prefix(100)
                    .map { decision -> [String: Any] in
                        var row: [String: Any] = [
                            "at": iso.string(from: decision.at),
                            "host": decision.host,
                            "name": decision.name,
                            "outcome": decision.outcome,
                            "detail": decision.detail,
                        ]
                        if let wait = decision.nextAllowedIn {
                            row["nextAllowedIn"] = wait
                        }
                        return row
                    }
                return try Self.json(["events": Array(rows)])
            case ("GET", "/dpp/events/journal"):
                return try Self.json(DPPEventJournalStore.shared.bridgeState(
                    host: Self.string(query, "host"),
                    limit: Int(query["limit"] ?? "100") ?? 100))
            case ("POST", "/dpp/events/drain"):
                Task { @MainActor in
                    await ResidentJobCoordinator.shared.resumePending()
                }
                return try Self.json(["ok": true])
            case ("POST", "/dpp/events/retry"):
                let ids = (body["ids"] as? [String] ?? []).compactMap(UUID.init(uuidString:))
                DPPEventJournalStore.shared.retry(ids: Set(ids))
                return try Self.json(["ok": true, "retried": ids.count])
            case ("GET", "/dpp/events/budget"):
                return try Self.json(DPPEventBudgetStore.shared.bridgeState())
            case ("POST", "/dpp/events/simulate"):
                guard let host = Self.string(body, "host"), !host.isEmpty,
                      let name = Self.string(body, "name"), !name.isEmpty else {
                    return try Self.json(["error": "missing host/name"])
                }
                var detail: [String: String] = [:]
                if let raw = body["detail"] as? [String: Any] {
                    for (key, value) in raw {
                        detail[key] = value is String ? (value as! String) : String(describing: value)
                    }
                }
                PageEventHub.shared.handleEvent(host: host, eventName: name, detail: detail)
                return try Self.json(["ok": true])
            case ("GET", "/agentball/capabilities"):
                // 能力目录（v0.8.91 件 11 验收入口）：条数 = BallCapability.allCases.count，
                // 每项带名称、图标与所属簇。
                return try Self.json([
                    "count": BallCapability.allCases.count,
                    "capabilities": BallCapability.allCases.map {
                        ["id": $0.rawValue, "name": $0.displayName, "icon": $0.icon,
                         "cluster": $0.cluster.rawValue, "clusterName": $0.cluster.name]
                    },
                ])
            case ("GET", "/agentball"):
                return try Self.json([
                    "visible": AgentBallPanel.shared.isVisible,
                    "enabled": AgentBallPanel.shared.isEnabled,
                    "expanded": AgentBallPanel.shared.isExpanded,
                    "showsAll": AgentBallPanel.shared.hubShowsAll,
                    "slots": AgentBallPanel.shared.encodedSlots,
                    "agentBusy": AgentBallPanel.shared.agentBusy,
                    "hiddenForFullscreen": AgentBallPanel.shared.hiddenForFullscreen,
                    "actionToast": AgentBallPanel.shared.actionToast ?? "",
                ])
            case ("POST", "/agentball"):
                // 开合/显隐驱动（darwin 27 上 CGEvent 已死、球又是手势判定
                // 不是 AXButton——这是悬浮球唯一的自动化入口；E2E 截图用）。
                if let expanded = body["expanded"] as? Bool {
                    AgentBallPanel.shared.isExpanded = expanded
                }
                if let enabled = body["enabled"] as? Bool {
                    AgentBallPanel.shared.setEnabled(enabled)
                }
                if let showsAll = body["showsAll"] as? Bool {
                    AgentBallPanel.shared.hubShowsAll = showsAll
                }
                // 等价一次拖放松手（动作选择菜单的验证入口）。
                if let drop = body["pendingDrop"] as? String {
                    AgentBallPanel.shared.deliverDrop(drop)
                }
                if body["cancelDrop"] as? Bool == true {
                    AgentBallPanel.shared.cancelDrop()
                }
                // v7 触发槽位能力（快捷动作 E2E 入口）：perform 后读
                // GET /agentball 的 actionToast 断言结果反馈。
                if let name = body["perform"] as? String,
                   let capability = BallCapability(rawValue: name) {
                    AgentBallPanel.shared.perform(capability)
                }
                return try Self.json([
                    "ok": true,
                    "enabled": AgentBallPanel.shared.isEnabled,
                    "expanded": AgentBallPanel.shared.isExpanded,
                    "showsAll": AgentBallPanel.shared.hubShowsAll,
                ])
            case ("GET", "/whiteboard"):
                if query["format"] == "png" {
                    // 分享卡导出（自动化/远程）：BoardRenderService 离屏成图。
                    let session = AgentScheduler.shared.deliveryTarget
                    let board = session.map { WhiteboardStore.shared.board(for: $0.conversationId?.uuidString) }
                        ?? WhiteboardStore.shared.mostRecentBoard()
                        ?? WhiteboardSpec()
                    guard !board.blocks.isEmpty else {
                        return try Self.json(["error": "board is empty"])
                    }
                    let image = try await BoardRenderService.shareCardImage(board: board)
                    guard let tiff = image.tiffRepresentation,
                          let rep = NSBitmapImageRep(data: tiff),
                          let png = rep.representation(using: .png, properties: [:]) else {
                        return try Self.json(["error": "png encode failed"])
                    }
                    return try Self.json([
                        "format": "png",
                        "title": board.title,
                        "base64": png.base64EncodedString(),
                    ])
                }
                let store = WhiteboardStore.shared
                let conversationID = query["conversationId"]
                    ?? AgentScheduler.shared.deliveryTarget?.conversationId?.uuidString
                let board = conversationID.map { store.board(for: $0) } ?? store.mostRecentBoard() ?? WhiteboardSpec()
                // ?format=readout：模型所见文本（get 动作同款），断言"模型看到什么"用
                if let format = Self.string(query, "format") {
                    if format == "readout" {
                        return try Self.json(["conversationId": conversationID ?? "", "readout": board.readout()])
                    }
                    if format == "markdown" {
                        return try Self.json(["conversationId": conversationID ?? "", "markdown": board.markdownExport()])
                    }
                    if format == "pdf" {
                        // PDF 导出（v0.7.24）：A4 分页；空板明确报错。
                        guard !board.blocks.isEmpty else {
                            return try Self.json(["error": "board is empty"])
                        }
                        let result = try await WhiteboardPDFExport.pdfData(board: board)
                        return try Self.json([
                            "conversationId": conversationID ?? "",
                            "format": "pdf",
                            "title": board.title,
                            "pages": result.pages,
                            "base64": result.data.base64EncodedString(),
                        ])
                    }
                }
                return try Self.json([
                    "conversationId": conversationID ?? "",
                    "title": board.title,
                    // 评论（v0.7.24）：blockNumber 0 = 整板；随白板域同步。
                    "comments": board.comments?.map {
                        ["id": $0.id.uuidString,
                         "text": $0.text,
                         "author": $0.author,
                         "blockNumber": board.blockNumber(of: $0.blockID) ?? 0,
                         "resolved": !$0.isOpen,
                         "createdAt": $0.createdAt.timeIntervalSince1970]
                    } ?? [],
                    // preview = 每块内容前 200 字符（断言块语义用；image 块
                    // 只报 URI 前缀，不回传万级 base64）。
                    "blocks": board.blocks.map {
                        ["type": $0.type,
                         "title": $0.title ?? "",
                         "contentLength": $0.content.count,
                         "preview": $0.type == WhiteboardBlock.Kind.image
                             ? String($0.content.prefix(30))
                             : String($0.content.prefix(200))]
                    },
                ])
            case ("POST", "/whiteboard"):
                // 自动化写入口（与 whiteboard 工具同权：render/append/clear/get/
                // edit/delete/move）。写操作走 UI 持有的 WhiteboardStore.shared；
                // conversationId 可显式指定（缺省 = 活跃会话）。
                let store = WhiteboardStore.shared
                let action = Self.string(body, "action") ?? "render"
                let conversationID = Self.string(body, "conversationId")
                    ?? AgentScheduler.shared.deliveryTarget?.conversationId?.uuidString
                if action == "get" {
                    let board = store.board(for: conversationID)
                    // includeContent（v0.8.93 件 2 的 E2E）：带完整块内容与 SHA-256——
                    // 默认只回长度，image 块的 data URI 不回传。
                    let includeContent = body["includeContent"] as? Bool ?? false
                    return try Self.json([
                        "ok": true,
                        "title": board.title,
                        "blocks": board.blocks.map { block -> [String: Any] in
                            var row: [String: Any] = ["type": block.type,
                                                      "title": block.title ?? "",
                                                      "contentLength": block.content.count]
                            if includeContent {
                                row["content"] = block.content
                                row["sha256"] = SyncCrypto.sha256Hex(Data(block.content.utf8))
                            }
                            return row
                        },
                    ])
                }
                if action == "clear" {
                    store.clear(conversationID: conversationID)
                    return try Self.json(["ok": true, "action": "clear", "blockCount": 0])
                }
                if action == "undo" || action == "redo" {
                    let ok = action == "undo"
                        ? store.undo(conversationID: conversationID)
                        : store.redo(conversationID: conversationID)
                    return try Self.json([
                        "ok": ok, "action": action,
                        "blockCount": store.board(for: conversationID).blocks.count])
                }
                // 单块精细编辑（index 为 1-based 块号，与工具/get 同口径）。
                if action == "edit" || action == "delete" || action == "move" {
                    let number = (body["index"] as? Int)
                        ?? (body["index"] as? Double).map(Int.init)
                        ?? (body["index"] as? String).flatMap(Int.init)
                    guard let number else {
                        return try Self.json(["error": "Missing index (1-based block number)"])
                    }
                    let board = store.board(for: conversationID)
                    let index = number - 1
                    guard board.blocks.indices.contains(index) else {
                        return try Self.json(["error": "Block index \(number) out of range (board has \(board.blocks.count) block(s))"])
                    }
                    switch action {
                    case "edit":
                        guard let rawContent = body["content"] else {
                            return try Self.json(["error": "Missing content for edit"])
                        }
                        let contentText: String
                        if let text = rawContent as? String {
                            contentText = text
                        } else if JSONSerialization.isValidJSONObject(rawContent),
                                  let data = try? JSONSerialization.data(withJSONObject: rawContent),
                                  let text = String(data: data, encoding: .utf8) {
                            contentText = text
                        } else {
                            return try Self.json(["error": "content must be a string or a JSON object"])
                        }
                        let updated = board.editingBlock(index, content: contentText)
                        guard updated.blocks[index].isValid else {
                            return try Self.json(["error": "Invalid content for \(board.blocks[index].type) block"])
                        }
                        store.set(updated, conversationID: conversationID)
                        return try Self.json(["ok": true, "action": "edit", "blockCount": updated.blocks.count])
                    case "delete":
                        let updated = board.deletingBlock(index)
                        store.set(updated, conversationID: conversationID)
                        return try Self.json(["ok": true, "action": "delete", "blockCount": updated.blocks.count])
                    default:
                        let delta = (body["delta"] as? Int)
                            ?? (body["delta"] as? Double).map(Int.init)
                            ?? (body["delta"] as? String).flatMap(Int.init)
                            ?? 1
                        let updated = board.movingBlock(index, delta: delta)
                        guard updated != board else {
                            return try Self.json(["error": "Move out of range"])
                        }
                        store.set(updated, conversationID: conversationID)
                        return try Self.json(["ok": true, "action": "move", "blockCount": updated.blocks.count])
                    }
                }
                // 评论动作（v0.7.24）：comment / comment-resolve / comment-delete。
                if action == "comment" {
                    var blockID: UUID?
                    if let number = (body["blockIndex"] as? Int)
                        ?? (body["blockIndex"] as? Double).map(Int.init)
                        ?? (body["blockIndex"] as? String).flatMap(Int.init) {
                        let board = store.board(for: conversationID)
                        guard board.blocks.indices.contains(number - 1) else {
                            return try Self.json(["error": "Block index \(number) out of range (board has \(board.blocks.count) block(s))"])
                        }
                        blockID = board.blocks[number - 1].id
                    }
                    guard let commentID = store.addComment(
                        text: Self.string(body, "text") ?? "",
                        blockID: blockID, conversationID: conversationID) else {
                        return try Self.json(["error": "Missing text"])
                    }
                    let board = store.board(for: conversationID)
                    return try Self.json(["ok": true, "action": "comment",
                                          "commentId": commentID.uuidString,
                                          "openCount": board.openCommentCount])
                }
                if action == "comment-resolve" || action == "comment-delete" {
                    guard let raw = Self.string(body, "commentId"),
                          let commentID = UUID(uuidString: raw) else {
                        return try Self.json(["error": "Missing/invalid commentId"])
                    }
                    if action == "comment-resolve" {
                        store.toggleCommentResolved(commentID, conversationID: conversationID)
                    } else {
                        store.deleteComment(commentID, conversationID: conversationID)
                    }
                    let board = store.board(for: conversationID)
                    return try Self.json(["ok": true, "action": action,
                                          "commentCount": board.comments?.count ?? 0,
                                          "openCount": board.openCommentCount])
                }
                guard var rawBlocks = body["blocks"] as? [[String: Any]], !rawBlocks.isEmpty else {
                    return try Self.json(["error": "Missing blocks array (action=render|append)"])
                }
                if let evidenceError = WhiteboardEvidence.resolve(
                    &rawBlocks,
                    messages: AgentScheduler.shared.deliveryTarget?.messages ?? []) {
                    return try Self.json(["error": evidenceError])
                }
                let blocks = rawBlocks.prefix(12).compactMap(WhiteboardBlock.make(from:))
                guard !blocks.isEmpty else {
                    return try Self.json(["error": "No valid blocks (mermaid|chart|note|table|image)"])
                }
                let title = Self.string(body, "title")
                if action == "append" || action == "insert" {
                    let existing = store.board(for: conversationID).blocks.count
                    guard existing + blocks.count <= WhiteboardSpec.maxBlocks else {
                        return try Self.json(["error": "Board would exceed \(WhiteboardSpec.maxBlocks) blocks"])
                    }
                    if action == "insert" {
                        let number = (body["index"] as? Int)
                            ?? (body["index"] as? Double).map(Int.init)
                            ?? (body["index"] as? String).flatMap(Int.init)
                            ?? (existing + 1)
                        let at = number - 1
                        guard at >= 0, at <= existing else {
                            return try Self.json(["error": "Insert index \(number) out of range (board has \(existing) block(s))"])
                        }
                        store.apply({ $0 = $0.insertingBlocks(blocks, at: at) }, conversationID: conversationID)
                    } else {
                        store.append(blocks, title: title, conversationID: conversationID)
                    }
                } else {
                    store.set(WhiteboardSpec(title: title ?? "白板", blocks: blocks), conversationID: conversationID)
                }
                return try Self.json([
                    "ok": true,
                    "action": action,
                    "blockCount": store.board(for: conversationID).blocks.count,
                ])
            case ("GET", "/dpp/config"):
                let config = DPPConfigStore.shared
                return try Self.json([
                    "enabled": config.enabled,
                    "promptHints": config.promptHints,
                    "defaultEventMode": config.defaultEventMode,
                    "siteModes": PageEventHub.shared.siteModes,
                    "contextDisabledHosts": Array(config.contextDisabledHosts).sorted(),
                ])
            case ("POST", "/dpp/context-toggle"):
                // per-host 语义上下文注入开关（设计评审 #6）。
                guard let host = Self.string(body, "host"), !host.isEmpty else {
                    return try Self.json(["error": "missing host"])
                }
                let disabled = body["disabled"] as? Bool ?? true
                DPPConfigStore.shared.setContextDisabled(disabled, for: host)
                return try Self.json(["ok": true, "host": host, "contextDisabled": disabled])
            case ("POST", "/dpp/config"):
                let config = DPPConfigStore.shared
                if let enabled = body["enabled"] as? Bool { config.setEnabled(enabled) }
                if let hints = body["promptHints"] as? Bool { config.setPromptHints(hints) }
                if let mode = Self.string(body, "defaultEventMode") {
                    guard [PageEventHub.modeOff, PageEventHub.modeDraft, PageEventHub.modeAuto].contains(mode) else {
                        return try Self.json(["error": "defaultEventMode must be off|draft|auto"])
                    }
                    config.setDefaultEventMode(mode)
                }
                return try Self.json([
                    "ok": true,
                    "enabled": config.enabled,
                    "promptHints": config.promptHints,
                    "defaultEventMode": config.defaultEventMode,
                ])
            case ("POST", "/dpp/mode"):
                guard let host = Self.string(body, "host"), !host.isEmpty else {
                    return try Self.json(["error": "missing host"])
                }
                let mode = Self.string(body, "mode") ?? "draft"
                guard [PageEventHub.modeOff, PageEventHub.modeDraft, PageEventHub.modeAuto].contains(mode) else {
                    return try Self.json(["error": "mode must be off|draft|auto"])
                }
                PageEventHub.shared.setMode(mode, for: host)
                return try Self.json(["ok": true, "host": host, "mode": PageEventHub.shared.mode(for: host)])
            case ("GET", "/dpp/undo"):
                return try Self.json(Self.dppUndoState())
            case ("POST", "/dpp/undo"):
                return try Self.json(await Self.dppUndo(body))
            case ("GET", "/dpp/adapters"):
                // 第三方适配包（2026-10-10）：列表 + 启停 + 坏包错误。
                let store = DPPAdapterStore.shared
                let monitor = DPPAdapterUpdateMonitor.shared
                return try Self.json([
                    "autoUpdate": [
                        "enabled": monitor.enabled,
                        "checking": monitor.checking,
                        "lastCheck": monitor.lastCheck?.timeIntervalSince1970 ?? 0,
                        "updates": monitor.reports.values
                            .filter { $0.status == .updateAvailable }
                            .map(\.name),
                    ],
                    "adapters": store.adapters.map { a in
                        let ops = DPPOpsContract.report(for: a.protocolBody)
                        let record = store.healthRecord(for: a.name)
                        return ["name": a.name, "hosts": a.hosts, "pathPrefixes": a.pathPrefixes,
                         "enabled": store.isEnabled(a),
                         "active": store.isEnabled(a) && !store.autoDisabled.contains(a.name),
                         "notes": a.notes,
                         "health": store.health(of: a.name),
                         "lastSuccessAt": record?.lastSuccessAt?.timeIntervalSince1970 ?? 0,
                         "lastFailureAt": record?.lastFailureAt?.timeIntervalSince1970 ?? 0,
                         "lastError": record?.lastError ?? "",
                         "failureCount": record?.failureCount ?? 0,
                         "successCount": record?.successCount ?? 0,
                         "opsVersion": a.opsVersion ?? 0,
                         "version": a.version ?? 0,
                         "packageHash": a.packageHash ?? "",
                         "verifiedAt": a.verifiedAt?.timeIntervalSince1970 ?? 0,
                         "capabilities": ops.orderedCapabilities.map(\.rawValue),
                         "opsErrors": ops.errors,
                         "sourceURL": a.sourceURL ?? "",
                         "installedAt": a.installedAt?.timeIntervalSince1970 ?? 0,
                         "views": Array(a.protocolBody.views.keys),
                         "actions": a.protocolBody.actions.map(\.name)]
                    },
                    "loadErrors": store.loadErrors,
                ])
            case ("GET", "/dpp/adapter-trust"):
                return try Self.json(DPPAdapterTrustStore.shared.bridgeState())
            case ("POST", "/dpp/adapter-trust"):
                let action = (Self.string(body, "action") ?? "").lowercased()
                switch action {
                case "trust":
                    guard let fingerprint = Self.string(body, "fingerprint"),
                          !fingerprint.isEmpty else {
                        return try Self.json(["error": "fingerprint is required"])
                    }
                    DPPAdapterTrustStore.shared.trust(
                        fingerprint: fingerprint,
                        label: Self.string(body, "label") ?? "")
                case "revoke":
                    guard let fingerprint = Self.string(body, "fingerprint") else {
                        return try Self.json(["error": "fingerprint is required"])
                    }
                    DPPAdapterTrustStore.shared.revoke(fingerprint: fingerprint)
                case "pin":
                    guard let name = Self.string(body, "name"),
                          let version = body["version"] as? Int else {
                        return try Self.json(["error": "name and version are required"])
                    }
                    DPPAdapterTrustStore.shared.pin(adapter: name, version: version)
                case "unpin":
                    guard let name = Self.string(body, "name") else {
                        return try Self.json(["error": "name is required"])
                    }
                    DPPAdapterTrustStore.shared.unpin(adapter: name)
                default:
                    return try Self.json(["error": "action must be trust|revoke|pin|unpin"])
                }
                return try Self.json(DPPAdapterTrustStore.shared.bridgeState())
            case ("POST", "/dpp/adapters/import"):
                guard let path = Self.string(body, "path") else {
                    return try Self.json(["error": "missing path"])
                }
                do {
                    let a = try DPPAdapterStore.shared.importFile(
                        at: URL(fileURLWithPath: path),
                        confirmUpdate: body["confirmUpdate"] as? Bool ?? false,
                        expectedSHA256: Self.string(body, "sha256"))
                    return try Self.json(["ok": true, "name": a.name, "hosts": a.hosts,
                                          "version": a.version ?? 0,
                                          "packageHash": a.packageHash ?? "",
                                          "enabled": DPPAdapterStore.shared.isEnabled(a)])
                } catch {
                    return try Self.json(Self.dppImportErrorPayload(error))
                }
            case ("POST", "/dpp/adapters/draft"):
                // Studio/自动化的落盘入口（v0.8.3）：校验 ops 契约后保存为
                // 禁用草稿；enabled=true 才直接启用。协议体是内联 JSON。
                guard let name = Self.string(body, "name") else {
                    return try Self.json(["error": "missing name"])
                }
                guard let hosts = body["hosts"] as? [String], !hosts.isEmpty else {
                    return try Self.json(["error": "missing hosts"])
                }
                let paths = (body["pathPrefixes"] as? [String]) ?? []
                guard let protoRaw = body["protocolBody"],
                      JSONSerialization.isValidJSONObject(protoRaw),
                      let protoData = try? JSONSerialization.data(withJSONObject: protoRaw),
                      let proto = try? JSONDecoder().decode(DesireProtocol.self, from: protoData) else {
                    return try Self.json(["error": "protocolBody must be a valid DPP JSON object"])
                }
                let structural = DPPAdapterAuthoring.validate(name: name, hosts: hosts, pathPrefixes: paths)
                guard structural.isEmpty else {
                    return try Self.json(["error": structural.joined(separator: "; ")])
                }
                let ops = DPPOpsContract.report(for: proto)
                guard ops.errors.isEmpty else {
                    return try Self.json(["error": ops.errors.joined(separator: "; "),
                                          "warnings": ops.warnings])
                }
                let adapter = DPPAdapter(
                    name: name, hosts: hosts, pathPrefixes: paths,
                    protocolBody: proto,
                    notes: (body["notes"] as? String) ?? "",
                    opsVersion: ops.isOps ? DPPOpsContract.version : nil,
                    verifiedAt: ops.isOps ? Date() : nil)
                do {
                    try DPPAdapterStore.shared.saveDraft(adapter)
                    let enabled = (body["enabled"] as? Bool) ?? false
                    if enabled { DPPAdapterStore.shared.setEnabled(true, for: name) }
                    return try Self.json([
                        "ok": true, "name": name, "enabled": enabled,
                        "capabilities": ops.orderedCapabilities.map(\.rawValue),
                        "warnings": ops.warnings,
                    ])
                } catch {
                    return try Self.json(["error": error.localizedDescription])
                }
            case ("POST", "/dpp/adapters/install"):
                // URL 安装（社区分发闭环）：拉取校验落盘。
                guard let source = Self.string(body, "url") else {
                    return try Self.json(["error": "missing url"])
                }
                do {
                    let a = try await DPPAdapterStore.shared.installFromURL(
                        source,
                        confirmUpdate: body["confirmUpdate"] as? Bool ?? false,
                        expectedSHA256: Self.string(body, "sha256"))
                    return try Self.json(["ok": true, "name": a.name, "hosts": a.hosts,
                                          "version": a.version ?? 0,
                                          "packageHash": a.packageHash ?? "",
                                          "enabled": DPPAdapterStore.shared.isEnabled(a)])
                } catch {
                    return try Self.json(Self.dppImportErrorPayload(error))
                }
            case ("POST", "/dpp/adapters/toggle"):
                guard let name = Self.string(body, "name"), let enabled = body["enabled"] as? Bool else {
                    return try Self.json(["error": "name and enabled required"])
                }
                DPPAdapterStore.shared.setEnabled(enabled, for: name)
                return try Self.json(["ok": true, "name": name, "enabled": enabled])
            case ("POST", "/dpp/adapters/remove"):
                guard let name = Self.string(body, "name") else {
                    return try Self.json(["error": "missing name"])
                }
                DPPAdapterStore.shared.remove(name)
                return try Self.json(["ok": true, "name": name])
            case ("POST", "/dpp/adapters/export"):
                // 可分享的包（v0.8.79 批 3）：规则与协议体照旧，本地溯源与遥测
                // （实测画像/修订史/最近命中失败）不随包走。path 省略 → 下载目录。
                guard let name = Self.string(body, "name") else {
                    return try Self.json(["error": "missing name"])
                }
                let destination = Self.string(body, "path").map {
                    URL(fileURLWithPath: NSString(string: $0).expandingTildeInPath)
                }
                do {
                    let url = try DPPAdapterStore.shared.exportPackage(named: name, to: destination)
                    let bytes = (try? Data(contentsOf: url).count) ?? 0
                    return try Self.json(["ok": true, "name": name, "path": url.path, "bytes": bytes])
                } catch {
                    return try Self.json(["error": error.localizedDescription])
                }
            case ("POST", "/dpp/adapters/update"):
                // 显式更新（HTTPS-only，与 install 同一落盘路径；启用态不变）。
                guard let name = Self.string(body, "name"), !name.isEmpty,
                      let adapter = DPPAdapterStore.shared.adapters.first(where: {
                          $0.name.caseInsensitiveCompare(name) == .orderedSame
                      }), let source = adapter.sourceURL, !source.isEmpty else {
                    return try Self.json(["error": "no adapter with a recorded source URL"])
                }
                do {
                    let installed = try await DPPAdapterStore.shared.installFromURL(
                        source, confirmUpdate: true)
                    return try Self.json(["ok": true, "name": installed.name,
                                          "enabled": DPPAdapterStore.shared.isEnabled(installed)])
                } catch {
                    return try Self.json(Self.dppImportErrorPayload(error))
                }
            case ("GET", "/dpp/adapters/update-monitor"):
                return try Self.json(DPPAdapterUpdateMonitor.shared.payload())
            case ("POST", "/dpp/adapters/update-monitor"):
                if let enabled = body["enabled"] as? Bool {
                    DPPAdapterUpdateMonitor.shared.setEnabled(enabled)
                }
                if body["checkNow"] as? Bool == true {
                    await DPPAdapterUpdateMonitor.shared.checkNow()
                }
                var payload = DPPAdapterUpdateMonitor.shared.payload()
                payload["ok"] = true
                return try Self.json(payload)
            case ("POST", "/dpp/adapters/check-update"):
                // 更新检查（v0.9.3 可选轨道 ①）：按 sourceURL 重新下载并比较包体。
                let wanted = Self.string(body, "name")
                var results: [[String: Any]] = []
                for adapter in DPPAdapterStore.shared.adapters {
                    if let wanted, !wanted.isEmpty,
                       adapter.name.caseInsensitiveCompare(wanted) != .orderedSame { continue }
                    let result = await DPPAdapterUpdateChecker.check(adapter)
                    results.append(["name": result.name,
                                    "status": result.status.rawValue,
                                    "message": result.message])
                }
                return try Self.json(["ok": true, "results": results])
            case ("POST", "/dpp/adapters/verify"):
                // 存活度核对（设计评审 #8 补全；v0.9.0 件 9 起与设置页"验证"按钮
                // 共用 DPPAdapterVerifier）：对每个启用的适配包，找当前打开的
                // 匹配标签页，跑一次真实抽取，报告各视图的元素命中数。
                var reports: [[String: Any]] = []
                for adapter in DPPAdapterStore.shared.adapters where DPPAdapterStore.shared.isEnabled(adapter) {
                    let report = await DPPAdapterVerifier.verify(adapter)
                    reports.append([
                        "name": report.adapterName,
                        "status": report.status,
                        "tab": report.tabURL,
                        "views": report.views.map {
                            ["view": $0.view, "item": $0.item, "elements": $0.elements]
                        },
                    ])
                }
                return try Self.json(["reports": reports])
            case ("GET", "/page/extract"):
                // 与 agent 的 pageExtract **同一实现**（BrowserToolProvider.execute），
                // 只读无审批面——适配包自测的主通道。
                guard let provider = Self.dppToolProvider() else {
                    return try Self.json(["error": "no live agent session"])
                }
                guard let view = Self.string(query, "view"),
                      let toolWebView = Self.dppWebViewForTools() else {
                    return try Self.json(["error": "missing view or no active tab"])
                }
                let argsJSON = Self.toolArgsJSON(["view": view, "all": query["all"] == "1"])
                let call = AgentToolCall(
                    id: UUID().uuidString, type: "function",
                    function: .init(name: "pageExtract", arguments: argsJSON))
                let result = await provider.execute(call, in: toolWebView)
                return try Self.json(["view": view, "result": result])
            case ("POST", "/page/dpp-action"):
                // 与 agent 的 pageAction 同一实现；**只放行 local 效果动作**——
                // persist/outbound 的真实执行必须走 agent 审批链（桥不替代用户授权）。
                guard let provider = Self.dppToolProvider() else {
                    return try Self.json(["error": "no live agent session"])
                }
                guard let name = Self.string(body, "name"),
                      let toolWebView = Self.dppWebViewForTools() else {
                    return try Self.json(["error": "missing name or no active tab"])
                }
                guard let action = TabSessionCoordinator.shared.activeTabManager?.selectedTab?.browser.effectiveProtocol?.actions.first(where: { $0.name == name }),
                      action.isBridgeSafeLocal else {
                    return try Self.json(["error": "DPP action requires Agent approval; run it from the Agent session"])
                }
                let args = body["args"] as? [String: Any] ?? [:]
                let call = AgentToolCall(
                    id: UUID().uuidString, type: "function",
                    function: .init(name: "pageAction",
                                    arguments: Self.toolArgsJSON(["name": name, "args": args])))
                let result = await provider.execute(call, in: toolWebView)
                return try Self.json(["action": name, "result": result])
            case ("GET", "/agent/approvals"):
                guard let session = AgentScheduler.shared.deliveryTarget else {
                    return try Self.json(["pending": false])
                }
                // 跨重启恢复的待批快照（v0.8.80 批 3）：与活审批分开报。
                if let recovered = session.recoveredApproval {
                    return try Self.json([
                        "pending": false,
                        "recovered": true,
                        "tool": recovered.toolName,
                        "arguments": recovered.summary,
                        "risk": recovered.risk,
                        "siteHost": recovered.siteHost ?? "",
                        "explanation": Self.approvalExplanationJSON(recovered.explanation),
                    ])
                }
                guard let pending = session.pendingApproval else {
                    return try Self.json(["pending": false])
                }
                return try Self.json([
                    "pending": true,
                    "tool": pending.toolCall.function.name,
                    "arguments": pending.argumentsSummary,
                    "risk": pending.risk.displayName,
                    "siteHost": pending.siteHost ?? "",
                    "purchase": pending.purchase.map { Self.intentDict($0) } ?? NSNull(),
                    "purchaseNotes": pending.purchaseNotes,
                    "outbound": pending.outbound.map { Self.outboundRequestDict($0) } ?? NSNull(),
                    "outboundNotes": pending.outboundNotes,
                    "actionNotes": pending.actionNotes,
                    "explanation": Self.approvalExplanationJSON(pending.explanation),
                ])
            case ("GET", "/agent/action-ledger"):
                let iso = ISO8601DateFormatter()
                return try Self.json(["rows": PageActionLedger.shared.rows.map { row in
                    [
                        "at": iso.string(from: row.at),
                        "tool": row.tool,
                        "target": row.target,
                        "phrase": row.phrase,
                        "decision": row.decision,
                    ]
                }])
            case ("POST", "/agent/approvals/resolve"):
                guard let decision = Self.string(body, "decision") else {
                    return try Self.json(["error": "missing decision"])
                }
                // 恢复的待批快照：allow / deny 后继续被打断的回合。
                if decision == "recoveredAllow" || decision == "recoveredDeny" {
                    guard let session = AgentScheduler.shared.deliveryTarget,
                          session.recoveredApproval != nil else {
                        return try Self.json(["error": "no recovered approval"])
                    }
                    session.resolveRecoveredApproval(allow: decision == "recoveredAllow")
                    return try Self.json(["ok": true, "decision": decision, "recovered": true])
                }
                let outcome: ApprovalDecision
                switch decision {
                case "allowOnce", "allowTurn": outcome = .allowOnce
                case "alwaysAllow": outcome = .alwaysAllow
                case "deny": outcome = .deny
                default:
                    return try Self.json(["error": "decision must be allowOnce|allowTurn|alwaysAllow|deny"])
                }
                guard let pending = AgentScheduler.shared.deliveryTarget?.pendingApproval else {
                    return try Self.json(["error": "no pending approval"])
                }
                // siteGrant=true 时把决定落成「工具 × 审批站点」规则（0.8.1）；
                // DPP pageAction 仍是「站点 × 动作」授权。
                let siteGrant = body["siteGrant"] as? Bool ?? false
                let batch = decision == "allowTurn" || (body["batch"] as? Bool ?? false)
                AgentScheduler.shared.deliveryTarget?.resolveApproval(outcome, siteGrant: siteGrant, batch: batch)
                return try Self.json(["ok": true, "tool": pending.toolCall.function.name,
                                      "decision": decision, "siteGrant": siteGrant, "batch": batch])
            case ("GET", "/sidecar/info"):
                // Rust 扩展宿主握手（docs/RUST-TOOLS-DESIGN.md）：不可用不是错误，
                // 工具会回到 Swift 原路径。
                let info = await SidecarClient.info()
                return try Self.json([
                    "available": info != nil,
                    "path": SidecarClient.binaryURL?.path ?? "",
                    "protocol": info?.protocolVersion ?? 0,
                    "version": info?.version ?? "",
                    "commands": info?.commands.map(\.name) ?? [],
                ])
            case ("POST", "/sidecar/run"):
                // 与工具走同一个客户端：E2E 不必经过模型就能验证协议。
                guard let command = Self.string(body, "command") else {
                    return try Self.json(["ok": false, "error": "missing command"])
                }
                let args = (body["args"] as? [String: Any]) ?? [:]
                let timeout = (body["timeoutMs"] as? Double).map { $0 / 1000 } ?? 30
                let started = Date()
                do {
                    let result = try await SidecarClient.run(command, args: args, timeout: timeout)
                    return try Self.json(["ok": true, "result": result,
                                          "elapsedMs": Int(Date().timeIntervalSince(started) * 1000)])
                } catch {
                    return try Self.json(["ok": false, "error": "\(error)"])
                }
            case ("GET", "/proxy/breakpoints"):
                let settings = LocalProxyStore.load()
                return try Self.json([
                    "pending": LocalProxy.shared.pendingBreakpoints.map(\.jsonObject),
                    "rules": settings.breakpoints.map { ["pattern": $0.pattern, "methods": $0.methods] },
                ])
            case ("POST", "/proxy/breakpoints/rules"):
                guard let rows = body["rules"] as? [[String: Any]] else {
                    return try Self.json(["ok": false, "error": "missing rules array"])
                }
                var settings = LocalProxyStore.load()
                settings.breakpoints = rows.compactMap { row in
                    guard let pattern = row["pattern"] as? String, !pattern.isEmpty else { return nil }
                    return LocalProxySettings.BreakpointRule(
                        pattern: pattern, methods: (row["methods"] as? [String]) ?? [])
                }
                await LocalProxy.shared.update(settings)
                return try Self.json(["ok": true, "count": settings.breakpoints.count])
            case ("POST", "/proxy/breakpoints/resolve"):
                guard let id = body["id"] as? Int else {
                    return try Self.json(["ok": false, "error": "missing id"])
                }
                let decision = Self.string(body, "decision") ?? "allow"
                guard ["allow", "block", "mock", "modify"].contains(decision) else {
                    return try Self.json(["ok": false, "error": "decision must be allow|block|mock|modify"])
                }
                LocalProxy.shared.resolveBreakpoint(
                    id: id,
                    action: decision,
                    status: (body["status"] as? Int) ?? 200,
                    body: Self.string(body, "body") ?? "{}",
                    requestBody: Self.string(body, "requestBody"),
                    responseBody: Self.string(body, "responseBody"))
                return try Self.json(["ok": true, "id": id, "decision": decision])
            case ("GET", "/proxy/local"):
                return try Self.json(LocalProxy.shared.status())
            case ("POST", "/proxy/local"):
                var settings = LocalProxyStore.load()
                if let enabled = body["enabled"] as? Bool {
                    settings.enabled = enabled
                }
                if let preset = body["preset"] as? String,
                   let value = LocalProxySettings.Preset(rawValue: preset) {
                    settings.preset = value
                }
                if let bytes = body["bytesPerSecond"] as? Int {
                    settings.preset = .custom
                    settings.customBytesPerSecond = bytes
                }
                if let latency = body["latencyMs"] as? Int {
                    settings.preset = .custom
                    settings.customLatencyMs = latency
                }
                if let throttleHosts = body["throttleHosts"] as? [String] {
                    settings.throttleHosts = throttleHosts
                }
                if let block = body["blockHosts"] as? [String] {
                    settings.blockHosts = block
                }
                if let allow = body["allowHosts"] as? [String] {
                    settings.allowHosts = allow
                }
                if let inspection = body["httpsInspection"] as? Bool {
                    settings.httpsInspection = inspection
                }
                if let hosts = body["mitmHosts"] as? [String] {
                    settings.mitmHosts = hosts
                }
                if let excluded = body["mitmExcludeHosts"] as? [String] {
                    settings.mitmExcludeHosts = excluded
                }
                if let mocks = body["mocks"] as? [[String: Any]] {
                    settings.mocks = mocks.map { item in
                        LocalProxySettings.MockRule(
                            urlContains: item["urlContains"] as? String ?? "",
                            status: item["status"] as? Int ?? 200,
                            contentType: item["contentType"] as? String ?? "application/json",
                            body: item["body"] as? String ?? ""
                        )
                    }
                }
                if let headers = body["requestHeaders"] as? [[String: Any]] {
                    settings.requestHeaders = headers.map { item in
                        LocalProxySettings.HeaderRule(
                            name: item["name"] as? String ?? "",
                            value: item["value"] as? String ?? ""
                        )
                    }
                }
                if let rawDNS = body["secureDNS"] as? String,
                   let dns = LocalProxySettings.SecureDNS(rawValue: rawDNS.lowercased()) {
                    settings.secureDNS = dns
                }
                if let url = body["customDoHURL"] as? String {
                    settings.customDoHURL = url
                }
                await LocalProxy.shared.update(settings)
                return try Self.json(LocalProxy.shared.status())
            case ("POST", "/proxy/local/reset"):
                LocalProxy.shared.resetCounters()
                return try Self.json(LocalProxy.shared.status())
            case ("GET", "/proxy/mitm/ca"):
                let ca = MitmCAStore.load()
                let trusted = await Task.detached { MitmCAStore.isTrusted() }.value
                return try Self.json([
                    "present": ca != nil,
                    "trusted": ca != nil && trusted,
                    "certPem": ca?.certPem ?? "",
                ])
            case ("POST", "/proxy/mitm/ca"):
                switch Self.string(body, "action") ?? "" {
                case "generate":
                    do {
                        let ca = try await MitmCAStore.generate()
                        return try Self.json(["ok": true, "present": true, "certPem": ca.certPem])
                    } catch {
                        return try Self.json(["ok": false, "error": "\(error)"])
                    }
                case "install":
                    let error = await Task.detached { MitmCAStore.installTrust() }.value
                    let trusted = await Task.detached { MitmCAStore.isTrusted() }.value
                    if let error {
                        return try Self.json(["ok": false, "error": error])
                    }
                    return try Self.json(["ok": true, "trusted": trusted])
                case "remove":
                    let error = await Task.detached { MitmCAStore.removeTrust() }.value
                    if let error {
                        return try Self.json(["ok": false, "error": error])
                    }
                    return try Self.json(["ok": true, "trusted": false])
                case "delete":
                    _ = await Task.detached { MitmCAStore.removeTrust() }.value
                    MitmCAStore.delete()
                    return try Self.json(["ok": true, "present": false])
                default:
                    return try Self.json(["ok": false, "error": "action must be generate|install|remove|delete"])
                }
            case ("POST", "/sidecar/override"):
                // 测试用：把客户端指向别的二进制（空 = 恢复随包的那个）。
                let path = Self.string(body, "path") ?? ""
                SidecarClient.setOverride(path.isEmpty ? nil : path)
                let info = await SidecarClient.info()
                return try Self.json(["ok": true, "available": info != nil,
                                      "path": SidecarClient.binaryURL?.path ?? ""])
            case ("GET", "/dpp/action-approvals"):
                // DPP 逐动作放行清单（0.6.7）：host × action 的用户授权。
                return try Self.json([
                    "rules": DPPActionApprovals.shared.all().map { r in
                        ["id": r.id.uuidString, "host": r.host, "action": r.actionName,
                         "decision": r.decision ?? "allow"]
                    }
                ])
            case ("POST", "/dpp/action-approvals/allow"):
                guard let host = Self.string(body, "host"), let action = Self.string(body, "action") else {
                    return try Self.json(["error": "host and action required"])
                }
                DPPActionApprovals.shared.allow(host: host, frameHost: nil, actionName: action)
                return try Self.json(["ok": true, "host": host, "action": action])
            case ("POST", "/dpp/action-approvals/deny"):
                // 逐动作拒绝（v0.9.23 ⑩）：deny 压过 allow。
                guard let host = Self.string(body, "host"), let action = Self.string(body, "action") else {
                    return try Self.json(["error": "host and action required"])
                }
                DPPActionApprovals.shared.deny(host: host, frameHost: nil, actionName: action)
                return try Self.json(["ok": true, "host": host, "action": action,
                                      "decision": "deny"])
            case ("POST", "/dpp/action-approvals/revoke"):
                if let ruleID = Self.string(body, "id").flatMap(UUID.init) {
                    DPPActionApprovals.shared.revoke(ruleID: ruleID)
                } else if let host = Self.string(body, "host"), let action = Self.string(body, "action") {
                    DPPActionApprovals.shared.revoke(host: host, frameHost: nil, actionName: action)
                } else {
                    return try Self.json(["error": "id or host+action required"])
                }
                return try Self.json(["ok": true])
            case ("GET", "/downloads/dangerous"):
                let tm = try tabManager
                if let pending = tm?.selectedTab?.browser.pendingDangerousDownload {
                    return try Self.json(["pending": ["url": pending.url.absoluteString, "filename": pending.filename]])
                }
                return try Self.json(["pending": NSNull()])
            case ("POST", "/downloads/dangerous/resolve"):
                let tm = try tabManager
                guard let pending = tm?.selectedTab?.browser.pendingDangerousDownload else {
                    return try Self.json(["error": "no pending dangerous-download confirmation"])
                }
                let allow = body["allow"] as? Bool ?? false
                pending.respond(allow)
                return try Self.json(["ok": true, "allow": allow])
            case ("POST", "/passwords/add"):
                return try Self.json(Self.addPassword(domain: Self.string(body, "domain") ?? "",
                                                      username: Self.string(body, "username") ?? "",
                                                      password: Self.string(body, "password") ?? ""))
            case ("POST", "/passwords/import"):
                return try Self.json(Self.importPasswordCSV(Self.string(body, "csv") ?? ""))
            case ("POST", "/passwords/resolve"):
                return try Self.json(Self.resolvePasswordSave(body["save"] as? Bool ?? true))
            case ("POST", "/passwords/delete"):
                return try Self.json(Self.deletePasswords(
                    domain: Self.string(body, "domain") ?? "",
                    username: Self.string(body, "username")))
            case ("POST", "/passwords/update"):
                return try Self.json(Self.updatePassword(
                    domain: Self.string(body, "domain") ?? "",
                    username: Self.string(body, "username") ?? "",
                    newDomain: Self.string(body, "newDomain"),
                    newUsername: Self.string(body, "newUsername"),
                    newPassword: Self.string(body, "newPassword")))
            case ("POST", "/passwords/verify"):
                return try Self.json(Self.verifyPassword(
                    domain: Self.string(body, "domain") ?? "",
                    username: Self.string(body, "username") ?? "",
                    password: Self.string(body, "password") ?? ""))
            case ("GET", "/autofill/profiles"):
                return try Self.json(Self.autofillProfiles())
            case ("POST", "/autofill/new"):
                guard let app = AppState.live else { return try Self.json(["error": "app state not ready"]) }
                app.formAutofillStore.newProfile()
                return try Self.json(Self.autofillProfiles())
            case ("POST", "/autofill/save-current"):
                guard let app = AppState.live else { return try Self.json(["error": "app state not ready"]) }
                app.formAutofillStore.saveCurrentToLibrary()
                return try Self.json(Self.autofillProfiles())
            case ("POST", "/autofill/load"):
                guard let app = AppState.live,
                      let id = Self.string(body, "id").flatMap(UUID.init(uuidString:)) else {
                    return try Self.json(["error": "missing or invalid id"])
                }
                app.formAutofillStore.load(id)
                return try Self.json(Self.autofillProfiles())
            case ("POST", "/autofill/delete"):
                guard let app = AppState.live,
                      let id = Self.string(body, "id").flatMap(UUID.init(uuidString:)) else {
                    return try Self.json(["error": "missing or invalid id"])
                }
                app.formAutofillStore.delete(id)
                return try Self.json(Self.autofillProfiles())
            case ("POST", "/translate/system"):
                // 端上整页翻译（v0.8.87 批 1）：系统 Translation，零 token。
                guard let tab = Self.shared.resolveIndex(Self.index(body)) else {
                    return try Self.json(["error": "no such tab"])
                }
                let raw = Self.string(body, "mode")?.lowercased() ?? "replace"
                let mode: SystemPageTranslationService.Mode =
                    (raw == "interlinear" || raw == "bilingual") ? .interlinear : .replace
                SystemPageTranslationService.shared.toggle(webView: tab.browser.webView,
                                                           tabID: tab.id, mode: mode)
                return try Self.json(["ok": true, "mode": mode.rawValue])
            case ("POST", "/translate/stop"):
                guard let tab = Self.shared.resolveIndex(Self.index(body)) else {
                    return try Self.json(["error": "no such tab"])
                }
                SystemPageTranslationService.shared.stop(webView: tab.browser.webView,
                                                         tabID: tab.id)
                return try Self.json(["ok": true])
            case ("POST", "/translate/ondevice"):
                guard let text = Self.string(body, "text"), !text.isEmpty else {
                    return try Self.json(["error": "text required"])
                }
                do {
                    let translated = try await SystemTextTranslationService.shared
                        .translate(text, target: Self.string(body, "target"))
                    return try Self.json(["ok": true, "engine": "system",
                                          "translation": translated])
                } catch {
                    return try Self.json(["error": error.localizedDescription])
                }
            case ("POST", "/translate/document"):
                guard let path = Self.string(body, "path"), !path.isEmpty else {
                    return try Self.json(["error": "path required"])
                }
                let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
                guard FileManager.default.fileExists(atPath: url.path) else {
                    return try Self.json(["error": "file not found"])
                }
                let output = Self.string(body, "output").map {
                    URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath)
                }
                let id = DocumentTranslationStore.shared.start(
                    path: url, output: output, target: Self.string(body, "target"))
                return try Self.json(["ok": true, "id": id])
            case ("GET", "/translate/jobs"):
                return try Self.json([
                    "ok": true,
                    "jobs": DocumentTranslationStore.shared.jobs.map { job in
                        ["id": job.id.uuidString, "source": job.sourcePath,
                         "output": job.outputPath, "status": job.status,
                         "done": job.doneChunks, "total": job.totalChunks,
                         "error": job.error,
                         "startedAt": job.startedAt.timeIntervalSince1970] as [String: Any]
                    },
                ])
            case ("POST", "/translate/mock"):
                // DEBUG-only 假引擎（E2E）：系统语言包未安装也能验证管线。
                #if DEBUG
                let enabled = (body["enabled"] as? Bool) ?? true
                SystemTranslationMock.setEnabled(enabled)
                return try Self.json(["ok": true, "enabled": enabled])
                #else
                return try Self.json(["error": "debug builds only"])
                #endif
            case ("GET", "/translate/state"):
                let service = SystemPageTranslationService.shared
                return try Self.json([
                    "ok": true,
                    "active": service.activeTabIDs.map(\.uuidString),
                    "running": service.isRunning,
                    "done": service.doneCount,
                    "total": service.totalCount,
                    "error": service.lastError ?? "",
                    "suggestsAI": service.suggestsAI,
                    "needsDownload": service.needsLanguageDownload,
                    "source": service.lastSourceLanguage,
                    "target": service.lastTargetLanguage,
                    "cacheHits": service.lastCacheHits,
                ])
            case ("POST", "/translate/text"):
                guard let text = Self.string(body, "text"),
                      !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    return try Self.json(["error": "missing text"])
                }
                do {
                    let translated = try await SelectionAssistService.stream(
                        text: text,
                        systemPrompt: "You are a precise translator. Translate the user's text into the language they are most likely reading (Chinese if the text is not Chinese, English otherwise). Keep names, numbers, code and formatting. Output only the translation.",
                        userPrompt: text,
                        onDelta: { _ in },
                        onUsage: { prompt, completion, model in
                            AgentSessionStore.recordBypassUsage(kind: "selectionAssist", prompt: prompt,
                                                                completion: completion, model: model)
                        })
                    return try Self.json(["ok": true, "translation": translated])
                } catch {
                    return try Self.json(["error": error.localizedDescription])
                }
            case ("POST", "/autofill/import-csv"):
                guard let path = Self.string(body, "path"), !path.isEmpty else {
                    return try Self.json(["error": "path is required"])
                }
                guard let app = AppState.live else {
                    return try Self.json(["error": "app state not ready"])
                }
                do {
                    let report = try await MainActor.run {
                        try app.formAutofillStore.importCSV(
                            from: URL(fileURLWithPath: (path as NSString).expandingTildeInPath))
                    }
                    return try Self.json([
                        "ok": true, "added": report.added,
                        "skipped": report.skipped, "duplicates": report.duplicates,
                        "issues": report.issues.map { ["line": $0.line, "reason": $0.reason] },
                    ])
                } catch {
                    return try Self.json(["error": error.localizedDescription])
                }
            case ("POST", "/autofill/update"):
                guard let app = AppState.live else { return try Self.json(["error": "app state not ready"]) }
                func text(_ key: String) -> String? { Self.string(body, key) }
                app.formAutofillStore.profile.label = text("label") ?? app.formAutofillStore.profile.label
                app.formAutofillStore.profile.givenName = text("givenName") ?? app.formAutofillStore.profile.givenName
                app.formAutofillStore.profile.familyName = text("familyName") ?? app.formAutofillStore.profile.familyName
                app.formAutofillStore.profile.email = text("email") ?? app.formAutofillStore.profile.email
                app.formAutofillStore.profile.phone = text("phone") ?? app.formAutofillStore.profile.phone
                app.formAutofillStore.profile.organization = text("organization") ?? app.formAutofillStore.profile.organization
                app.formAutofillStore.profile.streetAddress = text("streetAddress") ?? app.formAutofillStore.profile.streetAddress
                app.formAutofillStore.profile.city = text("city") ?? app.formAutofillStore.profile.city
                app.formAutofillStore.profile.state = text("state") ?? app.formAutofillStore.profile.state
                app.formAutofillStore.profile.zipCode = text("zipCode") ?? app.formAutofillStore.profile.zipCode
                app.formAutofillStore.profile.country = text("country") ?? app.formAutofillStore.profile.country
                return try Self.json(Self.autofillProfiles())
            case ("POST", "/autofill/fill"):
                guard let app = AppState.live,
                      let tab = Self.shared.resolveIndex(Self.index(body)) else {
                    return try Self.json(["error": "no such tab"])
                }
                let profileID = Self.string(body, "profileID").flatMap(UUID.init(uuidString:))
                tab.browser.webView.evaluateJavaScript(app.formAutofillStore.fillScript(for: profileID),
                                                       in: nil, in: WebView.agentToolWorld,
                                                       completionHandler: nil)
                return try Self.json(["ok": true])
            case ("POST", "/passwords/health"):
                return try Self.json(Self.passwordHealth())
            case ("POST", "/passwords/health/mute"):
                guard let app = AppState.live,
                      let id = Self.string(body, "id").flatMap(UUID.init(uuidString:)) else {
                    return try Self.json(["error": "missing/invalid id"])
                }
                if body["clear"] as? Bool == true {
                    app.passwordStore.unmuteHealth(entryID: id)
                } else {
                    let days = body["days"] as? Int
                    app.passwordStore.muteHealth(entryID: id, days: days)
                }
                return try Self.json(["ok": true,
                                      "muted": app.passwordStore.mutedHealthIDs().contains(id)])
            case ("POST", "/passwords/archive/export"):
                guard let app = AppState.live,
                      let password = Self.string(body, "password"), !password.isEmpty else {
                    return try Self.json(["error": "missing password"])
                }
                do {
                    let data = try app.passwordStore.exportArchive(password: password)
                    return try Self.json(["ok": true, "data": data.base64EncodedString()])
                } catch {
                    return try Self.json(["error": error.localizedDescription])
                }
            case ("GET", "/payment-cards"):
                return try Self.json(["ok": true,
                                      "cards": PaymentCardStore.shared.cards.map {
                                        ["id": $0.id.uuidString, "label": $0.label,
                                         "holder": $0.cardholder, "brand": $0.brand,
                                         "last4": $0.last4, "month": $0.expiryMonth,
                                         "year": $0.expiryYear]
                                      }])
            case ("POST", "/payment-cards/add"):
                guard let holder = Self.string(body, "holder"),
                      let number = Self.string(body, "number"),
                      let month = body["month"] as? Int,
                      let year = body["year"] as? Int else {
                    return try Self.json(["error": "missing holder/number/month/year"])
                }
                do {
                    let card = try await MainActor.run {
                        try PaymentCardStore.shared.add(
                            label: Self.string(body, "label") ?? "",
                            cardholder: holder, number: number,
                            expiryMonth: month, expiryYear: year)
                    }
                    return try Self.json(["ok": true, "id": card.id.uuidString,
                                          "brand": card.brand, "last4": card.last4])
                } catch {
                    return try Self.json(["error": error.localizedDescription])
                }
            case ("POST", "/payment-cards/verify"):
                // 只回答"是否一致"（布尔）：必须已经知道卡号才问得出 true，端点本身
                // 不泄露任何数字。同步 E2E 用它断言卡号本体到了另一台设备。
                guard let id = Self.string(body, "id").flatMap(UUID.init(uuidString:)),
                      let card = PaymentCardStore.shared.cards.first(where: { $0.id == id }) else {
                    return try Self.json(["error": "no such card"])
                }
                let expected = PaymentCardNumber.digits(Self.string(body, "number") ?? "")
                let actual = (await MainActor.run { PaymentCardStore.shared.number(for: card) })
                    .map(PaymentCardNumber.digits) ?? ""
                return try Self.json(["ok": true, "matches": !expected.isEmpty && expected == actual])
            case ("POST", "/payment-cards/import-csv"):
                guard let path = Self.string(body, "path"), !path.isEmpty else {
                    return try Self.json(["error": "path is required"])
                }
                do {
                    let report = try await MainActor.run {
                        try PaymentCardStore.shared.importCSV(
                            from: URL(fileURLWithPath: (path as NSString).expandingTildeInPath))
                    }
                    return try Self.json([
                        "ok": true, "added": report.added, "skipped": report.skipped,
                        "duplicates": report.duplicates, "ignoredCVV": report.ignoredCVV,
                        "issues": report.issues.map { ["line": $0.line, "reason": $0.reason] },
                    ])
                } catch {
                    return try Self.json(["error": error.localizedDescription])
                }
            case ("POST", "/payment-cards/update"):
                guard let id = Self.string(body, "id").flatMap(UUID.init(uuidString:)),
                      let card = PaymentCardStore.shared.cards.first(where: { $0.id == id }) else {
                    return try Self.json(["error": "no such card"])
                }
                do {
                    let updated = try PaymentCardStore.shared.update(
                        card,
                        label: Self.string(body, "label") ?? card.label,
                        cardholder: Self.string(body, "holder") ?? card.cardholder,
                        number: Self.string(body, "number"),
                        expiryMonth: body["month"] as? Int ?? card.expiryMonth,
                        expiryYear: body["year"] as? Int ?? card.expiryYear)
                    return try Self.json(["ok": true, "id": updated.id.uuidString,
                                          "brand": updated.brand, "last4": updated.last4,
                                          "month": updated.expiryMonth, "year": updated.expiryYear])
                } catch {
                    return try Self.json(["error": error.localizedDescription])
                }
            case ("POST", "/payment-cards/delete"):
                guard let id = Self.string(body, "id").flatMap(UUID.init(uuidString:)),
                      let card = PaymentCardStore.shared.cards.first(where: { $0.id == id }) else {
                    return try Self.json(["error": "no such card"])
                }
                PaymentCardStore.shared.delete(card)
                return try Self.json(["ok": true])
            case ("POST", "/passwords/archive/import"):
                guard let app = AppState.live,
                      let raw = Self.string(body, "data"),
                      let data = Data(base64Encoded: raw),
                      let password = Self.string(body, "password"), !password.isEmpty else {
                    return try Self.json(["error": "missing data/password"])
                }
                do {
                    let result = try app.passwordStore.importArchive(data, password: password)
                    return try Self.json(["ok": true, "imported": result.imported,
                                          "skipped": result.skipped])
                } catch {
                    return try Self.json(["error": error.localizedDescription])
                }
            case ("POST", "/passwords/breach-check"):
                let endpoint = Self.string(body, "endpoint").flatMap { URL(string: $0) }
                let report = await Self.passwordBreachCheck(endpoint: endpoint)
                return try Self.json(report)
            case ("GET", "/import/browsers"):
                return try Self.json(Self.importBrowsers())
            case ("POST", "/import/preview"):
                return try Self.json(Self.importPreview(path: Self.string(body, "path") ?? ""))
            case ("POST", "/import/run"):
                return try Self.json(Self.importRun(body: body))
            case ("GET", "/feeds"):
                return try Self.json(Self.feedsState())
            case ("POST", "/feeds/refresh"):
                guard let url = Self.string(body, "url"),
                      let feed = FeedStore.shared.feed(url: url) else {
                    return try Self.json(["error": "not subscribed"])
                }
                let added = await FeedFetcher.shared.fetch(feed: feed)
                return try Self.json(["ok": true, "new": added])
            case ("POST", "/feeds/subscribe"):
                return try Self.json(Self.subscribeFeed(body))
            case ("GET", "/webapps"):
                return try Self.json(Self.webApps())
            case ("POST", "/webapps/add"):
                return try Self.json(Self.addWebApp(body: body))
            case ("GET", "/webapps/manifest"):
                return try Self.json(await Self.webAppManifest(
                    url: Self.string(query, "url") ?? ""))
            case ("POST", "/webapps/install"):
                return try Self.json(await Self.installWebAppFromManifest(body: body))
            case ("POST", "/webapps/launcher"):
                return try Self.json(await Self.webAppLauncher(body: body))
            case ("POST", "/webapps/open"):
                return try Self.json(Self.openWebApp(id: Self.string(body, "id") ?? ""))
            case ("POST", "/webapps/delete"):
                return try Self.json(Self.deleteWebApp(id: Self.string(body, "id") ?? ""))
            case ("GET", "/webapps/window"):
                return try Self.json(Self.webAppWindowInfo(id: Self.string(query, "id") ?? ""))
            case ("POST", "/webapps/eval"):
                return try Self.json(await Self.webAppEval(
                    id: Self.string(body, "id") ?? "",
                    code: Self.string(body, "code") ?? ""))
            case ("POST", "/upload-intent"):
                return try Self.json(Self.uploadIntent(body: body))
            case ("POST", "/webapps/close"):
                return try Self.json(Self.closeWebApp(id: Self.string(body, "id") ?? ""))
            case ("POST", "/webapps/dialog"):
                return try Self.json(Self.webAppDialog(body: body))
            case ("POST", "/webapps/window/frame"):
                return try Self.json(Self.webAppWindowFrame(body: body))
            case ("POST", "/webapps/warning"):
                return try Self.json(Self.webAppWarning(body: body))
            case ("POST", "/guest/window"):
                // 桥可能在后台、没有 key window：走活动窗口认领的通知，
                // 不依赖 CommandBus 的 key-window 守卫。
                if let manager = try? Self.shared.tabManager {
                    TabSessionCoordinator.shared.setActive(manager)
                }
                NotificationCenter.default.post(name: .desireOpenGuestWindow,
                                                object: nil)
                return try Self.json(["ok": true])
            case ("POST", "/guest/end"):
                guard let manager = TabSessionCoordinator.shared.activeTabManager,
                      manager.isGuest else {
                    return try Self.json(["error": "active window is not a Guest window"])
                }
                WindowSurfaceRegistry.shared.window(for: manager.sessionKey)?.close()
                return try Self.json(["ok": true])
            case ("GET", "/site-settings"):
                return try Self.json(Self.siteSettings(host: Self.string(query, "host") ?? ""))
            case ("POST", "/site-settings/darkmode"):
                return try Self.json(Self.setSiteDarkMode(
                    host: Self.string(body, "host") ?? "",
                    enabled: body["enabled"] as? Bool ?? false
                ))
            case ("POST", "/site-settings/javascript"):
                return try Self.json(Self.setSiteJavaScript(body))
            case ("GET", "/settings/proxy"):
                return try Self.json(Self.proxyState())
            case ("POST", "/settings/proxy"):
                return try Self.json(Self.setProxy(body))
            case ("GET", "/settings/gpc"):
                let enabled = AppState.live?.settings.sendGlobalPrivacyControl ?? false
                var header = false
                if #available(macOS 27.0, *), enabled { header = true }
                return try Self.json(["enabled": enabled, "header": header])
            case ("POST", "/settings/gpc"):
                guard let app = AppState.live else { return try Self.json(["error": "app state not ready"]) }
                let enabled = body["enabled"] as? Bool ?? false
                app.settings.sendGlobalPrivacyControl = enabled
                return try Self.json(["ok": true, "enabled": app.settings.sendGlobalPrivacyControl])
            case ("GET", "/settings/popup-block"):
                return try Self.json([
                    "enabled": AppState.live?.settings.blockGesturelessPopups ?? false,
                    // 自动播放「从不」档也会顺带拦无手势弹窗（创建期烙入，既有行为）。
                    "autoplayNever": AppState.live?.settings.autoPlayPolicy == .never,
                ])
            case ("POST", "/settings/popup-block"):
                guard let app = AppState.live else { return try Self.json(["error": "app state not ready"]) }
                app.settings.blockGesturelessPopups = body["enabled"] as? Bool ?? false
                return try Self.json(["ok": true, "enabled": app.settings.blockGesturelessPopups])
            case ("GET", "/settings/smooth-scroll"):
                return try Self.json(Self.smoothScrollState())
            case ("POST", "/settings/smooth-scroll"):
                if let enabled = body["enabled"] as? Bool {
                    AppPrefs.defaults.set(enabled, forKey: "smoothScroll.enabled")
                }
                if let ms = body["durationMs"] as? Int {
                    AppPrefs.defaults.set(min(800, max(120, ms)), forKey: "smoothScroll.durationMs")
                }
                var state = Self.smoothScrollState()
                state["ok"] = true
                return try Self.json(state)
            case ("GET", "/settings/background-limits"):
                return try Self.json(Self.backgroundLimitsState())
            case ("GET", "/settings/sites"):
                return try Self.json(Self.siteSettingsOverviewState(query: Self.string(query, "q") ?? Self.string(body, "q") ?? ""))
            case ("POST", "/settings/sites/clear"):
                return try Self.json(Self.siteSettingsClear(body: body))
            case ("POST", "/settings/background-limits"):
                let current = BackgroundAgentRunner.limits
                let next = BackgroundLimitsCore.Limits(
                    inactivitySeconds: body["inactivitySeconds"] as? Int ?? current.inactivitySeconds,
                    hardMaxSeconds: body["hardMaxSeconds"] as? Int ?? current.hardMaxSeconds,
                    approvalSeconds: body["approvalSeconds"] as? Int ?? current.approvalSeconds)
                switch BackgroundLimitsCore.validate(next) {
                case .success(let valid):
                    BackgroundAgentRunner.writeLimits(valid)
                    var state = Self.backgroundLimitsState()
                    state["ok"] = true
                    return try Self.json(state)
                case .failure(let error):
                    return try Self.json(["ok": false, "error": error.message])
                }
            case ("GET", "/settings/mouse-gestures"):
                return try Self.json(Self.mouseGestureState())
            case ("POST", "/settings/mouse-gestures"):
                let gestureStore = MouseGestureStore.shared
                if let raw = body["mapping"] {
                    guard let next = raw as? [String: String] else {
                        return try Self.json(["ok": false, "error": "mapping must be an object of trail→action strings"])
                    }
                    if let error = gestureStore.setMapping(next) {
                        return try Self.json(["ok": false, "error": error])
                    }
                }
                if let enabled = body["gestureEnabled"] as? Bool {
                    gestureStore.gestureEnabled = enabled
                }
                if let enabled = body["superDragEnabled"] as? Bool {
                    gestureStore.superDragEnabled = enabled
                }
                var state = Self.mouseGestureState()
                state["ok"] = true
                return try Self.json(state)
            case ("POST", "/diag/mouse-gesture"):
                let trail = Self.string(body, "trail") ?? ""
                guard let action = MouseGestureStore.shared.performGesture(trail) else {
                    return try Self.json(["ok": false, "error": "unmapped or invalid trail"])
                }
                return try Self.json(["ok": true, "trail": trail, "action": action])
            case ("GET", "/popups/blocked"):
                return try Self.json(Self.popupBlockedState(index: Self.index(query)))
            case ("POST", "/popups/allow"):
                guard let host = Self.string(body, "host"), !host.isEmpty else {
                    return try Self.json(["error": "host required"])
                }
                guard let store = AppState.live?.privacy.permissionStore else {
                    return try Self.json(["error": "app state not ready"])
                }
                store.set(.allow, host: host, type: .popups)
                return try Self.json(["ok": true, "host": host,
                                      "rule": store.decision(for: host, type: .popups)?.rawValue ?? ""])
            case ("POST", "/site-settings/zoom"):
                return try Self.json(Self.setSiteZoom(
                    host: Self.string(body, "host") ?? "",
                    zoom: body["zoom"] as? Double ?? 1.0
                ))
            case ("POST", "/site-settings/font"):
                return try Self.json(Self.setSiteFont(body: body))
            case ("POST", "/site-settings/auto-bilingual"):
                guard let host = Self.string(body, "host"), !host.isEmpty,
                      let enabled = body["enabled"] as? Bool else {
                    return try Self.json(["error": "host and enabled required"])
                }
                AppState.live?.siteSettingsStore.setAutoBilingual(enabled, for: host)
                return try Self.json(["ok": true, "host": host, "autoBilingual": enabled])
            case ("POST", "/site-settings/mute"):
                guard let host = Self.string(body, "host"), !host.isEmpty,
                      let enabled = body["enabled"] as? Bool else {
                    return try Self.json(["error": "host and enabled required"])
                }
                AppState.live?.siteSettingsStore.setMuted(enabled, for: host)
                if let tab = Self.shared.resolveIndex(Self.index(body)),
                   tab.browser.webView.url?.host == host {
                    tab.audioMuted = enabled
                }
                return try Self.json(["ok": true, "host": host, "muted": enabled])
            case ("POST", "/site-settings/adblock"):
                guard let host = Self.string(body, "host"), !host.isEmpty,
                      let exempt = body["exempt"] as? Bool else {
                    return try Self.json(["error": "host and exempt required"])
                }
                AppState.live?.siteSettingsStore.setAdBlockExempt(exempt, for: host)
                return try Self.json(["ok": true, "host": host, "exempt": exempt])
            case ("GET", "/site-settings/adblock/status"):
                let host = (Self.string(query, "host") ?? "").lowercased()
                guard !host.isEmpty else {
                    return try Self.json(["error": "host required"])
                }
                let store = AppState.live?.siteSettingsStore
                let applied = ContentBlockerStore.live?.exemptionApplication(for: host)
                return try Self.json([
                    "host": host,
                    "exempt": store?.adBlockExempt(for: host) ?? false,
                    "applied": applied.map { $0.exempt as Any } ?? NSNull(),
                    "appliedAt": applied.map { ISO8601DateFormatter().string(from: $0.at) as Any }
                        ?? NSNull(),
                ])
            case ("POST", "/site-settings/autoplay"):
                return try Self.json(Self.setSiteAutoPlay(body: body))
            case ("GET", "/site-agent-prefs"):
                return try Self.json(SiteAgentPreferenceStore.shared.payload())
            case ("POST", "/site-agent-prefs"):
                guard let host = Self.string(body, "host"), !host.isEmpty else {
                    return try Self.json(["error": "host required"])
                }
                let updated = SiteAgentPreferenceStore.shared.update(
                    host: host,
                    autoOperate: body["autoOperate"] as? Bool,
                    requireConfirmation: body["requireConfirmation"] as? Bool,
                    alwaysIsolate: body["alwaysIsolate"] as? Bool)
                var out = SiteAgentPreferenceStore.shared.payload()
                out["ok"] = true
                out["updated"] = updated != nil
                return try Self.json(out)
            case ("POST", "/site-agent-prefs/remove"):
                let host = Self.string(body, "host") ?? ""
                SiteAgentPreferenceStore.shared.remove(host: host)
                var out = SiteAgentPreferenceStore.shared.payload()
                out["ok"] = true
                return try Self.json(out)
            case ("POST", "/site-settings/clear"):
                return try Self.json(Self.clearSiteSettings(host: Self.string(body, "host") ?? ""))
            case ("GET", "/palette"):
                return try Self.json(Self.palette(query: Self.string(query, "q") ?? ""))
            case ("GET", "/agent/weekly-digest"):
                return try Self.json(Self.weeklyDigestState())
            case ("POST", "/agent/weekly-digest"):
                return try Self.json(await Self.weeklyDigestAction(
                    action: Self.string(body, "action") ?? "run-now",
                    writeToNotes: body["writeToNotes"] as? Bool ?? false,
                    conversationId: Self.string(body, "conversationId")))
            case ("GET", "/agent/rule-draft"):
                return try Self.json(Self.agentRuleDraft(
                    conversation: Self.string(query, "conversation"),
                    turn: Int(Self.string(query, "turn") ?? "")))
            case ("GET", "/agent/find"):
                return try Self.json(Self.agentMessageFind(
                    query: Self.string(query, "q") ?? "",
                    window: Self.string(query, "window"),
                    mode: Self.string(query, "mode") ?? "substring",
                    wholeWord: ["1", "true", "yes"].contains((Self.string(query, "wholeWord") ?? "").lowercased()),
                    caseSensitive: ["1", "true", "yes"].contains((Self.string(query, "caseSensitive") ?? "").lowercased()),
                    fields: Self.string(query, "fields")))
            case ("GET", "/agent/archive"):
                return try Self.json(Self.agentArchiveList(
                    window: Self.string(query, "window"),
                    query: Self.string(query, "q")))
            case ("POST", "/agent/archive/restore"):
                return try Self.json(Self.agentArchiveRestore(window: Self.string(body, "window")))
            case ("POST", "/agent/archive/clear"):
                return try Self.json(Self.agentArchiveClear(window: Self.string(body, "window")))
            case ("GET", "/bilingual"):
                return try Self.json(Self.bilingualState())
            case ("POST", "/bilingual"):
                return try Self.json(Self.setBilingual(
                    on: body["on"] as? Bool ?? false,
                    index: Self.index(body)))
            case ("POST", "/bilingual/save-book"):
                return try Self.json(await Self.saveBilingualBook(index: Self.index(body)))
            case ("GET", "/quickdial"):
                return try Self.json(Self.quickDial())
            case ("POST", "/quickdial/add"):
                return try Self.json(Self.addQuickDial(
                    title: Self.string(body, "title") ?? "",
                    url: Self.string(body, "url") ?? ""
                ))
            case ("POST", "/quickdial/delete"):
                return try Self.json(Self.deleteQuickDial(url: Self.string(body, "url") ?? ""))
            case ("GET", "/suggest"):
                return try Self.json(Self.suggest(query: Self.string(query, "q") ?? ""))
            case ("GET", "/agent/stats"):
                return try Self.json(Self.usageStats(
                    days: Int(Self.string(query, "days") ?? "")))
            case ("GET", "/agent/undo"):
                return try Self.json(Self.writeUndoGroups())
            case ("POST", "/agent/undo/revert"):
                return try Self.json(Self.revertWriteUndo(
                    id: Self.string(body, "id") ?? ""))
            case ("GET", "/agent/trace"):
                return try Self.json(Self.agentTrace(
                    conversation: Self.string(query, "conversation"),
                    limit: Int(Self.string(query, "limit") ?? "")))
            case ("GET", "/conversations"):
                return try Self.json(Self.conversationsList(
                    limit: Self.string(query, "limit").flatMap { Int($0) } ?? 20))
            case ("GET", "/diag/pages"):
                return try Self.json([
                    "pages": InternalPageKind.all.map { page -> [String: Any] in
                        ["page": page.rawValue,
                         "title": page.title,
                         "url": "desire://\(page.rawValue)",
                         "inTab": page.isRenderedInTab]
                    },
                    "count": InternalPageKind.all.count,
                ])
            case ("GET", "/windows"):
                return try Self.json(Self.windowsList())
            case ("GET", "/conversations/search"):
                let convQuery = Self.string(query, "q") ?? ""
                let convLimit = Int(Self.string(query, "limit") ?? "") ?? 5
                if Self.string(query, "mode") == "semantic" {
                    return try Self.json(await Self.searchConversationsSemantic(
                        query: convQuery, limit: convLimit))
                }
                return try Self.json(Self.searchConversations(query: convQuery, limit: convLimit))
            case ("POST", "/bookmarks/add"):
                return try Self.json(Self.addBookmark(
                    title: Self.string(body, "title") ?? "",
                    url: Self.string(body, "url") ?? ""
                ))
            case ("POST", "/bookmarks/remove"):
                if let id = UUID(uuidString: Self.string(body, "id") ?? "") {
                    return try Self.json(Self.removeBookmark(id: id))
                }
                return try Self.json(Self.removeBookmark(url: Self.string(body, "url") ?? ""))
            case ("POST", "/bookmarks/update"):
                guard let id = UUID(uuidString: Self.string(body, "id") ?? "") else {
                    return try Self.json(["error": "missing/invalid id"])
                }
                return try Self.json(Self.updateBookmark(
                    id: id,
                    title: Self.string(body, "title"),
                    url: Self.string(body, "url"),
                    tags: body["tags"] as? [String]))
            case ("POST", "/bookmarks/import"):
                return try Self.json(Self.importBookmarksBridge(
                    html: Self.string(body, "html"),
                    path: Self.string(body, "path"),
                    strategy: Self.string(body, "strategy") ?? "skipDuplicates",
                    dryRun: body["dryRun"] as? Bool ?? false))
            case ("GET", "/bookmarks/duplicates"):
                return try Self.json(Self.bookmarkDuplicates(
                    crossFolder: (Self.string(query, "crossFolder") ?? "") == "1"))
            case ("POST", "/bookmarks/dedupe"):
                return try Self.json(Self.applyBookmarkDedupe(
                    apply: body["apply"] as? Bool ?? true,
                    crossFolder: body["crossFolder"] as? Bool ?? false))
            case ("POST", "/bookmarks/dedupe/undo"):
                return try Self.json(Self.undoBookmarkDedupe())
            case ("GET", "/bookmarks/health"):
                let checker = BookmarkLinkChecker.shared
                return try Self.json([
                    "running": checker.isRunning,
                    "total": checker.total,
                    "checked": checker.checked,
                    "dead": checker.dead.map { ["title": $0.title, "url": $0.url, "reason": $0.reason] },
                    "redirected": checker.redirected.map { ["title": $0.title, "url": $0.url, "to": $0.destination] },
                    "lastReportAt": checker.lastReportAt?.timeIntervalSince1970 ?? 0,
                ])
            case ("POST", "/bookmarks/health/cleanup"):
                return try Self.json(Self.bookmarkHealthCleanup(urls: body["urls"] as? [String] ?? []))
            case ("POST", "/bookmarks/health/check"):
                guard let hlSession = Self.resolveSession(Self.string(body, "window")) else {
                    return try Self.json(["error": "no live agent session"])
                }
                guard let hlApp = AppState.live else {
                    return try Self.json(["error": "app state not ready"])
                }
                let hlQueued = BookmarkLinkChecker.shared.start(
                    store: hlApp.bookmarkStore,
                    urls: (body["urls"] as? [String]) ?? [],
                    limit: min(500, max(1, (body["limit"] as? Int) ?? 100)),
                    session: hlSession)
                return try Self.json(["ok": true, "queued": hlQueued,
                                      "running": BookmarkLinkChecker.shared.isRunning])
            case ("POST", "/tabs/pin"):
                return try Self.json(Self.setPin(index: Self.index(body), pinned: body["pinned"] as? Bool))
            case ("POST", "/tabs/suspend"):
                return try Self.json(Self.tabsSuspend(body: body))
            case ("GET", "/frames"):
                return try Self.json(Self.framesState())
            case ("GET", "/tabs/resources"):
                return try Self.json(Self.tabResources())
            case ("GET", "/tabs/links"):
                return try Self.json(Self.tabLinks(format: query["format"]))
            case ("POST", "/windows/focus"):
                return try Self.json(Self.windowsFocus(body))
            case ("POST", "/windows/move-tab"):
                return try Self.json(Self.windowsMoveTab(body))
            case ("POST", "/windows/organize"):
                return try Self.json(await Self.windowsOrganize(body))
            case ("POST", "/tabs/resources/action"):
                return try Self.json(Self.tabResourceAction(body: body))
            case ("GET", "/reading-list"):
                return try Self.json(Self.readingList())
            case ("POST", "/reading-list/progress"):
                return try Self.json(Self.setReadingProgress(
                    url: Self.string(body, "url") ?? "",
                    ratio: body["ratio"] as? Double ?? 0))
            case ("POST", "/reading-list/tags"):
                guard let raw = body["tags"] else {
                    return try Self.json(["error": "tags required (array or comma-separated string)"])
                }
                let tags: [String]
                if let list = raw as? [String] {
                    tags = list
                } else if let text = raw as? String {
                    tags = ReadingListTags.parse(text)
                } else {
                    tags = []
                }
                return try Self.json(Self.setReadingTags(
                    url: Self.string(body, "url") ?? "", tags: tags))
            case ("POST", "/open-url"):
                guard let raw = Self.string(body, "url"), !raw.isEmpty else {
                    return try Self.json(["error": "url required"])
                }
                // 事件触发（v0.9.19 ④-1）：desire://task/<name> 不进标签页。
                if let url = URL(string: raw),
                   let taskName = EventTriggerCore.parseDeeplink(url) {
                    let fired = TaskTriggerCenter.shared.handleDeeplink(taskName)
                    return try Self.json(["ok": true, "triggered": fired,
                                          "task": taskName])
                }
                guard let destination = InternalPages.parse(raw) else {
                    return try Self.json(["error": "only desire:// internal URLs are supported here"])
                }
                guard let manager = TabSessionCoordinator.shared.activeTabManager else {
                    return try Self.json(["error": "no window"])
                }
                if destination.page.isRenderedInTab {
                    let existing = Set(manager.tabs.map(\.id))
                    manager.addTab(makeActive: true)
                    guard let created = manager.tabs.first(where: { !existing.contains($0.id) }) else {
                        return try Self.json(["error": "could not create a tab"])
                    }
                    InternalPages.open(destination, in: created)
                } else {
                    InternalPages.open(destination, in: manager.selectedTab)
                }
                return try Self.json(["ok": true, "url": destination.urlString,
                                      "page": destination.page.rawValue,
                                      "param": destination.param ?? ""])
            case ("POST", "/open-file"):
                guard let filePath = Self.string(body, "path"), !filePath.isEmpty else {
                    return try Self.json(["error": "path required"])
                }
                let fileURL = URL(fileURLWithPath: filePath)
                guard FileManager.default.fileExists(atPath: fileURL.path) else {
                    return try Self.json(["error": "file not found"])
                }
                guard let manager = TabSessionCoordinator.shared.activeTabManager else {
                    return try Self.json(["error": "no window"])
                }
                let existing = Set(manager.tabs.map(\.id))
                manager.addTab(makeActive: true)
                guard let created = manager.tabs.first(where: { !existing.contains($0.id) }) else {
                    return try Self.json(["error": "could not create a tab"])
                }
                RecentLocalFiles.record(url: fileURL)
                let routed = BrowsingActions.routeLocalFile(fileURL, to: created)
                if !routed {
                    created.urlString = fileURL.absoluteString
                    created.browser.webView.load(URLRequest(url: fileURL))
                }
                return try Self.json(["ok": true, "routed": routed,
                                      "extension": fileURL.pathExtension.lowercased()])
            case ("POST", "/json/format"):
                return try Self.json(Self.jsonFormat(body))
            case ("POST", "/json/validate"):
                return try Self.json(Self.jsonValidate(body))
            case ("POST", "/documents/pdf/compare"):
                return try Self.json(await Self.pdfCompareEndpoint(body))
            case ("POST", "/documents/pptx/comments"):
                return try Self.json(Self.pptxCommentsEndpoint(body))
            case ("POST", "/documents/pptx/crop-image"):
                return try Self.json(Self.pptxCropEndpoint(body))
            case ("POST", "/documents/presentation"):
                return try Self.json(Self.readPresentationEndpoint(body))
            case ("POST", "/documents/presentation/export"):
                return try Self.json(Self.exportPresentationEndpoint(body))
            case ("GET", "/documents/xlsx/conditional"):
                return try Self.json(Self.xlsxConditional(query))
            case ("POST", "/documents/email/attachments"):
                return try Self.json(await Self.saveEmailAttachmentsEndpoint(body))
            case ("POST", "/documents/xlsx/conditional"):
                return try Self.json(Self.xlsxConditionalWrite(body))
            case ("POST", "/documents/presentation/export-pdf"):
                return try Self.json(await Self.presentationExportRendered(body))
            case ("POST", "/documents/presentation/reexport"):
                return try Self.json(Self.presentationReexport(body))
            case ("POST", "/documents/presentation/image-slide"):
                return try Self.json(Self.presentationInsertImage(body))
            case ("POST", "/documents/presentation/structure"):
                return try Self.json(Self.presentationStructure(body))
            case ("POST", "/documents/presentation/replace-image"):
                return try Self.json(Self.presentationReplaceImage(body))
            case ("POST", "/documents/docx/images"):
                guard let path = Self.string(body, "path"), !path.isEmpty else {
                    return try Self.json(["ok": false, "error": "path required"])
                }
                return try Self.json(Self.docxImages(path: path))
            case ("POST", "/documents/docx/html"):
                guard let path = Self.string(body, "path"), !path.isEmpty else {
                    return try Self.json(["ok": false, "error": "path required"])
                }
                return try Self.json(Self.docxPreviewHTML(path: path))
            case ("POST", "/documents/docx/replace-image"):
                return try Self.json(Self.docxReplaceImage(body: body))
            case ("GET", "/documents/presentation/theme"):
                var themeQuery = body
                if let path = Self.string(query, "path") { themeQuery["path"] = path }
                return try Self.json(Self.presentationTheme(themeQuery))
            case ("GET", "/documents/docx/parts"):
                var docxQuery = body
                if let path = Self.string(query, "path") { docxQuery["path"] = path }
                return try Self.json(Self.docxParts(docxQuery))
            case ("POST", "/documents/docx/edit"):
                return try Self.json(Self.docxEdit(body))
            case ("POST", "/documents/docx/paragraph-ops"):
                return try Self.json(Self.docxParagraphOps(body))
            case ("GET", "/documents/docx/revisions"):
                var revQuery = body
                if let path = Self.string(query, "path") { revQuery["path"] = path }
                return try Self.json(Self.docxRevisions(revQuery))
            case ("POST", "/documents/docx/revisions"):
                return try Self.json(Self.docxEditRevisions(body))
            case ("POST", "/documents/docx/format"):
                return try Self.json(Self.docxFormatRuns(body))
            case ("POST", "/documents/docx/comment"):
                return try Self.json(Self.docxAddComment(body))
            case ("POST", "/documents/docx/comment/delete"):
                return try Self.json(Self.docxDeleteComment(body))
            case ("POST", "/documents/docx/comment/reply"):
                return try Self.json(Self.docxReplyComment(body))
            case ("POST", "/documents/docx/table/edit"):
                return try Self.json(Self.docxTableEdit(body))
            case ("GET", "/presentation/tables"):
                var tableQuery = body
                if let path = Self.string(query, "path") { tableQuery["path"] = path }
                return try Self.json(Self.presentationTables(tableQuery))
            case ("POST", "/presentation/tables/edit"):
                return try Self.json(Self.presentationTableEdit(body))
            case ("GET", "/pdf/form"):
                return try Self.json(Self.pdfFormState())
            case ("POST", "/pdf/form"):
                return try Self.json(Self.pdfFormSet(body))
            case ("POST", "/pdf/form/bulk"):
                return try Self.json(Self.pdfFormBulk(body))
            case ("POST", "/pdf/form/flatten"):
                return try Self.json(Self.pdfFormFlatten(body))
            case ("POST", "/pdf/form/create"):
                return try Self.json(Self.pdfFormCreate(body))
            case ("GET", "/pdf/annotations"):
                return try Self.json(Self.pdfAnnotationList())
            case ("POST", "/pdf/annotations"):
                return try Self.json(Self.pdfAnnotationEdit(body))
            case ("POST", "/pdf/flatten"):
                return try Self.json(Self.pdfFlatten(body))
            case ("POST", "/pdf/compress"):
                return try Self.json(Self.compressPDF(body))
            case ("POST", "/pdf/redact"):
                return try Self.json(await Self.pdfRedact(body))
            case ("POST", "/pdf/watermark"):
                return try Self.json(Self.pdfWatermark(body))
            case ("POST", "/pdf/encrypt"):
                return try Self.json(Self.pdfEncrypt(body))
            case ("POST", "/pdf/ocr-searchable"):
                return try Self.json(Self.pdfOCRSearchable(body))
            case ("POST", "/markdown/find"):
                return try Self.json(Self.markdownFind(body))
            case ("POST", "/markdown/replace"):
                return try Self.json(Self.markdownReplace(body))
            case ("POST", "/markdown/stats"):
                return try Self.json(Self.markdownStats(body))
            case ("POST", "/markdown/save"):
                return try Self.json(Self.markdownSaveEndpoint(body))
            case ("POST", "/markdown/outline"):
                let markdown = Self.string(body, "markdown") ?? Self.string(body, "text") ?? ""
                let headings = MarkdownOutlineCore.outline(markdown)
                return try Self.json([
                    "ok": true,
                    "count": headings.count,
                    "headings": headings.map {
                        ["level": $0.level, "title": $0.title,
                         "line": $0.line, "anchor": $0.anchor]
                    },
                ])
            case ("GET", "/workspaces"):
                return try Self.json(Self.workspacesList())
            case ("POST", "/inbox/dismiss"):
                return try Self.json(Self.inboxDismiss(body: body))
            case ("POST", "/inbox/batch"):
                return try Self.json(Self.inboxBatch(body: body))
            case ("POST", "/inbox/restore"):
                return try Self.json(Self.inboxRestore(ids: body["ids"] as? [String]))
            case ("POST", "/agent/eval-export"):
                return try Self.json(Self.evalExport(path: Self.string(body, "path")))
            case ("GET", "/agent/eval-exports"):
                return try Self.json(Self.evalExportsList())
            case ("POST", "/agent/eval-export/delete"):
                return try Self.json(Self.evalExportDelete(path: Self.string(body, "path") ?? ""))
            case ("POST", "/agent/eval-fixture/register"):
                return try Self.json(Self.evalFixtureRegister(path: Self.string(body, "path")))
            case ("GET", "/agent/eval-fixtures"):
                return try Self.json(Self.evalFixturesList())
            case ("POST", "/agent/eval-fixture/delete"):
                return try Self.json(Self.evalFixtureDelete(path: Self.string(body, "path") ?? ""))
            case ("GET", "/crew"):
                return try Self.json(Self.crewState())
            case ("POST", "/crew"):
                return try Self.json(Self.crewAction(Self.string(body, "action") ?? "clear"))
            case ("GET", "/crew/history"):
                return try Self.json(Self.crewHistory())
            case ("POST", "/crew/resume"):
                return try Self.json(Self.crewResume(body))
            case ("GET", "/inbox"):
                return try Self.json(Self.agentInbox())
            case ("GET", "/speech"):
                return try Self.json(Self.speechState())
            case ("POST", "/speech/stop"):
                ReaderSpeechService.shared.stop()
                return try Self.json(Self.speechState())
            case ("GET", "/agent/budget"):
                return try Self.json(Self.agentBudget(window: Self.string(query, "window")))
            case ("POST", "/agent/budget"):
                guard let tokens = body["tokens"] as? Int else {
                    return try Self.json(["error": "tokens required (int; 0 = off)"])
                }
                guard let session = Self.resolveSession(Self.string(body, "window")) else {
                    return try Self.json(["error": "no live agent session"])
                }
                session.setTokenBudget(tokens)
                return try Self.json(session.budgetSnapshot())
            case ("GET", "/agent/cost-budget"):
                return try Self.json(CostBudgetMonitor.snapshot())
            case ("POST", "/agent/cost-budget"):
                let daily = (body["daily"] as? NSNumber)?.doubleValue
                let monthly = (body["monthly"] as? NSNumber)?.doubleValue
                CostBudgetMonitor.setBudget(daily: daily, monthly: monthly,
                                            enforce: body["enforce"] as? Bool)
                return try Self.json(CostBudgetMonitor.snapshot())
            case ("POST", "/agent/cost-budget/override"):
                CostBudgetMonitor.armOverride()
                return try Self.json(["ok": true, "armed": true])
            case ("POST", "/agent/cost-budget/check"):
                CostBudgetMonitor.checkAfterTurn()
                return try Self.json(CostBudgetMonitor.snapshot())
            case ("GET", "/session-archives"):
                return try Self.json(Self.sessionArchivesList())
            case ("POST", "/session-archives/restore"):
                return try Self.json(Self.sessionArchiveRestore(
                    file: Self.string(body, "file") ?? "",
                    window: Self.string(body, "window")))
            case ("POST", "/session-archives/delete"):
                return try Self.json(Self.sessionArchiveDelete(file: Self.string(body, "file") ?? ""))
            case ("GET", "/tab-groups"):
                return try Self.json(Self.tabGroupsList())
            case ("POST", "/tab-groups/delete"):
                return try Self.json(Self.tabGroupDelete(name: Self.string(body, "name") ?? ""))
            case ("POST", "/workspaces/delete"):
                return try Self.json(Self.workspaceDelete(name: Self.string(body, "name") ?? ""))
            case ("GET", "/system/integrations"):
                // backing：eventkit = 真机的提醒事项 / 日历；file = 封闭实例（--data-dir）的
                // 文件替身——那时上面两项恒为 granted，工具读写的是 <dataDir>/eventkit.json。
                return try Self.json([
                    "reminders": EventKitBridge.access(.reminder).rawValue,
                    "calendar": EventKitBridge.access(.event).rawValue,
                    "backing": EventKitBridge.backingName,
                ])
            case ("POST", "/reading-list/cache"):
                return try await Self.json(Self.readingListCacheAsync(url: Self.string(body, "url") ?? ""))
            case ("POST", "/reading-list/cache-all"):
                return try Self.json(Self.readingListCacheAll())
            case ("GET", "/reading-list/cache-status"):
                return try Self.json(Self.readingListCacheStatus())
            case ("POST", "/settings/reading-list-auto-cache"):
                return try Self.json(Self.setReadingListAutoCache(body["enabled"] as? Bool ?? false))
            case ("POST", "/reading-list/add"):
                return try Self.json(Self.addReadingItem(
                    title: Self.string(body, "title") ?? "",
                    url: Self.string(body, "url") ?? ""
                ))
            case ("POST", "/reading-list/remove"):
                return try Self.json(Self.removeReadingItem(url: Self.string(body, "url") ?? ""))
            case ("POST", "/reading-list/summarize"):
                guard let rlSession = Self.resolveSession(Self.string(body, "window")) else {
                    return try Self.json(["error": "no live agent session"])
                }
                guard let rlApp = AppState.live else {
                    return try Self.json(["error": "app state not ready"])
                }
                let rlURLs = (body["urls"] as? [String]) ?? []
                let rlStarted = ReadingListSummarizer.shared.start(
                    store: rlApp.readingListStore,
                    preference: rlSession.preference,
                    limit: min(20, max(1, (body["limit"] as? Int) ?? 5)),
                    force: (body["force"] as? Bool) ?? false,
                    urls: rlURLs,
                    session: rlSession)
                return try Self.json(["ok": true, "queued": rlStarted,
                                      "running": ReadingListSummarizer.shared.isRunning])
            case ("GET", "/sync/health"):
                guard let sync = AppState.live?.syncStore else {
                    return try Self.json(["error": "sync store not ready"])
                }
                return try Self.json(sync.healthReport())
            case ("POST", "/sync/purge-profile"):
                // v0.9.0 件 2：档案远端清理（dryRun 只统计）。墓碑路径，只动
                // @<profileID> 后缀域；其它档案/全局域不受影响。
                guard let sync = AppState.live?.syncStore else {
                    return try Self.json(["ok": false, "error": "sync store not ready"])
                }
                guard let id = Self.string(body, "profileID").flatMap(UUID.init(uuidString:)) else {
                    return try Self.json(["ok": false, "error": "missing profileID"])
                }
                let dryRun = (body["dryRun"] as? Bool) ?? false
                do {
                    let report = try await sync.purgeRemoteProfileData(profileID: id, dryRun: dryRun)
                    return try Self.json(["ok": true, "dryRun": dryRun,
                                          "total": report.total, "domains": report.domains])
                } catch {
                    return try Self.json(["ok": false, "error": error.localizedDescription])
                }
            case ("GET", "/sync/devices"):
                guard let store = AppState.live?.syncStore else { return try Self.json(["error": "app state not ready"]) }
                await store.refreshDevices()
                return try Self.json(["ok": store.devicesError == nil,
                                      "error": store.devicesError ?? "",
                                      "devices": store.devices.map { device in
                                          ["device_id": device.deviceID, "name": device.name,
                                           "platform": device.platform, "revoked": device.revoked,
                                           "last_seen_at": device.lastSeenAt?.timeIntervalSince1970 ?? 0,
                                           "cursor_seen_at": device.cursorSeenAt?.timeIntervalSince1970 ?? 0] as [String: Any]
                                      }])
            case ("GET", "/sync/conflicts"):
                return try Self.json(Self.syncConflicts())
            case ("POST", "/sync/conflicts/resolve"):
                guard let store = AppState.live?.syncStore,
                      let id = Self.string(body, "id").flatMap(UUID.init(uuidString:)) else {
                    return try Self.json(["error": "missing/invalid id"])
                }
                let ok = store.resolveConflict(noteID: id,
                                               useLocal: body["useLocal"] as? Bool ?? false)
                return try Self.json(ok ? ["ok": true] : ["error": "cannot resolve this conflict locally"])
            case ("POST", "/sync/conflicts/clear"):
                AppState.live?.syncStore.clearConflictNotes()
                return try Self.json(Self.syncConflicts())
            case ("GET", "/sync/conflicts/audit"):
                return try Self.json(Self.syncConflictAudit())
            case ("POST", "/sync/conflicts/audit/clear"):
                AppState.live?.syncStore.clearConflictAudit()
                return try Self.json(Self.syncConflictAudit())
            case ("GET", "/sync/status"):
                return try Self.json(Self.syncStatus())
            case ("POST", "/sync/now"):
                return try Self.json(await Self.syncNowBridge())
            case ("POST", "/sync/cursors/reset"):
                AppState.live?.syncStore.resetCursorsForTesting()
                return try Self.json(["ok": true])
            case ("POST", "/sync/dirty/mark-all"):
                AppState.live?.syncStore.markAllDirtyForTesting()
                return try Self.json(["ok": true])
            case ("POST", "/sync/login"):
                return try Self.json(await Self.syncAuth(body, register: false))
            case ("POST", "/sync/register"):
                return try Self.json(await Self.syncAuth(body, register: true))
            case ("POST", "/sync/logout"):
                return try Self.json(Self.syncLogout())
            case ("POST", "/sync/server"):
                return try Self.json(Self.syncSetServer(Self.string(body, "baseURL") ?? ""))
            case ("POST", "/remote/toggle"):
                return try Self.json(Self.remoteToggle(body["enabled"] as? Bool ?? false))
            case ("POST", "/remote/pair"):
                return try Self.json(Self.remotePairStart())
            case ("GET", "/remote/sessions-frame"):
                return try Self.json(Self.remoteSessionsFrame())
            case ("POST", "/remote/mark-seen"):
                AppState.live?.remoteControlStore.markRemoteSeen(Self.string(body, "conversationId"))
                return try Self.json(["ok": true])
            case ("POST", "/remote/dispatch"):
                guard let store = AppState.live?.remoteControlStore else {
                    return try Self.json(["error": "app state not ready"])
                }
                let raw = Self.string(body, "json") ?? ""
                guard !raw.isEmpty else {
                    return try Self.json(["error": "missing json"])
                }
                return try Self.json(["ok": true,
                                      "frames": await store.debugDispatch(innerJSON: raw)])
            case ("GET", "/history/archive-search"):
                // 归档历史检索（v0.7.25）：服务端存密文——客户端全量拉取+本地解密。
                return try Self.json(await Self.historyArchiveSearch(
                    query: Self.string(query, "q") ?? "",
                    limit: Int(Self.string(query, "limit") ?? "") ?? 50))
            case ("POST", "/agent/daily-brief"):
                // 每日简报（v0.7.25）：确定性派生（今日会话/用量/收件箱/记忆）→
                // 会话备注 + routine 通知（可选上板）。
                return try Self.json(Self.dailyBriefRun(
                    toBoard: body["toBoard"] as? Bool))
            case ("POST", "/selection/assist"):
                // 划词就地卡（v0.7.25 旗舰）：旁路流式一次（不产生会话消息）。
                return try Self.json(await Self.selectionAssist(
                    text: Self.string(body, "text") ?? "",
                    mode: Self.string(body, "mode") ?? "auto"))
            case ("POST", "/selection/rewrite"):
                return try Self.json(await Self.selectionRewrite(body,
                    index: Self.index(body)))
            case ("POST", "/selection/undo"):
                return try Self.json(await Self.selectionUndo(index: Self.index(body)))
            case ("GET", "/board/gallery"):
                return try Self.json(await Self.boardGalleryList(base: Self.string(query, "baseURL")))
            case ("POST", "/board/gallery/import"):
                return try Self.json(await Self.boardGalleryImport(
                    id: Self.string(body, "id") ?? "",
                    mode: Self.string(body, "mode") ?? "auto",
                    base: Self.string(body, "baseURL"),
                    conversationId: Self.string(body, "conversationId")))
            case ("POST", "/share-card"):
                // 网页分享卡（v0.7.24）：活跃标签 → 首屏图 + 标题/域名 +
                //（可选）旁路模型摘要 → PNG 存下载目录。
                return try Self.json(await Self.pageShareCard(
                    index: Self.index(body),
                    summarize: body["summarize"] as? Bool ?? true))
            case ("GET", "/remote/board-payload"):
                return try Self.json(Self.remoteBoardPayload(
                    conversationId: Self.string(query, "conversationId")))
            case ("GET", "/remote/status"):
                return try Self.json(Self.remoteStatus())
            case ("GET", "/remote/blobs"):
                guard let store = AppState.live?.remoteControlStore else {
                    return try Self.json(["error": "app state not ready"])
                }
                return try Self.json(store.blobStatusForBridge)
            case ("POST", "/remote/blobs/poll"):
                AppState.live?.remoteControlStore.pollPendingBlobsNow()
                return try Self.json(["ok": true])
            case ("POST", "/remote/send-inner"):
                guard let json = Self.string(body, "json"), !json.isEmpty else {
                    return try Self.json(["error": "missing json"])
                }
                AppState.live?.remoteControlStore.sendInnerRaw(json)
                return try Self.json(["ok": true])
            case ("POST", "/artifacts/register"):
                guard let path = Self.string(body, "path"), !path.isEmpty else {
                    return try Self.json(["error": "missing path"])
                }
                JobStore.shared.registerArtifactJob(
                    title: Self.string(body, "title") ?? (path as NSString).lastPathComponent,
                    kind: JobRecord.Kind(rawValue: Self.string(body, "kind") ?? "") ?? .other,
                    artifactURL: path, conversationID: nil)
                return try Self.json(["ok": true])
            case ("POST", "/sync/setting"):
                return try Self.json(Self.syncSetSetting(body))
            case ("POST", "/sync/domain"):
                return try Self.json(Self.syncSetDomain(body))
            case ("GET", "/search-history"):
                return try Self.json(Self.searchHistory(count: Int(query["count"] ?? "10") ?? 10))
            case ("POST", "/search-history/add"):
                return try Self.json(Self.addSearchHistory(
                    query: Self.string(body, "query") ?? "",
                    engine: Self.string(body, "engine") ?? "google"
                ))
            case ("POST", "/search-history/clear"):
                return try Self.json(Self.clearSearchHistory())
            case ("GET", "/tabgroups"):
                return try Self.json(Self.tabGroups())
            case ("POST", "/tabgroups/create"):
                return try Self.json(Self.createTabGroup(
                    name: Self.string(body, "name") ?? "",
                    tabIndex: Self.index(body)
                ))
            case ("POST", "/tabgroups/color"):
                return try Self.json(Self.setTabGroupColor(
                    name: Self.string(body, "name") ?? "",
                    colorIndex: (body["colorIndex"] as? Int) ?? 0))
            case ("POST", "/tabgroups/add"):
                return try Self.json(Self.addTabToGroup(
                    name: Self.string(body, "name") ?? "",
                    index: Self.index(body)))
            case ("POST", "/tabgroups/collapse"):
                return try Self.json(Self.collapseTabGroup(
                    name: Self.string(body, "name") ?? "",
                    collapsed: body["collapsed"] as? Bool ?? true
                ))
            case ("POST", "/tabgroups/delete"):
                return try Self.json(Self.deleteTabGroup(name: Self.string(body, "name") ?? ""))
            case ("POST", "/tabgroups/organize"):
                return try Self.json(Self.organizeTabGroups())
            case ("POST", "/tabgroups/undo"):
                return try Self.json(Self.undoTabGroups())
            case ("GET", "/elements"):
                return try Self.json(Self.elementRules())
            case ("POST", "/elements/add"):
                return try Self.json(Self.addElementRule(
                    selector: Self.string(body, "selector") ?? "",
                    pattern: Self.string(body, "pattern") ?? ""
                ))
            case ("POST", "/elements/remove"):
                return try Self.json(Self.removeElementRule(
                    pattern: Self.string(body, "pattern") ?? "",
                    selector: Self.string(body, "selector") ?? ""
                ))
            case ("GET", "/annotations"):
                let tm2 = try tabManager
                guard let tab2 = tm2?.selectedTab,
                      let url = tab2.browser.webView.url?.absoluteString else {
                    return try Self.json(["highlights": [] as [[String: Any]]])
                }
                let highlights: [[String: Any]] = AnnotationStore.shared.highlights(for: url).map { h in
                    var row: [String: Any] = [
                        "id": h.id.uuidString, "text": h.text,
                        "color": AnnotationStore.palette[min(h.colorIndex, AnnotationStore.palette.count - 1)],
                        "colorIndex": h.colorIndex,
                    ]
                    if let prefix = h.prefix { row["prefix"] = prefix }
                    if let suffix = h.suffix { row["suffix"] = suffix }
                    if let note = h.note { row["note"] = note }
                    return row
                }
                return try Self.json(["url": url, "highlights": highlights])
            case ("POST", "/annotations"):
                let tm3 = try tabManager
                guard let tab3 = tm3?.selectedTab,
                      let url = tab3.browser.webView.url?.absoluteString,
                      url.hasPrefix("http") || url.hasPrefix("file") else {
                    return try Self.json(["ok": false, "error": "no page to highlight"])
                }
                let text = Self.string(body, "text") ?? Self.string(body, "quote") ?? ""
                guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    return try Self.json(["ok": false, "error": "text required"])
                }
                let colorIndex = (body["colorIndex"] as? NSNumber)?.intValue ?? 0
                let note = Self.string(body, "note")
                let prefix = Self.string(body, "prefix")
                let suffix = Self.string(body, "suffix")
                let highlight = AnnotationStore.shared.add(
                    url: url, text: text, colorIndex: colorIndex,
                    prefix: prefix, suffix: suffix, note: note,
                    title: tab3.browser.pageTitle)
                var payload: [String: Any] = [
                    "id": highlight.id.uuidString, "quote": text,
                    "colorIndex": highlight.colorIndex,
                    "prefix": prefix ?? "", "suffix": suffix ?? "",
                ]
                if let note { payload["note"] = note }
                if let data = try? JSONSerialization.data(withJSONObject: payload),
                   let json = String(data: data, encoding: .utf8) {
                    tab3.browser.webView.evaluateJavaScript(
                        "__desireAddHighlightFromQuote(\(JSString.literal(json)))",
                        in: nil, in: WebView.agentToolWorld, completionHandler: nil)
                }
                return try Self.json(["ok": true, "id": highlight.id.uuidString,
                                      "color": AnnotationStore.palette[min(highlight.colorIndex,
                                                                           AnnotationStore.palette.count - 1)]])
            case ("POST", "/annotations/remove"):
                guard let idString = Self.string(body, "id"),
                      let id = UUID(uuidString: idString) else {
                    return try Self.json(["ok": false, "error": "id required"])
                }
                let tm4 = try tabManager
                let url = Self.string(body, "url")
                    ?? tm4?.selectedTab?.browser.webView.url?.absoluteString
                guard let url else {
                    return try Self.json(["ok": false, "error": "no page"])
                }
                AnnotationStore.shared.remove(id: id, url: url)
                tm4?.selectedTab?.browser.webView.evaluateJavaScript(
                    "__desireRemoveHighlight(\(JSString.literal(idString)))",
                    in: nil, in: WebView.agentToolWorld, completionHandler: nil)
                return try Self.json(["ok": true, "id": idString])
            case ("GET", "/shortcuts"):
                return try Self.json(Self.shortcuts())
            case ("POST", "/shortcuts/update"):
                return try Self.json(Self.updateShortcut(
                    id: Self.string(body, "id") ?? "",
                    key: Self.string(body, "key") ?? "",
                    modifierFlags: body["modifierFlags"] as? UInt ?? NSEvent.ModifierFlags.command.rawValue
                ))            case ("POST", "/beforeunload/resolve"):
                return try Self.json(Self.resolveBeforeUnload(
                    index: Self.index(body),
                    leave: body["leave"] as? Bool ?? true
                ))
            case ("POST", "/approvals/resolve"):
                return try Self.json(Self.resolvePendingApproval(
                    Self.string(body, "decision") ?? "",
                    window: Self.string(body, "window"),
                    siteGrant: body["siteGrant"] as? Bool ?? false,
                    batch: body["batch"] as? Bool ?? false
                ))
            case ("POST", "/agent/revision/undo"):
                guard let session = Self.resolveSession(Self.string(body, "window")),
                      let id = UUID(uuidString: Self.string(body, "message") ?? "") else {
                    return try Self.json(["error": "no session or invalid message id"])
                }
                return try Self.json(["ok": session.undoRevision(for: id)])
            case ("POST", "/forms/preview"):
                return try await Self.json(Self.formsPreview(
                    index: Self.index(body),
                    suggestions: Self.formSuggestions(body["fields"] as? [[String: Any]] ?? [])))
            case ("GET", "/forms/draft"):
                return try Self.json(Self.formsDraft())
            case ("POST", "/forms/apply"):
                return try await Self.json(Self.formsApply(body))
            case ("POST", "/forms/undo"):
                return try await Self.json(Self.formsUndo(body))
            case ("POST", "/devtools/eval"):
                return try await Self.json(Self.devToolsEval(js: Self.string(body, "js") ?? "", index: Self.index(body)))
            case ("POST", "/devtools/inspect"):
                return try await Self.json(Self.devToolsInspect(selector: Self.string(body, "selector") ?? "", index: Self.index(body)))
            case ("GET", "/devtools"):
                return try Self.json(Self.devToolsState())
            case ("GET", "/devtools/har"):
                // HAR 1.2 导出（0.7.5）：作用域与面板同源（TabScope）。
                // ?scope=all|current|tab=<uuid>，缺省 = 当前面板作用域。
                let store = AppState.live?.devToolsStore
                let scopeParam = query["scope"]
                let requests: [NetworkRequest]
                switch scopeParam {
                case "all":
                    requests = store?.networkRequests ?? []
                case "current":
                    requests = store?.scopedNetworkRequests ?? []
                case .some(let v) where v.hasPrefix("tab="):
                    guard let id = UUID(uuidString: String(v.dropFirst(4))) else {
                        return try Self.json(["error": "bad tab uuid"])
                    }
                    requests = (store?.networkRequests ?? []).filter { $0.tabID == id }
                default:
                    requests = store?.scopedNetworkRequests ?? []
                }
                guard let json = HARExport.jsonString(from: requests) else {
                    return try Self.json(["error": "har serialization failed"])
                }
                return json
            case ("POST", "/devtools/edit"):
                return try await Self.json(Self.devToolsEdit(
                    selector: Self.string(body, "selector") ?? "",
                    style: body["style"] as? [String: String] ?? [:],
                    attributes: body["attributes"] as? [String: String] ?? [:],
                    index: Self.index(body)
                ))
            case ("GET", "/ai/profiles"):
                return try Self.json(Self.aiProfiles())
            case ("POST", "/ai/profiles"):
                return try Self.json(Self.aiProfileUpsert(
                    id: Self.string(body, "id"),
                    name: Self.string(body, "name") ?? "",
                    endpoint: Self.string(body, "endpoint") ?? "",
                    model: Self.string(body, "model") ?? "",
                    models: (body["models"] as? [String]) ?? [],
                    headers: (body["headers"] as? [String: String]) ?? [:],
                    key: Self.string(body, "key"),
                    apiFormat: Self.string(body, "apiFormat")
                ))
            case ("POST", "/ai/models/fetch"):
                return try await Self.json(Self.aiFetchModels(id: Self.string(body, "id")))
            case ("POST", "/ai/model"):
                return try Self.json(Self.aiSetModel(Self.string(body, "model") ?? ""))
            case ("POST", "/ai/profiles/activate"):
                return try Self.json(Self.aiProfileActivate(id: Self.string(body, "id") ?? ""))
            case ("GET", "/agent/cost-breakdown"):
                // 本对话成本明细（v0.7.26）：模型×类型拆组 + 合计（AgentUsage 口径）。
                guard let session = Self.resolveSession(Self.string(query, "window")) else {
                    return try Self.json(["error": "no live agent session"])
                }
                let price = AppState.live?.aiPreference.usagePrice(for:) ?? { _ in nil }
                let result = CostBreakdown.derive(session.messages, price: price)
                return try Self.json([
                    "groups": result.groups.map { group -> [String: Any] in
                        ["category": group.category,
                         "kind": group.kind ?? "",
                         "model": group.model ?? "",
                         "promptTokens": group.promptTokens,
                         "completionTokens": group.completionTokens,
                         "usd": group.usd.map { $0 as Any } ?? NSNull()]
                    },
                    "totalTokens": result.usage.totalTokens,
                    "usd": result.usage.usd.map { $0 as Any } ?? NSNull(),
                    "hasUnpriced": result.usage.hasUnpriced,
                ])
            case ("GET", "/ai/routing"):
                guard let pref = AppState.live?.aiPreference else { return try Self.json(["error": "preference not ready"]) }
                return try Self.json([
                    "enabled": pref.costAwareRouting,
                    "aggressive": pref.aggressiveLocalRouting,
                    "providerKind": pref.providerKind.rawValue,
                    "lockedToCloud": pref.routingLockedToCloud,
                    "lastProviderUsed": AgentScheduler.shared.deliveryTarget?.lastProviderUsed ?? NSNull(),
                ])
            case ("POST", "/ai/routing"):
                guard let pref = AppState.live?.aiPreference else { return try Self.json(["error": "preference not ready"]) }
                if let enabled = body["enabled"] as? Bool { pref.costAwareRouting = enabled }
                if let aggressive = body["aggressive"] as? Bool { pref.aggressiveLocalRouting = aggressive }
                return try Self.json(["ok": true,
                                      "enabled": pref.costAwareRouting,
                                      "aggressive": pref.aggressiveLocalRouting])
            case ("GET", "/ai/bypass-profile"):
                guard let pref = AppState.live?.aiPreference else { return try Self.json(["error": "preference not ready"]) }
                var payload: [String: Any] = ["profileId": NSNull()]
                if let id = pref.bypassProfileID { payload["profileId"] = id.uuidString }
                return try Self.json(payload)
            case ("POST", "/ai/bypass-profile"):
                // 旁路调用（标题/记忆整理）走哪个档案；不带 id = 清除（跟随对话模型）。
                guard let pref = AppState.live?.aiPreference else { return try Self.json(["error": "preference not ready"]) }
                if let raw = Self.string(body, "id") {
                    guard let id = UUID(uuidString: raw), pref.profiles.contains(where: { $0.id == id }) else {
                        return try Self.json(["error": "unknown profile id"])
                    }
                    pref.bypassProfileID = id
                    return try Self.json(["ok": true, "profileId": raw])
                }
                pref.bypassProfileID = nil
                return try Self.json(["ok": true, "profileId": NSNull()])
            case ("GET", "/ai/scoped-tools"):
                guard let pref = AppState.live?.aiPreference else { return try Self.json(["error": "preference not ready"]) }
                return try Self.json(["enabled": pref.scopedTools])
            case ("POST", "/ai/scoped-tools"):
                guard let pref = AppState.live?.aiPreference else { return try Self.json(["error": "preference not ready"]) }
                if let enabled = body["enabled"] as? Bool { pref.scopedTools = enabled }
                return try Self.json(["ok": true, "enabled": pref.scopedTools])
            case ("GET", "/ai/fallback-profile"):
                guard let pref = AppState.live?.aiPreference else { return try Self.json(["error": "preference not ready"]) }
                var payload: [String: Any] = ["profileId": NSNull()]
                if let id = pref.fallbackProfileID { payload["profileId"] = id.uuidString }
                return try Self.json(payload)
            case ("POST", "/ai/fallback-profile"):
                // 备用档案（瞬态错误重试仍失败时的 failover 服务）；不带 id = 清除。
                guard let pref = AppState.live?.aiPreference else { return try Self.json(["error": "preference not ready"]) }
                if let raw = Self.string(body, "id") {
                    guard let id = UUID(uuidString: raw), pref.profiles.contains(where: { $0.id == id }) else {
                        return try Self.json(["error": "unknown profile id"])
                    }
                    pref.fallbackProfileID = id
                    return try Self.json(["ok": true, "profileId": raw])
                }
                pref.fallbackProfileID = nil
                return try Self.json(["ok": true, "profileId": NSNull()])
            case ("POST", "/ai/profiles/delete"):
                return try Self.json(Self.aiProfileDelete(id: Self.string(body, "id") ?? ""))
            case ("POST", "/ai/calibration/prune"):
                // 测试收尾（v0.8.63 批 4）：评估套件用假模型名跑完把校准
                // 条目清掉，别在诊断面板留下 fake-1/muscle-fake 之类的噪音。
                guard let pref = AppState.live?.aiPreference else {
                    return try Self.json(["error": "preference not ready"])
                }
                let models = (body["models"] as? [String]) ?? []
                var removed: [String] = []
                for model in models {
                    let key = TokenCalibration.key(forModel: model)
                    if pref.modelCalibration.removeValue(forKey: key) != nil {
                        removed.append(key)
                    }
                }
                return try Self.json(["ok": true, "removed": removed])
            case ("GET", "/ai/output-rules"):
                return try Self.json(Self.outputRulesList())
            case ("POST", "/ai/output-rules/add"):
                return try Self.json(Self.outputRulesAdd(text: Self.string(body, "text") ?? ""))
            case ("POST", "/ai/output-rules/remove"):
                return try Self.json(Self.outputRulesRemove(text: Self.string(body, "text") ?? ""))
            case ("GET", "/ai/prices"):
                return try Self.json(Self.aiPriceList())
            case ("GET", "/ai/context-budget"):
                guard let pref = AppState.live?.aiPreference else {
                    return try Self.json(["error": "preference not ready"])
                }
                let id = pref.activeProfile?.id
                return try Self.json([
                    "ok": true,
                    "chars": pref.compactionBudget(forProfile: id) ?? NSNull(),
                    "autoChars": pref.calibratedBudgetChars(forModel: pref.model,
                                                            profile: pref.activeProfile),
                    "effectiveChars": AgentScheduler.shared.deliveryTarget?.effectiveContextBudget ?? NSNull(),
                    "triggerPercent": pref.compactionTriggerPercent,
                ])
            case ("POST", "/ai/context-budget"):
                guard let pref = AppState.live?.aiPreference else {
                    return try Self.json(["error": "preference not ready"])
                }
                if body.keys.contains("chars") {
                    let chars = body["chars"] as? Int
                    pref.setCompactionBudget(chars, forProfile: pref.activeProfile?.id)
                    AgentScheduler.shared.deliveryTarget?.setCompactionBudget(chars)
                }
                if let trigger = body["triggerPercent"] as? Double {
                    pref.compactionTriggerPercent = min(max(trigger, 0.6), 0.95)
                }
                return try Self.json([
                    "ok": true,
                    "chars": pref.compactionBudget(forProfile: pref.activeProfile?.id) ?? NSNull(),
                    "triggerPercent": pref.compactionTriggerPercent,
                ])
            case ("GET", "/ai/routing/advice"):
                // 建议式路由（v0.8.80 批 3）：只读，不切换模型。
                return try Self.json(Self.routingAdvice(
                    chars: Self.string(query, "chars").flatMap(Int.init),
                    promptTokens: Self.string(query, "promptTokens").flatMap(Int.init),
                    completionTokens: Self.string(query, "completionTokens").flatMap(Int.init)))
            case ("POST", "/ai/prices"):
                return try Self.json(Self.aiPrices(
                    models: body["models"] as? [String: [String: Double]],
                    remove: body["remove"] as? [String]
                ))
            case ("GET", "/devtools/console/ref"):
                return try await Self.json(Self.devToolsConsoleRef(
                    ref: query["ref"] ?? "",
                    index: Self.index(query)
                ))
            case ("GET", "/devtools/tree"):
                return try await Self.json(Self.devToolsTree(
                    path: query["path"] ?? "",
                    index: Self.index(query)
                ))
            case ("POST", "/devtools/replay"):
                return try await Self.json(Self.devToolsReplay(
                    url: Self.string(body, "url") ?? "",
                    index: Self.index(body)
                ))
            case ("POST", "/devtools/preview"):
                return try await Self.json(Self.devToolsPreview(
                    url: Self.string(body, "url") ?? "",
                    index: Self.index(body)
                ))
            case ("POST", "/devtools/config"):
                // 调试面板的运行期开关（UserDefaults 在已运行的进程里读不到外部
                // 改动，E2E 直接改内存值最可靠）。
                guard let store = AppState.live?.devToolsStore else {
                    return Self.error("app state not ready")
                }
                if let clear = body["clearConsoleOnNavigate"] as? Bool {
                    store.clearConsoleOnNavigate = clear
                }
                if let section = Self.string(body, "applicationSection"),
                   let parsed = DevToolsStore.ApplicationSection(rawValue: section) {
                    store.applicationSection = parsed
                }
                // 标签页作用域：`current` / `all` / 某个标签页的 UUID。
                if let scope = Self.string(body, "tabScope") {
                    if let parsed = DevToolsStore.TabScope(bridgeValue: scope) {
                        store.tabScope = parsed
                    } else {
                        return Self.error("bad tabScope (use current | all | <tab uuid>)")
                    }
                }
                return try Self.json([
                    "clearConsoleOnNavigate": store.clearConsoleOnNavigate,
                    "applicationSection": store.applicationSection.rawValue,
                    "tabScope": store.tabScope.bridgeValue,
                    "devMode": store.isDevModeEnabled,
                    "panel": store.activePanel.rawValue,
                ])
            case ("GET", "/devtools/application"):
                return try await Self.json(Self.devToolsApplication(index: Self.index(query)))
            case ("POST", "/devtools/application/set"):
                return try await Self.json(Self.devToolsSetStorage(
                    kind: Self.string(body, "kind") ?? "",
                    key: Self.string(body, "key") ?? "",
                    value: Self.string(body, "value") ?? "",
                    extID: Self.string(body, "ext"),
                    domain: Self.string(body, "domain"),
                    index: Self.index(body)
                ))
            case ("POST", "/devtools/application/delete"):
                return try await Self.json(Self.devToolsDeleteStorage(
                    kind: Self.string(body, "kind") ?? "",
                    key: Self.string(body, "key"),
                    extID: Self.string(body, "ext"),
                    index: Self.index(body)
                ))
            case ("GET", "/rules"):
                return try Self.json(Self.videoAdRules())
            case ("POST", "/rules/refresh"):
                // 可选 {"trustRemoteJS": true|false} —— 等价于设置里的
                // "信任远程规则脚本"开关（脚本化验证信任门控用）。
                if let trusted = body["trustRemoteJS"] as? Bool {
                    VideoAdRulesStore.shared.setRemoteScriptsTrusted(trusted)
                }
                await VideoAdRulesStore.shared.reloadAll()
                return try Self.json(Self.videoAdRules())
            case ("GET", "/permissions"):
                return try Self.json(Self.permissionRules())
            case ("POST", "/permissions"):
                guard let host = Self.string(body, "host"), !host.isEmpty,
                      let typeRaw = Self.string(body, "type"),
                      let type = PermissionType(rawValue: typeRaw) else {
                    return try Self.json(["error": "host and a valid type are required"])
                }
                let permissionStore = AppState.live?.privacy.permissionStore ?? PermissionStore()
                if let decisionRaw = Self.string(body, "decision") {
                    let decision: PermissionDecision?
                    switch decisionRaw {
                    case "ask": decision = nil
                    case "allow": decision = .allow
                    case "deny": decision = .deny
                    default: return try Self.json(["error": "decision must be allow / deny / ask"])
                    }
                    // camera/microphone 走专用入口：联合权限（cameraAndMicrophone）跟着重算，
                    // 回到"询问"也要重算（此前 ask 直接 remove，联合规则残留 deny——实测）。
                    switch type {
                    case .camera: permissionStore.setCamera(decision, host: host)
                    case .microphone: permissionStore.setMicrophone(decision, host: host)
                    default: permissionStore.set(decision, host: host, type: type)
                    }
                } else {
                    permissionStore.cycle(host: host, type: type)
                }
                return try Self.json(Self.permissionRules())
            case ("POST", "/page/undo-edit"):
                let undoSteps = max(1, min(10, (body["steps"] as? Int) ?? 1))
                return try await Self.json(Self.pageUndoEdit(
                    index: Self.index(body), steps: undoSteps))
            case ("GET", "/page/edits"):
                return try Self.json(Self.pageEditList(index: Self.index(query)))
            case ("GET", "/page/edits/stack"):
                return try await Self.json(Self.pageEditStack(index: Self.index(query)))
            case ("POST", "/page/edits/undo"):
                let undoSteps = max(1, min(10, (body["steps"] as? Int) ?? 1))
                return try await Self.json(Self.pageUndoEdit(
                    index: Self.index(body), steps: undoSteps))
            case ("POST", "/page/edits/redo"):
                let redoSteps = max(1, min(10, (body["steps"] as? Int) ?? 1))
                return try await Self.json(Self.pageEditRedo(
                    index: Self.index(body), steps: redoSteps))
            case ("POST", "/page/edits/clear"):
                return try await Self.json(Self.pageEditClear(index: Self.index(body)))
            case ("GET", "/page/clicks"):
                return try Self.json(Self.pageClickList(index: Self.index(query)))
            case ("POST", "/page/clicks/draft"):
                return try Self.json(await Self.pageClickDraft(
                    index: Self.index(body), name: Self.string(body, "name")))
            case ("POST", "/page/clicks/clear"):
                return try Self.json(Self.pageClickClear(index: Self.index(body)))
            case ("POST", "/page/continue-insecure"):
                // 错误页"继续访问 HTTP 地址"按钮的桥等价（v0.8.80 严格 HTTPS-only 的 E2E）。
                guard let tab = Self.shared.resolveIndex(Self.index(body)),
                      let url = tab.browser.insecureFallbackURL else {
                    return try Self.json(["error": "no insecure fallback pending on this tab"])
                }
                tab.browser.lastError = nil
                tab.browser.webView.load(URLRequest(url: url))
                return try Self.json(["ok": true, "url": url.absoluteString])
            case ("POST", "/privacy/clear-site"):
                guard let host = Self.string(body, "host"), !host.isEmpty else {
                    return try Self.json(["error": "missing host"])
                }
                let removed = await SiteDataManager.removeAll(forHost: host)
                return try Self.json(["ok": true, "host": host, "removed": removed])
            case ("POST", "/privacy/clear"):
                let range = Self.string(body, "range").flatMap(PermissionMatrix.ClearRange.init(rawValue:)) ?? .allTime
                let since = range.since() ?? Date.distantPast
                var types = Set<String>()
                if body["cookies"] as? Bool ?? true { types.insert(WKWebsiteDataTypeCookies) }
                if body["cache"] as? Bool ?? true {
                    types.insert(WKWebsiteDataTypeDiskCache)
                    types.insert(WKWebsiteDataTypeMemoryCache)
                }
                if body["storage"] as? Bool ?? true {
                    types.insert(WKWebsiteDataTypeLocalStorage)
                    types.insert(WKWebsiteDataTypeSessionStorage)
                    types.insert(WKWebsiteDataTypeIndexedDBDatabases)
                    types.insert(WKWebsiteDataTypeWebSQLDatabases)
                }
                if !types.isEmpty {
                    await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                        WKWebsiteDataStore.default().removeData(ofTypes: types, modifiedSince: since) {
                            continuation.resume()
                        }
                    }
                }
                var historyRemoved = 0
                if body["history"] as? Bool ?? true, let history = AppState.live?.historyStore {
                    let before = history.entries.count
                    if let since = range.since() { history.removeAll(after: since) } else { history.clearAll() }
                    historyRemoved = before - history.entries.count
                }
                return try Self.json(["ok": true, "range": range.rawValue,
                                      "types": types.sorted(), "historyRemoved": historyRemoved])
            case ("POST", "/settings/https-only"):
                guard let enabled = body["enabled"] as? Bool else {
                    return try Self.json(["error": "missing enabled"])
                }
                // 共享实例（不是新建一个 Settings）：开着的窗口/新标签从它派生
                // httpsOnlyMode，新建实例只写盘、正在运行的 UI 看不到。
                let updated = AppState.live?.settings ?? Settings()
                updated.httpsOnlyMode = enabled
                return try Self.json(["ok": true, "httpsOnlyMode": updated.httpsOnlyMode])
            case ("GET", "/privacy/site-data"):
                let records = await SiteDataManager.records()
                return try Self.json(["ok": true, "records": records.map {
                    ["displayName": $0.displayName, "types": $0.types]
                }])
            case ("GET", "/privacy/cookie-policy"):
                return try Self.json(Self.cookiePolicyState())
            case ("POST", "/privacy/cookie-policy"):
                guard let raw = Self.string(body, "policy"),
                      let policy = CookieAcceptPolicy(rawValue: raw) else {
                    return try Self.json([
                        "error": "policy must be always|never|onlyFromMainDocumentDomain",
                    ])
                }
                PrivacyModeStore.shared.cookieAcceptPolicy = policy
                return try Self.json(Self.cookiePolicyState())
            case ("GET", "/privacy/webrtc"):
                return try Self.json([
                    "ok": true,
                    "enabled": PrivacyModeStore.shared.state.disableWebRTC,
                ])
            case ("POST", "/privacy/webrtc"):
                let enabled = body["enabled"] as? Bool ?? true
                PrivacyModeStore.shared.state.disableWebRTC = enabled
                return try Self.json(["ok": true, "enabled": enabled])
            case ("GET", "/settings"):
                let st = Settings()
                return try Self.json([
                    "searchEngine": st.searchEngine.rawValue,
                    "httpsUpgradeEnabled": st.httpsUpgradeEnabled,
                    "httpsOnlyMode": st.httpsOnlyMode,
                    // 生效值（而非落盘的原始键）：旧安装里的 false 来自
                    // 2026-09-16 前的首次启动 bug，未显式选择过时按默认 ON。
                    "videoAdBlockerEnabled": VideoAdBlocker.resolvedEnabled,
                    // Vim 模式（v0.8.6）：地址栏键盘增强的开关现值。
                    "vimModeEnabled": VimMode.isEnabled,
                    // 截图目录现值（菜单/悬浮球的整页截图存在这里；E2E 据此判断会不会
                    // 写进用户的 ~/Pictures——默认值就是它）。
                    "screenshotFolder": st.screenshotFolder.path,
                ])
            case ("POST", "/mcp/add"):
                // command 非空 = stdio 服务器（本地子进程）；否则 HTTP。
                if let command = Self.string(body, "command"), !command.isEmpty {
                    return try Self.json(Self.addMCPStdioServer(
                        name: Self.string(body, "name") ?? "", command: command))
                }
                return try Self.json(Self.addMCPServer(
                    name: Self.string(body, "name") ?? "",
                    url: Self.string(body, "url") ?? ""
                ))
            case ("POST", "/mcp/remove"):
                return try Self.json(Self.removeMCPServer(name: Self.string(body, "name") ?? ""))
            case ("POST", "/mcp/update"):
                guard let name = Self.string(body, "name"), !name.isEmpty,
                      let server = MCPStore.shared.servers.first(where: {
                          $0.name.lowercased() == name.lowercased()
                      }) else {
                    return try Self.json(["error": "no such server"])
                }
                var env: [String: String] = [:]
                if let raw = body["env"] as? [String: Any] {
                    for (key, value) in raw {
                        env[key] = value is String ? (value as! String) : String(describing: value)
                    }
                }
                if let error = MCPStore.shared.updateServer(
                    id: server.id,
                    name: Self.string(body, "newName") ?? server.name,
                    url: Self.string(body, "url") ?? server.url,
                    command: Self.string(body, "command") ?? (server.command ?? []).joined(separator: " "),
                    envPairs: env) {
                    return try Self.json(["error": error])
                }
                return try Self.json(["ok": true, "id": server.id.uuidString])
            case ("GET", "/mcp/log"):
                guard let name = Self.string(query, "server"), !name.isEmpty,
                      let server = MCPStore.shared.servers.first(where: {
                          $0.name.lowercased() == name.lowercased()
                      }) else {
                    return try Self.json(["error": "no such server"])
                }
                return try Self.json([
                    "name": server.name,
                    "status": MCPStore.shared.statuses[server.id] ?? "",
                    "notice": MCPStore.shared.serverNotices[server.id] ?? "",
                    "transport": server.isStdio ? "stdio" : "http",
                    "log": MCPStore.shared.serverLogs[server.id] ?? [],
                ])
            case ("POST", "/mcp/reconnect"):
                return try Self.json(Self.reconnectMCPServer(name: Self.string(body, "name") ?? ""))
            case ("POST", "/mcp/tools"):
                let name = Self.string(body, "name") ?? ""
                let tool = Self.string(body, "tool") ?? ""
                let enabled = (body["enabled"] as? Bool) ?? true
                guard let server = MCPStore.shared.servers.first(where: { $0.name == name }) else {
                    return try Self.json(["ok": false, "error": "no such server"])
                }
                guard !tool.isEmpty else {
                    return try Self.json(["ok": false, "error": "missing tool"])
                }
                MCPStore.shared.setTool(tool, enabled: enabled, for: server.id)
                return try Self.json(["ok": true, "name": name, "tool": tool, "enabled": enabled])
            case ("POST", "/mcp/approval"):
                let name = Self.string(body, "name") ?? ""
                let require = (body["require"] as? Bool) ?? true
                guard let server = MCPStore.shared.servers.first(where: { $0.name == name }) else {
                    return try Self.json(["ok": false, "error": "no such server"])
                }
                MCPStore.shared.setRequireApproval(require, for: server.id)
                return try Self.json(["ok": true, "name": name, "requireApproval": require])
            case ("POST", "/mcp/token"):
                let name = Self.string(body, "name") ?? ""
                let token = Self.string(body, "token") ?? ""
                guard let server = MCPStore.shared.servers.first(where: { $0.name == name }) else {
                    return try Self.json(["ok": false, "error": "no such server"])
                }
                MCPStore.shared.updateAuthToken(token, for: server.id)
                return try Self.json(["ok": true, "name": name,
                                      "hasToken": MCPStore.shared.hasToken(for: server.id)])
            case ("POST", "/mcp/inherit"):
                let name = Self.string(body, "name") ?? ""
                let inherit = (body["inherit"] as? Bool) ?? false
                guard let server = MCPStore.shared.servers.first(where: { $0.name == name }) else {
                    return try Self.json(["ok": false, "error": "no such server"])
                }
                MCPStore.shared.setInheritEnvironment(inherit, for: server.id)
                return try Self.json(["ok": true, "name": name, "inheritEnvironment": inherit])
            case ("GET", "/mcp/guards"):
                let name = query["name"] ?? ""
                guard let server = MCPStore.shared.servers.first(where: { $0.name == name }) else {
                    return try Self.json(["ok": false, "error": "no such server"])
                }
                let encoder = JSONEncoder()
                let data = (try? encoder.encode(server.argumentGuards ?? [])) ?? Data()
                let guards = (try? JSONSerialization.jsonObject(with: data)) ?? []
                return try Self.json(["ok": true, "name": name, "guards": guards])
            case ("POST", "/mcp/guards"):
                let name = Self.string(body, "name") ?? ""
                guard let server = MCPStore.shared.servers.first(where: { $0.name == name }) else {
                    return try Self.json(["ok": false, "error": "no such server"])
                }
                guard let rows = body["guards"] as? [[String: Any]],
                      let data = try? JSONSerialization.data(withJSONObject: rows),
                      let guards = try? JSONDecoder().decode([MCPArgumentGuard].self, from: data) else {
                    return try Self.json(["ok": false, "error": "invalid guards"])
                }
                if let bad = guards.first(where: { !MCPArgumentGuardCore.isValid($0) }) {
                    return try Self.json(["ok": false, "error": "invalid regex for \(bad.argument)"])
                }
                MCPStore.shared.setArgumentGuards(guards, for: server.id)
                return try Self.json(["ok": true, "name": name, "count": guards.count])
            case ("POST", "/mcp/sampling"):
                let name = Self.string(body, "name") ?? ""
                guard let server = MCPStore.shared.servers.first(where: { $0.name == name }) else {
                    return try Self.json(["ok": false, "error": "no such server"])
                }
                let allow = (body["allow"] as? Bool) ?? false
                MCPStore.shared.setAllowSampling(allow, for: server.id)
                if let requireApproval = body["requireApproval"] as? Bool {
                    MCPStore.shared.setSamplingRequireApproval(requireApproval, for: server.id)
                }
                return try Self.json(["ok": true, "name": name, "allowSampling": allow])
            case ("GET", "/mcp/sampling"):
                // v0.9.0 件 4：挂起的 sampling 审批（桥可代替鼠标决策）。
                if let pending = MCPConsentCenter.shared.pendingSampling {
                    return try Self.json(["pending": [[
                        "id": pending.id.uuidString,
                        "server": pending.serverName,
                        "summary": pending.summary,
                        "maxTokens": pending.maxTokens,
                        "model": pending.model,
                    ]]])
                }
                return try Self.json(["pending": []])
            case ("POST", "/mcp/sampling/resolve"):
                guard let pending = MCPConsentCenter.shared.pendingSampling else {
                    return try Self.json(["ok": false, "error": "no pending sampling request"])
                }
                if let id = Self.string(body, "id"), id != pending.id.uuidString {
                    return try Self.json(["ok": false, "error": "id mismatch"])
                }
                let decision = Self.string(body, "decision") ?? "deny"
                guard let resolved = MCPConsentCenter.SamplingDecision(rawValue: decision) else {
                    return try Self.json(["ok": false,
                                          "error": "decision must be allow|always|deny"])
                }
                MCPConsentCenter.shared.resolveSampling(resolved)
                return try Self.json(["ok": true, "decision": resolved.rawValue])
            case ("POST", "/mcp/roots"):
                let name = Self.string(body, "name") ?? ""
                guard let server = MCPStore.shared.servers.first(where: { $0.name == name }) else {
                    return try Self.json(["ok": false, "error": "no such server"])
                }
                let allow = (body["allow"] as? Bool) ?? false
                MCPStore.shared.setAllowRoots(allow, for: server.id)
                if let directories = body["directories"] as? [String] {
                    MCPStore.shared.setRootDirectories(directories, for: server.id)
                }
                return try Self.json(["ok": true, "name": name, "allowRoots": allow])
            case ("GET", "/mcp/elicitation"):
                guard let pending = MCPConsentCenter.shared.pendingElicitation else {
                    return try Self.json(["pending": false])
                }
                return try Self.json([
                    "pending": true,
                    "server": pending.serverName,
                    "message": pending.message,
                    "schema": pending.schema,
                ])
            case ("POST", "/mcp/elicitation/resolve"):
                let action = Self.string(body, "action") ?? ""
                guard ["accept", "decline", "cancel"].contains(action) else {
                    return try Self.json(["ok": false, "error": "action must be accept|decline|cancel"])
                }
                let content = body["content"] as? [String: Any]
                MCPConsentCenter.shared.resolveElicitation(
                    MCPConsentCenter.ElicitationResult(action: action, content: content))
                return try Self.json(["ok": true, "action": action])
            case ("GET", "/mcp/oauth"):
                let name = query["name"] ?? ""
                guard let server = MCPStore.shared.servers.first(where: { $0.name == name }) else {
                    return try Self.json(["ok": false, "error": "no such server"])
                }
                return try Self.json([
                    "ok": true,
                    "name": name,
                    "authorized": MCPStore.shared.hasOAuth(for: server.id),
                    "required": MCPStore.shared.needsOAuth(for: server.id),
                    "status": MCPStore.shared.statuses[server.id] ?? "—",
                ])
            case ("POST", "/mcp/oauth/start"):
                let name = Self.string(body, "name") ?? ""
                guard let server = MCPStore.shared.servers.first(where: { $0.name == name }) else {
                    return try Self.json(["ok": false, "error": "no such server"])
                }
                do {
                    let url = try await MCPStore.shared.startOAuth(for: server.id)
                    return try Self.json(["ok": true, "url": url.absoluteString])
                } catch {
                    return try Self.json(["ok": false, "error": error.localizedDescription])
                }
            case ("POST", "/mcp/oauth/complete"):
                let name = Self.string(body, "name") ?? ""
                let code = Self.string(body, "code") ?? ""
                let state = Self.string(body, "state") ?? ""
                guard let server = MCPStore.shared.servers.first(where: { $0.name == name }) else {
                    return try Self.json(["ok": false, "error": "no such server"])
                }
                guard !code.isEmpty, !state.isEmpty else {
                    return try Self.json(["ok": false, "error": "missing code or state"])
                }
                do {
                    try await MCPStore.shared.completeOAuth(for: server.id, code: code, state: state)
                    return try Self.json(["ok": true, "authorized": true,
                                          "status": MCPStore.shared.statuses[server.id] ?? "—"])
                } catch {
                    return try Self.json(["ok": false, "error": error.localizedDescription])
                }
            case ("POST", "/mcp/oauth/signout"):
                let name = Self.string(body, "name") ?? ""
                guard let server = MCPStore.shared.servers.first(where: { $0.name == name }) else {
                    return try Self.json(["ok": false, "error": "no such server"])
                }
                MCPStore.shared.signOutOAuth(for: server.id)
                return try Self.json(["ok": true, "authorized": false])
            case ("GET", "/mcp/catalog"):
                let serverName = Self.string(query, "server") ?? ""
                guard let catalog = MCPStore.shared.catalog(serverName: serverName) else {
                    return try Self.json(["ok": false,
                                          "error": "unknown MCP server: \(serverName)"])
                }
                let canonical = MCPStore.shared.server(named: serverName)?.name ?? serverName
                return try Self.json(Self.mcpCatalogPayload(server: canonical, catalog: catalog))
            case ("POST", "/mcp/prompt"):
                let serverName = Self.string(body, "server") ?? ""
                let promptName = Self.string(body, "name") ?? ""
                guard !serverName.isEmpty, !promptName.isEmpty else {
                    return try Self.json(["ok": false,
                                          "error": "Error: server and name required"])
                }
                let arguments = Self.mcpArgumentMap(body["arguments"])
                switch await MCPStore.shared.renderPrompt(
                    server: serverName, name: promptName, arguments: arguments) {
                case .success(let preview):
                    return try Self.json(["ok": true, "text": preview.text,
                                          "truncated": preview.truncated])
                case .failure(let failure):
                    return try Self.json(["ok": false, "error": failure.message])
                }
            case ("POST", "/mcp/resource"):
                let serverName = Self.string(body, "server") ?? ""
                let uri = Self.string(body, "uri") ?? ""
                guard !serverName.isEmpty, !uri.isEmpty else {
                    return try Self.json(["ok": false,
                                          "error": "Error: server and uri required"])
                }
                switch await MCPStore.shared.readResourcePreview(server: serverName, uri: uri) {
                case .success(let preview):
                    return try Self.json(["ok": true, "text": preview.text,
                                          "truncated": preview.truncated])
                case .failure(let failure):
                    return try Self.json(["ok": false, "error": failure.message])
                }
            case ("POST", "/mcp/catalog/refresh"):
                let serverName = Self.string(body, "server") ?? ""
                guard !serverName.isEmpty else {
                    return try Self.json(["ok": false, "error": "Error: server required"])
                }
                switch await MCPStore.shared.refreshCatalog(serverName: serverName) {
                case .success(let catalog):
                    let canonical = MCPStore.shared.server(named: serverName)?.name ?? serverName
                    return try Self.json(Self.mcpCatalogPayload(server: canonical, catalog: catalog))
                case .failure(let failure):
                    return try Self.json(["ok": false, "error": failure.message])
                }
            case ("GET", "/mcp"):
                let store = MCPStore.shared
                let servers = store.servers.map { server -> [String: Any] in
                    [
                        "name": server.name,
                        "url": server.url,
                        "enabled": server.isEnabled,
                        "status": store.statuses[server.id] ?? "—",
                        "tools": store.toolNames(for: server.id),
                        "stdio": server.isStdio,
                        "inheritEnvironment": server.inheritsAppEnvironment,
                        "hasToken": store.hasToken(for: server.id),
                        "requireApproval": server.requireApproval ?? false,
                        "disabledTools": server.disabledTools ?? [],
                        "lastNotice": store.serverNotices[server.id] ?? "",
                        "allowSampling": server.allowSampling ?? false,
                        "samplingRequireApproval": server.samplingRequireApproval ?? false,
                        "allowRoots": server.allowRoots ?? false,
                        "rootDirectories": server.rootDirectories ?? [],
                        "argumentGuards": (try? JSONEncoder().encode(server.argumentGuards ?? []))
                            .flatMap { try? JSONSerialization.jsonObject(with: $0) } ?? [],
                        "toolRisks": Dictionary(uniqueKeysWithValues: store.toolRisks(for: server.id)
                            .map { ($0.name, String(describing: $0.risk)) }),
                        "prompts": store.allPrompts()
                            .filter { ($0["server"] as? String) == server.name }
                            .compactMap { $0["name"] as? String },
                        "resources": store.allResources()
                            .filter { ($0["server"] as? String) == server.name }
                            .compactMap { $0["uri"] as? String },
                    ]
                }
                return try Self.json(["servers": servers, "tools": store.toolDefs.map(\.function.name), "prompts": store.allPrompts().count, "resources": store.allResources().count])
            case ("GET", "/downloads"):
                return try Self.json(Self.downloads())
            case ("POST", "/downloads/inspect"):
                guard let path = Self.string(body, "path"), !path.isEmpty else {
                    return try Self.json(["ok": false, "error": "path required"])
                }
                do {
                    let inspection = try DownloadInspector.inspect(path: path)
                    let signature = inspection.signature
                    return try Self.json([
                        "ok": true,
                        "path": inspection.path,
                        "fileName": inspection.fileName,
                        "size": inspection.size,
                        "sha256": inspection.sha256,
                        "quarantine": inspection.quarantine ?? NSNull(),
                        "level": inspection.verdict.level.rawValue,
                        "reasons": inspection.verdict.reasons,
                        "flags": inspection.verdict.flags,
                        "signature": [
                            "checked": signature.checked,
                            "signed": signature.signed,
                            "adHoc": signature.adHoc,
                            "notarized": signature.notarized,
                            "authority": signature.authority ?? NSNull(),
                            "identifier": signature.identifier ?? NSNull(),
                        ] as [String: Any],
                        "archiveEntries": Array(inspection.archiveEntries.prefix(20)),
                        "archiveEntryCount": inspection.archiveEntries.count,
                    ])
                } catch {
                    return try Self.json(["ok": false,
                                          "error": error.localizedDescription])
                }
            case ("GET", "/downloads/history"):
                return try Self.json(Self.downloadHistoryReport())
            case ("GET", "/downloads/rules"):
                // 自动归档规则表（v0.8.18 替人干活 16）。
                return try Self.json(["rules": DownloadStore.loadArchiveRules().map { rule in
                    ["ext": rule.ext as Any?, "domain": rule.domain as Any?, "folder": rule.folder]
                }])
            case ("GET", "/agent/tasks/export"):
                return try Self.json(["json": AgentScheduler.shared.exportJSON()])
            case ("POST", "/agent/tasks/import"):
                guard let json = Self.string(body, "json"), !json.isEmpty else {
                    return try Self.json(["error": "missing json"])
                }
                let (added, skipped) = AgentScheduler.shared.importJSON(json)
                return try Self.json(["ok": true, "added": added, "skipped": skipped])

            case ("POST", "/downloads/rules"):
                // 整表替换（Agent/自动化可代管；与设置编辑器同存储）。
                guard let rows = body["rules"] as? [[String: Any]] else {
                    return try Self.json(["error": "missing rules array"])
                }
                let rules: [DownloadStore.ArchiveRule] = rows.compactMap { row in
                    let ext = row["ext"] as? String
                    let domain = row["domain"] as? String
                    guard let folder = row["folder"] as? String, !folder.isEmpty,
                          (ext?.isEmpty == false) || (domain?.isEmpty == false) else { return nil }
                    return DownloadStore.ArchiveRule(ext: ext, domain: domain, folder: folder)
                }
                DownloadStore.saveArchiveRules(rules)
                return try Self.json(["ok": true, "count": rules.count])
            case ("POST", "/downloads/batch"):
                return try Self.json(Self.batchDownload(urls: body["urls"] as? [String] ?? []))
            case ("POST", "/downloads/start"):
                return try Self.json(Self.startDownload(Self.string(body, "url") ?? ""))
            case ("POST", "/downloads/remove"):
                // 从列表移除一条（"Remove from List" 同路径；磁盘文件不动）。
                guard let uuid = UUID(uuidString: Self.string(body, "id") ?? "") else {
                    return try Self.json(["error": "invalid id"])
                }
                DownloadStore.live?.remove(id: uuid)
                return try Self.json(["ok": true])
            case ("POST", "/downloads/limit"):
                guard let id = Self.string(body, "id").flatMap(UUID.init(uuidString:)) else {
                    return try Self.json(["ok": false, "error": "missing id"])
                }
                let limit = (body["bytesPerSecond"] as? Int) ?? 0
                DownloadStore.live?.setSpeedLimit(id: id, bytesPerSecond: limit)
                return try Self.json(["ok": true, "id": id.uuidString, "speedLimit": max(0, limit)])
            case ("POST", "/downloads/pause"):
                return try Self.json(Self.pauseDownload(Self.string(body, "id")))
            case ("POST", "/downloads/resume"):
                return try Self.json(Self.resumeDownload(Self.string(body, "id")))
            case ("POST", "/downloads/concurrency"):
                guard let max = body["max"] as? Int, max >= 0 else {
                    return try Self.json(["error": "max must be >= 0"])
                }
                AppPrefs.defaults.set(max, forKey: "maxConcurrentDownloads")
                DownloadStore.live?.resumeQueuedIfPossible()
                return try Self.json(["ok": true, "max": max])
            case ("GET", "/downloads/scheduled"):
                return try Self.json(Self.scheduledDownloads())
            case ("POST", "/downloads/schedule"):
                return try Self.json(Self.scheduleDownload(body: body))
            case ("POST", "/downloads/scheduled/cancel"):
                return try Self.json(Self.cancelScheduledDownload(
                    id: Self.string(body, "id") ?? ""))
            case ("POST", "/execute"):
                return try await Self.json(Self.execute(
                    Self.string(body, "js") ?? "",
                    index: Self.index(body),
                    world: Self.string(body, "world") ?? "main"))
            case ("POST", "/panel"):
                return try Self.json(Self.panel(
                    name: Self.string(body, "name") ?? "",
                    show: body["show"] as? Bool,
                    tab: Self.string(body, "tab")
                ))
            case ("GET", "/panel/snapshot"):
                return try await Self.json(Self.panelSnapshot(
                    name: query["name"] ?? "downloads",
                    tab: query["tab"],
                    width: Self.string(query, "w").flatMap { Double($0) }.map { CGFloat($0) },
                    height: Self.string(query, "h").flatMap { Double($0) }.map { CGFloat($0) },
                    popupBlocks: Int(query["popupBlocks"] ?? "") ?? 0,
                    pageEditCount: Int(query["pageEditCount"] ?? "") ?? 0
                ))
            case ("GET", "/bookmarks"):
                return try Self.json(Self.bookmarks(tree: (Self.string(query, "tree") ?? "") == "1"))
            case ("POST", "/command"):
                return try Self.json(Self.sendCommand(
                    name: Self.string(body, "name") ?? "",
                    index: body["index"] as? Int
                ))
            case ("POST", "/spellcheck"):
                let text = Self.string(body, "text") ?? ""
                let language = Self.string(body, "language")
                let rows = await MainActor.run {
                    SpellCheckService.rows(text, language: language)
                }
                return try Self.json([
                    "ok": true,
                    "findings": rows.map {
                        ["word": $0.word, "location": $0.location,
                         "length": $0.length, "suggestions": $0.suggestions,
                         "occurrences": $0.occurrences] as [String: Any]
                    },
                ])
            case ("GET", "/intercept"):
                return try Self.json(Self.interceptRules())
            case ("POST", "/intercept/add"):
                return try Self.json(Self.addInterceptRule(
                    urlFilter: Self.string(body, "urlFilter") ?? "",
                    kind: Self.string(body, "kind") ?? "block",
                    payload: Self.string(body, "payload")
                ))
            case ("POST", "/intercept/remove"):
                return try Self.json(Self.removeInterceptRule(id: Self.string(body, "id") ?? ""))
            case ("POST", "/intercept/record"):
                return try Self.json(Self.recordInterceptRules(
                    patternSubstring: Self.string(body, "pattern") ?? "",
                    limit: Int(query["limit"] ?? "20") ?? 20
                ))
            case ("POST", "/intercept/clear"):
                return try Self.json(Self.clearInterceptRules())
            case ("POST", "/intercept/session/add"):
                // 会话级动态规则（0.6.6）：不持久化，app 退出即消失；
                // networkRules 工具与 DevTools 的临时拦截走这里。
                guard let urlFilter = Self.string(body, "urlFilter"), !urlFilter.isEmpty else {
                    return try Self.json(["error": "urlFilter required"])
                }
                let kind = InterceptRule.Kind(rawValue: Self.string(body, "kind") ?? "block") ?? .block
                guard let rule = InterceptStore.shared.addSessionRule(
                    urlFilter: urlFilter, kind: kind, payload: Self.string(body, "payload")) else {
                    return try Self.json(["error": "invalid rule (redirect needs payload)"])
                }
                return try Self.json(["ok": true, "id": rule.id.uuidString, "session": true])
            case ("POST", "/intercept/session/clear"):
                InterceptStore.shared.clearSessionRules()
                return try Self.json(["ok": true, "cleared": "session"])
            case ("POST", "/extract"):
                return try await Self.json(Self.extract(
                    kind: Self.string(body, "kind") ?? "table",
                    selector: Self.string(body, "selector"),
                    format: Self.string(body, "format") ?? "json",
                    index: Self.index(body)
                ))
            case ("GET", "/media"):
                return try Self.json(Self.detectedMedia(index: Self.index(query)))
            case ("GET", "/media/variants"):
                return try await Self.json(Self.mediaVariants(
                    url: Self.string(query, "url") ?? "",
                    referer: Self.string(query, "referer")
                ))
            case ("POST", "/media/download"):
                return try Self.json(Self.downloadMedia(
                    url: Self.string(body, "url") ?? "",
                    referer: Self.string(body, "referer"),
                    fileNameHint: Self.string(body, "filename"),
                    maxBandwidth: body["maxBandwidth"] as? Int,
                    directory: Self.string(body, "directory"),
                    connections: body["connections"] as? Int,
                    method: Self.string(body, "method").flatMap { DownloadRouting.EnginePreference.parse($0) }
                ))
            case ("POST", "/media/batch"):
                return try Self.json(Self.startMediaBatch(body: body))
            case ("GET", "/media/batch"):
                return try Self.json(Self.batchMediaSnapshot(id: Self.string(query, "id")))
            case ("POST", "/media/batch/cancel"):
                return try Self.json(Self.batchMediaCancel(id: Self.string(body, "id") ?? ""))
            case ("POST", "/media/batch/skip"):
                return try Self.json(Self.batchMediaSkip(
                    id: Self.string(body, "id") ?? "",
                    itemID: Self.string(body, "itemId") ?? ""
                ))
            case ("POST", "/media/batch/retry"):
                return try Self.json(Self.batchMediaRetry(id: Self.string(body, "id") ?? ""))
            case ("POST", "/media/batch/pause"):
                return try Self.json(Self.batchMediaPause(id: Self.string(body, "id") ?? "", paused: true))
            case ("POST", "/media/batch/resume"):
                return try Self.json(Self.batchMediaPause(id: Self.string(body, "id") ?? "", paused: false))
            case ("POST", "/media/batch/window"):
                return try Self.json(Self.batchMediaWindow(body: body))
            case ("POST", "/media/batch/add"):
                return try Self.json(Self.batchMediaAdd(
                    id: Self.string(body, "id") ?? "",
                    urls: (body["urls"] as? [String]) ?? [],
                    kind: Self.string(body, "kind") ?? "list",
                    referer: Self.string(body, "referer")
                ))
            case ("GET", "/media/batch/log"):
                guard let id = Self.string(query, "id"), let uuid = UUID(uuidString: id) else {
                    return try Self.json(["error": "missing/invalid id"])
                }
                var lines = BatchMediaLogStore.entries(uuid).map { entry in
                    "\(Self.logTime(entry.at)) \(entry.line)"
                }
                if let tail = Self.string(query, "tail").flatMap({ Int($0) }), tail > 0, lines.count > tail {
                    lines = Array(lines.suffix(tail))
                }
                return try Self.json(["id": uuid.uuidString, "lines": lines])
            case ("GET", "/media/batch/history"):
                return try Self.json(Self.downloadHistory())
            case ("GET", "/media/batch/config"):
                return try Self.json(Self.batchMediaConfig())
            case ("POST", "/settings/section"):
                let raw = Self.string(body, "section") ?? ""
                guard let section = SettingsView.Section(rawValue: raw) else {
                    return try Self.json(["error": "unknown section; valid: \(SettingsView.Section.allCases.map(\.rawValue).joined(separator: "/"))"])
                }
                SettingsView.SettingsSectionNavigator.shared.selected = section
                _ = try? Self.sendCommand(name: "showSettings", index: nil)
                return try Self.json(["ok": true, "section": section.rawValue])
            case ("GET", "/settings/search"):
                return try Self.json(Self.settingsSearch(
                    query: Self.string(query, "q") ?? "",
                    limit: Int(Self.string(query, "limit") ?? "") ?? 30))
            case ("GET", "/research"):
                return try Self.json(await Self.researchSources(
                    query: Self.string(query, "q") ?? "",
                    limit: Int(Self.string(query, "limit") ?? "") ?? 8,
                    scope: Self.string(query, "scope") ?? "all"))
            case ("GET", "/documents/research"):
                return try Self.json(Self.documentsResearch(
                    query: Self.string(query, "q") ?? "",
                    folder: Self.string(query, "folder"),
                    limit: Int(Self.string(query, "limit") ?? "") ?? 8))
            case ("GET", "/spreadsheet"):
                return try Self.json(Self.spreadsheetRead(
                    path: Self.string(query, "path") ?? "",
                    sheetIndex: Int(Self.string(query, "sheet") ?? "") ?? 1,
                    maxRows: Int(Self.string(query, "maxRows") ?? "") ?? 200,
                    maxCols: Int(Self.string(query, "maxCols") ?? "") ?? 100))
            case ("GET", "/spreadsheet/panes"):
                return try Self.json(Self.spreadsheetPanes(
                    path: Self.string(query, "path") ?? "",
                    sheetIndex: Int(Self.string(query, "sheet") ?? "") ?? 1,
                    scrollX: Self.string(query, "scrollX").flatMap(Double.init),
                    scrollY: Self.string(query, "scrollY").flatMap(Double.init),
                    viewportWidth: Self.string(query, "viewportWidth").flatMap(Double.init),
                    viewportHeight: Self.string(query, "viewportHeight").flatMap(Double.init),
                    hitX: Self.string(query, "hitX").flatMap(Double.init),
                    hitY: Self.string(query, "hitY").flatMap(Double.init),
                    liveScroll: (Self.string(query, "liveScroll") ?? "") == "1"))
            case ("POST", "/spreadsheet/panes/action"):
                return try Self.json(Self.spreadsheetPanesAction(body: body))
            case ("GET", "/documents/spreadsheet/structure"):
                return try Self.json(Self.spreadsheetStructureRead(
                    path: Self.string(query, "path") ?? "",
                    sheetIndex: Int(Self.string(query, "sheet") ?? "") ?? 1))
            case ("POST", "/documents/spreadsheet/structure"):
                return try Self.json(Self.spreadsheetStructureApply(body: body))
            case ("POST", "/spreadsheet/chart"):
                guard let path = Self.string(body, "path"), !path.isEmpty,
                      let range = Self.string(body, "range"), !range.isEmpty else {
                    return try Self.json(["ok": false, "error": "path and range required"])
                }
                let source = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
                let output: URL
                if let raw = Self.string(body, "outPath"), !raw.isEmpty {
                    output = URL(fileURLWithPath: (raw as NSString).expandingTildeInPath)
                } else {
                    let base = source.deletingPathExtension()
                    output = URL(fileURLWithPath: base.path + "-chart.xlsx")
                }
                do {
                    let result = try SpreadsheetChartWriter.insertChart(
                        from: source, to: output,
                        sheetName: Self.string(body, "sheet"),
                        range: range,
                        type: Self.string(body, "type") ?? "bar",
                        title: Self.string(body, "title"))
                    return try Self.json([
                        "ok": true,
                        "output": output.path,
                        "sheet": result.sheetName,
                        "chartPath": result.chartPath,
                        "drawingPath": result.drawingPath,
                        "charts": result.chartCount,
                    ])
                } catch {
                    return try Self.json(["ok": false,
                                          "error": error.localizedDescription])
                }
            case ("GET", "/spreadsheet/charts"):
                let path = Self.string(query, "path") ?? ""
                guard !path.isEmpty else {
                    return try Self.json(["ok": false, "error": "path required"])
                }
                let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
                let cards = XLSXChartReader.cards(for: url)
                return try Self.json([
                    "ok": true,
                    "charts": cards.map { card -> [String: Any] in
                        ["title": card.title, "type": card.type.rawValue,
                         "sheet": card.sheetName,
                         "series": card.series.map { series -> [String: Any] in
                             ["name": series.name, "values": series.values,
                              "categories": series.categories]
                         }]
                    },
                ])
            case ("GET", "/notifications/history"):
                return try Self.json(Self.notificationHistoryGet(query: query))
            case ("POST", "/notifications/history/clear"):
                return try Self.json(Self.notificationHistoryClear(body: body))
            case ("GET", "/notifications/policy"):
                let store = ProactiveNotificationStore.shared
                return try Self.json([
                    "ok": true,
                    "policy": Self.notificationPolicyJSON(store.policy),
                    "heldDigest": store.heldLines.count,
                    "routineDeliveredToday": store.routineDeliveredToday,
                ])
            case ("POST", "/notifications/policy"):
                let store = ProactiveNotificationStore.shared
                if let v = body["quietHoursEnabled"] as? Bool { store.policy.quietHoursEnabled = v }
                if let s = Self.string(body, "quietStart"),
                   let m = NotificationPolicy.minutesFromHHMM(s) { store.policy.quietStartMinute = m }
                if let s = Self.string(body, "quietEnd"),
                   let m = NotificationPolicy.minutesFromHHMM(s) { store.policy.quietEndMinute = m }
                if let v = body["dailyRoutineLimit"] as? Int { store.policy.dailyRoutineLimit = max(0, v) }
                return try Self.json([
                    "ok": true,
                    "policy": Self.notificationPolicyJSON(store.policy),
                ])
            case ("POST", "/notifications/test"):
                // 把一条测试通知推进分级闸（E2E）：返回它被扣下还是直推。
                guard let tier = NotificationTier(rawValue: Self.string(body, "tier") ?? "routine") else {
                    return try Self.json(["error": "tier must be routine|urgent"])
                }
                let store = ProactiveNotificationStore.shared
                let before = store.heldLines.count
                store.deliver(title: Self.string(body, "title") ?? "Test",
                              body: Self.string(body, "body") ?? "",
                              tier: tier)
                return try Self.json([
                    "ok": true,
                    "tier": tier.rawValue,
                    "held": store.heldLines.count > before,
                    "heldDigest": store.heldLines.count,
                ])
            case ("POST", "/notifications/flush"):
                let delivered = ProactiveNotificationStore.shared.flushDigest(force: true)
                return try Self.json(["ok": true, "delivered": delivered])
            case ("POST", "/notifications/simulate"):
                guard let taskName = Self.string(body, "taskName"), !taskName.isEmpty else {
                    return try Self.json(["error": "taskName required"])
                }
                let payload = ProactiveNotificationStore.taskNotificationPayload(taskName: taskName)
                return try Self.json([
                    "ok": true,
                    "category": payload.category,
                    "userInfo": payload.userInfo,
                    "actions": NotificationActionStore.shared.enabledActionIDs(for: .taskFailed),
                ])
            case ("GET", "/notifications/actions"):
                return try Self.json(Self.notificationActionsJSON())
            case ("POST", "/notifications/actions"):
                let store = NotificationActionStore.shared
                if (body["reset"] as? Bool) == true {
                    let changed = store.reset()
                    var out = Self.notificationActionsJSON()
                    out["changed"] = changed
                    out["reset"] = true
                    return try Self.json(out)
                }
                guard let categoryRaw = Self.string(body, "category"),
                      let category = NotificationActionCore.Category(rawValue: categoryRaw) else {
                    return try Self.json(["ok": false, "error": "unknown category/action"])
                }
                guard let actionRaw = Self.string(body, "action"),
                      let action = NotificationActionCore.Action(rawValue: actionRaw),
                      NotificationActionCore.actions(for: category)
                        .contains(where: { $0.id == actionRaw }) else {
                    return try Self.json(["ok": false, "error": "unknown category/action"])
                }
                guard let enabled = body["enabled"] as? Bool else {
                    return try Self.json(["ok": false, "error": "enabled must be bool"])
                }
                let changed = store.set(category: category, action: action, enabled: enabled)
                var out = Self.notificationActionsJSON()
                out["changed"] = changed
                out["category"] = category.rawValue
                out["action"] = action.rawValue
                out["enabled"] = enabled
                return try Self.json(out)
            case ("POST", "/notifications/action"):
                guard let category = Self.string(body, "category"), !category.isEmpty else {
                    return try Self.json(["error": "category required"])
                }
                let userInfo = (body["userInfo"] as? [String: Any]) ?? [:]
                NotificationRouter.shared.handleAction(
                    category: category,
                    identifier: Self.string(body, "identifier")
                        ?? "desire.task.\(UUID().uuidString)",
                    userInfo: userInfo,
                    actionID: Self.string(body, "action") ?? "default")
                return try Self.json(["ok": true])
            case ("GET", "/notifications/site"):
                let store = AppState.live?.privacy.permissionStore ?? PermissionStore()
                let host = Self.string(query, "host") ?? ""
                let sites = store.rules
                    .filter { $0.type == .notifications }
                    .map { ["host": $0.host, "decision": $0.decision.rawValue] }
                var payload: [String: Any] = [
                    "ok": true,
                    "enabled": WebNotificationSettings.isEnabled,
                    "sites": sites,
                ]
                if !host.isEmpty {
                    payload["host"] = host
                    payload["decision"] = store.decision(for: host, type: .notifications)?.rawValue ?? "ask"
                    payload["effective"] = WebNotificationCore.permissionState(
                        rule: store.decision(for: host, type: .notifications),
                        enabled: WebNotificationSettings.isEnabled)
                }
                return try Self.json(payload)
            case ("POST", "/notifications/site"):
                guard let host = Self.string(body, "host"), !host.isEmpty,
                      let raw = Self.string(body, "decision"),
                      ["allow", "deny", "ask"].contains(raw) else {
                    return try Self.json(["error": "host and decision (allow|deny|ask) are required"])
                }
                let store = AppState.live?.privacy.permissionStore ?? PermissionStore()
                let decision: PermissionDecision? = raw == "allow" ? .allow
                    : (raw == "deny" ? .deny : nil)
                store.set(decision, host: host, type: .notifications)
                return try Self.json([
                    "ok": true,
                    "host": host,
                    "decision": raw,
                    "effective": WebNotificationCore.permissionState(
                        rule: decision,
                        enabled: WebNotificationSettings.isEnabled),
                ])
            case ("POST", "/notifications/site/test"):
                guard let host = Self.string(body, "host"), !host.isEmpty else {
                    return try Self.json(["error": "host required"])
                }
                let store = AppState.live?.privacy.permissionStore ?? PermissionStore()
                let state = WebNotificationCore.permissionState(
                    rule: store.decision(for: host, type: .notifications),
                    enabled: WebNotificationSettings.isEnabled)
                guard state == "granted" else {
                    return try Self.json(["ok": true, "delivered": false,
                                          "reason": state])
                }
                let delivered = WebNotificationCenter.shared.show(
                    host: host,
                    title: Self.string(body, "title") ?? "Test notification",
                    body: Self.string(body, "body") ?? "",
                    tag: Self.string(body, "tag") ?? "",
                    url: Self.string(body, "url") ?? "https://\(host)/",
                    id: "test-\(UUID().uuidString)")
                return try Self.json(["ok": true, "delivered": delivered,
                                      "reason": delivered ? "delivered" : "rateLimited"])
            case ("GET", "/notifications/recent"):
                return try Self.json([
                    "ok": true,
                    "recent": WebNotificationCenter.shared.bridgeRows(),
                ])
            case ("POST", "/notifications/clear"):
                WebNotificationCenter.shared.clear()
                return try Self.json(["ok": true])
            case ("POST", "/notifications/test-reset"):
                ProactiveNotificationStore.shared.resetBudgetAndHeldForTesting()
                return try Self.json(["ok": true])
            case ("POST", "/diag/email"):
                let dryRun = body["dryRun"] as? Bool ?? true
                switch DiagnosticsMailer.prepare() {
                case .failure(let error):
                    return try Self.json(["error": error.localizedDescription])
                case .success(let prepared):
                    let composer = await ComposeEmailComposer.open(prepared.plan,
                                                                  dryRun: dryRun)
                    return try Self.json([
                        "ok": true,
                        "dryRun": dryRun,
                        "archive": prepared.archiveURL.path,
                        "attachment": prepared.attachmentURL.path,
                        "sizeBytes": prepared.sizeBytes,
                        "subject": prepared.plan.draft.subject,
                        "body": prepared.plan.draft.body,
                        "attachments": prepared.plan.draft.attachments,
                        "recipients": prepared.plan.draft.to,
                        "composerOpened": composer.composerOpened,
                        "method": composer.method,
                        "note": composer.note,
                        "warnings": composer.warnings,
                    ])
                }
            case ("GET", "/ads/stats"):
                return try Self.json(Self.adBlockStats())
            case ("POST", "/app/focus"):
                return try Self.json(FocusLoan.handle(Self.string(body, "action") ?? "borrow"))
            case ("GET", "/app/resident"):
                return try Self.json(ResidentModeStore.shared.bridgeState())
            case ("GET", "/resident/status"):
                return try Self.json(ResidentJobCoordinator.shared.bridgeState())
            case ("GET", "/resident/away-summary"):
                return try Self.json(ResidentJobCoordinator.shared.awaySummary())
            case ("POST", "/resident/handoff"):
                ResidentJobCoordinator.shared.handoffAtQuit()
                return try Self.json(ResidentJobCoordinator.shared.bridgeState())
            case ("POST", "/resident/unknown/resolve"):
                guard let callID = Self.string(body, "callID"), !callID.isEmpty,
                      let rawAction = Self.string(body, "action"),
                      let action = UnknownRecoveryCore.Action(rawValue: rawAction) else {
                    return try Self.json(["ok": false, "code": "invalid-action",
                                          "error": "callID and action completed|retry|cancel required"])
                }
                let source = Self.string(body, "source") ?? "bridge"
                let jobID = Self.string(body, "jobID")
                switch ResidentJobStore.shared.resolveUnknown(
                    callID: callID, jobID: jobID, action: action, source: source) {
                case .failure(let failure):
                    return try Self.json(["ok": false, "code": failure.code,
                                          "error": failure.message])
                case .success(let result):
                    var payload: [String: Any] = [
                        "ok": true, "callID": callID, "action": action.rawValue,
                        "changedJobIDs": result.changedJobIDs,
                        "remaining": result.remaining.count,
                    ]
                    payload["unknownSideEffects"] =
                        ResidentJobCoordinator.shared.bridgeState()["unknownSideEffects"] ?? []
                    return try Self.json(payload)
                }
            case ("GET", "/resident/concurrency"):
                return try Self.json([
                    "ok": true,
                    "maxConcurrent": BackgroundAgentRunner.shared.maxConcurrent,
                ])
            case ("POST", "/resident/concurrency"):
                if let value = body["maxConcurrent"] as? Int {
                    let clamped = ResidentQueueCore.clampConcurrency(value)
                    AppPrefs.defaults.set(clamped, forKey: "agent.background.maxConcurrent")
                }
                return try Self.json([
                    "ok": true,
                    "maxConcurrent": BackgroundAgentRunner.shared.maxConcurrent,
                ])
            #if DEBUG
            case ("POST", "/resident/queue/simulate"):
                guard let entries = body["entries"] as? [[String: Any]], !entries.isEmpty else {
                    return try Self.json(["error": "entries:[{title,prompt,priority?}] required"])
                }
                var ids: [String] = []
                for (index, entry) in entries.enumerated() {
                    let id = ResidentQueueStore.shared.enqueue(
                        title: (entry["title"] as? String) ?? "E2E queue \(index + 1)",
                        prompt: (entry["prompt"] as? String) ?? "QUEUE-\(index + 1)",
                        taskName: (entry["taskName"] as? String) ?? "E2E queue",
                        origin: .background,
                        priority: (entry["priority"] as? Int) ?? index,
                        enqueuedAt: Date().addingTimeInterval(Double(index) * 0.001))
                    ids.append(id.uuidString)
                }
                return try Self.json(["ok": true, "ids": ids,
                                      "queue": ResidentQueueStore.shared.statusRows()])
            case ("POST", "/resident/queue/clear"):
                ResidentQueueStore.shared.clear()
                return try Self.json(["ok": true,
                                      "queue": ResidentQueueStore.shared.statusRows()])
            case ("POST", "/resident/simulate"):
                let id = UUID()
                var spec = ResidentJobSpec(id: id, kind: .agent, origin: .scheduled,
                                           title: "E2E resident job", prompt: "e2e")
                spec.conversationID = UUID()
                _ = ResidentJobStore.shared.upsert(spec)
                ResidentJobStore.shared.updateCheckpoint(JobCheckpoint(
                    jobID: id, kind: .agent, phase: .interrupted,
                    completedSteps: 1, updatedAt: Date(),
                    failureReason: "e2e"))
                ScheduledWakeController.shared.refresh()
                return try Self.json(["ok": true, "id": id.uuidString,
                                      "state": ResidentJobCoordinator.shared.bridgeState()])
            case ("POST", "/resident/unknown/simulate"):
                let id = UUID()
                let callID = Self.string(body, "callID") ?? "call-\(id.uuidString.prefix(8))"
                let tool = Self.string(body, "tool") ?? "sendOutboundMessage"
                let title = Self.string(body, "title") ?? "E2E unknown side effect"
                let digest = Self.string(body, "argsDigest")
                    ?? String(repeating: "a", count: 64)
                var spec = ResidentJobSpec(id: id, kind: .agent, origin: .scheduled,
                                           title: title, prompt: "e2e-unknown")
                spec.conversationID = UUID()
                _ = ResidentJobStore.shared.upsert(spec)
                ResidentJobStore.shared.updateCheckpoint(JobCheckpoint(
                    jobID: id, kind: .agent, phase: .unknown, completedSteps: 1,
                    pendingCall: JobCheckpoint.PendingCall(id: callID, name: tool,
                                                           argsDigest: digest),
                    updatedAt: Date(),
                    failureReason: "a tool call was in flight when Desire quit"))
                ResidentJobStore.shared.appendLedger(SideEffectLedgerEntry(
                    callID: callID, tool: tool, argsHash: digest,
                    status: .unknown, updatedAt: Date()))
                return try Self.json(["ok": true, "id": id.uuidString,
                                      "callID": callID,
                                      "state": ResidentJobCoordinator.shared.bridgeState()])
            case ("POST", "/resident/clear"):
                if let raw = Self.string(body, "id"), let id = UUID(uuidString: raw) {
                    ResidentJobStore.shared.removeSpec(id)
                }
                ScheduledWakeController.shared.refresh()
                return try Self.json(["ok": true,
                                      "state": ResidentJobCoordinator.shared.bridgeState()])
            #endif
            case ("POST", "/app/resident"):
                ResidentModeStore.shared.update(
                    startInMenuBar: body["startInMenuBar"] as? Bool,
                    notifyMissedRuns: body["notifyMissedRuns"] as? Bool)
                return try Self.json(ResidentModeStore.shared.bridgeState())
            case ("POST", "/app/resident/login-item"):
                ResidentModeStore.shared.setOpenAtLogin(body["enabled"] as? Bool ?? false)
                return try Self.json(ResidentModeStore.shared.bridgeState())
            case ("POST", "/app/resident/summary"):
                ResidentModeStore.shared.postCatchUpSummaryIfNeeded(force: true)
                return try Self.json(ResidentModeStore.shared.bridgeState())
            case ("GET", "/app/wake"):
                return try Self.json(ScheduledWakeController.shared.bridgeState())
            case ("POST", "/app/wake"):
                if let enabled = body["enabled"] as? Bool {
                    ScheduledWakeController.shared.setEnabled(enabled)
                }
                return try Self.json(ScheduledWakeController.shared.bridgeState())
            case ("POST", "/app/wake/run-due"):
                ScheduledWakeController.shared.runDueNow()
                return try Self.json(ScheduledWakeController.shared.bridgeState())
            case ("POST", "/app/quit"):
                // 优雅退出（与 Cmd+Q 同路径：applicationShouldTerminate → flush）。
                // 测试收尾用，替代 shell 里的 pkill（强杀会丢防抖写盘窗口）。
                // 先归还前台（v0.8.92 件 7）：套件被硬杀、没来得及 release 时，至少在
                // 退出这一刻把用户的应用还回去，而不是任由系统把前台切给别的 Desire。
                _ = FocusLoan.handle("release")
                AppDelegate.requestTerminate()
                return try Self.json(["ok": true, "quitting": true])
            case ("POST", "/ads/stats/clear"):
                AdBlockStatsStore.shared.clear()
                return try Self.json(["ok": true])
            case ("POST", "/media/batch/manage"):
                return try Self.json(Self.batchManage(body: body))
            case ("POST", "/media/batch/config"):
                return try Self.json(Self.setBatchMediaConfig(body: body))
            case ("GET", "/profiles"):
                return try Self.json(Self.profiles())
            case ("GET", "/split"):
                let tm = try tabManager
                var state: [String: Any] = ["selected": tm?.selectedIndex ?? -1]
                if let partner = tm?.splitPartnerIndex {
                    state["partner"] = partner
                } else {
                    state["partner"] = NSNull()
                }
                return try Self.json(state)
            case ("POST", "/split"):
                let tm = try tabManager
                guard let tm else { return try Self.json(["error": "no tab manager"]) }
                guard let index = body["index"] as? Int, tm.tabs.indices.contains(index) else {
                    return try Self.json(["error": "missing/invalid index"])
                }
                tm.setSplitPartner(at: index)
                var result: [String: Any] = ["ok": true]
                if let partner = tm.splitPartnerIndex {
                    result["partner"] = partner
                } else {
                    result["partner"] = NSNull()
                }
                return try Self.json(result)
            case ("POST", "/split/close"):
                try tabManager?.setSplitPartner(at: nil)
                return try Self.json(["ok": true, "partner": NSNull()])
            case ("POST", "/profiles/add"):
                return try Self.json(Self.addProfile(name: Self.string(body, "name") ?? ""))
            case ("GET", "/profiles/active"):
                let tm = try? tabManager
                return try Self.json(["profileDataStore": tm?.profileDataStore != nil ? "custom" : "default"])
            case ("GET", "/sitedata"):
                let scope = SiteDataScope.parse(Self.string(query, "scope") ?? "default") ?? .defaultStore
                let records = await SiteDataManager.records(in: scope.dataStore)
                return try Self.json(["scope": scope.id,
                                      "records": records.map {
                                          ["displayName": $0.displayName, "types": $0.types]
                                      }])
            case ("POST", "/sitedata/remove"):
                let scope = SiteDataScope.parse(Self.string(body, "scope") ?? "default") ?? .defaultStore
                guard let host = Self.string(body, "host"), !host.isEmpty else {
                    return try Self.json(["error": "host required"])
                }
                let removed = await SiteDataManager.removeAll(forHost: host,
                                                              in: scope.dataStore)
                return try Self.json(["ok": true, "scope": scope.id, "removed": removed])
            case ("POST", "/profiles/active"):
                return try Self.json(setActiveProfile(name: Self.string(body, "name") ?? ""))
            case ("POST", "/profiles/remove"):
                return try Self.json(Self.removeProfile(name: Self.string(body, "name") ?? ""))
            case ("GET", "/watches"):
                return try Self.json(Self.listWatches())
            case ("GET", "/watches/history"):
                return try Self.json(Self.watchHistory(name: Self.string(query, "name") ?? ""))
            case ("GET", "/watches/digest"):
                return try Self.json(Self.watchDigest())
            case ("POST", "/watches/digest/config"):
                PageWatchStore.shared.setDigest(
                    enabled: body["enabled"] as? Bool ?? PageWatchStore.shared.digestEnabled,
                    hour: body["hour"] as? Int)
                return try Self.json(Self.watchDigest())
            case ("POST", "/watches/add"):
                return try Self.json(Self.addWatch(
                    name: Self.string(body, "name") ?? "",
                    url: Self.string(body, "url") ?? "",
                    selector: Self.string(body, "selector"),
                    minutes: body["minutes"] as? Int ?? 5,
                    aiAnalysis: body["aiAnalysis"] as? Bool,
                    numericSelector: Self.string(body, "numericSelector"),
                    alertAbove: body["alertAbove"] as? Double,
                    alertBelow: body["alertBelow"] as? Double,
                    actionKind: Self.string(body, "actionKind"),
                    actionValue: Self.string(body, "actionValue"),
                    actionMode: Self.string(body, "actionMode"),
                    dppEventsEnabled: body["dppEventsEnabled"] as? Bool ?? false
                ))
            case ("POST", "/watches/remove"):
                return try Self.json(Self.removeWatch(name: Self.string(body, "name") ?? ""))
            case ("POST", "/watches/enable"):
                return try Self.json(Self.setWatchEnabled(
                    name: Self.string(body, "name") ?? "",
                    enabled: body["enabled"] as? Bool
                ))
            case ("POST", "/watches/check"):
                return try await Self.json(Self.checkWatch(name: Self.string(body, "name") ?? ""))
            case ("POST", "/agent/handoff"):
                // 会话接力（v0.7.25）：把当前投递会话的对话交给另一窗口接管。
                return try Self.json(Self.agentHandoff(window: Self.string(body, "window")))
            case ("POST", "/workspace/search"):
                return try Self.json(Self.workspaceSearch(body: body))
            case ("GET", "/agent/cwd"):
                guard let session = Self.resolveSession(Self.string(query, "window")) else {
                    return try Self.json(["error": "no live agent session"])
                }
                return try Self.json([
                    "ok": true,
                    "path": session.sessionWorkingDirectory?.path ?? NSNull(),
                    "effective": session.effectiveWorkingDirectory.path,
                ])
            case ("POST", "/agent/cwd"):
                guard let session = Self.resolveSession(Self.string(body, "window")) else {
                    return try Self.json(["error": "no live agent session"])
                }
                switch session.changeWorkingDirectory(Self.string(body, "path") ?? "") {
                case .success(let path):
                    return try Self.json(["ok": true, "path": path ?? NSNull(),
                                          "effective": session.effectiveWorkingDirectory.path])
                case .failure(let error):
                    return try Self.json(["error": error.message])
                }
            case ("GET", "/agent/plan"):
                return try Self.json(Self.agentPlanState())
            case ("POST", "/agent/plan/mode"):
                guard let session = Self.resolveSession(Self.string(body, "window")) else {
                    return try Self.json(["error": "no live agent session"])
                }
                let ok = session.setPlanMode(Self.string(body, "mode") ?? "")
                return try Self.json(["ok": ok, "mode": session.planMode,
                                      "once": session.planModeOnce])
            case ("POST", "/agent/plan/resolve"):
                guard let session = Self.resolveSession(Self.string(body, "window")) else {
                    return try Self.json(["error": "no live agent session"])
                }
                guard let raw = Self.string(body, "decision"),
                      let decision = PlanModeCore.Decision(rawValue: raw.lowercased()) else {
                    return try Self.json(["error": "decision must be approve | edit | reject"])
                }
                let steps = PlanModeCore.steps(from: body["steps"])
                session.resolvePlan(decision, editedSteps: decision == .edit ? steps : nil)
                return try Self.json(["ok": true, "decision": decision.rawValue])
            case ("GET", "/agent/windows"):
                return try Self.json(Self.agentWindows())
                        case ("GET", "/agent/tool-catalog"):
                return try Self.json(Self.toolCatalogStats())
            case ("GET", "/agent/tool-stats"):
                return try Self.json(Self.agentToolStats(query))
            case ("POST", "/diag/tool-timeout-probe"):
                #if DEBUG
                let timeout = max(0.5, body["seconds"] as? Double ?? 1)
                let work = max(0.1, body["workSeconds"] as? Double ?? 2)
                let started = Date()
                let result = await BrowserToolProvider.withToolTimeout("probe", seconds: timeout) {
                    try? await Task.sleep(for: .seconds(work))
                    return "done"
                }
                return try Self.json(["ok": true, "result": result,
                                      "elapsed": Date().timeIntervalSince(started)])
                #else
                return try Self.json(["error": "timeout probe is debug-only"])
                #endif
            case ("POST", "/diag/crew/seed"):
                #if DEBUG
                return try Self.json(Self.crewSeed(body))
                #else
                return try Self.json(["error": "crew seed is debug-only"])
                #endif
            case ("POST", "/diag/tool-chain"):
                #if DEBUG
                guard let session = AgentScheduler.shared.deliveryTarget else {
                    return try Self.json(["error": "no live agent session"])
                }
                guard let webView = TabSessionCoordinator.shared.activeTabManager?
                    .selectedTab?.browser.webView else {
                    return try Self.json(["error": "no active tab"])
                }
                let text = await session.toolProvider.runToolChain(body, in: webView)
                return try Self.json(["ok": true, "text": text])
                #else
                return try Self.json(["error": "tool-chain is debug-only"])
                #endif
            case ("POST", "/diag/undo"):
                #if DEBUG
                // 验证"某次编辑是一步撤销"：无障碍树驱动不了 ⌘Z，走窗口的撤销管理器。
                guard let window = NSApp.windows.first(where: {
                    $0.isVisible && ($0.firstResponder?.undoManager?.canUndo ?? false)
                }), let manager = window.firstResponder?.undoManager else {
                    return try Self.json(["ok": false, "error": "nothing to undo"])
                }
                let action = manager.undoActionName
                manager.undo()
                return try Self.json(["ok": true, "action": action])
                #else
                return try Self.json(["error": "undo is debug-only"])
                #endif
            case ("POST", "/diag/pdf-lock"):
                #if DEBUG
                // 密码只进面板草稿，不进日志与回执（与 /pdf/encrypt 同口径）。
                PDFAutomation.setLockDraft(
                    Self.string(body, "password") ?? "",
                    mismatch: body["mismatch"] as? Bool ?? false)
                return try Self.json(["ok": true])
                #else
                return try Self.json(["error": "pdf-lock is debug-only"])
                #endif
            case ("POST", "/diag/save-panel"):
                #if DEBUG
                let raw = Self.string(body, "path") ?? ""
                if raw.isEmpty || raw == "clear" {
                    ExportSavePanel.setAutomationTarget(nil)
                } else {
                    ExportSavePanel.setAutomationTarget(
                        URL(fileURLWithPath: (raw as NSString).expandingTildeInPath))
                }
                return try Self.json(["ok": true])
                #else
                return try Self.json(["error": "save-panel is debug-only"])
                #endif
            case ("POST", "/diag/jobs/seed"):
                #if DEBUG
                let kindRaw = Self.string(body, "kind") ?? "office"
                guard let kind = JobRecord.Kind(rawValue: kindRaw) else {
                    return try Self.json(["error": "unknown kind"])
                }
                let id = JobStore.shared.start(
                    title: Self.string(body, "title") ?? "diag-\(kindRaw)",
                    kind: kind, detail: "seeded by diag")
                if let stateRaw = Self.string(body, "state"),
                   let state = JobRecord.State(rawValue: stateRaw) {
                    JobStore.shared.update(id, state: state)
                }
                return try Self.json(["ok": true, "id": id.uuidString])
                #else
                return try Self.json(["error": "jobs seed is debug-only"])
                #endif
            case ("POST", "/diag/dpp/adapter-fail"):
                #if DEBUG
                guard let name = Self.string(body, "name"), !name.isEmpty else {
                    return try Self.json(["error": "missing name"])
                }
                let count = max(1, min(20, body["count"] as? Int ?? 8))
                for i in 1...count {
                    DPPAdapterStore.shared.reportFailure(
                        adapterName: name, error: "diag failure \(i)")
                }
                return try Self.json(["ok": true,
                                      "health": DPPAdapterStore.shared.health(of: name)])
                #else
                return try Self.json(["error": "adapter fail is debug-only"])
                #endif
            case ("POST", "/diag/jobs/finish"):
                #if DEBUG
                guard let raw = Self.string(body, "id"), let id = UUID(uuidString: raw) else {
                    return try Self.json(["error": "invalid id"])
                }
                let state = Self.string(body, "state")
                    .flatMap(JobRecord.State.init(rawValue:)) ?? .done
                JobStore.shared.finish(id, state: state,
                                       error: Self.string(body, "error"))
                JobEventCenter.shared.recordTerminal(jobID: id)
                return try Self.json(["ok": true])
                #else
                return try Self.json(["error": "jobs finish is debug-only"])
                #endif
            case ("GET", "/diag/tools-section"):
                #if DEBUG
                let defs = BrowserToolProvider.toolDefs + MCPStore.shared.toolDefs
                let section = AgentPromptBuilder.toolsSection(
                    BrowserToolProvider.promptInventory(for: defs))
                return try Self.json(["ok": true, "chars": section.count, "text": section])
                #else
                return try Self.json(["error": "tools-section is debug-only"])
                #endif
            case ("GET", "/diag/list-tools"):
                #if DEBUG
                return try Self.json(["ok": true,
                                      "text": BrowserToolProvider.listToolsTool([
                                        "query": query["query"] ?? "",
                                        "group": query["group"] ?? "",
                                        "limit": Double(query["limit"] ?? "") ?? 15,
                                      ])])
                #else
                return try Self.json(["error": "list-tools is debug-only"])
                #endif
            case ("GET", "/agent/messages"):
                return try Self.json(Self.agentMessages(window: Self.string(query, "window")))
            case ("GET", "/selection/actions"):
                return try Self.json(Self.selectionActionsPayload())
            case ("POST", "/selection/actions"):
                return try Self.json(Self.selectionActionsWrite(body))
            case ("GET", "/agent/variants"):
                return try Self.json(Self.agentVariants(
                    userMessage: Self.string(query, "userMessage"),
                    window: Self.string(query, "window")))
            case ("POST", "/agent/variants/select"):
                return try Self.json(Self.agentSelectVariant(body))
            case ("POST", "/agent/regenerate"):
                return try Self.json(Self.agentRegenerate(window: Self.string(body, "window")))
            case ("GET", "/agent/conversations/json"):
                return try Self.json(Self.agentConversationJSON(id: Self.string(query, "id")))
            case ("POST", "/agent/conversations/import"):
                return try Self.json(Self.importAgentConversationJSON(body))
            case ("GET", "/agent/taint"):
                guard let session = Self.resolveSession(Self.string(query, "window")) else {
                    return try Self.json(["ok": false, "error": "no live agent session"])
                }
                return try Self.json(["ok": true, "taint": session.taintSummary])
            case ("POST", "/agent/taint/clear"):
                guard let session = Self.resolveSession(Self.string(body, "window")) else {
                    return try Self.json(["ok": false, "error": "no live agent session"])
                }
                session.clearTaint()
                return try Self.json(["ok": true, "taint": session.taintSummary])
            case ("POST", "/agent/cost-estimate"):
                guard let session = Self.resolveSession(Self.string(body, "window")) else {
                    return try Self.json(["ok": false, "error": "no live agent session"])
                }
                let draft = Self.string(body, "text") ?? ""
                guard let estimate = session.costPreflight(for: draft) else {
                    return try Self.json(["ok": true, "estimate": NSNull()])
                }
                var payload = estimate.dictionary
                payload["ok"] = true
                return try Self.json(payload)
            case ("POST", "/knowledge/weekly"):
                let days = min(365, max(1, (body["days"] as? Int) ?? 7))
                let target = Self.string(body, "path").flatMap {
                    $0.isEmpty ? nil : URL(fileURLWithPath: $0)
                }
                guard let outcome = await KnowledgeWeeklyDigest.run(days: days, directory: target) else {
                    return try Self.json(["ok": false,
                                          "error": "nothing to summarize (no excerpts in this window)"])
                }
                return try Self.json(["ok": true, "path": outcome.path,
                                      "items": outcome.items, "themes": outcome.themes,
                                      "skipped": outcome.skipped])
            case ("GET", "/review/queue"):
                ReviewQueueStore.shared.sync(with: ExcerptStore.shared.excerpts)
                return try Self.json(ReviewQueueStore.shared.payload())
            case ("POST", "/review/grade"):
                guard let reviewID = UUID(uuidString: Self.string(body, "id") ?? "") else {
                    return try Self.json(["error": "invalid id"])
                }
                ReviewQueueStore.shared.grade(id: reviewID,
                                              remembered: body["remembered"] as? Bool ?? true)
                return try Self.json(ReviewQueueStore.shared.payload())
            case ("POST", "/review/reset"):
                ReviewQueueStore.shared.reset()
                return try Self.json(["ok": true, "total": 0, "due": 0])
            case ("GET", "/peek"):
                return try Self.json(PeekCenter.shared.payload())
            case ("POST", "/peek"):
                let peekAction = Self.string(body, "action") ?? "open"
                switch peekAction {
                case "request":
                    let reason = Self.string(body, "reason") ?? "Agent needs you"
                    _ = PeekCenter.shared.request(reason: reason,
                                                  needsPage: body["needsPage"] as? Bool ?? true)
                case "open":
                    PeekCenter.shared.present()
                case "resolve", "approve":
                    PeekCenter.shared.resolve(completed: true)
                case "dismiss", "deny":
                    PeekCenter.shared.resolve(completed: false)
                case "retry":
                    PeekCenter.shared.retryLastStep()
                default:
                    return try Self.json(["error": "unknown action: \(peekAction)"])
                }
                return try Self.json(PeekCenter.shared.payload())
            case ("POST", "/page/read-ephemeral"):
                guard let target = Self.string(body, "url"), !target.isEmpty else {
                    return try Self.json(["error": "missing url"])
                }
                let cap = min(50_000, max(500, (body["maxChars"] as? Int) ?? 12_000))
                guard let read = await URLReader.read(url: target, maxChars: cap,
                                                     includeLinks: false, ephemeral: true) else {
                    return try Self.json(["error": "read failed"])
                }
                return try Self.json([
                    "title": read.title, "url": read.finalURL,
                    "chars": read.text.count, "truncated": read.truncated,
                    "text": String(read.text.prefix(cap)),
                ])
            case ("GET", "/history/insights"):
                let entries = AppState.live?.historyStore.entries ?? []
                let insights = HistoryInsightsBuilder.build(from: entries)
                return try Self.json([
                    "totalVisits": insights.totalVisits,
                    "uniqueSites": insights.uniqueSites,
                    "topSites": insights.topSites.map {
                        ["host": $0.host, "visits": $0.visits]
                    },
                    "hourly": insights.hourly,
                    "lastSevenDays": insights.lastSevenDays,
                ])
            case ("GET", "/site-data"):
                let store = Self.siteDataStore(named: Self.string(query, "container"))
                let records = await SiteDataManager.records(in: store)
                return try Self.json([
                    "count": records.count,
                    "records": records.map { ["displayName": $0.displayName, "types": $0.types] },
                ])
            case ("POST", "/site-data/remove"):
                guard let name = Self.string(body, "displayName"), !name.isEmpty else {
                    return try Self.json(["error": "missing displayName"])
                }
                let types = body["types"] as? [String]
                let store = Self.siteDataStore(named: Self.string(body, "container"))
                let removed = await SiteDataManager.remove(name, types: types, in: store)
                return try Self.json(["ok": removed > 0, "removedTypes": removed])
            case ("POST", "/cookies/seed"):
                let name = Self.string(body, "name") ?? "Agent"
                let container = ContainerStore.shared.containers.first(where: { $0.name == name })
                    ?? ContainerStore.shared.addContainer(name: name)
                let copied = await CookieSeeder.seed(into: container.id)
                return try Self.json(["ok": true, "container": name,
                                      "containerId": container.id.uuidString,
                                      "cookies": copied])
            case ("POST", "/containers/remove"):
                let name = Self.string(body, "name") ?? ""
                guard let container = ContainerStore.shared.containers.first(where: { $0.name == name }) else {
                    return try Self.json(["error": "no such container"])
                }
                await ContainerStore.shared.purgeData(for: container.id)
                ContainerStore.shared.removeContainer(container.id)
                return try Self.json(["ok": true, "removed": name])
            case ("GET", "/diag/windows"):
                return try Self.json(Self.diagWindows())
            case ("GET", "/app/mode"):
                return try Self.json(AppModeStore.shared.payload())
            case ("POST", "/app/mode"):
                let rawMode = Self.string(body, "mode") ?? ""
                guard let requested = AppUsageMode(rawValue: rawMode) else {
                    return try Self.json(["error": "unknown mode: \(rawMode)"])
                }
                AppModeCoordinator.apply(requested)
                return try Self.json(AppModeStore.shared.payload())
            case ("GET", "/agent/gaps"):
                return try Self.json(AgentGapStore.shared.payload())
            case ("POST", "/agent/gaps"):
                let gap = AgentGapStore.shared.add(
                    capability: Self.string(body, "capability") ?? "",
                    blocked: Self.string(body, "blocked") ?? "",
                    workaround: Self.string(body, "workaround") ?? "",
                    severity: Self.string(body, "severity") ?? "friction",
                    context: Self.string(body, "context") ?? "",
                    conversationID: AgentScheduler.shared.deliveryTarget?.conversationId)
                var payload = AgentGapStore.shared.payload()
                payload["ok"] = gap != nil
                return try Self.json(payload)
            case ("POST", "/agent/gaps/clear"):
                AgentGapStore.shared.clear()
                return try Self.json(["ok": true, "count": 0])
            case ("GET", "/agent/report"):
                return try Self.json(Self.agentWorkReport(
                    conversation: Self.string(query, "conversation"),
                    limit: Int(Self.string(query, "limit") ?? "") ?? 20))
            case ("POST", "/agent/report/export"):
                return try Self.json(Self.exportWorkReport(path: Self.string(body, "path")))
            case ("GET", "/update"):
                var update = UpdateChecker.shared.bridgeState()
                update["launchHealth"] = LaunchHealthStore.shared.bridgeState()
                return try Self.json(update)
            case ("GET", "/update/launch-health"):
                return try Self.json(LaunchHealthStore.shared.bridgeState())
            case ("POST", "/update/launch-health/simulate"):
                let count = (body["count"] as? Int) ?? (body["count"] as? NSNumber)?.intValue ?? 0
                LaunchHealthStore.shared.simulate(
                    count: count, hasBackup: body["hasBackup"] as? Bool)
                return try Self.json(LaunchHealthStore.shared.bridgeState())
            case ("POST", "/update/check"):
                UpdateChecker.shared.startCheck()
                return try Self.json(["ok": true, "checking": UpdateChecker.shared.isChecking])
            case ("POST", "/update/channel"):
                let raw = (Self.string(body, "channel") ?? "").lowercased()
                guard let channel = UpdateChannel(rawValue: raw) else {
                    return try Self.json(["error": "channel must be stable or beta"])
                }
                UpdateChecker.shared.setChannel(channel)
                return try Self.json(["ok": true, "channel": channel.rawValue,
                                      "checking": UpdateChecker.shared.isChecking])
            case ("POST", "/update/dismiss"):
                UpdateChecker.shared.dismissBanner()
                return try Self.json(["ok": true, "dismissedTag": UpdateChecker.shared.dismissedTag ?? ""])
            case ("POST", "/update/install"):
                UpdateChecker.shared.startCheckThenInstall()
                return try Self.json(["ok": true, "started": true])
            case ("POST", "/update/rollback"):
                let outcome = await UpdateChecker.shared.restorePreviousVersion(
                    dryRun: body["dryRun"] as? Bool ?? false)
                var payload: [String: Any] = ["ok": outcome.ok, "message": outcome.message]
                if let version = outcome.version { payload["version"] = version }
                payload["rollback"] = UpdateChecker.shared.bridgeState()["rollback"] ?? [:]
                return try Self.json(payload)
            case ("GET", "/agent/actions"):
                return try Self.json(Self.agentActions(
                    limit: Int(Self.string(query, "limit") ?? "") ?? 50))
            case ("POST", "/agent/actions/undo"):
                return try Self.json(await Self.undoAgentAction(
                    id: Self.string(body, "id") ?? ""))
            case ("POST", "/agent/actions/clear"):
                AgentActionStore.shared.clear()
                return try Self.json(["ok": true])
            case ("POST", "/agent/new"):
                // 开新会话（面板"新对话"按钮同路径：store.clear()——旧会话
                // 文件不动）。E2E/自动化从这里拿干净的会话。
                guard let session = Self.resolveSession(Self.string(body, "window")) else {
                    return try Self.json(["error": "no live agent session"])
                }
                session.clear()
                return try Self.json(["ok": true])
            case ("POST", "/agent/resume"):
                // 检查点恢复：继续被打断的回合 / 放弃（清标志）。
                let action = Self.string(body, "action") ?? "resume"
                guard let session = Self.resolveSession(Self.string(body, "window")) else {
                    return try Self.json(["error": "no live agent session"])
                }
                switch action {
                case "resume":
                    let ok = session.resumeInterruptedTurn()
                    return try Self.json(["ok": ok, "busy": session.isProcessing,
                                          "hasInterruptedTurn": session.hasInterruptedTurn,
                                          // 工具级续跑（v0.8.25）：计划/实际重放的调用数
                                          "pendingToolCalls": session.lastResumePendingCount,
                                          "replayableToolCalls": session.lastResumeReplayableCount,
                                          "replayedToolCalls": session.lastResumeReplayedCount])
                case "discard":
                    session.discardInterruptedTurn()
                    return try Self.json(["ok": true, "hasInterruptedTurn": session.hasInterruptedTurn])
                default:
                    return try Self.json(["error": "action must be resume or discard"])
                }
            case ("POST", "/agent/rerun-step"):
                // 轨迹页"只重跑这一步"（v0.8.25）：原始参数来自内存会话，
                // 不是一个新回合；continue=true 时顺带续跑模型。
                guard let session = Self.resolveSession(Self.string(body, "window")) else {
                    return try Self.json(["error": "no live agent session"])
                }
                guard let callId = Self.string(body, "callId"), !callId.isEmpty else {
                    return try Self.json(["error": "callId required"])
                }
                let continued = body["continue"] as? Bool ?? false
                let rerunResult = await session.rerunToolCall(id: callId, continueTurn: continued)
                return try Self.json([
                    "ok": rerunResult != nil,
                    "continued": continued && rerunResult != nil,
                    "result": rerunResult.map { String($0.prefix(2000)) } ?? "",
                ])
            case ("POST", "/agent/open"):
                // 装载指定会话到活跃 Agent 面板（强杀后恢复：中断的会话未必是
                // 面板自动还原的那个，先 open 再 resume）。
                guard let session = Self.resolveSession(Self.string(body, "window")) else {
                    return try Self.json(["error": "no live agent session"])
                }
                guard let idString = Self.string(body, "conversationId"),
                      let id = UUID(uuidString: idString) else {
                    return try Self.json(["error": "conversationId required"])
                }
                session.loadConversation(id)
                return try Self.json([
                    "ok": true,
                    "messages": session.messages.count,
                    "hasInterruptedTurn": session.hasInterruptedTurn,
                ])
            case ("GET", "/ads/rules"):
                return try Self.json(Self.adRules(host: Self.string(body, "host") ?? Self.string(query, "host")))
            case ("POST", "/ads/rules/clear"):
                return try Self.json(Self.adRulesClear(host: Self.string(body, "host")))
            case ("GET", "/ads/candidates"):
                return try await Self.json(Self.adCandidates(index: Self.index(query)))
            case ("POST", "/ads/block"):
                return try await Self.json(Self.adBlock(
                    selectors: (body["selectors"] as? [String]) ?? [],
                    urlPattern: Self.string(body, "urlPattern"),
                    requests: (body["requests"] as? [String]) ?? [],
                    index: Self.index(body)
                ))
            case ("GET", "/safebrowsing"):
                return try Self.json(SafeBrowsingStore.shared.bridgeStatus())
            case ("POST", "/safebrowsing"):
                let status = await Self.safeBrowsingAction(body)
                return try Self.json(status)
            case ("GET", "/filters"):
                return try Self.json(Self.filterLists())
            case ("GET", "/filters/manifest"):
                return try Self.json(Self.filterListManifestExport())
            case ("POST", "/filters/manifest"):
                return try Self.json(await Self.filterListManifest(body: body))
            case ("POST", "/filters/custom"):
                return try Self.json(await Self.filterListsCustomAdd(body: body))
            case ("POST", "/filters/custom/remove"):
                return try Self.json(await Self.filterListsCustomRemove(id: Self.string(body, "id") ?? ""))
            case ("POST", "/filters/toggle"):
                return try Self.json(Self.filterListsToggle(
                    id: Self.string(body, "id") ?? "",
                    enabled: (body["enabled"] as? Bool) ?? false
                ))
            case ("POST", "/filters/probe"):
                if let regexes = body["regexes"] as? [String] {
                    return try await Self.json(Self.filterProbeRegexes(regexes))
                }
                return try await Self.json(Self.filterProbe(
                    abp: Self.string(body, "abp") ?? "",
                    includeHiding: (body["includeHiding"] as? Bool) ?? true
                ))
            case ("POST", "/filters/refresh"):
                return try Self.json(Self.filterListsRefresh(
                    id: Self.string(body, "id"),
                    force: (body["force"] as? Bool) ?? true
                ))
            case ("GET", "/toolbox/catalog"):
                return try Self.json(Self.toolboxCatalog())
            case ("POST", "/toolbox/run"):
                let tool = Self.string(body, "tool") ?? ""
                let raw = (body["args"] as? [String: Any]) ?? [:]
                var toolArguments: [String: String] = [:]
                for (key, value) in raw {
                    toolArguments[key] = value as? String ?? "\(value)"
                }
                let output = ToolboxRuntimeCore.run(tool: tool, args: toolArguments)
                return try Self.json(["tool": tool, "ok": output.ok, "text": output.text])
            case ("GET", "/media/exports"):
                return try Self.json(Self.mediaExports())
            case ("GET", "/media/probe"):
                // 下载方式探测（只读）：流的形态 → 会走哪个引擎及原因；开头分片的实测速度与预计耗时。
                guard let urlString = Self.string(query, "url"), let url = URL(string: urlString),
                      url.scheme == "http" || url.scheme == "https" else {
                    return try Self.json(["error": "missing or invalid url"])
                }
                let referer = Self.string(query, "referer").flatMap { URL(string: $0) }
                let historyHost = (referer ?? url).host
                let siteHistory = DownloadHistory.derive(from: BatchMediaExportStore.shared.batches)
                    .sites.first { $0.host == historyHost }?.hint
                let report = await MediaExporter.probe(
                    url: url,
                    referer: referer,
                    userAgent: nil,
                    connections: min(max(Int(Self.string(query, "connections") ?? "") ?? MediaExporter.defaultConnections, 1),
                                      MediaExporter.connectionBudget),
                    siteHistory: siteHistory)
                return try Self.json(Self.mediaProbe(report))
            case ("POST", "/media/exports/cancel"):
                return try Self.json(Self.mediaExportCancel(id: Self.string(body, "id") ?? ""))
            case ("POST", "/agent/directive"):
                // 会话级临时指令（可指定目标窗口，缺省 = 最新注册的活会话）：
                // 设置/清除（text 空串=清除）。E2E：设置 → 发消息 → 抓 system 断言。
                guard let session = Self.resolveSession(Self.string(body, "window")) else {
                    return try Self.json(["error": "no live agent session"])
                }
                session.setSessionDirective(Self.string(body, "text"))
                return try Self.json(["ok": true,
                                      "directive": session.activeDirective ?? ""])
            case ("POST", "/agent/note"):
                return try Self.json(Self.agentNote(
                    text: Self.string(body, "text") ?? "",
                    window: Self.string(body, "window")
                ))
            case ("GET", "/agent/guard"):
                guard let preference = AppState.live?.aiPreference else {
                    return try Self.json(["error": "preference unavailable"])
                }
                return try Self.json(["ok": true, "enabled": preference.guardReview])
            case ("POST", "/agent/guard"):
                guard let preference = AppState.live?.aiPreference else {
                    return try Self.json(["error": "preference unavailable"])
                }
                if let enabled = body["enabled"] as? Bool {
                    preference.guardReview = enabled
                }
                return try Self.json(["ok": true, "enabled": preference.guardReview])
            case ("POST", "/agent/guard/check"):
                // 离线跑一次 AI 动作复查（E2E/调试）：不经过 gate、不动回合。
                // 规则来源显式给（identity/rules/directive），模型走偏好档案。
                guard let preference = AppState.live?.aiPreference else {
                    return try Self.json(["error": "preference unavailable"])
                }
                guard let tool = Self.string(body, "tool"), !tool.isEmpty else {
                    return try Self.json(["error": "missing tool"])
                }
                let argsJSON: String
                if let raw = Self.string(body, "arguments"), !raw.isEmpty {
                    argsJSON = raw
                } else if let obj = body["arguments"], !(obj is NSNull),
                          let data = try? JSONSerialization.data(withJSONObject: obj) {
                    argsJSON = String(data: data, encoding: .utf8) ?? "{}"
                } else {
                    argsJSON = "{}"
                }
                let input = AgentGuard.Input(
                    toolName: tool,
                    argumentsJSON: argsJSON,
                    identity: Self.string(body, "identity") ?? "",
                    outputRules: (body["rules"] as? [String]) ?? [],
                    sessionDirective: Self.string(body, "directive"))
                // 与真实 gate 路径同源：走旁路档案（无则跟随对话模型），
                // E2E 才能只动 bypass-profile 不碰主配置。
                let prefs = preference.bypassPreferences() ?? preference
                let verdict = await GuardReviewer.review(preference: prefs, input: input)
                switch verdict {
                case .allow:
                    return try Self.json(["ok": true, "verdict": "allow"])
                case .flag(let reason):
                    return try Self.json(["ok": true, "verdict": "flag", "reason": reason])
                case .unsure:
                    return try Self.json(["ok": true, "verdict": "unsure"])
                }
            case ("GET", "/agent/doctor"):
                // 自诊断：逐项体检，桥与设置页同源。
                let report = await AgentDoctor.run()
                return try Self.json([
                    "ok": true,
                    "allOk": report.ok,
                    "passed": report.passed,
                    "total": report.checks.count,
                    "checks": report.checks.map { check -> [String: Any] in
                        var row: [String: Any] = ["id": check.id, "name": check.name,
                                                  "ok": check.ok, "detail": check.detail]
                        row["fix"] = check.fix?.rawValue ?? NSNull()
                        return row
                    },
                ])
            case ("POST", "/agent/doctor/fix"):
                guard let raw = Self.string(body, "action"),
                      let fix = AgentDoctor.Fix(rawValue: raw) else {
                    return try Self.json(["error": "action must be retestEndpoint|clearSpills|clearTranslationCache|recalibrate|openNotificationSettings|openStorage"])
                }
                return try Self.json(["ok": true, "action": raw,
                                      "message": await AgentDoctor.applyFix(fix)])
            case ("GET", "/containers"):
                // 容器列表（E2E/远程可观测；含子代理临时容器）。
                return try Self.json([
                    "ok": true,
                    "containers": ContainerStore.shared.containers.map { [
                        "id": $0.id.uuidString, "name": $0.name,
                    ] },
                ])
            case ("GET", "/agent/modes"):
                // Agent 模式清单 + 各活窗口的绑定。
                let rosterModes = AgentScheduler.shared.liveSessions()
                var modeBindings: [String: String] = [:]
                for entry in rosterModes {
                    if let m = entry.store?.effectiveMode { modeBindings[entry.id.uuidString] = m.rawValue }
                }
                return try Self.json([
                    "ok": true,
                    "modes": AgentMode.allCases.map { [
                        "id": $0.rawValue, "name": $0.displayName,
                        "excluded": Array($0.excludedTools).sorted(),
                    ] },
                    "bindings": modeBindings,
                ])
            case ("GET", "/agent/roster"):
                // 多 Agent 名册：人设清单 + 各活窗口的绑定。
                let roster = AgentRosterStore.shared
                var bindings: [String: String] = [:]
                for entry in AgentScheduler.shared.liveSessions() {
                    guard let pid = roster.binding(for: entry.id) else { continue }
                    bindings[entry.id.uuidString] = pid.uuidString
                }
                return try Self.json([
                    "ok": true,
                    "personas": roster.personas.map { [
                        "id": $0.id.uuidString, "name": $0.name, "tone": $0.tone,
                    ] },
                    "bindings": bindings,
                ])
            case ("POST", "/agent/roster"):
                // action=add {name, tone} | remove {id} | bind {window, persona?}
                // （persona 省略 = 解绑，回落全局默认人设）。
                let roster = AgentRosterStore.shared
                switch Self.string(body, "action") ?? "" {
                case "add":
                    guard let persona = roster.add(
                        name: Self.string(body, "name") ?? "",
                        tone: Self.string(body, "tone") ?? "") else {
                        return try Self.json(["error": "missing name"])
                    }
                    return try Self.json(["ok": true, "id": persona.id.uuidString])
                case "remove":
                    guard let id = UUID(uuidString: Self.string(body, "id") ?? "") else {
                        return try Self.json(["error": "missing id"])
                    }
                    roster.remove(id: id)
                    return try Self.json(["ok": true])
                case "bind":
                    guard let session = Self.resolveSession(Self.string(body, "window")),
                          let registryID = session.registryID else {
                        return try Self.json(["error": "no live agent session"])
                    }
                    let personaID = Self.string(body, "persona").flatMap(UUID.init(uuidString:))
                    roster.bind(personaID: personaID, to: registryID)
                    return try Self.json([
                        "ok": true,
                        "window": registryID.uuidString,
                        "persona": personaID?.uuidString ?? "",
                    ])
                case "set-mode":
                    // 每窗口模式绑定：mode 省略 = 标准模式。
                    guard let session = Self.resolveSession(Self.string(body, "window")) else {
                        return try Self.json(["error": "no live agent session"])
                    }
                    let modeRaw = Self.string(body, "mode") ?? AgentMode.standard.rawValue
                    guard let mode = AgentMode(rawValue: modeRaw) else {
                        return try Self.json(["error": "unknown mode; valid: \(AgentMode.allCases.map(\.rawValue).joined(separator: "/"))"])
                    }
                    session.modeBinding = mode
                    return try Self.json(["ok": true, "mode": mode.rawValue])
                case "bind-model":
                    // 每窗口模型路由：profile 省略 = 跟随全局活动档案。
                    guard let session = Self.resolveSession(Self.string(body, "window")),
                          let registryID = session.registryID else {
                        return try Self.json(["error": "no live agent session"])
                    }
                    let pref = AppState.live?.aiPreference
                    if let raw = Self.string(body, "profile") {
                        guard let pid = UUID(uuidString: raw),
                              pref?.profiles.contains(where: { $0.id == pid }) == true else {
                            return try Self.json(["error": "unknown profile id"])
                        }
                        session.modelProfileID = pid
                        return try Self.json(["ok": true, "window": registryID.uuidString,
                                              "model": session.modelProfileName ?? ""])
                    }
                    session.modelProfileID = nil
                    return try Self.json(["ok": true, "window": registryID.uuidString, "model": ""])
                default:
                    return try Self.json(["error": "action must be add|remove|bind"])
                }
            case ("GET", "/agent/heartbeat"):
                let heartbeat = HeartbeatStore.shared
                var payload: [String: Any] = [
                    "ok": true,
                    "enabled": heartbeat.isEnabled,
                    "intervalMinutes": heartbeat.intervalMinutes,
                    "checklist": heartbeat.checklist,
                    "autoHandle": heartbeat.autoHandle,
                    "isBeating": heartbeat.isBeating,
                ]
                if let last = heartbeat.lastBeatAt { payload["lastBeatAt"] = last.timeIntervalSince1970 }
                if let result = heartbeat.lastResult { payload["lastResult"] = result }
                return try Self.json(payload)
            case ("POST", "/agent/heartbeat"):
                let heartbeat = HeartbeatStore.shared
                if let v = body["enabled"] as? Bool { heartbeat.isEnabled = v }
                if let v = body["intervalMinutes"] as? Int {
                    heartbeat.intervalMinutes = v
                }
                if let v = Self.string(body, "checklist") { heartbeat.checklist = v }
                if let v = body["autoHandle"] as? Bool { heartbeat.autoHandle = v }
                return try Self.json([
                    "ok": true,
                    "enabled": heartbeat.isEnabled,
                    "intervalMinutes": heartbeat.intervalMinutes,
                    "autoHandle": heartbeat.autoHandle,
                ])
            case ("POST", "/agent/heartbeat/fire"):
                // 立即跑一拍（E2E/调试）：绕过间隔与免打扰，决策与通知结果原样返回。
                let result = await HeartbeatStore.shared.beatNow()
                return try Self.json([
                    "ok": true,
                    "decision": result.decision,
                    "message": result.message,
                    "notified": result.notified,
                    "signals": result.signals,
                ])
            case ("GET", "/agent/hooks"):
                let hooks = AgentHooksStore.shared
                return try Self.json([
                    "ok": true,
                    "enabled": hooks.isEnabled,
                    "files": hooks.files.map { [
                        "name": $0.id,
                        "enabled": $0.isEnabled,
                        "error": $0.hasError ?? "",
                    ] },
                ])
            case ("POST", "/agent/hooks"):
                let hooks = AgentHooksStore.shared
                if let v = body["enabled"] as? Bool { hooks.isEnabled = v }
                return try Self.json(["ok": true, "enabled": hooks.isEnabled])
            case ("POST", "/agent/hooks/reload"):
                AgentHooksStore.shared.load()
                return try Self.json(["ok": true, "files": AgentHooksStore.shared.files.map(\.id)])
            case ("GET", "/agent/prompt"):
                return try Self.json(Self.pendingPrompt())
            case ("POST", "/agent/prompt/answer"):
                return try Self.json(Self.answerPendingPrompt(text: Self.string(body, "text") ?? ""))
            case ("POST", "/agent/pin"):
                guard let raw = Self.string(body, "id"), let uuid = UUID(uuidString: raw) else {
                    return try Self.json(["error": "missing or invalid id"])
                }
                let pinned = body["pinned"] as? Bool ?? true
                let store = AppState.live?.conversationStore ?? ConversationStore()
                let ok = store.setPinned(pinned, conversationID: uuid)
                return try Self.json(["ok": ok, "id": uuid.uuidString, "pinned": pinned])
            case ("POST", "/conversations/delete"):
                return try Self.json(Self.deleteConversations(body))
            case ("GET", "/conversations/trash"):
                return try Self.json(Self.listTrashedConversations())
            case ("POST", "/conversations/trash"):
                return try Self.json(Self.trashConversations(body))
            case ("POST", "/conversations/restore"):
                return try Self.json(Self.restoreConversations(body))
            case ("POST", "/conversations/purge"):
                return try Self.json(Self.purgeConversations(body))
            case ("POST", "/agent/feedback"):
                return try Self.json(Self.setAgentFeedback(
                    messageId: Self.string(body, "messageId") ?? "",
                    vote: Self.string(body, "vote") ?? ""))
            case ("POST", "/agent/cancel"):
                return try Self.json(Self.agentCancel(window: Self.string(body, "window")))
            case ("POST", "/agent/send"):
                // 文件附件（v0.9.19 ②-1）：["路径"] 或 [{"path": …}]，工作区相对或绝对。
                var paths: [String] = []
                if let list = body["attachments"] as? [String] {
                    paths = list
                } else if let rows = body["attachments"] as? [[String: Any]] {
                    paths = rows.compactMap { $0["path"] as? String }
                }
                var quote: QuotedMessage? = nil
                if let row = body["quote"] as? [String: Any],
                   let excerpt = row["excerpt"] as? String,
                   !excerpt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    quote = QuotedMessage(
                        messageID: (row["messageId"] as? String).flatMap(UUID.init(uuidString:))
                            ?? UUID(),
                        role: (row["role"] as? String) ?? "assistant",
                        excerpt: excerpt)
                }
                return try Self.json(await Self.agentSend(
                    Self.string(body, "text"),
                    window: Self.string(body, "window"),
                    attachmentPaths: paths,
                    recordHistory: (body["recordHistory"] as? Bool) ?? false,
                    quote: quote
                ))
            case ("GET", "/agent/crew"):
                let c = AgentCrewStore.shared.crew
                guard let c else { return try Self.json(["crew": NSNull()]) }
                let tasks: [[String: Any]] = c.tasks.map { t in
                    var row: [String: Any] = [
                        "index": t.index,
                        "state": t.state.rawValue,
                        "instruction": t.instruction,
                    ]
                    if let url = t.url { row["url"] = url }
                    if let tabID = t.tabID { row["tabId"] = tabID.uuidString }
                    if let persona = t.personaName { row["persona"] = persona }
                    if let tone = t.personaTone { row["personaTone"] = tone }
                    if let model = t.modelOverride { row["modelOverride"] = model }
                    if let model = t.model { row["model"] = model }
                    if let r = t.result { row["result"] = String(r.prefix(2000)) }
                    return row
                }
                return try Self.json([
                    "crew": [
                        "objective": c.objective,
                        "settled": c.isSettled,
                        "done": c.completedCount,
                        "failed": c.failedCount,
                        "tasks": tasks,
                    ] as [String: Any],
                ])
            case ("POST", "/agent/crew-dispatch"):
                let objective = Self.string(body, "objective") ?? "research task"
                let raw = body["tasks"] as? [[String: Any]] ?? []
                let roster = AgentRosterStore.shared.personas.map {
                    AgentRoleCore.Persona(id: $0.id, name: $0.name, tone: $0.tone)
                }
                var tasks: [AgentCrewStore.TaskSpec] = []
                for (i, t) in raw.enumerated() {
                    let persona: AgentRoleCore.Persona?
                    switch AgentRoleCore.resolvePersona(t["persona"] as? String, roster: roster) {
                    case .success(let resolved): persona = resolved
                    case .failure(let error):
                        return try Self.json(["error": "tasks[\(i)]: \(error.message)"])
                    }
                    let model: String?
                    switch AgentRoleCore.validateModel(t["model"] as? String) {
                    case .success(let resolved): model = resolved
                    case .failure(let error):
                        return try Self.json(["error": "tasks[\(i)]: \(error.message)"])
                    }
                    tasks.append(AgentCrewStore.TaskSpec(
                        url: t["url"] as? String,
                        instruction: t["instruction"] as? String ?? "",
                        dependsOn: t["dependsOn"] as? Int,
                        persona: persona, model: model))
                }
                guard let app = AppState.live, let tm = try tabManager else {
                    return try Self.json(["error": "app/tab manager not ready"])
                }
                let surface = WindowToolSurface(app: app, tabManager: tm)
                let isolated = body["isolated"] as? Bool ?? false
                return try Self.json(["result": AgentCrewStore.shared.dispatch(
                    objective: objective, tasks: tasks, surface: surface, isolated: isolated,
                    windowMode: (body["windowMode"] as? Bool) ?? false)])
            case ("POST", "/agent/crew/cancel"):
                if let idx = body["index"] as? Int {
                    return try Self.json(["ok": true, "result": AgentCrewStore.shared.cancel(taskIndex: idx)])
                }
                AgentCrewStore.shared.cancelAll()
                return try Self.json(["ok": true])
            case ("GET", "/purchases"):
                return try Self.json(Self.purchasesPayload())
            case ("GET", "/purchases/intent"):
                return try Self.json(await Self.purchaseIntentPayload())
            case ("POST", "/purchases/policy"):
                return try Self.json(Self.updatePurchasePolicy(body))
            case ("POST", "/purchases/check"):
                return try Self.json(Self.checkPurchase(body))
            case ("POST", "/purchases/clear"):
                return try Self.json(Self.clearPurchases(body))
            case ("GET", "/purchases/ordinary"):
                return try Self.json(Self.ordinaryCheckoutPayload())
            case ("POST", "/purchases/ordinary"):
                return try Self.json(Self.updateOrdinaryCheckout(body))
            case ("POST", "/purchases/detect"):
                return try Self.json(await Self.detectOrdinaryCheckout(body))
            case ("GET", "/outbound"):
                return try Self.json(Self.outboundPayload())
            case ("POST", "/outbound/policy"):
                return try Self.json(Self.updateOutboundPolicy(body))
            case ("POST", "/outbound/check"):
                return try Self.json(Self.checkOutbound(body))
            case ("POST", "/outbound/clear"):
                return try Self.json(Self.clearOutbound(body))
            case ("GET", "/agent/tasks"):
                return try Self.json(Self.agentTasks())
            case ("POST", "/agent/tasks/forecast"):
                guard let name = Self.string(body, "name"),
                      AgentScheduler.shared.tasks.contains(where: { $0.name == name }) else {
                    return try Self.json(["ok": false, "error": "unknown task"])
                }
                guard let preference = AppState.live?.aiPreference else {
                    return try Self.json(["ok": false, "error": "agent preferences not ready"])
                }
                let task = AgentScheduler.shared.tasks.first(where: { $0.name == name })
                guard let forecast = AgentScheduler.shared.forecast(
                    for: name, prices: preference.modelPrices,
                    budget: task?.dailyTokenBudget) else {
                    return try Self.json(["ok": true, "available": false])
                }
                var payload = Self.forecastDict(forecast)
                payload["ok"] = true
                payload["available"] = true
                return try Self.json(payload)
            case ("GET", "/agent/tasks/calendar"):
                return try Self.json(Self.agentTasksCalendar(
                    from: Self.string(query, "from"),
                    to: Self.string(query, "to"),
                    count: Int(query["count"] ?? "") ?? 5))
            case ("POST", "/agent/tasks/create"):
                return try Self.json(Self.createAgentTask(
                    name: Self.string(body, "name") ?? "",
                    prompt: Self.string(body, "prompt") ?? "",
                    minutes: body["minutes"] as? Int,
                    hour: body["hour"] as? Int,
                    minute: body["minute"] as? Int,
                    weekday: body["weekday"] as? Int,
                    lastFiredAt: Self.string(body, "lastFiredAt"),
                    retries: body["retries"] as? Int,
                    window: Self.string(body, "window"),
                    jobTemplate: Self.string(body, "jobTemplate"),
                    builtin: Self.string(body, "builtin"),
                    dailyTokenBudget: body["dailyTokenBudget"] as? Int,
                    contextPackIDs: body["contextPackIDs"] as? [String],
                    trigger: body["trigger"] as? [String: Any],
                    timeZone: Self.string(body, "timeZone"),
                    monthlyDay: body["monthlyDay"] as? Int,
                    onceAt: Self.string(body, "onceAt"),
                    dependsOn: body["dependsOn"] as? [String]
                ))
            case ("POST", "/agent/tasks/conditions/test"):
                return try Self.json(Self.taskConditionsTest(body: body))
            case ("POST", "/agent/tasks/conditions"):
                return try Self.json(Self.taskConditionsSet(body: body))
            case ("GET", "/agent/tasks/triggers"):
                let webhookServer = WebhookTriggerServer.shared
                var webhookState: [String: Any] = ["listening": webhookServer.listening]
                if let port = webhookServer.port { webhookState["port"] = Int(port) }
                if let error = webhookServer.error { webhookState["error"] = error }
                return try Self.json(["ok": true, "triggers": TaskTriggerCenter.shared.summary,
                                      "webhook": webhookState])
            case ("POST", "/agent/tasks/webhook/signing"):
                return try Self.json(Self.webhookSigningAction(body))
            case ("POST", "/agent/tasks/webhook/rotate"):
                guard let name = Self.string(body, "name"), !name.isEmpty,
                      let task = AgentScheduler.shared.tasks.first(where: {
                          $0.name.lowercased() == name.lowercased()
                      }) else {
                    return try Self.json(["ok": false, "error": "no such task"])
                }
                guard var trigger = task.trigger, trigger.kind == .webhook else {
                    return try Self.json(["ok": false, "error": "task has no webhook trigger"])
                }
                let token = WebhookTriggerCore.newToken()
                trigger.token = token
                AgentScheduler.shared.setTrigger(trigger, for: task.id)
                return try Self.json(["ok": true, "name": task.name, "token": token,
                                      "webhookURL": WebhookTriggerServer.shared.url(for: token) ?? ""])
            case ("POST", "/agent/tasks/timezone"):
                guard let name = Self.string(body, "name"), !name.isEmpty,
                      let raw = Self.string(body, "timeZone") else {
                    return try Self.json(["error": "missing name/timeZone"])
                }
                guard let task = AgentScheduler.shared.tasks.first(where: {
                    $0.name.lowercased() == name.lowercased()
                }) else {
                    return try Self.json(["error": "no such task"])
                }
                let resolved = TaskCalendar.resolvedTimeZone(raw)
                AgentScheduler.shared.setTimeZone(raw.isEmpty ? nil : raw, for: task.id)
                return try Self.json(["ok": true, "name": name,
                                      "timeZone": resolved.identifier,
                                      "valid": resolved.valid])
            case ("POST", "/agent/tasks/dependencies"):
                guard let name = Self.string(body, "name"), !name.isEmpty else {
                    return try Self.json(["error": "missing name"])
                }
                let deps = body["dependsOn"] as? [String] ?? []
                let result = AgentScheduler.shared.setDependencies(from: name, to: deps)
                if result.hasPrefix("Error:") {
                    return try Self.json(["error": String(result.dropFirst("Error: ".count))])
                }
                return try Self.json(["ok": true, "name": name,
                                      "dependsOn": AgentScheduler.shared.dependencies(of: name),
                                      "result": result])
            case ("POST", "/agent/tasks/runs/seed"):
                // E2E/调试（v0.9.23 ④-2）：追加一条运行记录驱动 DAG 判定（不投递）。
                guard let name = Self.string(body, "name"), !name.isEmpty else {
                    return try Self.json(["error": "missing name"])
                }
                let success = body["success"] as? Bool
                let status = Self.string(body, "status")
                    ?? (success == true ? "success" : success == false ? "failed" : "delivered")
                let output = Self.string(body, "output")
                let at: Date
                if let raw = Self.string(body, "at"), !raw.isEmpty {
                    let formatter = ISO8601DateFormatter()
                    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
                    guard let parsed = formatter.date(from: raw)
                        ?? ISO8601DateFormatter().date(from: raw) else {
                        return try Self.json(["error": "at must be ISO-8601"])
                    }
                    at = parsed
                } else {
                    at = Date()
                }
                let id = AgentScheduler.shared.seedRun(
                    taskName: name, success: success, status: status, output: output,
                    at: at, error: Self.string(body, "error"),
                    prompt: Self.string(body, "prompt"),
                    context: Self.string(body, "context"),
                    origin: Self.string(body, "origin"))
                return try Self.json(["ok": true, "id": id.uuidString, "name": name])
            case ("GET", "/agent/tasks/runs"):
                let name = Self.string(query, "name") ?? Self.string(body, "name")
                let limit = min(max((Int(Self.string(query, "limit") ?? Self.string(body, "limit") ?? "20") ?? 20), 1), 100)
                let rows: [[String: Any]] = AgentScheduler.shared.runs
                    .filter { row in name.map { $0.isEmpty || row.taskName.lowercased() == $0.lowercased() } ?? true }
                    .prefix(limit)
                    .map { run -> [String: Any] in
                        let category = TaskRunHistoryCore.category(
                            status: run.status, success: run.success, error: run.error)
                        var row: [String: Any] = [
                            "id": run.id.uuidString, "taskName": run.taskName,
                            "firedAt": run.firedAt.timeIntervalSince1970,
                            "status": run.status,
                            "attempts": run.attempts,
                        ]
                        if let success = run.success { row["success"] = success }
                        if let error = run.error { row["error"] = error }
                        if let prompt = run.prompt { row["prompt"] = prompt }
                        if let output = run.output { row["output"] = output }
                        if let context = run.context { row["context"] = context }
                        if let origin = run.origin { row["origin"] = origin }
                        if let category { row["category"] = category.rawValue }
                        return row
                    }
                return try Self.json(["ok": true, "runs": rows])
            case ("POST", "/agent/tasks/rerun"):
                guard let raw = Self.string(body, "runId"), let runID = UUID(uuidString: raw) else {
                    return try Self.json(["ok": false, "error": "runId required"])
                }
                switch AgentScheduler.shared.rerun(recordID: runID) {
                case .success(let newID):
                    return try Self.json(["ok": true, "runId": newID.uuidString])
                case .failure(let failure):
                    return try Self.json(["ok": false, "error": failure.rawValue])
                }
            case ("POST", "/agent/tasks/evaluate"):
                // 立即跑一次到点判定（E2E/调试）：可传 now 模拟时刻；返回本次触发的任务名。
                let rawNow = Self.string(body, "now")
                let now: Date
                if let rawNow, !rawNow.isEmpty {
                    let formatter = ISO8601DateFormatter()
                    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
                    guard let parsed = formatter.date(from: rawNow)
                        ?? ISO8601DateFormatter().date(from: rawNow) else {
                        return try Self.json(["error": "now must be ISO-8601"])
                    }
                    now = parsed
                } else {
                    now = Date()
                }
                let fired = AgentScheduler.shared.evaluate(now: now)
                return try Self.json(["ok": true, "fired": fired, "now": ISO8601DateFormatter().string(from: now)])
            case ("POST", "/agent/tasks/trigger"):
                let triggerName = Self.string(body, "name") ?? ""
                guard let task = AgentScheduler.shared.tasks.first(where: {
                    $0.name.lowercased() == triggerName.lowercased()
                }) else {
                    return try Self.json(["error": "no such task"])
                }
                let fired = TaskTriggerCenter.shared.fire(
                    taskID: task.id, kind: .manual,
                    force: (body["force"] as? Bool) ?? true)
                return try Self.json(["ok": true, "fired": fired, "name": task.name])
            case ("POST", "/agent/tasks/remove"):
                return try Self.json(Self.removeAgentTask(name: Self.string(body, "name") ?? ""))
            case ("POST", "/agent/tasks/budget"):
                guard let name = Self.string(body, "name"), !name.isEmpty,
                      let tokens = body["tokens"] as? Int else {
                    return try Self.json(["error": "missing name/tokens"])
                }
                guard let task = AgentScheduler.shared.tasks.first(where: {
                    $0.name.lowercased() == name.lowercased()
                }) else {
                    return try Self.json(["error": "no such task"])
                }
                AgentScheduler.shared.setDailyTokenBudget(tokens, for: task.id)
                return try Self.json(["ok": true, "name": name, "dailyTokenBudget": tokens])
            case ("POST", "/agent/tasks/fire"):
                return try Self.json(Self.fireAgentTask(name: Self.string(body, "name") ?? ""))
            case ("POST", "/agent/tasks/continue"):
                let name = Self.string(body, "name") ?? ""
                return try Self.json(["ok": AgentScheduler.shared.continueChain(from: name)])
            case ("POST", "/agent/tasks/chain"):
                let target = Self.string(body, "chainTo")
                let result = AgentScheduler.shared.setChain(
                    from: Self.string(body, "name") ?? "",
                    to: (target?.isEmpty ?? true) ? nil : target)
                if result.hasPrefix("Error:") {
                    return try Self.json(["error": String(result.dropFirst("Error: ".count))])
                }
                return try Self.json(["ok": true, "result": result])
            case ("POST", "/memory/search"):
                return try Self.json(Self.searchMemory(query: Self.string(body, "query") ?? ""))
            case ("POST", "/memory/export"):
                return try Self.json(Self.exportMemory())
            case ("GET", "/memory/export"):
                // format=markdown：ReMe 式可读知识库（画像/分组事实/相关链接/摘要）。
                if query["format"] == "markdown" {
                    return try Self.json(["ok": true, "format": "markdown",
                                          "markdown": AgentMemoryStore.shared.markdownKB()])
                }
                return try Self.json(Self.exportMemory())
            case ("POST", "/memory/decay"):
                return try Self.json(Self.decayMemory(olderThanDays: body["days"] as? Int ?? 90))
            case ("GET", "/context/system"):
                return try Self.json(MacContextStore.shared.bridgeState())
            case ("POST", "/context/system/config"):
                MacContextStore.shared.update(
                    enabled: body["enabled"] as? Bool,
                    calendar: body["calendar"] as? Bool,
                    reminders: body["reminders"] as? Bool,
                    notes: body["notes"] as? Bool,
                    mail: body["mail"] as? Bool)
                return try Self.json(MacContextStore.shared.bridgeState())
            case ("POST", "/context/system/refresh"):
                await MacContextStore.shared.refreshNow()
                return try Self.json(MacContextStore.shared.bridgeState())
            case ("POST", "/context/system/seed"):
                #if DEBUG
                guard let snapshot = body["snapshot"],
                      JSONSerialization.isValidJSONObject(snapshot),
                      let data = try? JSONSerialization.data(withJSONObject: snapshot),
                      let decoded = try? JSONDecoder().decode(MacContextCore.Snapshot.self,
                                                             from: data) else {
                    return try Self.json(["error": "invalid snapshot"])
                }
                MacContextStore.shared.seed(decoded)
                return try Self.json(MacContextStore.shared.bridgeState())
                #else
                return try Self.json(["error": "seed is debug-only"])
                #endif
            case ("GET", "/context/packs"):
                let session = Self.resolveSession(Self.string(query, "window"))
                let profileID = session?.profileID
                let packs = ContextPackStore.shared.packs(for: profileID).map { pack -> [String: Any] in
                    [
                        "id": pack.id.uuidString,
                        "name": pack.name,
                        "profileID": pack.profileID?.uuidString ?? "",
                        "updatedAt": pack.updatedAt.timeIntervalSince1970,
                        "items": pack.items.map {
                            ["kind": $0.kind.rawValue, "title": $0.title,
                             "source": $0.source, "excerpt": $0.excerpt]
                        },
                    ]
                }
                return try Self.json([
                    "ok": true,
                    "packs": packs,
                    "attached": session?.attachedPackIDs.map { $0.uuidString } ?? [],
                ])
            case ("POST", "/context/packs"):
                let session = Self.resolveSession(Self.string(body, "window"))
                guard let name = Self.string(body, "name"), !name.isEmpty,
                      let rawItems = body["items"] as? [[String: Any]] else {
                    return try Self.json(["error": "name and items required"])
                }
                let items: [ContextPack.Item] = rawItems.compactMap { row in
                    guard let title = row["title"] as? String else { return nil }
                    let kind = ContextPack.Kind(rawValue: row["kind"] as? String ?? "text") ?? .text
                    return ContextPack.Item(
                        kind: kind, title: title,
                        source: row["source"] as? String ?? "",
                        excerpt: row["excerpt"] as? String ?? "")
                }
                guard let pack = ContextPackStore.shared.create(
                    name: name, items: items, profileID: session?.profileID) else {
                    return try Self.json(["error": "invalid pack"])
                }
                return try Self.json(["ok": true, "id": pack.id.uuidString,
                                      "name": pack.name, "items": pack.items.count])
            case ("POST", "/context/packs/capture"):
                let session = Self.resolveSession(Self.string(body, "window"))
                guard let name = Self.string(body, "name"), !name.isEmpty,
                      let tabManager = session?.boundTabManager
                        ?? TabSessionCoordinator.shared.activeTabManager else {
                    return try Self.json(["error": "name and a live tab manager required"])
                }
                let wanted = Set((body["tabIDs"] as? [String] ?? []).compactMap { UUID(uuidString: $0) })
                let tabs = wanted.isEmpty ? tabManager.tabs : tabManager.tabs.filter { wanted.contains($0.id) }
                guard !tabs.isEmpty else { return try Self.json(["error": "no tabs to capture"]) }
                let pack = await ContextPackStore.shared.captureTabs(
                    tabs, name: name, profileID: session?.profileID)
                if let pack { session?.attachPack(pack.id) }
                return try Self.json(["ok": pack != nil,
                                      "id": pack?.id.uuidString ?? "",
                                      "name": pack?.name ?? "",
                                      "items": pack?.items.count ?? 0])
            case ("POST", "/context/packs/attach"):
                let session = Self.resolveSession(Self.string(body, "window"))
                guard let id = UUID(uuidString: Self.string(body, "id") ?? "") else {
                    return try Self.json(["error": "invalid id"])
                }
                let attached = body["attached"] as? Bool ?? true
                if attached {
                    guard ContextPackStore.shared.pack(id: id, for: session?.profileID) != nil else {
                        return try Self.json(["error": "pack not found for this profile"])
                    }
                    session?.attachPack(id)
                } else {
                    session?.detachPack(id)
                }
                return try Self.json(["ok": true,
                                      "attached": session?.attachedPackIDs.map { $0.uuidString } ?? []])
            case ("POST", "/context/packs/remove"):
                guard let id = UUID(uuidString: Self.string(body, "id") ?? "") else {
                    return try Self.json(["error": "invalid id"])
                }
                ContextPackStore.shared.remove(id: id)
                return try Self.json(["ok": true])
            case ("GET", "/memory"):
                return try Self.json(Self.memorySnapshot())
            case ("GET", "/memory/site"):
                let host = Self.string(query, "host") ?? ""
                return try Self.json(["ok": true, "host": host,
                                      "disabled": AgentMemoryStore.shared.isSiteMemoryDisabled(host)])
            case ("POST", "/memory/site"):
                guard let host = Self.string(body, "host"), !host.isEmpty else {
                    return try Self.json(["error": "host required"])
                }
                AgentMemoryStore.shared.setSiteMemoryDisabled(
                    body["disabled"] as? Bool ?? true, host: host)
                return try Self.json(["ok": true, "host": host,
                                      "disabled": AgentMemoryStore.shared.isSiteMemoryDisabled(host)])
            case ("POST", "/memory/forget-site"):
                guard let host = Self.string(body, "host"), !host.isEmpty else {
                    return try Self.json(["error": "host required"])
                }
                return try Self.json(Self.forgetMemorySite(
                    host: host, confirm: body["confirm"] as? Bool ?? false))
            case ("GET", "/memory/conflicts"):
                return try Self.json(Self.memoryConflicts())
            case ("POST", "/memory/conflicts/resolve"):
                return try Self.json(Self.resolveMemoryConflict(body: body))
            case ("POST", "/memory/checkup"):
                let report = AgentMemoryStore.shared.runCheckup()
                let effect = AgentMemoryStore.shared.lessonEffect
                return try Self.json(["ok": true,
                                      "totalBefore": report.totalBefore,
                                      "totalAfter": report.totalAfter,
                                      "mergedRemoved": report.mergedRemoved,
                                      "mergedClusters": report.mergedClusters,
                                      "retired": report.retired,
                                      "pendingConflicts": report.pendingConflicts,
                                      "lessonEffect": ["totalInjections": effect.totalInjections,
                                                       "appliedOk": effect.appliedOk,
                                                       "repeatAfterInject": effect.repeatAfterInject]])
            case ("POST", "/memory/facts/add"):
                return try Self.json(Self.addMemoryFact(
                    content: Self.string(body, "content") ?? "",
                    category: Self.string(body, "category") ?? "fact",
                    scope: Self.string(body, "scope") ?? "global",
                    profileID: UUID(uuidString: Self.string(body, "profileID") ?? "")
                ))
            case ("POST", "/memory/facts/update"):
                return try Self.json(Self.updateMemoryFact(
                    id: Self.string(body, "id") ?? "",
                    content: Self.string(body, "content") ?? ""
                ))
            case ("POST", "/memory/facts/delete"):
                return try Self.json(Self.deleteMemoryFact(id: Self.string(body, "id") ?? ""))
            case ("POST", "/memory/embed"):
                return try await Self.json(Self.embedProbe(text: Self.string(body, "text") ?? ""))
            case ("POST", "/memory/retrieval-eval"):
                return try await Self.json(Self.retrievalEval(body: body))
            case ("GET", "/skills"):
                return try Self.json(Self.listSkills())
            case ("GET", "/skills/scoped-tools"):
                return try Self.json(Self.scopedToolsForSkill(
                    name: Self.string(query, "name") ?? ""))
            case ("GET", "/skills/candidates"):
                return try Self.json(Self.listSkillCandidates())
            case ("POST", "/skills/candidates/adopt"):
                return try Self.json(Self.adoptSkillCandidate(
                    id: Self.string(body, "id") ?? ""))
            case ("POST", "/skills/candidates/discard"):
                return try Self.json(Self.discardSkillCandidate(
                    id: Self.string(body, "id") ?? ""))
            case ("POST", "/skills/distill"):
                return try await Self.json(Self.distillSkill(
                    window: Self.string(body, "window"),
                    save: body["save"] as? Bool ?? false))
            case ("POST", "/skills/export"):
                return try Self.json(Self.exportSkill(
                    name: Self.string(body, "name") ?? "",
                    to: Self.string(body, "to") ?? ""))
            case ("POST", "/skills/reload"):
                return try Self.json(Self.reloadSkills())
            case ("GET", "/skills/files"):
                return try Self.json(["files": Self.skillFilePaths()])
            case ("GET", "/skills/file"):
                return try Self.json(Self.readSkillFile(path: Self.string(query, "path") ?? ""))
            case ("POST", "/skills/file/write"):
                // 正文不裁剪首尾空白：`string()` 会 trim，文件内容要逐字节一致。
                return try Self.json(Self.writeSkillFile(
                    path: Self.string(body, "path") ?? "", content: (body["content"] as? String) ?? ""))
            case ("POST", "/skills/file/delete"):
                return try Self.json(["ok": SkillStore.removeSyncedFile(Self.string(body, "path") ?? "")])
            case ("GET", "/skills/versions"):
                return try Self.json(Self.skillVersions(name: Self.string(query, "name") ?? ""))
            case ("GET", "/skills/versions/diff"):
                return try Self.json(Self.skillVersionDiff(name: Self.string(query, "name") ?? "",
                                                           id: Self.string(query, "id") ?? ""))
            case ("POST", "/skills/versions/restore"):
                return try Self.json(Self.skillVersionRestore(name: Self.string(body, "name") ?? "",
                                                              id: Self.string(body, "id") ?? ""))
            case ("POST", "/skills/versions/snapshot"):
                return try Self.json(Self.skillVersionSnapshot(name: Self.string(body, "name") ?? ""))
            // Settings 不是单例：`Settings()` 每次新建实例，写进去的改动在跑着的实例里
            // 看不见（落了盘，但要重启才生效）。这里一律用应用那一份。
            case ("GET", "/search-engines"):
                guard let settings = AppState.live?.settings else {
                    return try Self.json(["error": "app state not ready"])
                }
                let engines = settings.customEngines.map { engine -> [String: Any] in
                    ["id": engine.id.uuidString, "name": engine.name, "searchURL": engine.searchURL,
                     "suggestionURL": engine.suggestionURL, "keyword": engine.keyword ?? ""]
                }
                return try Self.json(["engines": engines])
            case ("POST", "/search-engines/add"):
                guard let name = Self.string(body, "name"), let searchURL = Self.string(body, "searchURL"),
                      !name.isEmpty, !searchURL.isEmpty, let settings = AppState.live?.settings else {
                    return try Self.json(["error": "name, searchURL and a ready app are required"])
                }
                settings.addCustomEngine(
                    name: name, searchURL: searchURL,
                    suggestionURL: Self.string(body, "suggestionURL") ?? "",
                    keyword: Self.string(body, "keyword"))
                guard let engine = settings.customEngines.last else {
                    return try Self.json(["error": "engine was not added"])
                }
                return try Self.json(["ok": true, "id": engine.id.uuidString])
            case ("POST", "/search-engines/remove"):
                guard let raw = Self.string(body, "id"), let id = UUID(uuidString: raw) else {
                    return try Self.json(["error": "id required"])
                }
                guard let settings = AppState.live?.settings else {
                    return try Self.json(["error": "app state not ready"])
                }
                let had = settings.customEngines.contains { $0.id == id }
                settings.removeCustomEngine(id)
                return try Self.json(["ok": had])
            case ("POST", "/skills/delete"):
                return try Self.json(Self.deleteSkill(name: Self.string(body, "name") ?? ""))
            case ("POST", "/skills/import"):
                // path（本地 zip/目录/md）优先；否则 url（远程单 md）。
                if let path = Self.string(body, "path"), !path.isEmpty {
                    do {
                        let skill = try SkillStore.shared.importArchive(at: URL(fileURLWithPath: path))
                        return try Self.json(["ok": true, "name": skill.name,
                                              "multiFile": skill.directory != nil])
                    } catch {
                        return try Self.json(["error": error.localizedDescription])
                    }
                }
                return try await Self.json(Self.importSkill(
                    name: Self.string(body, "name") ?? "",
                    url: Self.string(body, "url") ?? ""
                ))
            case ("POST", "/agent/tasks/enable"):
                return try Self.json(Self.setAgentTaskEnabled(
                    name: Self.string(body, "name") ?? "",
                    enabled: body["enabled"] as? Bool
                ))
            case ("GET", "/agent/runs"):
                return try Self.json(Self.agentRuns(
                    name: Self.string(query, "name"),
                    count: Int(query["count"] ?? "20") ?? 20
                ))
            case ("GET", "/approvals/policy"):
                return try Self.json(Self.approvalPolicies())
            case ("POST", "/approvals/policy/add"):
                return try Self.json(Self.addApprovalPolicy(
                    toolName: Self.string(body, "tool") ?? "",
                    decision: Self.string(body, "decision") ?? "",
                    host: Self.string(body, "host")
                ))
            case ("POST", "/approvals/policy/mode"):
                return try Self.json(Self.setApprovalMode(
                    toolName: Self.string(body, "tool") ?? "",
                    mode: Self.string(body, "mode") ?? ""
                ))
            case ("POST", "/approvals/policy/transfer"):
                return try Self.json(await Self.approvalPolicyTransfer(body: body))
            case ("POST", "/approvals/policy/site-mode"):
                return try Self.json(Self.setApprovalSiteMode(
                    toolName: Self.string(body, "tool") ?? "",
                    host: Self.string(body, "host") ?? "",
                    mode: Self.string(body, "mode") ?? ""
                ))
            case ("POST", "/approvals/policy/remove"):
                return try Self.json(Self.removeApprovalPolicy(
                    toolName: Self.string(body, "tool") ?? "",
                    host: Self.string(body, "host")
                ))
            case ("GET", "/approvals/history"):
                return try Self.json(Self.approvalHistory(count: Int(query["count"] ?? "20") ?? 20))
            case ("POST", "/approvals/simulate"):
                return try Self.json(Self.simulateApproval(body))
            case ("GET", "/books"):
                return try Self.json(Self.booksList())
            case ("POST", "/books/import-web"):
                return try Self.json(await Self.booksImportWeb(body))
            case ("POST", "/books/remove"):
                return try Self.json(Self.booksRemove(body))
            default:
                return Self.error("unknown route \(method) \(path)")
            }
        } catch {
            return Self.error(error.localizedDescription)
        }
    }

    static func json(_ object: [String: Any]) throws -> String {
        // **NaN/Infinity 必须先清洗**：JSONSerialization 遇到非有限 Double 抛
        // NSInvalidArgumentException，这个 ObjC 异常穿过 async 帧会把主 actor
        // 钉成僵尸（窗口照常渲染、桥全超时，2026-11-10 实测——页面里
        // `Math.round(video.duration)` 在元数据就绪前就是 NaN）。页面/工具能
        // 轻易造出这种值，所以收口在这里而不是逐个调用点。
        let data = try JSONSerialization.data(withJSONObject: jsonSafe(object),
                                              options: [.sortedKeys])
        return String(data: data, encoding: .utf8) ?? "{}"
    }

    /// 批量剪辑（v0.8.48 批 3）：Agent 工具与桥共用同一个 store/Jobs 台账。
    @MainActor
    static func videoBatch(_ body: [String: Any]) -> [String: Any] {
        guard let folder = Self.string(body, "folder")?.trimmingCharacters(in: .whitespaces),
              !folder.isEmpty else {
            return ["error": "folder required"]
        }
        let url = URL(fileURLWithPath: (folder as NSString).expandingTildeInPath)
        guard FileManager.default.fileExists(atPath: url.path) else {
            return ["error": "folder not found: \(url.path)"]
        }
        let start = body["start"] as? Double
        let end = body["end"] as? Double
        if let start, let end, end <= start {
            return ["error": "end must be greater than start"]
        }
        let options = VideoBatchStore.Options(
            folder: url, start: start, end: end,
            concat: (body["concat"] as? Bool) ?? false,
            recursive: (body["recursive"] as? Bool) ?? false,
            height: body["height"] as? Double,
            audioOnly: (body["audioOnly"] as? Bool) ?? false)
        switch VideoBatchStore.shared.start(options: options, conversationID: nil) {
        case .success(let id):
            return ["ok": true, "job": id.uuidString,
                    "output": url.appendingPathComponent(options.outputDirectoryName).path]
        case .failure(let error):
            switch error {
            case .message(let message): return ["error": message]
            }
        }
    }

    /// 把对象图里的非有限数换成 null（Bool 是 NSNumber 子类，先判 CFBoolean）。
    static func jsonSafe(_ value: Any) -> Any {
        switch value {
        case let number as NSNumber:
            if CFGetTypeID(number) == CFBooleanGetTypeID() { return number }
            let double = number.doubleValue
            return double.isFinite ? number : NSNull()
        case let dict as [String: Any]:
            return dict.mapValues { jsonSafe($0) }
        case let array as [Any]:
            return array.map { jsonSafe($0) }
        case is NSNull:
            return value
        case let string as String:
            return string
        default:
            // 非 JSON 值（struct/Result/URL/Date…）不能让 NSJSONSerialization 抛
            // ObjC 异常把主 actor 钉死（2026-11-10 的 NaN 同类事故）。降级成字符串
            // 并记类型，端点仍可读、问题当场可见。
            Log.agent.error("automation json: unsupported value type=\(String(describing: type(of: value)), privacy: .public)")
            return String(describing: value)
        }
    }

    /// 工具目录统计（v0.8.51 批 1）：压缩比的**精确**度量面（同一份清单两种渲染）。
    @MainActor
    static func toolCatalogStats() -> [String: Any] {
        let defs = BrowserToolProvider.toolDefs + MCPStore.shared.toolDefs
        let mcpNames = Set(MCPStore.shared.toolDefs.map { $0.function.name })
        let inventory = BrowserToolProvider.promptInventory(for: defs)
        let flat = AgentToolCatalog.flatChars(inventory)
        let digestText = AgentToolCatalog.digest(inventory, mcpNames: mcpNames)
        let summaries = AgentToolCatalog.groups(inventory, mcpNames: mcpNames)
        let groups = summaries.map { summary -> [String: Any] in
            ["group": summary.group.rawValue,
             "title": summary.group.title,
             "count": summary.count,
             "samples": summary.samples]
        }
        // 对账字段（v0.8.91 件 9）：`tests/tool-catalog-e2e.py` 断言
        // count == defs == 分组计数之和、工具名唯一——新增工具后哪一环漏了都会在这里现形，
        // 文档里的"工具已 N 个"不必再手写。
        let names = defs.map { $0.function.name }
        var seen = Set<String>()
        let duplicates = names.filter { !seen.insert($0).inserted }.sorted()
        return ["count": inventory.count,
                "defs": defs.count,
                "builtInDefs": BrowserToolProvider.toolDefs.count,
                "mcpDefs": MCPStore.shared.toolDefs.count,
                "uniqueNames": seen.count,
                "duplicateNames": duplicates,
                "groups": groups,
                "flatChars": flat,
                "digestChars": digestText.count,
                "ratio": flat > 0 ? Double(digestText.count) / Double(flat) : 0]
    }

    /// 按工具聚合的使用/健康（v0.8.51 批 3）：与统计页/能力页同源（ToolUsageStats）。
    @MainActor
    static func agentToolStats(_ query: [String: String]) -> [String: Any] {
        let conversations = ConversationStore().conversations
        let samples = ToolUsageStats.samples(from: conversations)
        var since: Date?
        if let days = Int(query["sinceDays"] ?? ""), days > 0 {
            since = Date().addingTimeInterval(-Double(days) * 86_400)
        }
        let stats = ToolUsageStats.derive(from: samples, since: since)
        let tools = stats.map { stat -> [String: Any] in
            ["tool": stat.name,
             "calls": stat.calls,
             "failures": stat.failures,
             "failureRate": stat.failureRate,
             "averageMs": stat.averageMs ?? 0]
        }
        let totals: [String: Any] = [
            "tools": stats.count,
            "calls": stats.reduce(0) { $0 + $1.calls },
            "failures": stats.reduce(0) { $0 + $1.failures },
        ]
        return ["ok": true, "totals": totals, "tools": tools]
    }

    // MARK: - 研究简报（v0.8.50）

    @MainActor
    static func researchBriefStart(_ body: [String: Any]) -> [String: Any] {
        guard let topic = Self.string(body, "topic")?.trimmingCharacters(in: .whitespacesAndNewlines),
              !topic.isEmpty else {
            return ["error": "topic required"]
        }
        let depth = Int(body["depth"] as? Double ?? 6)
        let language = Self.string(body, "language") ?? "zh-Hans"
        let template = ResearchBriefTemplate(rawValue: Self.string(body, "template") ?? "summary") ?? .summary
        var conversationID: UUID?
        if let raw = Self.string(body, "conversationId") { conversationID = UUID(uuidString: raw) }
        let seedURLs = (body["urls"] as? [String]) ?? []
        let document = ResearchBriefService.shared.start(
            topic: topic, depth: depth, language: language,
            template: template, seedURLs: seedURLs, conversationID: conversationID)
        return ["ok": true, "id": document.id.uuidString, "state": document.state.rawValue]
    }

    @MainActor
    static func researchBriefList() -> [String: Any] {
        let items = ResearchBriefStore.shared.briefs.map { document -> [String: Any] in
            ["id": document.id.uuidString,
             "topic": document.topic,
             "state": document.state.rawValue,
             "sources": document.sources.count,
             "unverified": document.unverifiedQuotes,
             "createdAt": ISO8601DateFormatter().string(from: document.createdAt)]
        }
        return ["ok": true, "briefs": items]
    }

    @MainActor
    static func researchBriefState(_ query: [String: String]) -> [String: Any] {
        guard let raw = query["id"], let id = UUID(uuidString: raw),
              let document = ResearchBriefStore.shared.document(id: id) else {
            return ["error": "brief not found"]
        }
        var payload: [String: Any] = [:]
        if let data = try? JSONEncoder().encode(document),
           let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            payload = object
        }
        payload["markdown"] = ResearchBriefCore.render(document)
        payload["running"] = ResearchBriefService.shared.isRunning(id)
        return payload
    }

    @MainActor
    static func researchBriefCancel(_ body: [String: Any]) -> [String: Any] {
        guard let raw = Self.string(body, "id"), let id = UUID(uuidString: raw) else {
            return ["error": "id required"]
        }
        ResearchBriefService.shared.cancel(id: id)
        return ["ok": true]
    }

    @MainActor
    static func researchBriefExport(_ body: [String: Any]) -> [String: Any] {
        guard let raw = Self.string(body, "id"), let id = UUID(uuidString: raw),
              let document = ResearchBriefStore.shared.document(id: id) else {
            return ["error": "brief not found"]
        }
        guard let url = ResearchBriefStore.shared.exportToDownloads(document) else {
            return ["error": "export failed"]
        }
        return ["ok": true, "path": url.path]
    }

    @MainActor
    static func researchBriefToExcerpts(_ body: [String: Any]) -> [String: Any] {
        guard let raw = Self.string(body, "id"), let id = UUID(uuidString: raw),
              let document = ResearchBriefStore.shared.document(id: id) else {
            return ["error": "brief not found"]
        }
        var added = 0
        var seen = Set<Int>()
        for point in document.points where point.verified {
            guard seen.insert(point.sourceID).inserted,
                  let source = document.sources.first(where: { $0.id == point.sourceID }) else { continue }
            if ExcerptStore.shared.add(kind: .webSelection, title: source.title,
                                       source: source.url, content: point.quote,
                                       note: point.point) {
                added += 1
            }
        }
        return ["ok": true, "added": added]
    }

    @MainActor
    static func excerptsList(_ query: [String: String]) -> [String: Any] {
        let limit = Int(query["limit"] ?? "") ?? 200
        let items = ExcerptStore.shared.excerpts.prefix(max(1, limit)).map { excerpt -> [String: Any] in
            ["id": excerpt.id.uuidString,
             "kind": excerpt.kind.rawValue,
             "title": excerpt.title,
             "source": excerpt.source,
             "content": String(excerpt.content.prefix(160)),
             "createdAt": ISO8601DateFormatter().string(from: excerpt.createdAt)]
        }
        return ["ok": true, "count": ExcerptStore.shared.excerpts.count, "excerpts": Array(items)]
    }

    @MainActor
    static func excerptsDelete(_ body: [String: Any]) -> [String: Any] {
        guard let raw = Self.string(body, "id"), let id = UUID(uuidString: raw) else {
            return ["error": "id required"]
        }
        ExcerptStore.shared.remove(id: id)
        return ["ok": true]
    }

    @MainActor
    static func researchBriefDelete(_ body: [String: Any]) -> [String: Any] {
        guard let raw = Self.string(body, "id"), let id = UUID(uuidString: raw) else {
            return ["error": "id required"]
        }
        ResearchBriefService.shared.cancel(id: id)
        ResearchBriefStore.shared.delete(id: id)
        return ["ok": true]
    }

    /// 启动诊断（v0.8.49 批 1）：无窗自愈与异常退出恢复的可断言面。
    @MainActor
    static func startupDiagnostics() -> [String: Any] {
        let managers = TabSessionCoordinator.shared.liveManagers()
        let userManagers = managers.filter { manager in
            guard let key = manager.sessionKey else { return false }
            return !WindowRoleRegistry.shared.isAgentSession(key)
        }
        let defaults = AppPrefs.defaults
        var visibleWindows = 0
        for window in NSApp.windows where window.isVisible && window.canBecomeMain {
            visibleWindows += 1
        }
        return ["abnormalExit": TabSessionCoordinator.shared.launchedAfterCrash,
                "managers": managers.count,
                "userManagers": userManagers.count,
                "tabs": userManagers.reduce(0) { $0 + $1.tabs.count },
                "visibleWindows": visibleWindows,
                "firstWindowMs": StartupMetric.firstWindowMs ?? -1,
                // 启动审计（v0.8.56 批 3）：分段耗时 + 预算判定（summarize 前
                // 返回空——首窗前的调用拿不到，桥探针在启动完成后读）。
                "launchAudit": LaunchAudit.snapshot(),
                // 恢复期度量（v0.8.84 批 1A）：会话装载的分段计时——启动后
                // 立即读即启动值；runs>1 说明之后还有工作区/Agent 面板装载混入。
                "restoreTabs": TabManager.restoreAuditSinceLaunch.dictionary,
                "restoreTabsLast": TabManager.lastRestoreAudit?.dictionary ?? [:],
                // 懒建 WebView 计数（批 1B）：unexpected > 0 = 启动/遍历路径
                // 违规触碰了挂起标签（fault 日志带栈）。
                "lazyWebViews": [
                    "created": BrowserState.lazyWebViewCreations,
                    "unexpected": BrowserState.unexpectedLazyWebViewCreations,
                    "lastUnexpected": (BrowserState.lastUnexpectedLazyCreation ?? ""),
                    "skeletonRebuilds": BrowserState.skeletonRebuilds,
                ],
                // 导航守卫决策计数（批 2 第 3 件）：skip = 无监听器零 JS 放行
                // （收益面），probe = 有监听器走合成探针（保护面）。
                "navGuard": [
                    "probes": BrowserState.unloadProbesRun,
                    "skipped": BrowserState.unloadProbesSkipped,
                ],
                "healAttempts": defaults.integer(forKey: "app.launchWindowHealAttempts"),
                "cleanExitFlag": defaults.object(forKey: "app.cleanExit") as? Bool ?? true,
                "lastStallAt": RuntimeHealthMonitor.lastStall().map {
                    ISO8601DateFormatter().string(from: $0.record.startedAt)
                } ?? "",
                "lastStallSeconds": RuntimeHealthMonitor.lastStall()?.record.seconds ?? 0,
                "lastStallPreviousRun": RuntimeHealthMonitor.lastStall()?.isPreviousRun ?? false]
    }

    static func error(_ message: String) -> String {
        (try? json(["error": message])) ?? "{\"error\":\"?\"}"
    }

    /// 窗口/角色/焦点探针（v0.8.23）：模式 E2E 断言"操作没落进用户窗口、
    /// key 没变"的机器读面。
    @MainActor
    static func diagWindows() -> [String: Any] {
        let keyTitle = NSApp.keyWindow?.title ?? ""
        let rows: [[String: Any]] = TabSessionCoordinator.shared.liveManagers().map { manager in
            let selected = manager.selectedTab
            let hostWindow = WindowSurfaceRegistry.shared.window(for: manager.sessionKey)
                ?? selected?.browser.webView.window
            let windowTitle = hostWindow?.title ?? ""
            let isKey = hostWindow?.isKeyWindow ?? false
            var frame: [String: Any] = [:]
            if let hostWindow {
                frame = ["x": hostWindow.frame.origin.x, "y": hostWindow.frame.origin.y,
                         "width": hostWindow.frame.size.width,
                         "height": hostWindow.frame.size.height]
            }
            return [
                "sessionKey": manager.sessionKey ?? "",
                "role": WindowRoleRegistry.shared.role(for: manager.sessionKey).rawValue,
                "tabs": manager.tabs.count,
                "selected": manager.selectedIndex,
                "url": selected?.browser.webView.url?.absoluteString ?? selected?.urlString ?? "",
                "containerId": selected?.containerID?.uuidString ?? "",
                "profileId": manager.profileID?.uuidString ?? "",
                "profileName": ProfileStore.shared.profile(for: manager.profileID)?.name ?? "Default",
                "title": windowTitle,
                "isKey": isKey,
                "windowNumber": hostWindow?.windowNumber ?? 0,
                "frame": frame,
                "minimized": hostWindow?.isMiniaturized ?? false,
                "locked": SurfaceLock.shared.reason(for: manager) != nil,
            ]
        }
        // 多窗口恢复诊断（v0.8.52）：磁盘上的 v2 快照 + 启动时排定但未认领的窗口。
        let snapshots = (DiskStore.load([WindowSnapshot].self,
                                        key: TabSessionCoordinator.windowIndexKey) ?? [])
            .map { snapshot -> [String: Any] in
                var row: [String: Any] = [
                    "sessionKey": snapshot.sessionKey,
                    "role": snapshot.role,
                    "tabs": snapshot.tabCount,
                    "active": snapshot.isActive,
                    "lastActiveAt": ISO.string(from: snapshot.lastActiveAt),
                    "minimized": snapshot.isMinimized,
                ]
                if let frame = snapshot.frame {
                    row["frame"] = ["x": frame.x, "y": frame.y,
                                    "width": frame.width, "height": frame.height]
                }
                return row
            }
        return ["keyWindowTitle": keyTitle,
                "mode": AppModeStore.shared.mode.rawValue,
                "windows": rows,
                "restoreMode": AppState.live?.settings.windowRestoreMode.rawValue ?? "all",
                "pendingRestore": TabSessionCoordinator.shared.pendingRestoreCount,
                "windowIndex": snapshots]
    }

    /// 站点数据端点用的数据存储：按容器名，缺省 = 默认档案。
    @MainActor
    static func siteDataStore(named container: String?) -> WKWebsiteDataStore {
        guard let container, !container.isEmpty,
              let match = ContainerStore.shared.containers.first(where: { $0.name == container }),
              let store = ContainerStore.shared.dataStore(for: match.id) else {
            return WKWebsiteDataStore.default()
        }
        return store
    }

    static func activeTabURLsBridge() -> [String] {
        guard let manager = TabSessionCoordinator.shared.activeTabManager else { return [] }
        return manager.tabs.compactMap { tab in
            let url = tab.browser.existingWebView?.url?.absoluteString ?? tab.urlString
            return (url.hasPrefix("http://") || url.hasPrefix("https://")) ? url : nil
        }
    }

    static func tabDigestStatus() -> [String: Any] {
        let store = TabDigestStore.shared
        return [
            "running": store.isRunning,
            "done": store.done,
            "total": store.total,
            "digest": store.last?.digest ?? "",
            "sources": store.last?.sources ?? [],
            "createdAt": store.last?.createdAt.timeIntervalSince1970 ?? 0,
        ]
    }

    static func semanticSource(from raw: Any?) -> SemanticSource? {
        guard let value = raw as? String, !value.isEmpty else { return nil }
        return SemanticSource(rawValue: value)
    }

    static func semanticSearch(query: String, limit: Int,
                                       source: SemanticSource?,
                                       minScore: Float?) -> [String: Any] {
        let store = SemanticIndexStore.shared
        let hits = store.search(query: query, limit: limit, source: source,
                                minScoreOverride: minScore)
        return [
            "query": query,
            "language": SemanticQueryPlan.primaryLanguage(for: query).rawValue,
            "enabled": store.isEnabled,
            "hits": hits.map { hit -> [String: Any] in
                [
                    "id": hit.id,
                    "source": hit.source.rawValue,
                    "title": hit.title,
                    "subtitle": hit.subtitle,
                    "snippet": hit.snippet,
                    "score": Double(hit.score),
                    "language": hit.language.rawValue,
                ]
            },
        ]
    }

    static func string(_ dict: [String: Any], _ key: String) -> String? {
        (dict[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 通知策略的桥 JSON 形态（GET/POST /notifications/policy 共用）。
    static func notificationPolicyJSON(_ policy: NotificationPolicy) -> [String: Any] {
        [
            "quietHoursEnabled": policy.quietHoursEnabled,
            "quietStart": NotificationPolicy.hhmm(fromMinutes: policy.quietStartMinute),
            "quietEnd": NotificationPolicy.hhmm(fromMinutes: policy.quietEndMinute),
            "dailyRoutineLimit": policy.dailyRoutineLimit,
        ]
    }

    /// 通知动作配置的桥 JSON（v0.9.29 ④-1）。
    static func notificationActionsJSON() -> [String: Any] {
        let states = NotificationActionCore.describe(config: NotificationActionStore.shared.config)
        let categories: [[String: Any]] = states.map { state in
            let actions: [[String: Any]] = state.actions.map {
                ["id": $0.id, "enabled": $0.enabled]
            }
            return ["category": state.category, "actions": actions]
        }
        return ["ok": true, "categories": categories]
    }

    // MARK: - Accessors

    var tabManager: TabManager? {
        get throws { TabSessionCoordinator.shared.activeTabManager }
    }

    /// 桥直驱 agent 工具链的取件：deliveryTarget 会话的 provider 与活 webview。
    /// pageExtract 只读；pageAction 走同一实现（persist/outbound 的授权语义
    /// 仍由 agent 审批链承担——桥只放行 local 效果动作的调用方自查）。
    static func dppToolProvider() -> BrowserToolProvider? {
        AgentScheduler.shared.deliveryTarget?.toolProvider
    }

    static func dppWebViewForTools() -> WKWebView? {
        AgentScheduler.shared.deliveryTarget?.toolSurface?.tabManager?.selectedTab?.browser.webView
    }

    static func toolArgsJSON(_ dict: [String: Any]) -> String {
        String(data: (try? JSONSerialization.data(withJSONObject: dict)) ?? Data("{}".utf8), encoding: .utf8) ?? "{}"
    }

    func resolveIndex(_ index: Int?) -> Tab? {
        guard let tm = try? tabManager else { return nil }
        if let index {
            return tm.tabs.indices.contains(index) ? tm.tabs[index] : nil
        }
        return tm.selectedTab
    }

    /// 崩溃恢复提示（v0.9.22 ①-1）：状态与三个动作。
    static func startupRecovery() -> [String: Any] {
        let center = CrashRecoveryCenter.shared
        return ["launchedAfterCrash": TabSessionCoordinator.shared.launchedAfterCrash,
                "visible": center.visible,
                "tabCount": center.tabCount,
                "disabled": AppPrefs.defaults.bool(forKey: CrashRecoveryCore.disabledKey)]
    }

    static func startupRecoveryAction(_ body: [String: Any]) -> [String: Any] {
        let center = CrashRecoveryCenter.shared
        switch (Self.string(body, "action") ?? "").lowercased() {
        case "freshstart": center.freshStart()
        case "dismiss": center.dismiss()
        case "disable": center.disable()
        default: return ["error": "action must be freshStart | dismiss | disable"]
        }
        return startupRecovery()
    }

    static func index(_ body: [String: Any]) -> Int? {
        body["index"] as? Int
    }

    static func index(_ query: [String: String]) -> Int? {
        query["index"].flatMap(Int.init)
    }

    /// 按窗口显式定位 TabManager（2026-11-05，多窗口/多档案）：桥的浏览器
    /// 端点曾一律走 `activeTabManager`（= 用户当前所在窗口）。自动化在用户的
    /// 机器上跑时必须能指定"我自己的那扇窗"，否则合成事件/导航会打进用户
    /// 正在用的窗口。参数接受：
    /// - `session-<uuid>`（`GET /diag/windows` 的 sessionKey，推荐）
    /// - 裸会话 UUID
    /// - 窗口号（`GET /windows` 的 number）
    static func windowManager(_ raw: String?) -> TabManager? {
        guard let raw = raw?.trimmingCharacters(in: .whitespaces), !raw.isEmpty else {
            return nil
        }
        let managers = TabSessionCoordinator.shared.liveManagers()
        if let exact = managers.first(where: { $0.sessionKey == raw }) { return exact }
        if let uuid = UUID(uuidString: raw),
           let byUUID = managers.first(where: {
               $0.sessionKey == TabSessionCoordinator.shared.sessionKey(for: uuid)
           }) {
            return byUUID
        }
        if let number = Int(raw), let target = NSApp.window(withWindowNumber: number) {
            return managers.first { manager in
                let host = WindowSurfaceRegistry.shared.window(for: manager.sessionKey)
                    ?? manager.selectedTab?.browser.webView.window
                return host === target
            }
        }
        return nil
    }

    /// 桥端点的标签解析：给了 window 就只在该窗口内取，绝不再回落到
    /// activeTabManager（回落=打到用户窗口）。
    static func tabTarget(index: Int?, window: String?) -> Tab? {
        if let manager = windowManager(window) {
            if let index { return manager.tabs.indices.contains(index) ? manager.tabs[index] : nil }
            return manager.selectedTab
        }
        return shared.resolveIndex(index)
    }

    // MARK: - Endpoint impls

    static func appState(window: String? = nil) throws -> [String: Any] {
        let tm: TabManager?
        if let manager = Self.windowManager(window) {
            tm = manager
        } else {
            tm = try shared.tabManager
        }
        let tabs: [[String: Any]] = (tm?.tabs ?? []).enumerated().map { i, tab in
            [
                "index": i,
                "title": tab.browser.pageTitle,
                // 查看器挂载中 → 报文件路径（webview 里是旧页，不代表用户所见）。
                // 批 1B：懒建挂起标签没有 webview——hasLiveWebView 守卫，
                // 遍历 /state 不得触发创建。
                "url": tab.isOnToolsPage
                    ? tab.urlString
                    : (tab.browser.spreadsheetViewerURL?.absoluteString
                        ?? tab.browser.imageEditorURL?.absoluteString
                        ?? tab.browser.archiveViewerURL?.absoluteString
                        ?? tab.browser.documentViewerURL?.absoluteString
                        ?? (tab.browser.hasLiveWebView ? tab.browser.webView.url?.absoluteString : nil)
                        ?? tab.urlString),
                "incognito": tab.isIncognito,
                "selected": tm?.selectedIndex == i,
                "suspended": tab.isSuspended,
                "loading": tab.isLoading,
                "muted": tab.browser.isMuted,
                "playingAudio": tab.browser.isPlayingAudio,
                "domNodes": tab.browser.lastDomNodeCount,
                "autoplayPolicy": tab.browser.createdAutoPlayPolicy.rawValue,
                "toolsPage": tab.isOnToolsPage,
                "tool": tab.toolsPageSelection ?? "",
                "internalPage": tab.browser.internalPage?.rawValue ?? "",
                "viewer": tab.browser.pdfViewerURL?.pathExtension
                    ?? tab.browser.spreadsheetViewerURL?.pathExtension
                    ?? tab.browser.imageEditorURL?.pathExtension
                    ?? tab.browser.archiveViewerURL?.pathExtension
                    ?? tab.browser.jsonViewerURL?.pathExtension
                    ?? tab.browser.presentationViewerURL?.pathExtension
                    ?? tab.browser.documentViewerURL?.pathExtension ?? "",
                "scrollY": tab.browser.lastScrollY,
                "workflowSuggestion": tab.browser.pendingWorkflowSuggestion.map { suggestion -> Any in
                    ["name": suggestion.name, "host": suggestion.host]
                } ?? NSNull(),
            ]
        }
        return [
            "tabs": tabs,
            "selected": tm?.selectedIndex ?? -1,
            "guest": tm?.isGuest ?? false,
            "agentBusy": AgentScheduler.shared.deliveryTarget?.isProcessing ?? false,
            "isActive": NSApp.isActive,
            "hasKeyWindow": NSApp.keyWindow != nil,
            // 前台借用（v0.8.92 件 7）：套件据此断言"借了会还"。
            "focus": FocusLoan.status,
            // 启动行为与崩溃标志（v0.7.19）：重启类断言读它。
            "startupBehavior": Settings().startupBehavior.rawValue,
            "launchedAfterCrash": TabSessionCoordinator.shared.launchedAfterCrash,
            // 启动预算（v0.7.26）：首窗可交互 ms + 预算；回归断言读它。
            "startup": [
                "firstWindowMs": StartupMetric.firstWindowMs.map { $0 as Any } ?? NSNull(),
                "dataDir": StorageRoot.directory.path,
                // 封闭性探针（v0.8.76）：偏好与密钥各走哪个入口——套件据此断言
                // "这个实例碰不到用户的偏好与钥匙串"（dataDir 只是其一）。
                "prefs": AppPrefs.isIsolated ? "isolated" : "standard",
                "secrets": KeychainService.isIsolated ? "file" : "keychain",
                // 第四项（2026-12-04）：窗口位置保存是否已掐断——SwiftUI 不给窗口挂
                // autosave 名、直接 saveFrame(usingName:)，走 UserDefaults.standard，
                // 绕过隔离域（HermeticWindowAutosave）。
                "windowFrames": AppPrefs.isIsolated ? HermeticWindowAutosave.status() : "standard",
                "budgetMs": StartupMetric.budgetMs,
            ] as [String: Any],
            // Agent 的文件工具以这个目录为工作区——自动化/评估要把 fixture
            // 放进它才能免审批被 readFile 读到。
            "agentWorkspace": SystemCommandStore.shared.workingDirectoryText,
            // "保存到下载"类功能的落点（v0.8.91）：封闭实例跟随 dataDir——套件从这里
            // 取目录，别再写死 ~/Downloads。
            "downloads": StorageRoot.requiredDownloadsDirectory.path,
            // 阅读模式状态（v0.7.28）：提取后的 baseURL/内容长度是探针能断言
            // "阅读模式真的拿到了这一页"的最小证据。
            "reader": readerState(tm?.selectedTab),
        ]
    }

    static func readerState(_ tab: Tab?) -> [String: Any] {
        guard let tab else { return ["active": false] }
        return [
            "active": tab.browser.isReadingMode,
            "loading": tab.browser.isReaderLoading,
            "baseURL": tab.browser.readerBaseURLString,
            "title": tab.browser.readerTitle,
            "contentChars": tab.browser.readerContent.count,
        ]
    }

    /// 编辑器交互测试钩子（DEBUG-only）：{action:"drag"|"click"|"key",
    /// x1,y1,x2,y2|key}——坐标为窗口基础坐标（左下原点），投递到活动标签
    /// 所在窗口（编辑器与 webview 同窗）。
    static func editorSynthetic(_ body: [String: Any]) async throws -> [String: Any] {
        // 目标窗口：优先 body.window（sessionKey / UUID / 窗口号）——自动化
        // 必须能打自己那扇窗；不传才退回 keyWindow（历史行为，单人测试用）。
        let windowNumber: Int
        if let requested = Self.string(body, "window"), !requested.isEmpty {
            if let manager = Self.windowManager(requested) {
                let host = WindowSurfaceRegistry.shared.window(for: manager.sessionKey)
                    ?? manager.selectedTab?.browser.webView.window
                guard let host else { return ["error": "window has no surface: \(requested)"] }
                windowNumber = host.windowNumber
            } else if let number = Int(requested),
                      NSApp.window(withWindowNumber: number) != nil {
                windowNumber = number
            } else {
                return ["error": "no such window: \(requested) (see GET /diag/windows)"]
            }
        } else if let fallback = Self.frontDesireWindowNumber() {
            windowNumber = fallback
        } else {
            return ["error": "no desire window on screen"]
        }
        // 编辑器状态探针（视图侧写入）不需要 window。
        // 坐标 = 窗口基础坐标（左下原点）。
        let action = Self.string(body, "action") ?? "drag"
        func number(_ key: String) -> CGFloat? {
            if let d = body[key] as? Double { return CGFloat(d) }
            if let i = body[key] as? Int { return CGFloat(i) }
            if let t = Self.string(body, key), let d = Double(t) { return CGFloat(d) }
            return nil
        }
        switch action {
        case "state":
            var merged = ImageEditorDebug.latest
            for (k, v) in ImageEditorDebug.lastStamp { merged[k] = v }
            return ["ok": true, "state": merged,
                    "windowNumber": windowNumber]
        case "drag":
            guard let x1 = number("x1"), let y1 = number("y1"),
                  let x2 = number("x2"), let y2 = number("y2") else {
                return ["error": "x1/y1/x2/y2 required"]
            }
            Self.postSynthetic(.leftMouseDown, at: CGPoint(x: x1, y: y1),
                               windowNumber: windowNumber)
            for step in 1...14 {
                let t = CGFloat(step) / 14
                Self.postSynthetic(.leftMouseDragged,
                                   at: CGPoint(x: x1 + (x2 - x1) * t,
                                               y: y1 + (y2 - y1) * t),
                                   windowNumber: windowNumber)
                try? await Task.sleep(nanoseconds: 25_000_000)
            }
            Self.postSynthetic(.leftMouseUp, at: CGPoint(x: x2, y: y2),
                               windowNumber: windowNumber)
            try? await Task.sleep(nanoseconds: 80_000_000)
            return ["ok": true, "action": "drag"]
        case "click":
            guard let x1 = number("x1"), let y1 = number("y1") else {
                return ["error": "x1/y1 required"]
            }
            Self.postSynthetic(.leftMouseDown, at: CGPoint(x: x1, y: y1),
                               windowNumber: windowNumber)
            Self.postSynthetic(.leftMouseUp, at: CGPoint(x: x1, y: y1),
                               windowNumber: windowNumber)
            try? await Task.sleep(nanoseconds: 60_000_000)
            return ["ok": true, "action": "click"]
        case "path":
            // 多段轨迹：down(p0) → dragged(经过每个点) → up(最后一点)
            guard let raw = body["points"] as? [[Any]], raw.count >= 2 else {
                return ["error": "points [[x,y],...] required"]
            }
            let pts: [CGPoint] = raw.compactMap { pair in
                guard pair.count >= 2,
                      let x = (pair[0] as? NSNumber)?.doubleValue,
                      let y = (pair[1] as? NSNumber)?.doubleValue else { return nil }
                return CGPoint(x: x, y: y)
            }
            guard pts.count == raw.count else { return ["error": "bad points"] }
            Self.postSynthetic(.leftMouseDown, at: pts[0], windowNumber: windowNumber)
            for p in pts.dropFirst() {
                try? await Task.sleep(nanoseconds: 20_000_000)
                Self.postSynthetic(.leftMouseDragged, at: p, windowNumber: windowNumber)
            }
            Self.postSynthetic(.leftMouseUp, at: pts[pts.count - 1],
                               windowNumber: windowNumber)
            try? await Task.sleep(nanoseconds: 80_000_000)
            return ["ok": true, "action": "path", "points": pts.count]
        case "doubleclick":
            guard let x1 = number("x1"), let y1 = number("y1") else {
                return ["error": "x1/y1 required"]
            }
            for clickCount in 1...2 {
                Self.postSynthetic(.leftMouseDown, at: CGPoint(x: x1, y: y1),
                                   windowNumber: windowNumber, clickCount: clickCount)
                Self.postSynthetic(.leftMouseUp, at: CGPoint(x: x1, y: y1),
                                   windowNumber: windowNumber, clickCount: clickCount)
            }
            try? await Task.sleep(nanoseconds: 60_000_000)
            return ["ok": true, "action": "doubleclick"]
        case "key":
            // key 不能走 Self.string：它会 trim 空白/换行，Return 会变空串。
            guard let rawKey = body["key"] as? String, !rawKey.isEmpty else {
                return ["error": "key required"]
            }
            let key: String
            switch rawKey.lowercased() {
            case "return", "enter": key = "\r"
            case "escape", "esc": key = "\u{1b}"
            case "space": key = " "
            case "tab": key = "\t"
            case "delete", "backspace": key = "\u{7f}"
            default: key = rawKey
            }
            var modifiers: NSEvent.ModifierFlags = []
            if (body["command"] as? Bool) == true
                || Self.string(body, "modifiers")?.contains("command") == true {
                modifiers.insert(.command)
            }
            if Self.string(body, "modifiers")?.contains("option") == true {
                modifiers.insert(.option)
            }
            if Self.string(body, "modifiers")?.contains("shift") == true {
                modifiers.insert(.shift)
            }
            // 编辑器模式下无 webview——直接构造 key 事件喂 app（key window
            // 首响者收，SwiftUI keyboardShortcut 收 NSEvent）。
            guard let keyEvent = NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: modifiers,
                timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: windowNumber, context: nil,
                characters: key, charactersIgnoringModifiers: key,
                isARepeat: false, keyCode: 0) else {
                return ["error": "key event construction failed"]
            }
            NSApp.sendEvent(keyEvent)
            try? await Task.sleep(nanoseconds: 40_000_000)
            return ["ok": true, "action": "key", "key": key]
        default:
            return ["error": "unknown action \(action)"]
        }
    }

    /// 目标窗号：优先 keyWindow（编辑器交互窗口），退化到主窗列表。
    static func frontDesireWindowNumber() -> Int? {
        if let key = NSApp.keyWindow?.windowNumber, key != 0 {
            return key
        }
        return frontDesireWindowNumberFallback()
    }

    /// Desire 主窗 windowNumber（on-screen、layer 0、宽 >500）。
    static func frontDesireWindowNumberFallback() -> Int? {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly],
                                              kCGNullWindowID) as? [[String: Any]] ?? []
        for entry in list where (entry["kCGWindowOwnerName"] as? String) == "Desire"
            && (entry["kCGWindowLayer"] as? Int) == 0 {
            if let bounds = entry["kCGWindowBounds"] as? [String: Any],
               (bounds["Width"] as? Double ?? 0) > 500 {
                return entry["kCGWindowNumber"] as? Int
            }
        }
        return nil
    }

    /// 真实 NSEvent 合成（编辑器测试钩子专用）：NSApp.sendEvent 直喂事件循环。
    static func postSynthetic(_ type: NSEvent.EventType, at point: CGPoint,
                                      windowNumber: Int, clickCount: Int = 1) {
        guard let event = NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: windowNumber, context: nil,
            eventNumber: 0, clickCount: clickCount,
            pressure: type == .leftMouseDown ? 1.0 : 0.0) else { return }
        // 直接投给目标窗口，不走 NSApp.sendEvent：后者对鼠标事件按屏幕位置
        // 解析目标（顶层优先），浮动面板（如独立 Agent 窗，NSFloatingWindowLevel）
        // 盖住编辑器时会把合成事件整窗截走（2026-11-09 实测：evtDown 恒 0、
        // 键事件因走 key-equivalent 链不受影响）。指定窗口投递不受覆盖物影响。
        if let window = NSApp.window(withWindowNumber: windowNumber) {
            window.sendEvent(event)
        } else {
            NSApp.sendEvent(event)
        }
    }

    static func navigate(_ rawURL: String?, index: Int?,
                                 window: String? = nil) async throws -> [String: Any] {
        guard let rawURL, !rawURL.isEmpty else { return ["error": "missing url"] }
        guard let tab = Self.tabTarget(index: index, window: window) else {
            return ["error": window == nil ? "no such tab" : "no such window/tab: \(window ?? "")"]
        }
        // 内置页面（v0.8.27）：desire://tools[/<tool>]
        if let destination = InternalPages.parse(rawURL) {
            InternalPages.open(destination, in: tab)
            return ["ok": true, "navigatedTo": destination.urlString,
                    "viewer": true, "tools": true]
        }
        tab.isOnToolsPage = false
        tab.toolsPageSelection = nil
        tab.browser.internalPage = nil
        // 本地路径直通（v0.8.12）：与 BrowsingActions.navigateToURL 同语义——
        // 存在的文件路径先于 URL 启发式（否则 /tmp/x.csv 被当搜索词）。
        if rawURL.hasPrefix("/") || rawURL.hasPrefix("~/") {
            let expanded = (rawURL as NSString).expandingTildeInPath
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: expanded, isDirectory: &isDir),
               !isDir.boolValue, let fileURL = URL(string: "file://" + expanded) {
                return try await navigate(fileURL.absoluteString, index: index, window: window)
            }
        }
        let destination = URLResolution.resolve(rawURL, settings: Settings())
        let finalURL: String
        switch destination {
        case .url(let resolved): finalURL = resolved
        case .search(let query, let engine):
            finalURL = URLResolution.searchURL(query: query, target: engine)?.absoluteString ?? rawURL
        case nil:
            return ["error": "unresolvable input"]
        }
        guard let url = URL(string: finalURL) else { return ["error": "bad url"] }
        // 网页导航必须先关掉查看器覆盖层（图片/PDF/表格等），否则查看器
        // 仍盖在新页面上（2026-11-05 踩：桥导航把编辑器留在了 YouTube 页上）。
        if !url.isFileURL {
            await MainActor.run { tab.browser.closeAllViewers() }
        }
        // 本地媒体/PDF 走专用查看器（与地址栏 navigateToURL 同一规矩——
        // WKWebView 对 file:// 媒体不渲染，直接 load 落"插件处理的加载"错误页）。
        if url.isFileURL, SelectedTabContent.isOpenableFile(url) {
            let browser = tab.browser
            let ext = url.pathExtension.lowercased()
            await MainActor.run {
                if ext == "pdf" {
                    browser.pdfViewerFileName = url.lastPathComponent
                    browser.pdfViewerReturnURL = browser.webView.url
                    browser.pdfViewerURL = url
                } else if SelectedTabContent.mediaExtensions.contains(ext) {
                    browser.mediaViewerFileName = url.lastPathComponent
                    browser.mediaViewerURL = url
                } else if BrowsingActions.tableExtensions.contains(ext) {
                    Log.agent.info("bridge navigate: spreadsheet viewer set for \(url.lastPathComponent, privacy: .public) tab=\(ObjectIdentifier(tab).hashValue) urlStringNow=\(tab.urlString.prefix(30), privacy: .public)")
                    browser.spreadsheetViewerFileName = url.lastPathComponent
                    browser.spreadsheetViewerURL = url
                    tab.isOnNewTabPage = false
                    tab.urlString = finalURL
                } else if BrowsingActions.imageExtensions.contains(ext) {
                    browser.openImageEditor(url: url,
                                            fileName: url.lastPathComponent)
                    tab.isOnNewTabPage = false
                    tab.urlString = finalURL
                } else if ext == "zip" {
                    browser.archiveViewerFileName = url.lastPathComponent
                    browser.archiveViewerURL = url
                    tab.isOnNewTabPage = false
                    tab.urlString = finalURL
                } else if ["docx", "doc", "rtf", "rtfd", "odt"].contains(ext) {
                    browser.documentViewerFileName = url.lastPathComponent
                    browser.documentViewerURL = url
                    tab.isOnNewTabPage = false
                    tab.urlString = finalURL
                } else {
                    tab.isOnNewTabPage = false
                    tab.urlString = finalURL
                    browser.webView.load(URLRequest(url: url))
                }
            }
            return ["ok": true, "navigatedTo": finalURL, "viewer": true]
        }
        tab.isOnNewTabPage = false
        tab.urlString = finalURL
        // 挂起标签先唤醒：挂起路径把 navigationDelegate 置了 nil（省资源的
        // 既有设计），直接 load 的话 didFinish/didCommit 全不来——桥拿不到
        // 任何加载完成信号（DPP 解析、isLoading 清零、pageReady 全断）。
        // unsuspend 走视图恢复链路把 delegate 重新挂上。
        if tab.isSuspended {
            (try? shared.tabManager)?.unsuspend(tab)
        }
        tab.browser.webView.load(URLRequest(url: url))
        return ["ok": true, "navigatedTo": finalURL]
    }

    static func goBack(index: Int?) async throws -> [String: Any] {
        guard let tab = shared.resolveIndex(index) else { return ["error": "no such tab"] }
        guard tab.browser.webView.canGoBack else { return ["error": "cannot go back"] }
        tab.browser.webView.goBack()
        return ["ok": true]
    }

    static func goForward(index: Int?) async throws -> [String: Any] {
        guard let tab = shared.resolveIndex(index) else { return ["error": "no such tab"] }
        guard tab.browser.webView.canGoForward else { return ["error": "cannot go forward"] }
        tab.browser.webView.goForward()
        return ["ok": true]
    }

    static func reload(index: Int?) async throws -> [String: Any] {
        guard let tab = shared.resolveIndex(index) else { return ["error": "no such tab"] }
        tab.browser.webView.reload()
        return ["ok": true]
    }

    static func newTab(url: String?, incognito: Bool, container: String?) async throws -> [String: Any] {
        let tm = try shared.tabManager
        guard let tm else { return ["error": "no tab manager"] }
        var containerID: UUID?
        var containerCreated = false
        if let container {
            // ContainerStore.shared is the UI's live instance — creating on
            // demand is write-safe; unknown names are created, not guessed.
            let store = ContainerStore.shared
            if let existing = store.containers.first(where: { $0.name == container }) {
                containerID = existing.id
            } else {
                containerID = store.addContainer(name: container).id
                containerCreated = true
            }
        }
        let before = tm.tabs.count
        let existing = Set(tm.tabs.map(\.id))
        // 自动化标签与 UI 标签同配置：此前缺省参数（videoAdBlocker/contentBlocker
        // 全 nil）让桥开的标签没有视频广告 CSS/反拦截脚本，E2E 与真人看到的
        // 页面不是同一个东西。
        let appState = AppState.live
        tm.addTab(url: url, incognito: incognito,
                  javaScriptEnabled: appState?.settings.isJavaScriptEnabled ?? true,
                  contentBlocker: appState?.contentBlocker,
                  videoAdBlocker: appState?.videoAdBlocker,
                  autoPlayPolicy: appState?.settings.autoPlayPolicy ?? .requireUserAction,
                  containerID: containerID)
        if let destination = InternalPages.parse(url),
           let created = tm.tabs.first(where: { !existing.contains($0.id) }) {
            InternalPages.open(destination, in: created)
        }
        return ["ok": true, "index": before, "count": tm.tabs.count,
                "containerCreated": containerCreated]
    }

    static func closeTab(index: Int?) async throws -> [String: Any] {
        let tm = try shared.tabManager
        guard let tm else { return ["error": "no tab manager"] }
        let target = index ?? tm.selectedIndex
        tm.closeTab(at: target)
        return ["ok": true, "count": tm.tabs.count]
    }

    static func switchTab(index: Int) async throws -> [String: Any] {
        let tm = try shared.tabManager
        guard let tm else { return ["error": "no tab manager"] }
        guard tm.tabs.indices.contains(index) else { return ["error": "index out of range"] }
        tm.selectTab(at: index)
        return ["ok": true, "selected": index]
    }

    static func pageText(index: Int?) async throws -> [String: Any] {
        guard let tab = shared.resolveIndex(index) else { return ["error": "no such tab"] }
        let text: String = await withCheckedContinuation { continuation in
            tab.browser.webView.evaluateJavaScript(
                "(document.body && document.body.innerText || '').substring(0, 20000)"
            ) { result, _ in
                continuation.resume(returning: (result as? String) ?? "")
            }
        }
        return ["text": text]
    }

    static func pageMeta(index: Int?) async throws -> [String: Any] {
        guard let tab = shared.resolveIndex(index) else { return ["error": "no such tab"] }
        return [
            "url": tab.browser.webView.url?.absoluteString ?? tab.urlString,
            "title": tab.browser.webView.title ?? tab.browser.pageTitle,
            "isLoading": tab.isLoading,
            "zoom": tab.browser.pageZoom,
            "error": tab.browser.lastError?.localizedDescription ?? NSNull(),
            "insecureFallback": tab.browser.insecureFallbackURL?.absoluteString ?? "",
            "mixedContent": tab.browser.mixedContentTotal,
            "mixedContentScripts": tab.browser.mixedContentScripts,
        ]
    }

    /// Full-page PDF of a tab → home directory, <dataDir>/Automation/ for hermetic instances (no save panel; the
    /// MCP/drive path). createPDF captures the whole scrollable content.
    static func fullPageScreenshot(index: Int?) async throws -> [String: Any] {
        guard let tab = shared.resolveIndex(index), !tab.isOnNewTabPage else {
            return ["error": "no such tab"]
        }
        let pdf: Data = await withCheckedContinuation { continuation in
            tab.browser.webView.createPDF(configuration: WKPDFConfiguration()) { result in
                switch result {
                case .success(let data): continuation.resume(returning: data)
                case .failure: continuation.resume(returning: Data())
                }
            }
        }
        guard !pdf.isEmpty else { return ["error": "pdf capture failed"] }
        let path = AutomationOutput.path("desire_fullpage.pdf")
        try pdf.write(to: URL(fileURLWithPath: path))
        return ["path": path, "bytes": pdf.count]
    }

    /// Full-page PNG long image(s) of a tab (v0.8.91). Body:
    /// `{index?, format:"png", dir?, base?, scale?}`; default output is
    /// same directory as the PDF (multi-segment: -01, -02…, top to bottom).
    static func fullPageScreenshotPNG(index: Int?, body: [String: Any]) async throws -> [String: Any] {
        guard let tab = shared.resolveIndex(index), !tab.isOnNewTabPage else {
            return ["error": "no such tab"]
        }
        let customDir = Self.string(body, "dir") ?? ""
        let directory = customDir.isEmpty
            ? AutomationOutput.directory
            : URL(fileURLWithPath: (customDir as NSString).expandingTildeInPath, isDirectory: true)
        let baseName = Self.string(body, "base").flatMap { $0.isEmpty ? nil : $0 } ?? "desire_fullpage"
        let scale = (body["scale"] as? NSNumber)?.doubleValue ?? 2
        // 默认落点才清上一轮的同名产物（用户给了目录就不动里面的文件）。
        if customDir.isEmpty {
            let stem = (baseName as NSString).deletingPathExtension
            if let stale = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) {
                for url in stale where url.lastPathComponent.hasPrefix(stem) && url.pathExtension == "png" {
                    try? FileManager.default.removeItem(at: url)
                }
            }
        }
        do {
            let output = try await FullPageCapture.captureToFile(
                webView: tab.browser.webView, directory: directory,
                baseName: baseName, preferredScale: scale)
            let files: [[String: Any]] = output.files.map { file in
                let attributes = try? FileManager.default.attributesOfItem(atPath: file.url.path)
                let bytes = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
                return ["path": file.url.path, "width": file.width, "height": file.height, "bytes": bytes]
            }
            return ["format": "png", "scale": output.scale, "downgraded": output.downgraded,
                    "split": output.split, "truncated": output.truncated,
                    "count": output.files.count, "files": files]
        } catch {
            return ["error": "png capture failed: \(error.localizedDescription)"]
        }
    }

    // MARK: - 窗口捕获（v0.8.91 件 3）

    /// 截图/捕获能力状态：屏幕录制权限 + 当前截图会话占用的窗口。
    static func captureStatus() -> [String: Any] {
        [
            "screenRecording": WindowCapture.hasPermission,
            "overlayWindowIDs": Array(ScreenshotSession.activeOverlayWindowIDs),
        ]
    }

    static func captureWindowJSON(_ window: SCWindow) -> [String: Any] {
        [
            "id": window.windowID,
            "title": window.title ?? "",
            "app": window.owningApplication?.applicationName ?? "",
            "bundle": window.owningApplication?.bundleIdentifier ?? "",
            "layer": window.windowLayer,
            "frame": ["x": window.frame.minX, "y": window.frame.minY,
                      "w": window.frame.width, "h": window.frame.height],
        ]
    }

    /// 可截窗口列表（前→后；已排除截图面板自身）。无权限时 windows 为空。
    static func captureWindows() async -> [String: Any] {
        let windows = await WindowCapture.shareableWindows(excluding: ScreenshotSession.activeOverlayWindowIDs)
        return ["screenRecording": WindowCapture.hasPermission,
                "windows": windows.map(Self.captureWindowJSON)]
    }

    /// 某个全局屏幕坐标（左下原点）下会拾取到哪个窗口。
    static func capturePick(body: [String: Any]) async -> [String: Any] {
        guard let x = body["x"] as? NSNumber, let y = body["y"] as? NSNumber else {
            return ["error": "x and y are required (global screen coordinates, origin bottom-left)"]
        }
        let windows = await WindowCapture.shareableWindows(excluding: ScreenshotSession.activeOverlayWindowIDs)
        guard let picked = WindowCapture.pick(windows, at: CGPoint(x: x.doubleValue, y: y.doubleValue)) else {
            return ["error": "no window at that point"]
        }
        return ["window": captureWindowJSON(picked)]
    }

    /// 截一个窗口：按标题子串（可再按 bundle 限定）或按屏幕坐标点选。
    /// 默认落主目录（封闭实例落 <dataDir>/Automation/）。
    static func screenshotWindow(body: [String: Any]) async -> [String: Any] {
        guard WindowCapture.hasPermission else {
            return ["error": "screen recording permission is required"]
        }
        let windows = await WindowCapture.shareableWindows(excluding: ScreenshotSession.activeOverlayWindowIDs)
        let target: SCWindow?
        if let x = body["x"] as? NSNumber, let y = body["y"] as? NSNumber {
            target = WindowCapture.pick(windows, at: CGPoint(x: x.doubleValue, y: y.doubleValue))
        } else {
            target = WindowCapture.match(windows, title: Self.string(body, "title") ?? "",
                                         bundle: Self.string(body, "bundle"))
        }
        guard let target else { return ["error": "no matching window"] }
        let frame = target.frame
        let center = CGPoint(x: frame.midX, y: frame.midY)
        let scale = (NSScreen.screens.first { $0.frame.contains(center) } ?? NSScreen.main)?.backingScaleFactor ?? 2
        do {
            let cgImage = try await WindowCapture.capture(window: target, scale: scale)
            guard let png = NSBitmapImageRep(cgImage: cgImage).representation(using: .png, properties: [:]) else {
                return ["error": "png encode failed"]
            }
            let customDir = Self.string(body, "dir") ?? ""
            let directory = customDir.isEmpty
                ? AutomationOutput.directory
                : URL(fileURLWithPath: (customDir as NSString).expandingTildeInPath, isDirectory: true)
            let baseName = Self.string(body, "base").flatMap { $0.isEmpty ? nil : $0 } ?? "desire_window"
            let url = directory.appendingPathComponent("\(baseName).png")
            try png.write(to: url, options: .atomic)
            var result: [String: Any] = [
                "path": url.path, "width": cgImage.width, "height": cgImage.height, "scale": scale,
            ]
            for (key, value) in captureWindowJSON(target) { result[key] = value }
            return result
        } catch {
            return ["error": "window capture failed: \(error.localizedDescription)"]
        }
    }

    // MARK: - 出声标签中心（v0.8.91 件 6）

    static func audioTabs() -> (tabs: [Tab], audible: [Int], target: Int?) {
        guard let manager = TabSessionCoordinator.shared.activeTabManager else { return ([], [], nil) }
        let tabs = manager.tabs
        let rows = tabs.map {
            AudioTabCenterCore.Row(id: $0.id.uuidString, title: $0.displayTitle, lastAccessed: $0.lastAccessed,
                                   isPlaying: $0.isPlayingAudio, isMuted: $0.audioMuted)
        }
        func indexOf(_ id: String) -> Int? {
            tabs.firstIndex { $0.id.uuidString == id }
        }
        return (tabs, AudioTabCenterCore.audible(rows).compactMap { indexOf($0.id) },
                AudioTabCenterCore.mediaTarget(rows).flatMap { indexOf($0.id) })
    }

    static func mediaAudio() -> [String: Any] {
        let (tabs, audible, target) = audioTabs()
        var result: [String: Any] = [
            "count": audible.count,
            "audible": audible.map { ["index": $0, "title": tabs[$0].displayTitle, "muted": tabs[$0].audioMuted] as [String: Any] },
        ]
        if let target { result["target"] = target }
        return result
    }

    static func mediaPause(body: [String: Any]) -> [String: Any] {
        let (tabs, audible, target) = audioTabs()
        let targets: [Int]
        if body["all"] as? Bool == true {
            targets = audible
        } else if let index = body["index"] as? Int, tabs.indices.contains(index) {
            targets = [index]
        } else {
            targets = target.map { [$0] } ?? []
        }
        for index in targets {
            tabs[index].pausePlayingMedia()
        }
        return ["ok": true, "targeted": targets]
    }

    // MARK: - 右键菜单条目（v0.8.91 件 5）

    /// 右键菜单会给某个目标出哪些条目——与真实菜单同一个模型（条目 id + 当前语言文案）。
    static func contextMenuEntries(_ query: [String: String]) -> [String: Any] {
        let info = PageContextMenuModel.Info(imageUrl: Self.string(query, "imageUrl") ?? "",
                                             linkUrl: Self.string(query, "linkUrl") ?? "",
                                             selection: Self.string(query, "selection") ?? "")
        let entries = PageContextMenuModel.entries(for: info)
        let ids = PageContextMenuModel.ids(for: entries)
        return ["ids": ids,
                "titles": Dictionary(uniqueKeysWithValues: ids.map { ($0, PageContextMenuModel.title(for: $0)) })]
    }

    // MARK: - 贴图（v0.8.91 件 2）

    static func pinID(_ body: [String: Any]) -> UUID? {
        UUID(uuidString: Self.string(body, "id") ?? "")
    }

    static func point(_ body: [String: Any], x keyX: String, y keyY: String) -> CGPoint? {
        guard let x = body[keyX] as? NSNumber, let y = body[keyY] as? NSNumber else { return nil }
        return CGPoint(x: x.doubleValue, y: y.doubleValue)
    }

    static func pinFound(_ id: UUID) -> Bool {
        PinStore.shared.pins.contains { $0.id == id }
    }

    /// 贴图的创建 / 修改 / 关闭。create：给了 path 就贴文件，否则贴剪贴板里的图片。
    /// update 的 rotation 是相对角度（+90 = 顺时针转一格）。
    static func pinsCommand(body: [String: Any]) -> [String: Any] {
        let store = PinStore.shared
        switch Self.string(body, "action") ?? "" {
        case "create":
            let center = point(body, x: "cx", y: "cy")
            if let path = Self.string(body, "path"), !path.isEmpty {
                do {
                    let id = try store.pinFile(path: (path as NSString).expandingTildeInPath, at: center)
                    return ["ok": true, "id": id.uuidString]
                } catch {
                    return ["error": error.localizedDescription]
                }
            }
            guard let id = store.pinClipboardImage(at: center) else {
                return ["error": "no image in the clipboard"]
            }
            return ["ok": true, "id": id.uuidString]
        case "update":
            guard let id = pinID(body), pinFound(id) else { return ["error": "id of an existing pin is required"] }
            if let scale = body["scale"] as? NSNumber {
                store.setScale(CGFloat(scale.doubleValue), for: id, anchorScreenPoint: point(body, x: "ax", y: "ay"))
            }
            if let opacity = body["opacity"] as? NSNumber { store.setOpacity(opacity.doubleValue, for: id) }
            if let rotation = body["rotation"] as? NSNumber { store.rotate(by: rotation.doubleValue, for: id) }
            if let frame = body["frame"] as? [String: Any],
               let x = frame["x"] as? NSNumber, let y = frame["y"] as? NSNumber,
               let w = frame["w"] as? NSNumber, let h = frame["h"] as? NSNumber {
                store.moveTo(CGRect(x: x.doubleValue, y: y.doubleValue, width: w.doubleValue, height: h.doubleValue), for: id)
            }
            if let collapsed = body["collapsed"] as? Bool, store.isCollapsed(id) != collapsed {
                store.toggleCollapsed(for: id)
            }
            return ["ok": true]
        case "close":
            guard let id = pinID(body) else { return ["error": "id is required"] }
            store.close(id)
            return ["ok": true, "count": store.pins.count]
        case "closeAll":
            store.closeAll()
            return ["ok": true, "count": 0]
        default:
            return ["error": "unknown action (create | update | close | closeAll | handoff)"]
        }
    }

    static func pinOCR(body: [String: Any]) async -> [String: Any] {
        guard let id = pinID(body), pinFound(id) else { return ["error": "id of an existing pin is required"] }
        do {
            return ["ok": true, "text": try await PinStore.shared.ocr(id)]
        } catch {
            return ["error": error.localizedDescription]
        }
    }

    /// 某个全局屏幕坐标处的像素颜色（"RRGGBB"）；点不在图上 → color 为空。
    static func pinColor(body: [String: Any]) -> [String: Any] {
        guard let id = pinID(body), pinFound(id) else { return ["error": "id of an existing pin is required"] }
        guard let at = point(body, x: "x", y: "y") else { return ["error": "x and y are required (global screen coordinates, origin bottom-left)"] }
        var result: [String: Any] = ["ok": true]
        if let hex = PinStore.shared.colorHex(at: at, for: id) { result["color"] = hex }
        return result
    }

    // MARK: - GIF 录制（v0.8.91 件 4）

    static func gifDirectory(_ body: [String: Any]) -> URL {
        let custom = Self.string(body, "dir") ?? ""
        return custom.isEmpty
            ? StorageRoot.requiredDownloadsDirectory
            : URL(fileURLWithPath: (custom as NSString).expandingTildeInPath, isDirectory: true)
    }

    /// 录制目标：解析收口在 `GIFRecorder.resolveTarget`（Agent 工具 `recordGIF` 同一份）；
    /// 这里只把请求体拆成参数、把错误转成 `error` 文案。
    static func gifTarget(_ body: [String: Any]) async -> (target: GIFRecorder.Target?, error: String?) {
        var region: CGRect?
        if let rect = body["region"] as? [String: Any],
           let x = rect["x"] as? NSNumber, let y = rect["y"] as? NSNumber,
           let w = rect["w"] as? NSNumber, let h = rect["h"] as? NSNumber {
            region = CGRect(x: x.doubleValue, y: y.doubleValue, width: w.doubleValue, height: h.doubleValue)
        }
        var point: CGPoint?
        if let x = body["x"] as? NSNumber, let y = body["y"] as? NSNumber {
            point = CGPoint(x: x.doubleValue, y: y.doubleValue)
        }
        do {
            let target = try await GIFRecorder.resolveTarget(
                region: region, point: point,
                title: Self.string(body, "title") ?? "", bundle: Self.string(body, "bundle"))
            return (target, nil)
        } catch {
            return (nil, error.localizedDescription)
        }
    }

    static func gifJSON(_ output: GIFRecorder.Output) -> [String: Any] {
        let attributes = try? FileManager.default.attributesOfItem(atPath: output.url.path)
        let bytes = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
        return ["path": output.url.path, "frames": output.frames, "width": output.width,
                "height": output.height, "bytes": bytes, "ffmpeg": output.usedFFmpeg]
    }

    static func gifStart(_ body: [String: Any]) async -> [String: Any] {
        guard WindowCapture.hasPermission else { return ["error": "screen recording permission is required"] }
        guard !GIFRecorder.shared.isRecording, !GIFRecordingSession.isActive else {
            return ["error": "a recording is already in progress"]
        }
        let (target, targetError) = await gifTarget(body)
        if let targetError { return ["error": targetError] }
        guard let target else { return ["error": "no target"] }
        let fps = GIFPolicy.normalizedFrameRate(Int((body["fps"] as? NSNumber)?.intValue ?? 0))
        do {
            try await GIFRecorder.shared.start(target: target, fps: fps, outputDirectory: gifDirectory(body))
            return ["ok": true, "fps": fps, "maxDuration": GIFPolicy.maxDuration]
        } catch {
            return ["error": error.localizedDescription]
        }
    }

    static func gifStop() async -> [String: Any] {
        do {
            var result = gifJSON(try await GIFRecorder.shared.stop())
            result["ok"] = true
            return result
        } catch {
            return ["error": error.localizedDescription]
        }
    }

    static func gifCancel() async -> [String: Any] {
        await GIFRecorder.shared.cancel()
        return ["ok": true]
    }

    static func gifStatus() -> [String: Any] {
        let startedAt = GIFRecorder.shared.startedAt
        return ["recording": GIFRecorder.shared.isRecording,
                "frames": GIFRecorder.shared.frameCount,
                "elapsed": startedAt.map { Date().timeIntervalSince($0) } ?? 0,
                "maxDuration": GIFPolicy.maxDuration,
                "screenRecording": WindowCapture.hasPermission]
    }

    /// 一步到位：开始 → 等 `duration` 秒 → 停止并编码。
    static func gifRecord(body: [String: Any]) async -> [String: Any] {
        let started = await gifStart(body)
        guard started["ok"] as? Bool == true else { return started }
        let requested = (body["duration"] as? NSNumber)?.doubleValue ?? 3
        let duration = min(GIFPolicy.maxDuration, max(0.5, requested))
        try? await Task.sleep(for: .seconds(duration))
        return await gifStop()
    }

    // MARK: - 素材互通（v0.8.91 件 10）

    /// 当前会话的白板——与 `POST /whiteboard` 同一解析（显式 conversationId，否则投递目标）。
    static func handoffBoard(_ body: [String: Any]) -> WhiteboardSpec {
        WhiteboardStore.shared.board(
            for: Self.string(body, "conversationId")
                ?? AgentScheduler.shared.deliveryTarget?.conversationId?.uuidString)
    }

    static func handoffDirectory(_ body: [String: Any]) -> URL? {
        Self.string(body, "dir").flatMap {
            $0.isEmpty ? nil : URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath, isDirectory: true)
        }
    }

    /// 白板导出：面板"去向"菜单与 VideoPro 用的就是这一批文件。
    /// 素材互通的错误回执：失败类型给稳定英文码（`message` 另带本地化文案）。
    static func handoffError(_ error: any Error) -> [String: Any] {
        guard let failure = error as? CreativeHandoffActions.Failure else {
            return ["error": error.localizedDescription]
        }
        var reply: [String: Any] = ["error": failure.code]
        if let message = failure.errorDescription, !message.isEmpty { reply["message"] = message }
        return reply
    }

    static func whiteboardExport(body: [String: Any]) async -> [String: Any] {
        let format = (Self.string(body, "format") ?? "png").lowercased()
        let board = handoffBoard(body)
        if format == "pptx" {
            // 白板 → 可编辑演示稿（v0.9.3 件 7-2），与面板导出同一 writer。
            guard !board.blocks.isEmpty else { return ["error": "whiteboard is empty"] }
            let deck = await WhiteboardPPTXExport.deck(board: board)
            let dir = handoffDirectory(body) ?? StorageRoot.requiredDownloadsDirectory
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let stamp = ISO8601DateFormatter().string(from: Date())
                .replacingOccurrences(of: ":", with: "-")
            let url = dir.appendingPathComponent("白板-\(stamp).pptx")
            guard PresentationWriter.write(deck, to: url) else { return ["error": "pptx write failed"] }
            return ["ok": true, "format": "pptx", "folder": dir.path,
                    "count": 1, "slides": deck.slides.count,
                    "files": [["index": 1, "path": url.path, "name": url.lastPathComponent,
                               "block": "board"]]]
        }
        guard format == "png" else {
            return ["error": "format must be png | pptx"]
        }
        let perBlock = (body["perBlock"] as? NSNumber)?.boolValue ?? false
        let width = CGFloat((body["width"] as? NSNumber)?.doubleValue ?? 1280)
        do {
            let files = try await CreativeHandoffActions.exportBoardPNGs(
                board: board, width: width, perBlock: perBlock, directory: handoffDirectory(body))
            return ["ok": true, "format": "png", "perBlock": perBlock, "width": Int(width),
                    "folder": files.first?.deletingLastPathComponent().path ?? "",
                    "count": files.count,
                    "files": files.enumerated().map { index, url in
                        ["index": index + 1, "path": url.path, "name": url.lastPathComponent,
                         "block": perBlock && board.blocks.indices.contains(index)
                             ? board.blocks[index].type : "board"] as [String: Any]
                    }]
        } catch {
            return handoffError(error)
        }
    }

    static func creativeHandoff(body: [String: Any]) async -> [String: Any] {
        guard let destination = CreativeHandoff.Destination(rawValue: Self.string(body, "destination") ?? "") else {
            return ["error": "destination must be imagePro | whiteboard | videoPro | pin | phone"]
        }
        // 另存是交互式的存储面板——桥不提供。
        guard destination != .saveAs else { return ["error": "saveAs is interactive (menu only)"] }
        let source = Self.string(body, "source") ?? (Self.string(body, "path") == nil ? "clipboard" : "file")
        do {
            let receipt: CreativeHandoffActions.Receipt
            if source == "whiteboard" {
                let mode = CreativeHandoff.BoardMode(rawValue: Self.string(body, "mode") ?? "") ?? .whole
                let motion = (body["motion"] as? NSNumber)?.boolValue ?? true
                receipt = try await CreativeHandoffActions.sendBoard(
                    destination, board: handoffBoard(body), mode: mode, motion: motion,
                    directory: handoffDirectory(body))
            } else {
                receipt = try await CreativeHandoffActions.send(destination, asset: try handoffAsset(body))
            }
            return handoffJSON(receipt)
        } catch {
            return handoffError(error)
        }
    }

    static func handoffAsset(_ body: [String: Any]) throws -> CreativeHandoffActions.Asset {
        if let raw = Self.string(body, "path"), !raw.isEmpty {
            let url = URL(fileURLWithPath: (raw as NSString).expandingTildeInPath)
            return CreativeHandoffActions.Asset(title: Self.string(body, "title") ?? url.lastPathComponent,
                                                fileURL: url, remoteURL: Self.string(body, "url"))
        }
        guard let image = NSPasteboard.general.readObjects(forClasses: [NSImage.self], options: nil)?
            .compactMap({ $0 as? NSImage }).first else {
            throw CreativeHandoffActions.Failure.noImage
        }
        return CreativeHandoffActions.Asset(title: Self.string(body, "title") ?? "Clipboard image", image: image)
    }

    /// 贴图的去向——与贴图右键菜单同一条路（CreativeHandoffActions.send）。
    static func pinHandoff(body: [String: Any]) async -> [String: Any] {
        guard let id = pinID(body), pinFound(id) else { return ["error": "id of an existing pin is required"] }
        guard let destination = CreativeHandoff.Destination(rawValue: Self.string(body, "destination") ?? ""),
              destination != .saveAs else {
            return ["error": "destination must be imagePro | whiteboard | videoPro | pin | phone"]
        }
        guard let asset = CreativeHandoffActions.pinAsset(id) else {
            return ["error": "could not read the pinned image"]
        }
        do {
            return handoffJSON(try await CreativeHandoffActions.send(destination, asset: asset))
        } catch {
            return handoffError(error)
        }
    }

    static func handoffJSON(_ receipt: CreativeHandoffActions.Receipt) -> [String: Any] {
        var out: [String: Any] = ["ok": true]
        if !receipt.message.isEmpty { out["message"] = receipt.message }
        if let session = receipt.imageSessionID { out["imageSession"] = session }
        if let session = receipt.videoSessionID { out["videoSession"] = session }
        if !receipt.clipIDs.isEmpty { out["clips"] = receipt.clipIDs }
        if !receipt.files.isEmpty { out["files"] = receipt.files }
        if let pin = receipt.pinID { out["pinId"] = pin }
        if receipt.blocksAdded > 0 { out["blocksAdded"] = receipt.blocksAdded }
        return out
    }

    // MARK: - 讲解视频（v0.8.91 件 12）

    /// 启动讲解视频：请求体 = Agent 工具 `makeExplainer` 的参数（storyboard / title /
    /// preset / language / length / canvas），画面取 `index` 指定（默认选中）标签页。
    /// `wait: true` 等到终态再回（E2E 用）；默认立刻回 id。
    static func explainerStart(body: [String: Any]) async -> [String: Any] {
        let tab = shared.resolveIndex(Self.index(body))
        switch ExplainerComposer.request(from: body, webView: tab?.browser.webView, conversationID: nil) {
        case .failure(let message):
            return ["error": message.errorDescription ?? "invalid explainer request"]
        case .success(let request):
            switch ExplainerComposer.shared.start(request) {
            case .failure(let error):
                return ["error": error.localizedDescription]
            case .success(let id):
                if (body["wait"] as? NSNumber)?.boolValue == true {
                    // 批量每源一条片：等待上限按来源数放宽。
                    return await explainerWait(id: id, timeout: request.isBatch ? 90 + 150 * Double(request.sources.count) : 240)
                }
                var out: [String: Any] = ["ok": true, "id": id.uuidString]
                out.merge(ExplainerComposer.shared.status(id: id) ?? [:]) { _, new in new }
                return out
            }
        }
    }

    static func explainerWait(id: UUID, timeout: TimeInterval = 240) async -> [String: Any] {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if let status = ExplainerComposer.shared.status(id: id),
               ["done", "failed", "cancelled"].contains(status["state"] as? String ?? "") {
                return status
            }
            try? await Task.sleep(for: .milliseconds(250))
        }
        return ["error": "timeout waiting for explainer \(id.uuidString)", "id": id.uuidString]
    }

    static func explainerStatus(id: String?) -> [String: Any] {
        guard let id, !id.isEmpty else { return ["jobs": ExplainerComposer.shared.list(limit: 20)] }
        guard let uuid = UUID(uuidString: id), let status = ExplainerComposer.shared.status(id: uuid) else {
            return ["error": "no explainer job with id \(id)"]
        }
        return status
    }

    static func explainerCancel(id: String) -> [String: Any] {
        guard let uuid = UUID(uuidString: id) else { return ["error": "bad id"] }
        ExplainerComposer.shared.cancel(uuid)
        return ["ok": true]
    }

    static func explainerOpen(id: String) -> [String: Any] {
        guard let uuid = UUID(uuidString: id) else { return ["error": "bad id"] }
        guard ExplainerComposer.shared.openInVideoPro(id: uuid) else {
            return ["error": "no finished explainer job with id \(id)"]
        }
        return ["ok": true]
    }

    /// PNG snapshot of the selected tab's webview, written next to the
    /// project so external drivers can read it.
    /// Viewport snapshot of any tab (default selected). `inline` returns the
    /// PNG base64-encoded in the response (MCP resources read it directly);
    /// otherwise the PNG lands in AutomationOutput.directory (home; hermetic instances keep it under the data dir).
    static func screenshot(index: Int?, inline: Bool) async throws -> [String: Any] {
        guard let tab = shared.resolveIndex(index) else { return ["error": "no such tab"] }
        let image: NSImage? = await withCheckedContinuation { continuation in
            tab.browser.webView.takeSnapshot(with: nil) { image, _ in
                continuation.resume(returning: image)
            }
        }
        guard let image,
              let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else {
            return ["error": "snapshot failed"]
        }
        let dims = ["width": rep.pixelsWide, "height": rep.pixelsHigh]
        if inline {
            var result: [String: Any] = ["base64": png.base64EncodedString()]
            result.merge(dims) { _, new in new }
            return result
        }
        let path = AutomationOutput.path("desire_automation.png")
        try png.write(to: URL(fileURLWithPath: path))
        var result: [String: Any] = ["path": path]
        result.merge(dims) { _, new in new }
        return result
    }

    /// Window/view geometry snapshot — the diagnostic for fullscreen and
    /// panel bugs, which are all about who owns which frame. Reports the web
    /// view's own frame plus every window's frame, style mask and screen, so
    /// a mismatch (e.g. a fullscreen window hosting a web view still sized to
    /// the browser window, or SwiftUI re-laying-out a web view WebKit
    /// reparented into its fullscreen window) is visible without screen
    /// capture.
    static func geometry(index: Int?) throws -> [String: Any] {
        guard let tab = shared.resolveIndex(index) else { return ["error": "no such tab"] }
        let webView = tab.browser.webView

        func rect(_ r: CGRect) -> [Double] {
            [Double(r.origin.x), Double(r.origin.y), Double(r.size.width), Double(r.size.height)]
        }

        var chain: [String] = []
        var view: NSView? = webView
        while let current = view {
            let frame = current.frame
            chain.append("\(type(of: current)) \(Int(frame.width))x\(Int(frame.height))@\(Int(frame.origin.x)),\(Int(frame.origin.y))")
            view = current.superview
        }

        // Subview tree (depth-limited) — shows WebKit's fullscreen
        // placeholder and its VisionKit image-analysis overlay when present.
        func tree(_ root: NSView, depth: Int) -> [String] {
            guard depth > 0 else { return [] }
            var out: [String] = []
            for sub in root.subviews {
                let f = sub.frame
                var line = "\(type(of: sub)) \(Int(f.origin.x)),\(Int(f.origin.y)) \(Int(f.width))x\(Int(f.height))"
                if sub.isHidden { line += " hidden" }
                out.append(line)
                out.append(contentsOf: tree(sub, depth: depth - 1).map { "  " + $0 })
            }
            return out
        }

        let windows: [[String: Any]] = NSApp.windows.map { window in
            var entry: [String: Any] = [
                "class": String(describing: type(of: window)),
                "frame": rect(window.frame),
                "contentLayout": rect(window.contentLayoutRect),
                "styleMask": Int(window.styleMask.rawValue),
                "isFullScreen": window.styleMask.contains(.fullScreen),
                "isKey": window.isKeyWindow,
                "visible": window.isVisible,
                "number": window.windowNumber,
            ]
            if let screen = window.screen {
                entry["screenFrame"] = rect(screen.frame)
                entry["screenVisibleFrame"] = rect(screen.visibleFrame)
            }
            if window === webView.window { entry["hostsWebView"] = true }
            return entry
        }

        return [
            "webViewFrame": rect(webView.frame),
            "webViewBounds": rect(webView.bounds),
            "webViewWindowNumber": webView.window?.windowNumber ?? -1,
            "webViewWindowClass": webView.window.map { String(describing: type(of: $0)) } ?? "nil",
            "webViewSuperviewClass": webView.superview.map { String(describing: type(of: $0)) } ?? "nil",
            "viewChain": chain,
            "webViewSubviews": tree(webView, depth: 3),
            "fullscreenState": String(describing: webView.fullscreenState),
            "windows": windows,
        ]
    }

    /// 调试面板的自动化入口：`/devtools/eval` 走控制台的 REPL 路径（执行 + 把
    /// 输入与结果写进日志），`/devtools/inspect` 用内置元素拾取器把某个选择器
    /// 的结果填进 Element 页签（无需真的点页面），`GET /devtools` 给出面板状态。
    static func devToolsEval(js: String, index: Int?) async throws -> [String: Any] {
        guard let tab = shared.resolveIndex(index) else { return ["error": "no such tab"] }
        guard let store = AppState.live?.devToolsStore else { return ["error": "app state not ready"] }
        guard !js.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return ["error": "empty js"]
        }
        await store.evaluateConsoleInput(js, in: tab.browser.webView, tabID: tab.id)
        return [
            "ok": true,
            "tab": tab.id.uuidString,
            "consoleCount": store.consoleMessages.count,
            "last": store.consoleMessages.suffix(2).map { ["\($0.level.rawValue)": $0.message] },
        ]
    }

    static func devToolsInspect(selector: String, index: Int?) async throws -> [String: Any] {
        guard let tab = shared.resolveIndex(index) else { return ["error": "no such tab"] }
        guard let store = AppState.live?.devToolsStore else { return ["error": "app state not ready"] }
        let trimmed = selector.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ["error": "empty selector"] }
        let webView = tab.browser.webView
        let escaped = trimmed
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "'", with: "\\'")
        tab.browser.elementPickIntent = .devTools
        tab.browser.isPickingElement = true
        webView.evaluateJavaScript(WebView.pickerJS, in: nil, in: .page, completionHandler: nil)
        try await Task.sleep(for: .milliseconds(250))
        let clickJS = """
        (function() {
            var el = document.querySelector('\(escaped)');
            if (!el) return 'not-found';
            el.dispatchEvent(new MouseEvent('click', { bubbles: true, cancelable: true, view: window }));
            return 'clicked';
        })()
        """
        let result: String = await withCheckedContinuation { continuation in
            webView.evaluateJavaScript(clickJS) { value, _ in
                continuation.resume(returning: (value as? String) ?? "nil")
            }
        }
        try await Task.sleep(for: .milliseconds(250))
        store.setActivePanel(.element)
        let element = store.inspectedElement
        return [
            "ok": result == "clicked",
            "result": result,
            "selector": element?.selector ?? "",
            "cssPath": element?.cssPath ?? "",
            "matchingRules": (element?.matchingRules ?? []).map { ["selector": $0.selector, "css": $0.css] },
            "crossOriginSheets": element?.crossOriginSheets ?? 0,
        ]
    }

    /// 改元素的内联样式 / 属性（值为空串 = 删除）。等价于 Element 页签里的编辑。
    static func devToolsEdit(
        selector: String,
        style: [String: String],
        attributes: [String: String],
        index: Int?
    ) async throws -> [String: Any] {
        guard let tab = shared.resolveIndex(index) else { return ["error": "no such tab"] }
        guard let store = AppState.live?.devToolsStore else { return ["error": "app state not ready"] }
        guard !selector.isEmpty else { return ["error": "empty selector"] }
        let webView = tab.browser.webView
        for (name, value) in style {
            await store.setElementStyle(selector: selector, name: name, value: value.isEmpty ? nil : value, in: webView)
        }
        for (name, value) in attributes {
            await store.setElementAttribute(selector: selector, name: name, value: value.isEmpty ? nil : value, in: webView)
        }
        return [
            "ok": true,
            "selector": store.inspectedElement?.selector ?? "",
            "attributes": store.inspectedElement?.attributes ?? [:],
            "inlineStyles": store.inspectedElement?.cssProperties.map(\.name) ?? [],
        ]
    }

    /// 当前标签页数据存储里的 Cookie 与 Web 存储（Application 页签的数据源）。
    static func devToolsApplication(index: Int?) async throws -> [String: Any] {
        guard let tab = shared.resolveIndex(index) else { return ["error": "no such tab"] }
        guard let store = AppState.live?.devToolsStore else { return ["error": "app state not ready"] }
        let webView = tab.browser.webView
        let cookies = await store.loadCookies(in: webView.configuration.websiteDataStore)
        let local = await store.loadWebStorage(kind: .local, in: webView)
        let session = await store.loadWebStorage(kind: .session, in: webView)
        let extensions = store.extensionStorageSnapshots()
        let databases = await store.loadIndexedDB(in: webView)
        let caches = await store.loadCacheStorage(in: webView)
        let workers = await store.loadServiceWorkers(in: webView)
        return [
            "section": store.applicationSection.rawValue,
            "extensions": extensions.map { snapshot in
                [
                    "id": snapshot.id,
                    "name": snapshot.name,
                    "count": snapshot.items.count,
                    "sample": snapshot.items.keys.sorted().prefix(8).map { $0 },
                    "keys": snapshot.items.keys.sorted(),
                ] as [String: Any]
            },
            "cookies": [
                "count": cookies.count,
                "httpOnly": cookies.filter(\.isHttpOnly).count,
                "sample": cookies.prefix(8).map { "\($0.name)@\($0.domain)" },
            ],
            "localStorage": [
                "count": local.count,
                "sample": local.prefix(8).map(\.key),
            ],
            "sessionStorage": [
                "count": session.count,
                "sample": session.prefix(8).map(\.key),
            ],
            "indexedDB": [
                "count": databases.count,
                "sample": databases.prefix(8).map { "\($0.database)/\($0.name) (\($0.count))" },
            ],
            "cacheStorage": [
                "count": caches.count,
                "sample": caches.prefix(8).map { "\($0.cache): \($0.url)" },
            ],
            "serviceWorkers": [
                "count": workers.count,
                "sample": workers.prefix(8).map { "\($0.state) \($0.scriptURL)" },
            ],
        ]
    }

    /// 写一条存储项（`kind` = localStorage / sessionStorage / extension）；
    /// `ext` 为插件 UUID（插件存储走 `WebExtensionStore`，不是文件）。
    /// 空 value 允许（Chrome 里也有空值键），key 必须给。
    static func devToolsSetStorage(kind: String, key: String, value: String, extID: String?, domain: String?, index: Int?) async throws -> [String: Any] {
        guard !key.isEmpty else { return ["error": "key required"] }
        switch kind {
        case "cookie":
            // 新增/改值：`domain` 必填（面板会带当前页面域），path 默认 "/"。
            guard let tab = shared.resolveIndex(index) else { return ["error": "no such tab"] }
            guard let store = AppState.live?.devToolsStore else { return ["error": "app state not ready"] }
            guard let domain, !domain.isEmpty else { return ["error": "domain required for cookies"] }
            guard let cookie = store.makeCookie(
                name: key,
                value: value,
                domain: domain,
                path: "/",
                secure: false,
                httpOnly: false
            ) else { return ["error": "could not build cookie"] }
            await store.setCookie(cookie, in: tab.browser.webView.configuration.websiteDataStore)
        case "localStorage", "sessionStorage":
            guard let tab = shared.resolveIndex(index) else { return ["error": "no such tab"] }
            guard let store = AppState.live?.devToolsStore else { return ["error": "app state not ready"] }
            await store.setStorageItem(
                kind: kind == "localStorage" ? .local : .session,
                key: key,
                value: value,
                in: tab.browser.webView
            )
        case "extension":
            guard let extID else { return ["error": "ext required"] }
            guard let store = AppState.live?.devToolsStore else { return ["error": "app state not ready"] }
            store.setExtensionStorageValue(pluginID: extID, key: key, value: value)
        default:
            return ["error": "unknown kind"]
        }
        return ["ok": true]
    }

    /// 删除一条存储项（`kind` = cookie / localStorage / sessionStorage /
    /// extension / indexedDB / cache / serviceWorker）。
    static func devToolsDeleteStorage(kind: String, key: String?, extID: String?, index: Int?) async throws -> [String: Any] {
        guard let tab = shared.resolveIndex(index) else { return ["error": "no such tab"] }
        guard let store = AppState.live?.devToolsStore else { return ["error": "app state not ready"] }
        let webView = tab.browser.webView
        switch kind {
        case "cookie":
            guard let key else { return ["error": "key required"] }
            let dataStore = webView.configuration.websiteDataStore
            let cookies = await store.loadCookies(in: dataStore)
            guard let cookie = cookies.first(where: { "\($0.name)@\($0.domain)" == key }) else {
                return ["error": "no such cookie"]
            }
            await store.deleteCookie(name: cookie.name, domain: cookie.domain, path: cookie.path, in: dataStore)
        case "localStorage", "sessionStorage":
            await store.removeStorageItem(kind: kind == "localStorage" ? .local : .session, key: key, in: webView)
        case "extension":
            guard let key else { return ["error": "key required"] }
            guard let extID else { return ["error": "ext required"] }
            store.setExtensionStorageValue(pluginID: extID, key: key, value: nil)
        case "indexedDB":
            guard let key, !key.isEmpty else { return ["error": "key = database name required"] }
            return ["ok": true, "detail": await store.deleteDatabase(named: key, in: webView) ?? ""]
        case "cache":
            // key = "cacheName<TAB>url"（面板的行 id 就是这个形状）。
            guard let key, let separator = key.range(of: "\u{1}") else {
                return ["error": "key = \"cacheName\\turl\" required"]
            }
            let cacheName = String(key[key.startIndex..<separator.lowerBound])
            let url = String(key[separator.upperBound...])
            await store.deleteCacheEntry(cache: cacheName, url: url, in: webView)
        case "cacheAll":
            return ["ok": true, "detail": await store.clearCaches(in: webView) ?? ""]
        case "serviceWorker":
            let detail: String?
            if let key, !key.isEmpty {
                detail = await store.unregisterServiceWorker(scope: key, in: webView)
            } else {
                detail = await store.unregisterAllServiceWorkers(in: webView)
            }
            // 注销后**注册表**可能仍列出该 worker，直到它的客户端（页面）卸载——
            // 返回页面侧的结果（`{"unregistered":N}`）让调用方能区分"没注销成"
            // 与"注销了但列表还没刷新"。
            return ["ok": true, "detail": detail ?? ""]
        default:
            return ["error": "unknown kind"]
        }
        return ["ok": true]
    }

    /// 展开一个控制台对象句柄（一层）：面板里点 chip 走的是同一条路径。
    /// 句柄由页面侧分配（`console-intercept.js` 的 `parts[].ref`），面板的
    /// 消息行文本里就能看到预览。
    static func devToolsConsoleRef(ref: String, index: Int?) async throws -> [String: Any] {
        guard let tab = shared.resolveIndex(index) else { return ["error": "no such tab"] }
        guard let store = AppState.live?.devToolsStore else { return ["error": "app state not ready"] }
        guard !ref.isEmpty else { return ["error": "ref required"] }
        guard let node = await store.loadConsoleRef(ref, in: tab.browser.webView) else {
            return ["error": "handle expired or page not loaded"]
        }
        return [
            "ctor": node.ctor ?? "",
            "preview": node.preview ?? "",
            "error": node.error ?? "",
            "props": (node.props ?? []).map { ["name": $0.name, "preview": $0.preview, "ref": $0.ref ?? ""] },
        ]
    }

    /// Element 页签的 DOM 树（一层）：面板懒展开用的就是这条路径。
    /// `path` 是 nth-child 链（省略 = `<html>`）。
    static func devToolsTree(path: String, index: Int?) async throws -> [String: Any] {
        guard let tab = shared.resolveIndex(index) else { return ["error": "no such tab"] }
        guard let store = AppState.live?.devToolsStore else { return ["error": "app state not ready"] }
        guard let node = await store.loadTreeChildren(path: path, in: tab.browser.webView) else {
            return ["error": "could not read the tree (no page, stale path, or script missing)"]
        }
        var children: [[String: Any]] = []
        for child in node.children ?? [] {
            children.append([
                "path": child.path,
                "tag": child.tag,
                "id": child.elementID ?? "",
                "classes": child.classes,
                "childCount": child.childCount,
                "text": child.text ?? "",
                "selector": child.selector,
            ])
        }
        return [
            "path": node.path,
            "tag": node.tag,
            "childCount": node.childCount,
            "truncated": node.truncated ?? false,
            "selector": node.selector,
            "children": children,
        ]
    }

    /// 重放一条已记录的请求（面板详情里的 ↻ 按钮走同一条路径）：在页面里用
    /// 同样的方法/头/体再发一次，结果与异常都写进控制台。
    static func devToolsReplay(url: String, index: Int?) async throws -> [String: Any] {
        guard let tab = shared.resolveIndex(index) else { return ["error": "no such tab"] }
        guard let store = AppState.live?.devToolsStore else { return ["error": "app state not ready"] }
        guard !url.isEmpty else { return ["error": "empty url"] }
        // 先在本标签页的记录里找，找不到就用 URL 现造一条（只重发 GET 语义）。
        let request = store.networkRequests.last { $0.url == url && $0.tabID == tab.id }
            ?? NetworkRequest(url: url, method: "GET", resourceType: .other, tabID: tab.id)
        await store.replayRequest(request, in: tab.browser.webView)
        return [
            "ok": true,
            "method": request.method,
            "url": request.url,
            "console": store.scopedConsoleMessages.suffix(3).map { "\($0.level.rawValue): \($0.message)" },
        ]
    }

    /// 取一个页面资源并落盘（面板里是内联预览，这里是它的可脚本化版本）：
    /// 走页面自己的 fetch（带 cookie），因此同源资源一定能拿到；跨域看 CORS。
    static func devToolsPreview(url: String, index: Int?) async throws -> [String: Any] {
        guard let tab = shared.resolveIndex(index) else { return ["error": "no such tab"] }
        guard let store = AppState.live?.devToolsStore else { return ["error": "app state not ready"] }
        guard !url.isEmpty else { return ["error": "empty url"] }
        let request = NetworkRequest(url: url, method: "GET", resourceType: .image, tabID: tab.id)
        let dataURL: String?
        do {
            dataURL = try await store.previewImageDataURL(for: request, in: tab.browser.webView)
        } catch {
            let userInfo = (error as NSError).userInfo
            let detail = (userInfo["WKJavaScriptExceptionMessage"] as? String)
                ?? (userInfo["NSLocalizedDescriptionKey"] as? String)
                ?? "\(error)"
            return ["error": detail]
        }
        guard let dataURL else {
            return ["error": "could not load (cross-origin, not an image, or over the size cap)"]
        }
        guard let comma = dataURL.firstIndex(of: ",") else { return ["error": "malformed data url"] }
        let meta = String(dataURL[dataURL.startIndex..<comma])
        let mime = meta.replacingOccurrences(of: "data:", with: "").replacingOccurrences(of: ";base64", with: "")
        guard let data = Data(base64Encoded: String(dataURL[dataURL.index(after: comma)...]), options: .ignoreUnknownCharacters) else {
            return ["error": "bad base64 payload"]
        }
        let path = AutomationOutput.path("desire_devtools_preview.png")
        try? data.write(to: URL(fileURLWithPath: path))
        return ["ok": true, "path": path, "bytes": data.count, "mime": mime]
    }

    /// 长连接摘要（拆成独立函数：整个字面量塞进 `devToolsState` 的字典里会让
    /// 类型检查超时——实测 "unable to type-check this expression in reasonable time"）。
    static func streamSummaries(_ requests: [NetworkRequest]) -> [[String: Any]] {
        requests
            .filter { $0.streaming || !$0.frames.isEmpty }
            .suffix(5)
            .map { request -> [String: Any] in
                let inbound = request.frames.filter { $0.direction == .inbound }.count
                let outbound = request.frames.filter { $0.direction == .outbound }.count
                let last = request.frames.last.map { "\($0.direction.rawValue): \($0.payload)" } ?? ""
                return [
                    "url": request.url,
                    "status": request.statusCode ?? 0,
                    "frames": request.frames.count,
                    "inbound": inbound,
                    "outbound": outbound,
                    "lastFrame": last,
                    "initiator": request.initiator ?? "",
                ]
            }
    }

    static func devToolsState() -> [String: Any] {
        guard let store = AppState.live?.devToolsStore else { return ["error": "app state not ready"] }
        // 计数与列表都按**当前作用域**给（面板看到的就是这里的数），另外附
        // 全量计数 `totals`，便于断言"过滤真的生效了"。
        return [
            "panel": store.activePanel.rawValue,
            "devMode": store.isDevModeEnabled,
            "clearConsoleOnNavigate": store.clearConsoleOnNavigate,
            "tabScope": store.tabScope.bridgeValue,
            "activeTab": store.activeTabID?.uuidString ?? "",
            "tabs": store.knownTabs.map {
                ["id": $0.id.uuidString, "title": store.displayName(for: $0), "url": $0.url ?? ""]
            },
            "console": [
                "count": store.scopedConsoleMessages.count,
                "errors": store.consoleErrorCount,
                "warnings": store.consoleWarningCount,
                // 带上来源（`url:line`）——控制台来源列的正确性靠它断言。
                "last": store.scopedConsoleMessages.suffix(5).map { message -> String in
                    let source = message.url.map { "\($0):\(message.line ?? 0)" } ?? "-"
                    return "\(message.level.rawValue): \(message.message) @ \(source)"
                },
                // 最近几条消息里的对象句柄（面板点 chip 用的就是它们，
                // 配合 GET /devtools/console/ref 展开）。
                "objects": store.scopedConsoleMessages.suffix(5).flatMap { message in
                    (message.parts ?? []).filter(\.isObject).map { part -> [String: Any] in
                        ["ref": part.ref ?? "", "preview": part.preview ?? ""]
                    }
                },
            ],
            "network": [
                "count": store.scopedNetworkRequests.count,
                "failed": store.networkFailedCount,
                "pending": store.networkPendingCount,
                "bytes": store.networkTotalBytes,
                "cached": store.scopedNetworkRequests.filter { $0.fromCache == true }.count,
                "last": store.scopedNetworkRequests.suffix(5).map {
                    var line = "\($0.method) \($0.statusCode ?? 0)\($0.fromCache == true ? " [cache]" : "") \($0.url)"
                    if let initiator = $0.initiator { line += " ← \(initiator)" }
                    return line
                },
                // 长连接（WebSocket / SSE）：帧数、最后一帧、发起者——面板详情
                // 展示的就是这些，桥要能断言。
                "streams": streamSummaries(store.scopedNetworkRequests),
            ],
            "totals": [
                "console": store.consoleMessages.count,
                "network": store.networkRequests.count,
            ],
            "element": ["selector": store.inspectedElement?.selector ?? ""],
        ]
    }

    /// 视频广告规则的解析状态：目录、远程源、每站来源（builtin/local/remote）、
    /// 最近错误。配合 `POST /rules/refresh`（本地重读 + 远程拉取）让整套"规则
    /// 热插拔"链路可被脚本化验证。
    static func videoAdRules() -> [String: Any] {
        let store = VideoAdRulesStore.shared
        var perSite: [String: String] = [:]
        for site in VideoSite.allCases {
            perSite[site.key] = store.source(for: site).rawValue
        }
        return [
            "directory": VideoAdRulesStore.rulesDirectory.path,
            "remoteURL": store.remoteURL?.absoluteString ?? "",
            "remoteVersion": store.appliedRemoteVersion ?? "",
            "remoteFetchedAt": store.remoteFetchedAt.map {
                ISO.string(from: $0)
            } ?? "",
            "remoteScriptsTrusted": store.remoteScriptsTrusted,
            "isRefreshing": store.isRefreshing,
            "lastError": store.lastError ?? "",
            "status": store.statusLine(),
            "sites": perSite,
        ]
    }

    static func history(count: Int) throws -> [String: Any] {
        // Fresh instance = read-only view of the persisted state; no shared
        // mutable state with the UI's own store instance. Entries are stored
        // newest-first (addEntry inserts at 0) — prefix is the most recent.
        let historyStore = HistoryStore()
        historyStore.applyScope(profileID: ProfileStore.shared.activeProfileID)
        let entries = historyStore.entries.prefix(count).map {
            ["id": $0.id.uuidString, "title": $0.title, "url": $0.url]
        }
        return ["entries": Array(entries)]
    }

    /// 死链清理（向导"Remove Selected"的桥等价）：逐条 find → remove（走
    /// 既有删除路径：墓碑 + 落盘 + 同步），返回删掉的与没找到的。
    static func bookmarkHealthCleanup(urls: [String]) throws -> [String: Any] {
        guard let app = AppState.live else { return ["error": "app state not ready"] }
        guard !urls.isEmpty else { return ["error": "missing urls"] }
        var removed: [String] = []
        var missing: [String] = []
        for url in urls {
            if let bookmark = app.bookmarkStore.find(url: url) {
                app.bookmarkStore.remove(bookmark)
                removed.append(url)
            } else {
                missing.append(url)
            }
        }
        return ["ok": true, "removed": removed, "missing": missing]
    }

    /// 历史按域名聚合（面板"站点分组"的桥等价；同一纯逻辑 HistoryGrouping）。
    static func historyGrouped() throws -> [String: Any] {
        let historyStore = HistoryStore()
        historyStore.applyScope(profileID: ProfileStore.shared.activeProfileID)
        let groups = HistoryGrouping.byDomain(historyStore.entries).map { group -> [String: Any] in
            ["domain": group.domain,
             "count": group.entries.count,
             "latest": group.entries.first?.timestamp.timeIntervalSince1970 ?? 0]
        }
        return ["groups": groups,
                "total": historyStore.entries.count,
                "groupedTotal": groups.reduce(0) { $0 + ($1["count"] as? Int ?? 0) }]
    }

    // MARK: - History content index (v0.8.0)

    static func settingsSearch(query: String, limit: Int) -> [String: Any] {
        let all = SettingsSearch.search(query)
        let capped = all.prefix(max(1, min(limit, 100)))
        let hits: [[String: Any]] = capped.map { hit in
            var row: [String: Any] = ["id": hit.entry.id,
                                      "section": hit.entry.section,
                                      "title": hit.entry.title,
                                      "score": hit.score]
            if let subtitle = hit.entry.subtitle { row["subtitle"] = subtitle }
            return row
        }
        return ["query": query, "hits": hits, "total": all.count,
                "entries": SettingsSearch.entries.count]
    }

    /// Bridge entry for the research assistant: runs the SAME `researchSources`
    /// tool a chat turn would call, against the active window's surface, and
    /// returns its citation block. Read-only, no model call.
    static func researchSources(query: String, limit: Int,
                                        scope: String) async -> [String: Any] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ["error": "missing q"] }
        guard let app = AppState.live,
              let manager = TabSessionCoordinator.shared.activeTabManager,
              let tab = manager.selectedTab else {
            return ["error": "no active tab"]
        }
        let surface = WindowToolSurface(app: app, tabManager: manager)
        let provider = BrowserToolProvider()
        provider.attach(surface: surface)
        let payload: [String: Any] = ["query": trimmed,
                                      "limit": max(1, min(limit, 20)),
                                      "scope": scope.lowercased()]
        let json = (try? JSONSerialization.data(withJSONObject: payload))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        let call = AgentToolCall(
            id: "research-\(UUID().uuidString.prefix(8))", type: "function",
            function: AgentToolFunction(name: "researchSources", arguments: json))
        let result = await provider.execute(call, in: tab.browser.webView)
        return ["query": trimmed, "scope": scope.lowercased(), "result": result]
    }

    /// 文档研究工作台桥入口：与 `researchDocuments` 工具同一实现（本地取文 +
    /// 分段检索），纯只读、不调用模型。
    static func documentsResearch(query: String, folder: String?,
                                          limit: Int) -> [String: Any] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ["error": "missing q"] }
        let result = DocumentResearchService.research(
            query: trimmed, folder: folder, paths: [], limit: max(1, min(limit, 20)))
        return ["query": trimmed,
                "scanned": result.scannedDocuments,
                "skipped": result.skipped,
                "hits": result.hits.map { hit -> [String: Any] in
                    ["title": hit.passage.title,
                     "path": hit.passage.path,
                     "passage": hit.passage.index,
                     "snippet": hit.snippet,
                     "score": hit.score]
                },
                "result": result.report]
    }

    static func historyContentSearch(query: String, limit: Int) throws -> [String: Any] {
        let hits = HistoryContentStore.shared.search(query: query,
                                                     limit: max(1, min(limit, 50)))
        return ["query": query,
                "hits": hits.map { hit -> [String: Any] in
                    ["url": hit.record.url,
                     "title": hit.record.title,
                     "snippet": hit.snippet,
                     "score": hit.score,
                     "updatedAt": hit.record.updatedAt.timeIntervalSince1970]
                }]
    }

    static func historyContentStats() throws -> [String: Any] {
        ["enabled": HistoryContentStore.shared.isEnabled,
         "count": HistoryContentStore.shared.count]
    }

    static func historyContentSetEnabled(_ enabled: Bool) throws -> [String: Any] {
        HistoryContentStore.shared.setEnabled(enabled)
        return try historyContentStats()
    }

    static func historyContentClear() throws -> [String: Any] {
        HistoryContentStore.shared.clear()
        return try historyContentStats()
    }

    static func whatsNewState() throws -> [String: Any] {
        let store = WhatsNewStore.shared
        return ["version": store.versionName,
                "buildKey": store.currentKey,
                "hasUnseen": store.hasUnseen,
                "presented": store.isPresented]
    }

    static func bookmarks(tree: Bool = false) throws -> [String: Any] {
        // 读 **live 窗口 store**（与 add/remove 同源）——0.3.5 的"新实例按活跃
        // 人物开桶"在现代多档案架构下读到的是活跃档案的空桶，桥返回的书签
        // 永远是空的（0.7.1 走查实测：live 7 条 / GET 0 条）。
        guard let store = AppState.live?.bookmarkStore else {
            return ["entries": []]
        }
        if tree {
            func node(_ bookmark: Bookmark) -> [String: Any] {
                var dict: [String: Any] = [
                    "id": bookmark.id.uuidString,
                    "title": bookmark.title,
                ]
                if let url = bookmark.url {
                    dict["url"] = url
                } else {
                    dict["children"] = bookmark.children.map(node)
                }
                return dict
            }
            return ["tree": store.bookmarks.map(node)]
        }
        let entries = store.leafEntries.map { ["title": $0.title, "url": $0.url] }
        return ["entries": Array(entries)]
    }

    /// 书签库内重复扫描（v0.9.5）：只读预览，与面板 sheet 共用
    /// `BookmarkDedupeCore.plan`。`crossFolder=1` 时同 URL 跨文件夹也归一组。
    static func bookmarkDuplicates(crossFolder: Bool) throws -> [String: Any] {
        guard let store = AppState.live?.bookmarkStore else {
            return ["error": "app state not ready"]
        }
        let plan = BookmarkDedupeCore.plan(store.bookmarks, crossFolder: crossFolder)
        func entry(_ item: BookmarkDedupeCore.Entry) -> [String: Any] {
            ["id": item.id.uuidString, "title": item.title, "url": item.url,
             "tags": item.tags, "folder": item.folderPath]
        }
        let groups: [[String: Any]] = plan.groups.map { group in
            [
                "key": group.key,
                "folder": group.folderPath,
                "keep": entry(group.keep),
                "duplicates": group.duplicates.map(entry),
                "mergedTags": group.mergedTags,
            ]
        }
        return [
            "groups": groups,
            "duplicateCount": plan.duplicateCount,
            "leaves": plan.leaves,
            "crossFolder": crossFolder,
            "canUndo": store.canUndoDedupe,
        ]
    }

    /// 执行（或仅预览）书签去重合并。apply=false 返回与扫描端点相同的计划。
    static func applyBookmarkDedupe(apply: Bool, crossFolder: Bool) throws -> [String: Any] {
        guard let store = AppState.live?.bookmarkStore else {
            return ["error": "app state not ready"]
        }
        if !apply { return try bookmarkDuplicates(crossFolder: crossFolder) }
        let plan = BookmarkDedupeCore.plan(store.bookmarks, crossFolder: crossFolder)
        let removed = store.applyDedupe(plan)
        return ["ok": true, "removed": removed, "groups": plan.groups.count,
                "canUndo": store.canUndoDedupe]
    }

    static func undoBookmarkDedupe() throws -> [String: Any] {
        guard let store = AppState.live?.bookmarkStore else {
            return ["error": "app state not ready"]
        }
        return ["ok": store.undoDedupe(), "canUndo": store.canUndoDedupe]
    }

    // MARK: - PDF 表单控件（v0.9.6 件 7-2）

    static func pdfFormFields(_ model: PDFWorkbenchModel) -> [[String: Any]] {
        model.formFields().map { field in
            [
                // 稳定行 id（v0.9.20 H3）：页号 + 页内 widget 序号 + 字段名；两次读取
                // 必须一致，UI 的 ForEach 身份依赖它。
                "id": field.id,
                "name": field.name,
                "kind": field.kind.rawValue,
                "value": field.value,
                "page": field.pageIndex + 1,
                "readOnly": field.isReadOnly,
                "options": field.options,
            ]
        }
    }

    static func pdfFormState() -> [String: Any] {
        guard let model = PDFWorkbenchRegistry.shared.model else {
            return ["error": "no PDF workbench is open"]
        }
        return [
            "ok": true,
            "file": PDFWorkbenchRegistry.shared.fileURL?.path ?? "",
            "pageCount": model.pageCount,
            "dirty": model.hasUnsavedChanges,
            "fields": pdfFormFields(model),
            // 导出视图（v0.9.20 H4）：单选给"选中项的状态名"，未选中给空串——
            // 与 PDFFormBulkCore 的单选值语义一致，导出→导入可原样往返。
            "values": model.formValues(),
        ]
    }

    static func pdfFormBulk(_ body: [String: Any]) -> [String: Any] {
        guard let model = PDFWorkbenchRegistry.shared.model else {
            return ["error": "no PDF workbench is open"]
        }
        let values: [String: String]
        do {
            if let dict = body["values"] as? [String: Any] {
                var converted: [String: String] = [:]
                for (key, value) in dict {
                    converted[key] = value is NSNull ? "" : String(describing: value)
                }
                values = converted
            } else if let json = string(body, "json") {
                values = try PDFFormBulkCore.parseJSON(json)
            } else if let csv = string(body, "csv") {
                values = try PDFFormBulkCore.parseCSV(csv)
            } else {
                return ["error": "values / json / csv required"]
            }
        } catch {
            return ["error": error.localizedDescription]
        }
        let plan = PDFFormBulkCore.plan(values: values, fields: model.bulkFields())
        let skipErrors = body["skipErrors"] as? Bool == true
        if !plan.isValid && !skipErrors {
            return ["ok": false, "error": "validation failed",
                    "errors": plan.errors, "skipped": plan.skipped]
        }
        let applied = model.applyBulk(plan, skipErrors: skipErrors)
        var saved = false
        if body["save"] as? Bool == true,
           let url = PDFWorkbenchRegistry.shared.fileURL {
            saved = model.save(to: url)
            if !saved { return ["error": "could not save the PDF"] }
        }
        return ["ok": true, "applied": applied, "saved": saved,
                "dirty": model.hasUnsavedChanges,
                "errors": plan.errors, "skipped": plan.skipped,
                "fields": pdfFormFields(model)]
    }

    static func pdfFormSet(_ body: [String: Any]) -> [String: Any] {
        guard let model = PDFWorkbenchRegistry.shared.model else {
            return ["error": "no PDF workbench is open"]
        }
        guard let name = string(body, "name"), !name.isEmpty else {
            return ["error": "name required"]
        }
        let fields = model.formFields()
        let matches = fields.filter { $0.name == name }
        guard !matches.isEmpty else {
            return ["error": "no form field named \(name)"]
        }
        let value = string(body, "value")
        let checked = body["checked"] as? Bool
        var applied = 0
        for field in matches {
            switch field.kind {
            case .text:
                guard let value else { return ["error": "text field needs value"] }
                model.setFormValue(field.annotation, value: value)
                applied += 1
            case .choice:
                guard let value else { return ["error": "choice field needs value"] }
                guard field.options.isEmpty || field.options.contains(value) else {
                    return ["error": "value must be one of: \(field.options.joined(separator: ", "))"]
                }
                model.setFormChoice(field.annotation, value: value)
                applied += 1
            case .checkbox:
                let on = checked ?? ["on", "true", "1"].contains((value ?? "").lowercased())
                model.setFormButton(field.annotation, on: on)
                applied += 1
            case .radio:
                guard let value else {
                    return ["error": "radio field needs value (state name) or checked"]
                }
                if field.annotation.buttonWidgetStateString == value {
                    model.setFormButton(field.annotation, on: true)
                    applied += 1
                }
            case .signature, .button:
                return ["error": "\(field.kind.rawValue) fields are read-only"]
            }
        }
        guard applied > 0 else {
            return ["error": "no radio option named \(value ?? "")"]
        }
        var saved = false
        if body["save"] as? Bool == true,
           let url = PDFWorkbenchRegistry.shared.fileURL {
            saved = model.save(to: url)
            if !saved { return ["error": "could not save the PDF"] }
        }
        return ["ok": true, "applied": applied, "saved": saved,
                "dirty": model.hasUnsavedChanges, "fields": pdfFormFields(model)]
    }

    // MARK: - 表单预览/应用/撤销（v0.9.5 件 3-1）

    static func formSuggestions(_ raw: [[String: Any]]) -> [FormFillPreviewCore.Suggestion] {
        raw.compactMap { item in
            let hint = (item["selector"] as? String)
                ?? (item["label"] as? String)
                ?? (item["name"] as? String)
                ?? ""
            guard !hint.isEmpty else { return nil }
            return FormFillPreviewCore.Suggestion(
                hint: hint,
                value: item["value"] as? String ?? "",
                checked: item["checked"] as? Bool)
        }
    }

    static func formsDraftJSON(_ draft: FormFillPreviewCore.Draft) -> [String: Any] {
        let fields: [[String: Any]] = draft.rows.map { row in
            var field: [String: Any] = [
                "id": row.field.id,
                "label": row.field.label,
                "name": row.field.name,
                "kind": row.field.kind.rawValue,
                "value": row.field.value,
                "checked": row.field.checked,
                "enabled": row.enabled,
                "suggestedValue": row.suggestedValue,
                "source": row.source.rawValue,
                "sensitive": row.issue == .sensitive,
                "disabled": row.issue == .disabled,
                "fingerprint": row.field.fingerprint,
            ]
            if let checked = row.suggestedChecked { field["suggestedChecked"] = checked }
            if let issue = row.issue { field["issue"] = issue.rawValue }
            if !row.field.options.isEmpty {
                field["options"] = row.field.options.map {
                    ["value": $0.value, "label": $0.label]
                }
            }
            return field
        }
        return [
            "draftID": draft.id.uuidString,
            "fingerprint": draft.fingerprint,
            "tabID": draft.tabID.uuidString,
            "pageURL": draft.pageURL,
            "fields": fields,
        ]
    }

    static func formsDraft() -> [String: Any] {
        guard let draft = FormFillPreviewStore.shared.draft else {
            return ["draft": NSNull()]
        }
        var payload = formsDraftJSON(draft)
        payload["applied"] = FormFillPreviewStore.shared.isApplied
        return ["draft": payload]
    }

    static func formsPreview(index: Int?,
                                     suggestions: [FormFillPreviewCore.Suggestion]) async -> [String: Any] {
        guard let tab = Self.shared.resolveIndex(index) else {
            return ["error": "no such tab"]
        }
        let capture = await BrowserToolProvider().callAsync(
            tab.browser.webView, function: "__desireFormCapture", args: [:], world: .page)
        let outcome = FormFillPreviewStore.shared.begin(
            webView: tab.browser.webView, captureJSON: capture, suggestions: suggestions)
        guard outcome.ok, let draft = FormFillPreviewStore.shared.draft else {
            return ["error": outcome.message]
        }
        var payload = formsDraftJSON(draft)
        payload["ok"] = true
        payload["message"] = outcome.message
        return payload
    }

    static func formsApply(_ body: [String: Any]) async -> [String: Any] {
        let address = Self.string(body, "draftID") ?? Self.addressOf(draft: FormFillPreviewStore.shared.draft)
        if let address, let id = UUID(uuidString: address) {
            if FormFillPreviewStore.shared.draft?.id != id {
                return ["error": "draftID does not match the current draft"]
            }
        } else {
            return ["error": "draftID required"]
        }
        guard let fingerprint = Self.string(body, "fingerprint"), !fingerprint.isEmpty else {
            return ["error": "fingerprint required"]
        }
        var edits: [FormFillPreviewCore.Edit] = []
        for item in body["fields"] as? [[String: Any]] ?? [] {
            guard let id = item["id"] as? String else { continue }
            edits.append(FormFillPreviewCore.Edit(
                id: id,
                enabled: item["enabled"] as? Bool ?? true,
                value: item["value"] as? String ?? "",
                checked: item["checked"] as? Bool))
        }
        let outcome = await FormFillPreviewStore.shared.apply(
            edits: edits, expectFingerprint: fingerprint)
        return [
            "ok": outcome.ok,
            "applied": outcome.applied,
            "rejected": outcome.rejected,
            "canUndo": FormFillPreviewStore.shared.isApplied,
            "message": outcome.message,
        ]
    }

    static func formsUndo(_ body: [String: Any]) async -> [String: Any] {
        if let address = Self.string(body, "draftID"), let id = UUID(uuidString: address),
           FormFillPreviewStore.shared.draft?.id != id {
            return ["error": "draftID does not match the current draft"]
        }
        let outcome = await FormFillPreviewStore.shared.undo()
        return ["ok": outcome.ok, "canUndo": FormFillPreviewStore.shared.isApplied,
                "message": outcome.message]
    }

    static func addressOf(draft: FormFillPreviewCore.Draft?) -> String? {
        draft?.id.uuidString
    }

    /// Drives any parameterless `BrowserCommand` (the same values the menu
    /// items post), so bookmarking, zooming, tab cycling, panel toggles and
    /// friends are testable without UI interaction. NOTE: delivery follows
    /// the key-window rule — the app must be active, or commands are dropped
    /// by design (multi-window correctness).
    static func sendCommand(name: String, index: Int?) throws -> [String: Any] {
        let command: BrowserCommand
        switch name {
        case "newWindow": command = .newWindow
        case "newTab": command = .newTab
        case "newIncognitoTab": command = .newIncognitoTab
        case "closeTab": command = .closeTab
        case "reopenClosedWindow": command = .reopenClosedWindow
        case "reopenClosedTab": command = .reopenClosedTab
        case "selectTab":
            guard let index else { return ["error": "selectTab requires index"] }
            command = .selectTab(index)
        case "previousTab": command = .previousTab
        case "nextTab": command = .nextTab
        case "muteAllTabs": command = .muteAllTabs
        case "pauseAllTabs": command = .pauseAllTabs
        case "unmuteAllTabs": command = .unmuteAllTabs
        case "goToPlayingTab": command = .goToPlayingTab
        case "showHistory": command = .showHistory
        case "showBookmarks": command = .showBookmarks
        case "showDownloads": command = .showDownloads
        case "showSettings": command = .showSettings
        case "showPlugins": command = .showPlugins
        case "showElementBlock": command = .showElementBlock
        case "bookmarkPage": command = .bookmarkPage
        case "toggleFullScreen": command = .toggleFullScreen
        case "toggleFind": command = .toggleFind
        case "tabSearch": command = .tabSearch
        case "toggleSidebar": command = .toggleSidebar
        case "toggleResponsiveMode": command = .toggleResponsiveMode
        case "toggleReader": command = .toggleReader
        case "reload": command = .reload
        case "forceReload": command = .forceReload
        case "inspectElement": command = .inspectElement
        case "printPage": command = .printPage
        case "savePage": command = .savePage
        case "zoomIn": command = .zoomIn
        case "zoomOut": command = .zoomOut
        case "actualSize": command = .actualSize
        case "screenshot": command = .screenshot
        case "restoreArchivedSession": command = .restoreArchivedSession
        case "viewSource": command = .viewSource
        case "stopLoading": command = .stopLoading
        case "toggleTabOverview": command = .toggleTabOverview
        case "toggleAgentPanel": command = .toggleAgentPanel
        case "toggleWhiteboard": command = .toggleWhiteboard
        case "addSelectionToWhiteboard": command = .addSelectionToWhiteboard
        case "toggleAgentBall": command = .toggleAgentBall
        case "showAdBlockStats": command = .showAdBlockStats
        case "toggleSplitView": command = .toggleSplitView
        case "toggleDevTools": command = .toggleDevTools
        case "addToReadingList": command = .addToReadingList
        case "askAgentAboutPage": command = .askAgentAboutPage
        case "clearHistory": command = .clearHistory
        default:
            return ["error": "unknown command \(name)"]
        }
        CommandBus.shared.send(command)
        return ["ok": true, "command": name]
    }

    /// 按站点聚合的下载记录（v0.8.79）：与设置页「下载记录」小节同源（`DownloadHistory`）。
    static func downloadHistoryReport() -> [String: Any] {
        let history = DownloadHistory.derive(from: BatchMediaExportStore.shared.batches)
        return [
            "ok": true,
            "totals": ["finished": history.finished, "failed": history.failed,
                       "skipped": history.skipped, "bytes": history.bytes],
            "sites": history.sites.map { site -> [String: Any] in
                var row: [String: Any] = [
                    "host": site.host, "batches": site.batches, "items": site.items,
                    "finished": site.finished, "failed": site.failed, "skipped": site.skipped,
                    "bytes": site.bytes, "engines": site.engines,
                ]
                if let average = site.averageSeconds { row["averageSeconds"] = average }
                if let speed = site.averageBytesPerSecond { row["averageBytesPerSecond"] = speed }
                if let connections = site.connections { row["connections"] = connections }
                if let lastAt = site.lastAt { row["lastAt"] = lastAt.timeIntervalSince1970 }
                if let failure = site.lastFailure { row["lastFailure"] = failure }
                if let hint = site.hint { row["hint"] = hint }
                return row
            },
            "batches": history.batches.map { batch -> [String: Any] in
                ["id": batch.id.uuidString, "createdAt": batch.createdAt.timeIntervalSince1970,
                 "state": batch.state, "folder": batch.folder, "items": batch.items,
                 "finished": batch.finished, "failed": batch.failed, "skipped": batch.skipped,
                 "bytes": batch.bytes, "engines": batch.engines]
            },
            "note": "Derived from persisted batches (running + the most recent finished). Older batches live in their archived logs. Size/speed/engine are recorded per item from v0.8.79 on; earlier items contribute counts only.",
        ]
    }

    static func downloads() throws -> [String: Any] {
        guard let store = DownloadStore.live else { return ["error": "store not ready"] }
        let items = store.downloads.map { item -> [String: Any] in
            let recovery = store.recoveryState(for: item)
            return [
                "id": item.id.uuidString,
                "file": item.filename,
                "state": item.state.rawValue,
                "paused": item.isPaused,
                // 并发上限排队中（v0.7.19）。
                "queued": item.isQueued,
                "waitingForWindow": item.isWaitingForWindow == true,
                "path": item.fileURL?.path ?? "",
                "source": item.sourceURL?.absoluteString ?? "",
                "bytes": item.downloadedBytes,
                "total": item.totalBytes,
                "private": item.isPrivate,
                // 失败原因（v0.8.97）：E2E 要能区分"被代理挡下"与"DNS 失败"。
                "error": item.error ?? "",
                // Rust 引擎算出的校验和（URLSession/WebKit 行为空）。
                "sha256": item.sha256 ?? "",
                "speedLimit": item.speedLimit,
                "speedLimitSupported": item.usesRustEngine,
                // 后台扫描缓存（scanFilePresence）——面板徽章同源，E2E/诊断用。
                "fileMissing": store.missingFiles.contains(item.id),
                // v0.9.31 B-02：恢复阶段与保字节/重启续传语义（派生、无秘密）。
                "recoveryPhase": recovery.phase.rawValue,
                "keepsPartialBytes": recovery.keepsPartialBytes,
                "resumableAfterRestart": recovery.resumableAfterRestart,
                "canResume": recovery.canResume,
                "pendingResume": store.pendingResumeIDs.contains(item.id),
                "hasResumeData": item.resumeData?.isEmpty == false,
                "resumeUnavailable": item.resumeUnavailable,
                "portableResume": item.portableResume,
                "hasRustCheckpoint": item.rustCheckpoint != nil,
            ]
        }
        return ["downloads": Array(items)]
    }

    /// Drives the pause→resume path so external tests can reproduce the
    /// instant-resume race (resume pressed before the checkpoint data lands).
    static func pauseDownload(_ id: String?) throws -> [String: Any] {
        guard let store = DownloadStore.live else { return ["error": "store not ready"] }
        guard let uuid = id.flatMap(UUID.init(uuidString:)) ?? store.downloads.first(where: { $0.state == .inProgress })?.id else {
            return ["error": "no such download"]
        }
        store.pause(id: uuid)
        return ["ok": true, "id": uuid.uuidString, "paused": true]
    }

    static func resumeDownload(_ id: String?) throws -> [String: Any] {
        guard let store = DownloadStore.live else { return ["error": "store not ready"] }
        guard let uuid = id.flatMap(UUID.init(uuidString:)) ?? store.downloads.first(where: { $0.isPaused })?.id else {
            return ["error": "no paused download"]
        }
        store.resume(id: uuid)
        return ["ok": true, "id": uuid.uuidString, "paused": false]
    }

    static func scheduledDownloads() throws -> [String: Any] {
        ["items": DownloadScheduler.shared.items.map(scheduledDict)]
    }

    static func scheduleDownload(body: [String: Any]) throws -> [String: Any] {
        guard let raw = Self.string(body, "url"),
              let url = URL(string: raw),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return ["error": "invalid url"]
        }
        let now = Date()
        let startAt: Date
        if let seconds = (body["startAt"] as? NSNumber)?.doubleValue {
            startAt = Date(timeIntervalSince1970: seconds)
        } else if let inSeconds = (body["inSeconds"] as? NSNumber)?.doubleValue {
            startAt = now.addingTimeInterval(inSeconds)
        } else {
            startAt = now.addingTimeInterval(60)
        }
        guard let item = DownloadScheduler.shared.schedule(
            url: url,
            filename: Self.string(body, "filename"),
            startAt: startAt) else {
            return ["error": "could not schedule"]
        }
        return ["ok": true, "item": scheduledDict(item)]
    }

    static func cancelScheduledDownload(id: String) throws -> [String: Any] {
        guard let uuid = UUID(uuidString: id),
              DownloadScheduler.shared.items.contains(where: { $0.id == uuid }) else {
            return ["error": "no such scheduled download"]
        }
        DownloadScheduler.shared.cancel(id: uuid)
        return ["ok": true]
    }

    static func scheduledDict(_ item: ScheduledDownload) -> [String: Any] {
        ["id": item.id.uuidString,
         "url": item.url,
         "filename": item.filename,
         "startAt": item.startAt.timeIntervalSince1970]
    }

    /// Runs JS in the page and returns the result. Synthetic-event driven
    /// tests (middle click, keyboard) go through here.
    /// 表单编辑 journal 在 agentToolWorld（dom-tools 注入的世界）；不能用
    /// /execute 的 main world 读。与 BrowserToolProvider.callAsync 同 world。
    static func pageUndoEdit(index: Int?, steps: Int) async -> [String: Any] {
        guard let tab = Self.shared.resolveIndex(index) else {
            return ["error": "no such tab"]
        }
        let webView = tab.browser.webView
        // 两本 journal（页面世界 + agentToolWorld）都要撤（v0.9.19 ③-1）。
        return ["result": await BrowserToolProvider.undoPageEditBothWorlds(webView, steps: steps)]
    }

    /// 页面操作账本（v0.9.22 ③-1）：某标签页的批次摘要。值一律打码，只回
    /// id / 世界 / URL / 时间 / 字段选择器与类型。
    static func pageEditList(index: Int?) -> [String: Any] {
        guard let tab = Self.shared.resolveIndex(index) else { return ["error": "no such tab"] }
        let currentURL = tab.browser.webView.url?.absoluteString ?? ""
        let rows: [[String: Any]] = PageEditLedgerStore.shared.batches(for: tab.id).map { batch in
            [
                "id": batch.id,
                "world": batch.world.label,
                "url": batch.url,
                "createdAt": ISO8601DateFormatter().string(from: batch.createdAt),
                "count": batch.count,
                "summary": PageEditLedgerCore.summary(batch),
                "restorable": PageEditLedgerCore.samePage(batch.url, currentURL),
                "fields": batch.fields.map { field in
                    ["selector": field.selector, "kind": field.kind, "label": field.label ?? ""]
                },
            ]
        }
        return ["edits": rows]
    }

    static func pageEditRedo(index: Int?, steps: Int) async -> [String: Any] {
        guard let tab = Self.shared.resolveIndex(index) else { return ["error": "no such tab"] }
        return ["result": await BrowserToolProvider.redoPageEditBothWorlds(
            tab.browser.webView, steps: steps)]
    }

    static func pageEditStack(index: Int?) async -> [String: Any] {
        guard let tab = Self.shared.resolveIndex(index) else { return ["error": "no such tab"] }
        let depth = await PageEditLedgerStore.shared.stack(for: tab.id,
                                                           webView: tab.browser.webView)
        return ["undo": depth.undo, "redo": depth.redo]
    }

    static func pageEditClear(index: Int?) async -> [String: Any] {
        guard let tab = Self.shared.resolveIndex(index) else { return ["error": "no such tab"] }
        let cleared = await BrowserToolProvider.clearPageEditBothWorlds(tab.browser.webView)
        PageEditLedgerStore.shared.clear(tabID: tab.id)
        return ["cleared": cleared]
    }

    static func execute(_ js: String, index: Int?,
                                world: String = "main") async throws -> [String: Any] {
        guard let tab = shared.resolveIndex(index) else { return ["error": "no such tab"] }
        // 按站点禁用 JavaScript（v0.8.95 件 6）：与 Agent 的 executeJS 同一口径——
        // 页面自己不会执行脚本，宿主侧"看起来还能跑"只会误导调用方。
        if let host = tab.browser.webView.url?.host?.lowercased(),
           let app = AppState.live,
           let site = app.siteSettingsStore.javaScript(for: host),
           !SiteJavaScriptPolicy.allows(site: site,
                                        global: app.settings.isJavaScriptEnabled) {
            return ["result": "Error: JavaScript is disabled for this site"]
        }
        // world=extension → 在插件隔离世界执行（调试插件 content script 必需——
        // 主世界探针看不到 extensionWorld 的 __desireExt 状态）。
        let result: Any? = await withCheckedContinuation { continuation in
            if world.hasPrefix("plugin:") {
                // 指定插件 world（plugin:<uuid>）——调试插件 content script。
                let uuidPart = world.dropFirst("plugin:".count)
                guard let uuid = UUID(uuidString: String(uuidPart)) else {
                    continuation.resume(returning: ["error": "bad plugin world id"])
                    return
                }
                tab.browser.webView.evaluateJavaScript(
                    js, in: nil, in: WebView.pluginWorld(uuid),
                    completionHandler: { result in
                        switch result {
                        case .success(let value): continuation.resume(returning: value)
                        case .failure: continuation.resume(returning: NSNull())
                        }
                    })
            } else if world == "extension" {
                tab.browser.webView.evaluateJavaScript(
                    js, in: nil, in: WebView.extensionWorld,
                    completionHandler: { result in
                        switch result {
                        case .success(let value): continuation.resume(returning: value)
                        case .failure: continuation.resume(returning: NSNull())
                        }
                    })
            } else {
                tab.browser.webView.evaluateJavaScript(
                    js,
                    completionHandler: { value, _ in
                        continuation.resume(returning: value ?? NSNull())
                    })
            }
        }
        return ["result": result ?? NSNull()]
    }

    /// Opens/closes app-shell panels so external drivers can screenshot
    /// SwiftUI chrome that /screenshot (webview-only) cannot see.
    static func panel(name: String, show: Bool?, tab: String? = nil) throws -> [String: Any] {
        // 调试面板：`{"name":"devtools","tab":"network"}` —— 切页签并让面板可见，
        // 便于对真实窗口截图（`Table` 在进程内快照里渲染不出行）。
        if name == "devtools" {
            guard let app = AppState.live else { return ["error": "app state not ready"] }
            if let tab,
               let panel = DevToolsStore.DevPanel.allCases.first(where: { $0.rawValue.lowercased() == tab.lowercased() }) {
                app.devToolsStore.setActivePanel(panel)
            }
            // 面板可见性由 ContentView 的本地状态持有（不是 AppState），走命令
            // 总线触发它的 toggle；dev mode 开关与面板显隐在 toggleDevTools() 里
            // 始终成对翻转，所以它可以直接当作"面板是否已打开"的判据。
            if !app.devToolsStore.isDevModeEnabled {
                CommandBus.shared.send(.toggleDevTools)
            }
            return [
                "ok": true,
                "visible": app.devToolsStore.isDevModeEnabled,
                "panel": app.devToolsStore.activePanel.rawValue,
            ]
        }
        if name == "jobs" {
            // 作业面板（v0.9.21 ④-1）：工具栏上的 sheet，显隐是 Toolbar 的本地状态——
            // 走通知总线打开。只能开：关闭没有桥入口，`show:false` 照实回。
            guard show != false else {
                return ["ok": false, "error": "the jobs sheet can only be opened from the bridge — dismiss it in the UI"]
            }
            NotificationCenter.default.post(name: .openJobsPanel, object: nil)
            return ["ok": true, "visible": true]
        }
        guard name == "downloads" else { return ["error": "unknown panel"] }
        // v0.7.30：下载面板状态独立于 AppState（避免整个窗口重绘导致弹出卡顿）。
        let visible = show ?? !DownloadsPresentation.shared.isPresented
        DownloadsPresentation.shared.isPresented = visible
        return ["ok": true, "visible": visible]
    }

    /// Renders an open panel's content view to PNG **in-process** via
    /// `dataWithPDF` — unlike `screencapture -l` this works while the
    /// display is occluded, on another Space, or capture-shielded.
    static func panelSnapshot(name: String, tab: String?, width: CGFloat?, height: CGFloat?,
                              popupBlocks: Int = 0,
                              pageEditCount: Int = 0) async throws -> [String: Any] {
        if name == "sheetformulastatus" {
            let summary = SpreadsheetFormulaCore.Summary(
                formulaCount: 3, sharedCount: 1, arrayCount: 1,
                cachedDisplayCount: 3, status: .recalcOnOpen, recalcOnOpen: true)
            let size = NSSize(width: max(360, width ?? 520), height: max(80, height ?? 120))
            let host = NSHostingView(
                rootView: AnyView(SpreadsheetFormulaStatusView(summary: summary))
                    .padding(16)
                    .background(Color(nsColor: .windowBackgroundColor))
                    .frame(width: size.width, height: size.height, alignment: .topLeading)
            )
            host.frame = NSRect(origin: .zero, size: size)
            host.appearance = NSApp.windows.first { $0.isVisible && $0.frame.width > 800 }?.effectiveAppearance
                ?? NSApp.effectiveAppearance
            host.layoutSubtreeIfNeeded()
            for _ in 0..<5 {
                try? await Task.sleep(for: .milliseconds(60))
                host.needsLayout = true
                host.layoutSubtreeIfNeeded()
            }
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
                return ["error": "bitmap alloc failed"]
            }
            host.cacheDisplay(in: host.bounds, to: rep)
            guard let png = rep.representation(using: .png, properties: [:]) else {
                return ["error": "encode failed"]
            }
            let path = AutomationOutput.path("desire_sheetformulastatus_panel.png")
            try png.write(to: URL(fileURLWithPath: path))
            return ["path": path, "width": rep.pixelsWide, "height": rep.pixelsHigh,
                    "status": summary.status.rawValue,
                    "formulaCount": summary.formulaCount,
                    "recalcOnOpen": summary.recalcOnOpen]
        }
        if name == "officeconflict" {
            let opened = OfficeSourceVersionCore.Stamp(
                size: 42000, modifiedMillis: 1_790_000_000_000,
                sha256: String(repeating: "a", count: 64))
            let current = OfficeSourceVersionCore.Stamp(
                size: 45056, modifiedMillis: 1_790_000_300_000,
                sha256: String(repeating: "b", count: 64))
            let size = NSSize(width: max(440, width ?? 480), height: max(260, height ?? 320))
            let host = NSHostingView(
                rootView: AnyView(OfficeSourceConflictSheet(
                    fileName: "report.docx", opened: opened, current: current,
                    onReload: {}, onSaveCopy: {}, onCancel: {})
                    .background(Color(nsColor: .windowBackgroundColor))
                    .frame(width: size.width, height: size.height, alignment: .topLeading))
            )
            host.frame = NSRect(origin: .zero, size: size)
            host.appearance = NSApp.effectiveAppearance
            host.layoutSubtreeIfNeeded()
            for _ in 0..<5 {
                try? await Task.sleep(for: .milliseconds(60))
                host.needsLayout = true
                host.layoutSubtreeIfNeeded()
            }
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
                return ["error": "bitmap alloc failed"]
            }
            host.cacheDisplay(in: host.bounds, to: rep)
            guard let png = rep.representation(using: .png, properties: [:]) else {
                return ["error": "encode failed"]
            }
            let path = AutomationOutput.path("desire_officeconflict_panel.png")
            try png.write(to: URL(fileURLWithPath: path))
            return ["path": path, "width": rep.pixelsWide, "height": rep.pixelsHigh,
                    "code": "source-changed", "title": "This file changed outside Desire"]
        }
        if name == "videopreviewbusy" {
            let size = NSSize(width: max(220, width ?? 320), height: max(60, height ?? 96))
            let host = NSHostingView(
                rootView: AnyView(VideoPreviewStatusBadge()
                    .padding(16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                    .background(Color(nsColor: .windowBackgroundColor))
                    .frame(width: size.width, height: size.height))
            )
            host.frame = NSRect(origin: .zero, size: size)
            host.appearance = NSApp.effectiveAppearance
            host.layoutSubtreeIfNeeded()
            for _ in 0..<5 {
                try? await Task.sleep(for: .milliseconds(60))
                host.needsLayout = true
                host.layoutSubtreeIfNeeded()
            }
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
                return ["error": "bitmap alloc failed"]
            }
            host.cacheDisplay(in: host.bounds, to: rep)
            guard let png = rep.representation(using: .png, properties: [:]) else {
                return ["error": "encode failed"]
            }
            let path = AutomationOutput.path("desire_videopreviewbusy_panel.png")
            try png.write(to: URL(fileURLWithPath: path))
            return ["path": path, "width": rep.pixelsWide, "height": rep.pixelsHigh,
                    "accessibilityIdentifier": "video.preview.updating"]
        }
        if name == "residentunknown" {
            let size = NSSize(width: max(560, width ?? 660), height: max(420, height ?? 580))
            let host = NSHostingView(
                rootView: AnyView(JobsPanel())
                    .background(Color(nsColor: .windowBackgroundColor))
                    .frame(width: size.width, height: size.height, alignment: .topLeading)
            )
            host.frame = NSRect(origin: .zero, size: size)
            host.appearance = NSApp.windows.first { $0.isVisible && $0.frame.width > 800 }?.effectiveAppearance
                ?? NSApp.effectiveAppearance
            host.layoutSubtreeIfNeeded()
            for _ in 0..<6 {
                try? await Task.sleep(for: .milliseconds(70))
                host.needsLayout = true
                host.layoutSubtreeIfNeeded()
            }
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
                return ["error": "bitmap alloc failed"]
            }
            host.cacheDisplay(in: host.bounds, to: rep)
            guard let png = rep.representation(using: .png, properties: [:]) else {
                return ["error": "encode failed"]
            }
            let path = AutomationOutput.path("desire_residentunknown_panel.png")
            try png.write(to: URL(fileURLWithPath: path))
            return ["path": path, "width": rep.pixelsWide, "height": rep.pixelsHigh,
                    "unknownSideEffects": ResidentJobStore.shared.unknownRecoveryItems.count]
        }
        if name == "workflowfailure" {
            let size = NSSize(width: max(320, width ?? 420), height: max(140, height ?? 180))
            let host = NSHostingView(
                rootView: AnyView(WorkflowFailureNote(
                    code: .assertionFailed, pageActionAttempted: true,
                    outcomeKnown: false, retryable: false))
                    .padding(16)
                    .background(Color(nsColor: .windowBackgroundColor))
                    .frame(width: size.width, height: size.height, alignment: .topLeading)
            )
            host.frame = NSRect(origin: .zero, size: size)
            host.appearance = NSApp.windows.first { $0.isVisible && $0.frame.width > 800 }?.effectiveAppearance
                ?? NSApp.effectiveAppearance
            host.layoutSubtreeIfNeeded()
            for _ in 0..<5 {
                try? await Task.sleep(for: .milliseconds(60))
                host.needsLayout = true
                host.layoutSubtreeIfNeeded()
            }
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
                return ["error": "bitmap alloc failed"]
            }
            host.cacheDisplay(in: host.bounds, to: rep)
            guard let png = rep.representation(using: .png, properties: [:]) else {
                return ["error": "encode failed"]
            }
            let path = AutomationOutput.path("desire_workflowfailure_panel.png")
            try png.write(to: URL(fileURLWithPath: path))
            return ["path": path, "width": rep.pixelsWide, "height": rep.pixelsHigh,
                    "code": WorkflowFailureCore.Code.assertionFailed.rawValue,
                    "pageActionAttempted": true, "outcomeKnown": false, "retryable": false]
        }
        if name == "approvalreasons" {
            let explanation = ApprovalDecisionCore.Explanation(
                outcome: .needsConfirmation,
                reasonCodes: [.sitePolicyAllow, .forceConfirm, .dangerousRisk],
                effectiveMode: "allow", policyScope: "site", policyDecision: "allow")
            let size = NSSize(width: max(320, width ?? 420), height: max(160, height ?? 220))
            let host = NSHostingView(
                rootView: AnyView(ApprovalDecisionReasonsView(explanation: explanation))
                    .padding(16)
                    .background(Color(nsColor: .windowBackgroundColor))
                    .frame(width: size.width, height: size.height, alignment: .topLeading)
            )
            host.frame = NSRect(origin: .zero, size: size)
            host.appearance = NSApp.windows.first { $0.isVisible && $0.frame.width > 800 }?.effectiveAppearance
                ?? NSApp.effectiveAppearance
            host.layoutSubtreeIfNeeded()
            for _ in 0..<5 {
                try? await Task.sleep(for: .milliseconds(60))
                host.needsLayout = true
                host.layoutSubtreeIfNeeded()
            }
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
                return ["error": "bitmap alloc failed"]
            }
            host.cacheDisplay(in: host.bounds, to: rep)
            guard let png = rep.representation(using: .png, properties: [:]) else {
                return ["error": "encode failed"]
            }
            let path = AutomationOutput.path("desire_approvalreasons_panel.png")
            try png.write(to: URL(fileURLWithPath: path))
            return ["path": path, "width": rep.pixelsWide, "height": rep.pixelsHigh,
                    "outcome": explanation.outcome.rawValue,
                    "reasonCodes": explanation.reasonCodes.map(\.rawValue)]
        }
        if name == "sheetfrozenpanes" {
            let demo = SpreadsheetFrozenPaneSnapshotView.demo()
            let size = NSSize(width: max(320, width ?? CGFloat(demo.viewportWidth)),
                              height: max(220, height ?? CGFloat(demo.viewportHeight)))
            let host = NSHostingView(
                rootView: AnyView(SpreadsheetFrozenPaneSnapshotView(demo: demo))
                    .background(Color(nsColor: .windowBackgroundColor))
                    .frame(width: size.width, height: size.height, alignment: .topLeading)
            )
            host.frame = NSRect(origin: .zero, size: size)
            host.appearance = NSApp.windows.first { $0.isVisible && $0.frame.width > 800 }?.effectiveAppearance
                ?? NSApp.effectiveAppearance
            host.layoutSubtreeIfNeeded()
            for _ in 0..<5 {
                try? await Task.sleep(for: .milliseconds(60))
                host.needsLayout = true
                host.layoutSubtreeIfNeeded()
            }
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
                return ["error": "bitmap alloc failed"]
            }
            host.cacheDisplay(in: host.bounds, to: rep)
            guard let png = rep.representation(using: .png, properties: [:]) else {
                return ["error": "encode failed"]
            }
            let path = AutomationOutput.path("desire_sheetfrozenpanes_panel.png")
            try png.write(to: URL(fileURLWithPath: path))
            return ["path": path, "width": rep.pixelsWide, "height": rep.pixelsHigh,
                    "frozenRows": demo.frame.frozenRows,
                    "frozenColumns": demo.frame.frozenColumns,
                    "fallbackReason": demo.frame.fallbackReason.map { $0 as Any } ?? NSNull(),
                    "cells": demo.frame.cells.count,
                    "degradedMerges": demo.frame.degradedMerges.count,
                    "regions": [
                        "topLeft": [demo.frame.regions.topLeft.x, demo.frame.regions.topLeft.y,
                                    demo.frame.regions.topLeft.width, demo.frame.regions.topLeft.height],
                        "main": [demo.frame.regions.main.x, demo.frame.regions.main.y,
                                 demo.frame.regions.main.width, demo.frame.regions.main.height],
                    ]]
        }
        // 调试面板：`?name=devtools&tab=console|network|element` —— 用当场渲染的
        // NSHostingView 拍照。面板不在 popover 里（主窗分栏），走 ImageRenderer 路径，
        // 且需要临时切一下 live store 的 activePanel（渲染完立刻还原）。
        if name == "devtools" {
            return try await devToolsSnapshot(tab: tab)
        }
        if name == "whiteboard" {
            // 白板快照：走 BoardRenderService 离屏成图（隐藏双引擎 webview +
            // 全内容高 takeSnapshot）——离屏 NSHostingView 不驱动 webview，
            // 成图只能这么拿；失败回退块清单卡（非成图，仅块数据断言）。
            let session = AgentScheduler.shared.deliveryTarget
            let board = session.map { WhiteboardStore.shared.board(for: $0.conversationId?.uuidString) }
                ?? WhiteboardStore.shared.mostRecentBoard()
                ?? WhiteboardSpec()
            let snapshotWidth = max(360, width ?? 520)
            // 渲染失败要可见（v8 React 迁移期）：错误进日志而非静默降级卡。
            var renderResult: BoardRenderService.Result?
            if !board.blocks.isEmpty {
                do {
                    renderResult = try await BoardRenderService.shared.render(board, width: snapshotWidth)
                } catch {
                    Log.agent.error("board snapshot render failed: \(String(describing: error), privacy: .public)")
                }
            }
            if !board.blocks.isEmpty,
               let result = renderResult,
               let tiff = result.image.tiffRepresentation,
               let rep = NSBitmapImageRep(data: tiff),
               let png = rep.representation(using: .png, properties: [:]),
               let base64 = png.base64EncodedString() as String? {
                return ["format": "png", "base64": base64,
                        "rendered": result.rendered, "errors": result.errors,
                        "blocks": board.blocks.count]
            }
            let size = NSSize(width: snapshotWidth, height: max(360, height ?? 560))
            let rootView = AnyView(WhiteboardSnapshotView(board: board))
            let host = NSHostingView(
                rootView: rootView
                    .appAccent(AppAccent.current)
                    .background(Color(nsColor: .windowBackgroundColor))
                    .frame(width: size.width, height: size.height)
            )
            host.frame = NSRect(origin: .zero, size: size)
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
                return ["error": "bitmap rep failed"]
            }
            host.cacheDisplay(in: host.bounds, to: rep)
            guard let png = rep.representation(using: .png, properties: [:]),
                  let base64 = png.base64EncodedString() as String? else {
                return ["error": "png encode failed"]
            }
            return ["format": "png", "base64": base64,
                    "fallback": "block-card",
                    "blocks": board.blocks.count]
        }
        if name == "adblock" || name == "passwords" || name == "batch" {
            // 三个离屏可渲染面板：数据都在单例/共享 store 里，init 即载。
            guard let app = AppState.live else { return ["error": "app state not ready"] }
            let size = NSSize(width: max(320, width ?? 440), height: max(320, height ?? 520))
            let rootView: AnyView
            switch name {
            case "adblock": rootView = AnyView(AdBlockPanel())
            case "passwords": rootView = AnyView(PasswordPanel(passwordStore: app.passwordStore))
            default: rootView = AnyView(BatchMediaPanel(
                store: BatchMediaExportStore.shared,
                mediaStore: MediaExportStore.shared))
            }
            let host = NSHostingView(
                rootView: rootView
                    .appAccent(AppAccent.current)
                    .background(Color(nsColor: .windowBackgroundColor))
                    .frame(width: size.width, height: size.height)
            )
            host.frame = NSRect(origin: .zero, size: size)
            host.appearance = NSApp.windows.first { $0.isVisible && $0.frame.width > 800 }?.effectiveAppearance
                ?? NSApp.effectiveAppearance
            host.layoutSubtreeIfNeeded()
            for _ in 0..<6 {
                try? await Task.sleep(for: .milliseconds(70))
                host.needsLayout = true
                host.layoutSubtreeIfNeeded()
            }
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
                return ["error": "bitmap alloc failed"]
            }
            host.cacheDisplay(in: host.bounds, to: rep)
            guard let png = rep.representation(using: .png, properties: [:]) else {
                return ["error": "encode failed"]
            }
            let path = AutomationOutput.path("desire_\(name)_panel.png")
            try png.write(to: URL(fileURLWithPath: path))
            return ["path": path, "width": rep.pixelsWide, "height": rep.pixelsHigh]
        }
        if name == "workspaces" {
            return try await workspacesSnapshot(width: width ?? 520, height: height ?? 640)
        }
        if name == "inbox" {
            return try await agentInboxSnapshot(width: width ?? 420, height: height ?? 900)
        }
        if name == "agentstats" {
            // Agent 面板的"使用统计"页：同样当场渲染（面板在主窗分栏里）。尺寸可指定——
            // 这一页在**窄面板**下最容易挤坏，要能按 420/900 两种宽度各拍一张。
            return try await agentStatsSnapshot(width: width ?? 420, height: height ?? 900)
        }
        if name == "readercolors" {
            // 阅读器自定义配色面板（v0.9.27 ①-1）：夹具设置数据在 init 里备好。
            var fixture = ReaderSettings()
            fixture.customBackground = "#FBF7EE"
            fixture.customText = "#2B2620"
            fixture.customAccent = "#2F6FEB"
            fixture.theme = .custom
            let size = NSSize(width: max(420, width ?? 520), height: max(360, height ?? 460))
            let hostView = NSHostingView(
                rootView: AnyView(ReaderColorsSheet(settings: .constant(fixture)))
                    .appAccent(AppAccent.current)
                    .background(Color(nsColor: .windowBackgroundColor))
                    .frame(width: size.width, height: size.height)
            )
            hostView.frame = NSRect(origin: .zero, size: size)
            hostView.appearance = NSApp.windows.first { $0.isVisible && $0.frame.width > 800 }?.effectiveAppearance
                ?? NSApp.effectiveAppearance
            hostView.layoutSubtreeIfNeeded()
            for _ in 0..<6 {
                try? await Task.sleep(for: .milliseconds(70))
                hostView.needsLayout = true
                hostView.layoutSubtreeIfNeeded()
            }
            guard let rep = hostView.bitmapImageRepForCachingDisplay(in: hostView.bounds) else {
                return ["error": "bitmap alloc failed"]
            }
            hostView.cacheDisplay(in: hostView.bounds, to: rep)
            guard let png = rep.representation(using: .png, properties: [:]) else {
                return ["error": "encode failed"]
            }
            let path = StorageRoot.directory.appendingPathComponent("readercolors-panel.png").path
            try png.write(to: URL(fileURLWithPath: path))
            return ["path": path, "width": rep.pixelsWide, "height": rep.pixelsHigh,
                    "theme": fixture.theme.rawValue]
        }
        if name == "agentsitepolicy" {
            // 站点 × 工具三态弹层（v0.9.29 ②-1）：夹具预置覆盖行，不读写规则。
            let fixture = [
                ToolGateCore.SiteOverride(toolName: "executeJS", host: "bank.example", mode: .deny),
                ToolGateCore.SiteOverride(toolName: "executeJS", host: "docs.example", mode: .allow),
            ]
            let size = NSSize(width: max(460, width ?? 460), height: max(560, height ?? 560))
            let hostView = NSHostingView(
                rootView: AnyView(ToolSitePolicySheet(
                    toolName: "executeJS", previewOverrides: fixture,
                    initialHost: "bank.example", initialMode: .deny))
                    .appAccent(AppAccent.current)
                    .background(Color(nsColor: .windowBackgroundColor))
                    .frame(width: size.width, height: size.height)
            )
            hostView.frame = NSRect(origin: .zero, size: size)
            hostView.appearance = NSApp.windows.first { $0.isVisible && $0.frame.width > 800 }?.effectiveAppearance
                ?? NSApp.effectiveAppearance
            hostView.layoutSubtreeIfNeeded()
            for _ in 0..<6 {
                try? await Task.sleep(for: .milliseconds(70))
                hostView.needsLayout = true
                hostView.layoutSubtreeIfNeeded()
            }
            guard let rep = hostView.bitmapImageRepForCachingDisplay(in: hostView.bounds) else {
                return ["error": "bitmap alloc failed"]
            }
            hostView.cacheDisplay(in: hostView.bounds, to: rep)
            guard let png = rep.representation(using: .png, properties: [:]) else {
                return ["error": "encode failed"]
            }
            let path = StorageRoot.directory.appendingPathComponent("agentsitepolicy-panel.png").path
            try png.write(to: URL(fileURLWithPath: path))
            return ["path": path, "width": rep.pixelsWide, "height": rep.pixelsHigh,
                    "overrides": fixture.count]
        }
        if name == "notificationsactions" {
            // 通知动作自定义弹层（v0.9.29 ④-1）：夹具隐藏 Retry，不读写配置。
            let fixture = NotificationActionCore.setting(
                config: NotificationActionCore.Config(),
                category: .taskFailed, action: .retryTask, enabled: false)
                ?? NotificationActionCore.Config()
            let size = NSSize(width: max(560, width ?? 560), height: max(430, height ?? 430))
            let hostView = NSHostingView(
                rootView: AnyView(NotificationActionSettingsSheet(previewConfig: fixture))
                    .appAccent(AppAccent.current)
                    .background(Color(nsColor: .windowBackgroundColor))
                    .frame(width: size.width, height: size.height)
            )
            hostView.frame = NSRect(origin: .zero, size: size)
            hostView.appearance = NSApp.windows.first { $0.isVisible && $0.frame.width > 800 }?.effectiveAppearance
                ?? NSApp.effectiveAppearance
            hostView.layoutSubtreeIfNeeded()
            for _ in 0..<6 {
                try? await Task.sleep(for: .milliseconds(70))
                hostView.needsLayout = true
                hostView.layoutSubtreeIfNeeded()
            }
            guard let rep = hostView.bitmapImageRepForCachingDisplay(in: hostView.bounds) else {
                return ["error": "bitmap alloc failed"]
            }
            hostView.cacheDisplay(in: hostView.bounds, to: rep)
            guard let png = rep.representation(using: .png, properties: [:]) else {
                return ["error": "encode failed"]
            }
            let path = StorageRoot.directory.appendingPathComponent("notificationsactions-panel.png").path
            try png.write(to: URL(fileURLWithPath: path))
            let hiddenCount = fixture.normalized().hidden?.values.reduce(0) { $0 + $1.count } ?? 0
            return ["path": path, "width": rep.pixelsWide, "height": rep.pixelsHigh,
                    "categories": NotificationActionCore.Category.allCases.count,
                    "hidden": hiddenCount]
        }
        if name == "docxtextbox" {
            // DOCX 文本框/域指令编辑弹层（v0.9.29 ⑦-1）：现场生成最小 fixture，不触碰用户文件。
            let fm = FileManager.default
            let fixtureDir = StorageRoot.directory.appendingPathComponent("docxtextbox-fixture")
            let fixtureDocx = StorageRoot.directory.appendingPathComponent("docxtextbox-fixture.docx")
            try? fm.removeItem(at: fixtureDir)
            try? fm.removeItem(at: fixtureDocx)
            let wordDir = fixtureDir.appendingPathComponent("word")
            try fm.createDirectory(at: wordDir, withIntermediateDirectories: true)
            let documentXML = """
            <?xml version="1.0" encoding="UTF-8"?>
            <w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" xmlns:wps="http://schemas.microsoft.com/office/word/2010/wordprocessingShape"><w:body><w:p><w:r><w:t>Plain body paragraph</w:t></w:r></w:p><w:p><w:r><w:drawing><wps:txbx><w:txbxContent><w:p><w:r><w:rPr><w:b/></w:rPr><w:t>Old Label</w:t></w:r></w:p><w:p><w:r><w:fldChar w:fldCharType="begin"/></w:r><w:r><w:instrText xml:space="preserve"> PAGE </w:instrText></w:r><w:r><w:fldChar w:fldCharType="separate"/></w:r><w:r><w:t>3</w:t></w:r><w:r><w:fldChar w:fldCharType="end"/></w:r></w:p></w:txbxContent></wps:txbx></w:drawing></w:r></w:p><w:p><w:r><w:instrText> TOC \\o "1-3" </w:instrText></w:r><w:r><w:t>Contents</w:t></w:r></w:p></w:body></w:document>
            """
            try Data(documentXML.utf8).write(to: wordDir.appendingPathComponent("document.xml"))
            _ = try? ProcessTimeout.run(
                executable: URL(fileURLWithPath: "/usr/bin/zip"),
                arguments: ["-q", "-r", fixtureDocx.path, "."],
                timeout: 30, workingDirectory: fixtureDir)
            let size = NSSize(width: max(680, width ?? 680), height: max(620, height ?? 620))
            let hostView = NSHostingView(
                rootView: AnyView(DocxParagraphEditorView(fileURL: fixtureDocx, onSaved: {}))
                    .appAccent(AppAccent.current)
                    .background(Color(nsColor: .windowBackgroundColor))
                    .frame(width: size.width, height: size.height)
            )
            hostView.frame = NSRect(origin: .zero, size: size)
            hostView.appearance = NSApp.windows.first { $0.isVisible && $0.frame.width > 800 }?.effectiveAppearance
                ?? NSApp.effectiveAppearance
            hostView.layoutSubtreeIfNeeded()
            for _ in 0..<8 {
                try? await Task.sleep(for: .milliseconds(80))
                hostView.needsLayout = true
                hostView.layoutSubtreeIfNeeded()
            }
            guard let rep = hostView.bitmapImageRepForCachingDisplay(in: hostView.bounds) else {
                return ["error": "bitmap alloc failed"]
            }
            hostView.cacheDisplay(in: hostView.bounds, to: rep)
            guard let png = rep.representation(using: .png, properties: [:]) else {
                return ["error": "encode failed"]
            }
            let path = StorageRoot.directory.appendingPathComponent("docxtextbox-panel.png").path
            try png.write(to: URL(fileURLWithPath: path))
            return ["path": path, "width": rep.pixelsWide, "height": rep.pixelsHigh]
        }
        if name == "agenttaskeditor" {
            // 新建任务表单（v0.9.27 ④-1 加 webhook HMAC 签名区）：夹具预填，不落盘。
            let size = NSSize(width: max(420, width ?? 420), height: max(600, height ?? 760))
            let hostView = NSHostingView(
                rootView: AnyView(AgentTaskEditorSheet(
                    initialTriggerKind: "webhook",
                    initialRequireSignature: true,
                    initialSigningSecret: String(repeating: "ab", count: 16)))
                    .appAccent(AppAccent.current)
                    .background(Color(nsColor: .windowBackgroundColor))
                    .frame(width: size.width, height: size.height)
            )
            hostView.frame = NSRect(origin: .zero, size: size)
            hostView.appearance = NSApp.windows.first { $0.isVisible && $0.frame.width > 800 }?.effectiveAppearance
                ?? NSApp.effectiveAppearance
            hostView.layoutSubtreeIfNeeded()
            for _ in 0..<6 {
                try? await Task.sleep(for: .milliseconds(70))
                hostView.needsLayout = true
                hostView.layoutSubtreeIfNeeded()
            }
            guard let rep = hostView.bitmapImageRepForCachingDisplay(in: hostView.bounds) else {
                return ["error": "bitmap alloc failed"]
            }
            hostView.cacheDisplay(in: hostView.bounds, to: rep)
            guard let png = rep.representation(using: .png, properties: [:]) else {
                return ["error": "encode failed"]
            }
            let path = StorageRoot.directory.appendingPathComponent("agenttaskeditor-panel.png").path
            try png.write(to: URL(fileURLWithPath: path))
            return ["path": path, "width": rep.pixelsWide, "height": rep.pixelsHigh]
        }
        if name == "agenttasks" {
            // 值守周视图（v0.8.83 批 4）：宽/窄两档各拍一张，确认 7 天网格不挤坏。
            return try await agentTasksSnapshot(width: width ?? 420, height: height ?? 900)
        }
        if name == "skillpatch" {
            // 技能修正建议条（v0.8.76 批 4）：用收件箱里现成的补丁卡离屏直拍。
            // 成图写进存储根（封闭启动时即 data-dir）——不往用户主目录落文件。
            let pending = SkillCandidateStore.shared.candidates.filter { $0.patch != nil }
            let size = NSSize(width: max(320, width ?? 420), height: max(80, height ?? 160))
            let rootView = AnyView(AgentSkillPatchBanner(
                patches: pending, contentMaxWidth: nil, onAdopt: { _ in }, onDiscard: { _ in }))
            let host = NSHostingView(
                rootView: rootView
                    .appAccent(AppAccent.current)
                    .background(Color(nsColor: .windowBackgroundColor))
                    .frame(width: size.width, height: size.height)
            )
            host.frame = NSRect(origin: .zero, size: size)
            host.appearance = NSApp.windows.first { $0.isVisible && $0.frame.width > 800 }?.effectiveAppearance
                ?? NSApp.effectiveAppearance
            host.layoutSubtreeIfNeeded()
            for _ in 0..<6 {
                try? await Task.sleep(for: .milliseconds(70))
                host.needsLayout = true
                host.layoutSubtreeIfNeeded()
            }
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
                return ["error": "bitmap alloc failed"]
            }
            host.cacheDisplay(in: host.bounds, to: rep)
            guard let png = rep.representation(using: .png, properties: [:]) else {
                return ["error": "encode failed"]
            }
            let path = StorageRoot.directory.appendingPathComponent("skillpatch-panel.png").path
            try png.write(to: URL(fileURLWithPath: path))
            return ["path": path, "patches": pending.count,
                    "width": rep.pixelsWide, "height": rep.pixelsHigh]
        }
        if name == "sitecontrols" {
            // 锁图标弹层（站点控制中心）的离屏快照（v0.8.80 权限编辑区）：数据在单例里，
            // 动作全部 no-op——只看布局。
            guard let app = AppState.live else { return ["error": "app state not ready"] }
            let host = "example.com"
            let actions = SiteControlsView.Actions(
                zoomIn: {}, zoomOut: {}, zoomReset: {}, toggleDarkMode: {}, toggleAutoPlay: {},
                setSiteJavaScript: { _ in },
                editFont: {}, manageBlocked: {}, clearOverrides: {},
                toggleReader: {}, fillAddress: { _ in }, fillCard: { _ in }, setSiteMuted: { _ in },
                setSiteAdBlockExempt: { _ in },
                setSiteAutoBilingual: { _ in },
                watchPage: {}, recordWorkflow: {})
            let size = NSSize(width: max(300, width ?? 340), height: max(400, height ?? 900))
            let hostView = NSHostingView(
                rootView: AnyView(SiteControlsView(
                    host: host, store: app.siteSettingsStore, permissionStore: app.permissionStore,
                    autofillStore: app.formAutofillStore,
                    globalAutoPlay: .requireUserAction, pageZoom: 1.0, blockedCount: 0,
                    popupBlocks: popupBlocks,
                    demoEditCount: pageEditCount > 0 ? pageEditCount : nil,
                    currentURL: "https://\(host)/", isReaderActive: false, actions: actions))
                    .appAccent(AppAccent.current)
                    .background(Color(nsColor: .windowBackgroundColor))
                    .frame(width: size.width, height: size.height)
            )
            hostView.frame = NSRect(origin: .zero, size: size)
            hostView.appearance = NSApp.windows.first { $0.isVisible && $0.frame.width > 800 }?.effectiveAppearance
                ?? NSApp.effectiveAppearance
            hostView.layoutSubtreeIfNeeded()
            for _ in 0..<6 {
                try? await Task.sleep(for: .milliseconds(70))
                hostView.needsLayout = true
                hostView.layoutSubtreeIfNeeded()
            }
            guard let rep = hostView.bitmapImageRepForCachingDisplay(in: hostView.bounds) else {
                return ["error": "bitmap alloc failed"]
            }
            hostView.cacheDisplay(in: hostView.bounds, to: rep)
            guard let png = rep.representation(using: .png, properties: [:]) else {
                return ["error": "encode failed"]
            }
            let path = StorageRoot.directory.appendingPathComponent("sitecontrols-panel.png").path
            try png.write(to: URL(fileURLWithPath: path))
            return ["path": path, "host": host,
                    "width": rep.pixelsWide, "height": rep.pixelsHigh]
        }
        if name == "imagebatchexif" {
            // 批量 EXIF / 隐私清理 sheet（v0.9.28 ⑥-1）：夹具初始态，不触发写文件。
            let size = NSSize(width: max(480, width ?? 540), height: max(500, height ?? 620))
            let hostView = NSHostingView(
                rootView: AnyView(ImageBatchEXIFSheet(initialFolder: "/Users/you/Pictures"))
                    .appAccent(AppAccent.current)
                    .background(Color(nsColor: .windowBackgroundColor))
                    .frame(width: size.width, height: size.height)
            )
            hostView.frame = NSRect(origin: .zero, size: size)
            hostView.appearance = NSApp.windows.first { $0.isVisible && $0.frame.width > 800 }?.effectiveAppearance
                ?? NSApp.effectiveAppearance
            hostView.layoutSubtreeIfNeeded()
            for _ in 0..<6 {
                try? await Task.sleep(for: .milliseconds(70))
                hostView.needsLayout = true
                hostView.layoutSubtreeIfNeeded()
            }
            guard let rep = hostView.bitmapImageRepForCachingDisplay(in: hostView.bounds) else {
                return ["error": "bitmap alloc failed"]
            }
            hostView.cacheDisplay(in: hostView.bounds, to: rep)
            guard let png = rep.representation(using: .png, properties: [:]) else {
                return ["error": "encode failed"]
            }
            let path = StorageRoot.directory.appendingPathComponent("imagebatchexif-panel.png").path
            try png.write(to: URL(fileURLWithPath: path))
            return ["path": path, "width": rep.pixelsWide, "height": rep.pixelsHigh]
        }
        if name == "pdfcompare" {
            // PDF 对比审阅（v0.9.28 ⑦-1 视觉 tab）：夹具 report，不触发异步比较。
            let textReport = PDFCompareCore.Report(
                pages: [
                    PDFCompareCore.PageDiff(index: 1, status: .changed,
                                            oldLineCount: 2, newLineCount: 2,
                                            added: 1, removed: 1, truncated: false,
                                            textless: false, lines: []),
                    PDFCompareCore.PageDiff(index: 2, status: .same,
                                            oldLineCount: 1, newLineCount: 1,
                                            added: 0, removed: 0, truncated: false,
                                            textless: false, lines: []),
                ],
                summary: PDFCompareCore.Summary(same: 1, changed: 1, added: 0,
                                                removed: 0, totalAddedLines: 1,
                                                totalRemovedLines: 1),
                textlessPages: [])
            let visualReport = PDFVisualDiffCore.report(
                pages: [
                    PDFVisualDiffCore.PageVisual(
                        index: 1, status: .changed, changedPixels: 12_800,
                        changedFraction: 0.02,
                        boxes: [PDFVisualDiffCore.Box(x: 0.1, y: 0.2, width: 0.3,
                                                      height: 0.2)],
                        boxesOverflow: false),
                    PDFVisualDiffCore.PageVisual(
                        index: 2, status: .same, changedPixels: 0,
                        changedFraction: 0, boxes: [], boxesOverflow: false),
                ],
                maxPages: 100, longEdge: 800)
            let size = NSSize(width: max(640, width ?? 880), height: max(480, height ?? 620))
            let hostView = NSHostingView(
                rootView: AnyView(PDFCompareSheet(
                    aURL: URL(fileURLWithPath: "/tmp/pdfcompare-a.pdf"),
                    bURL: URL(fileURLWithPath: "/tmp/pdfcompare-b.pdf"),
                    initialReport: textReport,
                    initialVisualReport: visualReport))
                    .appAccent(AppAccent.current)
                    .background(Color(nsColor: .windowBackgroundColor))
                    .frame(width: size.width, height: size.height)
            )
            hostView.frame = NSRect(origin: .zero, size: size)
            hostView.appearance = NSApp.windows.first { $0.isVisible && $0.frame.width > 800 }?.effectiveAppearance
                ?? NSApp.effectiveAppearance
            hostView.layoutSubtreeIfNeeded()
            for _ in 0..<6 {
                try? await Task.sleep(for: .milliseconds(70))
                hostView.needsLayout = true
                hostView.layoutSubtreeIfNeeded()
            }
            guard let rep = hostView.bitmapImageRepForCachingDisplay(in: hostView.bounds) else {
                return ["error": "bitmap alloc failed"]
            }
            hostView.cacheDisplay(in: hostView.bounds, to: rep)
            guard let png = rep.representation(using: .png, properties: [:]) else {
                return ["error": "encode failed"]
            }
            let path = StorageRoot.directory.appendingPathComponent("pdfcompare-panel.png").path
            try png.write(to: URL(fileURLWithPath: path))
            return ["path": path, "pages": 2,
                    "visualChanged": visualReport.summary.changed,
                    "width": rep.pixelsWide, "height": rep.pixelsHigh]
        }
        if name == "mcpcatalog" {
            // MCP 提示与资源工作台（v0.9.28 ②-1）：夹具 prompt 参数 + resource 列表，不联网。
            let fixture = MCPCatalogCore.Catalog(
                prompts: [
                    MCPCatalogCore.Prompt(
                        name: "summarize",
                        description: "Summarize a document with a short style hint",
                        arguments: [
                            MCPCatalogCore.Argument(name: "topic", description: "Topic to summarize",
                                                    required: true),
                            MCPCatalogCore.Argument(name: "style", description: "Optional style",
                                                    required: false),
                        ]),
                ],
                resources: [
                    MCPCatalogCore.Resource(uri: "file:///docs/readme.md", name: "readme.md",
                                            description: "Project readme", mimeType: "text/markdown"),
                    MCPCatalogCore.Resource(uri: "file:///docs/data.json", name: "data.json",
                                            description: "Structured payload",
                                            mimeType: "application/json"),
                ])
            let size = NSSize(width: max(520, width ?? 620), height: max(420, height ?? 560))
            let hostView = NSHostingView(
                rootView: AnyView(MCPCatalogSheet(serverName: "fixture-server",
                                                  initialCatalog: fixture))
                    .appAccent(AppAccent.current)
                    .background(Color(nsColor: .windowBackgroundColor))
                    .frame(width: size.width, height: size.height)
            )
            hostView.frame = NSRect(origin: .zero, size: size)
            hostView.appearance = NSApp.windows.first { $0.isVisible && $0.frame.width > 800 }?.effectiveAppearance
                ?? NSApp.effectiveAppearance
            hostView.layoutSubtreeIfNeeded()
            for _ in 0..<6 {
                try? await Task.sleep(for: .milliseconds(70))
                hostView.needsLayout = true
                hostView.layoutSubtreeIfNeeded()
            }
            guard let rep = hostView.bitmapImageRepForCachingDisplay(in: hostView.bounds) else {
                return ["error": "bitmap alloc failed"]
            }
            hostView.cacheDisplay(in: hostView.bounds, to: rep)
            guard let png = rep.representation(using: .png, properties: [:]) else {
                return ["error": "encode failed"]
            }
            let path = StorageRoot.directory.appendingPathComponent("mcpcatalog-panel.png").path
            try png.write(to: URL(fileURLWithPath: path))
            return ["path": path, "prompts": fixture.prompts.count,
                    "resources": fixture.resources.count,
                    "width": rep.pixelsWide, "height": rep.pixelsHigh]
        }
        if name == "sitefont" {
            // 站点字体弹层（v0.9.28 ①-1 加 Text Scale Picker）：动作 no-op，只看布局。
            guard let app = AppState.live else { return ["error": "app state not ready"] }
            let host = "example.com"
            let size = NSSize(width: max(360, width ?? 400), height: max(300, height ?? 360))
            let hostView = NSHostingView(
                rootView: AnyView(SiteFontSheet(
                    host: host, store: app.siteSettingsStore, onReapply: {}))
                    .appAccent(AppAccent.current)
                    .background(Color(nsColor: .windowBackgroundColor))
                    .frame(width: size.width, height: size.height)
            )
            hostView.frame = NSRect(origin: .zero, size: size)
            hostView.appearance = NSApp.windows.first { $0.isVisible && $0.frame.width > 800 }?.effectiveAppearance
                ?? NSApp.effectiveAppearance
            hostView.layoutSubtreeIfNeeded()
            for _ in 0..<6 {
                try? await Task.sleep(for: .milliseconds(70))
                hostView.needsLayout = true
                hostView.layoutSubtreeIfNeeded()
            }
            guard let rep = hostView.bitmapImageRepForCachingDisplay(in: hostView.bounds) else {
                return ["error": "bitmap alloc failed"]
            }
            hostView.cacheDisplay(in: hostView.bounds, to: rep)
            guard let png = rep.representation(using: .png, properties: [:]) else {
                return ["error": "encode failed"]
            }
            let path = StorageRoot.directory.appendingPathComponent("sitefont-panel.png").path
            try png.write(to: URL(fileURLWithPath: path))
            return ["path": path, "host": host,
                    "width": rep.pixelsWide, "height": rep.pixelsHigh]
        }
        if name == "imageanimation" {
            // 逐帧动画导出弹层（v0.9.21 ⑥-1）：动作 no-op，只看布局。
            let size = NSSize(width: max(320, width ?? 380), height: max(260, height ?? 320))
            let hostView = NSHostingView(
                rootView: AnyView(FrameAnimationSheet(
                    visibleLayers: 3, sourceDelays: [0.05, 0.2, 0.05],
                    onCancel: {}, onExport: { _, _, _, _, _ in }))
                    .appAccent(AppAccent.current)
                    .background(Color(nsColor: .windowBackgroundColor))
                    .frame(width: size.width, height: size.height)
            )
            hostView.frame = NSRect(origin: .zero, size: size)
            hostView.appearance = NSApp.windows.first { $0.isVisible && $0.frame.width > 800 }?.effectiveAppearance
                ?? NSApp.effectiveAppearance
            hostView.layoutSubtreeIfNeeded()
            for _ in 0..<6 {
                try? await Task.sleep(for: .milliseconds(70))
                hostView.needsLayout = true
                hostView.layoutSubtreeIfNeeded()
            }
            guard let rep = hostView.bitmapImageRepForCachingDisplay(in: hostView.bounds) else {
                return ["error": "bitmap alloc failed"]
            }
            hostView.cacheDisplay(in: hostView.bounds, to: rep)
            guard let png = rep.representation(using: .png, properties: [:]) else {
                return ["error": "encode failed"]
            }
            let path = StorageRoot.directory.appendingPathComponent("imageanimation-panel.png").path
            try png.write(to: URL(fileURLWithPath: path))
            return ["path": path, "width": rep.pixelsWide, "height": rep.pixelsHigh]
        }
        if name == "imagestack" {
            // 对齐并堆栈弹层（v0.9.25 ⑥-1）：夹具选中两层，动作 no-op。
            let size = NSSize(width: max(340, width ?? 380), height: max(240, height ?? 290))
            let hostView = NSHostingView(
                rootView: AnyView(LayerStackSheet(
                    selectedCount: 2, onCancel: {}, onStack: { _, _, _ in }))
                    .appAccent(AppAccent.current)
                    .background(Color(nsColor: .windowBackgroundColor))
                    .frame(width: size.width, height: size.height)
            )
            hostView.frame = NSRect(origin: .zero, size: size)
            hostView.appearance = NSApp.windows.first { $0.isVisible && $0.frame.width > 800 }?.effectiveAppearance
                ?? NSApp.effectiveAppearance
            hostView.layoutSubtreeIfNeeded()
            for _ in 0..<6 {
                try? await Task.sleep(for: .milliseconds(70))
                hostView.needsLayout = true
                hostView.layoutSubtreeIfNeeded()
            }
            guard let rep = hostView.bitmapImageRepForCachingDisplay(in: hostView.bounds) else {
                return ["error": "bitmap alloc failed"]
            }
            hostView.cacheDisplay(in: hostView.bounds, to: rep)
            guard let png = rep.representation(using: .png, properties: [:]) else {
                return ["error": "encode failed"]
            }
            let path = StorageRoot.directory.appendingPathComponent("imagestack-panel.png").path
            try png.write(to: URL(fileURLWithPath: path))
            return ["path": path, "width": rep.pixelsWide, "height": rep.pixelsHigh]
        }
        if name == "pptxcomments" {
            // PPTX 批注 sheet（v0.9.27 ⑦-1）：夹具文本/作者，不触发磁盘写入。
            let size = NSSize(width: max(380, width ?? 420), height: max(300, height ?? 360))
            let hostView = NSHostingView(
                rootView: AnyView(PPTXCommentSheet(
                    fileURL: URL(fileURLWithPath: "/tmp/fixture.pptx"),
                    slideIndex: 1,
                    initialText: "Tighten this slide and add the launch date.",
                    initialAuthor: "Reviewer",
                    onSaved: { _ in }))
                    .appAccent(AppAccent.current)
                    .background(Color(nsColor: .windowBackgroundColor))
                    .frame(width: size.width, height: size.height)
            )
            hostView.frame = NSRect(origin: .zero, size: size)
            hostView.appearance = NSApp.windows.first { $0.isVisible && $0.frame.width > 800 }?.effectiveAppearance
                ?? NSApp.effectiveAppearance
            hostView.layoutSubtreeIfNeeded()
            for _ in 0..<6 {
                try? await Task.sleep(for: .milliseconds(70))
                hostView.needsLayout = true
                hostView.layoutSubtreeIfNeeded()
            }
            guard let rep = hostView.bitmapImageRepForCachingDisplay(in: hostView.bounds) else {
                return ["error": "bitmap alloc failed"]
            }
            hostView.cacheDisplay(in: hostView.bounds, to: rep)
            guard let png = rep.representation(using: .png, properties: [:]) else {
                return ["error": "encode failed"]
            }
            let path = StorageRoot.directory.appendingPathComponent("pptxcomments-panel.png").path
            try png.write(to: URL(fileURLWithPath: path))
            return ["path": path, "width": rep.pixelsWide, "height": rep.pixelsHigh]
        }
        if name == "pptxcrop" {
            // PPTX 图片裁剪 sheet（v0.9.25 ⑦-2）：夹具初始裁剪，动作 no-op。
            let size = NSSize(width: max(340, width ?? 360), height: max(240, height ?? 330))
            let hostView = NSHostingView(
                rootView: AnyView(PPTXCropSheet(
                    fileURL: URL(fileURLWithPath: "/tmp/fixture.pptx"),
                    slideIndex: 1, pictureIndex: 0, pictureName: "Photo",
                    preview: nil,
                    initialCrop: PPTXCropCore.Crop(left: 0.1, top: 0.05,
                                                   right: 0.0, bottom: 0.15),
                    onSaved: { _ in }))
                    .appAccent(AppAccent.current)
                    .background(Color(nsColor: .windowBackgroundColor))
                    .frame(width: size.width, height: size.height)
            )
            hostView.frame = NSRect(origin: .zero, size: size)
            hostView.appearance = NSApp.windows.first { $0.isVisible && $0.frame.width > 800 }?.effectiveAppearance
                ?? NSApp.effectiveAppearance
            hostView.layoutSubtreeIfNeeded()
            for _ in 0..<6 {
                try? await Task.sleep(for: .milliseconds(70))
                hostView.needsLayout = true
                hostView.layoutSubtreeIfNeeded()
            }
            guard let rep = hostView.bitmapImageRepForCachingDisplay(in: hostView.bounds) else {
                return ["error": "bitmap alloc failed"]
            }
            hostView.cacheDisplay(in: hostView.bounds, to: rep)
            guard let png = rep.representation(using: .png, properties: [:]) else {
                return ["error": "encode failed"]
            }
            let path = StorageRoot.directory.appendingPathComponent("pptxcrop-panel.png").path
            try png.write(to: URL(fileURLWithPath: path))
            return ["path": path, "width": rep.pixelsWide, "height": rep.pixelsHigh]
        }
        if name == "videoanimation" {
            // 视频导出 GIF/APNG 弹层（v0.9.25 ⑤-1）：纯内容视图 + 夹具时长，动作 no-op。
            let size = NSSize(width: max(360, width ?? 420), height: max(300, height ?? 430))
            let hostView = NSHostingView(
                rootView: AnyView(VideoAnimationSheetContent(
                    duration: 6.0, state: .idle,
                    onExport: { _ in }, onCancelRunning: {}, onReveal: { _ in }, onDone: {}))
                    .appAccent(AppAccent.current)
                    .background(Color(nsColor: .windowBackgroundColor))
                    .frame(width: size.width, height: size.height)
            )
            hostView.frame = NSRect(origin: .zero, size: size)
            hostView.appearance = NSApp.windows.first { $0.isVisible && $0.frame.width > 800 }?.effectiveAppearance
                ?? NSApp.effectiveAppearance
            hostView.layoutSubtreeIfNeeded()
            for _ in 0..<6 {
                try? await Task.sleep(for: .milliseconds(70))
                hostView.needsLayout = true
                hostView.layoutSubtreeIfNeeded()
            }
            guard let rep = hostView.bitmapImageRepForCachingDisplay(in: hostView.bounds) else {
                return ["error": "bitmap alloc failed"]
            }
            hostView.cacheDisplay(in: hostView.bounds, to: rep)
            guard let png = rep.representation(using: .png, properties: [:]) else {
                return ["error": "encode failed"]
            }
            let path = StorageRoot.directory.appendingPathComponent("videoanimation-panel.png").path
            try png.write(to: URL(fileURLWithPath: path))
            return ["path": path, "width": rep.pixelsWide, "height": rep.pixelsHigh]
        }
        if name == "videoframes" {
            // 帧序列导出弹层（v0.9.26 ⑤-1）：纯内容视图 + 夹具时长，动作 no-op。
            let size = NSSize(width: max(380, width ?? 440), height: max(300, height ?? 430))
            let hostView = NSHostingView(
                rootView: AnyView(FrameSequenceSheetContent(
                    duration: 6.0, state: .idle, defaultPrefix: "demo",
                    initialDirectory: "/tmp/frames",
                    onExport: { _, _, _ in }, onCancelRunning: {},
                    onReveal: { _ in }, onDone: {}))
                    .appAccent(AppAccent.current)
                    .background(Color(nsColor: .windowBackgroundColor))
                    .frame(width: size.width, height: size.height)
            )
            hostView.frame = NSRect(origin: .zero, size: size)
            hostView.appearance = NSApp.windows.first { $0.isVisible && $0.frame.width > 800 }?.effectiveAppearance
                ?? NSApp.effectiveAppearance
            hostView.layoutSubtreeIfNeeded()
            for _ in 0..<6 {
                try? await Task.sleep(for: .milliseconds(70))
                hostView.needsLayout = true
                hostView.layoutSubtreeIfNeeded()
            }
            guard let rep = hostView.bitmapImageRepForCachingDisplay(in: hostView.bounds) else {
                return ["error": "bitmap alloc failed"]
            }
            hostView.cacheDisplay(in: hostView.bounds, to: rep)
            guard let png = rep.representation(using: .png, properties: [:]) else {
                return ["error": "encode failed"]
            }
            let path = StorageRoot.directory.appendingPathComponent("videoframes-panel.png").path
            try png.write(to: URL(fileURLWithPath: path))
            return ["path": path, "width": rep.pixelsWide, "height": rep.pixelsHigh]
        }
        if name == "imageframes" {
            // 帧序列编辑器（v0.9.26 ⑥-1）：夹具三帧 + 逐帧延时，动作 no-op。
            func makeFrame(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGImage? {
                guard let ctx = CGContext(data: nil, width: 64, height: 64,
                                          bitsPerComponent: 8, bytesPerRow: 0,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
                    return nil
                }
                ctx.setFillColor(CGColor(red: r, green: g, blue: b, alpha: 1))
                ctx.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
                return ctx.makeImage()
            }
            let frames: [CGImage] = [makeFrame(0.9, 0.2, 0.2),
                                     makeFrame(0.2, 0.8, 0.3),
                                     makeFrame(0.2, 0.4, 0.95)].compactMap { $0 }
            guard let firstFrame = frames.first else { return ["error": "fixture image failed"] }
            let document = ImageEditorDocument(image: firstFrame, name: "Fixture")
            if frames.count >= 3 {
                document.importAnimatedFrames(frames, frameDuration: 0.1,
                                              frameDelays: [0.05, 0.2, 0.05])
            }
            let size = NSSize(width: max(480, width ?? 620), height: max(360, height ?? 500))
            let hostView = NSHostingView(
                rootView: AnyView(ImageFrameSequenceSheet(document: document, onClose: {}))
                    .appAccent(AppAccent.current)
                    .background(Color(nsColor: .windowBackgroundColor))
                    .frame(width: size.width, height: size.height)
            )
            hostView.frame = NSRect(origin: .zero, size: size)
            hostView.appearance = NSApp.windows.first { $0.isVisible && $0.frame.width > 800 }?.effectiveAppearance
                ?? NSApp.effectiveAppearance
            hostView.layoutSubtreeIfNeeded()
            for _ in 0..<6 {
                try? await Task.sleep(for: .milliseconds(70))
                hostView.needsLayout = true
                hostView.layoutSubtreeIfNeeded()
            }
            guard let rep = hostView.bitmapImageRepForCachingDisplay(in: hostView.bounds) else {
                return ["error": "bitmap alloc failed"]
            }
            hostView.cacheDisplay(in: hostView.bounds, to: rep)
            guard let png = rep.representation(using: .png, properties: [:]) else {
                return ["error": "encode failed"]
            }
            let path = StorageRoot.directory.appendingPathComponent("imageframes-panel.png").path
            try png.write(to: URL(fileURLWithPath: path))
            return ["path": path, "frames": frames.count,
                    "width": rep.pixelsWide, "height": rep.pixelsHigh]
        }
        if name == "notificationhistory" {
            let now = Date()
            let preview = [
                NotificationHistoryCore.Record(
                    title: "Download complete", body: "report.pdf saved to Downloads",
                    tier: "routine", outcome: "delivered",
                    createdAt: now.addingTimeInterval(-120), source: "downloads"),
                NotificationHistoryCore.Record(
                    title: "Scheduled task failed — Nightly backup",
                    body: "Open Desire for details.", tier: "urgent", outcome: "held",
                    createdAt: now.addingTimeInterval(-600), source: "scheduler"),
                NotificationHistoryCore.Record(
                    title: "Notification Digest",
                    body: "• Page watch: 2 changes\n• Download complete: 1 item",
                    tier: "routine", outcome: "digest",
                    createdAt: now.addingTimeInterval(-1800), source: "digest"),
            ]
            let size = NSSize(width: max(420, width ?? 520), height: max(320, height ?? 460))
            let hostView = NSHostingView(
                rootView: AnyView(NotificationHistorySheet(previewRecords: preview))
                    .appAccent(AppAccent.current)
                    .background(Color(nsColor: .windowBackgroundColor))
                    .frame(width: size.width, height: size.height)
            )
            hostView.frame = NSRect(origin: .zero, size: size)
            hostView.appearance = NSApp.windows.first { $0.isVisible && $0.frame.width > 800 }?.effectiveAppearance
                ?? NSApp.effectiveAppearance
            hostView.layoutSubtreeIfNeeded()
            for _ in 0..<6 {
                try? await Task.sleep(for: .milliseconds(70))
                hostView.needsLayout = true
                hostView.layoutSubtreeIfNeeded()
            }
            guard let rep = hostView.bitmapImageRepForCachingDisplay(in: hostView.bounds) else {
                return ["error": "bitmap alloc failed"]
            }
            hostView.cacheDisplay(in: hostView.bounds, to: rep)
            guard let png = rep.representation(using: .png, properties: [:]) else {
                return ["error": "encode failed"]
            }
            let path = StorageRoot.directory.appendingPathComponent("notificationhistory-panel.png").path
            try png.write(to: URL(fileURLWithPath: path))
            return ["path": path, "records": preview.count,
                    "width": rep.pixelsWide, "height": rep.pixelsHigh]
        }
        if name == "agentarchive" {
            // 归档回合面板（v0.9.27 ②-1）：夹具数据在 init 里备好，不读真实磁盘。
            let fixture = [
                AgentMessage(role: .user,
                             content: "Summarize the release notes and list any breaking changes."),
                AgentMessage(role: .assistant, content: nil,
                             toolCalls: [AgentToolCall(
                                id: "call_archive_1", type: "function",
                                function: AgentToolFunction(
                                    name: "readFile",
                                    arguments: #"{"path":"/tmp/release-notes.md"}"#))],
                             reasoning: "Let me read the release notes file first to check every section."),
                AgentMessage(role: .tool,
                             content: "## Release Notes\n- Cross-tab workflows\n- Archive browser\n- Webhook HMAC signatures\n" + String(repeating: "Details and migration notes. ", count: 12),
                             toolCallId: "call_archive_1", toolName: "readFile"),
                AgentMessage(role: .assistant,
                             content: "### Summary\nThe release adds cross-tab workflows with page variables, an archived-turns browser, and HMAC verification for webhooks. No breaking changes were found."),
            ]
            let size = NSSize(width: max(520, width ?? 620), height: max(420, height ?? 560))
            let hostView = NSHostingView(
                rootView: AnyView(AgentArchiveSheet(
                    conversationTitle: "Release notes review",
                    initialMessages: fixture))
                    .appAccent(AppAccent.current)
                    .background(Color(nsColor: .windowBackgroundColor))
                    .frame(width: size.width, height: size.height)
            )
            hostView.frame = NSRect(origin: .zero, size: size)
            hostView.appearance = NSApp.windows.first { $0.isVisible && $0.frame.width > 800 }?.effectiveAppearance
                ?? NSApp.effectiveAppearance
            hostView.layoutSubtreeIfNeeded()
            for _ in 0..<6 {
                try? await Task.sleep(for: .milliseconds(70))
                hostView.needsLayout = true
                hostView.layoutSubtreeIfNeeded()
            }
            guard let rep = hostView.bitmapImageRepForCachingDisplay(in: hostView.bounds) else {
                return ["error": "bitmap alloc failed"]
            }
            hostView.cacheDisplay(in: hostView.bounds, to: rep)
            guard let png = rep.representation(using: .png, properties: [:]) else {
                return ["error": "encode failed"]
            }
            let path = StorageRoot.directory.appendingPathComponent("agentarchive-panel.png").path
            try png.write(to: URL(fileURLWithPath: path))
            return ["path": path, "messages": fixture.count,
                    "width": rep.pixelsWide, "height": rep.pixelsHigh]
        }
        if name == "workflowedit" {
            // 工作流步骤编辑器（v0.9.21 ③-1）：夹具工作流一步一类型，数据在 init 里备好
            // （离屏宿主的 .task 不触发），动作全部 no-op——只看布局。
            let fixture = Workflow(
                name: "Sample flow", host: "example.com",
                startURL: "https://example.com/",
                steps: [
                    Workflow.Step(kind: .navigate, url: "https://example.com/login",
                                  note: "Open the login page", retryCount: 1, timeoutSeconds: 20),
                    Workflow.Step(kind: .ifCondition, selectors: ["#login"],
                                  note: "If the sign-in form is shown",
                                  assertion: Workflow.Assertion(type: .selectorExists)),
                    Workflow.Step(kind: .click, selectors: ["text:Sign in", "#login"],
                                  note: "Click sign in"),
                    Workflow.Step(kind: .input, selectors: ["#email"],
                                  value: "alice@example.com", note: "Type the email"),
                    Workflow.Step(kind: .elseBranch, note: "Otherwise"),
                    Workflow.Step(kind: .waitFor, selectors: ["#dashboard"],
                                  note: "Wait for the dashboard",
                                  retryCount: 2, timeoutSeconds: 10),
                    Workflow.Step(kind: .endIf, note: "End if"),
                    Workflow.Step(kind: .repeatBlock, note: "Repeat loading more",
                                  repeatCount: 3),
                    Workflow.Step(kind: .click, selectors: ["#more"], note: "Click load more"),
                    Workflow.Step(kind: .endRepeat, note: "End repeat"),
                    Workflow.Step(kind: .openTab, url: "https://example.com/orders/{{order}}",
                                  note: "Open the order tab", variableName: "orderTab"),
                    Workflow.Step(kind: .extract, selectors: ["#order-id"],
                                  note: "Extract the order id",
                                  variableName: "order", extractMode: "text"),
                    Workflow.Step(kind: .switchTab, value: "main", note: "Back to the form"),
                    Workflow.Step(kind: .closeTab, note: "Close the order tab"),
                    Workflow.Step(kind: .key, value: "Enter", note: "Submit"),
                ],
                inputs: [
                    Workflow.Input(name: "order", description: "Order id",
                                   defaultValue: "A-1", required: true),
                    Workflow.Input(name: "token", required: true, sensitive: true),
                ])
            let size = NSSize(width: max(420, width ?? 560), height: max(420, height ?? 640))
            let hostView = NSHostingView(
                rootView: AnyView(WorkflowStepEditorSheet(workflow: fixture, onClose: { _ in }))
                    .appAccent(AppAccent.current)
                    .background(Color(nsColor: .windowBackgroundColor))
                    .frame(width: size.width, height: size.height)
            )
            hostView.frame = NSRect(origin: .zero, size: size)
            hostView.appearance = NSApp.windows.first { $0.isVisible && $0.frame.width > 800 }?.effectiveAppearance
                ?? NSApp.effectiveAppearance
            hostView.layoutSubtreeIfNeeded()
            for _ in 0..<6 {
                try? await Task.sleep(for: .milliseconds(70))
                hostView.needsLayout = true
                hostView.layoutSubtreeIfNeeded()
            }
            guard let rep = hostView.bitmapImageRepForCachingDisplay(in: hostView.bounds) else {
                return ["error": "bitmap alloc failed"]
            }
            hostView.cacheDisplay(in: hostView.bounds, to: rep)
            guard let png = rep.representation(using: .png, properties: [:]) else {
                return ["error": "encode failed"]
            }
            let path = StorageRoot.directory.appendingPathComponent("workflowedit-panel.png").path
            try png.write(to: URL(fileURLWithPath: path))
            return ["path": path, "steps": fixture.steps.count,
                    "width": rep.pixelsWide, "height": rep.pixelsHigh]
        }
        if name == "workflowwebhook" {
            // 工作流 Webhook 管理 sheet（v0.9.29 ③-1）：夹具启用态 + 注入展示 URL。
            let fixture = Workflow(
                name: "Export report", host: "example.com",
                startURL: "https://example.com/",
                steps: [
                    Workflow.Step(kind: .navigate, url: "https://example.com/report"),
                    Workflow.Step(kind: .input, selectors: ["#order"], value: "{{order}}"),
                    Workflow.Step(kind: .assert, selectors: ["#order"],
                                  assertion: Workflow.Assertion(type: .valueEquals,
                                                                expected: "{{order}}")),
                ],
                inputs: [
                    Workflow.Input(name: "order", description: "Order id", required: true),
                    Workflow.Input(name: "query", description: "Search query"),
                ],
                webhook: Workflow.Webhook(
                    token: "0123456789abcdef0123456789abcdef", enabled: true))
            let url = "http://127.0.0.1:8797/workflow-hook/" + (fixture.webhook?.token ?? "")
            let previewAuth = WorkflowWebhookSigningCore.StatusSnapshot(
                signingEnabled: true, authMode: "signature", requireTimestamp: true,
                secretState: "current", secretHint: "a72f",
                previousSecretHint: "91bc",
                previousSecretExpiresAt: Date().addingTimeInterval(24 * 3600),
                previousActive: true)
            let previewFailure = WorkflowAuthFailureSummary(
                reason: "stale-timestamp", at: Date())
            let size = NSSize(width: max(420, width ?? 580), height: max(300, height ?? 720))
            let hostView = NSHostingView(
                rootView: AnyView(WorkflowWebhookSheet(
                    workflow: fixture, previewURL: url, previewAuthStatus: previewAuth,
                    previewLastAuthFailure: previewFailure))
                    .appAccent(AppAccent.current)
                    .background(Color(nsColor: .windowBackgroundColor))
                    .frame(width: size.width, height: size.height)
            )
            hostView.frame = NSRect(origin: .zero, size: size)
            hostView.appearance = NSApp.windows.first { $0.isVisible && $0.frame.width > 800 }?.effectiveAppearance
                ?? NSApp.effectiveAppearance
            hostView.layoutSubtreeIfNeeded()
            for _ in 0..<6 {
                try? await Task.sleep(for: .milliseconds(70))
                hostView.needsLayout = true
                hostView.layoutSubtreeIfNeeded()
            }
            guard let rep = hostView.bitmapImageRepForCachingDisplay(in: hostView.bounds) else {
                return ["error": "bitmap alloc failed"]
            }
            hostView.cacheDisplay(in: hostView.bounds, to: rep)
            guard let png = rep.representation(using: .png, properties: [:]) else {
                return ["error": "encode failed"]
            }
            let path = StorageRoot.directory.appendingPathComponent("workflowwebhook-panel.png").path
            try png.write(to: URL(fileURLWithPath: path))
            return ["path": path, "enabled": true, "signed": true, "inputs": 2,
                    "width": rep.pixelsWide, "height": rep.pixelsHigh]
        }
        if name == "filterlists" {
            // 过滤列表节（v0.9.29 ①-1）：内置 + URL 自定义 + Local 自定义夹具。
            let now = Date()
            let lists: [FilterListStore.ListState] = [
                FilterListStore.ListState(
                    id: "easylist-china", name: "EasyList China",
                    subtitle: "中文广告过滤（国内网站）",
                    sourceURL: URL(string: "https://easylist-downloads.adblockplus.org/easylistchina.txt")!,
                    isEnabled: true, lastUpdated: now, ruleCount: 12_345),
                FilterListStore.ListState(
                    id: "custom-0123456789abcdef0123456789abcdef",
                    name: "Company Rules", subtitle: "rules.example.com",
                    sourceURL: URL(string: "https://rules.example.com/rules.txt")!,
                    isEnabled: true, lastUpdated: now, ruleCount: 2, customKind: .url),
                FilterListStore.ListState(
                    id: "custom-fedcba9876543210fedcba9876543210",
                    name: "Local Rules", subtitle: "Local file · local-rules.txt",
                    sourceURL: URL(fileURLWithPath: "/tmp/local-rules.txt"),
                    isEnabled: false, customKind: .local),
            ]
            let size = NSSize(width: max(400, width ?? 560), height: max(300, height ?? 400))
            let hostView = NSHostingView(
                rootView: AnyView(FilterListsSection(previewLists: lists))
                    .appAccent(AppAccent.current)
                    .background(Color(nsColor: .windowBackgroundColor))
                    .frame(width: size.width, height: size.height)
            )
            hostView.frame = NSRect(origin: .zero, size: size)
            hostView.appearance = NSApp.windows.first { $0.isVisible && $0.frame.width > 800 }?.effectiveAppearance
                ?? NSApp.effectiveAppearance
            hostView.layoutSubtreeIfNeeded()
            for _ in 0..<6 {
                try? await Task.sleep(for: .milliseconds(70))
                hostView.needsLayout = true
                hostView.layoutSubtreeIfNeeded()
            }
            guard let rep = hostView.bitmapImageRepForCachingDisplay(in: hostView.bounds) else {
                return ["error": "bitmap alloc failed"]
            }
            hostView.cacheDisplay(in: hostView.bounds, to: rep)
            guard let png = rep.representation(using: .png, properties: [:]) else {
                return ["error": "encode failed"]
            }
            let path = StorageRoot.directory.appendingPathComponent("filterlists-panel.png").path
            try png.write(to: URL(fileURLWithPath: path))
            return ["path": path, "lists": lists.count, "custom": 2,
                    "width": rep.pixelsWide, "height": rep.pixelsHigh]
        }
        if name == "filtermanifest" {
            // 过滤订阅清单导入预览（v0.9.30 ①-1）：新增/已有/文件内重复/无效四类统计夹具。
            let now = Date()
            let entries: [FilterListManifestCore.PlanEntry] = [
                .init(entryID: "0", index: 0, name: "Company Rules",
                      url: "https://rules.example.com/rules.txt",
                      resolvedName: "Company Rules",
                      resolvedURL: "https://rules.example.com/rules.txt",
                      normalizedURL: "https://rules.example.com/rules.txt",
                      sourceEnabled: true, classification: .new, code: nil, existingName: nil),
                .init(entryID: "1", index: 1, name: "Team Rules",
                      url: "https://rules.example.com/team.txt",
                      resolvedName: "Team Rules",
                      resolvedURL: "https://rules.example.com/team.txt",
                      normalizedURL: "https://rules.example.com/team.txt",
                      sourceEnabled: false, classification: .new, code: nil, existingName: nil),
                .init(entryID: "2", index: 2, name: "EasyList China",
                      url: "https://easylist-downloads.adblockplus.org/easylistchina.txt",
                      resolvedName: "EasyList China",
                      resolvedURL: "https://easylist-downloads.adblockplus.org/easylistchina.txt",
                      normalizedURL: "https://easylist-downloads.adblockplus.org/easylistchina.txt",
                      sourceEnabled: true, classification: .duplicateExisting,
                      code: "duplicate-existing", existingName: "EasyList China"),
                .init(entryID: "3", index: 3, name: "Company Rules Copy",
                      url: "https://rules.example.com/rules.txt",
                      resolvedName: "Company Rules Copy",
                      resolvedURL: "https://rules.example.com/rules.txt",
                      normalizedURL: "https://rules.example.com/rules.txt",
                      sourceEnabled: true, classification: .duplicateInFile,
                      code: "duplicate-in-file", existingName: nil),
                .init(entryID: "4", index: 4, name: "Broken",
                      url: "ftp://rules.example.com/bad.txt",
                      resolvedName: "Broken", resolvedURL: nil, normalizedURL: nil,
                      sourceEnabled: false, classification: .invalid,
                      code: "invalid-url", existingName: nil),
            ]
            let preview = FilterListManifestCore.ManifestPreview(
                planID: "manifest-preview", digest: "preview", baseRevision: 0,
                createdAt: now, expiresAt: now.addingTimeInterval(600),
                entries: entries, omittedLocalCount: 1)
            let size = NSSize(width: max(420, width ?? 680), height: max(320, height ?? 580))
            let hostView = NSHostingView(
                rootView: AnyView(FilterManifestImportSheet(preview: preview) { _, _ in
                    FilterListManifestCore.ManifestApplyOutcome(
                        ok: true, applied: 0, enabled: 0, newIDs: [], enabledIDs: [],
                        code: nil, error: nil)
                })
                    .appAccent(AppAccent.current)
                    .background(Color(nsColor: .windowBackgroundColor))
                    .frame(width: size.width, height: size.height)
            )
            hostView.frame = NSRect(origin: .zero, size: size)
            hostView.appearance = NSApp.windows.first { $0.isVisible && $0.frame.width > 800 }?.effectiveAppearance
                ?? NSApp.effectiveAppearance
            hostView.layoutSubtreeIfNeeded()
            for _ in 0..<6 {
                try? await Task.sleep(for: .milliseconds(70))
                hostView.needsLayout = true
                hostView.layoutSubtreeIfNeeded()
            }
            guard let rep = hostView.bitmapImageRepForCachingDisplay(in: hostView.bounds) else {
                return ["error": "bitmap alloc failed"]
            }
            hostView.cacheDisplay(in: hostView.bounds, to: rep)
            guard let png = rep.representation(using: .png, properties: [:]) else {
                return ["error": "encode failed"]
            }
            let path = StorageRoot.directory.appendingPathComponent("filtermanifest-panel.png").path
            try png.write(to: URL(fileURLWithPath: path))
            return ["path": path, "new": preview.newCount,
                    "duplicateExisting": preview.duplicateExistingCount,
                    "duplicateInFile": preview.duplicateInFileCount,
                    "invalid": preview.invalidCount,
                    "omittedLocal": preview.omittedLocalCount,
                    "width": rep.pixelsWide, "height": rep.pixelsHigh]
        }
        if name == "agentpolicytransfer" {
            // 站点工具策略迁移预览（v0.9.30 ②-1）：新增/冲突（放宽与收紧）/未知工具/非法 host 夹具。
            let now = Date()
            let entries: [ApprovalPolicyTransferCore.PlanEntry] = [
                .init(entryID: "0", index: 0, toolName: "executeJS", host: "bank.example",
                      classification: .new, selectable: true, defaultSelected: true,
                      currentDecision: nil, incomingDecision: .deny, resultDecision: .deny,
                      relaxesAllow: false, code: nil),
                .init(entryID: "1", index: 1, toolName: "click", host: "docs.example",
                      classification: .new, selectable: true, defaultSelected: false,
                      currentDecision: nil, incomingDecision: .allow, resultDecision: .allow,
                      relaxesAllow: true, code: nil),
                .init(entryID: "2", index: 2, toolName: "executeJS", host: "shop.example",
                      classification: .conflict, selectable: true, defaultSelected: false,
                      currentDecision: .allow, incomingDecision: .deny, resultDecision: .deny,
                      relaxesAllow: false, code: nil),
                .init(entryID: "3", index: 3, toolName: "click", host: "mail.example",
                      classification: .conflict, selectable: true, defaultSelected: false,
                      currentDecision: .deny, incomingDecision: .allow, resultDecision: .allow,
                      relaxesAllow: true, code: nil),
                .init(entryID: "4", index: 4, toolName: "madeUpTool", host: "x.example",
                      classification: .unknownTool, selectable: false, defaultSelected: false,
                      currentDecision: nil, incomingDecision: nil, resultDecision: nil,
                      relaxesAllow: false, code: "unknown-tool"),
                .init(entryID: "5", index: 5, toolName: "click",
                      host: "https://bad.example/path",
                      classification: .invalidHost, selectable: false, defaultSelected: false,
                      currentDecision: nil, incomingDecision: nil, resultDecision: nil,
                      relaxesAllow: false, code: "invalid-host"),
            ]
            let preview = ApprovalPolicyTransferCore.Preview(
                planID: "policy-preview", digest: "preview", baseRevision: 0,
                createdAt: now, expiresAt: now.addingTimeInterval(600),
                kind: .transfer, entries: entries)
            let size = NSSize(width: max(420, width ?? 720), height: max(320, height ?? 600))
            let hostView = NSHostingView(
                rootView: AnyView(ApprovalPolicyTransferPreviewSheet(preview: preview) { _, _ in
                    ApprovalPolicyTransferCore.ApplyOutcome(
                        ok: true, applied: 0, changes: [], code: nil, error: nil)
                })
                    .appAccent(AppAccent.current)
                    .background(Color(nsColor: .windowBackgroundColor))
                    .frame(width: size.width, height: size.height)
            )
            hostView.frame = NSRect(origin: .zero, size: size)
            hostView.appearance = NSApp.windows.first { $0.isVisible && $0.frame.width > 800 }?.effectiveAppearance
                ?? NSApp.effectiveAppearance
            hostView.layoutSubtreeIfNeeded()
            for _ in 0..<6 {
                try? await Task.sleep(for: .milliseconds(70))
                hostView.needsLayout = true
                hostView.layoutSubtreeIfNeeded()
            }
            guard let rep = hostView.bitmapImageRepForCachingDisplay(in: hostView.bounds) else {
                return ["error": "bitmap alloc failed"]
            }
            hostView.cacheDisplay(in: hostView.bounds, to: rep)
            guard let png = rep.representation(using: .png, properties: [:]) else {
                return ["error": "encode failed"]
            }
            let path = StorageRoot.directory.appendingPathComponent("agentpolicytransfer-panel.png").path
            try png.write(to: URL(fileURLWithPath: path))
            return ["path": path, "new": preview.newCount, "conflict": preview.conflictCount,
                    "unknownTool": preview.unknownToolCount, "invalidHost": preview.invalidHostCount,
                    "relaxes": entries.filter(\.relaxesAllow).count,
                    "width": rep.pixelsWide, "height": rep.pixelsHigh]
        }
        if name == "videomixsnapshots" {
            // 混音方案面板（v0.9.30 ⑤-1）：两方案 + 一未知版本 opaque 项夹具。
            let voiceID = UUID()
            let musicID = UUID()
            let removedID = UUID()
            let tracks: [TimelineCore.Track] = [
                TimelineCore.Track(kind: .text, name: "文字"),
                TimelineCore.Track(kind: .audio, name: "对白", muted: false,
                                   solo: nil, gainDB: -3),
                TimelineCore.Track(kind: .audio, name: "音乐", muted: false,
                                   solo: nil, gainDB: 0),
            ]
            let first = VideoMixSnapshot(
                name: "Dialogue Focus",
                createdAt: Date().addingTimeInterval(-3600),
                tracks: [
                    VideoMixTrackState(trackID: voiceID, muted: false, solo: true, gainDB: 0),
                    VideoMixTrackState(trackID: musicID, muted: true, solo: false, gainDB: -6),
                ])
            let second = VideoMixSnapshot(
                name: "Music Focus",
                createdAt: Date().addingTimeInterval(-120),
                tracks: [
                    VideoMixTrackState(trackID: voiceID, muted: true, solo: false, gainDB: -12),
                    VideoMixTrackState(trackID: musicID, muted: false, solo: true, gainDB: 0),
                    VideoMixTrackState(trackID: removedID, muted: false, solo: false, gainDB: 0),
                ])
            let opaque = JSONValue.object([
                "schemaVersion": .number(2), "id": .string("future"),
            ])
            let collection = VideoMixSnapshotCollection(entries: [
                .snapshot(first), .opaque(opaque), .snapshot(second),
            ])
            let project = TimelineCore.Project(tracks: tracks, mixSnapshots: collection)
            let store = VideoEditorStore()
            store.project = project
            let size = NSSize(width: max(420, width ?? 640), height: max(320, height ?? 560))
            let hostView = NSHostingView(
                rootView: AnyView(VideoMixSnapshotsSheet(
                    store: store,
                    previewSnapshots: [first, second],
                    previewIgnoredCount: 1,
                    previewProject: project))
                    .appAccent(AppAccent.current)
                    .background(Color(nsColor: .windowBackgroundColor))
                    .frame(width: size.width, height: size.height)
            )
            hostView.frame = NSRect(origin: .zero, size: size)
            hostView.appearance = NSApp.windows.first { $0.isVisible && $0.frame.width > 800 }?.effectiveAppearance
                ?? NSApp.effectiveAppearance
            hostView.layoutSubtreeIfNeeded()
            for _ in 0..<6 {
                try? await Task.sleep(for: .milliseconds(70))
                hostView.needsLayout = true
                hostView.layoutSubtreeIfNeeded()
            }
            guard let rep = hostView.bitmapImageRepForCachingDisplay(in: hostView.bounds) else {
                return ["error": "bitmap alloc failed"]
            }
            hostView.cacheDisplay(in: hostView.bounds, to: rep)
            guard let png = rep.representation(using: .png, properties: [:]) else {
                return ["error": "encode failed"]
            }
            let path = StorageRoot.directory.appendingPathComponent("videomixsnapshots-panel.png").path
            try png.write(to: URL(fileURLWithPath: path))
            return ["path": path, "snapshots": 2, "ignoredCount": 1,
                    "width": rep.pixelsWide, "height": rep.pixelsHigh]
        }
        if name == "imagetrim" {
            // 透明边裁切预览面板（v0.9.30 ⑥-1）：注入 changed 预览夹具。
            let space = CGColorSpace(name: CGColorSpace.sRGB)!
            let ctx = CGContext(data: nil, width: 120, height: 90, bitsPerComponent: 8,
                                bytesPerRow: 0, space: space,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            let image = ctx?.makeImage() ?? ImageEditorRaster.transparent(
                size: CGSize(width: 120, height: 90))!
            let document = ImageEditorDocument(image: image, name: "Trim preview")
            let crop = ImageAlphaBoundsCore.PixelRect(x: 10, y: 8, width: 100, height: 74)
            let result = ImageAlphaBoundsCore.Result(
                status: .changed, canvasWidth: 120, canvasHeight: 90,
                scanRect: ImageAlphaBoundsCore.PixelRect(x: 0, y: 0, width: 120, height: 90),
                contentRect: crop, suggestedCrop: crop, currentCrop: nil,
                outputWidth: 100, outputHeight: 74, threshold: 0, padding: 0)
            let store = ImageAlphaTrimStore(document: document, injectedPreview: result,
                                            injectedRevision: document.revision)
            let size = NSSize(width: max(420, width ?? 580), height: max(320, height ?? 500))
            let hostView = NSHostingView(
                rootView: AnyView(ImageAlphaTrimSheet(store: store))
                    .appAccent(AppAccent.current)
                    .background(Color(nsColor: .windowBackgroundColor))
                    .frame(width: size.width, height: size.height)
            )
            hostView.frame = NSRect(origin: .zero, size: size)
            hostView.appearance = NSApp.windows.first { $0.isVisible && $0.frame.width > 800 }?.effectiveAppearance
                ?? NSApp.effectiveAppearance
            hostView.layoutSubtreeIfNeeded()
            for _ in 0..<6 {
                try? await Task.sleep(for: .milliseconds(70))
                hostView.needsLayout = true
                hostView.layoutSubtreeIfNeeded()
            }
            guard let rep = hostView.bitmapImageRepForCachingDisplay(in: hostView.bounds) else {
                return ["error": "bitmap alloc failed"]
            }
            hostView.cacheDisplay(in: hostView.bounds, to: rep)
            guard let png = rep.representation(using: .png, properties: [:]) else {
                return ["error": "encode failed"]
            }
            let path = StorageRoot.directory.appendingPathComponent("imagetrim-panel.png").path
            try png.write(to: URL(fileURLWithPath: path))
            return ["path": path, "status": "changed", "outputWidth": 100,
                    "outputHeight": 74, "width": rep.pixelsWide, "height": rep.pixelsHigh]
        }
        if name == "downloadhistory" {
            // 下载记录小节（v0.8.79）：数据从 store 派生（body 里算），离屏可拍。
            let size = NSSize(width: max(420, width ?? 720), height: max(240, height ?? 600))
            let host = NSHostingView(
                rootView: AnyView(SettingsContainer { DownloadHistorySection() })
                    .appAccent(AppAccent.current)
                    .background(Color(nsColor: .windowBackgroundColor))
                    .frame(width: size.width, height: size.height)
            )
            host.frame = NSRect(origin: .zero, size: size)
            host.appearance = NSApp.windows.first { $0.isVisible && $0.frame.width > 800 }?.effectiveAppearance
                ?? NSApp.effectiveAppearance
            host.layoutSubtreeIfNeeded()
            for _ in 0..<6 {
                try? await Task.sleep(for: .milliseconds(70))
                host.needsLayout = true
                host.layoutSubtreeIfNeeded()
            }
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
                return ["error": "bitmap alloc failed"]
            }
            host.cacheDisplay(in: host.bounds, to: rep)
            guard let png = rep.representation(using: .png, properties: [:]) else {
                return ["error": "encode failed"]
            }
            let path = StorageRoot.directory.appendingPathComponent("download-history-panel.png").path
            try png.write(to: URL(fileURLWithPath: path))
            let history = DownloadHistory.derive(from: BatchMediaExportStore.shared.batches)
            return ["path": path, "sites": history.sites.count, "batches": history.batches.count,
                    "finished": history.finished, "failed": history.failed,
                    "width": rep.pixelsWide, "height": rep.pixelsHigh]
        }
        if name == "dppstudio" {
            // DPP Studio 的下载规则表单（v0.8.79 批 3）：sheet 壳子要窗口，
            // 快照渲染内容层——播种一份适配器（离屏不触发 onAppear）。
            let sample: DPPAdapter
            if let installed = DPPAdapterStore.shared.adapters.first(where: { $0.download != nil })
                ?? DPPAdapterStore.shared.adapters.first {
                sample = installed
            } else {
                var rules = DPPDownloadRules()
                rules.detail = "regex:var hlsUrl\\s*=\\s*'([^']+)'"
                rules.perPage = "many"
                rules.engine = "parallel"
                rules.connections = 8
                rules.tokenMinutes = 50
                rules.exclude = ["_preview\\.mp4$"]
                sample = DPPAdapter(name: "demo-site", hosts: ["example.com"],
                                    notes: "download rules demo", download: rules)
            }
            let size = NSSize(width: max(560, width ?? 660), height: max(560, height ?? 740))
            let host = NSHostingView(
                rootView: AnyView(DPPStudioSheet(previewAdapter: sample, initialHost: sample.hosts.first))
                    .appAccent(AppAccent.current)
                    .background(Color(nsColor: .windowBackgroundColor))
                    .frame(width: size.width, height: size.height)
            )
            host.frame = NSRect(origin: .zero, size: size)
            host.appearance = NSApp.windows.first { $0.isVisible && $0.frame.width > 800 }?.effectiveAppearance
                ?? NSApp.effectiveAppearance
            host.layoutSubtreeIfNeeded()
            for _ in 0..<6 {
                try? await Task.sleep(for: .milliseconds(70))
                host.needsLayout = true
                host.layoutSubtreeIfNeeded()
            }
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
                return ["error": "bitmap alloc failed"]
            }
            host.cacheDisplay(in: host.bounds, to: rep)
            guard let png = rep.representation(using: .png, properties: [:]) else {
                return ["error": "encode failed"]
            }
            let path = StorageRoot.directory.appendingPathComponent("dppstudio-panel.png").path
            try png.write(to: URL(fileURLWithPath: path))
            return ["path": path, "adapter": sample.name, "download": sample.download != nil,
                    "width": rep.pixelsWide, "height": rep.pixelsHigh]
        }
        if name == "syncchecklist" {
            // 接入引导 checklist（v0.7.23）：数据全在 syncStore 里、init 即载，
            // 离屏直拍（sheet 壳子要窗口，快照走不到——渲染的是内容层）。
            guard let app = AppState.live else { return ["error": "app state not ready"] }
            let size = NSSize(width: max(360, width ?? 560), height: max(320, height ?? 620))
            let rootView = AnyView(SettingsContainer { SyncOnboardingChecklist(store: app.syncStore) })
            let host = NSHostingView(
                rootView: rootView
                    .appAccent(AppAccent.current)
                    .background(Color(nsColor: .windowBackgroundColor))
                    .frame(width: size.width, height: size.height)
            )
            host.frame = NSRect(origin: .zero, size: size)
            host.appearance = NSApp.windows.first { $0.isVisible && $0.frame.width > 800 }?.effectiveAppearance
                ?? NSApp.effectiveAppearance
            host.layoutSubtreeIfNeeded()
            for _ in 0..<6 {
                try? await Task.sleep(for: .milliseconds(70))
                host.needsLayout = true
                host.layoutSubtreeIfNeeded()
            }
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
                return ["error": "bitmap alloc failed"]
            }
            host.cacheDisplay(in: host.bounds, to: rep)
            guard let png = rep.representation(using: .png, properties: [:]) else {
                return ["error": "encode failed"]
            }
            let path = AutomationOutput.path("desire_syncchecklist_panel.png")
            try png.write(to: URL(fileURLWithPath: path))
            return ["path": path, "width": rep.pixelsWide, "height": rep.pixelsHigh]
        }
        guard name == "downloads" else { return ["error": "unknown panel"] }
        // SwiftUI presents .popover content in an NSPopover-backed window.
        let popoverWindow = NSApp.windows.first { window in
            let kind = String(describing: type(of: window))
            if kind.contains("Popover") { return true }
            // Fallback: any small visible window (the main window is
            // screen-sized, chrome strips are tiny-height).
            return window.isVisible
                && window.frame.width > 200 && window.frame.width < 600
                && window.frame.height > 200
        }
        guard let window = popoverWindow, let view = window.contentView else {
            return ["error": "downloads popover not open"]
        }
        // NSHostingView is layer-backed and draws black via dataWithPDF;
        // cacheDisplay goes through the view's own drawing path.
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            return ["error": "bitmap alloc failed"]
        }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else {
            return ["error": "encode failed"]
        }
        let path = AutomationOutput.path("desire_panel.png")
        try png.write(to: URL(fileURLWithPath: path))
        return ["path": path, "width": rep.pixelsWide, "height": rep.pixelsHigh]
    }

    /// Agent"使用统计"页的快照：面板在主窗分栏里（不是 popover），所以同样当场建
    /// NSHostingView 渲染。`w`/`h` 由调用方给——窄面板是最容易挤坏的情况。
    static func agentStatsSnapshot(width: CGFloat, height: CGFloat) async throws -> [String: Any] {
        guard let app = AppState.live else { return ["error": "app state not ready"] }
        let size = NSSize(width: max(240, width), height: max(320, height))
        let host = NSHostingView(
            rootView: AgentStatsView(conversationStore: app.conversationStore,
                                     preference: app.aiPreference,
                                     onBack: {})
                .appAccent(AppAccent.current)
                // 面板在 app 里贴在窗口背景上；宿主默认透明，不铺底色会拍成
                // 浅底 + 浅字（看着像外观错乱）。
                .background(Color(nsColor: .windowBackgroundColor))
                .frame(width: size.width, height: size.height)
        )
        host.frame = NSRect(origin: .zero, size: size)
        // 新宿主默认浅色外观，和 app 里的深色不一致。
        host.appearance = NSApp.windows.first { $0.isVisible && $0.frame.width > 800 }?.effectiveAppearance
        // 先让出一小段时间：这一页的**热力图要量宽度再回写状态重排一次**（见
        // AgentStatsView.heatmap），不等这一拍就会拍到"量之前"的那一版。
        // 用 `Task.sleep` 而不是 `RunLoop.current.run`：后者在 async 上下文里会**阻塞
        // 协作线程池**（Release 构建会报 "unavailable from asynchronous contexts"，
        // 且 Swift 6 语言模式下是错误）；await 让出主 actor 时 runloop 照常转，效果一样。
        host.layoutSubtreeIfNeeded()
        try? await Task.sleep(for: .milliseconds(200))
        host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
            return ["error": "bitmap alloc failed"]
        }
        host.cacheDisplay(in: host.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else {
            return ["error": "encode failed"]
        }
        let path = AutomationOutput.path("desire_agentstats.png")
        try png.write(to: URL(fileURLWithPath: path))
        return ["path": path, "width": rep.pixelsWide, "height": rep.pixelsHigh]
    }

    /// 工作区面板快照（含「已归档会话」区块）。tabManager 用一次性实例——
    /// 这一页在快照里是纯展示（按钮不点）。
    static func workspacesSnapshot(width: CGFloat, height: CGFloat) async throws -> [String: Any] {
        guard let app = AppState.live else { return ["error": "app state not ready"] }
        let size = NSSize(width: max(360, width), height: max(320, height))
        let host = NSHostingView(
            rootView: WorkspacePanel(
                // headless：离屏快照是一次性展示实例，不能注册进窗口协调器——
                // 否则每次快照都留一个无 key 的幽灵 manager（回归排查 2026-11-12）。
                tabManager: TabManager(headless: true),
                settings: app.settings,
                contentBlocker: app.contentBlocker,
                videoAdBlocker: app.videoAdBlocker,
                profileDataStore: nil,
                onClose: {})
                .appAccent(AppAccent.current)
                .background(Color(nsColor: .windowBackgroundColor))
                .frame(width: size.width, height: size.height)
        )
        host.frame = NSRect(origin: .zero, size: size)
        host.appearance = NSApp.windows.first { $0.isVisible && $0.frame.width > 800 }?.effectiveAppearance
        host.layoutSubtreeIfNeeded()
        try? await Task.sleep(for: .milliseconds(250))
        host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
            return ["error": "bitmap alloc failed"]
        }
        host.cacheDisplay(in: host.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else {
            return ["error": "encode failed"]
        }
        let path = AutomationOutput.path("desire_workspaces.png")
        try png.write(to: URL(fileURLWithPath: path))
        return ["path": path, "width": rep.pixelsWide, "height": rep.pixelsHigh]
    }

    /// 值守周视图快照（v0.8.83 批 4）：离屏宿主直拍，宽/窄两档验收 7 天网格。
    static func agentTasksSnapshot(width: CGFloat, height: CGFloat) async throws -> [String: Any] {
        guard AppState.live != nil else { return ["error": "app state not ready"] }
        let size = NSSize(width: max(320, width), height: max(400, height))
        let host = NSHostingView(
            rootView: AgentTasksView(preference: AppState.live?.aiPreference, onBack: {})
                .appAccent(AppAccent.current)
                .background(Color(nsColor: .windowBackgroundColor))
                .frame(width: size.width, height: size.height)
        )
        host.frame = NSRect(origin: .zero, size: size)
        host.appearance = NSApp.windows.first { $0.isVisible && $0.frame.width > 800 }?.effectiveAppearance
            ?? NSApp.effectiveAppearance
        host.layoutSubtreeIfNeeded()
        try? await Task.sleep(for: .milliseconds(220))
        host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
            return ["error": "bitmap alloc failed"]
        }
        host.cacheDisplay(in: host.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else {
            return ["error": "encode failed"]
        }
        let path = StorageRoot.directory.appendingPathComponent("agenttasks-panel.png").path
        try png.write(to: URL(fileURLWithPath: path))
        return ["path": path, "width": rep.pixelsWide, "height": rep.pixelsHigh]
    }

    /// 收件箱页快照（与 agentstats 同款：当场建宿主渲染）。
    static func agentInboxSnapshot(width: CGFloat, height: CGFloat) async throws -> [String: Any] {
        guard let app = AppState.live else { return ["error": "app state not ready"] }
        let size = NSSize(width: max(240, width), height: max(320, height))
        let host = NSHostingView(
            rootView: AgentInboxView(conversationStore: app.conversationStore)
                .appAccent(AppAccent.current)
                .background(Color(nsColor: .windowBackgroundColor))
                .frame(width: size.width, height: size.height)
        )
        host.frame = NSRect(origin: .zero, size: size)
        host.appearance = NSApp.windows.first { $0.isVisible && $0.frame.width > 800 }?.effectiveAppearance
        host.layoutSubtreeIfNeeded()
        try? await Task.sleep(for: .milliseconds(200))
        host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
            return ["error": "bitmap alloc failed"]
        }
        host.cacheDisplay(in: host.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else {
            return ["error": "encode failed"]
        }
        let path = AutomationOutput.path("desire_inbox.png")
        try png.write(to: URL(fileURLWithPath: path))
        return ["path": path, "width": rep.pixelsWide, "height": rep.pixelsHigh]
    }

    /// 渲染调试面板某个页签的快照。面板在主窗的分栏里（不是 popover），所以
    /// 当场建一个 NSHostingView 渲染 `DevToolsPanel`；store 的 activePanel 需要
    /// 临时切换，渲染后立刻还原。
    static func devToolsSnapshot(tab: String?) async throws -> [String: Any] {
        guard let app = AppState.live else { return ["error": "app state not ready"] }
        let store = app.devToolsStore
        let original = store.activePanel
        defer { store.setActivePanel(original) }
        if let tab,
           let panel = DevToolsStore.DevPanel.allCases.first(where: { $0.rawValue.lowercased() == tab.lowercased() }) {
            store.setActivePanel(panel)
        }
        let size = NSSize(width: 420, height: 520)
        let host = NSHostingView(
            // 带上 tab：REPL 输入行与"选择元素"按钮需要目标标签页，不传的话
            // 快照会少掉这两块（和 app 里看到的不一致）。
            rootView: DevToolsPanel(store: store, tab: shared.resolveIndex(nil))
                .appAccent(AppAccent.current)
                // 面板在 app 里贴在窗口背景上；宿主视图默认透明，不铺底色
                // 拍出来就是白底 + 浅色文字的组合（看起来像外观错乱）。
                .background(Color(nsColor: .windowBackgroundColor))
                .frame(width: size.width, height: size.height)
        )
        host.frame = NSRect(origin: .zero, size: size)
        // 新宿主视图默认浅色外观，拍出来会和 app 里的深色不一致。
        host.appearance = NSApp.windows.first { $0.isVisible && $0.frame.width > 800 }?.effectiveAppearance
            ?? NSApp.effectiveAppearance
        host.layoutSubtreeIfNeeded()
        // 面板里有些内容是 `.task` 异步加载的（localStorage/扩展存储要等一次页面
        // JS 往返），host 建完立刻拍只会拍到空态。给它几个渲染节拍：睡一会儿 →
        // 重新布局 → 让 SwiftUI 提交新一帧，然后才截图（上限 ~700ms，别拖慢桥）。
        for _ in 0..<10 {
            try? await Task.sleep(for: .milliseconds(70))
            host.needsLayout = true
            host.layoutSubtreeIfNeeded()
        }
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
            return ["error": "bitmap alloc failed"]
        }
        host.cacheDisplay(in: host.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else {
            return ["error": "encode failed"]
        }
        let path = AutomationOutput.path("desire_devtools.png")
        try png.write(to: URL(fileURLWithPath: path))
        return ["path": path, "width": rep.pixelsWide, "height": rep.pixelsHigh, "panel": store.activePanel.rawValue]
    }

    /// Starts a store-owned download from a raw URL (MCP/bridge driven).
    static func startDownload(_ url: String) throws -> [String: Any] {
        guard let store = DownloadStore.live else { return ["error": "store not ready"] }
        guard !url.isEmpty, let sourceURL = URL(string: url), sourceURL.scheme != nil else {
            return ["error": "missing or invalid url"]
        }
        let filename = sourceURL.lastPathComponent.isEmpty ? "download" : sourceURL.lastPathComponent
        store.startURLSessionDownload(sourceURL: sourceURL, filename: filename)
        return ["ok": true, "file": filename]
    }

    static func pendingApproval(window: String? = nil) throws -> [String: Any] {
        guard let session = resolveSession(window) else {
            return ["error": "no live agent session"]
        }
        guard let approval = session.pendingApproval else {
            return ["pending": false]
        }
        return [
            "pending": true,
            "tool": approval.toolCall.function.name,
            "arguments": approval.argumentsSummary,
            "risk": approval.risk.displayName,
            "siteHost": approval.siteHost ?? "",
            "batchCandidateCount": approval.batchCandidateCount,
            "batchArgumentKeys": approval.batchArgumentKeys,
            "batchLimit": ApprovalBatchPattern.maxBatch,
            "explanation": Self.approvalExplanationJSON(approval.explanation),
        ]
    }

    /// beforeunload 表单保护的程序化决策入口：GET /beforeunload 查询挂起
    /// 状态，POST /beforeunload/resolve {"leave":true|false} 替用户点击。
    static func beforeUnloadState(index: Int?) throws -> [String: Any] {
        guard let tab = shared.resolveIndex(index) else { return ["error": "no such tab"] }
        guard let pending = tab.browser.pendingBeforeUnload else { return ["pending": false] }
        return ["pending": true, "message": pending.message]
    }

    /// 弹窗拦截的桥入口（v0.9.21 ①-1）：本页被拦的次数 + 当前 host 上生效的策略。
    static func popupBlockedState(index: Int?) throws -> [String: Any] {
        guard let tab = shared.resolveIndex(index) else { return ["error": "no such tab"] }
        let host = tab.browser.existingWebView?.url?.host ?? ""
        let setting = AppState.live?.settings.blockGesturelessPopups ?? false
        let rule = host.isEmpty ? nil
            : AppState.live?.privacy.permissionStore.decision(for: host, type: .popups)
        return [
            "blocked": tab.browser.popupBlocks,
            "host": host,
            "setting": setting,
            "siteRule": rule?.rawValue ?? "",
            "siteBlocked": PopupPolicyCore.siteBlocks(rule),
            "gesturelessAllowed": PopupPolicyCore.allowsGestureless(
                setting: setting, autoplayNever: tab.browser.createdAutoPlayPolicy == .never, rule: rule),
        ]
    }

    /// HTTP 认证提示的桥入口（v0.9.19 ①-2）：GET 查询、POST 回答/取消。
    static func authPending(index: Int?) throws -> [String: Any] {
        guard let tab = shared.resolveIndex(index) else { return ["error": "no such tab"] }
        guard let pending = tab.browser.pendingAuth else { return ["pending": false] }
        return ["pending": true, "host": pending.host, "realm": pending.realm]
    }

    static func authRespond(index: Int?, user: String?, password: String?,
                            cancel: Bool) throws -> [String: Any] {
        guard let tab = shared.resolveIndex(index) else { return ["error": "no such tab"] }
        guard let pending = tab.browser.pendingAuth else {
            return ["error": "no pending authentication"]
        }
        if cancel {
            tab.browser.cancelAuth()
            return ["ok": true, "cancelled": true, "host": pending.host]
        }
        guard let user, let password, !user.isEmpty else {
            return ["error": "user and password are required"]
        }
        let host = pending.host
        tab.browser.resolveAuth(user: user, password: password)
        return ["ok": true, "host": host]
    }

    static func resolveBeforeUnload(index: Int?, leave: Bool) throws -> [String: Any] {
        guard let tab = shared.resolveIndex(index) else { return ["error": "no such tab"] }
        guard let pending = tab.browser.pendingBeforeUnload else { return ["error": "no pending before-unload"] }
        pending.respond(leave: leave)
        return ["ok": true, "leave": leave]
    }

    /// Native find-in-page: returns whether the query matches and the
    /// total occurrence count (same count JS the FindBar uses).
    static func find(query: String, index: Int?, caseSensitive: Bool) async throws -> [String: Any] {
        guard let tab = shared.resolveIndex(index), !query.isEmpty else {
            return ["error": "no such tab or empty query"]
        }
        let config = WKFindConfiguration()
        config.wraps = false
        config.caseSensitive = caseSensitive
        let found: Bool = await withCheckedContinuation { continuation in
            tab.browser.webView.find(query, configuration: config) { result in
                continuation.resume(returning: result.matchFound)
            }
        }
        let count: Int = await withCheckedContinuation { continuation in
            tab.browser.webView.evaluateJavaScript(
                WebView.findCountJS(query: query, caseSensitive: caseSensitive)) { value, _ in
                continuation.resume(returning: (value as? Int) ?? 0)
            }
        }
        let snippet: String = await withCheckedContinuation { continuation in
            tab.browser.webView.evaluateJavaScript(
                WebView.findSnippetJS(query: query, caseSensitive: caseSensitive)) { value, _ in
                continuation.resume(returning: (value as? String) ?? "")
            }
        }
        return ["matchFound": found, "count": count, "snippet": snippet]
    }

    /// Reader-mode extraction state for the selected tab (populated after
    /// window._desireReader() runs in the page).
    /// Cookie 策略状态（v0.9.7 件 ①-1）：桥只读/诊断 + E2E 判据。
    /// WebKit 默认阻止第三方 Cookie，`policy` 只控制第一方/全部。
    static func cookiePolicyState() -> [String: Any] {
        let store = PrivacyModeStore.shared
        return [
            "ok": true,
            "policy": store.cookieAcceptPolicy.rawValue,
            "thirdPartyCookieBlocking": "webkit-default",
            "trackingProtection": ContentBlockerStore.live?.isTrackingEnabled ?? false,
        ]
    }

    static func readerState(index: Int?) throws -> [String: Any] {
        guard let tab = shared.resolveIndex(index) else { return ["error": "no such tab"] }
        let state = tab.browser
        let host = URL(string: state.readerBaseURLString)?.host
        let style = ReaderSettings.load(host: host).values
        var styleJSON = Self.readerTypographyJSON(style)
        if style.theme != "custom" {
            styleJSON.removeValue(forKey: "customColors")
        }
        return [
            "isReadingMode": state.isReadingMode,
            "loading": state.isReaderLoading,
            "title": state.readerTitle,
            "contentChars": state.readerContent.count,
            "translationTarget": AppPrefs.defaults.string(
                forKey: "reader.translation.target") ?? "",
            "style": styleJSON,
        ]
    }

    /// Console messages captured by console-intercept.js (all tabs funnel
    /// into the shared DevToolsStore).
    static func console(count: Int) throws -> [String: Any] {
        let store = AppState.live?.system.devToolsStore
        let rows = (store?.consoleMessages ?? []).suffix(count).map { m -> [String: Any] in
            ["level": m.level.rawValue, "message": m.message]
        }
        return ["messages": Array(rows)]
    }

    // MARK: - Web Apps (App Mode)

    static func webApps() throws -> [String: Any] {
        ["apps": WebAppStore.shared.apps.map(webAppDict)]
    }

    static func webAppManifest(url rawURL: String) async -> [String: Any] {
        let pageURL: URL
        if !rawURL.isEmpty {
            guard let parsed = URL(string: rawURL),
                  let scheme = parsed.scheme?.lowercased(),
                  scheme == "http" || scheme == "https" else {
                return ["found": false, "error": "url must be http(s)"]
            }
            pageURL = parsed
        } else if let tab = TabSessionCoordinator.shared.activeTabManager?.selectedTab,
                  let current = URL(string: tab.browser.webView.url?.absoluteString
                                     ?? tab.urlString) {
            pageURL = current
        } else {
            return ["found": false, "error": "url required (no active page)"]
        }
        let webView = TabSessionCoordinator.shared.activeTabManager?.tabs
            .first(where: { tab in
                tab.browser.hasLiveWebView
                    && tab.browser.webView.url?.absoluteString == pageURL.absoluteString
            })?.browser.webView
        guard let manifest = await WebAppManifestService.fetch(pageURL: pageURL,
                                                               webView: webView) else {
            return ["found": false, "url": pageURL.absoluteString]
        }
        var payload: [String: Any] = [
            "found": true,
            "url": pageURL.absoluteString,
            "name": manifest.name,
            "startURL": manifest.startURL.absoluteString,
            "scope": manifest.scope.absoluteString,
            "display": manifest.display,
            "warnings": manifest.warnings,
            "icons": manifest.icons.map { $0.url.absoluteString },
        ]
        if let value = manifest.shortName { payload["shortName"] = value }
        if let value = manifest.themeColor { payload["themeColor"] = value }
        if let value = manifest.backgroundColor { payload["backgroundColor"] = value }
        if let value = manifest.sourceURL { payload["sourceURL"] = value.absoluteString }
        if let icon = WebAppManifestCore.bestIcon(manifest.icons) {
            payload["icon"] = icon.absoluteString
        }
        return payload
    }

    static func installWebAppFromManifest(body: [String: Any]) async -> [String: Any] {
        let urlString = Self.string(body, "url") ?? ""
        let pageURL: URL
        if !urlString.isEmpty {
            guard let parsed = URL(string: urlString),
                  let scheme = parsed.scheme?.lowercased(),
                  scheme == "http" || scheme == "https" else {
                return ["error": "invalid url"]
            }
            pageURL = parsed
        } else if let tab = TabSessionCoordinator.shared.activeTabManager?.selectedTab,
                  let current = URL(string: tab.browser.webView.url?.absoluteString
                                     ?? tab.urlString) {
            pageURL = current
        } else {
            return ["error": "url required (no active page)"]
        }
        let webView = TabSessionCoordinator.shared.activeTabManager?.tabs
            .first(where: { tab in
                tab.browser.hasLiveWebView
                    && tab.browser.webView.url?.absoluteString == pageURL.absoluteString
            })?.browser.webView
        guard let manifest = await WebAppManifestService.fetch(pageURL: pageURL,
                                                               webView: webView) else {
            return ["error": "no web app manifest found",
                    "found": false, "url": pageURL.absoluteString]
        }
        guard let app = WebAppStore.shared.add(
            manifest: manifest, pageURL: pageURL,
            name: Self.string(body, "name"),
            shareSession: body["shareSession"] as? Bool ?? false) else {
            return ["error": "could not create web app"]
        }
        if body["addToLaunchpad"] as? Bool == true {
            Task { @MainActor in
                await WebAppStore.shared.installManifestIcon(for: app.id, manifest: manifest)
                await WebAppStore.shared.installLauncher(for: app.id)
            }
        }
        return ["ok": true, "app": webAppDict(app), "manifest": [
            "name": manifest.name,
            "startURL": manifest.startURL.absoluteString,
            "scope": manifest.scope.absoluteString,
            "display": manifest.display,
            "warnings": manifest.warnings,
        ]]
    }

    static func addWebApp(body: [String: Any]) throws -> [String: Any] {
        guard let raw = Self.string(body, "url"),
              let url = URL(string: raw),
              let app = WebAppStore.shared.add(
                url: url,
                name: Self.string(body, "name"),
                shareSession: body["shareSession"] as? Bool ?? false) else {
            return ["error": "invalid url"]
        }
        if body["launcher"] as? Bool == true {
            // 桥不能 await 到这个函数里（同步处理链）——异步装，状态用 GET /webapps 查。
            Task { @MainActor in
                await WebAppStore.shared.installLauncher(for: app.id)
            }
        }
        return ["ok": true, "app": webAppDict(app)]
    }

    static func webAppLauncher(body: [String: Any]) async throws -> [String: Any] {
        guard let raw = Self.string(body, "id"), let id = UUID(uuidString: raw),
              WebAppStore.shared.app(id: id) != nil else {
            return ["error": "no such web app"]
        }
        let action = (Self.string(body, "action") ?? "install").lowercased()
        switch action {
        case "install":
            guard let url = await WebAppStore.shared.installLauncher(for: id) else {
                return ["error": "launcher install failed"]
            }
            return ["ok": true, "path": url.path]
        case "remove":
            WebAppStore.shared.removeLauncher(for: id)
            return ["ok": true]
        default:
            return ["error": "action must be install or remove"]
        }
    }

    static func openWebApp(id: String) throws -> [String: Any] {
        guard let uuid = UUID(uuidString: id),
              WebAppStore.shared.app(id: uuid) != nil else {
            return ["error": "no such web app"]
        }
        NotificationCenter.default.post(name: .openWebApp, object: nil,
                                        userInfo: ["id": uuid.uuidString])
        return ["ok": true]
    }

    static func deleteWebApp(id: String) throws -> [String: Any] {
        guard let uuid = UUID(uuidString: id),
              let app = WebAppStore.shared.app(id: uuid) else {
            return ["error": "no such web app"]
        }
        NotificationCenter.default.post(name: .closeWebApp, object: nil,
                                        userInfo: ["id": uuid.uuidString])
        WebAppStore.shared.remove(app)
        return ["ok": true]
    }

    static func webAppDict(_ app: WebApp) -> [String: Any] {
        var row: [String: Any] = ["id": app.id.uuidString,
                                  "name": app.name,
                                  "url": app.startURL,
                                  "startURL": app.startURL,
                                  "host": app.host,
                                  "shareSession": app.shareSession]
        if let lastURL = app.lastURL { row["lastURL"] = lastURL }
        if let last = app.lastVisitedAt {
            row["lastVisitedAt"] = ISO.string(from: last)
        }
        // v0.8.95 件 2：启动台启动器与窗口状态。
        row["launcherPath"] = app.launcherPath ?? ""
        row["launcherInstalled"] = WebAppStore.shared.launcherURL(for: app) != nil
        row["open"] = WebAppWindowRegistry.shared.open.contains(app.id)
        row["manifestName"] = app.manifestName ?? ""
        row["manifestScope"] = app.manifestScope ?? ""
        row["manifestDisplay"] = app.manifestDisplay ?? ""
        row["manifestSourceURL"] = app.manifestSourceURL ?? ""
        row["themeColor"] = app.themeColor ?? ""
        row["backgroundColor"] = app.backgroundColor ?? ""
        row["chromeMode"] = PWADisplayCore.chromeMode(display: app.manifestDisplay).rawValue
        row["chromeVisible"] = PWADisplayCore.chromeMode(display: app.manifestDisplay) != .hidden
        row["themeForeground"] = PWADisplayCore.foregroundHex(forBackground: app.themeColor)
        row["iconPath"] = app.iconPath ?? ""
        if let frame = app.windowFrame {
            row["windowFrame"] = ["x": frame.x, "y": frame.y,
                                  "w": frame.width, "h": frame.height]
        }
        return row
    }

    /// 网页应用窗口状态（v0.8.96 件 1）：开着时给 url/title/frame，关着只有 open=false。
    /// RSS 订阅状态（v0.8.96 件 6：备份 E2E 断言用）。
    static func feedsState() -> [String: Any] {
        let store = FeedStore.shared
        return ["feeds": store.feeds.map { ["url": $0.url, "title": $0.title] },
                "items": store.items.count]
    }

    static func subscribeFeed(_ body: [String: Any]) -> [String: Any] {
        guard let raw = Self.string(body, "url"), let url = URL(string: raw),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            return ["error": "url required (http/https)"]
        }
        let feed = FeedStore.shared.addFeed(
            url: raw,
            title: Self.string(body, "title") ?? url.host ?? raw,
            siteURL: nil, feedDescription: nil)
        return ["ok": true, "feed": ["url": feed.url, "title": feed.title]]
    }

    static func webAppWindowInfo(id: String) -> [String: Any] {
        guard let uuid = UUID(uuidString: id) else { return ["error": "bad id"] }
        guard let webView = WebAppWindowRegistry.shared.webView(for: uuid) else {
            return ["open": false]
        }
        var info: [String: Any] = [
            "open": true,
            "url": webView.url?.absoluteString ?? "",
            "title": webView.title ?? "",
            "loading": webView.isLoading,
            // 委托是弱引用：这两项为 false 说明协调器已被回收（权限/下载回调会静默丢失）。
            "hasNavigationDelegate": webView.navigationDelegate != nil,
            "hasUIDelegate": webView.uiDelegate != nil,
        ]
        if let window = webView.window {
            let frame = window.frame
            info["frame"] = ["x": frame.origin.x, "y": frame.origin.y,
                             "w": frame.size.width, "h": frame.size.height]
        }
        if let event = WebAppWindowRegistry.shared.lastPermission(for: uuid) {
            info["lastPermission"] = ["host": event.host, "type": event.type,
                                      "decision": event.decision,
                                      "at": ISO.string(from: event.at)]
        }
        if let warning = WebAppWindowRegistry.shared.warning(for: uuid) {
            info["warningURL"] = warning.url.absoluteString
        }
        return info
    }

    /// 在网页应用窗口里跑脚本（v0.8.96 件 1，E2E / 排障用）。脚本是
    /// async function 的**函数体**（要返回值就写 `return`）。
    static func webAppEval(id: String, code: String) async -> [String: Any] {
        guard let uuid = UUID(uuidString: id) else { return ["error": "bad id"] }
        guard let webView = WebAppWindowRegistry.shared.webView(for: uuid) else {
            return ["error": "web app window is not open"]
        }
        guard !code.isEmpty else { return ["error": "code required"] }
        do {
            let value = try await webView.callAsyncJavaScript(
                code, arguments: [:], in: nil, contentWorld: .page)
            return ["ok": true, "result": value ?? NSNull()]
        } catch {
            let message = (error as NSError).userInfo["WKJavaScriptExceptionMessage"] as? String
                ?? error.localizedDescription
            return ["ok": false, "error": message]
        }
    }

    /// 关闭网页应用窗口（v0.8.96 件 2；应用本身保持安装）。
    static func closeWebApp(id: String) -> [String: Any] {
        guard let uuid = UUID(uuidString: id), WebAppStore.shared.app(id: uuid) != nil else {
            return ["error": "no such web app"]
        }
        NotificationCenter.default.post(name: .closeWebApp, object: nil,
                                        userInfo: ["id": uuid.uuidString])
        return ["ok": true]
    }

    /// JS 对话框的自动化答案（v0.8.96 件 2；E2E 用——不答会卡住页面脚本）。
    static func webAppDialog(body: [String: Any]) -> [String: Any] {
        guard let uuid = Self.string(body, "id").flatMap(UUID.init(uuidString:)) else {
            return ["error": "bad id"]
        }
        switch Self.string(body, "policy") ?? "clear" {
        case "ok":
            WebAppWindowRegistry.shared.setDialogPolicy(.ok, for: uuid)
        case "cancel":
            WebAppWindowRegistry.shared.setDialogPolicy(.cancel, for: uuid)
        case "text":
            WebAppWindowRegistry.shared.setDialogPolicy(
                .text(Self.string(body, "text") ?? ""), for: uuid)
        default:
            WebAppWindowRegistry.shared.setDialogPolicy(nil, for: uuid)
        }
        return ["ok": true]
    }

    /// 设置应用窗 frame（v0.8.96 件 2；移动 / 缩放观察者会把结果写回 WebApp）。
    static func webAppWindowFrame(body: [String: Any]) -> [String: Any] {
        guard let uuid = Self.string(body, "id").flatMap(UUID.init(uuidString:)) else {
            return ["error": "bad id"]
        }
        guard let x = body["x"] as? Double, let y = body["y"] as? Double,
              let w = body["w"] as? Double, let h = body["h"] as? Double else {
            return ["error": "x, y, w, h required"]
        }
        guard WebAppWindowRegistry.shared.setWindowFrame(
            CGRect(x: x, y: y, width: w, height: h), for: uuid) else {
            return ["error": "web app window is not open"]
        }
        return ["ok": true]
    }

    /// 处理应用窗的钓鱼警告（与覆盖层上的两个按钮同一实现）。
    static func webAppWarning(body: [String: Any]) -> [String: Any] {
        guard let uuid = Self.string(body, "id").flatMap(UUID.init(uuidString:)) else {
            return ["error": "bad id"]
        }
        guard WebAppWindowRegistry.shared.warning(for: uuid) != nil else {
            return ["error": "no warning showing"]
        }
        switch Self.string(body, "action") ?? "" {
        case "proceed":
            WebAppWindowRegistry.shared.resolveWarning(for: uuid, proceed: true)
        case "leave":
            WebAppWindowRegistry.shared.resolveWarning(for: uuid, proceed: false)
        default:
            return ["error": "action must be proceed or leave"]
        }
        return ["ok": true]
    }

    /// Arm / clear the upload intent (v0.8.96 件 1，setUploadFile 的桥形式；E2E 用）。
    static func uploadIntent(body: [String: Any]) -> [String: Any] {        if body["clear"] as? Bool == true {
            UploadIntent.shared.arm([])
            return ["ok": true, "armed": false]
        }
        guard let raw = Self.string(body, "path"), !raw.isEmpty else {
            return ["error": "path required (or clear=true)"]
        }
        let url = URL(fileURLWithPath: (raw as NSString).expandingTildeInPath)
        guard FileManager.default.fileExists(atPath: url.path) else {
            return ["error": "file not found: \(url.path)"]
        }
        UploadIntent.shared.arm([url])
        return ["ok": true, "armed": true, "path": url.path]
    }

    /// Detected browser profiles for the import sheet / E2E.
    static func importBrowsers() throws -> [String: Any] {
        let profiles = BrowserImportService.detectedProfiles().map { p -> [String: Any] in
            ["source": p.source.rawValue,
             "name": p.name,
             "path": p.profilePath,
             "bookmarks": p.bookmarksPath.map { $0 as Any } ?? NSNull(),
             "history": p.historyPath.map { $0 as Any } ?? NSNull()]
        }
        return ["profiles": profiles]
    }

    static func importPreview(path: String) throws -> [String: Any] {
        guard !path.isEmpty,
              let profile = BrowserImportService.profile(atPath: path) else {
            return ["error": "unrecognized browser profile path"]
        }
        let preview = BrowserImportService.preview(profile)
        return ["source": profile.source.rawValue,
                "name": profile.name,
                "path": profile.profilePath,
                "bookmarks": preview.bookmarkCount,
                "history": preview.historyCount,
                "homePage": preview.settings.homePage.map { $0 as Any } ?? NSNull(),
                "startupURLs": preview.settings.startupURLs,
                "warnings": preview.warnings]
    }

    static func importRun(body: [String: Any]) throws -> [String: Any] {
        guard let app = AppState.live else { return ["error": "app state not ready"] }
        let path = Self.string(body, "path") ?? ""
        guard !path.isEmpty,
              let profile = BrowserImportService.profile(atPath: path) else {
            return ["error": "unrecognized browser profile path"]
        }
        let preview = BrowserImportService.preview(profile)
        let report = BrowserImportService.perform(
            profile,
            preview: preview,
            includeBookmarks: body["bookmarks"] as? Bool ?? true,
            includeHistory: body["history"] as? Bool ?? true,
            includeSettings: body["settings"] as? Bool ?? true,
            settings: app.settings,
            bookmarkStore: app.bookmarkStore,
            historyStore: app.historyStore)
        return ["ok": true,
                "source": profile.source.rawValue,
                "name": profile.name,
                "path": profile.profilePath,
                "bookmarksImported": report.bookmarksImported,
                "bookmarksSkipped": report.bookmarksSkipped,
                "historyImported": report.historyImported,
                "historySkipped": report.historySkipped,
                "settingsApplied": report.settingsApplied,
                "warnings": report.warnings]
    }

    /// Saved-password metadata + pending save-prompt state (never the
    /// secrets themselves).
    static func passwords() throws -> [String: Any] {
        guard let app = AppState.live else { return ["error": "app state not ready"] }
        let rows = app.passwordStore.entries.map { p -> [String: Any] in
            ["domain": p.domain, "username": p.username]
        }
        var result: [String: Any] = ["entries": rows]
        if let pending = app.passwordStore.pendingSave {
            result["pendingSave"] = [
                "domain": pending.domain,
                "username": pending.username,
                "kind": pending.isUpdate ? "update" : "save",
            ]
        }
        return result
    }

    /// User plugin (userscript) list — metadata only, not the code.
    static func pluginList() throws -> [String: Any] {
        guard let app = AppState.live else { return ["error": "app state not ready"] }
        return ["plugins": app.pluginStore.plugins.map { pluginSummary($0) }]
    }

    /// 系统邮件草稿（v0.9.7 件 ④-1）：与 Agent 工具共用 ComposeEmailCore /
    /// ComposeEmailComposer。**永不发送**；dryRun 不打开任何应用。
    static func mailCompose(_ body: [String: Any]) async -> [String: Any] {
        var rawPaths: [String] = []
        if let list = body["attachments"] as? [String] {
            rawPaths = list
        } else if let raw = Self.string(body, "attachments"), !raw.isEmpty {
            rawPaths = raw.split(separator: ",").map(String.init)
        }
        var attachments: [ComposeEmailCore.Attachment] = []
        for rawPath in rawPaths {
            let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            switch AgentWorkspace.shared.resolve(trimmed, write: false) {
            case .denied(let reason):
                return ["error": reason]
            case .granted(let fileURL):
                let values = try? fileURL.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
                attachments.append(ComposeEmailCore.Attachment(
                    path: fileURL.path,
                    exists: FileManager.default.fileExists(atPath: fileURL.path),
                    isDirectory: values?.isDirectory == true,
                    sizeBytes: values?.fileSize ?? 0))
            }
        }
        do {
            let plan = try ComposeEmailCore.plan(
                to: Self.string(body, "to") ?? "",
                cc: Self.string(body, "cc") ?? "",
                bcc: Self.string(body, "bcc") ?? "",
                subject: Self.string(body, "subject") ?? "",
                body: Self.string(body, "body") ?? "",
                attachments: attachments)
            let result = await ComposeEmailComposer.open(
                plan, dryRun: body["dryRun"] as? Bool ?? false)
            return [
                "ok": true,
                "composerOpened": result.composerOpened,
                "method": result.method,
                "note": result.note,
                "warnings": result.warnings,
                "mailto": plan.mailtoURL,
                "to": plan.draft.to,
                "cc": plan.draft.cc,
                "bcc": plan.draft.bcc,
                "attachmentCount": plan.draft.attachments.count,
            ]
        } catch {
            return ["error": error.localizedDescription]
        }
    }

    /// DPP 导入错误的桥响应（v0.9.7 ⑩）：同名更新待确认时带差异预览，调用方
    /// 可展示确认后再带 `confirmUpdate:true` 重试。
    static func dppImportErrorPayload(_ error: Error) -> [String: Any] {
        var payload: [String: Any] = ["error": error.localizedDescription]
        if let importError = error as? DPPAdapterStore.ImportError,
           let preview = importError.confirmationPreview {
            payload["needsConfirmation"] = true
            payload["name"] = preview.adapter.name
            payload["version"] = preview.adapter.version ?? 0
            payload["packageHash"] = preview.packageHash
            payload["diff"] = [
                "addedHosts": preview.diff.addedHosts,
                "removedHosts": preview.diff.removedHosts,
                "addedActions": preview.diff.addedActions,
                "removedActions": preview.diff.removedActions,
                "versionRelation": preview.diff.versionRelation.rawValue,
                "summary": preview.diff.summary,
            ]
        }
        return payload
    }

    /// 插件摘要（v0.9.7 件 ①-2 扩充）：权限/风险/来源/完整性。列表与安装
    /// 响应共用，E2E 只读断言。
    static func pluginSummary(_ p: Plugin) -> [String: Any] {
        let permissions = PluginPackageCore.Permissions(
            declared: p.permissions ?? [],
            hosts: p.hostPermissions ?? [],
            optional: p.optionalPermissions ?? [])
        let summary = PluginPackageCore.summarize(permissions)
        return [
            "id": p.id.uuidString,
            "name": p.name,
            "version": p.version,
            "author": p.author,
            "description": p.description,
            "enabled": p.isEnabled,
            "pinned": p.isPinned,
            "icon": p.toolbarIcon,
            "patterns": p.urlPatterns,
            "runAt": p.runAt.rawValue,
            "permissions": p.permissions ?? [],
            "hostPermissions": p.hostPermissions ?? [],
            "optionalPermissions": p.optionalPermissions ?? [],
            "unsupportedPermissions": summary.capabilities.filter { !$0.supported }.map(\.id),
            "riskLevel": summary.riskLevel.rawValue,
            "packageHash": p.packageHash ?? "",
            "signatureVerified": p.signatureVerified ?? false,
            "sourceKind": p.sourceKind ?? "manual",
            "hasOptionsPage": p.optionsPage != nil,
            "optionsPage": p.optionsPage ?? "",
            "webAccessibleResources": p.webAccessibleResources?.count ?? 0,
            "contentScriptBlocks": p.contentScripts?.count ?? 0,
            "commands": (p.commands ?? []).map { command -> [String: Any] in
                [
                    "name": command.name,
                    "description": command.description,
                    "key": command.key ?? "",
                    "display": command.key.map(ExtensionCommandsCore.display) ?? "",
                    "global": command.global,
                ]
            },
        ]
    }

    /// Creates a userscript plugin (E2E / Agent primitive). The code runs
    /// in the isolated extension world with the browser.* API available.
    static func pluginAdd(name: String, js: String, patterns: [String], runAt: String, css: String, pinned: Bool, icon: String?, background: String?) throws -> [String: Any] {
        guard let app = AppState.live else { return ["error": "app state not ready"] }
        guard !name.trimmingCharacters(in: .whitespaces).isEmpty else {
            return ["error": "missing name"]
        }
        // background-only 插件是合法形态（MV3 service worker）——js 可空。
        let trimmedBackground = background?.isEmpty == false ? background! : nil
        guard !(js.isEmpty && trimmedBackground == nil) else {
            return ["error": "missing js or background"]
        }
        let plugin = Plugin(
            name: name,
            urlPatterns: patterns.isEmpty ? ["*"] : patterns,
            runAt: RunAt(rawValue: runAt) ?? .documentEnd,
            jsCode: js,
            cssCode: css,
            pinned: pinned,
            icon: icon,
            backgroundCode: trimmedBackground
        )
        app.pluginStore.add(plugin)
        return ["ok": true, "id": plugin.id.uuidString]
    }

    static func pluginRemove(id: String) throws -> [String: Any] {
        guard let app = AppState.live else { return ["error": "app state not ready"] }
        guard let uuid = UUID(uuidString: id) else { return ["error": "invalid id"] }
        guard let plugin = app.pluginStore.plugins.first(where: { $0.id == uuid }) else {
            return ["error": "no such plugin"]
        }
        app.pluginStore.remove(plugin)
        return ["ok": true]
    }

    /// Seeds one credential (test setup / Agent primitive). No secret in the
    /// response.
    static func addPassword(domain: String, username: String, password: String) throws -> [String: Any] {
        guard let app = AppState.live else { return ["error": "app state not ready"] }
        guard !domain.isEmpty, !username.isEmpty, !password.isEmpty else {
            return ["error": "missing domain/username/password"]
        }
        let before = app.passwordStore.entries.count
        app.passwordStore.save(domain: domain, username: username, password: password)
        // 同站点同账号原地更新（v0.8.80）——列表里不会多出"幽灵条目"。
        return ["ok": true, "updated": app.passwordStore.entries.count == before]
    }

    /// 编辑已有凭据（v0.8.80）：按 (domain, username) 定位；三项都可改。
    static func updatePassword(domain: String, username: String,
                                       newDomain: String?, newUsername: String?,
                                       newPassword: String?) throws -> [String: Any] {
        guard let app = AppState.live else { return ["error": "app state not ready"] }
        guard let entry = app.passwordStore.find(domain: domain, loadSecrets: false)
            .first(where: { $0.username == username }) else {
            return ["error": "no saved credential for \(domain) / \(username)"]
        }
        let targetDomain = (newDomain?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
                            ? newDomain! : entry.domain)
        let targetUsername = (newUsername?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
                              ? newUsername! : entry.username)
        let targetPassword = newPassword.flatMap { $0.isEmpty ? nil : $0 } ?? entry.password
        if targetPassword.isEmpty {
            // 钥匙串项按 (server, account, data) 重写；只改域名/用户名也必须带密码，
            // 否则要先读一次旧密码（会弹授权）——桥要求显式提供。
            return ["error": "newPassword is required when the keychain item must be rewritten"]
        }
        app.passwordStore.update(entry, domain: targetDomain, username: targetUsername,
                                 password: targetPassword)
        return ["ok": true, "domain": targetDomain, "username": targetUsername]
    }

    /// 只回答"是否一致"（布尔）：调用方必须已经知道密码才问得出 true，端点本身
    /// 不泄露任何秘密。同步 E2E 用它断言密码本体到了另一台设备（v0.8.92 件 1）。
    static func verifyPassword(domain: String, username: String,
                                       password: String) -> [String: Any] {
        guard let app = AppState.live else { return ["error": "app state not ready"] }
        guard let entry = app.passwordStore.entries.first(where: { $0.domain == domain && $0.username == username }) else {
            return ["error": "no saved credential for \(domain) / \(username)"]
        }
        let actual = app.passwordStore.password(for: entry) ?? ""
        return ["ok": true, "matches": !password.isEmpty && actual == password]
    }

    /// 地址档案清单（不含任何密码类数据）。
    static func autofillProfiles() -> [String: Any] {
        guard let app = AppState.live else { return ["error": "app state not ready"] }
        let store = app.formAutofillStore
        func row(_ profile: FormAutofillProfile) -> [String: Any] {
            ["id": profile.id.uuidString, "label": profile.label,
             "name": profile.fullName, "summary": profile.summary,
             "isWorking": profile.id == store.profile.id]
        }
        return ["ok": true,
                "working": row(store.profile),
                "saved": store.savedProfiles.map(row),
                "fillable": store.fillableProfiles.map(row)]
    }

    /// 本地健康判定（读一次 Keychain；显式动作）。
    static func passwordHealth() -> [String: Any] {
        guard let app = AppState.live else { return ["error": "app state not ready"] }
        app.passwordStore.loadAllSecrets()
        let report = PasswordHealth.assess(entries: app.passwordStore.entries)
        let muted = app.passwordStore.mutedHealthIDs()
        return [
            "ok": true,
            "total": report.totalEntries,
            "muted": muted.map(\.uuidString),
            "activeFindings": report.findings.filter { !muted.contains($0.entryID) }.count,
            "findings": report.findings.map {
                ["id": $0.entryID.uuidString,
                 "domain": $0.domain, "username": $0.username,
                 "issues": $0.issues.map(\.rawValue), "detail": $0.detail]
            },
            "weak": report.weakCount, "duplicate": report.duplicateCount, "old": report.oldCount,
        ]
    }

    /// 泄露检查（HIBP k-匿名）：只发 SHA-1 前 5 位；返回 domain/username + 次数，
    /// 不回传任何密码或完整哈希。endpoint 仅供 E2E 注入。
    static func passwordBreachCheck(endpoint: URL?) async -> [String: Any] {
        guard let app = AppState.live else { return ["error": "app state not ready"] }
        app.passwordStore.loadAllSecrets()
        let items = app.passwordStore.entries.compactMap { entry -> (PasswordEntry, PasswordBreachService.Item)? in
            guard !entry.password.isEmpty else { return nil }
            return (entry, .init(id: entry.id, password: entry.password))
        }
        let outcome = await PasswordBreachService.check(items.map(\.1),
                                                        endpoint: endpoint ?? PasswordBreach.defaultBase)
        let byID = Dictionary(uniqueKeysWithValues: items.map { ($0.1.id, $0.0) })
        let rows = outcome.counts.compactMap { id, count -> [String: Any]? in
            guard let entry = byID[id] else { return nil }
            return ["domain": entry.domain, "username": entry.username, "count": count]
        }
        return ["ok": true, "leaked": rows, "failedGroups": outcome.failedGroups,
                "checked": items.count]
    }

    /// Imports a Chrome-format CSV. Reports counts only — the store never
    /// echoes secrets back over the bridge.
    static func importPasswordCSV(_ csv: String) throws -> [String: Any] {
        guard let app = AppState.live else { return ["error": "app state not ready"] }
        guard !csv.isEmpty else { return ["error": "missing csv"] }
        let count = app.passwordStore.importCSV(csv)
        return ["ok": true, "imported": count]
    }

    /// Resolves the pending save-password prompt (the sheet's Save / Not Now).
    static func resolvePasswordSave(_ save: Bool) throws -> [String: Any] {
        guard let app = AppState.live else { return ["error": "app state not ready"] }
        guard let pending = app.passwordStore.pendingSave else {
            return ["error": "no pending password save"]
        }
        pending.respond(save)
        return ["ok": true, "save": save]
    }

    /// Deletes saved credentials for a domain; optional username narrows it to
    /// one account (test cleanup and the password panel's per-row delete).
    static func deletePasswords(domain: String, username: String? = nil) throws -> [String: Any] {
        guard let app = AppState.live else { return ["error": "app state not ready"] }
        // 删除只需要 domain/username（元数据）；别为删除去读密码（会弹授权）。
        let victims = app.passwordStore.find(domain: domain, loadSecrets: false)
            .filter { username == nil || $0.username == username }
        for entry in victims {
            app.passwordStore.delete(entry)
        }
        return ["ok": true, "deleted": victims.count]
    }

    /// 会话内查找（面板 ⌘F 的桥等价；同一纯逻辑）。
    static func agentMessageFind(query: String, window: String?,
                                 mode: String = "substring",
                                 wholeWord: Bool = false,
                                 caseSensitive: Bool = false,
                                 fields: String? = nil) throws -> [String: Any] {
        guard let session = resolveSession(window) else {
            return ["error": "no live agent session"]
        }
        var q = AgentMessageSearch.Query(text: query)
        q.mode = mode.lowercased() == "regex" ? .regex : .substring
        q.wholeWord = wholeWord
        q.caseSensitive = caseSensitive
        if let fields, !fields.trimmingCharacters(in: .whitespaces).isEmpty {
            let parsed = fields.split(separator: ",").compactMap {
                AgentMessageSearch.Hit.Field(rawValue: $0.trimmingCharacters(in: .whitespaces))
            }
            if !parsed.isEmpty { q.fields = Set(parsed) }
        }
        if case .failure(let failure) = AgentMessageSearch.compiled(q) {
            return ["error": failure.message, "query": query, "count": 0, "ids": [], "hits": []]
        }
        let hits = AgentMessageSearch.search(messages: session.messages, query: q)
        return ["query": query, "count": hits.count,
                "ids": hits.map(\.messageID.uuidString),
                "hits": hits.map { hit in
                    ["id": hit.messageID.uuidString, "field": hit.field.rawValue,
                     "snippet": hit.snippet]
                }]
    }

    /// 命令面板混合检索（与 UI 同一套纯逻辑 + 同一处快照构建）。
    static func palette(query: String) throws -> [String: Any] {
        guard let app = AppState.live else { return ["error": "app state not ready"] }
        var rows = PaletteSnapshot.rows(
            tabManager: TabSessionCoordinator.shared.activeTabManager,
            bookmarkStore: app.bookmarkStore,
            historyStore: app.historyStore,
            conversationStore: app.conversationStore)
        rows.append(contentsOf: CommandPalette.orderedCommandRows())
        let sections = query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? PaletteSearch.initialSections(rows: rows)
            : PaletteSearch.search(query, rows: rows)
        return ["query": query,
                "sections": sections.map { section in
                    ["source": section.source.rawValue,
                     "total": section.total,
                     "rows": section.rows.map { row in
                         ["id": row.id, "title": row.title,
                          "subtitle": row.subtitle, "url": row.url ?? ""]
                     }]
                }]
    }

    /// 清除本站 UI 覆盖（站点控制中心"Clear Site Overrides"的桥等价，
    /// 与 BrowsingActions.clearSiteControls 同序：store 级清除 + 活动标签
    /// 就地还原暗色样式/缩放/字体注入）。
    static func clearSiteSettings(host: String) throws -> [String: Any] {
        guard let app = AppState.live, !host.isEmpty else { return ["error": "missing host"] }
        let store = app.siteSettingsStore
        store.clearOverrides(for: host)
        if let tab = TabSessionCoordinator.shared.activeTabManager?.selectedTab,
           tab.browser.webView.url?.host == host {
            tab.browser.webView.evaluateJavaScript(
                "(function(){var el=document.getElementById('desire-dark-mode');if(el)el.remove();})();",
                completionHandler: nil)
            tab.applyPageZoom(1.0, rememberIn: store)
            SiteFontApplier.apply(to: tab.browser.webView, host: host, store: store)
        } else {
            store.setZoom(1.0, for: host)
        }
        let font = store.effectiveFont(for: host)
        return ["ok": true, "host": host,
                "zoom": store.zoom(for: host),
                "darkMode": store.darkModeEnabled(for: host),
                "minFontSize": font.minFontSize,
                "textScale": font.textScale,
                "fontFamily": font.fontFamily]
    }

    /// 双语对照状态（活动标签的口径；E2E 轮询直到 running=false）。
    static func bilingualState() throws -> [String: Any] {
        let service = BilingualReadingService.shared
        let tab = TabSessionCoordinator.shared.activeTabManager?.selectedTab
        return ["on": tab.map { service.isOn(tabID: $0.id) } ?? false,
                "running": service.isRunning,
                "done": service.doneCount,
                "total": service.totalCount,
                "error": service.lastError ?? NSNull()]
    }

    /// 双语对照开/关（活动标签或指定 index 的标签）。
    static func setBilingual(on: Bool, index: Int?) throws -> [String: Any] {
        guard let manager = TabSessionCoordinator.shared.activeTabManager else {
            return ["error": "no active window"]
        }
        let tab: Tab?
        if let index, index >= 0, index < manager.tabs.count {
            tab = manager.tabs[index]
        } else {
            tab = manager.selectedTab
        }
        guard let tab else { return ["error": "no such tab"] }
        BilingualReadingService.shared.toggle(
            webView: tab.browser.webView,
            tabID: tab.id,
            preference: AppState.live?.aiPreference)
        return try Self.bilingualState()
    }

    /// 双语成书（v0.8.64 批 2）：活动标签的已翻译对照对 → HTML 书落书架。
    /// 同步等待 importArticle 完成（纯本地写盘 + 图片定位，无网络）。
    static func saveBilingualBook(index: Int?) async throws -> [String: Any] {
        guard let manager = TabSessionCoordinator.shared.activeTabManager else {
            return ["error": "no active window"]
        }
        let tab: Tab?
        if let index, index >= 0, index < manager.tabs.count {
            tab = manager.tabs[index]
        } else {
            tab = manager.selectedTab
        }
        guard let tab else { return ["error": "no such tab"] }
        guard BilingualReadingService.shared.isOn(tabID: tab.id) else {
            return ["error": "bilingual not on for this tab"]
        }
        guard let confirmation = await BilingualReadingService.shared.saveBilingualBook(
            webView: tab.browser.webView, tabID: tab.id) else {
            return ["error": "no translated pairs on this page"]
        }
        return ["ok": true, "confirmation": confirmation]
    }

    /// **产物内容读取**（v0.8.64 批 4，iOS 预览 v1）。安全边界：
    /// ① 路径必须 ∈ 产物索引派生清单（`ArtifactIndex.derive`，绝不接受
    /// 客户端任意路径——防穿越/任意读）；② 目录产物直接拒；③ 大小闸 =
    /// 文本 ≤256KB、图片 ≤5MB；④ 文本判定 = 无 0 字节且 UTF-8 可解码
    /// （.docx 这类 zip 容器天然带 0 字节，会被正确拒掉）。
    static func readArtifact(path: String) -> [String: Any] {
        guard !path.isEmpty else { return ["error": "missing path"] }
        let items = ArtifactIndex.derive(from: JobStore.shared.allJobs)
        guard let item = items.first(where: { $0.path == path }) else {
            return ["error": "path is not in the artifact index"]
        }
        guard item.kind != .folder else {
            return ["error": "folder has no preview", "kind": item.kind.rawValue]
        }
        let manager = FileManager.default
        guard let attrs = try? manager.attributesOfItem(atPath: path),
              let size = (attrs[.size] as? NSNumber)?.intValue else {
            return ["error": "file is missing on disk", "kind": item.kind.rawValue]
        }
        let ext = (path as NSString).pathExtension.lowercased()
        // PDF（v0.8.65 批 2）：≤10MB 整本 dataURI 回传（iOS PDFKit 渲染）；
        // 超限回 meta only。白名单/存在性检查与上面共用。
        if ext == "pdf" {
            guard size <= 10 * 1024 * 1024 else {
                return ["error": "pdf too large for preview (\(size) bytes)",
                        "kind": item.kind.rawValue, "sizeBytes": size]
            }
            guard let data = manager.contents(atPath: path) else {
                return ["error": "file is unreadable", "kind": item.kind.rawValue]
            }
            return ["ok": true, "kind": item.kind.rawValue, "mime": "application/pdf",
                    "sizeBytes": size,
                    "dataURI": "data:application/pdf;base64,\(data.base64EncodedString())"]
        }
        let imageTypes = ["png": "png", "jpg": "jpeg", "jpeg": "jpeg",
                          "gif": "gif", "webp": "webp", "heic": "heic", "heif": "heif"]
        if let mime = imageTypes[ext] {
            guard size <= 5 * 1024 * 1024 else {
                return ["error": "image too large for preview (\(size) bytes)",
                        "kind": item.kind.rawValue, "sizeBytes": size]
            }
            guard let data = manager.contents(atPath: path) else {
                return ["error": "file is unreadable", "kind": item.kind.rawValue]
            }
            return ["ok": true, "kind": item.kind.rawValue, "mime": "image/\(mime)",
                    "sizeBytes": size,
                    "dataURI": "data:image/\(mime);base64,\(data.base64EncodedString())"]
        }
        // 文本：统一闸（大小 + 0 字节 + UTF-8 解码）——源码/Markdown/CSV/JSON
        // 都覆盖，二进制容器（zip/docx/pdf）自然拒绝。
        guard size <= 256 * 1024 else {
            return ["error": "file too large for text preview (\(size) bytes)",
                    "kind": item.kind.rawValue, "sizeBytes": size]
        }
        guard let data = manager.contents(atPath: path), !data.contains(0),
              let text = String(data: data, encoding: .utf8) else {
            return ["error": "binary file — preview not supported",
                    "kind": item.kind.rawValue, "sizeBytes": size]
        }
        return ["ok": true, "kind": item.kind.rawValue, "mime": "text/plain",
                "sizeBytes": size, "content": text]
    }

    // MARK: Site settings / QuickDial / Element blocker

    static func siteSettings(host: String) throws -> [String: Any] {
        guard let app = AppState.live else { return ["error": "app state not ready"] }
        let store = app.siteSettingsStore
        guard !host.isEmpty else { return ["error": "missing host"] }
        let font = store.effectiveFont(for: host)
        let own = store.fontOverride(for: host)
        // 注意别写 `optional?.rawValue.map { … }`：可选链会让 `.map` 落到
        // **String 自己的 map**（逐字符 → [Any]），JSONSerialization 遇到
        // __SwiftValue 直接抛 NSInvalidArgumentException（主 actor 僵尸）。
        let siteAutoPlay: Any
        if let raw = store.autoPlayOverride(for: host)?.rawValue {
            siteAutoPlay = raw
        } else {
            siteAutoPlay = NSNull()
        }
        return ["host": host,
                "zoom": store.zoom(for: host),
                "darkMode": store.darkModeEnabled(for: host),
                "autoBilingual": store.autoBilingual(for: host),
                "muted": store.isMuted(for: host),
                "blockedSelectors": store.blockedSelectors(for: host),
                // 生效值（站点覆盖或全局默认解析后）+ 站点显式值（null = 跟随默认）。
                "minFontSize": font.minFontSize,
                "textScale": font.textScale,
                "fontFamily": font.fontFamily,
                "siteMinFontSize": own.min.map { $0 as Any } ?? NSNull(),
                "siteTextScale": own.scale.map { $0 as Any } ?? NSNull(),
                "siteFontFamily": own.family.map { $0 as Any } ?? NSNull(),
                // 自动播放：显式覆写（null = 跟随）+ 生效档位（含视频平台默认豁免）。
                "siteAutoPlay": siteAutoPlay,
                "autoPlay": store.effectiveAutoPlay(
                    for: host, global: app.settings.autoPlayPolicy).rawValue,
                "globalAutoPlay": app.settings.autoPlayPolicy.rawValue,
                // 站点 JavaScript（v0.8.95 件 6）：显式值（null = 跟随）+ 生效值。
                "javaScript": store.javaScript(for: host).map { $0 as Any } ?? NSNull(),
                "adBlockExempt": store.adBlockExempt(for: host),
                "effectiveJavaScript": SiteJavaScriptPolicy.allows(
                    site: store.javaScript(for: host),
                    global: app.settings.isJavaScriptEnabled)]
    }

    /// 站点自动播放覆写。mode：allow / block / follow（清除覆写）。
    /// 生效点在 webview 创建期，因此注释里明确"下一个标签生效"——桥测试别
    /// 拿当前页断言播放策略。
    static func setSiteAutoPlay(body: [String: Any]) throws -> [String: Any] {
        guard let app = AppState.live else { return ["error": "app state not ready"] }
        let host = Self.string(body, "host") ?? ""
        guard !host.isEmpty else { return ["error": "missing host"] }
        let mode = (Self.string(body, "mode") ?? "follow").lowercased()
        let store = app.siteSettingsStore
        switch mode {
        case "allow": store.setAutoPlay(.allow, for: host)
        case "block": store.setAutoPlay(.block, for: host)
        case "follow", "": store.setAutoPlay(nil, for: host)
        default: return ["error": "mode must be allow|block|follow"]
        }
        let siteAutoPlay: Any
        if let raw = store.autoPlayOverride(for: host)?.rawValue {
            siteAutoPlay = raw
        } else {
            siteAutoPlay = NSNull()
        }
        return ["ok": true, "host": host,
                "siteAutoPlay": siteAutoPlay,
                "autoPlay": store.effectiveAutoPlay(
                    for: host, global: app.settings.autoPlayPolicy).rawValue]
    }

    /// 语音语言包状态（v0.8.95 件 4）：installed / supported / unsupported / unavailable。
    static func videoSpeechPackStatus(_ query: [String: String]) async -> [String: Any] {
        let locale = VideoTranscriber.preferredLocale(query["language"])
        guard let status = await VideoTranscriber.languageStatus(for: locale) else {
            return ["language": locale.identifier, "status": "unavailable"]
        }
        let name: String
        switch status {
        case .installed: name = "installed"
        case .supported: name = "supported"
        case .downloading: name = "downloading"
        case .unsupported: name = "unsupported"
        @unknown default: name = "unknown"
        }
        return ["language": locale.identifier, "status": name]
    }

    /// 触发系统语言包下载（v0.8.95 件 4）：**系统弹窗要用户点同意**；这个请求会
    /// 一直等到下载完成（桥调用方给足超时）。
    static func prepareVideoSpeechPack(_ body: [String: Any]) async -> [String: Any] {
        let locale = VideoTranscriber.preferredLocale(Self.string(body, "language"))
        do {
            try await VideoTranscriber.requestLanguagePack(for: locale)
            let status = await VideoTranscriber.languageStatus(for: locale)
            return ["ok": true, "language": locale.identifier,
                    "installed": status == .installed]
        } catch {
            return ["error": error.localizedDescription, "language": locale.identifier]
        }
    }

    /// 端上转写（v0.8.95 件 4）：长任务——立刻返回任务 id。
    static func startVideoTranscription(_ body: [String: Any]) -> [String: Any] {
        guard let path = Self.string(body, "path"), !path.isEmpty else {
            return ["error": "missing path"]
        }
        guard let id = VideoTranscribeJobs.shared.start(path: path,
                                                        language: Self.string(body, "language")) else {
            return ["error": "no such file: \(path)"]
        }
        return ["ok": true, "id": id.uuidString]
    }

    static func videoTranscriptionStatus(_ query: [String: String]) -> [String: Any] {
        guard let raw = query["id"], let id = UUID(uuidString: raw) else {
            return ["error": "missing or invalid id"]
        }
        guard let job = VideoTranscribeJobs.shared.status(id: id) else {
            return ["error": "no such job"]
        }
        var out: [String: Any] = ["id": job.id.uuidString, "path": job.path,
                                  "state": job.state, "cueCount": job.cueCount,
                                  "progress": job.progress]
        if let srt = job.srtPath { out["srtPath"] = srt }
        if let error = job.error { out["error"] = error }
        return out
    }

    /// 取消转写任务（v0.8.96 件 5）：取消落到 SpeechAnalyzer，任务终态 cancelled。
    static func cancelVideoTranscription(_ body: [String: Any]) -> [String: Any] {
        guard let raw = Self.string(body, "id"), let id = UUID(uuidString: raw) else {
            return ["error": "missing or invalid id"]
        }
        guard VideoTranscribeJobs.shared.status(id: id) != nil else {
            return ["error": "no such job"]
        }
        VideoTranscribeJobs.shared.cancel(id: id)
        return ["ok": true, "id": id.uuidString]
    }

    /// 测试钩子：不跑 Speech，把给定 segments 合成字幕条（可导入活动编辑器）。
    /// 字幕端上翻译（v0.8.96 件 4）：立刻返回任务 id；进度/结果查 status。
    static func translateVideoSubtitles(_ body: [String: Any]) -> [String: Any] {
        guard let store = VideoEditorStore.active else { return ["error": "no open video editor"] }
        let trackID: UUID? = Self.string(body, "track").flatMap { raw -> UUID? in
            if let id = UUID(uuidString: raw) { return id }
            return store.textTracks.first { $0.name == raw }?.id
        }
        guard let job = SubtitleTranslationJobs.shared.start(
            store: store, trackID: trackID, target: Self.string(body, "target")) else {
            return ["error": "no subtitle cues to translate"]
        }
        return ["ok": true, "id": job.uuidString]
    }

    static func videoSubtitleTranslationStatus(_ query: [String: String]) -> [String: Any] {
        guard let raw = query["id"], let id = UUID(uuidString: raw),
              let job = SubtitleTranslationJobs.shared.status(id: id) else {
            return ["error": "no such job"]
        }
        var out: [String: Any] = ["id": job.id.uuidString, "state": job.state,
                                  "done": job.done, "total": job.total, "target": job.target]
        if let track = job.trackID { out["track"] = track.uuidString }
        if let error = job.error { out["error"] = error }
        return out
    }

    static func mockVideoTranscription(_ body: [String: Any]) throws -> [String: Any] {
        let rows = body["segments"] as? [[String: Any]] ?? []
        let segments = rows.compactMap { row -> TranscriptionSegment? in
            guard let text = Self.string(row, "text"), !text.isEmpty else { return nil }
            let start = (row["start"] as? Double) ?? (row["start"] as? Int).map(Double.init) ?? 0
            let end = (row["end"] as? Double) ?? (row["end"] as? Int).map(Double.init) ?? start + 1
            return TranscriptionSegment(start: start, end: end, text: text)
        }
        let cues = SubtitleCueBuilder.cues(from: segments)
        var out: [String: Any] = ["ok": true,
                                  "cues": cues.map { ["start": $0.start, "end": $0.end, "text": $0.text] }]
        if body["import"] as? Bool == true {
            guard let store = VideoEditorStore.active else { return ["error": "no open video editor"] }
            let srt = FileManager.default.temporaryDirectory
                .appendingPathComponent("desire-mock-subtitles-\(UUID().uuidString).srt")
            try SubtitleCore.encode(cues, as: .srt).write(to: srt, atomically: true, encoding: .utf8)
            let result = store.importSubtitles(from: srt)
            try? FileManager.default.removeItem(at: srt)
            out["imported"] = result?.added ?? 0
        }
        return out
    }

    static func setSiteDarkMode(host: String, enabled: Bool) throws -> [String: Any] {
        guard let app = AppState.live, !host.isEmpty else { return ["error": "missing host"] }
        app.siteSettingsStore.setDarkMode(enabled, for: host)
        return ["ok": true, "darkMode": app.siteSettingsStore.darkModeEnabled(for: host)]
    }

    /// 应用内代理（v0.8.95 件 9）。
    static func proxyState() -> [String: Any] {
        let settings = ProxyEnvironment.current
        return ["enabled": settings.enabled,
                "kind": settings.kind.rawValue,
                "host": settings.host,
                "port": settings.port,
                "username": settings.username ?? "",
                "hasPassword": ProxyCredentialsStore.password != nil,
                "valid": settings.isValid,
                "webStores": ProxyWebStores.debugSummary]
    }

    static func setProxy(_ body: [String: Any]) throws -> [String: Any] {
        var settings = ProxyEnvironment.current
        if let enabled = body["enabled"] as? Bool { settings.enabled = enabled }
        if let kind = (Self.string(body, "kind")).flatMap(ProxySettings.Kind.init(rawValue:)) {
            settings.kind = kind
        }
        if let host = Self.string(body, "host") { settings.host = host }
        if let port = body["port"] as? Int ?? (body["port"] as? Double).map(Int.init) {
            settings.port = port
        }
        if let username = Self.string(body, "username") {
            settings.username = username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? nil : username
        }
        if let password = Self.string(body, "password") {
            ProxyCredentialsStore.save(password)
        }
        ProxyEnvironment.save(settings)
        return proxyState()
    }

    /// 站点 JavaScript（v0.8.95 件 6）：`{host, enabled: bool}` 显式开关，
    /// `{host, follow: true}` 回到跟随全局。
    static func setSiteJavaScript(_ body: [String: Any]) throws -> [String: Any] {
        guard let app = AppState.live, let host = Self.string(body, "host"), !host.isEmpty else {
            return ["error": "missing host"]
        }
        if body["follow"] as? Bool == true {
            app.siteSettingsStore.setJavaScript(nil, for: host)
        } else if let enabled = body["enabled"] as? Bool {
            app.siteSettingsStore.setJavaScript(enabled, for: host)
        } else {
            return ["error": "enabled or follow required"]
        }
        if let value = app.siteSettingsStore.javaScript(for: host) {
            return ["ok": true, "javaScript": value]
        }
        return ["ok": true, "follow": true]
    }

    static func setSiteZoom(host: String, zoom: Double) throws -> [String: Any] {
        guard let app = AppState.live, !host.isEmpty else { return ["error": "missing host"] }
        app.siteSettingsStore.setZoom(zoom, for: host)
        return ["ok": true, "zoom": app.siteSettingsStore.zoom(for: host)]
    }

    /// 站点字体（最小字号/字体族）。三态：键**缺失** = 不动；`null` = 跟随
    /// 默认；数值/字符串 = 显式值（0/空串 = 本站关闭）。改完对活动标签立即
    /// 重注入——桥驱动时页面当场变化，不用刷新。
    static func setSiteFont(body: [String: Any]) throws -> [String: Any] {
        guard let app = AppState.live else { return ["error": "app state not ready"] }
        let host = Self.string(body, "host") ?? ""
        guard !host.isEmpty else { return ["error": "missing host"] }
        let store = app.siteSettingsStore
        if body.keys.contains("minFontSize") {
            if body["minFontSize"] is NSNull {
                store.setMinFontSize(nil, for: host)
            } else if let value = body["minFontSize"] as? Int {
                store.setMinFontSize(value, for: host)
            } else if let value = body["minFontSize"] as? Double {
                store.setMinFontSize(Int(value), for: host)
            }
        }
        if body.keys.contains("textScale") {
            if body["textScale"] is NSNull {
                store.setTextScale(nil, for: host)
            } else if let value = body["textScale"] as? Int {
                store.setTextScale(value, for: host)
            } else if let value = body["textScale"] as? Double {
                store.setTextScale(Int(value), for: host)
            }
        }
        if body.keys.contains("fontFamily") {
            if body["fontFamily"] is NSNull {
                store.setFontFamily(nil, for: host)
            } else if let value = Self.string(body, "fontFamily") {
                store.setFontFamily(value, for: host)
            }
        }
        if let tab = TabSessionCoordinator.shared.activeTabManager?.selectedTab,
           tab.browser.webView.url?.host == host {
            SiteFontApplier.apply(to: tab.browser.webView, host: host, store: store)
        }
        let font = store.effectiveFont(for: host)
        let own = store.fontOverride(for: host)
        return ["ok": true,
                "host": host,
                "minFontSize": font.minFontSize,
                "textScale": font.textScale,
                "fontFamily": font.fontFamily,
                "siteMinFontSize": own.min.map { $0 as Any } ?? NSNull(),
                "siteTextScale": own.scale.map { $0 as Any } ?? NSNull(),
                "siteFontFamily": own.family.map { $0 as Any } ?? NSNull()]
    }

    static func quickDial() throws -> [String: Any] {
        guard let app = AppState.live else { return ["error": "app state not ready"] }
        return ["dials": app.quickDialStore.dials.map { ["title": $0.title, "url": $0.url] }]
    }

    // MARK: - 云同步

    static func syncStatus() -> [String: Any] {
        guard let app = AppState.live else { return ["error": "app state not ready"] }
        let store = app.syncStore
        let auth: String
        switch store.authState {
        case .signedOut: auth = "signedOut"
        case .signedIn(let username): auth = username
        }
        let defaults = AppPrefs.defaults
        // 逐域列出（不带档案后缀的裸域名，与既有口径一致）——加域不必再来这里补一行。
        let cursors: [String: String] = Dictionary(uniqueKeysWithValues: SyncDomain.allCases.map {
            ($0.rawValue, defaults.string(forKey: "sync.cursor.\($0.rawValue)") ?? "")
        })
        return [
            "auth": auth,
            "syncing": store.isSyncing,
            "lastSyncAt": store.lastSyncAt.map { $0.timeIntervalSince1970 } ?? NSNull(),
            "lastError": store.lastError ?? "",
            "server": store.serverBaseURL,
            "syncKey": [
                "has": store.hasSyncKey,
                "fingerprint": store.syncKeyFingerprint ?? "",
                "needsMigration": store.needsSecretMigration,
            ],
            "enabled": Dictionary(
                uniqueKeysWithValues: SyncDomain.allCases.map { ($0.rawValue, app.syncStore.isEnabled($0)) }
            ),
            "cursors": cursors,
            // 全 15 域（v0.8.94 件 5：此前只列 5 个旧域）；pruned 是**累计**裁剪数。
            "pendingDeletions": Dictionary(
                uniqueKeysWithValues: store.pendingTombstoneCounts.map { ($0.key.rawValue, $0.value) }
            ),
            "prunedDeletions": SyncRetentionLog.counts(),
            "ebooks": [
                "orphanBooks": EbookSyncStore.shared.orphanBooks.count,
                "orphanBookmarks": EbookSyncStore.shared.orphanBookmarks.values
                    .reduce(0) { $0 + $1.count },
            ],
            // 变更驱动同步的观测面：每域脏标记 + 最近一次结果
            "domains": Dictionary(
                uniqueKeysWithValues: SyncDomain.allCases.map { domain in
                    let status: [String: Any]
                    switch store.domainStatus[domain] {
                    case .ok(let date): status = ["ok": date.timeIntervalSince1970]
                    case .failed(let message): status = ["error": message]
                    case nil: status = [:]
                    }
                    return (domain.rawValue, [
                        "enabled": store.isEnabled(domain),
                        "dirty": store.isDirty(domain),
                        "status": status,
                    ])
                }
            ),
        ]
    }

    static func syncNowBridge() async -> [String: Any] {
        guard let app = AppState.live else { return ["error": "app state not ready"] }
        await app.syncStore.syncNow()
        return syncStatus()
    }

    static func syncAuth(_ body: [String: Any], register: Bool) async -> [String: Any] {
        guard let app = AppState.live else { return ["error": "app state not ready"] }
        do {
            if register {
                // 验证码:不传即由 store 自动拉取并用 dev 回显码(dev 环境)生产注册走 UI
                try await app.syncStore.register(
                    username: Self.string(body, "username") ?? "",
                    password: Self.string(body, "password") ?? ""
                )
            } else {
                try await app.syncStore.login(
                    username: Self.string(body, "username") ?? "",
                    password: Self.string(body, "password") ?? ""
                )
            }
            return syncStatus()
        } catch {
            return ["error": error.localizedDescription]
        }
    }

    static func syncLogout() -> [String: Any] {
        guard let app = AppState.live else { return ["error": "app state not ready"] }
        app.syncStore.logout()
        return syncStatus()
    }

    static func syncSetServer(_ baseURL: String) -> [String: Any] {
        guard let app = AppState.live else { return ["error": "app state not ready"] }
        guard !baseURL.isEmpty else { return ["error": "missing baseURL"] }
        app.syncStore.setServerBaseURL(baseURL)
        return ["ok": true, "baseURL": app.syncStore.serverBaseURL]
    }

    // MARK: - 远程控制（E2E/自动化辅助；status 含会话密钥，仅限本地桥）

    static func remoteToggle(_ enabled: Bool) -> [String: Any] {
        guard let app = AppState.live else { return ["error": "app state not ready"] }
        app.remoteControlStore.setEnabled(enabled)
        return ["ok": true, "enabled": enabled]
    }

    static func remotePairStart() -> [String: Any] {
        guard let app = AppState.live else { return ["error": "app state not ready"] }
        app.remoteControlStore.startPairing()
        return ["ok": true]
    }

    static func remoteStatus() -> [String: Any] {
        guard let app = AppState.live else { return ["error": "app state not ready"] }
        let store = app.remoteControlStore
        var pairing: [String: Any] = [:]
        if let secrets = store.pairingSecrets {
            pairing = ["code": secrets.code, "sessionKey": secrets.sessionKeyB64]
        }
        return [
            "enabled": store.isEnabled,
            "connection": store.connectionForBridge,
            "pairing": pairing,
            "deviceID": store.deviceIDForBridge,
            "lastAckAt": store.lastAckAt.map { ISO8601DateFormatter().string(from: $0) } ?? NSNull(),
            "ackedFrames": store.ackedFrames,
            "pendingAck": store.pendingAckCountForBridge,
            "devices": store.pairedDevices.map {
                ["desktopDeviceId": $0.desktopDeviceId,
                 "desktopName": $0.desktopName,
                 "controllerName": $0.controllerName,
                 "online": $0.online]
            },
        ]
    }

    /// 写一个可同步设置项（catalog 白名单内）；下个同步周期自然上推。
    static func syncSetSetting(_ body: [String: Any]) -> [String: Any] {
        guard let app = AppState.live else { return ["error": "app state not ready"] }
        guard let key = Self.string(body, "key") else { return ["error": "missing key"] }
        let value: SettingsSyncValue
        if let bool = body["bool"] as? Bool {
            value = .bool(bool)
        } else if let number = body["number"] as? Double {
            value = .number(number)
        } else if let string = body["string"] as? String {
            value = .string(string)
        } else {
            return ["error": "missing value (string|bool|number)"]
        }
        guard app.syncStore.applyExternalSetting(key: key, value: value) else {
            return ["error": "unknown key or invalid value"]
        }
        return ["ok": true, "key": key]
    }

    /// 开/关一个同步类目（即用户在设置 → Sync 里拨的开关）。
    static func syncSetDomain(_ body: [String: Any]) -> [String: Any] {
        guard let app = AppState.live else { return ["error": "app state not ready"] }
        guard let raw = Self.string(body, "domain"), let domain = SyncDomain(rawValue: raw) else {
            return ["error": "missing or unknown domain"]
        }
        guard let enabled = body["enabled"] as? Bool else { return ["error": "missing enabled"] }
        app.syncStore.setEnabled(domain, enabled)
        return syncStatus()
    }

    static func addQuickDial(title: String, url: String) throws -> [String: Any] {
        guard let app = AppState.live, !url.isEmpty else { return ["error": "missing url"] }
        app.quickDialStore.add(title: title.isEmpty ? url : title, url: url)
        return ["ok": true, "count": app.quickDialStore.dials.count]
    }

    static func deleteQuickDial(url: String) throws -> [String: Any] {
        guard let app = AppState.live else { return ["error": "app state not ready"] }
        guard let dial = app.quickDialStore.dials.first(where: { $0.url == url }) else {
            return ["error": "no such dial"]
        }
        app.quickDialStore.delete(id: dial.id)
        return ["ok": true]
    }

    static func elementRules() throws -> [String: Any] {
        guard let app = AppState.live else { return ["error": "app state not ready"] }
        return ["rules": app.elementBlockStore.rules.map { r -> [String: Any] in
            ["selector": r.cssSelector, "urlPattern": r.urlPattern]
        }]
    }

    static func addElementRule(selector: String, pattern: String) throws -> [String: Any] {
        guard let app = AppState.live, !selector.isEmpty, !pattern.isEmpty else {
            return ["error": "missing selector or pattern"]
        }
        app.elementBlockStore.add(cssSelector: selector, urlPattern: pattern)
        return ["ok": true, "count": app.elementBlockStore.rules.count]
    }

    static func removeElementRule(pattern: String, selector: String) throws -> [String: Any] {
        guard let app = AppState.live else { return ["error": "app state not ready"] }
        guard let rule = app.elementBlockStore.rules.first(where: {
            $0.urlPattern == pattern && $0.cssSelector == selector
        }) else { return ["error": "no such rule"] }
        app.elementBlockStore.remove(id: rule.id)
        return ["ok": true]
    }

    /// Address-bar suggestions for a query (local rows: navigate/search +
    /// bookmark/history matches, deduped). Network suggestions are
    /// deliberately NOT awaited — they arrive async and hit the network.
    /// 历史对话检索（工具 `searchConversations` 与这个端点共用 ConversationStore 的实现）。
    @MainActor
    static func searchConversations(query: String, limit: Int) -> [String: Any] {
        // 查询用**新实例读盘**（与 `/bookmarks` 同一约定），不碰 UI 持有的那份。
        // R2-7：复用内存 store（此前每请求 new 一个 = 主 actor 全量读盘解码）。
        let store = AppState.live?.conversationStore ?? ConversationStore()
        let hits = store.search(query, limit: min(20, max(1, limit)))
        return ["query": query, "count": hits.count, "hits": hits.map { hit in
            ["id": hit.id.uuidString, "title": hit.title,
             "updatedAt": ISO.string(from: hit.updatedAt),
             "messages": hit.messageCount, "matchedIn": hit.matchedIn, "snippet": hit.snippet,
             "archivedCount": hit.archivedCount, "archived": hit.matchedIn == "archive"]
        }]
    }

    /// 工作自述（v0.8.22）：取会话消息（显式 id > 实时会话 > 最新落盘）后派生。
    @MainActor
    static func workReportSource(conversation raw: String?)
        -> (messages: [AgentMessage], id: String, title: String)? {
        if let raw, !raw.isEmpty, let id = UUID(uuidString: raw) {
            guard let store = AppState.live?.conversationStore,
                  let conversation = store.conversation(for: id) else { return nil }
            return (conversation.messages, id.uuidString, conversation.title)
        }
        if let live = AgentScheduler.shared.deliveryTarget {
            return (live.messages, live.conversationId?.uuidString ?? "", "live")
        }
        guard let store = AppState.live?.conversationStore,
              let newest = store.conversations.max(by: { $0.updatedAt < $1.updatedAt }) else {
            return nil
        }
        return (newest.messages, newest.id.uuidString, newest.title)
    }

    @MainActor
    static func agentWorkReport(conversation raw: String?, limit: Int) -> [String: Any] {
        guard let source = workReportSource(conversation: raw) else {
            return ["error": "no conversation available"]
        }
        let reports = AgentWorkReportBuilder.build(from: source.messages,
                                                   maxTurns: min(50, max(1, limit)))
        let encoded: [[String: Any]] = reports.compactMap { report in
            guard let data = try? JSONEncoder().encode(report),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return nil
            }
            return object
        }
        return ["conversationId": source.id, "title": source.title,
                "count": encoded.count, "turns": encoded,
                "gaps": AgentGapStore.shared.payload()]
    }

    /// 导出 Markdown 工作自述：逐回合事实 + 能力缺口表（给编程工具直接读）。
    @MainActor
    static func exportWorkReport(path rawPath: String?) -> [String: Any] {
        guard let source = workReportSource(conversation: nil) else {
            return ["error": "no conversation available"]
        }
        let reports = AgentWorkReportBuilder.build(from: source.messages, maxTurns: 50)
        let gaps = AgentGapStore.shared.ranked
        var markdown = "# Desire Agent Work Report\n\n"
        markdown += "Generated: \(ISO.string(from: Date()))\n"
        markdown += "Conversation: \(source.title) (\(source.id))\n"
        markdown += "Turns: \(reports.count) · Capability gaps: \(gaps.count)\n\n"
        for report in reports {
            markdown += "## Turn \(report.turn) — \(report.outcome)\n"
            markdown += "- Goal: \(report.goal)\n"
            let tools = report.toolCalls
                .map { "\($0.key)×\($0.value)" }
                .sorted()
                .joined(separator: ", ")
            markdown += "- Steps: \(report.steps) · Tools: \(tools.isEmpty ? "none" : tools)\n"
            if !report.failures.isEmpty {
                markdown += "- Failures:\n"
                for failure in report.failures {
                    markdown += "  - \(failure.tool): \(failure.message)\n"
                }
            }
            if let critique = report.critique { markdown += "- Critique: \(critique)\n" }
            if let verification = report.verification { markdown += "- Verification: \(verification)\n" }
            if !report.answer.isEmpty { markdown += "- Answer: \(report.answer)\n" }
            markdown += "\n"
        }
        markdown += "## Capability gaps\n"
        if gaps.isEmpty {
            markdown += "None recorded (the agent did not call reportCapabilityGap).\n"
        } else {
            markdown += "| capability | severity | count | blocked | workaround |\n"
            markdown += "|---|---|---|---|---|\n"
            for gap in gaps {
                markdown += "| \(gap.capability) | \(gap.severity) | \(gap.count) | \(gap.blocked) | \(gap.workaround) |\n"
            }
        }
        let directory = (rawPath?.isEmpty == false)
            ? URL(fileURLWithPath: rawPath!)
            : AgentWorkspace.shared.directory
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyyMMdd-HHmmss"
            let url = directory.appendingPathComponent("desire-work-report-\(formatter.string(from: Date())).md")
            try markdown.write(to: url, atomically: true, encoding: .utf8)
            return ["ok": true, "path": url.path, "turns": reports.count, "gaps": gaps.count]
        } catch {
            return ["error": "write failed: \(error.localizedDescription)"]
        }
    }

    /// 会话语义检索（v0.8.22）：与工具同一路径，按会话聚合去重。
    @MainActor
    static func searchConversationsSemantic(query: String, limit: Int) async -> [String: Any] {
        let store = AppState.live?.conversationStore ?? ConversationStore()
        let hits = await SemanticIndexStore.shared.searchAsync(
            query: query, limit: min(20, max(1, limit)) * 3, source: .conversation)
        var rows: [[String: Any]] = []
        var seen = Set<UUID>()
        for hit in hits where rows.count < min(20, max(1, limit)) {
            let parts = hit.id.split(separator: ":")
            guard parts.count == 3,
                  let conversationID = UUID(uuidString: String(parts[1])),
                  !seen.contains(conversationID),
                  let conversation = store.conversation(for: conversationID) else { continue }
            seen.insert(conversationID)
            rows.append([
                "id": conversationID.uuidString,
                "title": conversation.title,
                "updatedAt": ISO.string(from: conversation.updatedAt),
                "messages": conversation.messages.count,
                "archivedCount": store.archivedMessages(for: conversationID).count,
                "matchedIn": "semantic",
                "score": Double(hit.score),
                "snippet": hit.snippet,
            ])
        }
        return ["query": query, "mode": "semantic", "count": rows.count, "hits": rows]
    }

    /// 删除会话（E2E 收尾清掉测试遗留；历史列表的批量删除同一个实现）。
    /// **写操作必须走 UI 持有的那份 store**（[[AGENTS]] 端点扩展模式）：用新实例删只会
    /// 删掉盘上的文件，正在显示的列表还留着那一行，"删除"看起来没生效。
    @MainActor
    static func conversationIDs(_ body: [String: Any]) -> Set<UUID> {
        var raw: [String] = []
        if let single = body["id"] as? String { raw.append(single) }
        if let many = body["ids"] as? [String] { raw.append(contentsOf: many) }
        return Set(raw.compactMap { UUID(uuidString: $0) })
    }

    @MainActor
    static func purgeConversations(_ body: [String: Any]) -> [String: Any] {
        let ids = conversationIDs(body)
        guard !ids.isEmpty else { return ["error": "pass id or ids (UUID strings)"] }
        let store = AgentScheduler.shared.deliveryTarget?.conversationStore
            ?? AppState.live?.conversationStore ?? ConversationStore()
        // 回收站项不在活跃列表里——不能走 deleteConversations 的 known 交集过滤。
        store.delete(ids)
        return ["ok": true, "purged": ids.count]
    }

    @MainActor
    static func listTrashedConversations() -> [String: Any] {
        let store = AppState.live?.conversationStore ?? ConversationStore()
        let iso = ISO8601DateFormatter()
        return ["trash": store.trashed().map { conv in
            ["id": conv.id.uuidString, "title": conv.title,
             "messages": conv.messages.count,
             "deletedAt": conv.deletedAt.map { iso.string(from: $0) } ?? ""] as [String: Any]
        }]
    }

    @MainActor
    static func trashConversations(_ body: [String: Any]) -> [String: Any] {
        let ids = conversationIDs(body)
        guard !ids.isEmpty else { return ["error": "pass id or ids (UUID strings)"] }
        let store = AgentScheduler.shared.deliveryTarget?.conversationStore
            ?? AppState.live?.conversationStore ?? ConversationStore()
        store.trash(ids)
        return ["ok": true, "trashed": ids.count]
    }

    @MainActor
    static func restoreConversations(_ body: [String: Any]) -> [String: Any] {
        let ids = conversationIDs(body)
        guard !ids.isEmpty else { return ["error": "pass id or ids (UUID strings)"] }
        let store = AgentScheduler.shared.deliveryTarget?.conversationStore
            ?? AppState.live?.conversationStore ?? ConversationStore()
        store.restore(ids)
        return ["ok": true, "restored": ids.count]
    }

    static func deleteConversations(_ body: [String: Any]) -> [String: Any] {
        var raw: [String] = []
        if let single = body["id"] as? String { raw.append(single) }
        if let many = body["ids"] as? [String] { raw.append(contentsOf: many) }
        let ids = Set(raw.compactMap { UUID(uuidString: $0) })
        guard !ids.isEmpty else { return ["error": "pass id or ids (UUID strings)"] }

        // 活会话（面板开着）走它；否则用 AppState 里那份——**和 UI 显示的是同一个对象**，
        // 删完列表立刻少一行。都没有（无头启动）才退回读盘的新实例。
        let live = AgentScheduler.shared.deliveryTarget
        let store = live?.conversationStore ?? AppState.live?.conversationStore ?? ConversationStore()
        let known = Set(store.conversations.map { $0.id })
        let hit = ids.intersection(known)
        store.delete(hit)
        var result: [String: Any] = ["ok": true, "deleted": hit.map { $0.uuidString }.sorted(),
                                     "missing": ids.subtracting(known).map { $0.uuidString }.sorted(),
                                     "scope": live != nil ? "live" : (AppState.live != nil ? "app" : "saved")]
        // 删掉的是**正在面板里显示的**那个会话时，把面板重置回初始空态——
        // 此前只删存储侧，面板残留已删消息且下一回合落盘会把文件写回复活。
        if let live, let liveID = live.conversationId, hit.contains(liveID) {
            live.handleConversationsDeleted(hit)
            result["liveConversationDeleted"] = true
        }
        return result
    }

    /// Token 使用统计（面板的统计页与这里共用 `UsageStats` 派生，同一份会话数据）。
    /// `days=N` 时附带最近 N 天的逐日序列（画图/对账用）。
    @MainActor
    static func usageStats(days: Int?) -> [String: Any] {
        // 查询用**读盘的新实例**（与 /conversations/search、/agent/trace 同一约定）。
        let store = AppState.live?.conversationStore ?? ConversationStore()
        let preference = AppState.live?.aiPreference
        let stats = UsageStats.derive(from: store.conversations,
                                      price: { preference?.usagePrice(for: $0) })
        var payload: [String: Any] = [
            "totalTokens": stats.totalTokens,
            "promptTokens": stats.promptTokens,
            "completionTokens": stats.completionTokens,
            "cachedPromptTokens": stats.cachedPromptTokens,
            "cacheHitRate": stats.cacheHitRate,
            "bypassTokens": stats.bypassTokens,
            "turns": stats.turns,
            "conversations": stats.conversations,
            "peakDayTokens": stats.peakDayTokens,
            "longestConversationSeconds": (stats.longestConversation * 10).rounded() / 10,
            "currentStreak": stats.currentStreak,
            "longestStreak": stats.longestStreak,
            "unpricedTokens": stats.unpricedTokens,
            "models": stats.models.map { model -> [String: Any] in
                ["model": model.id,
                 "tokens": model.tokens,
                 "promptTokens": model.promptTokens,
                 "completionTokens": model.completionTokens,
                 "cachedTokens": model.cachedTokens,
                 "cacheHitRate": model.cacheHitRate,
                 "cost": model.cost as Any]
            },
        ]
        payload["cost"] = stats.cost as Any
        if let peak = stats.peakDay {
            payload["peakDay"] = ISO.string(from: peak)
        }
        if let days, days > 0 {
            payload["days"] = stats.recentDays(min(days, 366)).map { day -> [String: Any] in
                ["date": ISO.string(from: day.id), "tokens": day.tokens, "turns": day.turns,
                 "byModel": day.byModel]
            }
        }
        return payload
    }

    /// 存储健康（v0.8.80 批 6）：按域体量 + 保留策略 + 当前打开的会话（清理保护）。
    static func storageReport() -> [String: Any] {
        let domains = StorageMaintenance.scan()
        return [
            "ok": true,
            "totalBytes": domains.reduce(0) { $0 + $1.bytes },
            "conversationDays": StorageMaintenance.retentionDays(for: "conversations"),
            "archiveDays": StorageMaintenance.retentionDays(for: "archives"),
            "translationCacheBudgetBytes": StorageMaintenance.translationCacheBudgetBytes,
            "domains": domains.map { domain -> [String: Any] in
                ["id": domain.id, "title": domain.title, "bytes": domain.bytes,
                 "count": domain.count, "clearable": domain.clearable]
            },
        ]
    }

    /// 冻结窗格诊断动作（v0.9.30 ⑦-1）：通过活动 Viewer 的闭包走真实的排序/
    /// 筛选/编辑/保存状态路径；仅供自动化取证，不注册为 Agent 工具。
    static func spreadsheetPanesAction(body: [String: Any]) -> [String: Any] {
        guard let rawPath = Self.string(body, "path"), !rawPath.isEmpty else {
            return ["ok": false, "error": "path required"]
        }
        let url = URL(fileURLWithPath: (rawPath as NSString).expandingTildeInPath).standardizedFileURL
        let sheetIndex = (body["sheet"] as? NSNumber)?.intValue
            ?? Int((body["sheet"] as? String) ?? "") ?? 1
        guard let model = SpreadsheetPaneRegistry.shared.model(path: url.path, sheet: sheetIndex) else {
            return ["ok": false, "error": "viewer not open for this file and sheet"]
        }
        guard let action = Self.string(body, "action"), !action.isEmpty else {
            return ["ok": false, "error": "action required"]
        }
        switch action {
        case "sort":
            let rawColumn = body["column"]
            let column: Int?
            if rawColumn == nil || rawColumn is NSNull {
                column = nil
            } else if let number = rawColumn as? NSNumber {
                column = number.intValue
            } else if let text = rawColumn as? String {
                column = text.isEmpty ? nil : Int(text)
            } else {
                return ["ok": false, "error": "invalid column"]
            }
            let ascending = (body["ascending"] as? NSNumber)?.boolValue ?? true
            guard model.diagnoseSort(column: column, ascending: ascending) else {
                return ["ok": false, "error": "viewer diagnostic handler unavailable"]
            }
            return ["ok": true, "action": action, "column": column.map { $0 as Any } ?? NSNull(),
                    "ascending": ascending]
        case "filter":
            let text = Self.string(body, "text") ?? ""
            guard model.diagnoseFilter(text) else {
                return ["ok": false, "error": "viewer diagnostic handler unavailable"]
            }
            return ["ok": true, "action": action, "text": text]
        case "edit":
            guard let row = (body["row"] as? NSNumber)?.intValue,
                  let col = (body["col"] as? NSNumber)?.intValue else {
                return ["ok": false, "error": "row and col required"]
            }
            let value = Self.string(body, "value") ?? ""
            guard model.diagnoseCommitEdit(row: row, col: col, value: value) else {
                return ["ok": false, "error": "viewer diagnostic handler unavailable"]
            }
            return ["ok": true, "action": action, "row": row, "col": col]
        case "save":
            guard model.diagnoseSave() else {
                return ["ok": false, "error": "viewer diagnostic handler unavailable"]
            }
            return ["ok": true, "action": action]
        default:
            return ["ok": false, "error": "unknown action: \(action)"]
        }
    }

    /// 表格四区冻结窗格诊断（v0.9.30 ⑦-1）：读取活动 Viewer 的同一布局模型；
    /// 可选注入视口/合成滚动偏移供 E2E 断言固定区几何与可见原始 CellRef。
    static func spreadsheetPanes(path: String, sheetIndex: Int,
                                 scrollX: Double?, scrollY: Double?,
                                 viewportWidth: Double?, viewportHeight: Double?,
                                 hitX: Double? = nil, hitY: Double? = nil,
                                 liveScroll: Bool) -> [String: Any] {
        guard !path.isEmpty else { return ["ok": false, "error": "path required"] }
        let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath).standardizedFileURL
        guard FileManager.default.fileExists(atPath: url.path) else {
            return ["ok": false, "error": "file not found"]
        }
        guard let model = SpreadsheetPaneRegistry.shared.model(path: url.path, sheet: sheetIndex) else {
            return ["ok": false, "error": "viewer not open for this file and sheet",
                    "path": url.path, "sheet": sheetIndex]
        }
        if liveScroll { model.clearDiagnosticScrollOverride() }
        if let w = viewportWidth, let h = viewportHeight, w.isFinite, h.isFinite {
            model.setViewport(.init(width: max(0, w), height: max(0, h)))
        }
        if let x = scrollX ?? scrollY, x.isFinite {
            let nx = scrollX ?? model.scrollX
            let ny = scrollY ?? model.scrollY
            if nx.isFinite, ny.isFinite {
                model.injectScroll(x: nx, y: ny)
            }
        }
        return model.snapshot(hitX: hitX, hitY: hitY)
    }

    /// 隐私面板权限规则的只读快照（v0.8.6）：读写分离惯例——查询用新实例
    /// 读盘即可；矩阵写路径走 UI。
    static func spreadsheetRead(path: String, sheetIndex: Int,
                                        maxRows: Int, maxCols: Int) -> [String: Any] {
        guard !path.isEmpty else { return ["error": "path required"] }
        let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        guard FileManager.default.fileExists(atPath: url.path) else {
            return ["error": "file not found"]
        }
        let ext = url.pathExtension.lowercased()
        let sheet: SpreadsheetReader.Sheet?
        switch ext {
        case "xlsx":
            sheet = SpreadsheetReader.readXLSX(from: url, sheetIndex: sheetIndex,
                                               maxRows: max(1, maxRows),
                                               maxCols: max(1, maxCols))
        case "csv", "tsv", "txt":
            sheet = SpreadsheetReader.readCSV(from: url, maxRows: max(1, maxRows),
                                              maxCols: max(1, maxCols))
        default:
            return ["error": "unsupported table type .\(ext)"]
        }
        guard let sheet else { return ["error": "could not read table"] }
        let formulas = sheet.formulas.mapValues { $0.text }
        let shared = sheet.formulas.values.filter(\.shared).count
        let array = sheet.formulas.values.filter(\.array).count
        let calc = sheet.calcSettings
        let formulaSummary = SpreadsheetFormulaCore.summarize(
            formulaCount: sheet.formulas.count, sharedCount: shared,
            arrayCount: array, calc: calc)
        return ["ok": true, "name": sheet.name, "rows": sheet.rows,
                "displayRows": sheet.displayRows ?? sheet.rows,
                "hasDisplay": sheet.displayRows != nil,
                "date1904": sheet.date1904,
                "formulas": formulas,
                "calcSettings": [
                    "hasCalcPr": calc.hasCalcPr,
                    "fullCalcOnLoad": calc.fullCalcOnLoad,
                    "calcMode": calc.calcMode.map { $0 as Any } ?? NSNull(),
                    "calcId": calc.calcId.map { $0 as Any } ?? NSNull(),
                ],
                "formulaSummary": [
                    "formulaCount": formulaSummary.formulaCount,
                    "sharedCount": formulaSummary.sharedCount,
                    "arrayCount": formulaSummary.arrayCount,
                    "cachedDisplayCount": formulaSummary.cachedDisplayCount,
                    "status": formulaSummary.status.rawValue,
                    "recalcOnOpen": formulaSummary.recalcOnOpen,
                ]]
    }

    // MARK: - DOCX 内嵌图片（v0.9.19 ⑦-2）

    static func docxImages(path: String) -> [String: Any] {
        let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        guard FileManager.default.fileExists(atPath: url.path) else {
            return ["ok": false, "error": "file not found"]
        }
        let images = DocxImageReplacer.list(from: url)
        return ["ok": true, "count": images.count,
                "images": images.enumerated().map { offset, image -> [String: Any] in
                    ["index": offset + 1, "name": image.name,
                     "alt": image.altText.map { $0 as Any } ?? NSNull(),
                     "media": image.mediaPath, "inline": image.isInline,
                     "width": image.pixelWidth, "height": image.pixelHeight]
                }]
    }

    /// 调试口：把查看器的图片感知 HTML 输出出来（E2E 断言 `<img>` 数量）。
    static func docxPreviewHTML(path: String) -> [String: Any] {
        let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        guard FileManager.default.fileExists(atPath: url.path) else {
            return ["ok": false, "error": "file not found"]
        }
        guard let rendered = DocxImageRenderer.render(file: url) else {
            return ["ok": false, "error": "no inline images"]
        }
        try? FileManager.default.removeItem(at: rendered.tempDir)
        return ["ok": true, "images": rendered.imageCount, "html": rendered.html]
    }

    static func docxReplaceImage(body: [String: Any]) -> [String: Any] {
        guard let path = Self.string(body, "path"), !path.isEmpty,
              let imagePath = Self.string(body, "imagePath"), !imagePath.isEmpty,
              let output = Self.string(body, "output"), !output.isEmpty else {
            return ["ok": false, "error": "path, imagePath and output are required"]
        }
        let index = (body["index"] as? NSNumber)?.intValue
            ?? Int((body["index"] as? String) ?? "") ?? 1
        let source = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        let image = URL(fileURLWithPath: (imagePath as NSString).expandingTildeInPath)
        let destination = URL(fileURLWithPath: (output as NSString).expandingTildeInPath)
        do {
            let result = try DocxImageReplacer.replace(from: source, image: image,
                                                       index: index, to: destination)
            return ["ok": true, "output": destination.path,
                    "media": result.mediaPath, "overwrote": result.overwroteMedia,
                    "images": result.images.count]
        } catch {
            return ["ok": false, "error": error.localizedDescription]
        }
    }

    /// 结构只读（v0.9.19 ⑦-1）：空结构 = 全默认。
    static func spreadsheetStructureRead(path: String, sheetIndex: Int) -> [String: Any] {
        guard !path.isEmpty else { return ["ok": false, "error": "path required"] }
        let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        guard FileManager.default.fileExists(atPath: url.path) else {
            return ["ok": false, "error": "file not found"]
        }
        let structure = SpreadsheetReader.readStructure(from: url, sheetIndex: sheetIndex)
        return ["ok": true, "structure": Self.structureJSON(structure)]
    }

    /// 结构写回（v0.9.19 ⑦-1）：不传 outPath = 原地写并留 .bak。
    static func spreadsheetStructureApply(body: [String: Any]) -> [String: Any] {
        guard let path = Self.string(body, "path"), !path.isEmpty else {
            return ["ok": false, "error": "path required"]
        }
        let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        guard FileManager.default.fileExists(atPath: url.path) else {
            return ["ok": false, "error": "file not found"]
        }
        let sheetIndex = (body["sheet"] as? NSNumber)?.intValue
            ?? Int((body["sheet"] as? String) ?? "") ?? 1
        let parsed = Self.structureEdits(body["edits"])
        if let error = parsed.error {
            return ["ok": false, "error": error]
        }
        let output: URL? = (Self.string(body, "outPath")).map {
            URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath)
        }
        do {
            let outcome = try SpreadsheetXLSXWriter.updateStructure(
                file: url, sheetIndex: sheetIndex, edits: parsed.edits, output: output)
            let readBack = SpreadsheetReader.readStructure(from: outcome.outputURL,
                                                           sheetIndex: sheetIndex)
            return ["ok": true, "output": outcome.outputURL.path,
                    "edits": parsed.edits.count,
                    "structure": Self.structureJSON(readBack ?? outcome.structure)]
        } catch {
            return ["ok": false, "error": error.localizedDescription]
        }
    }

    static func structureJSON(_ structure: SpreadsheetStructureCore.Structure?) -> [String: Any] {
        let value = structure ?? SpreadsheetStructureCore.Structure()
        var heights: [String: Double] = [:]
        for (row, height) in value.rowHeights { heights[String(row)] = height }
        return [
            "merges": value.merges.map { merge -> [String: Any] in
                ["ref": merge.ref, "firstRow": merge.firstRow, "firstCol": merge.firstCol,
                 "lastRow": merge.lastRow, "lastCol": merge.lastCol]
            },
            "columns": value.columns.map { column -> [String: Any] in
                ["index": column.index,
                 "width": column.width.map { $0 as Any } ?? NSNull(),
                 "hidden": column.hidden]
            },
            "frozenRows": value.frozenRows,
            "frozenColumns": value.frozenColumns,
            "rowHeights": heights,
            "hyperlinks": value.hyperlinks.map { link -> [String: Any] in
                ["ref": link.ref, "target": link.target,
                 "tooltip": link.tooltip.map { $0 as Any } ?? NSNull(),
                 "internal": link.internalLink]
            },
        ]
    }

    private static func structureEdits(_ raw: Any?)
        -> (edits: [SpreadsheetStructureCore.Edit], error: String?) {
        guard let rows = raw as? [[String: Any]], !rows.isEmpty else {
            return ([], "edits must be a non-empty array")
        }
        func integer(_ key: String, _ row: [String: Any]) -> Int? {
            if let n = row[key] as? NSNumber { return n.intValue }
            if let s = row[key] as? String { return Int(s) }
            return nil
        }
        func number(_ key: String, _ row: [String: Any]) -> Double? {
            if let n = row[key] as? NSNumber { return n.doubleValue }
            if let s = row[key] as? String { return Double(s) }
            return nil
        }
        var edits: [SpreadsheetStructureCore.Edit] = []
        for row in rows {
            guard let op = (row["op"] as? String)?.lowercased() else {
                return ([], "every edit needs an op")
            }
            switch op {
            case "merge":
                guard let firstRow = integer("firstRow", row), let firstCol = integer("firstCol", row),
                      let lastRow = integer("lastRow", row), let lastCol = integer("lastCol", row) else {
                    return ([], "merge needs firstRow/firstCol/lastRow/lastCol")
                }
                edits.append(.setMerge(firstRow: firstRow, firstCol: firstCol,
                                       lastRow: lastRow, lastCol: lastCol))
            case "unmerge":
                guard let r = integer("row", row), let c = integer("col", row) else {
                    return ([], "unmerge needs row/col")
                }
                edits.append(.unmerge(row: r, col: c))
            case "columnwidth":
                guard let index = integer("index", row) else {
                    return ([], "columnWidth needs index")
                }
                let width: Double? = row["width"] is NSNull ? nil
                    : (number("width", row) ?? -1)
                if !(row["width"] is NSNull), width == nil || width! < 0 {
                    return ([], "columnWidth needs width (number or null)")
                }
                edits.append(.setColumnWidth(index: index, width: width))
            case "rowheight":
                guard let r = integer("row", row) else {
                    return ([], "rowHeight needs row")
                }
                let height: Double? = row["height"] is NSNull ? nil
                    : (number("height", row) ?? -1)
                if !(row["height"] is NSNull), height == nil || height! < 0 {
                    return ([], "rowHeight needs height (number or null)")
                }
                edits.append(.setRowHeight(row: r, height: height))
            case "freeze":
                edits.append(.setFreeze(rows: max(0, integer("rows", row) ?? 0),
                                        columns: max(0, integer("columns", row) ?? 0)))
            case "hyperlink":
                guard let ref = row["ref"] as? String, !ref.isEmpty,
                      let target = row["target"] as? String, !target.isEmpty else {
                    return ([], "hyperlink needs ref and target")
                }
                edits.append(.addHyperlink(ref: ref, target: target,
                                           tooltip: row["tooltip"] as? String))
            case "removehyperlink":
                guard let ref = row["ref"] as? String, !ref.isEmpty else {
                    return ([], "removeHyperlink needs ref")
                }
                edits.append(.removeHyperlink(ref: ref))
            default:
                return ([], "unknown structure op '\(op)'")
            }
        }
        return (edits, nil)
    }

    static func permissionRules() -> [String: Any] {
        // 共享实例（v0.8.80）：此前每次现建一个 PermissionStore——DiskStore 是防抖
        // 异步写，刚改的规则在桥里读不到（500ms 内为旧值）。与锁弹层/矩阵同源。
        let store = AppState.live?.privacy.permissionStore ?? PermissionStore()
        let rules = store.rules.map { rule -> [String: Any] in
            ["host": rule.host, "type": rule.type.rawValue,
             "decision": rule.decision.rawValue]
        }
        let matrix = PermissionMatrix.build(from: store.rules).map { row -> [String: Any] in
            ["host": row.host,
             "decisions": Dictionary(uniqueKeysWithValues: row.decisions.map { ($0.key.rawValue, $0.value.rawValue) })]
        }
        return ["rules": rules, "matrix": matrix, "popupBlocks": store.popupBlocks]
    }

    static func suggest(query: String) throws -> [String: Any] {
        guard let app = AppState.live else { return ["error": "app state not ready"] }
        let model = AddressSuggestionsModel()
        // 切换到标签（v0.8.6）：与 UI 同源——活动窗口的打开标签。
        if let tm = TabSessionCoordinator.shared.activeTabManager {
            model.openTabs = tm.tabs.compactMap { tab in
                let url = tab.browser.existingWebView?.url?.absoluteString ?? tab.urlString
                guard !url.isEmpty, !tab.isOnNewTabPage else { return nil }
                return AddressSuggestionsModel.OpenTabInfo(
                    id: tab.id,
                    title: tab.displayTitle.isEmpty ? url : tab.displayTitle,
                    url: url)
            }
        }
        // build() 带 100ms 防抖（击键路径专用）——桥同步读会拿到空数组。
        // openTabs 必须显式传参——buildImmediate 的参数默认值是 []，走默认
        // 会绕过刚赋的属性（首测就被它坑：属性喂了、建议里仍然没有切换项）。
        model.buildImmediate(query: query, settings: app.settings,
                             bookmarks: app.bookmarkStore, history: app.historyStore,
                             openTabs: model.openTabs)
        return ["suggestions": model.suggestions.map { s -> [String: Any] in
            ["kind": s.kind.rawValue, "title": s.title, "url": s.url]
        }]
    }

    /// Adds a bookmark (test seed for suggestion ranking). Write goes through
    /// the live AppState store.
    static func addBookmark(title: String, url: String) throws -> [String: Any] {
        guard let app = AppState.live, !url.isEmpty else { return ["error": "missing url"] }
        app.bookmarkStore.add(title: title.isEmpty ? url : title, url: url)
        return ["ok": true, "count": app.bookmarkStore.leafEntries.count]
    }

    /// 编辑书签（桥测试/自动化用）：只改传入的字段，store 负责盖 LWW 戳。
    static func updateBookmark(id: UUID, title: String?,
                                       url: String?, tags: [String]?) -> [String: Any] {
        guard let app = AppState.live else { return ["error": "app state not ready"] }
        guard var node = app.bookmarkStore.find(id: id) else {
            return ["error": "no such bookmark"]
        }
        if let title, !title.isEmpty { node.title = title }
        if let url, !url.isEmpty { node.url = url }
        if let tags { node.tags = tags }
        app.bookmarkStore.update(node)
        return ["ok": true, "id": id.uuidString,
                "updatedAt": (app.bookmarkStore.find(id: id)?.updatedAt ?? Date())
                    .timeIntervalSince1970]
    }

    /// Removes a bookmark by URL (test cleanup). Live store — write-safe.
    static func removeBookmark(id: UUID) throws -> [String: Any] {
        guard let app = AppState.live else { return ["error": "app state not ready"] }
        guard app.bookmarkStore.remove(id: id) else {
            return ["error": "no such bookmark"]
        }
        return ["ok": true]
    }

    static func removeBookmark(url: String) throws -> [String: Any] {
        guard let app = AppState.live, !url.isEmpty else { return ["error": "missing url"] }
        guard let bookmark = app.bookmarkStore.find(url: url) else {
            return ["error": "no such bookmark"]
        }
        app.bookmarkStore.remove(bookmark)
        return ["ok": true]
    }

    /// 书签导入（去重向导的程序化孪生，Netscape HTML 格式）：`html` 或
    /// `path` 二选一；`dryRun` 只回计划（向导同款统计 + 重复样例）；
    /// 落库时 `strategy` = skipDuplicates（默认，只进全新条目）/ keepAll。
    /// 面板向导走同一套 BookmarkImportDedupe 逻辑。
    static func importBookmarksBridge(
        html: String?, path: String?, strategy: String, dryRun: Bool
    ) throws -> [String: Any] {
        guard let app = AppState.live else { return ["error": "app state not ready"] }
        var source = html
        if source == nil, let path, !path.isEmpty {
            source = try? String(contentsOfFile: path, encoding: .utf8)
        }
        guard let text = source, !text.isEmpty else { return ["error": "missing html or path"] }
        let parsed = BookmarkImportService.parseHTMLBookmarks(text)
        guard !parsed.isEmpty else { return ["error": "no bookmarks parsed"] }
        let plan = BookmarkImportDedupe.plan(incoming: parsed,
                                             existingURLs: app.bookmarkStore.importedURLSet())
        var payload: [String: Any] = [
            "ok": true,
            "dryRun": dryRun,
            "total": plan.total,
            "fresh": plan.fresh,
            "existingDuplicates": plan.existingDuplicates.count,
            "innerDuplicates": plan.innerDuplicates.count,
        ]
        if dryRun {
            payload["sample"] = (plan.existingDuplicates + plan.innerDuplicates).prefix(20).map {
                ["title": $0.title, "url": $0.url, "kind": $0.kind.rawValue]
            }
            payload["freshSample"] = Array(plan.filtered.flatMap { $0.flattened().map(\.0) }
                .filter { $0.isLeaf }.prefix(20).map { ["title": $0.title, "url": $0.url ?? ""] })
        } else {
            let toImport = strategy == "keepAll" ? parsed : plan.filtered
            app.bookmarkStore.saveImported(toImport)
            payload["imported"] = BookmarkImportDedupe.leafCount(toImport)
        }
        return payload
    }

    // MARK: Pins / reading list / search history

    static func setPin(index: Int?, pinned: Bool?) throws -> [String: Any] {
        guard let tab = shared.resolveIndex(index) else { return ["error": "no such tab"] }
        tab.isPinned = pinned ?? !tab.isPinned
        return ["ok": true, "index": index ?? -1, "pinned": tab.isPinned]
    }

    /// 挂起/恢复一个标签（v0.9.19 ①-1）：恢复安全性的定向 E2E 需要可重复
    /// 触发的挂起→恢复循环——此前只能等 60s 巡检或制造内存压力。
    /// 选中标签拒绝挂起（会把可见页面 blank 掉，用户会看到闪白）。
    // MARK: Markdown 工作台（v0.9.20 ⑦-3）

    private static func markdownContent(_ body: [String: Any]) -> String? {
        if let path = Self.string(body, "path"), !path.isEmpty {
            let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
            return MarkdownDocumentIO.load(url)
        }
        // 正文不走 Self.string（它会裁掉首尾空白）：结尾换行、行首缩进都是内容——
        // v0.9.20 这里把结尾换行裁掉了，同一份文件按 content 与按 path 统计的行数差一。
        return body["content"] as? String
    }

    static func markdownFind(_ body: [String: Any]) throws -> [String: Any] {
        guard let text = Self.markdownContent(body) else {
            return ["error": "path or content required"]
        }
        let found = MarkdownEditCore.matches(
            text: text, query: Self.string(body, "query") ?? "",
            caseSensitive: body["caseSensitive"] as? Bool ?? false,
            wholeWord: body["wholeWord"] as? Bool ?? false)
        return ["ok": true, "count": found.count,
                "matches": found.prefix(200).map {
                    ["offset": $0.offset, "length": $0.length, "line": $0.line]
                }]
    }

    static func markdownReplace(_ body: [String: Any]) throws -> [String: Any] {
        guard let path = Self.string(body, "path"), !path.isEmpty else {
            return ["error": "path required (replace writes the file)"]
        }
        let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        guard let text = MarkdownDocumentIO.load(url) else {
            return ["error": "could not read \(url.path)"]
        }
        let (out, count) = MarkdownEditCore.replacingAll(
            text: text, query: Self.string(body, "query") ?? "",
            replacement: Self.string(body, "replacement") ?? "",
            caseSensitive: body["caseSensitive"] as? Bool ?? false,
            wholeWord: body["wholeWord"] as? Bool ?? false)
        guard count > 0 else { return ["ok": true, "count": 0] }
        guard MarkdownDocumentIO.save(out, to: url) else {
            return ["error": "could not write \(url.path)"]
        }
        return ["ok": true, "count": count, "path": url.path,
                "backup": url.appendingPathExtension("bak").path]
    }

    static func markdownStats(_ body: [String: Any]) throws -> [String: Any] {
        guard let text = Self.markdownContent(body) else {
            return ["error": "path or content required"]
        }
        let stats = MarkdownEditCore.stats(text)
        return ["ok": true, "words": stats.words, "characters": stats.characters,
                "lines": stats.lines]
    }

    /// 幻灯片结构（v0.9.20 ⑦-1）：桥口径 1 起。
    static func presentationStructure(_ body: [String: Any]) throws -> [String: Any] {
        guard let path = Self.string(body, "path") else { return ["error": "path required"] }
        guard let output = Self.string(body, "output") else { return ["error": "output required"] }
        guard let opRaw = Self.string(body, "op") else { return ["error": "op required"] }
        let indexes = ((body["slides"] as? [Any]) ?? []).compactMap { ($0 as? NSNumber)?.intValue }
        func slideIndex(_ value: Int?) -> Int? { value.map { max(0, $0 - 1) } }
        let op: PresentationSlideStructure.Op
        switch opRaw {
        case "reorder":
            guard let from = slideIndex(indexes.first),
                  let to = slideIndex(indexes.dropFirst().first) else {
                return ["error": "reorder needs slides: [from, to] (1-based)"]
            }
            op = .reorder(from: from, to: to)
        case "duplicate":
            guard let index = slideIndex(indexes.first) else { return ["error": "slides: [index]"] }
            op = .duplicate(index)
        case "delete":
            guard let index = slideIndex(indexes.first) else { return ["error": "slides: [index]"] }
            op = .delete(index)
        case "hide":
            guard let index = slideIndex(indexes.first) else { return ["error": "slides: [index]"] }
            op = .hide(index)
        case "show":
            guard let index = slideIndex(indexes.first) else { return ["error": "slides: [index]"] }
            op = .show(index)
        default:
            return ["error": "op must be reorder | duplicate | delete | hide | show"]
        }
        do {
            let result = try PresentationSlideStructure.perform(
                op, source: URL(fileURLWithPath: path), output: URL(fileURLWithPath: output))
            return ["ok": true, "slides": result.slides,
                    "entries": result.entries.map { ["path": $0.path, "hidden": $0.hidden] }]
        } catch let error as PresentationSlideStructure.StructureError {
            return ["error": error.localizedDescription]
        } catch {
            return ["error": error.localizedDescription]
        }
    }

    // MARK: PDF 安全（v0.9.20 ⑦-2）

    static func pdfRedact(_ body: [String: Any]) async throws -> [String: Any] {
        guard let model = PDFWorkbenchRegistry.shared.model else {
            return ["error": "no PDF workbench is open"]
        }
        guard let page = (body["page"] as? NSNumber)?.intValue, page >= 1,
              let rects = body["rects"] as? [[Any]],
              let output = Self.string(body, "output"), !output.isEmpty else {
            return ["error": "page (1-based), rects [[x,y,w,h]…] and output required"]
        }
        let doubles: [[Double]] = rects.map { row in row.compactMap { ($0 as? NSNumber)?.doubleValue } }
        let count = model.redactRegions(pageIndex: page - 1, rects: doubles,
                                        to: URL(fileURLWithPath: output))
        guard let count else { return ["ok": false, "error": "redaction failed or refused"] }
        return ["ok": true, "pages": count]
    }

    static func pdfWatermark(_ body: [String: Any]) throws -> [String: Any] {
        guard let model = PDFWorkbenchRegistry.shared.model else {
            return ["error": "no PDF workbench is open"]
        }
        guard let text = Self.string(body, "text"), !text.isEmpty,
              let output = Self.string(body, "output"), !output.isEmpty else {
            return ["error": "text and output required"]
        }
        let opacity = (body["opacity"] as? NSNumber)?.doubleValue ?? 0.25
        let angle = (body["angle"] as? NSNumber)?.doubleValue ?? 30
        let fontSize = CGFloat((body["fontSize"] as? NSNumber)?.doubleValue ?? 28)
        let pages = (body["pages"] as? [Any])?.compactMap { ($0 as? NSNumber)?.intValue }
        let count = model.watermark(text: text, opacity: opacity, angle: angle,
                                    fontSize: fontSize, pages: pages?.map { $0 - 1 },
                                    to: URL(fileURLWithPath: output))
        guard let count else { return ["ok": false, "error": "watermark failed or refused"] }
        return ["ok": true, "pages": count]
    }

    static func pdfEncrypt(_ body: [String: Any]) throws -> [String: Any] {
        guard let model = PDFWorkbenchRegistry.shared.model else {
            return ["error": "no PDF workbench is open"]
        }
        guard body["confirm"] as? Bool == true else {
            return ["error": "confirm required (encryption is hard to undo)"]
        }
        guard let password = Self.string(body, "password"), password.count >= 4 else {
            return ["error": "password required (at least 4 characters)"]
        }
        guard let output = Self.string(body, "output"), !output.isEmpty else {
            return ["error": "output required"]
        }
        guard model.encrypt(userPassword: password, to: URL(fileURLWithPath: output)) else {
            return ["ok": false, "error": "encryption failed or refused"]
        }
        return ["ok": true]
    }

    /// 计划模式与待批计划（v0.9.20 ②-1；不返回提示词/页面正文）。
    static func agentPlanState() -> [String: Any] {
        guard let session = resolveSession(nil) else {
            return ["error": "no live agent session"]
        }
        var payload: [String: Any] = [
            "ok": true,
            "mode": session.planMode,
            "once": session.planModeOnce,
            "blocked": session.planBlockedNow,
        ]
        if let plan = session.pendingPlan {
            payload["pending"] = [
                "title": plan.title,
                "steps": plan.steps.map { ["summary": $0.summary, "detail": $0.detail ?? ""] },
                "notes": plan.notes ?? "",
                "createdAt": ISO.string(from: plan.createdAt),
                "ageSeconds": Int(Date().timeIntervalSince(plan.createdAt)),
            ]
        } else {
            payload["pending"] = NSNull()
        }
        return payload
    }

    /// 选中标签的子框架清单（v0.9.20 ③-1，与 listFrames 同口径）。
    static func framesState() -> [String: Any] {
        guard let manager = TabSessionCoordinator.shared.activeTabManager,
              let tab = manager.selectedTab else { return ["error": "no active tab"] }
        let top = tab.browser.webView.url?.absoluteString ?? ""
        let rows = tab.browser.frames.enumerated().map { index, entry -> [String: Any] in
            [
                "index": index,
                "url": entry.url.absoluteString,
                "sameOrigin": FrameRegistryCore.sameOrigin(entry.url.absoluteString, top),
                "declared": tab.browser.frameProtocols.contains { $0.url == entry.url },
            ]
        }
        return ["ok": true, "count": rows.count, "frames": rows]
    }

    static func tabsSuspend(body: [String: Any]) throws -> [String: Any] {
        guard let manager = TabSessionCoordinator.shared.activeTabManager else {
            return ["error": "no active window"]
        }
        let action = (Self.string(body, "action") ?? "suspend").lowercased()
        let tab: Tab?
        if let raw = Self.string(body, "id"), let id = UUID(uuidString: raw) {
            tab = manager.tabs.first { $0.id == id }
        } else {
            tab = shared.resolveIndex(body["index"] as? Int)
        }
        guard let tab else { return ["error": "no such tab"] }
        switch action {
        case "suspend":
            guard tab.id != manager.selectedTab?.id else {
                return ["error": "cannot suspend the selected tab"]
            }
            guard !tab.isSuspended else {
                return ["ok": true, "id": tab.id.uuidString, "suspended": true,
                        "note": "already suspended"]
            }
            manager.suspend(tab)
        case "unsuspend":
            manager.unsuspend(tab)
        default:
            return ["error": "action must be suspend | unsuspend"]
        }
        return ["ok": true, "id": tab.id.uuidString, "suspended": tab.isSuspended,
                "hasLiveWebView": tab.browser.hasLiveWebView,
                "url": tab.browser.hasLiveWebView
                    ? (tab.browser.webView.url?.absoluteString ?? "") : ""]
    }

    // MARK: - 标签资源中心（v0.8.1）

    static func tabResourceItems(_ manager: TabManager) -> [TabResourceItem] {
        manager.tabs.map { tab in
            let url = tab.browser.existingWebView?.url?.absoluteString ?? tab.urlString
            return TabResourceItem(
                id: tab.id, url: url, title: tab.displayTitle,
                host: URL(string: url)?.host?.lowercased() ?? "",
                isSuspended: tab.isSuspended,
                isPinned: tab.isPinned,
                isIncognito: tab.isIncognito,
                isPlayingAudio: tab.browser.isPlayingAudio,
                groupName: AppState.live?.tabGroupStore.group(for: tab.id)?.name)
        }
    }

    static func tabResources() -> [String: Any] {
        guard let manager = TabSessionCoordinator.shared.activeTabManager else {
            return ["error": "no active window"]
        }
        let items = tabResourceItems(manager)
        let rows = items.map { item -> [String: Any] in
            var row: [String: Any] = [
                "id": item.id.uuidString, "title": item.title, "url": item.url,
                "host": item.host, "suspended": item.isSuspended,
                "pinned": item.isPinned, "incognito": item.isIncognito,
                "audio": item.isPlayingAudio,
            ]
            if let group = item.groupName { row["group"] = group }
            return row
        }
        let duplicates = TabResourcePlan.duplicates(items).map { group -> [String: Any] in
            ["url": group.displayURL, "key": group.keyURL,
             "tabIDs": group.tabIDs.map(\.uuidString)]
        }
        let hosts = TabResourcePlan.hostRows(items).map { row -> [String: Any] in
            ["host": row.host, "count": row.count, "suspended": row.suspended,
             "audio": row.playingAudio, "tabIDs": row.tabIDs.map(\.uuidString)]
        }
        let suspendable = TabResourcePlan.suspendable(
            items, selectedID: manager.selectedTab?.id,
            splitID: manager.splitPartner?.id)
        return ["tabs": rows, "hosts": hosts, "duplicates": duplicates,
                "suspendable": suspendable.count,
                "summary": ["total": items.count,
                            "suspended": items.filter(\.isSuspended).count,
                            "audio": items.filter(\.isPlayingAudio).count]]
    }

    static func tabResourceAction(body: [String: Any]) -> [String: Any] {
        guard let manager = TabSessionCoordinator.shared.activeTabManager else {
            return ["error": "no active window"]
        }
        let action = (Self.string(body, "action") ?? "").lowercased()
        var closed = 0
        switch action {
        case "suspendbackground":
            let before = manager.tabs.filter(\.isSuspended).count
            manager.suspendAllBackgroundTabs()
            let after = manager.tabs.filter(\.isSuspended).count
            return ["ok": true, "newlySuspended": after - before,
                    "suspended": after, "total": manager.tabs.count]
        case "closeduplicates":
            let items = tabResourceItems(manager)
            for group in TabResourcePlan.duplicates(items) {
                let selected = manager.selectedTab?.id
                let keep = selected.flatMap { group.tabIDs.contains($0) ? $0 : nil }
                    ?? group.tabIDs[0]
                closed += closeTabIDs(group.tabIDs.filter { $0 != keep }, in: manager)
            }
            return ["ok": true, "closed": closed, "remaining": manager.tabs.count]
        case "closehost":
            guard let host = Self.string(body, "host")?.lowercased(), !host.isEmpty else {
                return ["error": "missing host"]
            }
            let selected = manager.selectedTab?.id
            let ids = tabResourceItems(manager)
                .filter { $0.host == host && $0.id != selected }
                .map(\.id)
            closed = closeTabIDs(ids, in: manager)
            return ["ok": true, "closed": closed, "host": host,
                    "remaining": manager.tabs.count]
        case "closeothers", "closeleft", "closeright":
            // 标签批量（v0.8.51）：默认以选中标签为目标，`index` 可指定。
            guard let target = Self.index(body) ?? manager.selectedTab.flatMap({ selected in
                manager.tabs.firstIndex(where: { $0.id == selected.id })
            }), manager.tabs.indices.contains(target) else {
                return ["error": "no target tab"]
            }
            let before = manager.tabs.count
            switch action {
            case "closeothers": manager.closeOthers(keeping: target)
            case "closeleft": manager.closeToTheLeft(of: target)
            default: manager.closeToTheRight(of: target)
            }
            return ["ok": true, "closed": before - manager.tabs.count,
                    "remaining": manager.tabs.count, "index": target]
        default:
            return ["error": "action must be suspendBackground | closeDuplicates | closeHost | closeOthers | closeLeft | closeRight"]
        }
    }

    /// 批量纯工具的当前状态（v0.8.51）：逐文件结果 + 进度摘要。
    static func batchToolStatus() -> [String: Any] {
        let store = BatchToolStore.shared
        return [
            "running": store.isRunning,
            "jobId": store.jobID?.uuidString ?? "",
            "progress": store.progress,
            "detail": store.detail,
            "summary": store.summary,
            "results": store.results.map { result -> [String: Any] in
                var out: [String: Any] = ["file": result.file.path, "ok": result.isSuccess]
                if let output = result.output { out["output"] = output.path }
                if let value = result.value { out["value"] = value }
                if let error = result.error { out["error"] = error }
                return out
            },
        ]
    }

    /// 启动批量纯工具（与 Agent 工具共用解析/执行）。
    static func startBatchTool(_ body: [String: Any]) -> [String: Any] {
        switch BatchToolCore.parseRequest(body) {
        case .failure(let error):
            return ["error": error.message]
        case .success(let request):
            guard let job = BatchToolStore.shared.start(action: request.action,
                                                        files: request.files,
                                                        options: request.options) else {
                return ["error": "another batch is already running"]
            }
            return ["ok": true, "jobID": job.uuidString,
                    "action": request.action.rawValue, "files": request.files.count]
        }
    }

    /// 窗口聚焦（v0.8.52 批 3）：按窗口会话 id 前缀激活并设为活动窗口。
    static func windowsFocus(_ body: [String: Any]) -> [String: Any] {
        guard let raw = Self.string(body, "window"),
              let manager = TabWindowMove.resolve(raw) else {
            return ["error": "unknown window (see GET /diag/windows)"]
        }
        TabWindowMove.focus(manager)
        return ["ok": true, "window": TabWindowMove.identifier(manager),
                "tabs": manager.tabs.count, "title": TabWindowMove.displayTitle(manager)]
    }

    /// 跨窗口移动标签（v0.8.52 批 3）：与拖拽/菜单同一条路径。
    static func windowsMoveTab(_ body: [String: Any]) -> [String: Any] {
        guard let toRaw = Self.string(body, "to"),
              let target = TabWindowMove.resolve(toRaw) else {
            return ["error": "to required (target window id)"]
        }
        let source = Self.string(body, "from").flatMap { TabWindowMove.resolve($0) }
            ?? TabSessionCoordinator.shared.activeTabManager
        guard let source, source !== target else {
            return ["error": "need distinct source and target windows"]
        }
        let tab: Tab?
        if let idText = Self.string(body, "tabId"), let uuid = UUID(uuidString: idText) {
            tab = source.tabs.first { $0.id == uuid }
        } else {
            let index = Self.index(body) ?? source.selectedIndex
            tab = source.tabs.indices.contains(index) ? source.tabs[index] : nil
        }
        guard let tab else { return ["error": "no matching tab in the source window"] }
        guard TabWindowMove.move(tab, from: source, to: target,
                                 index: body["targetIndex"] as? Int) else {
            return ["error": "move failed"]
        }
        return ["ok": true, "tab": tab.displayTitle,
                "url": tab.browser.webView.url?.absoluteString ?? tab.urlString,
                "from": TabWindowMove.identifier(source),
                "to": TabWindowMove.identifier(target),
                "targetTabs": target.tabs.count]
    }

    /// 窗口整理（v0.8.52 批 3）：桥侧同源入口（splitBySite 需要该窗口有
    /// 绑定的 Agent 会话来创建新窗口）。
    static func windowsOrganize(_ body: [String: Any]) async -> [String: Any] {
        let modeRaw = (Self.string(body, "mode") ?? "").lowercased()
        let mode: WindowOrganizer.Mode
        switch modeRaw {
        case "mergeall": mode = .mergeAll
        case "dedupe": mode = .dedupe
        case "onlyhost":
            guard let host = Self.string(body, "host"), !host.isEmpty else {
                return ["error": "host required for onlyHost"]
            }
            mode = .onlyHost(host)
        case "splitbysite": mode = .splitBySite
        default:
            return ["error": "mode must be mergeAll | dedupe | onlyHost | splitBySite"]
        }
        guard let source = Self.string(body, "from").flatMap({ TabWindowMove.resolve($0) })
                ?? TabSessionCoordinator.shared.activeTabManager else {
            return ["error": "no source window"]
        }
        var opener: (() async -> TabManager?)?
        if mode == .splitBySite {
            guard let sessionID = AgentScheduler.shared.liveSessions()
                .first(where: { $0.store?.boundTabManager === source })?.id.uuidString else {
                return ["error": "splitBySite needs an agent-bound window to open new windows"]
            }
            opener = {
                NSApp.activate(ignoringOtherApps: true)
                let before = Set(TabSessionCoordinator.shared.liveManagers()
                    .map(ObjectIdentifier.init))
                NotificationCenter.default.post(name: .desireOpenNewWindow, object: nil,
                                                userInfo: ["session": sessionID])
                for _ in 0..<26 {
                    try? await Task.sleep(for: .milliseconds(150))
                    if let fresh = TabSessionCoordinator.shared.liveManagers()
                        .first(where: { !before.contains(ObjectIdentifier($0)) }) {
                        return fresh
                    }
                }
                return nil
            }
        }
        switch await WindowOrganizer.organize(mode: mode, source: source, opener: opener) {
        case .failure(let failure):
            return ["error": failure.message]
        case .success(let summary):
            return ["ok": true, "moved": summary.moved, "closed": summary.closed,
                    "windowsOpened": summary.windowsOpened,
                    "detail": summary.detail.joined(separator: "; ")]
        }
    }

    /// 整排标签的链接清单（v0.8.51）：与右键菜单共用 `TabLinkList`。
    static func tabLinks(format: String?) -> [String: Any] {        guard let manager = TabSessionCoordinator.shared.activeTabManager else {
            return ["error": "no active window"]
        }
        let markdown = (format ?? "markdown").lowercased() != "plain"
        // 无痕标签不导出（与右键菜单同一口径）。
        let privateCount = manager.tabs.filter(\.isIncognito).count
        let pairs = manager.tabs.filter { !$0.isIncognito }.map { tab in
            (title: tab.displayTitle,
             url: tab.browser.webView.url?.absoluteString ?? tab.urlString)
        }
        let entries = TabLinkList.entries(pairs)
        return ["count": entries.count,
                "tabs": manager.tabs.count,
                "skippedPrivate": privateCount,
                "format": markdown ? "markdown" : "plain",
                "text": TabLinkList.render(entries, markdown: markdown)]
    }

    static func closeTabIDs(_ ids: [UUID], in manager: TabManager) -> Int {
        var closed = 0
        for id in ids {
            guard manager.tabs.count > 1,
                  let index = manager.tabs.firstIndex(where: { $0.id == id }) else { continue }
            manager.closeTab(at: index)
            closed += 1
        }
        return closed
    }

    /// 写阅读进度（E2E/自动化用；盖 LWW 戳随同步，与页内采集同一条路径）。
    static func setReadingProgress(url: String, ratio: Double) throws -> [String: Any] {
        guard let app = AppState.live, !url.isEmpty else { return ["error": "missing url"] }
        guard app.readingListStore.items.contains(where: { $0.url == url }) else {
            return ["error": "no such reading-list item"]
        }
        app.readingListStore.setProgress(ratio, for: url)
        return ["ok": true, "url": url,
                "progress": app.readingListStore.progress(for: url) ?? 0]
    }

    /// 整表替换阅读列表标签（v0.8.25）：`tags` 可为数组或逗号分隔字符串。
    static func setReadingTags(url: String, tags: [String]) throws -> [String: Any] {
        guard let app = AppState.live, !url.isEmpty else { return ["error": "missing url"] }
        guard let item = app.readingListStore.items.first(where: { $0.url == url }) else {
            return ["error": "no such reading-list item"]
        }
        app.readingListStore.setTags(tags, for: item.id)
        let updated = app.readingListStore.items.first(where: { $0.id == item.id })?.tagList ?? []
        return ["ok": true, "url": url, "tags": updated]
    }

    /// JSON 工作台桥面（v0.8.26）：与查看器/Agent 工具同一 JSONFormatterCore。
    static func jsonFormat(_ body: [String: Any]) -> [String: Any] {
        let text = Self.string(body, "text") ?? ""
        guard !text.isEmpty else { return ["ok": false, "error": "text required"] }
        let indent = (body["indent"] as? Int) == 4 ? 4 : 2
        switch JSONFormatterCore.format(
            text, indent: indent,
            sortKeys: body["sortKeys"] as? Bool ?? false,
            minify: body["minify"] as? Bool ?? false,
            jsonl: body["jsonl"] as? Bool ?? false) {
        case .success(let output):
            return ["ok": true, "output": output, "bytes": output.utf8.count]
        case .failure(let failure):
            return ["ok": false, "error": failure.message,
                    "line": failure.line, "column": failure.column]
        }
    }

    static func jsonValidate(_ body: [String: Any]) -> [String: Any] {
        let text = Self.string(body, "text") ?? ""
        guard !text.isEmpty else { return ["ok": false, "error": "text required"] }
        if body["jsonl"] as? Bool == true || JSONFormatterCore.looksLikeJSONL(text) {
            switch JSONFormatterCore.parseJSONL(text) {
            case .success(let records):
                return ["ok": true, "jsonl": true, "records": records.count]
            case .failure(let failure):
                return ["ok": false, "jsonl": true, "error": failure.message,
                        "line": failure.line, "column": failure.column]
            }
        }
        if let failure = JSONFormatterCore.validate(text) {
            return ["ok": false, "jsonl": false, "error": failure.message,
                    "line": failure.line, "column": failure.column]
        }
        return ["ok": true, "jsonl": false]
    }

}


extension AutomationServer {
    /// `/settings/mouse-gestures` 状态载荷（v0.9.24 ①-1）。
    static func mouseGestureState() -> [String: Any] {
        let store = MouseGestureStore.shared
        return [
            "gestureEnabled": store.gestureEnabled,
            "superDragEnabled": store.superDragEnabled,
            "mapping": store.mapping,
            "actions": MouseGestureCore.actions,
            "defaultMapping": MouseGestureCore.defaultMapping,
            "superDragWiredTabs": store.superDragWiredTabs,
            "tabs": TabSessionCoordinator.shared.activeTabManager?.tabs.count ?? 0,
        ]
    }
}


extension AutomationServer {
    /// `/settings/sites` 状态载荷（v0.9.25 ①-1）。
    static func siteSettingsOverviewState(query: String = "") -> [String: Any] {
        guard let app = AppState.live else { return ["error": "app state not ready"] }
        let model = SiteSettingsOverviewModel(siteSettings: app.siteSettingsStore,
                                              permissions: app.permissionStore)
        let rows = model.rows(query: query)
        return ["ok": true, "total": model.rows().count, "sites": rows.map { row -> [String: Any] in
            ["host": row.host, "overrides": row.overrides, "agentFlags": row.agentFlags,
             "permissions": row.permissions, "siteMemoryDisabled": row.siteMemoryDisabled]
        }]
    }

    static func siteSettingsClear(body: [String: Any]) -> [String: Any] {
        guard let app = AppState.live else { return ["error": "app state not ready"] }
        let model = SiteSettingsOverviewModel(siteSettings: app.siteSettingsStore,
                                              permissions: app.permissionStore)
        if let rawHost = Self.string(body, "host"), !rawHost.isEmpty {
            guard let host = SiteSettingsOverviewCore.normalizedForClear(rawHost) else {
                return ["ok": false, "error": "invalid host"]
            }
            model.clear(host: host)
            var state = siteSettingsOverviewState()
            state["cleared"] = host
            return state
        }
        model.clearAll()
        var state = siteSettingsOverviewState()
        state["cleared"] = "all"
        return state
    }
}

extension AutomationServer {
    /// `/settings/background-limits` 状态载荷（v0.9.24 ④-2）。
    static func backgroundLimitsState() -> [String: Any] {
        let limits = BackgroundAgentRunner.limits
        let d = BackgroundLimitsCore.defaults
        return [
            "inactivitySeconds": limits.inactivitySeconds,
            "hardMaxSeconds": limits.hardMaxSeconds,
            "approvalSeconds": limits.approvalSeconds,
            "defaults": ["inactivitySeconds": d.inactivitySeconds,
                         "hardMaxSeconds": d.hardMaxSeconds,
                         "approvalSeconds": d.approvalSeconds],
            "ranges": ["inactivitySeconds": [BackgroundLimitsCore.inactivityRange.lowerBound,
                                             BackgroundLimitsCore.inactivityRange.upperBound],
                       "hardMaxSeconds": [BackgroundLimitsCore.hardMaxRange.lowerBound,
                                          BackgroundLimitsCore.hardMaxRange.upperBound],
                       "approvalSeconds": [BackgroundLimitsCore.approvalRange.lowerBound,
                                           BackgroundLimitsCore.approvalRange.upperBound]],
        ]
    }
}


extension AutomationServer {
    /// `/settings/smooth-scroll` 状态载荷（v0.9.24 ①-2）。
    static func smoothScrollState() -> [String: Any] {
        let rawMs = AppPrefs.defaults.integer(forKey: "smoothScroll.durationMs")
        return [
            "enabled": AppPrefs.defaults.bool(forKey: "smoothScroll.enabled"),
            "durationMs": rawMs > 0 ? min(800, max(120, rawMs)) : 280,
        ]
    }
}


extension AutomationServer {
    static func pageClickList(index: Int?) -> [String: Any] {
        guard let tab = shared.resolveIndex(index) else { return ["error": "no such tab"] }
        let entries = PageClickLedgerStore.shared.entries(for: tab.id)
        return ["ok": true, "count": entries.count, "entries": entries.map { entry in
            ["selector": entry.selector, "tag": entry.tag, "role": entry.role,
             "text": entry.text, "href": entry.href ?? "",
             "url": entry.url, "at": entry.at]
        }]
    }

    static func pageClickDraft(index: Int?, name: String?) async -> [String: Any] {
        guard let tab = shared.resolveIndex(index) else { return ["error": "no such tab"] }
        let entries = PageClickLedgerStore.shared.entries(for: tab.id)
        guard let draft = PageClickLedgerCore.draft(from: entries, name: name ?? "") else {
            return ["error": "no clicks recorded in this tab"]
        }
        let workflow = await MainActor.run {
            WorkflowStore.shared.addDraft(name: draft.name, host: draft.host,
                                          startURL: draft.startURL, steps: draft.steps)
        }
        return ["ok": true, "id": workflow.id.uuidString, "name": workflow.name,
                "host": draft.host, "steps": draft.steps.count, "skipped": draft.skipped]
    }

    static func pageClickClear(index: Int?) -> [String: Any] {
        guard let tab = shared.resolveIndex(index) else { return ["error": "no such tab"] }
        PageClickLedgerStore.shared.clear(tabID: tab.id)
        return ["ok": true, "count": 0]
    }
}
