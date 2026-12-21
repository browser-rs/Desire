import AppKit
import SwiftUI

/// v0.9.47 固定离屏夹具渲染（W-19/V-19/I-18/O-20/P-18/新 Sheet 与 U-01 快照）。
extension AutomationServer {
    static func v0947FixtureSnapshot(name: String, width: CGFloat?,
                                     height: CGFloat?) async -> [String: Any]? {
        let view: AnyView?
        let defaultSize: NSSize
        switch name {
        case "automationpack":
            view = AnyView(AutomationPackFixtureView())
            defaultSize = NSSize(width: 620, height: 540)
        case "videocolorlook":
            view = AnyView(ColorLookFixtureView())
            defaultSize = NSSize(width: 480, height: 500)
        case "pptxtextslide":
            view = AnyView(PresentationTextSlideFixtureView())
            defaultSize = NSSize(width: 540, height: 520)
        case "imageexportwatermark", "sheetimageexport":
            view = AnyView(ImageExportWatermarkFixtureView())
            defaultSize = NSSize(width: 760, height: 580)
        case "sheetpromotionexperiment":
            view = AnyView(PromotionExperimentEditorSheet(experiment: nil))
            defaultSize = NSSize(width: 560, height: 430)
        case "sheetpromotionreport":
            view = AnyView(PromotionReportArchiveSheet())
            defaultSize = NSSize(width: 860, height: 560)
        case "sheettaskhistory":
            let id = UUID(uuidString: "00000000-0000-0000-0000-000000000047") ?? UUID()
            let task = AgentScheduler.ScheduledTask(
                id: id, name: "Morning Briefing", prompt: "Summarize overnight changes.",
                builtin: "dailyBrief", recurrence: .daily(hour: 9, minute: 0),
                isEnabled: true, createdAt: Date(timeIntervalSince1970: 1_798_000_000))
            view = AnyView(TaskConfigHistorySheet(taskID: id, injectedTask: task,
                                                  injectedEntries: []))
            defaultSize = NSSize(width: 760, height: 580)
        case "sheetworkflowhistory":
            let id = UUID(uuidString: "00000000-0000-0000-0000-000000000048") ?? UUID()
            let workflow = Workflow(
                id: id, name: "Publish checklist", host: "example.com",
                startURL: "https://example.com/", createdAt: Date(timeIntervalSince1970: 1_798_000_000),
                updatedAt: Date(timeIntervalSince1970: 1_798_000_000),
                steps: [Workflow.Step(kind: .click, selectors: ["#publish"])],
                offerOnVisit: false)
            view = AnyView(WorkflowConfigHistorySheet(workflowID: id, injectedWorkflow: workflow,
                                                      injectedEntries: []))
            defaultSize = NSSize(width: 700, height: 560)
        case "sheetofficepreflight":
            view = AnyView(OfficePreflightSheet(initialPath: "", onClose: {}))
            defaultSize = NSSize(width: 680, height: 480)
        default:
            view = nil
            defaultSize = .zero
        }
        guard let view else { return nil }
        let size = NSSize(width: max(360, width ?? defaultSize.width),
                          height: max(240, height ?? defaultSize.height))
        let host = NSHostingView(
            rootView: view
                .appAccent(AppAccent.current)
                .frame(width: size.width, height: size.height))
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
        do {
            try png.write(to: URL(fileURLWithPath: path))
        } catch {
            return ["error": "write failed"]
        }
        return ["path": path, "width": rep.pixelsWide, "height": rep.pixelsHigh]
    }
}
