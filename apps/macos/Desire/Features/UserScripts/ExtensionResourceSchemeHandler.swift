import Foundation
import WebKit

/// 扩展资源 scheme（v0.9.16 ①-1）。
///
/// - `desire-extension://<uuid>/<path>`：扩展页面（popup/options）专用，
///   只服务该插件自己的资源目录；
/// - `desire-war://<uuid>/<path>`：页面/内容脚本专用，只服务
///   `web_accessible_resources` 命中的路径。
///
/// 路径先走 `PluginResources.sanitizedRelativePath`，再确认落在插件资源目录
/// 内；不读用户主目录的其他文件。
final class ExtensionResourceSchemeHandler: NSObject, WKURLSchemeHandler {
    private let resources: [String: String]
    private let war: [String: [ExtensionManifestCore.WAREntry]]
    private let restrictedTo: String?

    init(resources: [UUID: String] = [:],
         war: [UUID: [ExtensionManifestCore.WAREntry]] = [:],
         restrictedTo: UUID? = nil) {
        self.resources = Dictionary(uniqueKeysWithValues:
            resources.map { ($0.key.uuidString.lowercased(), $0.value) })
        self.war = Dictionary(uniqueKeysWithValues:
            war.map { ($0.key.uuidString.lowercased(), $0.value) })
        self.restrictedTo = restrictedTo?.uuidString.lowercased()
    }

    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url,
              let host = url.host?.lowercased(),
              restrictedTo == nil || restrictedTo == host else {
            finish(urlSchemeTask, status: 403, data: Data())
            return
        }
        var path = url.path
        while path.hasPrefix("/") { path.removeFirst() }
        let isWAR = url.scheme?.lowercased() == "desire-war"
        if isWAR {
            guard let entries = war[host],
                  ExtensionManifestCore.isWebAccessible(
                    path: path, pageURL: nil, entries: entries) else {
                finish(urlSchemeTask, status: 403, data: Data())
                return
            }
        }
        guard let resourcesPath = resources[host],
              let clean = PluginResources.sanitizedRelativePath(path),
              let directory = PluginResources.directory(for: resourcesPath) else {
            finish(urlSchemeTask, status: 404, data: Data())
            return
        }
        let file = directory.appendingPathComponent(clean)
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: file.path, isDirectory: &isDir),
              !isDir.boolValue,
              let data = try? Data(contentsOf: file) else {
            finish(urlSchemeTask, status: 404, data: Data())
            return
        }
        let response = URLResponse(
            url: url, mimeType: mimeType(for: clean),
            expectedContentLength: data.count, textEncodingName: nil)
        urlSchemeTask.didReceive(response)
        urlSchemeTask.didReceive(data)
        urlSchemeTask.didFinish()
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {
        // 读取是同步的，没有需要取消的工作。
    }

    private func finish(_ task: WKURLSchemeTask, status: Int, data: Data) {
        guard let url = task.request.url else { return }
        let response = HTTPURLResponse(url: url, statusCode: status,
                                       httpVersion: nil, headerFields: nil)
        if let response { task.didReceive(response) }
        task.didReceive(data)
        task.didFinish()
    }

    private func mimeType(for path: String) -> String {
        switch (path as NSString).pathExtension.lowercased() {
        case "html", "htm": return "text/html"
        case "js", "mjs": return "text/javascript"
        case "css": return "text/css"
        case "json": return "application/json"
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "gif": return "image/gif"
        case "svg": return "image/svg+xml"
        case "webp": return "image/webp"
        case "woff": return "font/woff"
        case "woff2": return "font/woff2"
        case "ttf": return "font/ttf"
        case "otf": return "font/otf"
        case "wasm": return "application/wasm"
        case "xml": return "application/xml"
        case "txt": return "text/plain"
        default: return "application/octet-stream"
        }
    }
}
