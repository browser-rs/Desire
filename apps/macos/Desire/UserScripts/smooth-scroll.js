// Smooth scrolling (v0.9.24 ①-2), injected only when the setting is on.
// Root-scroller wheel trackpads stay native (small continuous deltas); mouse-wheel
// notches are animated with an ease-out rAF loop. Skipped for reduced-motion,
// editable targets, inner scrollable containers and pages that already set smooth.
(function () {
  if (window.__desireSmoothScrollInstalled) return;
  window.__desireSmoothScrollInstalled = true;
  var duration = Number(window.__desireSmoothScrollMs) || 280;
  window.__desireSmoothScroll = { enabled: true, durationMs: duration };
  if (window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches) {
    window.__desireSmoothScroll.enabled = false;
    return;
  }
  function current() { return window.scrollY || window.pageYOffset || 0; }
  function maxScroll() {
    return Math.max(0, document.documentElement.scrollHeight - window.innerHeight);
  }
  var target = null, raf = 0, startTime = 0, startY = 0;
  function stop() { if (raf) cancelAnimationFrame(raf); raf = 0; target = null; }
  function step(ts) {
    if (target === null) { stop(); return; }
    if (!startTime) { startTime = ts; startY = current(); }
    var t = Math.min(1, (ts - startTime) / Math.max(60, duration));
    var eased = 1 - Math.pow(1 - t, 3);
    window.scrollTo(0, startY + (target - startY) * eased);
    if (t >= 1) { window.scrollTo(0, target); stop(); return; }
    raf = requestAnimationFrame(step);
  }
  function hasInnerScroller(el) {
    var node = el;
    while (node && node !== document.body && node !== document.documentElement) {
      if (node.nodeType === 1) {
        var oy = getComputedStyle(node).overflowY;
        if ((oy === 'auto' || oy === 'scroll' || oy === 'overlay')
            && node.scrollHeight > node.clientHeight + 4) return true;
      }
      node = node.parentElement;
    }
    return false;
  }
  function isEditable(el) {
    var node = el;
    while (node && node !== document.body) {
      if (node.nodeType === 1 && (node.isContentEditable
          || /^(INPUT|TEXTAREA|SELECT)$/.test(node.tagName))) return true;
      node = node.parentElement;
    }
    return false;
  }
  window.addEventListener('wheel', function (e) {
    if (!e.cancelable || e.defaultPrevented || e.ctrlKey) return;
    if (hasInnerScroller(e.target) || isEditable(e.target)) return;
    // Small continuous deltas = trackpad: keep native momentum.
    if (e.deltaMode === 0 && Math.abs(e.deltaY) < 40) return;
    var sb = getComputedStyle(document.documentElement).scrollBehavior;
    if (sb === 'smooth') return;
    var delta = e.deltaY;
    if (e.deltaMode === 1) delta *= 16;
    else if (e.deltaMode === 2) delta *= window.innerHeight;
    e.preventDefault();
    var cur = current();
    var base = target === null ? cur : target;
    target = Math.max(0, Math.min(maxScroll(), base + delta));
    // 新滚轮到来：从当前实际位置重新起算（不跳变），目标累加。
    startTime = 0;
    if (!raf) raf = requestAnimationFrame(step);
  }, { passive: false });
})();
