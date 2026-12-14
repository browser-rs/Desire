import AppKit
import Combine
import os
import WebKit

/// 鼠标手势 / 超级拖拽（0.7.13，Backlog 提前）：
/// - **手势**：按住右键拖动画轨迹，松手按轨迹方向执行动作（默认关）。
///   右键默认弹上下文菜单——手势开启时改为"按住不放拖动 = 手势，原地点击 = 菜单"。
/// - **超级拖拽**：拖动链接到页面空白处松开 = 新后台标签打开（默认关）。
/// 两者都走 NSEvent 本地监视器（与 TabMiddleClickMonitor 同款），只处理自家
/// webview 窗口内的事件；设置持久化在 UserDefaults。
@MainActor
final class MouseGestureStore: ObservableObject {
    static let shared = MouseGestureStore()

    /// 鼠标手势开关（右键拖动）。
    @Published var gestureEnabled: Bool {
        didSet {
            AppPrefs.defaults.set(gestureEnabled, forKey: "mouseGesture.enabled")
            rebuildMonitors()
        }
    }

    /// 超级拖拽开关（拖链接到页面空白 = 新后台标签）。
    @Published var superDragEnabled: Bool {
        didSet {
            AppPrefs.defaults.set(superDragEnabled, forKey: "superDrag.enabled")
            rebuildMonitors()
        }
    }

    /// 手势轨迹 → 动作的完整映射（v0.9.24 ①-1；JSON 存 AppPrefs，缺省/坏值回落默认五式）。
    @Published var mapping: [String: String] {
        didSet {
            guard let data = try? JSONEncoder().encode(mapping) else { return }
            AppPrefs.defaults.set(data, forKey: "mouseGesture.mapping")
        }
    }

    private var gestureMonitor: Any?
    private var dragMonitor: Any?
    private var cancellables = Set<AnyCancellable>()
    private var loadingMapping = false

    /// 录制中的手势（设置页；录制期间全局分发暂停）。
    @Published private(set) var isRecording = false
    private var recordingMonitor: Any?
    private var recordingCompletion: ((String?) -> Void)?
    private var recorder = MouseGestureCore.TrailBuilder()

    private init() {
        gestureEnabled = AppPrefs.defaults.object(forKey: "mouseGesture.enabled") as? Bool ?? false
        superDragEnabled = AppPrefs.defaults.object(forKey: "superDrag.enabled") as? Bool ?? false
        if let data = AppPrefs.defaults.data(forKey: "mouseGesture.mapping"),
           let decoded = try? JSONDecoder().decode([String: String].self, from: data),
           MouseGestureCore.validationError(mapping: decoded) == nil {
            mapping = decoded
        } else {
            mapping = MouseGestureCore.defaultMapping
        }
        rebuildMonitors()
    }

    // MARK: - 映射编辑（v0.9.24 ①-1）

    /// 校验后整体替换；返回错误文案或 nil。
    @discardableResult
    func setMapping(_ next: [String: String]) -> String? {
        if let error = MouseGestureCore.validationError(mapping: next) { return error }
        mapping = next
        return nil
    }

    @discardableResult
    func addBinding(trail: String, action: String) -> String? {
        let result = MouseGestureCore.binding(mapping: mapping, trail: trail, action: action)
        guard let next = result.mapping else { return result.error }
        mapping = next
        return nil
    }

    func removeBinding(trail: String) {
        mapping = MouseGestureCore.removing(mapping: mapping, trail: trail)
    }

    func resetMapping() {
        mapping = MouseGestureCore.defaultMapping
    }

    /// 已有标签的超级拖拽 handler 是否都已挂上（诊断/测试）。
    var superDragWiredTabs: Int {
        TabSessionCoordinator.shared.activeTabManager?.tabs.filter {
            $0.browser.superDragLinkHandler != nil
        }.count ?? 0
    }

    // MARK: - 手势录制（设置页）

