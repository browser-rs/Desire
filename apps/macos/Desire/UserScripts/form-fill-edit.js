// form-fill-edit.js
// Injected as: WKUserScript @ atDocumentEnd, forMainFrameOnly: true
//
// 表单填写先预览、再应用、可撤销（v0.9.5 件 3-1）的页面侧能力：
//   __desireFormCapture()      读取可见字段（id/kind/label/当前值/选项/敏感/指纹）
//   __desireFormApply(entries) 校验每项指纹后按原生 setter/事件写回；只改值，不提交
//   __desireFormUndo()         恢复最近一次应用前的整批值（值已被改过则拒绝）
//   __desireFormValues(ids)    读取若干字段的当前值（宿主 150ms 后复核受控输入回滚）
//
// 安全边界（与 FormFillPreviewCore 同判据，改一处要同步另一处）：
// - 只写 text/textarea/select/checkbox/radio；password/payment/OTP/hidden/file/submit
//   一律标记 sensitive 或直接不入候选，核心与这里都拒绝。
// - disabled / readonly / data-desire-no-edit（含祖先）拒绝。
// - 绝不点击 submit/button，也不调用 form.submit()。
// - 指纹 = id|kind|name|当前值(≤200)|checked；apply 与 undo 都按指纹复核，
//   页面/字段在预览后被改动就拒绝，不做"尽力而为"的覆盖。
(function() {
    if (window.__desireFormEditInstalled) { return; }
    window.__desireFormEditInstalled = true;

    var SENSITIVE_WORDS = ['password', 'passwd', 'pwd', 'e-mail', 'email', 'credit', 'card',
                           'cvv', 'cvc', 'otp', 'one-time', 'verification', 'secret', 'token',
                           'captcha', 'pin'];
    var SENSITIVE_TYPES = ['password', 'hidden', 'file', 'submit', 'button', 'reset', 'image'];
    var MAX_CAPTURE = 80;
    var nextID = 1;
    var applySnapshot = null; // [{id, kind, wasValue, wasChecked}]

    function sensitive(el) {
        var type = (el.getAttribute('type') || 'text').toLowerCase();
        if (SENSITIVE_TYPES.indexOf(type) >= 0) { return true; }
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

    function kindOf(el) {
        if (el.tagName === 'SELECT') { return 'select'; }
        if (el.tagName === 'TEXTAREA') { return 'textarea'; }
        if (el.tagName !== 'INPUT') { return null; }
        var type = (el.getAttribute('type') || 'text').toLowerCase();
        if (type === 'checkbox') { return 'checkbox'; }
        if (type === 'radio') { return 'radio'; }
        if (type === 'password') { return 'text'; } // 保留展示（灰显），核心拒绝
        if (type === 'text' || type === 'email' || type === 'tel' || type === 'url'
            || type === 'number' || type === 'search') { return 'text'; }
        return null;
    }

    function visible(el) {
        if (el.disabled) { return true; } // 禁用项仍展示（灰显，说明为什么不能填）
        var rect = el.getBoundingClientRect();
        if (rect.width < 2 || rect.height < 2) { return false; }
        var style = window.getComputedStyle(el);
        if (style.visibility === 'hidden' || style.display === 'none') { return false; }
        return true;
    }

    function ensureID(el) {
        var id = el.getAttribute('data-desire-form-id');
        if (!id) {
            id = 'dff-' + nextID++;
            el.setAttribute('data-desire-form-id', id);
        }
        return id;
    }

    function findElement(id) {
        if (!id || !window.CSS || !CSS.escape) { return null; }
        return document.querySelector('[data-desire-form-id="' + CSS.escape(id) + '"]');
    }

    function labelOf(el) {
        var label = '';
        if (el.labels && el.labels.length > 0) { label = el.labels[0].innerText || ''; }
        if (!label) {
            var host = el.closest ? el.closest('label') : null;
            if (host) { label = host.innerText || ''; }
        }
        if (!label) { label = el.getAttribute('aria-label') || el.getAttribute('placeholder') || ''; }
        label = label.trim().replace(/\s+/g, ' ').substring(0, 80);
        if (!label) { label = el.name || el.id || ''; }
        return label;
    }

    function valueOf(el, kind) {
        if (kind === 'checkbox' || kind === 'radio') { return el.checked ? 'true' : 'false'; }
        return String(el.value || '');
    }

    function fingerprint(el, kind) {
        var id = el.getAttribute('data-desire-form-id') || '';
        var value = valueOf(el, kind).substring(0, 200);
        var checked = (kind === 'checkbox' || kind === 'radio') ? (el.checked ? '1' : '0') : '';
        return [id, kind, el.name || '', value, checked].join('|');
    }

    function nativeSetValue(el, next) {
        var proto = el.tagName === 'TEXTAREA' ? HTMLTextAreaElement.prototype
            : el.tagName === 'SELECT' ? HTMLSelectElement.prototype
            : HTMLInputElement.prototype;
        var setter = Object.getOwnPropertyDescriptor(proto, 'value').set;
        setter.call(el, next);
    }

    function nativeSetChecked(el, next) {
        var setter = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'checked').set;
        setter.call(el, next);
    }

    function dispatchInput(el) {
        el.dispatchEvent(new InputEvent('input', { bubbles: true }));
        el.dispatchEvent(new Event('change', { bubbles: true }));
    }

    window.__desireFormCapture = function() {
        var all = document.querySelectorAll('input, textarea, select');
        var fields = [];
        for (var i = 0; i < all.length && fields.length < MAX_CAPTURE; i++) {
            var el = all[i];
            var kind = kindOf(el);
            if (!kind || !visible(el)) { continue; }
            var id = ensureID(el);
            var entry = {
                id: id,
                kind: kind,
                label: labelOf(el),
                name: el.name || '',
                value: valueOf(el, kind).substring(0, 500),
                optionValue: kind === 'radio' ? String(el.value || '') : '',
                checked: (kind === 'checkbox' || kind === 'radio') ? !!el.checked : false,
                sensitive: sensitive(el),
                disabled: !!el.disabled || !!el.readOnly
                    || !!(el.closest && el.closest('[data-desire-no-edit]')),
                fingerprint: fingerprint(el, kind)
            };
            if (kind === 'select') {
                var opts = [];
                for (var o = 0; o < el.options.length && o < 40; o++) {
                    opts.push({ value: el.options[o].value,
                                label: (el.options[o].text || '').trim().substring(0, 60) });
                }
                entry.options = opts;
            }
            fields.push(entry);
        }
        return JSON.stringify({ url: location.href, title: document.title, fields: fields });
    };

    window.__desireFormApply = function(entries) {
        if (!Array.isArray(entries) || entries.length === 0) {
            return JSON.stringify({ status: 'rejected', reason: 'empty' });
        }
        var applied = 0;
        var rejected = [];
        var snapshot = [];
        for (var i = 0; i < entries.length; i++) {
            var entry = entries[i] || {};
            var el = findElement(entry.id);
            if (!el) { rejected.push({ id: entry.id, reason: 'element-gone' }); continue; }
            var kind = kindOf(el);
            if (!kind || kind !== entry.kind) {
                rejected.push({ id: entry.id, reason: 'type-changed' }); continue;
            }
            if (sensitive(el)) { rejected.push({ id: entry.id, reason: 'sensitive' }); continue; }
            if (el.disabled || el.readOnly
                || (el.closest && el.closest('[data-desire-no-edit]'))) {
                rejected.push({ id: entry.id, reason: 'disabled' }); continue;
            }
            if (fingerprint(el, kind) !== entry.fingerprint) {
                rejected.push({ id: entry.id, reason: 'changed' }); continue;
            }
            var wasValue = valueOf(el, kind);
            var wasChecked = (kind === 'checkbox' || kind === 'radio') ? !!el.checked : false;
            if ((kind === 'checkbox' || kind === 'radio') && entry.checked && kind === 'radio') {
                // 单选组：浏览器会把同组已选项自动取消。把被顶掉的兄弟也记进快照，
                // 否则撤销只能恢复"新选项未选"，旧的选项回不来（两个都不选）。
                var siblings = el.name
                    ? document.querySelectorAll('input[type=radio][name="'
                        + CSS.escape(el.name) + '"]')
                    : [];
                for (var s = 0; s < siblings.length; s++) {
                    var sibling = siblings[s];
                    if (sibling === el || !sibling.checked) { continue; }
                    if (el.form && sibling.form !== el.form) { continue; }
                    var siblingID = ensureID(sibling);
                    snapshot.push({ id: siblingID, kind: 'radio',
                                    wasValue: 'true', wasChecked: true,
                                    wroteValue: 'false', wroteChecked: false });
                }
            }
            if (kind === 'checkbox' || kind === 'radio') {
                var nextChecked = !!entry.checked;
                nativeSetChecked(el, nextChecked);
            } else if (kind === 'select') {
                nativeSetValue(el, String(entry.value == null ? '' : entry.value));
                if (String(el.value || '') !== String(entry.value == null ? '' : entry.value)) {
                    rejected.push({ id: entry.id, reason: 'option-not-found' });
                    continue;
                }
            } else {
                nativeSetValue(el, String(entry.value == null ? '' : entry.value));
            }
            dispatchInput(el);
            snapshot.push({
                id: entry.id, kind: kind,
                wasValue: wasValue, wasChecked: wasChecked,
                wroteValue: valueOf(el, kind), wroteChecked: !!el.checked
            });
            applied += 1;
        }
        if (snapshot.length > 0) { applySnapshot = snapshot; }
        return JSON.stringify({ status: 'applied', applied: applied, rejected: rejected });
    };

    window.__desireFormValues = function(ids) {
        var out = {};
        if (!Array.isArray(ids)) { return JSON.stringify(out); }
        for (var i = 0; i < ids.length; i++) {
            var el = findElement(ids[i]);
            if (!el) { continue; }
            var kind = kindOf(el);
            if (!kind) { continue; }
            out[ids[i]] = (kind === 'checkbox' || kind === 'radio')
                ? (el.checked ? 'true' : 'false') : String(el.value || '');
        }
        return JSON.stringify(out);
    };

    window.__desireFormUndo = function() {
        if (!applySnapshot || applySnapshot.length === 0) {
            return JSON.stringify({ status: 'rejected', reason: 'nothing-to-undo' });
        }
        // 先整批复核再写回：一半恢复一半拒绝比不恢复更糟。
        for (var i = 0; i < applySnapshot.length; i++) {
            var entry = applySnapshot[i];
            var el = findElement(entry.id);
            if (!el) { return JSON.stringify({ status: 'rejected', reason: 'element-gone', id: entry.id }); }
            var kind = kindOf(el);
            if (!kind || kind !== entry.kind) {
                return JSON.stringify({ status: 'rejected', reason: 'type-changed', id: entry.id });
            }
            var current = (kind === 'checkbox' || kind === 'radio')
                ? (el.checked ? 'true' : 'false') : String(el.value || '');
            var wrote = (kind === 'checkbox' || kind === 'radio')
                ? (entry.wroteChecked ? 'true' : 'false') : entry.wroteValue;
            // 只允许撤销"本脚本写入且之后没被用户改过"的值。
            if (current !== wrote) {
                return JSON.stringify({ status: 'rejected', reason: 'changed-since-apply', id: entry.id });
            }
        }
        for (var j = applySnapshot.length - 1; j >= 0; j--) {
            var item = applySnapshot[j];
            var node = findElement(item.id);
            if (!node) { continue; }
            if (item.kind === 'checkbox' || item.kind === 'radio') {
                nativeSetChecked(node, item.wasChecked);
            } else {
                nativeSetValue(node, item.wasValue);
            }
            dispatchInput(node);
        }
        var restored = applySnapshot.length;
        applySnapshot = null;
        return JSON.stringify({ status: 'undone', restored: restored });
    };
})();
