// site-font-inject.js
// 站点字体注入（最小字号 + 纯文本缩放 + 字体族）。由 SiteFontApplier 以
// `window.__desireSiteFontCfg = {min, scale, family}` 先行注入配置后一次求值。
//
// 幂等：重复调用按新配置重设，含"关闭"。三块实现语义（勿混）：
//   - 字体族：一条 html/body 的样式（**无 !important**）——只作默认族，
//     网页自身指定的字体照样赢（浏览器"标准字体"同语义；图标字体不受损）。
//   - 最小字号 + 纯文本缩放：CSS 没有 min-font-size / text-only-zoom，逐元素
//     把有自有文本的元素按 `max(原始计算字号 * scale/100, min)` 设内联
//     `!important` 字号，不改 img/svg/canvas/video/input 的宽高、不改布局宽度。
//     **覆盖前先把原内联值存进 data-desire-minfont、原始计算字号存进
//     data-desire-font-base**、还原时原样写回——直接 removeProperty 会连网页
//     自己的内联字号一起毁掉（实测：10px 内联被抬升后再还原 ⇒ 掉到默认 16px）。
//     MutationObserver 去抖复扫，覆盖懒加载/SPA 重渲染；复扫时"已标记"元素
//     按**保存的原始计算字号**决定去留（按 computed 判断会读到自己设的
//     !important，把仍在生效的缩放误判成"已经够大"而自毁）。
(function() {
    var cfg = window.__desireSiteFontCfg || { min: 0, scale: 100, family: "" };
    try { delete window.__desireSiteFontCfg; } catch (e) { window.__desireSiteFontCfg = null; }

    var STYLE_ID = 'desire-site-font-family';
    var MARK = 'data-desire-minfont';
    var BASE = 'data-desire-font-base';

    var min = cfg.min || 0;
    if (!(min > 0)) min = 0;
    var scale = cfg.scale;
    if (typeof scale !== 'number' || !isFinite(scale) || scale <= 0) scale = 100;
    scale = Math.max(75, Math.min(200, scale));

    // 字体族：只作默认族（html/body、无 !important），网页自身字体照样赢。
    var style = document.getElementById(STYLE_ID);
    if (cfg.family) {
        if (!style) {
            style = document.createElement('style');
            style.id = STYLE_ID;
            (document.head || document.documentElement).appendChild(style);
        }
        style.textContent = 'html, body { font-family: ' + JSON.stringify(cfg.family) + ', sans-serif; }';
    } else if (style) {
        style.remove();
    }

    function hasOwnText(el) {
        for (var n = el.firstChild; n; n = n.nextSibling) {
            if (n.nodeType === 3 && /\S/.test(n.nodeValue || '')) return true;
        }
        return false;
    }

    // 还原一次覆盖：原值（可能带 !important 后缀 '!' 的标记）原样写回。
    function restore(el) {
        var saved = el.getAttribute(MARK) || '';
        el.removeAttribute(MARK);
        el.removeAttribute(BASE);
        if (!saved) { el.style.removeProperty('font-size'); return; }
        var important = saved.charAt(saved.length - 1) === '!';
        var value = important ? saved.slice(0, -1) : saved;
        if (value) {
            el.style.setProperty('font-size', value, important ? 'important' : '');
        } else {
            el.style.removeProperty('font-size');
        }
    }

    // 先整体还原上一代注入，再按新配置重扫（上限/下限/比例变化都从原值出发）。
    var stale = document.querySelectorAll('[' + MARK + ']');
    for (var si = 0; si < stale.length; si++) restore(stale[si]);

    window.__desireSiteFontMin = min;
    window.__desireSiteFontScale = scale;

    // MutationObserver 单例：重挂前先断开（否则重注入会叠加多份观察器）。
    if (window.__desireSiteFontObserver) {
        try { window.__desireSiteFontObserver.disconnect(); } catch (e) {}
        window.__desireSiteFontObserver = null;
    }

    function targetFor(base) {
        var scaled = base * scale / 100;
        var floor = min > 0 ? min : 0;
        return Math.max(scaled, floor);
    }

    function formatPx(value) {
        return (Math.round(value * 100) / 100) + 'px';
    }

    function bump() {
        var els;
        try { els = document.querySelectorAll('*'); } catch (e) { return; }
        for (var i = 0; i < els.length; i++) {
            var el = els[i];
            if (el === document.documentElement || el === document.body) continue;
            var marked = el.hasAttribute && el.hasAttribute(MARK);
            if (!hasOwnText(el)) {
                if (marked) restore(el);
                continue;
            }
            if (marked) {
                var savedBase = parseFloat(el.getAttribute(BASE)) || 0;
                if (!(savedBase > 0)) {
                    restore(el);
                } else {
                    var target = targetFor(savedBase);
                    if (Math.abs(target - savedBase) > 0.01) {
                        el.style.setProperty('font-size', formatPx(target), 'important');
                    } else {
                        restore(el);
                    }
                    continue;
                }
            }
            var size = 0;
            try { size = parseFloat(getComputedStyle(el).fontSize) || 0; } catch (e) {}
            if (!(size > 0)) continue;
            var next = targetFor(size);
            if (Math.abs(next - size) > 0.01) {
                el.setAttribute(MARK, el.style.getPropertyValue('font-size')
                    + (el.style.getPropertyPriority('font-size') ? '!' : ''));
                el.setAttribute(BASE, String(size));
                el.style.setProperty('font-size', formatPx(next), 'important');
            }
        }
    }

    var active = min > 0 || Math.abs(scale - 100) > 0.001;
    if (!active) return;

    var pending = null;
    var observer = new MutationObserver(function() {
        if (pending) return;
        pending = setTimeout(function() { pending = null; bump(); }, 250);
    });
    try {
        observer.observe(document.documentElement, { childList: true, subtree: true });
        window.__desireSiteFontObserver = observer;
    } catch (e) {}

    bump();
})();
