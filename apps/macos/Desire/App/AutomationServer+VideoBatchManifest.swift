import AppKit
import Foundation
import SwiftUI

/// 视频批量 manifest / 失败补跑 / 取消桥（v0.9.45 W-17）。
///
/// 端点：
///   POST /video/batch/retry       {jobID} -> {ok:true, jobID, retryOf, retried, kept}
///   GET  /video/batch/manifest?jobID=<uuid> -> 相对路径 manifest 摘要 JSON
///   POST /diag/video-batch/hold   DEBUG-only {op: release|delay|clear|next|hold, jobID?, delayMs?}
///
/// 统一错误形状：`{ok:false, code, error:"Error: <code>"}`。
/// 现有 `/video/batch` start 行为与响应键保持不变；concat 拒绝 retry（`concat-not-retryable`）。
/// manifest 文件与响应均不含绝对源/输出路径或媒体内容。
///
/// 集成到 shared `AutomationServer.swift`（本项不直接改动共享文件）：
///   ep("POST", "/video/batch/retry", "Retry only failed trim/audio items from a video batch manifest (new job retryOf/traceID; done outputs kept; concat refused)", params: ["jobID:uuid"], example: #"-d '{"jobID":"<uuid>"}'"#)
///   ep("GET", "/video/batch/manifest", "Read a video batch manifest summary (relative paths/state/error moves/attempts; no absolute paths or media bytes)", params: ["jobID:uuid"], example: "…/video/batch/manifest?jobID=<uuid>")
///   ep("POST", "/diag/video-batch/hold", "DEBUG-only: hold a video batch between files (release/delay/clear/next; 10s auto-release; E2E cancel)", params: ["op?:release|delay|clear|next|hold", "jobID?:uuid", "delayMs?:int"], example: #"-d '{"op":"next"}'"#)
///   routes:
///     case ("POST", "/video/batch/retry"):
///         return try Self.json(Self.videoBatchRetry(body))
///     case ("GET", "/video/batch/manifest"):
///         return try Self.json(Self.videoBatchManifestPayload(query))
///     case ("POST", "/diag/video-batch/hold"):
///         return try Self.json(Self.videoBatchHold(body))
///   panelSnapshot 开头（v0944/v0943 夹具之后或之前均可）：
///     if let snap = await Self.videoBatchSnapshot(name: name, width: width, height: height) { return snap }
/// 离屏快照：`videobatchdetail`。
extension AutomationServer {
    private static func videoBatchFailure(_ code: String) -> [String: Any] {
        ["ok": false, "code": code, "error": "Error: \(code)"]
    }

    private static func videoBatchJobID(_ dict: [String: Any]) -> UUID? {
        guard let raw = Self.string(dict, "jobID") ?? Self.string(dict, "job"),
              !raw.isEmpty else { return nil }
        return UUID(uuidString: raw)
    }

    /// POST /video/batch/retry {jobID}
    static func videoBatchRetry(_ body: [String: Any]) -> [String: Any] {
        guard let id = videoBatchJobID(body) else {
            return videoBatchFailure("invalid-job")
        }
        switch VideoBatchStore.shared.retryFailed(jobID: id) {
        case .success(let outcome):
            return [
                "ok": true,
                "jobID": outcome.jobID.uuidString,
                "retryOf": outcome.retryOf.uuidString,
                "retried": outcome.retried,
                "kept": outcome.kept,
            ]
        case .failure(let failure):
            return videoBatchFailure(failure.code)
        }
    }

    /// GET /video/batch/manifest?jobID=<uuid>
    static func videoBatchManifestPayload(_ query: [String: Any]) -> [String: Any] {
        guard let id = videoBatchJobID(query) else {
            return videoBatchFailure("invalid-job")
        }
        switch VideoBatchStore.shared.manifestView(jobID: id) {
        case .success(let view):
            return view.bridgeJSON
        case .failure(let failure):
            return videoBatchFailure(failure.code)
        }
    }

    private static func videoBatchHoldDelayMs(_ body: [String: Any]) -> Int? {
        if let value = body["delayMs"] as? NSNumber { return value.intValue }
        if let raw = Self.string(body, "delayMs"), let value = Int(raw) { return value }
        return nil
    }

    /// POST /diag/video-batch/hold（DEBUG-only）
    static func videoBatchHold(_ body: [String: Any]) -> [String: Any] {
#if DEBUG
        let rawOp = Self.string(body, "op")?
            .trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        let delayMs = videoBatchHoldDelayMs(body)
        if body["clear"] as? Bool == true || rawOp == "clear" {
            VideoBatchHold.shared.clear()
            return ["ok": true, "cleared": true]
        }
        if body["next"] as? Bool == true || rawOp == "next" {
            VideoBatchHold.shared.armNext(delayMs: delayMs)
            var out: [String: Any] = ["ok": true, "next": true]
            if let delayMs { out["delayMs"] = delayMs }
            return out
        }
        if rawOp == "delay" {
            let delay = delayMs ?? 1_000
            if let raw = Self.string(body, "jobID") ?? Self.string(body, "job") {
                guard let job = UUID(uuidString: raw) else {
                    return videoBatchFailure("invalid-job")
                }
                VideoBatchHold.shared.hold(job, delayMs: delay)
                return ["ok": true, "jobID": raw, "delayMs": delay,
                        "held": VideoBatchHold.shared.isHeld(job)]
            }
            VideoBatchHold.shared.armNext(delayMs: delay)
            return ["ok": true, "next": true, "delayMs": delay]
        }
        let op: String
        if body["release"] as? Bool == true {
            op = "release"
        } else if rawOp.isEmpty {
            op = "hold"
        } else {
            op = rawOp
        }
        guard op == "hold" || op == "release" else {
            return videoBatchFailure("invalid-input")
        }
        guard let raw = Self.string(body, "jobID") ?? Self.string(body, "job"),
              let job = UUID(uuidString: raw) else {
            return videoBatchFailure("invalid-job")
        }
        if op == "release" {
            VideoBatchHold.shared.release(job)
            return ["ok": true, "jobID": raw,
                    "held": VideoBatchHold.shared.isHeld(job)]
        }
        VideoBatchHold.shared.hold(job, delayMs: delayMs)
        return ["ok": true, "jobID": raw,
                "held": VideoBatchHold.shared.isHeld(job)]
#else
        return ["ok": false, "code": "debug-only",
                "error": "video batch hold is debug-only"]
#endif
    }

    /// 固定离屏夹具渲染（`videobatchdetail`），由 `panelSnapshot` 按名称调用。
    static func videoBatchSnapshot(name: String, width: CGFloat?,
                                   height: CGFloat?) async -> [String: Any]? {
        guard name == "videobatchdetail" else { return nil }
        let defaultSize = NSSize(width: 560, height: 200)
        let size = NSSize(width: max(420, width ?? defaultSize.width),
                          height: max(150, height ?? defaultSize.height))
        let host = NSHostingView(
            rootView: AnyView(VideoBatchSummaryFixtureView()
                .appAccent(AppAccent.current)
                .frame(width: size.width, height: size.height)))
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
        let path = AutomationOutput.path("desire_videobatchdetail_panel.png")
        do {
            try png.write(to: URL(fileURLWithPath: path))
        } catch {
            return ["error": "write failed"]
        }
        return ["path": path, "width": rep.pixelsWide, "height": rep.pixelsHigh,
                "done": 3, "total": 5, "failed": 2, "retryable": true]
    }
}
