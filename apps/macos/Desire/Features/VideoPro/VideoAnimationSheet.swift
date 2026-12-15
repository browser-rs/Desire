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
