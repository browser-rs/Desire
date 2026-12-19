import Foundation
import WebKit

/// DPP Studio 只读目标预览服务（v0.9.34 F-04）：Studio 与桥共用同一实现。
/// 默认只读当前活动标签的顶层 document；查询只用 getBoundingClientRect/
/// getComputedStyle，不写 DOM、不派发事件、不滚动、不写存储。
@MainActor
enum DPPStudioPreviewService {
    struct PreviewResult: Equatable {
        var urlHost: String
        var hostMatched: Bool
        var pathMatched: Bool
        var pageState: String
        var protocolValid: Bool
        var targets: [DPPStudioValidationCore.TargetResult]
        var truncated: Bool

        var bridgeJSON: [String: Any] {
            var payload = DPPStudioValidationCore.previewJSON(
                hostMatched: hostMatched, pathMatched: pathMatched,
                pageState: pageState, protocolValid: protocolValid,
                targets: targets, truncated: truncated)
            payload["ok"] = true
            payload["urlHost"] = urlHost
            return payload
        }
    }

    enum PreviewError: Error, Equatable {
        case noTab
        case invalidQuery(String)
        case previewFailed(String)

        var code: String {
            switch self {
            case .noTab: "no-tab"
            case .invalidQuery: "invalid-query"
            case .previewFailed: "preview-failed"
            }
        }

        var message: String {
            switch self {
            case .noTab: String(localized: "No active browser tab.")
            case .invalidQuery(let message): message
            case .previewFailed(let message): message
            }
        }
    }

    static func preview(proto: DesireProtocol, name: String, hosts: [String],
                        pathPrefixes: [String], highlight: Bool = false,
                        explicitSelectors: [String]? = nil) async throws -> PreviewResult {
        let report = DPPStudioValidationCore.validate(
            protocol: proto, name: name, hosts: hosts, pathPrefixes: pathPrefixes,
            includeDecodeWarnings: false)
        let refs: [DPPStudioValidationCore.SelectorRef]
        if let explicitSelectors {
            let normalized = DPPStudioValidationCore.normalizeExplicitSelectors(explicitSelectors)
            if let error = normalized.error { throw PreviewError.invalidQuery(error) }
            refs = normalized.refs
        } else {
            refs = DPPStudioValidationCore.selectors(in: proto)
        }
        let limitedRefs = Array(refs.prefix(DPPStudioValidationCore.maxSelectors))
        let selectorsTruncated = refs.count > limitedRefs.count

        guard let tab = TabSessionCoordinator.shared.activeTabManager?.selectedTab,
              tab.browser.hasLiveWebView else {
            throw PreviewError.noTab
        }
        let webView = tab.browser.webView
        let url = webView.url
        let pageState: String
        let host = url?.host?.lowercased() ?? ""
        let path = url?.path ?? ""
        if url == nil || url?.scheme == nil || url?.scheme == "about" {
            pageState = "unsupported"
        } else if webView.isLoading {
            pageState = "loading"
        } else {
            pageState = "ready"
        }
        let adapter = DPPAdapter(name: name.isEmpty ? "studio-preview" : name,
                                 hosts: hosts, pathPrefixes: pathPrefixes,
                                 protocolBody: proto)
        let hostMatched = !host.isEmpty && adapter.matchesHost(host)
        let pathMatched = adapter.matchesPath(path)

        if pageState == "unsupported" || limitedRefs.isEmpty {
            return recordAndReturn(PreviewResult(
                urlHost: host, hostMatched: hostMatched, pathMatched: pathMatched,
                pageState: pageState, protocolValid: report.valid,
                targets: [], truncated: selectorsTruncated),
                proto: proto, name: name, hosts: hosts, pathPrefixes: pathPrefixes)
        }

        let payload: [[String: Any]] = limitedRefs.map {
            ["path": $0.path, "selector": $0.selector]
        }
        let script = previewScript
        let raw: Any?
        do {
            raw = try await webView.callAsyncJavaScript(
                script, arguments: ["items": payload, "highlight": highlight],
                in: nil, contentWorld: .page)
        } catch {
            let message = (error as NSError).userInfo["WKJavaScriptExceptionMessage"] as? String
                ?? error.localizedDescription
            throw PreviewError.previewFailed(message)
        }
        guard let text = raw as? String,
              let data = text.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = object["rows"] as? [[String: Any]] else {
            throw PreviewError.previewFailed(
                String(localized: "Could not read preview results from the page."))
        }
        let rowByPath = Dictionary(rows.compactMap { row -> (String, [String: Any])? in
            guard let path = row["path"] as? String else { return nil }
            return (path, row)
        }, uniquingKeysWith: { _, last in last })
        var targets: [DPPStudioValidationCore.TargetResult] = []
        for ref in limitedRefs {
            guard let row = rowByPath[ref.path] else {
                targets.append(DPPStudioValidationCore.targetResult(
                    ref: ref, count: nil, visibleCount: nil, rect: nil,
                    error: String(localized: "No result returned for this selector.")))
                continue
            }
            let count = (row["count"] as? NSNumber)?.intValue
            let visible = (row["visibleCount"] as? NSNumber)?.intValue
            var rect: DPPStudioValidationCore.Rect?
            if let rawRect = row["rect"] as? [String: Any],
               let x = (rawRect["x"] as? NSNumber)?.doubleValue,
               let y = (rawRect["y"] as? NSNumber)?.doubleValue,
               let width = (rawRect["width"] as? NSNumber)?.doubleValue,
               let height = (rawRect["height"] as? NSNumber)?.doubleValue {
                rect = .init(x: x, y: y, width: width, height: height)
            }
            targets.append(DPPStudioValidationCore.targetResult(
                ref: ref, count: count, visibleCount: visible, rect: rect,
                error: row["error"] as? String))
        }
        let result = PreviewResult(
            urlHost: host, hostMatched: hostMatched, pathMatched: pathMatched,
            pageState: pageState, protocolValid: report.valid,
            targets: targets,
            truncated: selectorsTruncated || refs.count > DPPStudioValidationCore.maxTargetRows)
        return recordAndReturn(result, proto: proto, name: name,
                               hosts: hosts, pathPrefixes: pathPrefixes)
    }

