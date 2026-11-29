import Foundation
import WebKit

/// 端上翻译工具（v0.8.87 批 3）：文本/整页/文档/任务查询。
/// 翻译本身零 token；错误一律 `Error:` 前缀（统一约定）。
extension BrowserToolProvider {

    func executeTranslationTools(_ call: AgentToolCall, args: [String: Any],
                                 surface: any BrowserToolSurface,
                                 in webView: WKWebView) async -> String? {
        switch call.function.name {
        case "translateText":
            guard let text = args["text"] as? String,
                  !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return Self.fail("text required")
            }
            do {
                let translated = try await SystemTextTranslationService.shared
                    .translate(text, target: args["target"] as? String)
                return "On-device translation (zero tokens):\n\(translated)"
            } catch {
                return Self.fail(error.localizedDescription)
            }

        case "translatePage":
            guard let tab = surface.tabManager?.selectedTab else {
                return Self.fail("no active tab")
            }
            let service = SystemPageTranslationService.shared
            if service.isOn(tabID: tab.id) == false {
                service.toggle(webView: tab.browser.webView, tabID: tab.id, mode: .replace)
            }
            let deadline = Date().addingTimeInterval(180)
            while service.isRunning && Date() < deadline {
                try? await Task.sleep(nanoseconds: 500_000_000)
            }
            if service.isRunning {
                return Self.fail("translation is still running — try listTranslationJobs or wait")
            }
            if service.needsLanguageDownload {
                return Self.fail("the on-device language pack is not installed — ask the user to translate a page once and confirm the system download")
            }
            if let error = service.lastError, !error.isEmpty {
                return Self.fail(error)
            }
            return "Translated \(service.doneCount) block(s) on-device (zero tokens)"

        case "translateDocument":
            guard let path = args["path"] as? String, !path.isEmpty else {
                return Self.fail("path required")
            }
            let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
            guard FileManager.default.fileExists(atPath: url.path) else {
                return Self.fail("file not found: \(url.path)")
            }
            let output = (args["output"] as? String).map {
                URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath)
            }
            let id = DocumentTranslationStore.shared.start(
                path: url, output: output, target: args["target"] as? String)
            return "Started document translation job \(id). Poll with listTranslationJobs."

        case "listTranslationJobs":
            let jobs = DocumentTranslationStore.shared.jobs
            guard jobs.isEmpty == false else { return "No document translation jobs" }
            return jobs.prefix(20).map { job in
                let name = URL(fileURLWithPath: job.sourcePath).lastPathComponent
                return "\(String(job.id.uuidString.prefix(8))) | \(job.status) "
                    + "\(job.doneChunks)/\(job.totalChunks) | \(name) → \(job.outputPath)"
                    + (job.error.isEmpty ? "" : " | error: \(job.error)")
            }.joined(separator: "\n")

        default:
            return nil
        }
    }
}
