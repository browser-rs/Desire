import Foundation
import WebKit

/// Narrow Discourse session connector. Fixed same-origin endpoints, no exported
/// cookies/tokens, no redirects, no automatic POST retries. Live sites unverified.
@MainActor
enum DiscourseSessionConnector {
    static func ready(_ webView: WKWebView, origin: String) async -> Bool {
        for _ in 0..<60 {
            if let url = webView.url, PromotionSessionCore.origin(url.absoluteString) == origin,
               !webView.isLoading,
               (try? await webView.evaluateJavaScript("document.readyState")) as? String == "complete" { return true }
            try? await Task.sleep(for: .milliseconds(200))
        }
        return false
    }

    private static let helpers = """
    function assertOrigin() { if (location.origin !== origin) throw new Error('origin-changed'); }
    async function request(path, options) {
      assertOrigin();
      const controller = new AbortController();
      const timer = setTimeout(() => controller.abort(), 8000);
      try {
        const response = await fetch(path, Object.assign({credentials:'same-origin', redirect:'error'}, options || {}, {signal:controller.signal}));
        assertOrigin();
        const text = await response.text();
        if (text.length > 2000000) throw new Error('response-too-large');
        let data = {}; try { data = JSON.parse(text); } catch (_) {}
        return {status:response.status, ok:response.ok, data:data};
      } finally { clearTimeout(timer); }
    }
    function validID(id) { return Number.isSafeInteger(id) && id > 0 && id <= 2147483647; }
    async function identity() {
      const me = await request('/session/current.json');
      if (!me.ok || !me.data.current_user || me.data.current_user.username !== username)
        throw new Error('identity-mismatch');
    }
    """

    static func probe(_ webView: WKWebView, attempt: PromotionPublicationAttempt) async -> Bool {
        let script = helpers + "\ntry { await identity(); return true; } catch (_) { return false; }"
        return (try? await webView.callAsyncJavaScript(script,
            arguments: ["origin": attempt.origin, "username": attempt.username], in: nil, contentWorld: .defaultClient)) as? Bool == true
    }

    static func submit(_ webView: WKWebView, attempt: PromotionPublicationAttempt) async -> [String: Any] {
        let script = helpers + """
        let sent = false;
        try {
          await identity();
          const csrf = await request('/session/csrf.json');
          if (!csrf.ok || typeof csrf.data.csrf !== 'string' || !csrf.data.csrf || csrf.data.csrf.length > 2048)
            return {kind:'rejected', code:'csrf-unavailable'};
          // Check the principal again after obtaining the token.
          await identity();
          assertOrigin();
          const params = new URLSearchParams({title:title, raw:body, category:String(categoryID)});
          if (Date.now() > approvalDeadline) return {kind:'rejected', code:'approval-expired'};
          sent = true;
          const reply = await request('/posts.json', {method:'POST',
            headers:{'Content-Type':'application/x-www-form-urlencoded', 'X-CSRF-Token':csrf.data.csrf,
                     'X-Requested-With':'XMLHttpRequest', 'Accept':'application/json'}, body:params.toString()});
          if ([400,401,403,404,422,429].includes(reply.status)) return {kind:'rejected', code:'http-' + reply.status};
          if (!reply.ok) return {kind:'unknown', code:'submit-result-unknown'};
          if (reply.data.action === 'enqueued') return {kind:'moderation', code:'pending-moderation'};
          if (!validID(reply.data.id) || !validID(reply.data.topic_id)) return {kind:'unknown', code:'malformed-submit-receipt'};
          return {kind:'submitted', postID:reply.data.id, topicID:reply.data.topic_id};
        } catch (_) { return {kind:sent ? 'unknown' : 'rejected', code:sent ? 'submit-result-unknown' : 'identity-or-session-unavailable'}; }
        """
        return (try? await webView.callAsyncJavaScript(script,
            arguments: ["origin": attempt.origin, "username": attempt.username,
                        "title": attempt.title, "body": attempt.body, "categoryID": attempt.categoryID,
                        "approvalDeadline": (attempt.approvedUntil ?? .distantPast).timeIntervalSince1970 * 1000],
            in: nil, contentWorld: .defaultClient)) as? [String: Any]
            ?? ["kind": "unknown", "code": "submit-callback-unavailable"]
    }

    static func readback(_ webView: WKWebView, attempt: PromotionPublicationAttempt,
                         postID: Int) async -> [String: Any] {
        let script = helpers + """
        try {
          await identity();
          if (!validID(postID)) return {ok:false};
          const p = await request('/posts/' + postID + '.json');
          if (!p.ok || !validID(p.data.topic_id)) return {ok:false};
          // An authenticated GET alone cannot prove this topic is publicly visible.
          const t = await request('/t/' + p.data.topic_id + '.json', {credentials:'omit'});
          if (!t.ok) return {ok:false};
          const publicPosts = t.data.post_stream && t.data.post_stream.posts;
          const present = Array.isArray(publicPosts) && publicPosts.some(x => x.id === postID && x.username === username);
          return {ok:true, post:{id:p.data.id, topic_id:p.data.topic_id, username:p.data.username,
                    raw:p.data.raw, deleted_at:p.data.deleted_at || null, post_number:p.data.post_number},
                  topic:{id:t.data.id, title:t.data.title, category_id:t.data.category_id,
                    visible:t.data.visible, archetype:t.data.archetype, publicPostPresent:present}};
        } catch (_) { return {ok:false}; }
        """
        return (try? await webView.callAsyncJavaScript(script,
            arguments: ["origin": attempt.origin, "username": attempt.username, "postID": postID],
            in: nil, contentWorld: .defaultClient)) as? [String: Any] ?? ["ok": false]
    }
}
