import AppKit
import SwiftUI

/// Native NSSplitView for the API Debugger workspace: resizable Collections rail,
/// center workspace, and optional AI rail. Widths persist in the isolated pref domain.
struct APIDebugSplitView: NSViewRepresentable {
    @ObservedObject var store: APIDebugStore
    let showAI: Bool
    let onNew: () -> Void
    let onImportCurl: () -> Void
    let onManageEnvironments: () -> Void
    @Environment(\.appAccent) private var appAccent: Color

    static let sidebarKey = "apiDebug.sidebarWidth"
    static let aiKey = "apiDebug.aiWidth"
    static let minSidebar: CGFloat = 208
    static let maxSidebar: CGFloat = 360
    static let minWorkspace: CGFloat = 420
    static let minAI: CGFloat = 248
    static let maxAI: CGFloat = 440

    private static func storedWidth(_ key: String, fallback: CGFloat,
                                    min minW: CGFloat, max maxW: CGFloat) -> CGFloat {
        let value = CGFloat(AppPrefs.defaults.double(forKey: key))
        guard value.isFinite, value >= minW else { return fallback }
        return min(value, maxW)
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSSplitView {
        let split = APIDebugNSSplitView()
        split.isVertical = true
        split.dividerStyle = .thin
        split.delegate = context.coordinator
        split.initialSidebarWidth = Self.storedWidth(
            Self.sidebarKey, fallback: 238, min: Self.minSidebar, max: Self.maxSidebar)
        let sidebar = NSHostingView(rootView: ToolboxAccented(
            color: appAccent,
            content: APIDebugSidebarView(store: store, onNew: onNew, onImportCurl: onImportCurl,
                                        onManageEnvironments: onManageEnvironments)))
        let workspace = NSHostingView(rootView: ToolboxAccented(
            color: appAccent, content: APIDebugWorkspaceView(store: store)))
        let ai = NSHostingView(rootView: ToolboxAccented(
            color: appAccent, content: APIDebugAIPanelView(store: store)))
        sidebar.sizingOptions = []
        workspace.sizingOptions = []
        ai.sizingOptions = []
        for host in [sidebar, workspace, ai] {
            host.translatesAutoresizingMaskIntoConstraints = true
            host.autoresizingMask = [.height]
        }
        workspace.autoresizingMask = [.height, .width]
        context.coordinator.sidebarHost = sidebar
        context.coordinator.workspaceHost = workspace
        context.coordinator.aiHost = ai
        split.addArrangedSubview(sidebar)
        split.addArrangedSubview(workspace)
        if showAI {
            split.addArrangedSubview(ai)
            DispatchQueue.main.async { [weak split] in
                split?.placeAI(width: Self.storedAIWidth())
            }
        }
        context.coordinator.appliedAI = showAI
        return split
    }

    func updateNSView(_ split: NSSplitView, context: Context) {
        let coordinator = context.coordinator
        coordinator.sidebarHost?.rootView = ToolboxAccented(
            color: appAccent,
            content: APIDebugSidebarView(store: store, onNew: onNew, onImportCurl: onImportCurl,
                                        onManageEnvironments: onManageEnvironments))
        coordinator.workspaceHost?.rootView = ToolboxAccented(
            color: appAccent, content: APIDebugWorkspaceView(store: store))
        coordinator.aiHost?.rootView = ToolboxAccented(
            color: appAccent, content: APIDebugAIPanelView(store: store))

        if showAI != coordinator.appliedAI {
            coordinator.appliedAI = showAI
            if showAI, let ai = coordinator.aiHost, ai.superview == nil {
                split.addArrangedSubview(ai)
                split.adjustSubviews()
                DispatchQueue.main.async { [weak split] in
                    (split as? APIDebugNSSplitView)?.placeAI(width: Self.storedAIWidth())
                }
            } else if !showAI, let ai = coordinator.aiHost, ai.superview != nil {
                ai.removeFromSuperview()
                split.adjustSubviews()
            }
        }
    }

    private static func storedAIWidth() -> CGFloat {
        storedWidth(aiKey, fallback: 296, min: minAI, max: maxAI)
    }

    @MainActor
    final class Coordinator: NSObject, NSSplitViewDelegate {
        var sidebarHost: NSHostingView<ToolboxAccented<APIDebugSidebarView>>?
        var workspaceHost: NSHostingView<ToolboxAccented<APIDebugWorkspaceView>>?
        var aiHost: NSHostingView<ToolboxAccented<APIDebugAIPanelView>>?
        var appliedAI = false
        private var saveTask: Task<Void, Never>?

        func splitView(_ splitView: NSSplitView, constrainMinCoordinate proposedMinimumPosition: CGFloat,
                       ofSubviewAt dividerIndex: Int) -> CGFloat {
            if dividerIndex == 0 { return APIDebugSplitView.minSidebar }
            let sidebar = sidebarHost?.frame.width ?? 224
            return sidebar + APIDebugSplitView.minWorkspace + splitView.dividerThickness
        }

        func splitView(_ splitView: NSSplitView, constrainMaxCoordinate proposedMaximumPosition: CGFloat,
                       ofSubviewAt dividerIndex: Int) -> CGFloat {
            let hasAI = splitView.arrangedSubviews.count >= 3
            if dividerIndex == 0 {
                let aiSpace = hasAI ? APIDebugSplitView.minAI + splitView.dividerThickness : 0
                let available = splitView.bounds.width - APIDebugSplitView.minWorkspace
                    - aiSpace - splitView.dividerThickness
                return max(APIDebugSplitView.minSidebar,
                           min(APIDebugSplitView.maxSidebar, available))
            }
            return max(0, splitView.bounds.width - APIDebugSplitView.minAI
                       - splitView.dividerThickness)
        }

        func splitView(_ splitView: NSSplitView, shouldAdjustSizeOfSubview view: NSView) -> Bool {
            view === workspaceHost
        }

        func splitView(_ splitView: NSSplitView, canCollapseSubview subview: NSView) -> Bool {
            false
        }

        func splitViewDidResizeSubviews(_ notification: Notification) {
            guard let split = notification.object as? NSSplitView else { return }
            saveTask?.cancel()
            saveTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled else { return }
                if let sidebar = self?.sidebarHost {
                    let width = min(max(sidebar.frame.width, APIDebugSplitView.minSidebar),
                                    APIDebugSplitView.maxSidebar)
                    AppPrefs.defaults.set(Double(width), forKey: APIDebugSplitView.sidebarKey)
                }
                if split.arrangedSubviews.count >= 3, let ai = self?.aiHost {
                    let width = min(max(ai.frame.width, APIDebugSplitView.minAI),
                                    APIDebugSplitView.maxAI)
                    AppPrefs.defaults.set(Double(width), forKey: APIDebugSplitView.aiKey)
                }
            }
        }
    }
}

