import Foundation
import WebKit
import os

/// 普通页面 checkout 特征读取（v0.9.17 ③-1，只读）。
///
/// 在 agentToolWorld 里解析本次点击的目标元素，读取按钮文字、og:site_name、
/// 页面标题和页面标注为 total/合计/应付… 的可见文本；**不读任何输入框的值**
/// （卡号/密码/OTP 永远不进这条路径）。识别判定在 `OrdinaryCheckoutCore`。
@MainActor
enum CheckoutDetector {
    static func read(tab: Tab, selector: String?, ref: String?, text: String?,
                     x: Double? = nil, y: Double? = nil) async -> OrdinaryCheckoutCore.Candidate? {
        guard let raw = await readRaw(tab: tab, selector: selector, ref: ref,
                                      text: text, x: x, y: y),
              let data = raw.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        let totals = (object["totals"] as? [[String: Any]] ?? []).map {
            OrdinaryCheckoutCore.Total(
                label: $0["label"] as? String ?? "",
                text: $0["text"] as? String ?? "")
        }
        return OrdinaryCheckoutCore.detect(
            buttonText: object["buttonText"] as? String ?? "",
            pageTitle: object["pageTitle"] as? String,
            siteName: object["siteName"] as? String,
            host: tab.browser.webView.url?.host ?? "",
            totals: totals,
            formText: object["formText"] as? String)
    }

    /// 原始特征（调试/E2E 用）：JSON 字符串；失败 nil。
    static func readRaw(tab: Tab, selector: String?, ref: String?, text: String?,
                        x: Double? = nil, y: Double? = nil) async -> String? {
        guard !tab.isSuspended else { return nil }
        let webView = tab.browser.webView
        let script = """
        const target = (x >= 0 && y >= 0)
            ? (function () {
                const hit = document.elementFromPoint(x, y);
                return hit ? __desireClickableAncestor(hit) : null;
            })()
            : await __desireResolveEl(selector || "", ref || "", text || "");
        if (!target) return JSON.stringify({ error: "target not found" });
        function labelOf(node) {
            if (!node) return "";
            const tag = (node.tagName || "").toLowerCase();
            if (tag === "input") {
                const type = (node.type || "").toLowerCase();
                if (type !== "submit" && type !== "button" && type !== "image") return "";
                return String(node.value || node.getAttribute("aria-label")
                              || node.getAttribute("title") || "").trim();
            }
            return String(node.innerText || node.textContent
                          || node.getAttribute("aria-label")
                          || node.getAttribute("title") || "").trim();
        }
        const buttonText = labelOf(target).slice(0, 200);
        const siteMeta = document.querySelector('meta[property="og:site_name"]');
        const siteName = siteMeta ? (siteMeta.getAttribute("content") || "").trim() : "";
        const pageTitle = String(document.title || "").trim().slice(0, 200);
        const totals = [];
        const seen = new Set();
        let nodes = [];
        try {
            nodes = Array.from(document.querySelectorAll(
                '[class*="total"],[id*="total"],[data-testid*="total"],' +
                '[aria-label*="total"],[class*="amount"],[class*="price"],' +
                '[id*="amount"],[id*="price"],[data-testid*="amount"],' +
                '[data-testid*="price"]'));
        } catch (err) {}
        if (nodes.length < 3) {
            const all = document.querySelectorAll(
                'div,span,p,td,dd,dt,li,strong,b,h3,h4');
            const pattern = /total|合计|总计|应付|实付|订单金额|支付金额|需支付|amount due|payable/i;
            for (let i = 0; i < all.length && nodes.length < 60 && i < 4000; i++) {
                const node = all[i];
                const value = (node.innerText || "").trim();
                if (!value || value.length > 80) continue;
                if (pattern.test(value)) nodes.push(node);
            }
        }
        for (let i = 0; i < nodes.length && i < 60; i++) {
            const node = nodes[i];
            if (!node || !node.getBoundingClientRect) continue;
            const rect = node.getBoundingClientRect();
            if (rect.width < 2 || rect.height < 2) continue;
            const style = window.getComputedStyle(node);
            if (style.visibility === "hidden" || style.display === "none") continue;
            const value = String(node.innerText || "").trim();
            if (!value || value.length > 120) continue;
            if (seen.has(value)) continue;
            seen.add(value);
            const label = String(node.getAttribute("aria-label") || node.id
                                 || node.className || "").slice(0, 120);
            totals.push({ label: label, text: value });
        }
        const form = target.closest ? target.closest("form") : null;
        const formText = form ? String(form.innerText || "").slice(0, 1200) : "";
        return JSON.stringify({
            buttonText: buttonText,
            siteName: siteName,
            pageTitle: pageTitle,
            totals: totals,
            formText: formText
        });
        """
        let args: [String: Any] = [
            "selector": selector ?? "",
            "ref": ref ?? "",
            "text": text ?? "",
            "x": x ?? -1,
            "y": y ?? -1,
        ]
        do {
            let raw = try await webView.callAsyncJavaScript(
                script, arguments: args, in: nil,
                contentWorld: WebView.agentToolWorld) as? String
            return raw
        } catch {
            let ns = error as NSError
            let detail = (ns.userInfo["WKJavaScriptExceptionMessage"] as? String)
                ?? ns.userInfo[NSLocalizedDescriptionKey] as? String
                ?? error.localizedDescription
            Log.agent.info("checkout detector failed: \(detail, privacy: .public)")
            return nil
        }
    }
}
