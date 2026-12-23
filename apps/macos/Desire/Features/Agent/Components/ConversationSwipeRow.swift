import AppKit
import Combine
import SwiftUI

/// 侧栏会话行的左右滑动状态：右键/键盘菜单之外，支持触控板横向轻扫与鼠标拖拽
/// 露出「编辑 / 删除」按钮（2026-12-23 用户实测 SwiftUI swipeActions 在
/// `.sidebar` 风格 List 上划不动，改为自管事件 + 行偏移）。
@MainActor
final class ConversationSwipeCoordinator: ObservableObject {
    static let actionWidth: CGFloat = 78

    @Published private(set) var offsets: [UUID: CGFloat] = [:]
    private var rowFrames: [UUID: CGRect] = [:]
    private var scrollSession: UUID?
    private var scrollStart: CGFloat = 0
    private var scrollAccum: CGFloat = 0
    private var scrollPhaseActive = false
    private var settleTask: Task<Void, Never>?

    func offset(for id: UUID) -> CGFloat {
        offsets[id] ?? 0
    }

    func updateFrame(_ id: UUID, _ frame: CGRect) {
        rowFrames[id] = frame
    }

    func removeFrame(_ id: UUID) {
        rowFrames.removeValue(forKey: id)
        offsets.removeValue(forKey: id)
    }

    func beginDrag(_ id: UUID) {
        settleTask?.cancel()
        scrollSession = nil
        closeOthers(than: id)
    }

    func setOffset(_ id: UUID, _ raw: CGFloat) {
        let maxOffset = Self.actionWidth * 1.12
        let clamped = max(-maxOffset, min(maxOffset, raw))
        if (offsets[id] ?? 0) != clamped {
            offsets[id] = clamped
        }
    }

    func endDrag(_ id: UUID, proposed: CGFloat) {
        let value = offsets[id] ?? proposed
        let target: CGFloat
        if value > Self.actionWidth * 0.42 {
            target = Self.actionWidth
        } else if value < -Self.actionWidth * 0.42 {
            target = -Self.actionWidth
        } else {
            target = 0
        }
        withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
            offsets[id] = target
        }
    }

    func close(_ id: UUID, animated: Bool = true) {
        if animated {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                offsets[id] = 0
            }
        } else {
            offsets[id] = 0
        }
    }

    private func closeOthers(than id: UUID) {
        for key in Array(offsets.keys) where key != id {
            guard let value = offsets[key], value != 0 else { continue }
            withAnimation(.easeOut(duration: 0.18)) {
                offsets[key] = 0
            }
        }
    }

    private func closeAll() {
        for key in Array(offsets.keys) {
            guard let value = offsets[key], value != 0 else { continue }
            withAnimation(.easeOut(duration: 0.18)) {
                offsets[key] = 0
            }
        }
    }

    private func settle(_ id: UUID) {
        let value = offsets[id] ?? 0
        let target: CGFloat
        if value > Self.actionWidth * 0.42 {
            target = Self.actionWidth
        } else if value < -Self.actionWidth * 0.42 {
            target = -Self.actionWidth
        } else {
            target = 0
        }
        withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
            offsets[id] = target
        }
    }

    /// 本地 scrollWheel 监听入口：吃掉行上的横向滑动，纵向滚动放行给 List。
    func handleScroll(_ event: NSEvent) -> NSEvent? {
        guard let window = event.window else { return event }
        let dx = event.scrollingDeltaX
        let dy = event.scrollingDeltaY
        let horizontal = abs(dx) > abs(dy) && abs(dx) > 0.01
        let location = event.locationInWindow
        let rowID = rowFrames.first(where: { $0.value.contains(location) })?.key

        if event.phase.contains(.began) {
            if horizontal, let rowID {
                settleTask?.cancel()
                closeOthers(than: rowID)
                scrollSession = rowID
                scrollStart = offsets[rowID] ?? 0
                scrollAccum = 0
                scrollPhaseActive = true
                return nil
            }
            if !horizontal { closeAll() }
            return event
        }
        if event.phase.contains(.changed) {
            guard scrollPhaseActive, let session = scrollSession, session == rowID else { return event }
            scrollAccum += dx
            setOffset(session, scrollStart + scrollAccum)
            return nil
        }
        if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
            if scrollPhaseActive, let session = scrollSession {
                scrollPhaseActive = false
                scrollSession = nil
                settle(session)
                return nil
            }
            return event
        }
        if !event.momentumPhase.isEmpty {
            return (scrollPhaseActive || scrollSession != nil) ? nil : event
        }
        // 无 phase 的鼠标横向滚轮：累积一段后自动吸附。
        guard horizontal, let rowID else { return event }
        if scrollSession != rowID {
            settleTask?.cancel()
            closeOthers(than: rowID)
            scrollSession = rowID
            scrollStart = offsets[rowID] ?? 0
            scrollAccum = 0
        }
        scrollAccum += dx
        setOffset(rowID, scrollStart + scrollAccum)
        settleTask?.cancel()
        settleTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(180))
            guard !Task.isCancelled else { return }
            self?.scrollSession = nil
            self?.scrollAccum = 0
            self?.settle(rowID)
        }
        return nil
    }
}

/// 一行可左右滑动的会话：左滑露出删除，右滑露出编辑。
struct ConversationSwipeRow<Content: View>: View {
    @Environment(\.appAccent) private var appAccent
    let id: UUID
    @ObservedObject var coordinator: ConversationSwipeCoordinator
    let onEdit: () -> Void
    let onDelete: () -> Void
    let content: Content
    @State private var dragStart: CGFloat?

