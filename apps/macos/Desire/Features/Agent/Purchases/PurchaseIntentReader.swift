import Foundation
import WebKit
import os

/// 从当前 checkout 页读取 DPP `orderSummary`（v0.9.11 ③-1）。
///
/// 只读已声明的视图；不碰支付字段、不点按钮。读取失败/超时由调用方按
/// “金额未声明”处理，绝不猜。JS 与 pageExtract 的字段表达式语法保持一致
/// （`@attr` / `selector` / `selector@attr` / 顶层逗号候选），但不做分页。
@MainActor
enum PurchaseIntentReader {
    static func read(from tab: Tab) async -> PurchaseCore.Intent? {
        guard !tab.isSuspended,
              let proto = tab.browser.effectiveProtocol,
              (proto.profile ?? "").lowercased() == "checkout",
              let view = proto.views["orderSummary"],
              !view.item.isEmpty else { return nil }
        let webView = tab.browser.webView
        var targetFrame: WKFrameInfo?
        if let sourceFrame = view.sourceFrame {
            targetFrame = tab.browser.frameProtocols.first {
                $0.url.absoluteString == sourceFrame
            }?.frameInfo
            guard targetFrame != nil else { return nil }
        }
        let script = script(for: view)
        let raw: String?
        do {
            raw = try await webView.callAsyncJavaScript(
                script, arguments: [:], in: targetFrame,
                contentWorld: WebView.agentToolWorld) as? String
        } catch {
            let ns = error as NSError
            let detail = (ns.userInfo["WKJavaScriptExceptionMessage"] as? String)
                ?? ns.userInfo[NSLocalizedDescriptionKey] as? String
                ?? error.localizedDescription
            Log.agent.info("purchase intent eval error: \(detail, privacy: .public)")
            return nil
        }
        guard let raw, let data = raw.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            Log.agent.info("purchase intent empty output")
            return nil
        }
        let pageURL = webView.url?.absoluteString ?? ""
        return PurchaseCore.makeIntent(
            merchant: object["merchant"],
            total: object["total"],
            currency: object["currency"],
            orderID: object["orderId"] ?? object["orderID"],
            items: [],
            host: webView.url?.host ?? "",
            pageURL: pageURL)
    }

    /// 生成只读脚本；字段缺失时返回 null 字段，不伪造 0。
    static func script(for view: DesireProtocol.ProtocolView) -> String {
        var fields: [String] = []
        for name in ["merchant", "total", "currency", "orderId", "orderID"] {
            guard let spec = view.fields[name] else { continue }
            fields.append("\(JSString.literal(name)): pick(\(fieldLiteral(spec)))")
        }
        return """
        return (function(){
          var item = __desireQueryAll(\(JSString.literal(view.item)))[0];
          if (!item) return null;
          function text(e) {
            if (!e) return '';
            var tag = e.tagName;
            if (tag === 'INPUT' || tag === 'TEXTAREA' || tag === 'SELECT') {
              if (e.type === 'checkbox' || e.type === 'radio') return e.checked ? 'true' : 'false';
              return String(e.value == null ? '' : e.value);
            }
            if (tag === 'OPTION') return e.selected ? 'true' : 'false';
            return (e.textContent || '').replace(/\\s+/g, ' ').trim();
          }
          function read(value, attr, prop) {
            if (!value) return '';
            if (prop) {
              try {
                var pv = value[prop];
                return typeof pv === 'boolean' ? (pv ? 'true' : 'false')
                                                : String(pv == null ? '' : pv);
              } catch (e) { return ''; }
            }
            if (attr && attr !== 'text') return value.getAttribute(attr) || '';
            return text(value);
          }
          function coerce(value, type) {
            if (!value) return value;
            var t = (type || '').toLowerCase();
            if (t === 'number' || t === 'price') {
              var n = parseFloat(String(value).replace(/[^0-9.eE+-]/g, ''));
              return isNaN(n) ? value : n;
            }
            if (t === 'url') { try { return new URL(value, location.href).href; } catch (e) { return value; } }
            if (t === 'date') { var d = new Date(value); return isNaN(d.getTime()) ? value : d.toISOString(); }
            if (t === 'bool') { var s = String(value).trim().toLowerCase(); return s === 'true' || s === '1'; }
            return value;
          }
          function pick(spec) {
            for (var i = 0; i < spec.length; i++) {
              var t = spec[i], raw = '';
              if (!t.s) {
                raw = read(item, t.a, t.p);
              } else {
                var e = __desireQueryOne(item, t.s);
                if (e) raw = read(e, t.a, t.p);
              }
              if (raw !== '') return coerce(raw, t.t);
            }
            return null;
          }
          var out = {
          \(fields.joined(separator: ",\n          "))
          };
          return JSON.stringify(out);
        })()
        """
    }

    /// FieldSpec → JS 候选数组；与 pageExtract 的顶层逗号规则同口径。
    private static func fieldLiteral(_ spec: DesireProtocol.FieldSpec) -> String {
        var alternatives: [String] = []
        var current = ""
        var depth = 0
        for ch in spec.expression {
            switch ch {
            case "[", "(": depth += 1; current.append(ch)
            case "]", ")": depth = max(0, depth - 1); current.append(ch)
            case "," where depth == 0:
                let trimmed = current.trimmingCharacters(in: .whitespaces)
                if !trimmed.isEmpty { alternatives.append(trimmed) }
                current = ""
            default: current.append(ch)
            }
        }
        let tail = current.trimmingCharacters(in: .whitespaces)
        if !tail.isEmpty { alternatives.append(tail) }
        let type = JSString.literal(spec.type ?? "")
        let entries = alternatives.map { alt -> String in
            let selector: String
            let attr: String
            if alt.hasPrefix("@") {
                selector = ""
                attr = String(alt.dropFirst())
            } else if let at = alt.firstIndex(of: "@") {
                selector = String(alt[..<at])
                attr = String(alt[alt.index(after: at)...])
            } else {
                selector = alt
                attr = ""
            }
            return "{\"s\":\(JSString.literal(selector)),\"a\":\(JSString.literal(attr))," +
                "\"p\":\(JSString.literal(spec.prop ?? "")),\"t\":\(type)}"
        }
        return "[\(entries.joined(separator: ","))]"
    }
}
