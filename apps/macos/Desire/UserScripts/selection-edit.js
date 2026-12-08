// selection-edit.js
// Injected as: WKUserScript @ atDocumentEnd, forMainFrameOnly: true (before selection-ai.js)
//
// 划词就地改写（v0.9.4 件 3-1）的页面侧能力：
//   __desireSelectionEditAnchor()  当前选区若落在可编辑元素里，返回锚点；否则 null
//   __desireEditApply({...})       校验锚点后以纯文本写回（输入框/文本节点）
//   __desireEditUndo()             撤销最近一次由这里写入的改写
//   __desireEditValue(id)          读取元素当前值（宿主用来识别 React 受控回滚）
//
// 安全边界（与 SelectionEditCore 同判据，改一处要同步另一处）：
// - 只认 contenteditable、textarea、input[type=text]；
// - 密码/邮箱/电话/数字/搜索/URL、autocomplete=cc-*/current-password/
//   new-password/one-time-code、字段名/占位符带凭据线索的一律拒绝；
// - disabled / readonly / data-desire-no-edit（含祖先）一律拒绝；
// - 写回是纯文本：contenteditable 只替换同一文本节点，跨节点选区不支持。
(function() {
    if (window.__desireSelectionEditInstalled) { return; }
    window.__desireSelectionEditInstalled = true;

    var SENSITIVE_WORDS = ['password', 'passwd', 'pwd', 'e-mail', 'email', 'credit', 'card',
                           'cvv', 'cvc', 'otp', 'one-time', 'verification', 'secret', 'token'];
    var BLOCKED_TYPES = ['password', 'email', 'tel', 'number', 'search', 'url', 'hidden'];
    var nextID = 1;
    var undoStack = [];

    function sensitive(el) {
        var type = (el.getAttribute('type') || 'text').toLowerCase();
        if (BLOCKED_TYPES.indexOf(type) >= 0) { return true; }
        var auto = (el.getAttribute('autocomplete') || '').toLowerCase();
        var tokens = auto.split(/[\s,]+/);
        for (var i = 0; i < tokens.length; i++) {
            var token = tokens[i];
            if (!token) { continue; }
            if (token.indexOf('cc-') === 0 || token === 'current-password'
                || token === 'new-password' || token === 'one-time-code') { return true; }
        }
        var hints = [el.name, el.id, el.getAttribute('placeholder') || '',
                     el.getAttribute('aria-label') || ''].join(' ').toLowerCase();
        for (var w = 0; w < SENSITIVE_WORDS.length; w++) {
            if (hints.indexOf(SENSITIVE_WORDS[w]) >= 0) { return true; }
        }
        return false;
    }

    function allowed(el) {
        if (!el || el.nodeType !== 1) { return false; }
        if (el.closest && el.closest('[data-desire-no-edit]')) { return false; }
        if (el.disabled || el.readOnly) { return false; }
        if (el.isContentEditable) {
            return (el.getAttribute('contenteditable') || '').toLowerCase() !== 'false';
        }
        if (el.tagName === 'TEXTAREA') { return !sensitive(el); }
        if (el.tagName === 'INPUT') {
            var type = (el.getAttribute('type') || 'text').toLowerCase();
            return type === 'text' && !sensitive(el);
        }
        return false;
    }

    function ensureID(el) {
        var id = el.getAttribute('data-desire-edit-id');
        if (!id) {
            id = 'dse-' + nextID++;
            el.setAttribute('data-desire-edit-id', id);
        }
        return id;
    }

    function findElement(id) {
        if (!id || !window.CSS || !CSS.escape) { return null; }
        return document.querySelector('[data-desire-edit-id="' + CSS.escape(id) + '"]');
    }

    function textNodes(host) {
        var nodes = [];
        var walker = document.createTreeWalker(host, NodeFilter.SHOW_TEXT, null);
        var node;
        while ((node = walker.nextNode())) { nodes.push(node); }
        return nodes;
    }

    function inputAnchor(el) {
        var value = el.value || '';
        var start = el.selectionStart;
        var end = el.selectionEnd;
        if (typeof start !== 'number' || typeof end !== 'number' || end <= start) { return null; }
        var selected = value.slice(start, end);
        if (!selected.trim()) { return null; }
        return {
            id: ensureID(el),
            kind: el.tagName === 'TEXTAREA' ? 'textarea' : 'input',
            start: start,
            end: end,
            text: selected,
            before: value.slice(Math.max(0, start - 32), start),
            after: value.slice(end, end + 32)
        };
    }

    function contenteditableAnchor(selection) {
        var range = selection.getRangeAt(0);
        if (!range || range.collapsed) { return null; }
        var container = range.startContainer;
        if (!container || container.nodeType !== Node.TEXT_NODE) { return null; }
        if (range.endContainer !== container) { return null; }
        var host = container.parentElement && container.parentElement.closest('[contenteditable]');
        if (!host || !allowed(host)) { return null; }
        var nodes = textNodes(host);
        var index = nodes.indexOf(container);
        if (index < 0) { return null; }
        var data = container.data || '';
        var start = range.startOffset;
        var end = range.endOffset;
        if (end <= start) { return null; }
        var selected = data.slice(start, end);
        if (!selected.trim()) { return null; }
        return {
            id: ensureID(host),
            kind: 'contenteditable',
            nodeIndex: index,
            start: start,
            end: end,
            text: selected,
            before: data.slice(Math.max(0, start - 32), start),
            after: data.slice(end, end + 32)
        };
    }

    window.__desireSelectionEditAnchor = function() {
        var active = document.activeElement;
        if (active && (active.tagName === 'TEXTAREA' || active.tagName === 'INPUT')
            && allowed(active)) {
            var anchor = inputAnchor(active);
            if (anchor) { return anchor; }
        }
        var selection = window.getSelection();
        if (!selection || !selection.rangeCount) { return null; }
        return contenteditableAnchor(selection);
    };

    function nativeSetValue(el, next) {
        var proto = el.tagName === 'TEXTAREA'
            ? HTMLTextAreaElement.prototype : HTMLInputElement.prototype;
        var setter = Object.getOwnPropertyDescriptor(proto, 'value').set;
        setter.call(el, next);
    }

    function dispatchInput(el) {
        el.dispatchEvent(new InputEvent('input', {
            bubbles: true,
            inputType: 'insertReplacementText'
        }));
    }

    function validateText(anchor, value) {
        if (!(anchor.start >= 0) || !(anchor.end >= anchor.start)) { return 'selection-changed'; }
        if (value.slice(anchor.start, anchor.end) !== anchor.text) { return 'selection-changed'; }
        if (value.slice(Math.max(0, anchor.start - 32), anchor.start) !==
            (anchor.before || '')) { return 'context-changed'; }
        if (value.slice(anchor.end, anchor.end + 32) !== (anchor.after || '')) {
            return 'context-changed';
        }
        return null;
    }

    window.__desireEditApply = function(anchor) {
        if (!anchor || !anchor.id) { return { status: 'rejected', reason: 'not-editable' }; }
        var el = findElement(anchor.id);
        if (!el) { return { status: 'rejected', reason: 'element-gone' }; }
        if (!allowed(el)) { return { status: 'rejected', reason: 'not-editable' }; }
        if (typeof anchor.replacement !== 'string') {
            return { status: 'rejected', reason: 'empty' };
        }
        if (anchor.kind === 'contenteditable') {
            var nodes = textNodes(el);
            var node = nodes[anchor.nodeIndex];
            if (!node) { return { status: 'rejected', reason: 'element-gone' }; }
            var data = node.data || '';
            var reason = validateText(anchor, data);
            if (reason) { return { status: 'rejected', reason: reason }; }
            var nextData = data.slice(0, anchor.start) + anchor.replacement + data.slice(anchor.end);
            node.data = nextData;
            dispatchInput(el);
            undoStack.push({ id: anchor.id, kind: 'contenteditable', nodeIndex: anchor.nodeIndex,
                             start: anchor.start, end: anchor.end, expected: anchor.text,
                             before: anchor.before, after: anchor.after,
                             replacement: anchor.replacement, value: nextData });
            return { status: 'applied', value: nextData };
        }
        if (el.tagName === 'TEXTAREA' || el.tagName === 'INPUT') {
            var value = el.value || '';
            var stale = validateText(anchor, value);
            if (stale) { return { status: 'rejected', reason: stale }; }
            var next = value.slice(0, anchor.start) + anchor.replacement + value.slice(anchor.end);
            nativeSetValue(el, next);
            dispatchInput(el);
            undoStack.push({ id: anchor.id, kind: anchor.kind, start: anchor.start,
                             end: anchor.end, expected: anchor.text, before: anchor.before,
                             after: anchor.after, replacement: anchor.replacement, value: next });
            return { status: 'applied', value: next };
        }
        return { status: 'rejected', reason: 'not-editable' };
    };

    window.__desireEditValue = function(id) {
        var el = findElement(id);
        if (!el) { return null; }
        if (el.tagName === 'TEXTAREA' || el.tagName === 'INPUT') { return el.value || ''; }
        return el.textContent || '';
    };

    window.__desireEditUndo = function() {
        var entry = undoStack[undoStack.length - 1];
        if (!entry) { return { status: 'rejected', reason: 'nothing-to-undo' }; }
        var el = findElement(entry.id);
        if (!el) { return { status: 'rejected', reason: 'element-gone' }; }
        if (!allowed(el)) { return { status: 'rejected', reason: 'not-editable' }; }
        var appliedLength = entry.replacement.length;
        var current;
        var restored;
        if (entry.kind === 'contenteditable') {
            var node = textNodes(el)[entry.nodeIndex];
            if (!node) { return { status: 'rejected', reason: 'element-gone' }; }
            var data = node.data || '';
            if (data.slice(entry.start, entry.start + appliedLength) !== entry.replacement) {
                return { status: 'rejected', reason: 'selection-changed' };
            }
            if (data.slice(Math.max(0, entry.start - 32), entry.start) !== (entry.before || '')) {
                return { status: 'rejected', reason: 'context-changed' };
            }
            if (data.slice(entry.start + appliedLength, entry.start + appliedLength + 32)
                !== (entry.after || '')) {
                return { status: 'rejected', reason: 'context-changed' };
            }
            restored = data.slice(0, entry.start) + entry.expected
                + data.slice(entry.start + appliedLength);
            node.data = restored;
            dispatchInput(el);
        } else {
            current = el.value || '';
            if (current.slice(entry.start, entry.start + appliedLength) !== entry.replacement) {
                return { status: 'rejected', reason: 'selection-changed' };
            }
            if (current.slice(Math.max(0, entry.start - 32), entry.start) !== (entry.before || '')) {
                return { status: 'rejected', reason: 'context-changed' };
            }
            if (current.slice(entry.start + appliedLength, entry.start + appliedLength + 32)
                !== (entry.after || '')) {
                return { status: 'rejected', reason: 'context-changed' };
            }
            restored = current.slice(0, entry.start) + entry.expected
                + current.slice(entry.start + appliedLength);
            nativeSetValue(el, restored);
            dispatchInput(el);
        }
        undoStack.pop();
        return { status: 'undone', value: restored };
    };
})();
