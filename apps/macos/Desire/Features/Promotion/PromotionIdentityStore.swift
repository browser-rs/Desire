import Combine
import Foundation
import WebKit

/// Read-only checks in the bound container. Current observations live in memory
/// and cannot authorize preparation/publication, which always do their own checks.
/// Persisted metadata-only history is owned by `PromotionIdentityHistoryStore`
/// (v0.9.39 P-11) and is display-only too.
@MainActor
final class PromotionIdentityStore: ObservableObject {
    static let shared = PromotionIdentityStore()
    @Published private(set) var observations: [UUID: PromotionIdentityObservation] = [:]
    @Published private(set) var checking: Set<UUID> = []

    func observation(for accountID: UUID) -> PromotionIdentityObservation? {
        guard let value = observations[accountID],
              let binding = PromotionAccountSessionStore.shared.session(for: accountID),
              PromotionPublicationCore.bindingHash(binding) == value.bindingHash,
              PromotionStore.shared.accounts.contains(where: { $0.id == accountID && $0.isActive }) else { return nil }
        return value
    }

    func verify(_ accountID: UUID) async -> PromotionIdentityObservation {
        let sessions = PromotionAccountSessionStore.shared
        let binding = sessions.session(for: accountID)
        func result(_ code: String, matched: Bool = false, source: String = "none", stableID: String? = nil) -> PromotionIdentityObservation {
            PromotionIdentityObservation(accountID: accountID,
                bindingHash: binding.map(PromotionPublicationCore.bindingHash) ?? "",
                origin: binding.flatMap { PromotionSessionCore.origin($0.composerURL) } ?? "",
                checkedAt: Date(), identityMatched: matched, source: source, stableID: stableID, code: code)
        }
        guard !checking.contains(accountID) else { return result("identity-check-in-progress") }
        checking.insert(accountID)
        observations[accountID] = nil
        defer { checking.remove(accountID) }
        func finish(_ value: PromotionIdentityObservation) -> PromotionIdentityObservation {
            observations[accountID] = value
            _ = PromotionIdentityHistoryStore.shared.record(value)
            return value
        }
        guard let binding,
              let account = PromotionStore.shared.accounts.first(where: { $0.id == accountID && $0.isActive }) else {
            return finish(result("account-session-unavailable"))
        }
        guard let manager = TabSessionCoordinator.shared.activeTabManager,
              let tab = sessions.open(accountID: accountID) else {
            return finish(result("account-container-or-window-unavailable"))
        }
        defer {
            if let index = manager.tabs.firstIndex(where: { $0.id == tab.id }) { manager.closeTab(at: index) }
        }
        let origin = PromotionSessionCore.origin(binding.composerURL) ?? ""
        let view = tab.browser.webView
        guard await DiscourseSessionConnector.ready(view, origin: origin) else {
            return finish(result("identity-page-unavailable-or-origin-mismatch"))
        }
        func current() -> Bool {
            sessions.session(for: accountID) == binding &&
            PromotionStore.shared.accounts.contains { $0.id == accountID && $0.isActive && $0.platform == account.platform } &&
            PromotionSessionCore.origin(view.url?.absoluteString ?? "") == origin
        }
        guard current() else { return finish(result("account-session-changed")) }
        let discourse = PromotionSessionCore.samePlatform(account.platform, "Discourse")
        let script = Self.script
        let reply = (try? await view.callAsyncJavaScript(script, arguments: [
            "origin": origin, "selector": binding.identitySelector,
            "attribute": binding.identityAttribute ?? "", "expected": binding.expectedIdentity,
            "discourse": discourse
        ], in: nil, contentWorld: .defaultClient)) as? [String: Any] ?? [:]
        guard current() else { return finish(result("account-session-changed")) }
        let matched = reply["ok"] as? Bool == true
        return finish(result(reply["code"] as? String ?? "identity-check-failed", matched: matched,
            source: matched ? (discourse ? "discourse-session-and-visible-dom" : "user-configured-visible-dom") : "none",
            stableID: matched ? reply["stableID"] as? String : nil))
    }

    private static let script = """
    function matches() {
      if (location.origin !== origin) return false;
      let nodes; try { nodes = document.querySelectorAll(selector); } catch (_) { return false; }
      if (nodes.length !== 1 || !nodes[0].getClientRects().length) return false;
      for (let n = nodes[0]; n && n.nodeType === 1; n = n.parentElement) {
        const s = getComputedStyle(n);
        if (s.display === 'none' || s.visibility === 'hidden' || s.visibility === 'collapse' || Number(s.opacity) === 0) return false;
      }
      const value = attribute ? nodes[0].getAttribute(attribute) : nodes[0].textContent;
      return (value || '').trim() === expected;
    }
    if (!matches()) return {ok:false, code:'visible-identity-mismatch'};
    if (!discourse) return {ok:true, code:'dom-rule-matched'};
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), 8000);
    try {
      const r = await fetch('/session/current.json', {credentials:'same-origin', redirect:'error', cache:'no-store',
        headers:{'Accept':'application/json', 'X-Requested-With':'XMLHttpRequest'}, signal:controller.signal});
      if (!r.ok) return {ok:false, code:'session-identity-unavailable'};
      const text = await r.text();
      if (text.length > 2000000) return {ok:false, code:'session-response-too-large'};
      const u = JSON.parse(text).current_user;
      if (!u || u.username !== expected || !Number.isSafeInteger(u.id) || u.id <= 0)
        return {ok:false, code:'session-identity-mismatch'};
      if (!matches()) return {ok:false, code:'visible-identity-changed'};
      return {ok:true, code:'session-and-dom-matched', stableID:String(u.id)};
    } catch (_) { return {ok:false, code:'session-identity-unavailable'}; }
    finally { clearTimeout(timer); }
    """
}
