import AppKit
import AVFoundation
import Combine
import Foundation
import SwiftUI

extension AutomationServer {
    static func videoWorkspaceProbe(_ body: [String: Any]) async -> [String: Any] {
        #if DEBUG
        guard StorageRoot.isOverridden, let path = body["source"] as? String else { return ["error": "Error: hermetic-source-required"] }
        let source = URL(fileURLWithPath: path).resolvingSymlinksInPath()
        guard source.path.hasPrefix(StorageRoot.directory.resolvingSymlinksInPath().path + "/") else { return ["error": "Error: source-outside-data-dir"] }
        let asset = AVURLAsset(url: source)
        guard let duration = try? await asset.load(.duration), duration.seconds.isFinite, duration.seconds > 1 else { return ["error": "Error: invalid-test-media"] }
        let store = VideoEditorStore()
        store.noteProjectFile(StorageRoot.directory.appendingPathComponent("workspace-probe.dtl"))
        var project = TimelineCore.Project()
        let clips = (0..<1000).map { TimelineCore.Clip(start: Double($0), duration: 1, sourceURL: nil, label: "Clip \($0)") }
        project.tracks = [TimelineCore.Track(kind: .video, name: "Stress track", clips: clips)]
        store.project = project
        var documentEvents = 0
        var clockEvents = 0
        let observer = store.objectWillChange.sink { documentEvents += 1 }
        let clockObserver = store.playbackClock.objectWillChange.sink { clockEvents += 1 }
        let start = Date()
        for i in 1...1000 { store.setPlayhead(Double(i) * 0.01, seekPlayer: false) }
        let elapsed = Date().timeIntervalSince(start) * 1000
        let documentDuringClock = documentEvents, clockDuringClock = clockEvents
        let unchanged = store.project == project
        store.player.replaceCurrentItem(with: AVPlayerItem(asset: asset))
        let finalTarget = min(5, duration.seconds - 0.2)
        for i in 1...1000 { store.setPlayhead(finalTarget * Double(i) / 1000) }
        let deadline = Date().addingTimeInterval(6)
        while Date() < deadline {
            let info = store.diagnostics()["playback"] as? [String: Any] ?? [:]
            let seek = info["seekQueue"] as? [String: Any] ?? [:]
            if (seek["completed"] as? Int ?? 0) > 0 && seek["pending"] as? Bool == false && seek["inFlight"] as? Bool == false { break }
            try? await Task.sleep(for: .milliseconds(20))
        }
        let seekInfo = (store.diagnostics()["playback"] as? [String: Any])?["seekQueue"] ?? [:]
        let landed = store.player.currentTime().seconds
        let baseline = store.project
        for i in 1...100 {
            var grade = TimelineCore.ColorGrade(); grade.exposure = Double(i) / 100
            store.previewColorGrade(grade, on: clips[0].id)
        }
        let beforeBuild = store.interactionPreviewBuilds
        try? await Task.sleep(for: .milliseconds(180))
        let builds = store.interactionPreviewBuilds
        let lastExposure = store.project.tracks.first?.clips.first?.colorGrade?.exposure ?? 0
        store.finishColorDrag(baseline: baseline)
        let undoAvailable = store.canUndo
        store.undo()
        let undoRestored = store.project == baseline
        observer.cancel(); clockObserver.cancel()
        let window = TimelineViewportCore.window(offset: 10000, width: 800)
        let visible = clips.filter { TimelineViewportCore.intersects(start: $0.start, duration: $0.duration, pixelsPerSecond: 60, window: window) }.count
        return ["viewportVisible": visible,
                "viewportContainsBounds": window.contains(10000) && window.contains(10800),
                "viewportCrossing": TimelineViewportCore.intersects(start: 0, duration: 200, pixelsPerSecond: 60, window: window),
                "viewportInvalidGeometry": TimelineViewportCore.window(offset: .nan, width: 800) == 0...2048,
                "viewportRejectsInvalid": !TimelineViewportCore.intersects(start: .nan, duration: 1, pixelsPerSecond: 60, window: window),
                "ok": true, "clips": clips.count, "clockTicks": clockDuringClock,
                "documentEventsDuringClock": documentDuringClock, "clockLoopMs": elapsed,
                "projectUnchangedDuringClock": unchanged, "seekQueue": seekInfo,
                "seekTarget": finalTarget, "seekLanded": landed,
                "gradeRequests": store.interactionPreviewRequests,
                "gradeBuildsBeforeWait": beforeBuild, "gradeBuilds": builds,
                "lastExposure": lastExposure, "undoAvailable": undoAvailable, "undoRestored": undoRestored,
                "cachedDuration": store.projectDuration, "coreDuration": TimelineCore.projectDuration(store.project)]
        #else
        return ["error": "Error: debug-only"]
        #endif
    }

    static func videoWorkspaceSnapshot() async throws -> [String: Any] {
        guard let store = VideoEditorStore.active else { return ["error": "Error: no-video-session"] }
        let size = NSSize(width: 1440, height: 940)
        let host = NSHostingView(rootView: VideoEditorToolView(videoProStore: store)
            .appAccent(AppAccent.current).background(Color(nsColor: .windowBackgroundColor))
            .frame(width: size.width, height: size.height))
        host.frame = NSRect(origin: .zero, size: size)
        host.appearance = NSApp.effectiveAppearance
        for _ in 0..<6 { host.layoutSubtreeIfNeeded(); try? await Task.sleep(for: .milliseconds(70)) }
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return ["error": "Error: bitmap-unavailable"] }
        host.cacheDisplay(in: host.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else { return ["error": "Error: png-unavailable"] }
        let path = AutomationOutput.path("videopro-workspace.png")
        try png.write(to: URL(fileURLWithPath: path))
        return ["path": path, "width": rep.pixelsWide, "height": rep.pixelsHigh,
                "tracks": store.project.tracks.count, "clips": store.project.tracks.flatMap(\.clips).count]
    }
}
