import Foundation
import WebKit

/// DPP Studio 失败选择器候选推荐服务（v0.9.44 F-15）：Studio 与桥共用同一实现。
///
/// 前置与只读目标预览一致（active tab + live WebView + ready；about:/非 http(s)
/// 视为 unsupported-page）。只在当前顶层 document 注入只读扫描脚本：仅取白名单
/// 属性 `data-testid`/`id`/`name`/`aria-label`/`role`/`type`、可见性与标签，
/// 不读 `.value`/文本/HTML/URL/Cookie，不写 DOM、不派发事件、不滚动、不写存储。
@MainActor
enum DPPSelectorCandidateService {
    struct CandidateResult: Equatable {
        var candidates: [DPPSelectorCandidateCore.Suggestion]
        var scanned: Int
        var truncated: Bool
        var reason: String?

        var bridgeJSON: [String: Any] {
            var payload: [String: Any] = [
                "ok": true,
                "candidates": candidates.map(\.bridgeJSON),
                "scanned": scanned,
                "truncated": truncated,
            ]
            if let reason { payload["reason"] = reason }
            if truncated { payload["warning"] = "scan-truncated" }
            return payload
        }
    }

    enum ServiceError: Error, Equatable {
        case noTab
        case unsupportedPage
        case loading
        case invalidInput(String)
        case previewFailed(String)

        var code: String {
            switch self {
            case .noTab: "no-tab"
            case .unsupportedPage: "unsupported-page"
            case .loading: "loading"
            case .invalidInput: "invalid-input"
            case .previewFailed: "preview-failed"
            }
        }

        var message: String {
            switch self {
            case .noTab: String(localized: "No active browser tab.")
            case .unsupportedPage: String(localized: "Open a regular web page to preview targets.")
            case .loading: String(localized: "Page is still loading.")
            case .invalidInput(let message): message
            case .previewFailed(let message): message
            }
        }
    }

    static let allowedHints: Set<String> = ["missing", "ambiguous", "invalid", "hidden"]

    /// 只读扫描当前活动标签的顶层 document，返回唯一可见稳定属性候选。
    static func scan(hint: String? = nil, role: String? = nil) async throws -> CandidateResult {
        _ = try validatedHint(hint)
        _ = try validatedRole(role)
        guard let tab = TabSessionCoordinator.shared.activeTabManager?.selectedTab,
              tab.browser.hasLiveWebView else {
            throw ServiceError.noTab
        }
        let webView = tab.browser.webView
        let url = webView.url
        let scheme = url?.scheme?.lowercased() ?? ""
        if url == nil || scheme.isEmpty || scheme == "about"
            || !["http", "https"].contains(scheme) {
            throw ServiceError.unsupportedPage
        }
        if webView.isLoading {
            throw ServiceError.loading
        }
        let raw: Any?
        do {
            raw = try await webView.callAsyncJavaScript(
                scanScript,
                arguments: ["limit": DPPSelectorCandidateCore.maxScannedElements],
                in: nil, contentWorld: .page)
        } catch {
            let message = (error as NSError).userInfo["WKJavaScriptExceptionMessage"] as? String
                ?? error.localizedDescription
            throw ServiceError.previewFailed(message)
        }
        guard let text = raw as? String,
              let payload = DPPSelectorCandidateCore.parseScanPayload(text) else {
            throw ServiceError.previewFailed(
                String(localized: "Could not read selector candidates from the page."))
        }
        let candidates = DPPSelectorCandidateCore.generate(descriptors: payload.descriptors)
        return CandidateResult(
            candidates: candidates,
            scanned: payload.descriptors.count,
            truncated: payload.truncated,
            reason: candidates.isEmpty ? "no-stable-candidates" : nil)
    }

    static func validatedHint(_ hint: String?) throws -> String? {
        guard let hint else { return nil }
        let cleaned = hint.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !cleaned.isEmpty else { return nil }
        guard allowedHints.contains(cleaned) else {
            throw ServiceError.invalidInput("Unsupported hint.")
        }
        return cleaned
    }

    static func validatedRole(_ role: String?) throws -> String? {
        guard let role else { return nil }
        let cleaned = role.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }
        guard cleaned.count <= 64,
              cleaned.unicodeScalars.allSatisfy({ $0.value >= 0x20 && $0.value != 0x7f }) else {
            throw ServiceError.invalidInput("Invalid role hint.")
        }
        return cleaned
    }

    /// 只读扫描脚本（函数体由 callAsyncJavaScript 包装；参数 limit）。
    /// 默认零写：无 DOM 写入、无事件派发、无滚动、无存储写入；不读取
    /// `.value`/`.textContent`/`.innerHTML`/`.href`/URL/Cookie。`valueEmpty` 只是
    /// 布尔占位（不读表单值），Core 也不使用它。
    static let scanScript = """
    const max = typeof limit === 'number' && limit > 0 ? Math.floor(limit) : 2000;
    const selector = '[data-testid],[id],[name],[aria-label],[role],button,input,select,textarea,a';
    const whitelist = ['data-testid', 'id', 'name', 'aria-label', 'role', 'type'];
    var nodes;
    try {
      nodes = document.querySelectorAll(selector);
    } catch (e) {
      return JSON.stringify({ elements: [], truncated: false, total: 0 });
    }
    var total = nodes.length;
    var elements = [];
    for (var i = 0; i < total && i < max; i++) {
      var el = nodes[i];
      if (!el || el.nodeType !== 1) { continue; }
      var tag = String(el.tagName || '').toLowerCase();
      var rect = el.getBoundingClientRect();
      var style = window.getComputedStyle(el);
      var isVisible = rect.width > 0 && rect.height > 0
        && style.display !== 'none'
        && style.visibility !== 'hidden'
        && style.visibility !== 'collapse'
        && parseFloat(style.opacity || '1') > 0;
      var map = {};
      for (var a = 0; a < whitelist.length; a++) {
        var key = whitelist[a];
        var value = el.getAttribute(key);
        if (value === null) { continue; }
        if (value.length === 0 || value.length > 120) { continue; }
        map[key] = value;
      }
      elements.push({
        tag: tag,
        attrs: map,
        visible: isVisible,
        valueEmpty: true,
        tagOrder: i
      });
    }
    return JSON.stringify({ elements: elements, truncated: total > max, total: total });
    """
}