    init(id: UUID,
         coordinator: ConversationSwipeCoordinator,
         onEdit: @escaping () -> Void,
         onDelete: @escaping () -> Void,
         @ViewBuilder content: () -> Content) {
        self.id = id
        self.coordinator = coordinator
        self.onEdit = onEdit
        self.onDelete = onDelete
        self.content = content()
    }

    var body: some View {
        let offset = coordinator.offset(for: id)
        ZStack(alignment: .leading) {
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .offset(x: offset)
                .simultaneousGesture(TapGesture().onEnded {
                    if coordinator.offset(for: id) != 0 {
                        coordinator.close(id)
                    }
                })

            if offset > 0 {
                Button {
                    coordinator.close(id)
                    onEdit()
                } label: {
                    actionLabel(String(localized: "Edit"), systemImage: "pencil", tint: appAccent)
                }
                .buttonStyle(.plain)
                .frame(width: offset)
                .clipped()
                .accessibilityIdentifier("agent.conversation.swipe.edit")
            }
            if offset < 0 {
                HStack(spacing: 0) {
                    Spacer(minLength: 0)
                    Button {
                        coordinator.close(id)
                        onDelete()
                    } label: {
                        actionLabel(String(localized: "Delete"), systemImage: "trash",
                                    tint: Color.red.opacity(0.86))
                    }
                    .buttonStyle(.plain)
                    .frame(width: -offset)
                    .clipped()
                    .accessibilityIdentifier("agent.conversation.swipe.delete")
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .clipped()
        .background(ConversationSwipeFrameAnchor(id: id, coordinator: coordinator))
        .simultaneousGesture(dragGesture)
    }

    private func actionLabel(_ title: String, systemImage: String, tint: Color) -> some View {
        VStack(spacing: 2) {
            Image(systemName: systemImage)
                .font(.system(size: 12, weight: .semibold))
            Text(title)
                .font(.system(size: 10, weight: .medium))
                .lineLimit(1)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(tint)
        )
        .contentShape(Rectangle())
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 12, coordinateSpace: .local)
            .onChanged { value in
                if dragStart == nil {
                    guard abs(value.translation.width) > abs(value.translation.height) else { return }
                    coordinator.beginDrag(id)
                    dragStart = coordinator.offset(for: id)
                }
                guard let start = dragStart else { return }
                coordinator.setOffset(id, start + value.translation.width)
            }
            .onEnded { value in
                guard let start = dragStart else { return }
                dragStart = nil
                coordinator.endDrag(id, proposed: start + value.translation.width)
            }
    }
}

/// 把行在窗口坐标里的 frame 报给 coordinator，供横向轻扫命中。
private struct ConversationSwipeFrameAnchor: NSViewRepresentable {
    let id: UUID
    let coordinator: ConversationSwipeCoordinator

    func makeNSView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.id = id
        view.coordinator = coordinator
        return view
    }

    func updateNSView(_ nsView: ProbeView, context: Context) {
        nsView.id = id
        nsView.coordinator = coordinator
        nsView.report()
    }

    static func dismantleNSView(_ nsView: ProbeView, coordinator: ()) {
        nsView.cleanup()
    }

    final class ProbeView: NSView {
        var id: UUID?
        weak var coordinator: ConversationSwipeCoordinator?
        private var boundsObserver: NSObjectProtocol?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window == nil {
                if let id { coordinator?.removeFrame(id) }
                return
            }
            DispatchQueue.main.async { [weak self] in
                self?.installBoundsObserver()
                self?.report()
            }
        }

        override func layout() {
            super.layout()
            if boundsObserver == nil { installBoundsObserver() }
            report()
        }

        private func installBoundsObserver() {
            guard boundsObserver == nil, let clip = enclosingScrollView?.contentView else { return }
            clip.postsBoundsChangedNotifications = true
            boundsObserver = NotificationCenter.default.addObserver(
                forName: NSView.boundsDidChangeNotification,
                object: clip,
                queue: .main
            ) { [weak self] _ in
                self?.report()
            }
        }

        func report() {
            guard let window, let id, let coordinator else { return }
            coordinator.updateFrame(id, convert(bounds, to: nil))
        }

        func cleanup() {
            if let boundsObserver {
                NotificationCenter.default.removeObserver(boundsObserver)
                self.boundsObserver = nil
            }
            if let id { coordinator?.removeFrame(id) }
        }
    }
}

/// 侧栏级本地滚动监听：只消费行上的横向滑动，纵向/其它事件原样返回。
struct ConversationSwipeScrollMonitor: NSViewRepresentable {
    let coordinator: ConversationSwipeCoordinator

    func makeNSView(context: Context) -> MonitorView {
        let view = MonitorView()
        view.coordinator = coordinator
        return view
    }

    func updateNSView(_ nsView: MonitorView, context: Context) {
        nsView.coordinator = coordinator
    }

    static func dismantleNSView(_ nsView: MonitorView, coordinator: ()) {
        nsView.uninstall()
    }

    final class MonitorView: NSView {
        weak var coordinator: ConversationSwipeCoordinator?
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window == nil { uninstall() } else { install() }
        }

        private func install() {
            guard monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel]) { [weak self] event in
                guard let self, let coordinator = self.coordinator else { return event }
                guard event.window === self.window else { return event }
                return coordinator.handleScroll(event)
            }
        }

        func uninstall() {
            if let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
        }
    }
}
