//
//  BrowserToolProvider+ExplainerTools.swift
//  Desire
//
//  讲解视频的 Agent 工具面（v0.8.91 件 12d）：`makeExplainer`（分镜 → 后台任务，立刻回
//  任务 id）与 `explainerStatus`（只读查询）。参数 → Request 的组装收口在
//  `ExplainerComposer.request(from:)`——桥 `POST /explainer/start` 与工具共用一份。
//  失败一律 `Error:` 前缀；"还没有任务"是成功但为空，不是失败。
//

import Foundation
import WebKit

extension BrowserToolProvider {

    /// makeExplainer：模型唯一的产出物是 `storyboard` 参数。同步做完能立刻回错的检查
    /// （缺参 / 不是 JSON / 没有有效段 / 没有该语言的系统语音），其余在后台任务里进行。
    static func makeExplainerTool(_ args: [String: Any], webView: WKWebView?, conversationID: UUID?) -> String {
        let request: ExplainerComposer.Request
        switch ExplainerComposer.request(from: args, webView: webView, conversationID: conversationID) {
        case .failure(let error): return fail(error.errorDescription ?? "Invalid explainer request")
        case .success(let value): request = value
        }
        switch ExplainerComposer.shared.start(request) {
        case .failure(let error):
            return fail((error as? ExplainerComposer.ComposerError)?.errorDescription ?? error.localizedDescription)
        case .success(let id):
            if request.isBatch {
                return "Explainer batch started: \(id.uuidString.prefix(8)) — \(request.sources.count) sources, "
                    + "rendering one by one in the background. Poll with explainerStatus {id: \"\(id.uuidString)\"}; "
                    + "the result lists each video path and every failure (also in the batch's manifest.json)."
            }
            return "Explainer job started: \(id.uuidString.prefix(8)) — \(request.board.segments.count) segments, "
                + "rendering in the background. Poll with explainerStatus {id: \"\(id.uuidString)\"}; "
                + "when it finishes a note with the output paths appears in the conversation."
        }
    }

    static func explainerStatusTool(_ args: [String: Any]) -> String {
        let raw = (args["id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !raw.isEmpty else {
            let jobs = ExplainerComposer.shared.list(limit: 10)
            guard !jobs.isEmpty else { return "No explainer jobs yet." }
            let lines = jobs.map { job -> String in
                let id = (job["id"] as? String ?? "").prefix(8)
                return "- \(id)  \(job["state"] as? String ?? "?")  \(job["title"] as? String ?? "") — \(job["detail"] as? String ?? "")"
            }
            return "\(jobs.count) explainer job(s), newest first:\n" + lines.joined(separator: "\n")
        }
        guard let id = UUID(uuidString: raw) else { return fail("Unknown explainer id \"\(raw)\"") }
        guard let status = ExplainerComposer.shared.status(id: id) else {
            return fail("No explainer job with id \"\(raw)\"")
        }
        return explainerStatusText(status)
    }

    /// 一条任务的可读状态（桥 `/explainer/status?id=` 回同一份数据的 JSON）。
    static func explainerStatusText(_ status: [String: Any]) -> String {
        let id = (status["id"] as? String ?? "").prefix(8)
        var lines = ["Explainer \(id): \(status["state"] as? String ?? "?") — \(status["detail"] as? String ?? "")"]
        if let error = status["error"] as? String, !error.isEmpty { lines.append("error: \(error)") }
        if let video = status["video"] as? String {
            lines.append("video: \(video)")
            if let folder = status["folder"] as? String { lines.append("folder: \(folder)  (mp4, .srt subtitles, project.dtl, narration.m4a, visuals/)") }
            if let project = status["project"] as? String {
                lines.append("refine in VideoPro: editVideoPro {action:\"load\", path:\"\(project)\"}")
            }
        } else if status["batch"] as? Bool == true, let folder = status["folder"] as? String {
            lines.append("batch folder: \(folder)  (manifest.json + one subfolder per source: mp4, .srt, project.dtl, narration.m4a, visuals/)")
        }
        if let manifest = status["manifest"] as? String { lines.append("manifest: \(manifest)") }
        if let sources = status["sources"] as? [[String: Any]], !sources.isEmpty {
            lines.append("sources (\(sources.count)):")
            for (index, source) in sources.enumerated() {
                let title = (source["title"] as? String) ?? ""
                let name = title.isEmpty ? (source["url"] as? String ?? "") : title
                var line: String
                switch source["state"] as? String ?? "" {
                case "done":
                    line = "  \(index + 1). done  \(name) — \(source["video"] as? String ?? "")"
                    if let seconds = source["duration"] as? Double, seconds > 0 {
                        line += String(format: " (%.0f s)", seconds)
                    }
                    if let prompt = source["usagePrompt"] as? Int, prompt > 0 {
                        line += "  [storyboard \(source["storyboard"] as? String ?? "") · \(prompt + ((source["usageCompletion"] as? Int) ?? 0)) tokens]"
                    }
                case "failed":
                    line = "  \(index + 1). FAILED  \(name) — \(source["error"] as? String ?? "")"
                case "cancelled":
                    line = "  \(index + 1). cancelled  \(name)"
                case "running":
                    line = "  \(index + 1). running  \(name)"
                default:
                    line = "  \(index + 1). not started  \(name)"
                }
                lines.append(line)
            }
        }
        if let voice = status["voice"] as? String { lines.append("voice: \(voice)") }
        if let segments = status["segments"] as? [[String: Any]], !segments.isEmpty {
            lines.append("segments (\(segments.count), total \(String(format: "%.1f", (status["totalDuration"] as? Double) ?? 0)) s):")
            for (index, segment) in segments.enumerated() {
                let start = (segment["start"] as? Double) ?? 0
                let duration = (segment["duration"] as? Double) ?? 0
                let narration = (segment["narrationDuration"] as? Double) ?? 0
                lines.append(String(format: "  %d. %.2f–%.2fs (narration %.2fs) %@ — %@",
                                    index + 1, start, start + duration, narration,
                                    segment["visual"] as? String ?? "", segment["title"] as? String ?? ""))
            }
        }
        if let notes = status["notes"] as? [String], !notes.isEmpty {
            lines.append("notes: " + notes.joined(separator: "; "))
        }
        return lines.joined(separator: "\n")
    }
}