    /// 显式预览成功后只把已安装且指纹完全匹配的结果写入脱敏健康证据。
    private static func recordAndReturn(_ result: PreviewResult, proto: DesireProtocol,
                                        name: String, hosts: [String],
                                        pathPrefixes: [String]) -> PreviewResult {
        _ = DPPSelectorHealthStore.shared.record(
            result: result, adapterName: name, protocol: proto,
            hosts: hosts, pathPrefixes: pathPrefixes)
        return result
    }

    /// 只读查询脚本（函数体由 callAsyncJavaScript 包装；参数 items/highlight）。
    /// 默认零写：无 DOM 写入、无事件派发、无滚动、无存储写入。highlight=true 时
    /// 仅在首个命中元素上做临时描边 + 滚动（仍不修改表单值/不触发业务事件）。
    static let previewScript = """
    const selectorRows = Array.isArray(items) ? items : [];
    const rows = selectorRows.map(function (ref) {
      var result = { path: ref.path, selector: ref.selector, count: 0, visibleCount: 0, rect: null };
      var nodes;
      try {
        nodes = document.querySelectorAll(ref.selector);
      } catch (e) {
        result.error = 'invalid-selector';
        return result;
      }
      var total = nodes.length;
      result.count = total;
      var visible = 0;
      for (var i = 0; i < total; i++) {
        var node = nodes[i];
        var rect = node.getBoundingClientRect();
        var style = window.getComputedStyle(node);
        var isVisible = rect.width > 0 && rect.height > 0
          && style.display !== 'none'
          && style.visibility !== 'hidden'
          && style.visibility !== 'collapse'
          && parseFloat(style.opacity || '1') > 0;
        if (isVisible) { visible++; }
        if (i === 0 && total > 0) {
          result.rect = { x: Math.round(rect.left * 100) / 100, y: Math.round(rect.top * 100) / 100,
                          width: Math.round(rect.width * 100) / 100, height: Math.round(rect.height * 100) / 100 };
        }
      }
      result.visibleCount = visible;
      return result;
    });
    if (highlight === true) {
      var flashEl = null;
      for (var r = 0; r < selectorRows.length && !flashEl; r++) {
        try {
          var found = document.querySelector(selectorRows[r].selector);
          if (found && found.getBoundingClientRect) { flashEl = found; }
        } catch (e2) {}
      }
      if (flashEl) {
        try {
          var styleId = 'desire-studio-preview-flash';
          var st = document.getElementById(styleId);
          if (!st) {
            st = document.createElement('style');
            st.id = styleId;
            st.textContent = '@keyframes desireStudioFlash{0%,100%{outline-color:rgba(255,149,0,0)}20%,60%{outline-color:rgba(255,149,0,0.95)}40%,80%{outline-color:rgba(255,149,0,0.35)}}.desire-studio-flash{outline:3px solid rgba(255,149,0,0) !important;outline-offset:2px !important;border-radius:4px !important;animation:desireStudioFlash 1.6s ease-in-out 2 !important;}';
            (document.head || document.documentElement).appendChild(st);
          }
          flashEl.classList.add('desire-studio-flash');
          if (flashEl.scrollIntoView) { flashEl.scrollIntoView({ block: 'center', behavior: 'instant' }); }
          window.setTimeout(function () {
            if (flashEl) { flashEl.classList.remove('desire-studio-flash'); }
            var oldStyle = document.getElementById(styleId);
            if (oldStyle) { oldStyle.remove(); }
          }, 3400);
        } catch (e3) {}
      }
    }
    return JSON.stringify({ rows: rows });
    """
}
