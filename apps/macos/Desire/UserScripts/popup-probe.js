// Pop-up probe (v0.9.21 item 1-1).
// Injected at documentStart in the page world, every frame. When the engine
// preference javaScriptCanOpenWindowsAutomatically is off, WebKit blocks a
// window.open() that has no user gesture *inside the page* — the host's
// createWebView delegate is never called, and the page only sees `null`.
// This wrapper counts those null results and reports them so the site panel
// can say "N pop-ups blocked · always allow on this site". The host only
// counts reports while its policy is actually blocking. Transparent to the
// page: same arguments, same `this`, same return value, same exceptions;
// toString / name / length look native.
(function () {
  if (window.__desirePopupProbeInstalled) return;
  var original = window.open;
  if (typeof original !== 'function') return;
  window.__desirePopupProbeInstalled = true;

  var reported = 0;
  function report() {
    if (reported >= 50) return;
    reported += 1;
    try {
      window.webkit.messageHandlers.popupProbe.postMessage(reported);
    } catch (e) {}
  }
  var open = function () {
    var w = original.apply(this, arguments);
    if (!w) report();
    return w;
  };
  try {
    Object.defineProperty(open, 'name', { value: original.name });
    Object.defineProperty(open, 'length', { value: original.length });
    open.toString = Function.prototype.toString.bind(original);
    window.open = open;
  } catch (e) {
    window.open = original;
  }
})();
