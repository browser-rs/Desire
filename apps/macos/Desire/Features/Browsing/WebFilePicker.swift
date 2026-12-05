import AppKit
import WebKit

/// 网页文件选择（v0.8.96 件 1）：主窗口与网页应用窗口共用。
///
/// Agent 的上传意图（`setUploadFile` 预置的文件）在这里被消费——文件选择器不出现，
/// 直接交回预置文件；否则弹 sheet 形式的系统面板。
@MainActor
enum WebFilePicker {
    static func present(parameters: WKOpenPanelParameters,
                        window: NSWindow?,
                        completionHandler: @escaping ([URL]?) -> Void) {
        // Agent upload intent (setUploadFile): auto-submit the armed
        // file instead of showing the panel — this is what lets the
        // agent publish videos to upload pages.
        if let urls = UploadIntent.shared.consume(allowMultiple: parameters.allowsMultipleSelection) {
            completionHandler(urls)
            return
        }
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = parameters.allowsDirectories
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.canCreateDirectories = false
        // PERF-6：sheet 异步；无窗口兜底取消。
        guard let window else {
            completionHandler(nil)
            return
        }
        panel.beginSheetModal(for: window) { response in
            completionHandler(response == .OK ? panel.urls : nil)
        }
    }
}
