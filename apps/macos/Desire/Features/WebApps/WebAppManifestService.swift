import AppKit
import Foundation
import WebKit

/// 页面 manifest 的发现与抓取（v0.9.9 ①-1）。
///
/// 发现优先走当前页面的 DOM（`link[rel~=manifest]`，与浏览器自己的解析一致）；
/// 没有 webView 的桥调用回退抓页面 HTML。抓取一律用无 cookie 的 ephemeral
/// session、5 秒超时、1MB 上限——manifest 是不可信输入，不能带用户的登录态。
@MainActor
enum WebAppManifestService {
    static let fetchTimeout: TimeInterval = 5

    /// 从页面发现并抓取；找不到/坏 JSON 返回 nil。
    static func fetch(pageURL: URL, webView: WKWebView? = nil) async -> WebAppManifestCore.Manifest? {
        let href: URL?
        if let webView, let current = webView.url,
           WebAppManifestCore.isSameOrigin(current, pageURL) || current == pageURL {
            href = await discoverHref(in: webView, pageURL: pageURL)
        } else {
            href = await discoverHrefInHTML(pageURL: pageURL)
        }
        guard let href else { return nil }
        guard let data = await fetchData(href, maxBytes: WebAppManifestCore.maxDataBytes) else {
            return nil
        }
        return WebAppManifestCore.parse(data: data, pageURL: pageURL, sourceURL: href)
    }

    /// 按已保存的同源 manifest URL 直接抓取（v0.9.41 B-12）；仍用无 cookie
    /// ephemeral、同源校验与 1MB 上限。
    static func fetchManifest(at manifestURL: URL, pageURL: URL) async -> WebAppManifestCore.Manifest? {
        guard WebAppManifestCore.isSameOrigin(manifestURL, pageURL),
              let data = await fetchData(manifestURL, maxBytes: WebAppManifestCore.maxDataBytes) else {
            return nil
        }
        return WebAppManifestCore.parse(data: data, pageURL: pageURL,
                                        sourceURL: manifestURL, baseURL: manifestURL)
    }

    /// 图标下载（不做 cookie；失败回退 favicon）。
    static func fetchIcon(_ url: URL, maxBytes: Int = 2_097_152) async -> Data? {
        await fetchData(url, maxBytes: maxBytes)
    }

    static func image(from data: Data) -> NSImage? {
        NSImage(data: data)
    }

    // MARK: - 发现

    private static func discoverHref(in webView: WKWebView, pageURL: URL) async -> URL? {
        let script = """
        (function () {
          var link = document.querySelector('link[rel~="manifest"]');
          if (!link) return null;
          return link.href || null;
        })()
        """
        let raw: Any? = await withCheckedContinuation { continuation in
            webView.evaluateJavaScript(script) { value, _ in
                continuation.resume(returning: value)
            }
        }
        guard let href = raw as? String, !href.isEmpty else { return nil }
        return URL(string: href, relativeTo: pageURL)?.absoluteURL
    }

    private static func discoverHrefInHTML(pageURL: URL) async -> URL? {
        guard let data = await fetchData(pageURL, maxBytes: 512 * 1024),
              let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
            return nil
        }
        let pattern = #"<link\b[^>]*>"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return nil
        }
        let ns = html as NSString
        for match in regex.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
            let tag = ns.substring(with: match.range)
            guard attr("rel", in: tag)?.lowercased().split(separator: " ").contains("manifest") == true,
                  let href = attr("href", in: tag), !href.isEmpty else { continue }
            return URL(string: href, relativeTo: pageURL)?.absoluteURL
        }
        return nil
    }

    private static func attr(_ name: String, in tag: String) -> String? {
        let pattern = #"\b"# + NSRegularExpression.escapedPattern(for: name)
            + #"\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return nil
        }
        let ns = tag as NSString
        guard let match = regex.firstMatch(in: tag, range: NSRange(location: 0, length: ns.length)) else {
            return nil
        }
        for index in 1...3 where match.range(at: index).location != NSNotFound {
            return ns.substring(with: match.range(at: index))
        }
        return nil
    }

    // MARK: - 网络

    private static func fetchData(_ url: URL, maxBytes: Int) async -> Data? {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            return nil
        }
        var request = URLRequest(url: url, timeoutInterval: fetchTimeout)
        request.setValue("application/manifest+json, application/json;q=0.9, text/html;q=0.5",
                         forHTTPHeaderField: "Accept")
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = fetchTimeout
        config.timeoutIntervalForResource = fetchTimeout
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode),
                  data.count <= maxBytes else { return nil }
            return data
        } catch {
            return nil
        }
    }
}