private final class APIDebugNSSplitView: NSSplitView {
    var initialSidebarWidth: CGFloat = 224
    private var appliedInitial = false

    override func layout() {
        super.layout()
        guard !appliedInitial, bounds.width > 0, arrangedSubviews.count >= 2 else { return }
        appliedInitial = true
        let maxSidebar = max(APIDebugSplitView.minSidebar,
                             min(APIDebugSplitView.maxSidebar,
                                 bounds.width - APIDebugSplitView.minWorkspace
                                 - dividerThickness))
        let width = min(max(initialSidebarWidth, APIDebugSplitView.minSidebar), maxSidebar)
        DispatchQueue.main.async { [weak self] in
            guard let self, self.bounds.width > 0 else { return }
            self.setPosition(width, ofDividerAt: 0)
        }
    }

    func placeAI(width: CGFloat) {
        guard arrangedSubviews.count >= 3, bounds.width > 0 else { return }
        let maxAI = max(APIDebugSplitView.minAI,
                        bounds.width - APIDebugSplitView.minSidebar
                        - APIDebugSplitView.minWorkspace - 2 * dividerThickness)
        let target = min(max(width, APIDebugSplitView.minAI), maxAI)
        setPosition(bounds.width - target - dividerThickness, ofDividerAt: 1)
    }
}