    /// 开始录制一次右键拖动手势；松手回调轨迹（无有效轨迹为 nil）；Esc 取消。
    func beginRecording(_ completion: @escaping (String?) -> Void) {
        cancelRecording()
        isRecording = true
        recordingCompletion = completion
        recordingMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.rightMouseDown, .rightMouseDragged, .rightMouseUp, .keyDown]
        ) { [weak self] event in
            guard let self else { return event }
            switch event.type {
            case .rightMouseDown:
                self.recorder.begin(x: event.locationInWindow.x, y: event.locationInWindow.y)
                return nil
            case .rightMouseDragged:
                self.recorder.move(x: event.locationInWindow.x, y: event.locationInWindow.y)
                return nil
            case .rightMouseUp:
                let trail = self.recorder.finish(x: event.locationInWindow.x,
                                                 y: event.locationInWindow.y)
                self.finishRecording(trail)
                return nil
            case .keyDown where event.keyCode == 53:
                self.cancelRecording()
                return nil
            default:
                return event
            }
        }
    }

    func cancelRecording() {
        if let monitor = recordingMonitor { NSEvent.removeMonitor(monitor) }
        recordingMonitor = nil
        recordingCompletion = nil
        isRecording = false
    }

    private func finishRecording(_ trail: String?) {
        let completion = recordingCompletion
        if let monitor = recordingMonitor { NSEvent.removeMonitor(monitor) }
        recordingMonitor = nil
        recordingCompletion = nil
        isRecording = false
        completion?(trail)
    }

    // MARK: - 手势状态机

    /// 手势轨迹采样：右键 down 开始，移动超阈值后记录方向序列，up 时解析。
    private var gestureActive = false
    private var gestureStart: NSPoint = .zero
    private var gestureDirections: [Character] = []   // u/d/l/r
    private var lastSample: NSPoint = .zero
    /// 轨迹解析用：上一次方向切换的采样点。
    private var segmentAnchor: NSPoint = .zero
    private static let segmentThreshold: CGFloat = 30   // 单段最小位移

    // MARK: - 超级拖拽状态

    private var dragStartedInsideLink = false
    private var dragLinkURL: String?
    private var dragStartPoint: NSPoint = .zero

    // MARK: - Monitors

    private func rebuildMonitors() {
        if let m = gestureMonitor { NSEvent.removeMonitor(m); gestureMonitor = nil }
        if let m = dragMonitor { NSEvent.removeMonitor(m); dragMonitor = nil }
        if gestureEnabled {
            gestureMonitor = NSEvent.addLocalMonitorForEvents(
                matching: [.rightMouseDown, .rightMouseUp, .rightMouseDragged]
            ) { [weak self] event in
                self?.handleGestureEvent(event)
                return event
            }
        }
        if superDragEnabled {
            dragMonitor = NSEvent.addLocalMonitorForEvents(
                matching: [.leftMouseUp, .leftMouseDragged]
            ) { [weak self] event in
                self?.handleSuperDragEvent(event)
                return event
            }
        }
    }

    // MARK: - 手势事件处理

    private func handleGestureEvent(_ event: NSEvent) {
        guard !isRecording else { gestureActive = false; return }
        switch event.type {
        case .rightMouseDown:
            gestureActive = true
            gestureStart = event.locationInWindow
            lastSample = gestureStart
            segmentAnchor = gestureStart
            gestureDirections = []

        case .rightMouseDragged where gestureActive:
            let pt = event.locationInWindow
            let dx = pt.x - segmentAnchor.x
            let dy = pt.y - segmentAnchor.y
            if abs(dx) >= Self.segmentThreshold || abs(dy) >= Self.segmentThreshold {
                let dir: Character = abs(dx) > abs(dy) ? (dx > 0 ? "r" : "l") : (dy > 0 ? "u" : "d")
                if gestureDirections.last != dir { gestureDirections.append(dir) }
                segmentAnchor = pt
            }
            lastSample = pt

        case .rightMouseUp where gestureActive:
            gestureActive = false
            let pt = event.locationInWindow
            let moved = hypot(pt.x - gestureStart.x, pt.y - gestureStart.y)
            guard moved > Self.segmentThreshold, !gestureDirections.isEmpty else { return } // 原地点击 = 菜单
            let trail = String(gestureDirections)
            dispatchGesture(trail, in: event.window)

        default:
            break
        }
    }

    /// 手势动作分发（在主线程；动作经既有命令/标签页通道）。
    /// 轨迹→动作映射在 `MouseGestureCore`（自定义表，缺省回落内置默认五式）。
    private func dispatchGesture(_ trail: String, in window: NSWindow?) {
        _ = performGesture(trail)
        _ = window
    }

    /// 执行一条轨迹映射的动作；返回解析出的动作 id（未映射/无活动窗口管理 = nil）。
    /// 诊断端点 `/diag/mouse-gesture` 与手势分发共用（v0.9.24 ①-1）。
    @discardableResult
    func performGesture(_ rawTrail: String) -> String? {
        guard let trail = MouseGestureCore.normalizeTrail(rawTrail),
              let action = mapping[trail] else { return nil }
        guard let tm = TabSessionCoordinator.shared.activeTabManager else { return action }
        Log.app.info("mouse gesture: \(trail, privacy: .public) → \(action, privacy: .public)")
        let tab = tm.selectedTab
        // 直接操作活动 TabManager（不经 CommandBus 的 key-window 守卫）：
        // 后台/非前台实例里的手势/诊断同样生效。
        let app = AppState.live
        switch action {
        case "back": tab?.browser.webView.goBack()
        case "forward": tab?.browser.webView.goForward()
        case "reload": tab?.browser.webView.reload()
        case "new-tab": tm.addTab()
        case "close-tab":
            if let tab { tm.closeTab(at: (tm.tabs as NSArray).index(of: tab)) }
        case "reopen-closed-tab":
            _ = tm.reopenLastClosedTab(
                javaScriptEnabled: app?.settings.isJavaScriptEnabled ?? true,
                contentBlocker: app?.contentBlocker,
                videoAdBlocker: app?.videoAdBlocker,
                autoPlayPolicy: app?.settings.autoPlayPolicy ?? .requireUserAction)
        case "scroll-top":
            tab?.browser.webView.evaluateJavaScript("window.scrollTo(0, 0)", completionHandler: nil)
        case "scroll-bottom":
            tab?.browser.webView.evaluateJavaScript(
                "window.scrollTo(0, document.documentElement.scrollHeight)", completionHandler: nil)
        case "zoom-in":
            if let tab { tab.applyPageZoom(tab.browser.pageZoom + 0.1, rememberIn: app?.siteSettingsStore) }
        case "zoom-out":
            if let tab { tab.applyPageZoom(tab.browser.pageZoom - 0.1, rememberIn: app?.siteSettingsStore) }
        case "zoom-reset":
            if let tab { tab.applyPageZoom(1.0, rememberIn: app?.siteSettingsStore) }
        case "copy-url":
            if let url = tab?.urlString, !url.isEmpty {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(url, forType: .string)
            }
        default: break
        }
        return action
    }

    // MARK: - 超级拖拽

    private var superDragMoved = false

    /// 链接上按下 → 拖动（leftMouseDragged 任意移动标记）→ 松手开后台标签。
    /// 距离判定用 moved 标记而非坐标差（JS screen 坐标与窗口坐标不同框）。
    private func handleSuperDragEvent(_ event: NSEvent) {
        guard superDragEnabled else {
            dragStartedInsideLink = false
            dragLinkURL = nil
            superDragMoved = false
            return
        }
        if event.type == .leftMouseDragged, dragStartedInsideLink {
            let pt = event.locationInWindow
            if hypot(pt.x - dragStartPoint.x, pt.y - dragStartPoint.y) > 10 { superDragMoved = true }
            dragStartPoint = pt   // 窗口坐标系内比较（起点用首个 dragged 事件坐标）
            return
        }
        guard event.type == .leftMouseUp, dragStartedInsideLink else { return }
        defer {
            dragStartedInsideLink = false
            dragLinkURL = nil
            superDragMoved = false
        }
        guard superDragMoved, let urlString = dragLinkURL else { return }
        guard let tm = TabSessionCoordinator.shared.activeTabManager else { return }
        tm.addTab(url: urlString, makeActive: false)
        Log.app.info("super drag: opened \(urlString, privacy: .public) in background tab")
    }

    /// webview 侧在链接上按下时调用（super-drag.js 经消息通道）。
    func noteLinkDragStart(urlString: String, at point: NSPoint) {
        guard superDragEnabled else {
            dragStartedInsideLink = false
            dragLinkURL = nil
            return
        }
        dragStartedInsideLink = true
        dragLinkURL = urlString
        dragStartPoint = point
    }

    func noteNonLinkDragStart() {
        dragStartedInsideLink = false
        dragLinkURL = nil
    }
}
