// Page edit journal (v0.9.9 item 3-1), page world.
// Agent form edits are snapshotted here so undoPageEdit can restore them.
// Memory only: navigation/reload drops the journal; password/payment/OTP
// fields are never recorded. Fill/type code calls these synchronously.
(function () {
  if (window.__desirePageEditInstalled) return;
  window.__desirePageEditInstalled = true;

  var batches = [];
  var current = null;

  function sensitive(el) {
    if (!el) return true;
    if (el.tagName === 'INPUT' && (el.type === 'password' || el.type === 'hidden')) return true;
    var ac = (el.getAttribute('autocomplete') || '').toLowerCase();
    if (/(^|\s)(cc-|one-time-code|current-password|new-password)/.test(ac)) return true;
    var hint = ((el.name || '') + ' ' + (el.id || '')).toLowerCase();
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

  function kind(el) {
    if (el.isContentEditable) return 'editable';
    if (el.tagName === 'SELECT') return 'select';
    if (el.tagName === 'INPUT' && (el.type === 'checkbox' || el.type === 'radio')) return 'check';
    return 'text';
  }

  function value(el, k) {
    if (k === 'check') return !!(el.checked || el.getAttribute('aria-checked') === 'true');
    return el.value;
  }

  // contentEditable 快照（v0.9.18 ③-1）：≤8KB 存 innerHTML（保留结构），
  // 超限降级为 innerText 并标记 text-only；恢复前用同一模式比较冲突。
  function editableSnapshot(el) {
    var html = el.innerHTML || '';
    if (html.length <= 8192) return { mode: 'html', value: html };
    return { mode: 'text', value: el.innerText || '' };
  }

  function record(el) {
    if (!el || sensitive(el) || !current) return false;
    var k = kind(el);
    var sel = selector(el);
    if (!sel) return false;
    if (k === 'editable') {
      var snap = editableSnapshot(el);
      current.push({ selector: sel, kind: k, mode: snap.mode,
                     before: snap.value, after: null });
      return true;
    }
    current.push({ selector: sel, kind: k, before: value(el, k), after: null });
    return true;
  }

  window.__desirePageEditBegin = function () {
    current = [];
    return 'ok';
  };

  window.__desirePageEditRecordBefore = function (sel) {
    try { return record(document.querySelector(sel)) ? 'ok' : 'skip'; }
    catch (e) { return 'skip'; }
  };

  window.__desirePageEditRecordActive = function () {
    return record(document.activeElement) ? 'ok' : 'skip';
  };

  // 按元素记录（v0.9.19 ③-1）：fill/select/setChecked 在 agentToolWorld 里解析
  // ref/文案后已经拿到元素，直接按元素记，不用回查 selector。
  window.__desirePageEditRecordElement = function (el) {
    try { return record(el) ? 'ok' : 'skip'; } catch (e) { return 'skip'; }
  };

  /// 最近一批实际记录了几项（账本用：0 = 没有可撤的改动）。
  window.__desirePageEditLastCount = function () {
    if (current && current.length) return current.length;
    if (batches.length) return batches[batches.length - 1].length;
    return 0;
  };

  // 账本去重（v0.9.19 ③-1）：Swift 侧在工具调用前后读 {seq, count}，seq 增长
  // 才说明这次真的记了新批次。
  var endSeq = 0, lastEndedCount = 0;
  window.__desirePageEditStatus = function () {
    return JSON.stringify({ seq: endSeq, count: lastEndedCount });
  };

  window.__desirePageEditEnd = function () {
    if (current && current.length) {
      for (var i = 0; i < current.length; i++) {
        var e = current[i];
        var el = document.querySelector(e.selector);
        if (!el) continue;
        if (e.kind === 'editable') {
          e.after = editableSnapshot(el).value;
        } else {
          e.after = value(el, e.kind);
        }
      }
      batches.push(current);
      if (batches.length > 10) batches.shift();
    }
    var recorded = current ? current.length : 0;
    current = null;
    endSeq++;
    lastEndedCount = recorded;
    return JSON.stringify({ recorded: recorded });
  };

  window.__desirePageEditUndo = function (steps) {
    var remaining = Math.max(1, Math.min(10, Number(steps) || 1));
    var restored = 0, skipped = 0, conflicts = 0;
    while (remaining-- > 0 && batches.length) {
      var batch = batches.pop();
      for (var i = batch.length - 1; i >= 0; i--) {
        var e = batch[i];
        var el = document.querySelector(e.selector);
        if (!el || sensitive(el)) { skipped++; continue; }
        if (e.kind !== 'editable') {
          var now = value(el, e.kind);
          if (e.after !== null && now !== e.after) { conflicts++; continue; }
        }
        if (e.kind === 'editable') {
          var nowEditable = editableSnapshot(el);
          if (e.after !== null && nowEditable.value !== e.after) { conflicts++; continue; }
          if (e.mode === 'html') {
            el.innerHTML = e.before;
          } else {
            el.innerText = e.before;
          }
          el.dispatchEvent(new Event('input', { bubbles: true }));
          el.dispatchEvent(new Event('change', { bubbles: true }));
        } else if (e.kind === 'check') {
          if (value(el, 'check') !== e.before) el.click();
        } else if (e.kind === 'select') {
          var sd = Object.getOwnPropertyDescriptor(HTMLSelectElement.prototype, 'value');
          if (sd && sd.set) { sd.set.call(el, e.before); } else { el.value = e.before; }
          el.dispatchEvent(new Event('change', { bubbles: true }));
        } else {
          var proto = el instanceof HTMLTextAreaElement ? HTMLTextAreaElement.prototype : HTMLInputElement.prototype;
          var d = Object.getOwnPropertyDescriptor(proto, 'value');
          el.focus();
          if (d && d.set) { d.set.call(el, e.before); } else { el.value = e.before; }
          el.dispatchEvent(new Event('input', { bubbles: true }));
          el.dispatchEvent(new Event('change', { bubbles: true }));
        }
        restored++;
      }
    }
    return JSON.stringify({ restored: restored, skipped: skipped, conflicts: conflicts,
                            remaining: batches.length });
  };
})();
