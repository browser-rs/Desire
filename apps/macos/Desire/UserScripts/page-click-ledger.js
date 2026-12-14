// Page click ledger (v0.9.24 ③-1), page world, main frame only.
// Records compact click summaries (selector/tag/role/text<=80/sanitized link +
// current page URL) for the per-tab host ledger. Never reads input values and
// skips password/payment/OTP controls.
(function () {
  if (window.__desireClickLedgerInstalled) return;
  window.__desireClickLedgerInstalled = true;

  function sensitive(el) {
    if (!el) return true;
    var input = el.closest ? el.closest('input,textarea,select') : null;
    var node = input || el;
    if (node.tagName === 'INPUT') {
      var type = (node.getAttribute('type') || 'text').toLowerCase();
      if (type === 'password' || type === 'hidden') return true;
    }
    var ac = (node.getAttribute('autocomplete') || '').toLowerCase();
    if (/(^|\s)(cc-|one-time-code|current-password|new-password)/.test(ac)) return true;
    var hint = ((node.name || '') + ' ' + (node.id || '')).toLowerCase();
    return /pass|otp|card|cvv|cvc|security.?code|one.?time/.test(hint);
  }

  function selector(el) {
    if (!el || el.nodeType !== 1) return '';
    if (el.id) return '#' + (window.CSS && CSS.escape ? CSS.escape(el.id) : el.id);
    var name = el.getAttribute('name');
    if (name) return el.tagName.toLowerCase() + '[name="' + name.replace(/"/g, '\\"') + '"]';
    var parts = [];
    var node = el;
    while (node && node.nodeType === 1 && node !== document.documentElement) {
      var tag = node.tagName.toLowerCase();
      var parent = node.parentElement;
      if (!parent) break;
      var index = 1;
      var sibling = node;
      while ((sibling = sibling.previousElementSibling)) {
        if (sibling.tagName === node.tagName) index++;
      }
      parts.unshift(tag + ':nth-of-type(' + index + ')');
      node = parent;
    }
    return parts.join(' > ');
  }

  function cleanURL(raw) {
    try {
      var u = new URL(raw, location.href);
      if (u.protocol !== 'http:' && u.protocol !== 'https:') return '';
      var path = u.pathname || '/';
      if (path.length > 1 && path.endsWith('/')) path = path.replace(/\/+$/, '');
      return (u.protocol + '//' + u.host).toLowerCase() + path;
    } catch (e) { return ''; }
  }

  document.addEventListener('click', function (event) {
    if (event.button !== 0) return;
    var el = event.target;
    if (!el || !el.closest) return;
    var target = el.closest('a,button,[role=button],input[type=submit],input[type=button],input[type=checkbox],input[type=radio],summary,label');
    if (!target || sensitive(target)) return;
    var text = (target.getAttribute('aria-label') || target.innerText || target.value || '')
      .replace(/\s+/g, ' ').trim().slice(0, 80);
    var href = target.tagName === 'A' ? cleanURL(target.getAttribute('href') || target.href || '') : '';
    var payload = {
      selector: selector(target),
      tag: target.tagName.toLowerCase(),
      role: target.getAttribute('role') || '',
      text: text,
      href: href || null,
      url: cleanURL(location.href),
      at: Date.now()
    };
    try {
      if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.pageClick) {
        window.webkit.messageHandlers.pageClick.postMessage(payload);
      }
    } catch (e) {}
  }, true);
})();
