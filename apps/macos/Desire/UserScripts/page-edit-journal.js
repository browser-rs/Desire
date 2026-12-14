// Page edit journal (v0.9.9 item 3-1, extended v0.9.22 ③-1), page world + agentToolWorld.
// Agent form edits are snapshotted here so undoPageEdit can restore them.
// Memory only per document: the host ledger (PageEditLedgerStore) exports each batch
// and re-imports it after navigation, so undo/redo survives a reload within the tab.
// Password/payment/OTP fields are never recorded. Fill/type code calls these synchronously.
(function () {
  if (window.__desirePageEditInstalled) return;
  window.__desirePageEditInstalled = true;

  var batches = [];
  var batchMeta = [];
  var redoStack = [];
  var restoredStack = [];
  var current = null;
  var currentMeta = null;
  var batchSeq = 0;
  var MAX_BATCHES = 10;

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

  function currentValue(el, e) {
    if (e.kind === 'editable') return editableSnapshot(el).value;
    return value(el, e.kind);
  }

  // 恢复/重放一个条目：targetKey = 'before'（撤销）或 'after'（重做）。
  // 与 v0.9.19 的实现逐字一致（property setter + input/change 事件）。
  function applyValue(el, e, targetKey) {
    var target = e[targetKey];
    if (e.kind === 'editable') {
      if (e.mode === 'html') {
        el.innerHTML = target;
      } else {
        el.innerText = target;
      }
      el.dispatchEvent(new Event('input', { bubbles: true }));
      el.dispatchEvent(new Event('change', { bubbles: true }));
    } else if (e.kind === 'check') {
      if (value(el, 'check') !== target) el.click();
    } else if (e.kind === 'select') {
      var sd = Object.getOwnPropertyDescriptor(HTMLSelectElement.prototype, 'value');
      if (sd && sd.set) { sd.set.call(el, target); } else { el.value = target; }
      el.dispatchEvent(new Event('change', { bubbles: true }));
    } else {
      var proto = el instanceof HTMLTextAreaElement ? HTMLTextAreaElement.prototype : HTMLInputElement.prototype;
      var d = Object.getOwnPropertyDescriptor(proto, 'value');
      el.focus();
      if (d && d.set) { d.set.call(el, target); } else { el.value = target; }
      el.dispatchEvent(new Event('input', { bubbles: true }));
      el.dispatchEvent(new Event('change', { bubbles: true }));
    }
  }

  window.__desirePageEditBegin = function () {
    current = [];
    currentMeta = { id: 'pe-' + Date.now().toString(36) + '-' + (++batchSeq),
                    url: location.href, createdAt: Date.now() };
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
      batchMeta.push(currentMeta || { id: '', url: location.href, createdAt: Date.now() });
      if (batches.length > MAX_BATCHES) { batches.shift(); batchMeta.shift(); }
      // 新编辑让旧的 redo 失效（浏览器撤销栈的常规语义）。
      redoStack = [];
      // 上报宿主账本（v0.9.22 ③-1）：页面世界 / agentToolWorld 各一份，
      // 宿主按 world 存、导航后原样回灌。
      try {
        var meta = batchMeta[batches.length - 1] || {};
        if (window.webkit && window.webkit.messageHandlers &&
            window.webkit.messageHandlers.pageEditBatch) {
          window.webkit.messageHandlers.pageEditBatch.postMessage({
            world: window.__desirePageEditWorld || 'page',
            payload: JSON.stringify({ id: meta.id || '',
                                      url: meta.url || location.href,
                                      createdAt: meta.createdAt || Date.now(),
                                      entries: batches[batches.length - 1] })
          });
        }
      } catch (e) {}
    }
    var recorded = current ? current.length : 0;
    current = null;
    currentMeta = null;
    endSeq++;
    lastEndedCount = recorded;
    return JSON.stringify({ recorded: recorded });
  };

  // 导出一批原始 JSON（宿主账本存起来，导航后原样回灌）。
  window.__desirePageEditExport = function () {
    if (!batches.length) return 'null';
    var index = batches.length - 1;
    var meta = batchMeta[index] || {};
    return JSON.stringify({ id: meta.id || ('pe-' + Date.now().toString(36)),
                            url: meta.url || location.href,
                            createdAt: meta.createdAt || Date.now(),
                            entries: batches[index] });
  };

  // 导航后回灌：入参是 [{id,url,createdAt,entries}, …]（时间顺序）。
  // 当前文档的批次表被整体替换，导入的批次进入"可重新应用"栈。
  window.__desirePageEditImport = function (json) {
    try {
      var incoming = JSON.parse(json);
      if (!Array.isArray(incoming)) return 'skip';
      batches = [];
      batchMeta = [];
      redoStack = [];
      restoredStack = [];
      for (var i = 0; i < incoming.length; i++) {
        var b = incoming[i];
        if (!b || !Array.isArray(b.entries) || !b.entries.length) continue;
        restoredStack.push({ entries: b.entries,
                             meta: { id: b.id || '', url: b.url || '',
                                     createdAt: b.createdAt || 0 } });
      }
      return JSON.stringify({ restored: restoredStack.length });
    } catch (e) { return 'skip'; }
  };

  window.__desirePageEditUndo = function (steps) {
    var remaining = Math.max(1, Math.min(10, Number(steps) || 1));
    var restored = 0, skipped = 0, conflicts = 0;
    while (remaining-- > 0 && batches.length) {
      var batch = batches.pop();
      var meta = batchMeta.pop() || {};
      var applied = 0;
      for (var i = batch.length - 1; i >= 0; i--) {
        var e = batch[i];
        var el = document.querySelector(e.selector);
        if (!el || sensitive(el)) { skipped++; continue; }
        if (e.after !== null && currentValue(el, e) !== e.after) { conflicts++; continue; }
        applyValue(el, e, 'before');
        restored++;
        applied++;
      }
      if (applied > 0) redoStack.push({ entries: batch, meta: meta });
    }
    return JSON.stringify({ restored: restored, skipped: skipped, conflicts: conflicts,
                            remaining: batches.length });
  };

  window.__desirePageEditRedo = function (steps) {
    var remaining = Math.max(1, Math.min(10, Number(steps) || 1));
    var restored = 0, skipped = 0, conflicts = 0;
    while (remaining-- > 0) {
      var item = null;
      if (redoStack.length) item = redoStack.pop();
      else if (restoredStack.length) item = restoredStack.pop();
      else break;
      var batch = item.entries || [];
      var meta = item.meta || {};
      var applied = 0;
      for (var i = 0; i < batch.length; i++) {
        var e = batch[i];
        var el = document.querySelector(e.selector);
        if (!el || sensitive(el)) { skipped++; continue; }
        if (e.before !== null && currentValue(el, e) !== e.before) { conflicts++; continue; }
        applyValue(el, e, 'after');
        restored++;
        applied++;
      }
      if (applied > 0) { batches.push(batch); batchMeta.push(meta); }
    }
    return JSON.stringify({ restored: restored, skipped: skipped, conflicts: conflicts,
                            remaining: redoStack.length + restoredStack.length });
  };

  window.__desirePageEditStack = function () {
    return JSON.stringify({ undo: batches.length,
                            redo: redoStack.length + restoredStack.length });
  };

  window.__desirePageEditClear = function () {
    var cleared = batches.length + redoStack.length + restoredStack.length;
    batches = [];
    batchMeta = [];
    redoStack = [];
    restoredStack = [];
    return JSON.stringify({ cleared: cleared });
  };
})();
